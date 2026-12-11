// Prueba en Windows: listar impresoras e imprimir 2 hojas a PDF.
import 'dart:io';

import 'package:image/image.dart' as img;
import 'package:wifidrop/win_print.dart';

Future<void> main() async {
  final (list, def) = await WinPrint.printers();
  print('IMPRESORAS: ${list.length} · predeterminada: $def');
  for (final p in list) {
    print('  - $p');
  }
  final pdf = list.where((p) => p.contains('PDF')).firstOrNull;
  if (pdf == null) {
    print('IMPRESION: no hay impresora PDF en este equipo para probar');
    return;
  }
  final dir = Directory.systemTemp.createTempSync('wd_print');
  final a = img.Image(width: 1200, height: 1700); // vertical
  img.fill(a, color: img.ColorRgb8(255, 255, 255));
  img.fillRect(a, x1: 100, y1: 100, x2: 1100, y2: 400, color: img.ColorRgb8(30, 120, 220));
  final b = img.Image(width: 1700, height: 1000); // apaisada
  img.fill(b, color: img.ColorRgb8(240, 200, 60));
  final fa = File('${dir.path}\\hoja ñ 1.jpg')..writeAsBytesSync(img.encodeJpg(a));
  final fb = File('${dir.path}\\hoja 2.jpg')..writeAsBytesSync(img.encodeJpg(b));
  final out = '${dir.path}\\salida.pdf';
  final sw = Stopwatch()..start();
  final err = await WinPrint.printImages([fa.path, fb.path], printer: pdf, toFile: out, title: 'Prueba');
  final ok = err == null && File(out).existsSync() && File(out).lengthSync() > 1000;
  print('IMPRESION: ${ok ? 'OK' : 'ERROR'} ${err ?? ''} '
      '(${File(out).existsSync() ? File(out).lengthSync() : 0} bytes en ${sw.elapsedMilliseconds} ms)');
  if (!ok) exitCode = 1;
}
