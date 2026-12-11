import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'transfer.dart';

export 'server_thumbs.dart';

final _imgExt = RegExp(r'\.(jpe?g|png|webp|gif|bmp|heic|heif)$', caseSensitive: false);

/// Miniaturas (PNG en base64) de las primeras fotos, para la vista previa del receptor.
/// Usa el decodificador nativo del motor, que reduce la imagen al decodificar (rápido).
Future<Map<int, String>> makeThumbs(List<OutFile> files, {int max = 6, int width = 200}) async {
  final out = <int, String>{};
  for (var i = 0; i < files.length && out.length < max; i++) {
    final f = files[i];
    if (!_imgExt.hasMatch(f.name) || f.size > 60 * 1024 * 1024) continue;
    try {
      final buffer = await ui.ImmutableBuffer.fromFilePath(f.path);
      final codec = await ui.instantiateImageCodecFromBuffer(buffer, targetWidth: width);
      final frame = await codec.getNextFrame();
      final png = await frame.image.toByteData(format: ui.ImageByteFormat.png);
      frame.image.dispose();
      codec.dispose();
      if (png != null) out[i] = base64Encode(png.buffer.asUint8List());
    } catch (_) {
      // formato no soportado en este equipo: sin miniatura
    }
  }
  return out;
}

/// true si vale la pena generar miniaturas (hay fotos y algún destino las entiende).
bool wantsThumbs(List<OutFile> files) => files.any((f) => _imgExt.hasMatch(f.name) && File(f.path).existsSync());

