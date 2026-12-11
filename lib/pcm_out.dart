import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:flutter/services.dart';

/// Salida de audio PCM 16 bits mono en tiempo real (Android: AudioTrack; Windows: waveOut).
abstract class PcmOut {
  factory PcmOut() => Platform.isWindows ? _WinPcm() : _AndroidPcm();
  void start(int rate);
  void write(Uint8List data);
  Future<void> stop();
}

class _AndroidPcm implements PcmOut {
  static const _ch = MethodChannel('wifidrop/net');
  @override
  void start(int rate) => _ch.invokeMethod('pcmStart', {'rate': rate});
  @override
  void write(Uint8List data) => _ch.invokeMethod('pcmWrite', {'data': data});
  @override
  Future<void> stop() async => _ch.invokeMethod('pcmStop');
}

class _WinPcm implements PcmOut {
  static final _w = DynamicLibrary.open('winmm.dll');
  static final _open = _w.lookupFunction<
      Uint32 Function(Pointer<IntPtr>, Uint32, Pointer<Uint8>, IntPtr, IntPtr, Uint32),
      int Function(Pointer<IntPtr>, int, Pointer<Uint8>, int, int, int)>('waveOutOpen');
  static final _prepare = _w.lookupFunction<Uint32 Function(IntPtr, Pointer<Uint8>, Uint32),
      int Function(int, Pointer<Uint8>, int)>('waveOutPrepareHeader');
  static final _unprepare = _w.lookupFunction<Uint32 Function(IntPtr, Pointer<Uint8>, Uint32),
      int Function(int, Pointer<Uint8>, int)>('waveOutUnprepareHeader');
  static final _write = _w.lookupFunction<Uint32 Function(IntPtr, Pointer<Uint8>, Uint32),
      int Function(int, Pointer<Uint8>, int)>('waveOutWrite');
  static final _reset = _w.lookupFunction<Uint32 Function(IntPtr), int Function(int)>('waveOutReset');
  static final _close = _w.lookupFunction<Uint32 Function(IntPtr), int Function(int)>('waveOutClose');

  static const _hdrSize = 48; // WAVEHDR en 64 bits
  int _h = 0;
  final List<(Pointer<Uint8> hdr, Pointer<Uint8> data)> _queued = [];

  @override
  void start(int rate) {
    if (_h != 0) return;
    final fmt = calloc<Uint8>(18);
    final ph = calloc<IntPtr>();
    try {
      final b = ByteData.sublistView(fmt.asTypedList(18));
      b.setUint16(0, 1, Endian.little); // PCM
      b.setUint16(2, 1, Endian.little); // mono
      b.setUint32(4, rate, Endian.little);
      b.setUint32(8, rate * 2, Endian.little);
      b.setUint16(12, 2, Endian.little);
      b.setUint16(14, 16, Endian.little);
      if (_open(ph, 0xFFFFFFFF, fmt, 0, 0, 0) == 0) _h = ph.value;
    } finally {
      calloc.free(fmt);
      calloc.free(ph);
    }
  }

  void _reap() {
    _queued.removeWhere((q) {
      final flags = ByteData.sublistView(q.$1.asTypedList(_hdrSize)).getUint32(24, Endian.little);
      if (flags & 1 == 0) return false; // WHDR_DONE: todavía sonando
      _unprepare(_h, q.$1, _hdrSize);
      calloc.free(q.$1);
      calloc.free(q.$2);
      return true;
    });
  }

  @override
  void write(Uint8List data) {
    if (_h == 0 || data.isEmpty) return;
    _reap();
    final buf = calloc<Uint8>(data.length);
    buf.asTypedList(data.length).setAll(0, data);
    final hdr = calloc<Uint8>(_hdrSize);
    final b = ByteData.sublistView(hdr.asTypedList(_hdrSize));
    b.setUint64(0, buf.address, Endian.little);
    b.setUint32(8, data.length, Endian.little);
    _prepare(_h, hdr, _hdrSize);
    _write(_h, hdr, _hdrSize);
    _queued.add((hdr, buf));
  }

  @override
  Future<void> stop() async {
    if (_h == 0) return;
    // dejar que termine de sonar lo que quedó (hasta 3 s)
    for (var i = 0; i < 60 && _queued.isNotEmpty; i++) {
      _reap();
      if (_queued.isEmpty) break;
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    _reset(_h);
    _reap();
    for (final q in _queued) {
      _unprepare(_h, q.$1, _hdrSize);
      calloc.free(q.$1);
      calloc.free(q.$2);
    }
    _queued.clear();
    _close(_h);
    _h = 0;
  }
}

/// Junta ~200 ms antes de empezar a sonar, para que los saltos de la WiFi no corten la voz.
class PcmJitter {
  final PcmOut out;
  final int rate;
  final _pre = BytesBuilder(copy: false);
  bool _playing = false;
  PcmJitter(this.out, this.rate);

  void add(Uint8List d) {
    if (_playing) return out.write(d);
    _pre.add(d);
    if (_pre.length >= rate * 2 ~/ 5) {
      _playing = true;
      out.start(rate);
      out.write(_pre.takeBytes());
    }
  }

  Future<void> end() async {
    if (!_playing && _pre.length > 0) {
      out.start(rate);
      out.write(_pre.takeBytes());
      _playing = true;
    }
    if (_playing) await out.stop();
    _playing = false;
  }
}
