import 'state.dart';

/// Grupos guardados de equipos ("Familia", "Oficina"...) para mandar a todos con un toque.
class Groups {
  static final _store = JsonStore('grupos.json');

  /// {id, name, members: [ids], names: {id: nombre}}
  static final List<Map<String, dynamic>> items = [];

  static Future<void> load() async {
    final j = await _store.load();
    if (j is List) items.addAll([for (final x in j) Map<String, dynamic>.from(x as Map)]);
  }

  static List<String> members(Map<String, dynamic> g) => [for (final m in g['members'] as List) '$m'];

  static void save(String name, List<Peer> peers) {
    final existing = items.where((g) => '${g['name']}'.toLowerCase() == name.toLowerCase()).firstOrNull;
    final data = {
      'name': name,
      'members': [for (final p in peers) p.id],
      'names': {for (final p in peers) p.id: p.name},
    };
    if (existing != null) {
      existing.addAll(data);
    } else {
      items.add({'id': DateTime.now().microsecondsSinceEpoch.toString(), ...data});
    }
    _store.save(() => items);
  }

  static void rename(Map<String, dynamic> g, String name) {
    g['name'] = name;
    _store.save(() => items);
  }

  static void remove(Map<String, dynamic> g) {
    items.remove(g);
    _store.save(() => items);
  }
}
