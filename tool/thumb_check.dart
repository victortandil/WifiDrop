// Prueba de las miniaturas del servidor (sin motor gráfico).
import 'dart:io';

import 'package:image/image.dart' as img;
import 'package:wifidrop/server_thumbs.dart';

Future<void> main() async {
  stderr.writeln('inicio');
  thumbTrace = (m) => stderr.writeln('  · $m');
  for (final f in ['tool/testdata/con_exif.jpg', 'tool/testdata/sin_exif.jpg']) {
    final sw = Stopwatch()..start();
    stderr.writeln('pidiendo $f');
    final t = await serverThumb(f);
    stderr.writeln('volvió $f');
    final ms = sw.elapsedMilliseconds;
    if (t == null) {
      print('MINIATURA $f: ERROR (null)');
      exitCode = 1;
      continue;
    }
    final im = img.decodeJpg(t)!;
    print('MINIATURA $f: OK ${im.width}x${im.height} ${t.length} bytes en $ms ms');
    sw.reset();
    await serverThumb(f);
    print('  segunda vez (caché): ${sw.elapsedMilliseconds} ms');
  }
  await heavy();
}

/// Carga pesada: muchas fotos grandes sin miniatura EXIF pedidas a la vez (como una carpeta de cámara).
Future<void> heavy() async {
  final dir = Directory.systemTemp.createTempSync('wd_thumbs');
  serverThumbDir = '${dir.path}/cache';
  final big = img.Image(width: 4000, height: 3000);
  for (var y = 0; y < big.height; y += 1) {
    for (var x = 0; x < big.width; x += 7) {
      big.setPixelRgb(x, y, x % 255, y % 255, (x + y) % 255);
    }
  }
  final jpg = img.encodeJpg(big, quality: 85);
  final files = <String>[];
  for (var i = 0; i < 12; i++) {
    final f = File('${dir.path}/foto_$i.jpg')..writeAsBytesSync(jpg);
    files.add(f.path);
  }
  final sw = Stopwatch()..start();
  final res = await Future.wait(files.map(serverThumb));
  final ok = res.where((r) => r != null).length;
  print('CARGA: $ok/12 fotos de 12 MP en ${sw.elapsedMilliseconds} ms (máx. 2 a la vez)');
  if (ok != 12) exitCode = 1;
  sw.reset();
  final again = await Future.wait(files.map(serverThumb));
  print('  repetidas: ${again.where((r) => r != null).length}/12 en ${sw.elapsedMilliseconds} ms');
  final cached = Directory('${dir.path}/cache').listSync().length;
  print('  en disco: $cached miniaturas');
  if (cached != 12) exitCode = 1;
  final video = File('${dir.path}/peli.mp4')..writeAsBytesSync(List.filled(1000, 0));
  sw.reset();
  final v = await serverThumb(video.path);
  print('  video sin decodificador: ${v == null ? "responde enseguida" : "??"} (${sw.elapsedMilliseconds} ms)');
  dir.deleteSync(recursive: true);
}
