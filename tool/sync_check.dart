// Prueba de la lógica de sincronización: cada caso tiene el resultado esperado.
import 'dart:io';

import 'package:wifidrop/sync_plan.dart';

void check(String name, List<SyncAction> got, List<String> want) {
  final g = got.map((a) => a.toString()).toList();
  final ok = g.length == want.length && List.generate(g.length, (i) => g[i] == want[i]).every((x) => x);
  print('${ok ? 'OK   ' : 'FALLA'} $name: $g${ok ? '' : '  (esperado $want)'}');
  if (!ok) exitCode = 1;
}

void main() {
  const t = 1700000000000;
  final local = {
    'solo_aca.jpg': const FileInfo(10, t),
    'igual.txt': const FileInfo(5, t),
    'igual_casi.txt': const FileInfo(5, t + 1500), // dentro de la tolerancia
    'mas_nuevo_aca.doc': const FileInfo(7, t + 60000),
    'mas_nuevo_alla.doc': const FileInfo(7, t),
    'sub/carpeta/a.png': const FileInfo(3, t),
    'conflicto.bin': const FileInfo(9, t),
  };
  final remote = {
    'solo_alla.mp4': const FileInfo(20, t),
    'igual.txt': const FileInfo(5, t),
    'igual_casi.txt': const FileInfo(5, t),
    'mas_nuevo_aca.doc': const FileInfo(8, t),
    'mas_nuevo_alla.doc': const FileInfo(8, t + 60000),
    'conflicto.bin': const FileInfo(12, t + 500), // misma fecha, distinto tamaño
  };
  check('subir', planSync(local, remote, 'up'),
      ['↑ mas_nuevo_aca.doc', '↑ solo_aca.jpg', '↑ sub/carpeta/a.png']);
  check('bajar', planSync(local, remote, 'down'), ['↓ mas_nuevo_alla.doc', '↓ solo_alla.mp4']);
  check('ambos', planSync(local, remote, 'both'), [
    '↑ mas_nuevo_aca.doc',
    '↓ mas_nuevo_alla.doc',
    '↑ solo_aca.jpg',
    '↓ solo_alla.mp4',
    '↑ sub/carpeta/a.png',
  ]);
  check('ya sincronizado', planSync({'a': const FileInfo(1, t)}, {'a': const FileInfo(1, t)}, 'both'), []);
  check('vacío', planSync({}, {}, 'both'), []);
}
