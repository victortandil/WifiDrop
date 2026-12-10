import 'dart:io';
import 'dart:isolate';

import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart';

import 'transfer.dart';

/// Compresión opcional antes de enviar.
/// Fotos: lado mayor de 2048 px, JPEG calidad 82 (Android y Windows).
/// Videos: 720p con el codificador del teléfono (solo Android).
class MediaCompressor {
  static const _ch = MethodChannel('wifidrop/net');
  static final _imgExt = RegExp(r'\.(jpe?g|png|webp|bmp)$', caseSensitive: false);
  static final _vidExt = RegExp(r'\.(mp4|mov|3gp|mkv|webm|m4v)$', caseSensitive: false);

  static bool canCompress(OutFile f) => _imgExt.hasMatch(f.name) || (Platform.isAndroid && _vidExt.hasMatch(f.name));

  static String _base(String n) {
    final d = n.lastIndexOf('.');
    return d > 0 ? n.substring(0, d) : n;
  }

  /// Comprime lo que se pueda; si un archivo no mejora o falla, se manda el original.
  static Future<List<OutFile>> compressAll(
    List<OutFile> files, {
    required void Function(int done, int total) onProgress,
    bool Function()? cancelled,
  }) async {
    final dir = Directory('${(await getTemporaryDirectory()).path}${Platform.pathSeparator}wifidrop_compress');
    await dir.create(recursive: true);
    final total = files.where(canCompress).length;
    final out = <OutFile>[];
    var done = 0;
    for (final f in files) {
      if (!canCompress(f) || (cancelled?.call() ?? false)) {
        out.add(f);
        continue;
      }
      onProgress(done, total);
      try {
        final r = _imgExt.hasMatch(f.name) ? await _image(f, dir) : await _video(f, dir);
        out.add(r ?? f);
      } catch (_) {
        out.add(f);
      }
      done++;
    }
    onProgress(total, total);
    return out;
  }

  static Future<OutFile?> _image(OutFile f, Directory dir) async {
    final dest = '${dir.path}${Platform.pathSeparator}${DateTime.now().microsecondsSinceEpoch}_${_base(f.name)}.jpg';
    final src = f.path;
    final ok = await Isolate.run(() => _compressImage(src, dest));
    if (!ok) return null;
    final size = await File(dest).length();
    if (size >= f.size) return null; // no vale la pena
    return OutFile(dest, '${_base(f.name)}.jpg', size, rel: f.rel == null ? null : '${_base(f.rel!)}.jpg');
  }

  static Future<OutFile?> _video(OutFile f, Directory dir) async {
    final dest = '${dir.path}${Platform.pathSeparator}${DateTime.now().microsecondsSinceEpoch}_${_base(f.name)}.mp4';
    final res = await _ch.invokeMethod<String>('compressVideo', {'input': f.path, 'output': dest});
    if (res == null || !await File(dest).exists()) return null;
    final size = await File(dest).length();
    if (size >= f.size) return null;
    return OutFile(dest, '${_base(f.name)}.mp4', size, rel: f.rel == null ? null : '${_base(f.rel!)}.mp4');
  }
}

/// Se ejecuta en otro hilo (Isolate) para no trabar la interfaz.
bool _compressImage(String src, String dest) {
  var im = img.decodeImage(File(src).readAsBytesSync());
  if (im == null) return false;
  if (im.numChannels == 4) return false; // con transparencia: JPEG la perdería
  im = img.bakeOrientation(im);
  const maxSide = 2048;
  if (im.width > maxSide || im.height > maxSide) {
    im = im.width >= im.height
        ? img.copyResize(im, width: maxSide, interpolation: img.Interpolation.average)
        : img.copyResize(im, height: maxSide, interpolation: img.Interpolation.average);
  }
  File(dest).writeAsBytesSync(img.encodeJpg(im, quality: 82));
  return true;
}
