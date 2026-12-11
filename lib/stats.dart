import 'state.dart';

/// Estadísticas acumuladas (no dependen del historial, que se recorta a 300 elementos).
class UsageStats {
  static final _store = JsonStore('estadisticas.json');

  /// 'AAAA-MM-DD' → {sb: bytes enviados, sf: archivos enviados, rb: bytes recibidos, rf: archivos recibidos}
  static final Map<String, Map<String, int>> days = {};

  /// id → {name, sb, sf, rb, rf}
  static final Map<String, Map<String, dynamic>> devices = {};

  static String dayKey(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  static Future<void> load(AppState s) async {
    final j = await _store.load();
    if (j is Map) {
      for (final e in (j['days'] as Map? ?? {}).entries) {
        days['${e.key}'] = {for (final x in (e.value as Map).entries) '${x.key}': (x.value as num).toInt()};
      }
      for (final e in (j['devices'] as Map? ?? {}).entries) {
        devices['${e.key}'] = Map<String, dynamic>.from(e.value as Map);
      }
      return;
    }
    // Primera vez: arrancar con lo que hay en el historial
    for (final it in s.sent.reversed) {
      if (it.result == 'ok') _add(it.at, it.toId, it.toName, sent: true, bytes: it.size, files: it.files.length);
    }
    for (final it in s.inbox.reversed) {
      if (it.path != null) _add(it.at, it.from.id, it.from.name, sent: false, bytes: it.size, files: 1);
    }
    _save();
  }

  static void _add(DateTime at, String id, String name, {required bool sent, required int bytes, required int files}) {
    final d = days.putIfAbsent(dayKey(at), () => {'sb': 0, 'sf': 0, 'rb': 0, 'rf': 0});
    final dev = devices.putIfAbsent(id, () => {'name': name, 'sb': 0, 'sf': 0, 'rb': 0, 'rf': 0});
    dev['name'] = name;
    final b = sent ? 'sb' : 'rb', f = sent ? 'sf' : 'rf';
    d[b] = d[b]! + bytes;
    d[f] = d[f]! + files;
    dev[b] = (dev[b] as num).toInt() + bytes;
    dev[f] = (dev[f] as num).toInt() + files;
  }

  static void recordSent(Peer to, int bytes, int files) {
    _add(DateTime.now(), to.id, to.name, sent: true, bytes: bytes, files: files);
    _save();
  }

  static void recordReceived(Peer from, int bytes, int files) {
    _add(DateTime.now(), from.id, from.name, sent: false, bytes: bytes, files: files);
    _save();
  }

  static void _save() => _store.save(() => {'days': days, 'devices': devices});

  /// Totales desde hace [daysBack] días (null = todo).
  static Map<String, int> totals(int? daysBack) {
    final from = daysBack == null ? null : dayKey(DateTime.now().subtract(Duration(days: daysBack - 1)));
    final t = {'sb': 0, 'sf': 0, 'rb': 0, 'rf': 0};
    for (final e in days.entries) {
      if (from != null && e.key.compareTo(from) < 0) continue;
      for (final k in t.keys.toList()) {
        t[k] = t[k]! + (e.value[k] ?? 0);
      }
    }
    return t;
  }
}
