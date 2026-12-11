// Prueba en Windows: la captura de pantalla no debe salir en blanco.
import 'package:image/image.dart' as img;
import 'package:wifidrop/win_screen.dart';

void main() {
  for (final legacy in [true, false]) {
    final jpg = captureForTest(640, legacyAlpha: legacy);
    if (jpg == null) {
      print('${legacy ? "ANTES" : "AHORA"}: sin captura');
      continue;
    }
    final im = img.decodeJpg(jpg)!;
    var sum = 0, white = 0;
    for (final p in im) {
      final v = (p.r + p.g + p.b) ~/ 3;
      sum += v.toInt();
      if (v > 250) white++;
    }
    final n = im.width * im.height;
    print('${legacy ? "ANTES" : "AHORA"}: ${im.width}x${im.height} brillo medio ${sum ~/ n}, '
        'blanco ${(white * 100 / n).toStringAsFixed(1)}%');
  }
}
