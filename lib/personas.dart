import 'dart:math';

/// Los personajes de la compu: cada uno juega a su manera.
/// [care]: qué tan cuidadoso es (0..1) · [lie]: qué tan mentiroso (0..1) · [aggr]: qué tan agresivo (0..1).
class Persona {
  final String name, emoji, blurb;
  final double care, lie, aggr;
  const Persona(this.name, this.emoji, this.blurb, {required this.care, required this.lie, required this.aggr});

  /// El de siempre, sin manías (para las pruebas y por si no hay personaje).
  static const normal = Persona('Compu', '🤖', 'Juega parejo.', care: .5, lie: .5, aggr: .5);

  static const all = [
    Persona('Don Ramón', '🧉', 'Cuidadoso y derecho: casi nunca miente.', care: .9, lie: .12, aggr: .2),
    Persona('La Tana', '💃', 'Mentirosa de primera: canta con cualquier cosa.', care: .4, lie: .9, aggr: .6),
    Persona('El Turco', '🎩', 'Agresivo: sube y apuesta fuerte.', care: .3, lie: .5, aggr: .95),
    Persona('Doña Rosa', '🌹', 'Prudente pero pícara: miente cuando menos lo esperás.', care: .8, lie: .45, aggr: .3),
    Persona('El Pibe', '🧢', 'Impulsivo: se tira sin pensar mucho.', care: .15, lie: .6, aggr: .8),
    Persona('Tío Beto', '🥸', 'Calculador: hace cuentas y juega parejo.', care: .65, lie: .3, aggr: .5),
    Persona('La Colorada', '🔥', 'Brava: agresiva y mentirosa.', care: .2, lie: .8, aggr: .9),
    Persona('Abuelo Tito', '👴', 'Muy cuidadoso: nunca miente ni arriesga.', care: 1, lie: 0, aggr: .1),
  ];

  /// Personaje de cada asiento de la compu, distinto para cada uno y siempre el mismo para la misma partida.
  /// [pick] (índice en [all], o -1) fija el del primer asiento de la compu.
  static Persona forSeat(int seed, int seat, List<bool> isCpu, {int pick = -1}) {
    if (seat < 0 || seat >= isCpu.length || !isCpu[seat]) return normal;
    final order = List.generate(all.length, (i) => i)..shuffle(Random(seed * 31 + 7));
    if (pick >= 0 && pick < all.length) {
      order.remove(pick);
      order.insert(0, pick);
    }
    final k = [for (var s = 0; s < seat; s++) if (isCpu[s]) s].length;
    return all[order[k % order.length]];
  }

  /// Multiplicador de faroles/mentiras: de 0,3 (nunca) a 2 (siempre).
  double get bluffMul => .3 + 1.7 * lie;
}
