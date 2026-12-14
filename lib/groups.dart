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
      'names': {for (final p in peers) p.id: p.realName},
    };
    if (existing != null) {
      existing.addAll(data);
    } else {
      items.add({'id': DateTime.now().microsecondsSinceEpoch.toString(), ...data});
    }
    _store.save(() => items);
  }

  static Map<String, dynamic>? byId(String id) => items.where((g) => g['id'] == id).firstOrNull;

  /// Grupo que llegó de otro equipo (chat grupal): crearlo o actualizar sus miembros.
  static void ensure(String id, String name, List<(String, String)> members) {
    final data = {
      'name': name,
      'members': [for (final (mid, _) in members) mid],
      'names': {for (final (mid, n) in members) mid: n},
    };
    final g = byId(id);
    if (g == null) {
      items.add({'id': id, ...data});
    } else {
      g.addAll(data);
    }
    _store.save(() => items);
  }

  /// Datos que viajan con cada mensaje grupal (incluye a quien lo manda).
  static Map<String, dynamic> wire(Map<String, dynamic> g, String myId, String myName) => {
        'id': g['id'],
        'name': g['name'],
        'members': [
          {'id': myId, 'name': myName},
          for (final id in members(g)) {'id': id, 'name': '${(g['names'] as Map?)?[id] ?? id}'},
        ],
      };

  static void rename(Map<String, dynamic> g, String name) {
    g['name'] = name;
    _store.save(() => items);
  }

  static void remove(Map<String, dynamic> g) {
    items.remove(g);
    _store.save(() => items);
  }
}
