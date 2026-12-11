import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:image/image.dart' as img;

// ====================== Miniaturas del servidor (explorar carpetas) ======================
// No usan el motor gráfico (que se pausa con la ventana minimizada o en segundo plano):
// primero la miniatura EXIF que guardan las cámaras (instantáneo) y, si no hay, se
// decodifica la imagen completa con código propio. Todo en otro hilo y con caché.

final Map<String, Uint8List> _serverThumbs = {};

Future<Uint8List?> serverThumb(String path) async {
  try {
    final st = await File(path).stat();
    final key = '$path|${st.modified.millisecondsSinceEpoch}|${st.size}';
    final hit = _serverThumbs[key];
    if (hit != null) return hit;
    final bytes = await Isolate.run(() => _thumbJob(path)).timeout(const Duration(seconds: 25));
    if (bytes != null) {
      if (_serverThumbs.length > 500) _serverThumbs.remove(_serverThumbs.keys.first);
      _serverThumbs[key] = bytes;
    }
    return bytes;
  } catch (_) {
    return null;
  }
}

Uint8List? _thumbJob(String path) {
  // 1) Miniatura EXIF (fotos de cámara)
  try {
    final raf = File(path).openSync();
    Uint8List head;
    try {
      head = raf.readSync(min(262144, raf.lengthSync()));
    } finally {
      raf.closeSync();
    }
    final exif = _exifThumb(head);
    if (exif != null) {
      var im = img.decodeJpg(exif.$1);
      if (im != null && im.width >= 80) {
        im = switch (exif.$2) {
          3 => img.copyRotate(im, angle: 180),
          6 => img.copyRotate(im, angle: 90),
          8 => img.copyRotate(im, angle: 270),
          _ => im,
        };
        return Uint8List.fromList(img.encodeJpg(im, quality: 80));
      }
    }
  } catch (_) {}
  // 2) Imagen completa, reducida
  try {
    final decoded = img.decodeImage(File(path).readAsBytesSync());
    if (decoded == null) return null;
    final o = img.bakeOrientation(decoded);
    final r = o.width >= o.height
        ? img.copyResize(o, width: 240, interpolation: img.Interpolation.average)
        : img.copyResize(o, height: 240, interpolation: img.Interpolation.average);
    return Uint8List.fromList(img.encodeJpg(r, quality: 78));
  } catch (_) {
    return null;
  }
}

/// Busca la miniatura JPEG dentro del bloque EXIF. Devuelve (bytes, orientación).
(Uint8List, int)? _exifThumb(Uint8List b) {
  if (b.length < 4 || b[0] != 0xFF || b[1] != 0xD8) return null;
  var i = 2;
  while (i + 4 < b.length) {
    if (b[i] != 0xFF) return null;
    final marker = b[i + 1];
    final len = (b[i + 2] << 8) | b[i + 3];
    if (marker == 0xE1 &&
        i + 10 < b.length &&
        b[i + 4] == 0x45 && b[i + 5] == 0x78 && b[i + 6] == 0x69 && b[i + 7] == 0x66) {
      final t = i + 10; // inicio del encabezado TIFF
      if (t + 8 > b.length) return null;
      final le = b[t] == 0x49; // 'II' = little endian
      int u16(int o) => le ? b[o] | (b[o + 1] << 8) : (b[o] << 8) | b[o + 1];
      int u32(int o) => le
          ? b[o] | (b[o + 1] << 8) | (b[o + 2] << 16) | (b[o + 3] << 24)
          : (b[o] << 24) | (b[o + 1] << 16) | (b[o + 2] << 8) | b[o + 3];
      var orientation = 1;
      final ifd0 = t + u32(t + 4);
      if (ifd0 + 2 > b.length) return null;
      final n0 = u16(ifd0);
      for (var k = 0; k < n0; k++) {
        final e = ifd0 + 2 + k * 12;
        if (e + 12 > b.length) return null;
        if (u16(e) == 0x0112) orientation = u16(e + 8);
      }
      final next = ifd0 + 2 + n0 * 12;
      if (next + 4 > b.length) return null;
      final ifd1Off = u32(next);
      if (ifd1Off == 0) return null;
      final ifd1 = t + ifd1Off;
      if (ifd1 + 2 > b.length) return null;
      var off = 0, size = 0;
      final n1 = u16(ifd1);
      for (var k = 0; k < n1; k++) {
        final e = ifd1 + 2 + k * 12;
        if (e + 12 > b.length) return null;
        final tag = u16(e);
        if (tag == 0x0201) off = u32(e + 8);
        if (tag == 0x0202) size = u32(e + 8);
      }
      final start = t + off;
      if (off == 0 || size == 0 || start + size > b.length) return null;
      final th = Uint8List.sublistView(b, start, start + size);
      if (th.length < 4 || th[0] != 0xFF || th[1] != 0xD8) return null;
      return (Uint8List.fromList(th), orientation);
    }
    if (marker == 0xDA) return null; // empieza la imagen: no hay EXIF
    i += 2 + len;
  }
  return null;
}
