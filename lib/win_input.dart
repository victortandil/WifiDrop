import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

/// Mouse y teclado de Windows (SendInput de user32), para el control desde el celular.
class WinInput {
  static const _size = 40; // sizeof(INPUT) en 64 bits
  static int Function(int, Pointer<Uint8>, int)? _send;

  static bool get available => Platform.isWindows && _load() != null;

  static int Function(int, Pointer<Uint8>, int)? _load() {
    if (_send != null || !Platform.isWindows) return _send;
    try {
      final u = DynamicLibrary.open('user32.dll');
      _send = u.lookupFunction<Uint32 Function(Uint32, Pointer<Uint8>, Int32), int Function(int, Pointer<Uint8>, int)>(
          'SendInput');
    } catch (_) {}
    return _send;
  }

  /// Cada evento: (tipo, escribe sus campos en el bloque de 40 bytes).
  static void _emit(List<void Function(ByteData b, int o)> evs) {
    final send = _load();
    if (send == null || evs.isEmpty) return;
    final p = calloc<Uint8>(_size * evs.length);
    try {
      final list = p.asTypedList(_size * evs.length);
      final bd = ByteData.sublistView(list);
      for (var i = 0; i < evs.length; i++) {
        evs[i](bd, i * _size);
      }
      send(evs.length, p, _size);
    } finally {
      calloc.free(p);
    }
  }

  static void Function(ByteData, int) _mouse(int flags, {int dx = 0, int dy = 0, int data = 0}) => (b, o) {
        b.setUint32(o, 0, Endian.little); // INPUT_MOUSE
        b.setInt32(o + 8, dx, Endian.little);
        b.setInt32(o + 12, dy, Endian.little);
        b.setInt32(o + 16, data, Endian.little);
        b.setUint32(o + 20, flags, Endian.little);
      };

  static void Function(ByteData, int) _key(int vk, {int scan = 0, int flags = 0}) => (b, o) {
        b.setUint32(o, 1, Endian.little); // INPUT_KEYBOARD
        b.setUint16(o + 8, vk, Endian.little);
        b.setUint16(o + 10, scan, Endian.little);
        b.setUint32(o + 12, flags, Endian.little);
      };

  static void move(int dx, int dy) => _emit([_mouse(0x0001, dx: dx, dy: dy)]);

  static void click(String button, {bool? down}) {
    final (d, u) = button == 'r' ? (0x0008, 0x0010) : (button == 'm' ? (0x0020, 0x0040) : (0x0002, 0x0004));
    _emit([
      if (down != false) _mouse(d),
      if (down != true) _mouse(u),
    ]);
  }

  static void scroll(int dy, {int dx = 0}) => _emit([
        if (dy != 0) _mouse(0x0800, data: dy),
        if (dx != 0) _mouse(0x1000, data: dx),
      ]);

  /// Escribe texto tal cual (incluye acentos, ñ y emojis).
  static void type(String s) {
    final evs = <void Function(ByteData, int)>[];
    for (final cu in s.codeUnits) {
      if (cu == 10) {
        evs.addAll([_key(0x0D), _key(0x0D, flags: 2)]);
        continue;
      }
      evs.addAll([_key(0, scan: cu, flags: 4), _key(0, scan: cu, flags: 4 | 2)]);
    }
    _emit(evs);
  }

  static const _vk = {
    'enter': 0x0D, 'back': 0x08, 'tab': 0x09, 'esc': 0x1B, 'space': 0x20, 'del': 0x2E,
    'left': 0x25, 'up': 0x26, 'right': 0x27, 'down': 0x28, 'pgup': 0x21, 'pgdn': 0x22,
    'home': 0x24, 'end': 0x23, 'win': 0x5B, 'f5': 0x74, 'f11': 0x7A, 'alt': 0x12, 'ctrl': 0x11, 'shift': 0x10,
    'ins': 0x2D, 'caps': 0x14, 'apps': 0x5D, 'prtsc': 0x2C,
    'f1': 0x70, 'f2': 0x71, 'f3': 0x72, 'f4': 0x73, 'f6': 0x75, 'f7': 0x76, 'f8': 0x77, 'f9': 0x78, 'f10': 0x79, 'f12': 0x7B,
    'mute': 0xAD, 'voldown': 0xAE, 'volup': 0xAF, 'next': 0xB0, 'prev': 0xB1, 'play': 0xB3,
  };
  static const _extended = {'left', 'up', 'right', 'down', 'pgup', 'pgdn', 'home', 'end', 'del', 'win', 'ins', 'apps'};

  /// Tecla o combinación: "enter", "alt+tab", "ctrl+c", "shift+f5", "win+d".
  static void key(String combo) {
    final parts = combo.toLowerCase().split('+');
    final codes = <(int, bool)>[];
    for (final k in parts) {
      final vk = _vk[k] ?? (k.length == 1 ? k.toUpperCase().codeUnitAt(0) : null);
      if (vk == null) return;
      codes.add((vk, _extended.contains(k)));
    }
    _emit([
      for (final (vk, ext) in codes) _key(vk, flags: ext ? 1 : 0),
      for (final (vk, ext) in codes.reversed) _key(vk, flags: (ext ? 1 : 0) | 2),
    ]);
  }
}
