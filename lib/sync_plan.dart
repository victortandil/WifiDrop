/// Decide qué copiar al sincronizar dos carpetas. Lógica pura (se prueba en la compilación).
///
/// Reglas:
/// - Nunca borra nada.
/// - Si un archivo falta de un lado, se copia (según el sentido elegido).
/// - Si está en los dos y difiere, gana el más nuevo (con 2 s de tolerancia, por la
///   precisión de fechas de algunos sistemas de archivos).
/// - Si tienen el mismo tamaño y fechas casi iguales, se considera igual.
library;

class FileInfo {
  final int size;
  final int mtime; // milisegundos
  const FileInfo(this.size, this.mtime);
}

enum SyncDir { upload, download }

class SyncAction {
  final String rel; // ruta relativa con "/"
  final SyncDir dir;
  final int size;
  final int mtime; // fecha del archivo de origen (se copia al destino)
  const SyncAction(this.rel, this.dir, this.size, this.mtime);
  @override
  String toString() => '${dir == SyncDir.upload ? '↑' : '↓'} $rel';
}

const _tolerance = 2000;

/// [mode]: 'up' (de acá para allá), 'down' (de allá para acá) o 'both'.
List<SyncAction> planSync(Map<String, FileInfo> local, Map<String, FileInfo> remote, String mode) {
  final up = mode == 'up' || mode == 'both';
  final down = mode == 'down' || mode == 'both';
  final out = <SyncAction>[];
  final keys = {...local.keys, ...remote.keys}.toList()..sort();
  for (final k in keys) {
    final l = local[k];
    final r = remote[k];
    if (l != null && r == null) {
      if (up) out.add(SyncAction(k, SyncDir.upload, l.size, l.mtime));
    } else if (l == null && r != null) {
      if (down) out.add(SyncAction(k, SyncDir.download, r.size, r.mtime));
    } else if (l != null && r != null) {
      final diff = l.mtime - r.mtime;
      final same = l.size == r.size && diff.abs() <= _tolerance;
      if (same) continue;
      if (diff > _tolerance) {
        if (up) out.add(SyncAction(k, SyncDir.upload, l.size, l.mtime));
      } else if (diff < -_tolerance) {
        if (down) out.add(SyncAction(k, SyncDir.download, r.size, r.mtime));
      }
      // mismas fechas pero distinto tamaño: no se sabe cuál es el bueno → no se toca
    }
  }
  return out;
}
