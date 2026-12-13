import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Los juegos usados hace poco, el más reciente primero (se guarda en el equipo).
class RecentGames {
  static const _key = 'games_recent';
  static final ValueNotifier<List<String>> order = ValueNotifier(const []);
  static bool _loaded = false;

  static Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final p = await SharedPreferences.getInstance();
      final saved = p.getStringList(_key) ?? const [];
      // si ya se marcó alguno mientras cargaba, ese va primero
      order.value = [...order.value, for (final t in saved) if (!order.value.contains(t)) t];
    } catch (_) {}
  }

  /// Anota que se acaba de abrir este juego.
  static Future<void> mark(String? type) async {
    if (type == null || type.isEmpty) return;
    order.value = [type, for (final t in order.value) if (t != type) t];
    try {
      final p = await SharedPreferences.getInstance();
      await p.setStringList(_key, order.value);
    } catch (_) {}
  }

  /// Ordena [types]: primero los últimos jugados; los nunca jugados quedan en su orden original.
  static List<T> sort<T>(List<T> items, String Function(T) typeOf) {
    final o = order.value;
    final idx = {for (var i = 0; i < items.length; i++) items[i]: i};
    int rank(T x) {
      final k = o.indexOf(typeOf(x));
      return k < 0 ? 1 << 20 : k;
    }

    return List.of(items)..sort((a, b) => rank(a) != rank(b) ? rank(a) - rank(b) : idx[a]! - idx[b]!);
  }
}
