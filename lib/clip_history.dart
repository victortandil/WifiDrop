import 'state.dart';

/// Lo último copiado en este equipo y lo que llegó de los otros, para volver a pegarlo.
class ClipHistory {
  static final _store = JsonStore('portapapeles.json');

  /// {text, from (nombre o null = este equipo), at (ms), pin (bool)}
  static final List<Map<String, dynamic>> items = [];
  static const _max = 150;

  static Future<void> load() async {
    final j = await _store.load();
    if (j is List) items.addAll([for (final x in j) Map<String, dynamic>.from(x as Map)]);
  }

  static void add(String text, {String? from}) {
    final t = text.trim();
    if (t.isEmpty || t.length > 50000) return;
    final old = items.indexWhere((i) => i['text'] == text);
    var pin = false;
    if (old >= 0) pin = items.removeAt(old)['pin'] == true; // si ya estaba, sube arriba
    items.insert(0, {'text': text, 'from': from, 'at': DateTime.now().millisecondsSinceEpoch, 'pin': pin});
    // recortar sin perder los fijados
    while (items.length > _max) {
      final i = items.lastIndexWhere((x) => x['pin'] != true);
      if (i < 0) break;
      items.removeAt(i);
    }
    _save();
  }

  static void togglePin(Map<String, dynamic> it) {
    it['pin'] = it['pin'] != true;
    _save();
  }

  static void remove(Map<String, dynamic> it) {
    items.remove(it);
    _save();
  }

  /// Borra todo menos los fijados.
  static void clear() {
    items.removeWhere((i) => i['pin'] != true);
    _save();
  }

  static void _save() => _store.save(() => items);
}
