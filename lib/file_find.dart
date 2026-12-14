import 'dart:collection';
import 'dart:io';

/// Saca tildes y mayúsculas para comparar nombres ("Fotos Mamá" = "fotos mama").
String foldName(String s) {
  const from = 'áàäâãéèëêíìïîóòöôõúùüûñçÁÀÄÂÃÉÈËÊÍÌÏÎÓÒÖÔÕÚÙÜÛÑÇ';
  const to = 'aaaaaeeeeiiiiooooouuuuncAAAAAEEEEIIIIOOOOOUUUUNC';
  final b = StringBuffer();
  for (final ch in s.split('')) {
    final k = from.indexOf(ch);
    b.write(k >= 0 ? to[k] : ch);
  }
  return b.toString().toLowerCase();
}

/// Carpetas que no vale la pena recorrer (sistema, programas, cachés).
const _skip = {'node_modules', 'appdata', r'$recycle.bin', 'windows', 'program files', 'program files (x86)', 'programdata', '.git', '__pycache__', 'cache', 'temp', 'tmp'};

/// Busca archivos y carpetas cuyo nombre tenga todas las palabras de [query], dentro de [roots]
/// ({id, name, path}). Recorre a lo ancho, con tope de tiempo y de resultados para no colgar la PC.
Future<List<Map<String, dynamic>>> findFiles(List<Map<String, String>> roots, String query,
    {int maxResults = 300, Duration budget = const Duration(seconds: 8), int maxVisited = 200000}) async {
  final words = foldName(query).split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  if (words.isEmpty) return const [];
  final out = <Map<String, dynamic>>[];
  final watch = Stopwatch()..start();
  var visited = 0;
  // cola: (raíz, carpeta real, ruta relativa)
  final queue = Queue<(Map<String, String>, String, String)>.of([for (final r in roots) if ((r['path'] ?? '').isNotEmpty) (r, r['path']!, '')]);
  while (queue.isNotEmpty && out.length < maxResults && watch.elapsed < budget && visited < maxVisited) {
    final (root, dir, rel) = queue.removeFirst();
    try {
      await for (final e in Directory(dir).list(followLinks: false)) {
        visited++;
        final name = e.path.split(RegExp(r'[\\/]')).last;
        if (name.isEmpty || name.startsWith('.') || name.startsWith('~\$')) continue;
        final isDir = e is Directory;
        final childRel = rel.isEmpty ? name : '$rel/$name';
        final folded = foldName(name);
        if (words.every(folded.contains)) {
          try {
            final st = await e.stat();
            out.add({
              'share': root['id'],
              'shareName': root['name'],
              'path': childRel,
              'name': name,
              'dir': isDir,
              'size': isDir ? 0 : st.size,
              'mtime': st.modified.millisecondsSinceEpoch,
            });
          } catch (_) {}
          if (out.length >= maxResults) break;
        }
        if (isDir && !_skip.contains(folded)) queue.add((root, e.path, childRel));
        if (watch.elapsed > budget) break;
      }
    } catch (_) {
      // sin permiso o carpeta que desapareció: se sigue con la próxima
    }
  }
  // primero lo que coincide al principio del nombre, después lo más nuevo
  out.sort((a, b) {
    final sa = foldName('${a['name']}').startsWith(words.first) ? 0 : 1;
    final sb = foldName('${b['name']}').startsWith(words.first) ? 0 : 1;
    if (sa != sb) return sa - sb;
    return (b['mtime'] as int).compareTo(a['mtime'] as int);
  });
  return out;
}
