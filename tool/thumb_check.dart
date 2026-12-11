// Prueba de las miniaturas del servidor (sin motor gráfico).
import 'dart:io';

import 'package:image/image.dart' as img;
import 'package:wifidrop/server_thumbs.dart';

Future<void> main() async {
  for (final f in ['tool/testdata/con_exif.jpg', 'tool/testdata/sin_exif.jpg']) {
    final sw = Stopwatch()..start();
    final t = await serverThumb(f);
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
}
