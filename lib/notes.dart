import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'main.dart';
import 'notifier.dart';
import 'schedule.dart';
import 'state.dart';

/// Notas compartidas tipo «post-it» clavadas en la pantalla principal.
/// Todos los equipos las ven y cualquiera las puede mover, editar, responder o borrar.
/// Se sincronizan entre equipos: gana el cambio más nuevo de cada nota.
class Notes {
  static final _store = JsonStore('notas.json');
  static final Map<String, Map<String, dynamic>> _all = {};

  /// Cambia cada vez que cambia alguna nota (la pantalla lo escucha).
  static final ValueNotifier<int> version = ValueNotifier(0);
  static Timer? _timer;
  static final Map<String, int> _pushed = {}; // equipo → hasta qué cambio ya le mandé
  static final Map<String, DateTime> _pushedAt = {};
  /// Notas de las que ya se avisó (al abrir la app, todas las que ya estaban).
  static final Set<String> _notified = {};

  static const colors = [0xFFFFF176, 0xFFFFB74D, 0xFFF48FB1, 0xFF81D4FA, 0xFFA5D6A7, 0xFFCE93D8, 0xFFFFFFFF, 0xFFB0BEC5];
  static const fonts = ['normal', 'mano', 'marcador', 'clasica', 'maquina'];

  /// Estilos de papel de la nota.
  static const styles = [
    'postit', 'renglones', 'cuadros', 'ondulada', 'marco', 'dulce', 'madera', //
    'historieta', 'cupon', 'doble', 'polaroid', 'espiral', 'arrancada', 'doblada', 'cinta', 'pizarra', 'pizarrab', //
    'kraft', 'liston', 'pastilla', 'etiqueta', 'globo', 'nube', 'pergamino', 'neon', 'vidrio', 'estampilla',
  ];
  static const styleNames = {
    'postit': 'Papelito', 'renglones': 'Con renglones', 'cuadros': 'Cuadriculada', 'ondulada': 'Ondulada', 'marco': 'Marco dorado',
    'dulce': 'Marco dulce', 'madera': 'Madera', 'historieta': 'Historieta', 'cupon': 'Cupón', 'doble': 'Doble línea',
    'polaroid': 'Foto instantánea', 'espiral': 'Cuaderno', 'arrancada': 'Hoja arrancada', 'doblada': 'Esquina doblada',
    'cinta': 'Con cinta', 'pizarra': 'Pizarra', 'pizarrab': 'Pizarra blanca', 'kraft': 'Cartón', 'liston': 'Cartel con listón',
    'pastilla': 'Pastilla', 'etiqueta': 'Etiqueta', 'globo': 'Globo', 'nube': 'Nube', 'pergamino': 'Pergamino', 'neon': 'Neón',
    'vidrio': 'Vidrio', 'estampilla': 'Estampilla',
  };
  static const fontNames = {'normal': 'Normal', 'mano': 'A mano', 'marcador': 'Marcador', 'clasica': 'Clásica', 'maquina': 'Máquina'};

  /// Las notas visibles, de abajo hacia arriba (la última tocada queda arriba).
  static bool _expired(Map<String, dynamic> n) {
    final e = (n['expireAt'] as num?)?.toInt() ?? 0;
    return e > 0 && DateTime.now().millisecondsSinceEpoch >= e;
  }

  static List<Map<String, dynamic>> get visible {
    final l = [for (final n in _all.values) if (n['deleted'] != true && !_expired(n)) n];
    l.sort((a, b) => ((a['z'] as num?) ?? 0).compareTo((b['z'] as num?) ?? 0));
    return l;
  }

  static int get _stamp => max(DateTime.now().millisecondsSinceEpoch, _all.values.fold<int>(0, (a, n) => max(a, (n['at'] as num).toInt() + 1)));
  static int get _maxZ => _all.values.fold<int>(0, (a, n) => max(a, ((n['z'] as num?) ?? 0).toInt()));

  /// Si las notas se ven en la pantalla principal (cada equipo elige).
  static final ValueNotifier<bool> shown = ValueNotifier(true);
  static Future<void> setShown(bool v) async {
    shown.value = v;
    try {
      (await SharedPreferences.getInstance()).setBool('notesShown', v);
    } catch (_) {}
  }

  static Future<void> load() async {
    try {
      shown.value = (await SharedPreferences.getInstance()).getBool('notesShown') ?? true;
    } catch (_) {}
    final j = await _store.load();
    if (j is List) {
      for (final x in j) {
        final n = x is Map ? _clean(x) : null;
        if (n == null) continue;
        _all['${n['id']}'] = n;
        if ('${n['text'] ?? ''}'.trim().isNotEmpty) _notified.add('${n['id']}');
      }
    }
    _purge();
    version.value++;
    try {
      _fired.addAll((await SharedPreferences.getInstance()).getStringList('notesFired') ?? const []);
    } catch (_) {}
    _timer ??= Timer.periodic(const Duration(seconds: 20), (_) {
      checkTimers();
      syncAll();
    });
    Future.delayed(const Duration(seconds: 6), checkTimers);
    Future.delayed(const Duration(seconds: 4), syncAll);
  }

  static void _save() {
    _store.save(() => _all.values.toList());
    version.value++;
  }

  /// Las borradas se recuerdan 30 días (para que no "revivan" desde otro equipo) y después se olvidan.
  static void _purge() {
    final limit = DateTime.now().millisecondsSinceEpoch - 30 * 24 * 3600 * 1000;
    _all.removeWhere((_, n) => n['deleted'] == true && (n['at'] as num) < limit);
  }

  static Map<String, dynamic> create({double x = .1, double y = .1, Map<String, dynamic> fields = const {}}) {
    final r = Random();
    final id = '${DateTime.now().microsecondsSinceEpoch}-${r.nextInt(1 << 30)}';
    final n = <String, dynamic>{
      'id': id,
      'text': '',
      'color': colors[r.nextInt(5)],
      'font': 'mano',
      'size': 18.0,
      'bold': false,
      'italic': false,
      'under': false,
      'x': x,
      'y': y,
      'rot': (r.nextDouble() - .5) * .08,
      'by': appState.me.name,
      'editedBy': appState.me.name,
      'at': _stamp,
      'z': _maxZ + 1,
      'replies': <Map<String, dynamic>>[],
      'deleted': false,
      ...fields,
    };
    if ('${n['text'] ?? ''}'.trim().isNotEmpty) _notified.add(id);
    _all[id] = n;
    _changed();
    return n;
  }

  /// Cambia campos de una nota (mover, editar, estilo…).
  static void update(String id, Map<String, dynamic> changes, {bool toTop = false}) {
    final n = _all[id];
    if (n == null) return;
    n.addAll(changes);
    if ('${n['text'] ?? ''}'.trim().isNotEmpty) _notified.add(id);
    if (toTop) n['z'] = _maxZ + 1;
    n['at'] = _stamp;
    n['editedBy'] = appState.me.name;
    _changed();
  }

  static void reply(String id, String text) {
    final n = _all[id];
    if (n == null || text.trim().isEmpty) return;
    final list = [for (final r in (n['replies'] as List? ?? const [])) Map<String, dynamic>.from(r as Map)];
    list.add({'by': appState.me.name, 'text': text.trim(), 'at': DateTime.now().millisecondsSinceEpoch});
    update(id, {'replies': list});
  }

  static void delete(String id) => update(id, {'deleted': true});

  static void _changed() {
    _save();
    syncAll();
    Scheduled.rearm();
  }

  // ---------------- recordatorios y vencimientos ----------------
  static final Set<String> _fired = {}; // "id@hora" de los recordatorios ya avisados en este equipo

  /// La próxima hora de recordatorio pendiente (para la alarma de Android), o 0.
  static int get nextReminder {
    var best = 0;
    for (final n in _all.values) {
      if (n['deleted'] == true || _expired(n)) continue;
      final at = (n['remindAt'] as num?)?.toInt() ?? 0;
      if (at <= 0 || _fired.contains('${n['id']}@$at')) continue;
      if (best == 0 || at < best) best = at;
    }
    final exp = _all.values
        .where((n) => n['deleted'] != true && ((n['expireAt'] as num?)?.toInt() ?? 0) > 0)
        .map((n) => (n['expireAt'] as num).toInt());
    for (final e in exp) {
      if (best == 0 || e < best) best = e;
    }
    return best;
  }

  /// Avisa los recordatorios que ya llegaron y despega las notas vencidas. Lo hace cada equipo.
  static Future<void> checkTimers() async {
    final now = DateTime.now().millisecondsSinceEpoch;
    var firedNew = false;
    for (final n in _all.values.toList()) {
      if (n['deleted'] == true) continue;
      final id = '${n['id']}';
      if (_expired(n)) {
        update(id, {'deleted': true});
        continue;
      }
      final at = (n['remindAt'] as num?)?.toInt() ?? 0;
      if (at > 0 && at <= now && !_fired.contains('$id@$at')) {
        _fired.add('$id@$at');
        firedNew = true;
        final text = '${n['text'] ?? ''}'.trim();
        Notifier.showAlways('⏰ Recordatorio de una nota', text.length > 140 ? '${text.substring(0, 140)}…' : text);
        version.value++;
      }
    }
    if (firedNew) {
      try {
        final keep = _fired.toList();
        (await SharedPreferences.getInstance()).setStringList('notesFired', keep.length > 300 ? keep.sublist(keep.length - 300) : keep);
      } catch (_) {}
      Scheduled.rearm();
    }
  }

  /// ¿Ya sonó el recordatorio de esta nota en este equipo?
  static bool reminded(Map<String, dynamic> n) {
    final at = (n['remindAt'] as num?)?.toInt() ?? 0;
    return at > 0 && _fired.contains('${n['id']}@$at');
  }

  /// Junta notas que llegan de otro equipo: de cada una queda la versión más nueva.
  /// Deja una nota que llegó de afuera con los tipos correctos (si viene rota, se descarta).
  static Map<String, dynamic>? _clean(Map x) {
    try {
      double d(Object? v, double def) => v is num ? v.toDouble() : def;
      int i(Object? v) => v is num ? v.toInt() : 0;
      final n = Map<String, dynamic>.from(x);
      if (n['id'] is! String || n['at'] is! num) return null;
      n['text'] = '${n['text'] ?? ''}';
      n['by'] = '${n['by'] ?? ''}';
      n['editedBy'] = '${n['editedBy'] ?? n['by']}';
      n['x'] = d(n['x'], .1).clamp(0.0, 1.0);
      n['y'] = d(n['y'], .1).clamp(0.0, 1.0);
      n['rot'] = d(n['rot'], 0).clamp(-.2, .2);
      n['size'] = d(n['size'], 18).clamp(10.0, 40.0);
      n['color'] = n['color'] is num ? i(n['color']) : colors.first;
      n['z'] = i(n['z']);
      n['remindAt'] = i(n['remindAt']);
      n['expireAt'] = i(n['expireAt']);
      for (final k in ['bold', 'italic', 'under', 'deleted']) {
        n[k] = n[k] == true;
      }
      if (!fonts.contains(n['font'])) n['font'] = 'normal';
      if (!styles.contains(n['style'])) n['style'] = 'postit';
      if (!const ['auto', 'red', 'blue', 'gold'].contains(n['ribbon'])) n['ribbon'] = 'auto'; // color del listón
      // transparencia del papel: de la mitad (0.5) a nada (1)
      n['alpha'] = n['alpha'] is num ? (n['alpha'] as num).toDouble().clamp(.5, 1.0).toDouble() : 1.0;
      n['replies'] = [
        for (final r in (n['replies'] is List ? n['replies'] as List : const []))
          if (r is Map) {'by': '${r['by'] ?? ''}', 'text': '${r['text'] ?? ''}', 'at': i(r['at'])}
      ];
      return n;
    } catch (_) {
      return null;
    }
  }

  static bool merge(List<dynamic> incoming) {
    var changed = false;
    for (final x in incoming) {
      if (x is! Map) continue;
      final n = _clean(x);
      if (n == null) continue;
      final id = '${n['id'] ?? ''}';
      if (id.isEmpty || n['at'] is! num) continue;
      final cur = _all[id];
      final newer = cur == null ||
          (n['at'] as num) > (cur['at'] as num) ||
          ((n['at'] as num) == (cur['at'] as num) && '${n['editedBy']}'.compareTo('${cur['editedBy']}') > 0);
      if (newer) {
        _all[id] = n;
        changed = true;
        _maybeNotify(n, cur);
      }
    }
    if (changed) {
      _purge();
      _save();
    }
    return changed;
  }

  /// Aviso en este equipo cuando llega una nota nueva (en cuanto tiene texto) o una respuesta.
  static void _maybeNotify(Map<String, dynamic> n, Map<String, dynamic>? before) {
    if (n['deleted'] == true) return;
    final id = '${n['id']}';
    final text = '${n['text'] ?? ''}'.trim();
    final me = appState.me.name;
    if (text.isNotEmpty && !_notified.contains(id)) {
      _notified.add(id);
      if ('${n['by']}' != me) Notifier.showAlways('📌 Nota nueva de ${n['by']}', text.length > 120 ? '${text.substring(0, 120)}…' : text);
      return;
    }
    final now = (n['replies'] as List? ?? const []);
    final was = (before?['replies'] as List? ?? const []);
    if (now.length > was.length && now.last is Map) {
      final r = now.last as Map;
      if ('${r['by']}' != me) Notifier.showAlways('💬 ${r['by']} respondió una nota', '${r['text']}');
    }
  }

  static List<Map<String, dynamic>> get all => _all.values.toList();
  static int get _latest => _all.values.fold<int>(0, (a, n) => max(a, (n['at'] as num).toInt()));

  /// Manda las notas a los equipos que las entienden; la respuesta trae las de ellos.
  static bool _syncing = false, _again = false;

  static Future<void> syncAll() async {
    // una sola sincronización a la vez; si piden otra mientras tanto, se hace al terminar
    if (_syncing) {
      _again = true;
      return;
    }
    _syncing = true;
    try {
      do {
        _again = false;
        await _syncOnce();
      } while (_again);
    } finally {
      _syncing = false;
    }
  }

  static Future<void> _syncOnce() async {
    final latest = _latest;
    final now = DateTime.now();
    for (final p in appState.peerList) {
      if (p.web || !p.has('notes')) continue;
      final fresh = (_pushed[p.id] ?? -1) >= latest && now.difference(_pushedAt[p.id] ?? DateTime(2000)).inSeconds < 90;
      if (fresh) continue;
      _pushedAt[p.id] = now;
      final theirs = await client.syncNotes(p, all);
      if (theirs != null) {
        _pushed[p.id] = latest;
        merge(theirs);
      }
    }
  }
}
