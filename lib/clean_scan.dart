import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'cleaner.dart';
import 'main.dart';
import 'pending.dart';
import 'schedule.dart';
import 'server_thumbs.dart';

/// Resultado de buscar qué limpiar en ESTE equipo.
class LocalScan {
  final Cleaner cleaner;
  final List<CleanCategory> cats;
  final (int, int)? disk;
  final List<String> startup;
  final Map<String, dynamic> android;
  LocalScan(this.cleaner, this.cats, this.disk, this.startup, this.android);
}

const _ch = MethodChannel('wifidrop/net');

/// Archivos que esperan envíos pendientes o programados: no se tocan.
Set<String> _keep() => {
      for (final it in [...Pending.items, ...Scheduled.items])
        for (final f in (it['files'] as List? ?? const [])) '${(f as Map)['path']}',
    };

/// Busca todo lo que se puede limpiar en este equipo.
Future<LocalScan> scanThisDevice({void Function(String)? status}) async {
  final cleaner = Cleaner(keep: _keep());
  final cats = <CleanCategory>[];
  status?.call('Caché de WiFiDrop…');
  final own = CleanCategory('own', 'Caché de WiFiDrop',
      'Miniaturas, páginas preparadas para imprimir y copias temporales de archivos elegidos para mandar.');
  try {
    if (Platform.isWindows) {
      // En Windows la carpeta temporal es la de todo el sistema: solo las carpetas que crea WiFiDrop
      await for (final e in Directory.systemTemp.list(followLinks: false).handleError((_) {})) {
        final name = e.path.split(RegExp(r'[\\/]')).last.toLowerCase();
        if (e is Directory && (name.startsWith('wifidrop') || name.startsWith('wd_'))) {
          await cleaner.scanDir(own, e.path, olderThan: const Duration(hours: 1));
        }
      }
    } else {
      // Android: la caché es propia de la app
      await cleaner.scanDir(own, (await getTemporaryDirectory()).path, olderThan: const Duration(hours: 1));
    }
  } catch (_) {}
  if (serverThumbDir != null) await cleaner.scanDir(own, serverThumbDir!);
  cats.add(own);
  final part = CleanCategory('partial', 'Archivos a medio recibir',
      'Transferencias que se cortaron hace más de un día y ya no se van a retomar.');
  await cleaner.scanDir(part, appState.saveDir.path,
      olderThan: const Duration(days: 1), where: (p) => p.endsWith('.wifidrop-tmp'));
  cats.add(part);

  (int, int)? disk;
  var startup = <String>[];
  var android = <String, dynamic>{};
  if (Platform.isWindows) {
    cats.addAll(await cleaner.scanWindows(status: status));
    disk = await Cleaner.windowsDisk();
    startup = await Cleaner.windowsStartup();
  }
  if (Platform.isAndroid) {
    try {
      android = Map<String, dynamic>.from(await _ch.invokeMethod<Map>('cleanerStatus') ?? {});
    } catch (_) {}
    try {
      final st = await _ch.invokeMethod<Map>('deviceStatus');
      if (st != null) disk = ((st['free'] as num).toInt(), (st['total'] as num).toInt());
    } catch (_) {}
    if (android['allFiles'] == true) cats.addAll(await cleaner.scanAndroidStorage('${android['root']}', status: status));
  }
  return LocalScan(cleaner, cats, disk, startup, android);
}

/// Para mandar a otro equipo (sin la lista completa de archivos).
Map<String, dynamic> scanToJson(LocalScan s, String token) => {
      'token': token,
      'disk': s.disk == null ? null : [s.disk!.$1, s.disk!.$2],
      'startup': s.startup.length,
      'cats': [
        for (final c in s.cats)
          {
            'id': c.id,
            'title': c.title,
            'description': c.description,
            'review': c.review,
            'size': c.size,
            'count': c.count,
            'note': c.note,
            'custom': c.custom != null,
            'biggest': [for (final (p, sz) in c.biggest) [p.split(RegExp(r'[\\/]')).last, sz]],
          }
      ],
    };

/// Categoría armada con lo que mandó otro equipo (solo para mostrar).
CleanCategory categoryFromJson(Map m) {
  final c = CleanCategory('${m['id']}', '${m['title']}', '${m['description']}', review: m['review'] == true);
  c.size = (m['size'] as num).toInt();
  c.count = (m['count'] as num).toInt();
  c.note = m['note'] as String?;
  if (m['custom'] == true) c.custom = () async => 0; // marca: se limpia del otro lado
  for (final b in (m['biggest'] as List? ?? const [])) {
    c.files.add(('${(b as List)[0]}', (b[1] as num).toInt()));
  }
  return c;
}
