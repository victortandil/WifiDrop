import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:image/image.dart' as img;

/// Captura de la pantalla principal de Windows (GDI), reducida y en JPEG, para verla en el celular.
class WinScreen {
  static final _u = Platform.isWindows ? DynamicLibrary.open('user32.dll') : null;

  static final _getSystemMetrics =
      _u?.lookupFunction<Int32 Function(Int32), int Function(int)>('GetSystemMetrics');
  static final _setCursorPos =
      _u?.lookupFunction<Int32 Function(Int32, Int32), int Function(int, int)>('SetCursorPos');

  /// Tamaño real de la pantalla principal, en píxeles.
  static (int, int) size() {
    final f = _getSystemMetrics;
    if (f == null) return (0, 0);
    return (f(0), f(1)); // SM_CXSCREEN, SM_CYSCREEN
  }

  /// Lleva el puntero a una posición relativa (0..1) de la pantalla principal.
  static void pointAt(double fx, double fy) {
    final (w, h) = size();
    if (w == 0) return;
    _setCursorPos?.call((fx.clamp(0, 1) * (w - 1)).round(), (fy.clamp(0, 1) * (h - 1)).round());
  }

  /// Una captura en JPEG de [width] píxeles de ancho (en otro hilo).
  static Future<Uint8List?> frame({int width = 1024, int quality = 60}) =>
      Isolate.run(() => _capture(width, quality));
}

/// Solo para la prueba de compilación: compara con el método anterior (con transparencia).
Uint8List? captureForTest(int width, {bool legacyAlpha = false}) => _capture(width, 60, legacyAlpha: legacyAlpha);

Uint8List? _capture(int targetW, int quality, {bool legacyAlpha = false}) {
  final u = DynamicLibrary.open('user32.dll');
  final g = DynamicLibrary.open('gdi32.dll');
  final getDC = u.lookupFunction<IntPtr Function(IntPtr), int Function(int)>('GetDC');
  final releaseDC = u.lookupFunction<Int32 Function(IntPtr, IntPtr), int Function(int, int)>('ReleaseDC');
  final metrics = u.lookupFunction<Int32 Function(Int32), int Function(int)>('GetSystemMetrics');
  final getCursorInfo = u.lookupFunction<Int32 Function(Pointer<Uint8>), int Function(Pointer<Uint8>)>('GetCursorInfo');
  final drawIcon = u.lookupFunction<Int32 Function(IntPtr, Int32, Int32, IntPtr), int Function(int, int, int, int)>('DrawIcon');
  final createDC = g.lookupFunction<IntPtr Function(IntPtr), int Function(int)>('CreateCompatibleDC');
  final createBmp = g.lookupFunction<IntPtr Function(IntPtr, Int32, Int32), int Function(int, int, int)>('CreateCompatibleBitmap');
  final select = g.lookupFunction<IntPtr Function(IntPtr, IntPtr), int Function(int, int)>('SelectObject');
  final setMode = g.lookupFunction<Int32 Function(IntPtr, Int32), int Function(int, int)>('SetStretchBltMode');
  final stretch = g.lookupFunction<
      Int32 Function(IntPtr, Int32, Int32, Int32, Int32, IntPtr, Int32, Int32, Int32, Int32, Uint32),
      int Function(int, int, int, int, int, int, int, int, int, int, int)>('StretchBlt');
  final getBits = g.lookupFunction<Int32 Function(IntPtr, IntPtr, Uint32, Uint32, Pointer<Uint8>, Pointer<Uint8>, Uint32),
      int Function(int, int, int, int, Pointer<Uint8>, Pointer<Uint8>, int)>('GetDIBits');
  final deleteObject = g.lookupFunction<Int32 Function(IntPtr), int Function(int)>('DeleteObject');
  final deleteDC = g.lookupFunction<Int32 Function(IntPtr), int Function(int)>('DeleteDC');

  final sw = metrics(0), sh = metrics(1);
  if (sw <= 0 || sh <= 0) return null;
  final w = targetW < sw ? targetW : sw;
  final h = (sh * w / sw).round();

  final screen = getDC(0);
  final mem = createDC(screen);
  final bmp = createBmp(screen, w, h);
  final old = select(mem, bmp);
  final info = calloc<Uint8>(44);
  final buf = calloc<Uint8>(w * h * 4);
  final cur = calloc<Uint8>(24);
  try {
    setMode(mem, 4); // HALFTONE: reducción prolija
    stretch(mem, 0, 0, w, h, screen, 0, 0, sw, sh, 0x00CC0020 | 0x40000000); // SRCCOPY | CAPTUREBLT
    // Puntero del mouse (si no, no se ve dónde está)
    final cb = ByteData.sublistView(cur.asTypedList(24));
    cb.setUint32(0, 24, Endian.little);
    if (getCursorInfo(cur) != 0 && cb.getUint32(4, Endian.little) & 1 == 1) {
      final hCursor = cb.getUint64(8, Endian.little);
      final x = cb.getInt32(16, Endian.little), y = cb.getInt32(20, Endian.little);
      drawIcon(mem, (x * w / sw).round(), (y * h / sh).round(), hCursor);
    }
    final bi = ByteData.sublistView(info.asTypedList(44));
    bi.setUint32(0, 40, Endian.little); // biSize
    bi.setInt32(4, w, Endian.little);
    bi.setInt32(8, -h, Endian.little); // de arriba hacia abajo
    bi.setUint16(12, 1, Endian.little); // planos
    bi.setUint16(14, 32, Endian.little); // bits por píxel
    select(mem, old); // GetDIBits pide el bitmap fuera del DC
    if (getBits(mem, bmp, 0, h, buf, info, 0) == 0) return null;
    // Windows deja la transparencia en 0: se pasa a RGB puro (si no, el JPEG sale blanco)
    final src = buf.asTypedList(w * h * 4);
    if (legacyAlpha) {
      final old = img.Image.fromBytes(
          width: w, height: h, bytes: Uint8List.fromList(src).buffer, numChannels: 4, order: img.ChannelOrder.bgra);
      return Uint8List.fromList(img.encodeJpg(old, quality: quality));
    }
    final rgb = Uint8List(w * h * 3);
    for (var i = 0, j = 0; i < src.length; i += 4, j += 3) {
      rgb[j] = src[i + 2];
      rgb[j + 1] = src[i + 1];
      rgb[j + 2] = src[i];
    }
    final image = img.Image.fromBytes(width: w, height: h, bytes: rgb.buffer, numChannels: 3);
    return Uint8List.fromList(img.encodeJpg(image, quality: quality));
  } finally {
    calloc.free(info);
    calloc.free(buf);
    calloc.free(cur);
    deleteObject(bmp);
    deleteDC(mem);
    releaseDC(0, screen);
  }
}
