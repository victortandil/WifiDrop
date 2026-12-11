// Prueba de la limpieza: encuentra lo viejo, respeta exclusiones y lo nuevo, y borra bien.
import 'dart:io';

import 'package:wifidrop/cleaner.dart';

Future<void> main() async {
  final dir = Directory.systemTemp.createTempSync('wd_clean');
  File mk(String name, int kb, {int daysOld = 0}) {
    final f = File('${dir.path}/$name')..createSync(recursive: true);
    f.writeAsBytesSync(List.filled(kb * 1024, 1));
    if (daysOld > 0) f.setLastModifiedSync(DateTime.now().subtract(Duration(days: daysOld)));
    return f;
  }

  final viejo = mk('a/viejo.tmp', 10, daysOld: 3);
  final nuevo = mk('a/nuevo.tmp', 10);
  final pendiente = mk('b/pendiente.jpg', 20, daysOld: 5);
  mk('b/c/otro.log', 5, daysOld: 10);
  final cl = Cleaner(keep: {pendiente.path});
  final cat = CleanCategory('t', 'Temporales', '');
  await cl.scanDir(cat, dir.path, olderThan: const Duration(days: 1));
  print('Encontrados: ${cat.count} (${cat.size ~/ 1024} KB)');
  final okScan = cat.count == 2 && cat.size == 15 * 1024;
  final r = await cl.clean([cat]);
  final okClean = !viejo.existsSync() && nuevo.existsSync() && pendiente.existsSync() &&
      !Directory('${dir.path}/b/c').existsSync() && r.freed == 15 * 1024;
  print('Borrados: ${r.deleted}, liberado ${r.freed ~/ 1024} KB, en uso ${r.busy}');
  print('LIMPIEZA: ${okScan && okClean ? 'OK' : 'ERROR'} '
      '(búsqueda ${okScan ? 'bien' : 'mal'}, borrado ${okClean ? 'bien' : 'mal'})');
  dir.deleteSync(recursive: true);
  if (!(okScan && okClean)) exitCode = 1;

  if (Platform.isWindows) {
    final cats = await Cleaner().scanWindows();
    for (final c in cats) {
      print('  ${c.title}: ${c.count} archivos, ${(c.size / 1048576).toStringAsFixed(1)} MB');
    }
    print('  Al iniciar Windows: ${(await Cleaner.windowsStartup()).length} programas');
    final d = await Cleaner.windowsDisk();
    print('  Disco: ${d == null ? '?' : '${d.$1 ~/ 1073741824} GB libres de ${d.$2 ~/ 1073741824} GB'}');
  }
  print('FIN');
}
