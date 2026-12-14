import 'package:shared_preferences/shared_preferences.dart';

/// Lo que la compu recuerda de cómo juega la persona de este equipo, entre partidas.
/// Cada juego guarda unos contadores (por ejemplo, cuántas veces subió y perdió).
class PlayerMemory {
  PlayerMemory(this.key, this.size);
  final String key;
  final int size;
  List<int> base = const []; // lo que se sabía al empezar esta partida
  Object? _game;

  Future<List<int>> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      final v = [for (final x in p.getStringList(key) ?? const <String>[]) int.tryParse(x) ?? 0];
      if (v.length != size) return List.filled(size, 0);
      // lo más reciente pesa más: si ya hay mucho, se achica a la mitad
      final big = v[0] > 40 || (size > 2 && v[2] > 60);
      return big ? [for (final x in v) x ~/ 2] : v;
    } catch (_) {
      return List.filled(size, 0);
    }
  }

  /// Se engancha a una partida: le pasa lo que se sabía (si es una partida retomada,
  /// descuenta lo que ya traía para no contarlo dos veces).
  Future<void> bind(Object game, List<int> current, void Function(List<int>) setPrior, {bool resumed = false}) async {
    _game = null;
    final v = await load();
    base = resumed ? [for (var k = 0; k < size; k++) (v[k] - current[k]).clamp(0, 1 << 30)] : v;
    _game = game;
    setPrior(List.of(base));
  }

  Future<void> save(Object game, List<int> current) async {
    if (!identical(game, _game) || base.length != size) return;
    try {
      final p = await SharedPreferences.getInstance();
      await p.setStringList(key, [for (var k = 0; k < size; k++) '${base[k] + current[k]}']);
    } catch (_) {}
  }

  Future<void> clear() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.remove(key);
    } catch (_) {}
  }
}
