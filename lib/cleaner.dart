import 'dart:convert';
import 'dart:io';

/// Un grupo de archivos que se puede limpiar (temporales, caché, papelera...).
class CleanCategory {
  final String id, title, description;
  final bool review; // hay que mirarlos antes (no se marcan solos)
  bool selected;
  int size = 0;
  int count = 0;
  final List<(String, int)> files = []; // ruta y tamaño
  String? note; // aviso (ej. "cerrá el navegador")
  /// Limpieza especial (ej. vaciar la papelera de Windows): devuelve bytes liberados.
  Future<int> Function()? custom;

  CleanCategory(this.id, this.title, this.description, {this.review = false}) : selected = !review;

  /// Los más grandes, para mostrar.
  List<(String, int)> get biggest => ([...files]..sort((a, b) => b.$2.compareTo(a.$2))).take(8).toList();
}

class CleanResult {
  int freed = 0, deleted = 0, busy = 0;
}

/// Busca y borra archivos de forma segura: nunca sigue accesos directos/enlaces, respeta exclusiones
/// y saltea los que están en uso.
class Cleaner {
  /// Rutas que no se tocan nunca (envíos pendientes/programados que esperan esos archivos).
  final Set<String> keep;
  Cleaner({Set<String>? keep}) : keep = {for (final k in keep ?? const <String>{}) _norm(k)};

  static String _norm(String p) => Platform.isWindows ? p.toLowerCase().replaceAll('/', '\\') : p;

  /// Agrega a [c] los archivos de [dir] que cumplan las condiciones.
  Future<void> scanDir(
    CleanCategory c,
    String dir, {
    Duration? olderThan,
    bool Function(String path)? where,
    bool recursive = true,
    int? minSize,
  }) async {
    final d = Directory(dir);
    if (!await d.exists()) return;
    final limit = olderThan == null ? null : DateTime.now().subtract(olderThan);
    try {
      await for (final e in d.list(recursive: recursive, followLinks: false).handleError((_) {})) {
        if (e is! File) continue;
        final path = e.path;
        if (keep.contains(_norm(path))) continue;
        if (where != null && !where(path)) continue;
        try {
          final st = await e.stat();
          if (limit != null && st.modified.isAfter(limit)) continue;
          if (minSize != null && st.size < minSize) continue;
          c.files.add((path, st.size));
          c.size += st.size;
          c.count++;
        } catch (_) {}
      }
    } catch (_) {}
  }

  /// Borra lo elegido. Los que están en uso se saltean (es normal en temporales).
  Future<CleanResult> clean(Iterable<CleanCategory> cats, {void Function(double)? onProgress}) async {
    final r = CleanResult();
    final list = cats.where((c) => c.selected).toList();
    final total = list.fold<int>(0, (a, c) => a + c.files.length + (c.custom != null ? 1 : 0));
    var done = 0;
    final dirs = <String>{};
    for (final c in list) {
      if (c.custom != null) {
        try {
          r.freed += await c.custom!();
        } catch (_) {}
        done++;
        onProgress?.call(total == 0 ? 1 : done / total);
      }
      for (final (path, size) in c.files) {
        if (keep.contains(_norm(path))) continue;
        try {
          await File(path).delete();
          r.freed += size;
          r.deleted++;
          dirs.add(File(path).parent.path);
        } catch (_) {
          r.busy++;
        }
        done++;
        if (done % 50 == 0) onProgress?.call(total == 0 ? 1 : done / total);
      }
    }
    // carpetas que quedaron vacías (solo las que se vaciaron ahora)
    for (final d in dirs.toList()..sort((a, b) => b.length.compareTo(a.length))) {
      try {
        final dd = Directory(d);
        if (await dd.list().isEmpty) await dd.delete();
      } catch (_) {}
    }
    onProgress?.call(1);
    return r;
  }

  // ---------------- Windows ----------------

  static String? env(String k) => Platform.environment[k];

  static Future<String> ps(String script) async {
    try {
      final r = await Process.run('powershell', ['-NoProfile', '-NonInteractive', '-Command', script],
          stdoutEncoding: utf8, stderrEncoding: utf8);
      return '${r.stdout}'.trim();
    } catch (_) {
      return '';
    }
  }

  /// Categorías de Windows (sin pedir permisos de administrador).
  Future<List<CleanCategory>> scanWindows({void Function(String)? status}) async {
    final out = <CleanCategory>[];
    final local = env('LOCALAPPDATA') ?? '';
    final temp = env('TEMP') ?? '$local\\Temp';
    final user = env('USERPROFILE') ?? '';

    status?.call('Archivos temporales…');
    final t = CleanCategory('temp', 'Archivos temporales',
        'Los que dejan los programas al instalar o trabajar. Solo los de hace más de un día.');
    // (las carpetas de WiFiDrop van en su propia categoría)
    await scanDir(t, temp,
        olderThan: const Duration(days: 1),
        where: (p) => !RegExp(r'[\\/](wifidrop|wd_)[^\\/]*[\\/]', caseSensitive: false).hasMatch(p));
    out.add(t);

    status?.call('Papelera de reciclaje…');
    final rb = CleanCategory('bin', 'Papelera de reciclaje', 'Lo que borraste y sigue ocupando lugar.');
    final size = int.tryParse(await ps(r'$s=0; (New-Object -ComObject Shell.Application).NameSpace(10).Items() | '
            r'ForEach-Object { $s += [int64]$_.ExtendedProperty("Size") }; $s')) ??
        0;
    rb.size = size;
    rb.count = size > 0 ? 1 : 0;
    rb.custom = () async {
      await ps('Clear-RecycleBin -Force -ErrorAction SilentlyContinue');
      return size;
    };
    out.add(rb);

    status?.call('Caché de navegadores…');
    final br = CleanCategory('browsers', 'Caché de navegadores',
        'Copias de páginas web (Chrome, Edge, Firefox). Se vuelven a bajar solas; no borra contraseñas ni historial.');
    br.note = 'Conviene cerrar los navegadores antes: lo que estén usando no se puede borrar.';
    for (final base in ['$local\\Google\\Chrome\\User Data', '$local\\Microsoft\\Edge\\User Data',
      '$local\\BraveSoftware\\Brave-Browser\\User Data']) {
      final b = Directory(base);
      if (!await b.exists()) continue;
      await for (final prof in b.list(followLinks: false).handleError((_) {})) {
        if (prof is! Directory) continue;
        for (final sub in ['Cache', 'Code Cache', 'GPUCache', 'Service Worker\\CacheStorage']) {
          await scanDir(br, '${prof.path}\\$sub');
        }
      }
    }
    final ff = Directory('$local\\Mozilla\\Firefox\\Profiles');
    if (await ff.exists()) {
      await for (final prof in ff.list(followLinks: false).handleError((_) {})) {
        if (prof is Directory) await scanDir(br, '${prof.path}\\cache2');
      }
    }
    out.add(br);

    status?.call('Informes de errores…');
    final er = CleanCategory('errors', 'Informes de errores', 'Volcados e informes que Windows guarda cuando un programa falla.');
    await scanDir(er, '$local\\CrashDumps');
    await scanDir(er, '$local\\Microsoft\\Windows\\WER');
    out.add(er);

    status?.call('Descargas…');
    final dl = CleanCategory('installers', 'Instaladores viejos en Descargas',
        'Programas que ya instalaste (.exe, .msi) bajados hace más de un mes. Revisalos antes.',
        review: true);
    await scanDir(dl, '$user\\Downloads',
        olderThan: const Duration(days: 30), where: (p) => RegExp(r'\.(exe|msi|msix)$', caseSensitive: false).hasMatch(p));
    out.add(dl);

    final big = CleanCategory('big', 'Archivos grandes en Descargas', 'De más de 200 MB. Revisalos antes.', review: true);
    await scanDir(big, '$user\\Downloads', minSize: 200 * 1024 * 1024);
    out.add(big);
    return out;
  }

  /// Programas que arrancan con Windows (lo que más demora el inicio).
  static Future<List<String>> windowsStartup() async {
    final j = await ps('Get-CimInstance Win32_StartupCommand | Select-Object -ExpandProperty Name | ConvertTo-Json');
    try {
      final v = jsonDecode(j);
      return v is List ? [for (final x in v) '$x'] : (v == null ? <String>[] : ['$v']);
    } catch (_) {
      return [];
    }
  }

  /// Espacio en el disco del sistema: (libre, total).
  static Future<(int, int)?> windowsDisk() async {
    final j = await ps(r'$d = Get-PSDrive -Name ($env:SystemDrive.TrimEnd(":")); "$($d.Free) $($d.Used)"');
    final p = j.split(' ');
    if (p.length != 2) return null;
    final free = int.tryParse(p[0]), used = int.tryParse(p[1]);
    if (free == null || used == null) return null;
    return (free, free + used);
  }

  // ---------------- Android (con acceso a archivos) ----------------

  Future<List<CleanCategory>> scanAndroidStorage(String root, {void Function(String)? status}) async {
    final out = <CleanCategory>[];
    status?.call('Miniaturas viejas…');
    final th = CleanCategory('thumbs', 'Miniaturas guardadas por Android',
        'Copias chiquitas de tus fotos (carpeta .thumbnails). Se regeneran solas cuando hacen falta.');
    await scanDir(th, '$root/DCIM/.thumbnails');
    await scanDir(th, '$root/Pictures/.thumbnails');
    out.add(th);

    status?.call('Instaladores…');
    final apk = CleanCategory('apks', 'Instaladores de apps (APK)',
        'Archivos .apk en Descargas: si la app ya está instalada no hacen falta. Revisalos antes.',
        review: true);
    await scanDir(apk, '$root/Download', where: (p) => p.toLowerCase().endsWith('.apk'));
    out.add(apk);

    status?.call('Archivos grandes…');
    final big = CleanCategory('big', 'Archivos grandes en Descargas', 'De más de 100 MB. Revisalos antes.', review: true);
    await scanDir(big, '$root/Download', minSize: 100 * 1024 * 1024, where: (p) => !p.toLowerCase().endsWith('.apk'));
    out.add(big);

    status?.call('Restos de otras apps…');
    final junk = CleanCategory('junk', 'Registros y temporales sueltos',
        'Archivos .log, .tmp y similares que dejan algunas apps en el almacenamiento.');
    await scanDir(junk, root,
        where: (p) =>
            RegExp(r'\.(log|tmp|temp|bak|dmp)$', caseSensitive: false).hasMatch(p) &&
            !p.contains('/Android/') &&
            !p.contains('/DCIM/Camera/'));
    out.add(junk);
    return out;
  }
}
