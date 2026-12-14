import 'dart:math';

/// Generala (reglas argentinas), de 1 a 4 jugadores.
/// Cada turno: hasta 3 tiros de 5 dados; entre tiro y tiro se guardan los que se quieran.
/// Después se anota en una casilla libre (o se tacha con 0).
/// Casillas: 1 a 6 (la suma de ese número), Escalera 20, Full 30, Póker 40, Generala 50 y
/// Doble generala 100. Si sale en el primer tiro («servida»): Escalera 25, Full 35, Póker 45,
/// y la Generala servida gana la partida. La Doble generala solo se anota si ya se anotó la Generala.
/// Escaleras: 1-2-3-4-5, 2-3-4-5-6 y (si [alAs]) 3-4-5-6-1.
/// Jugadas: [0, guardados (máscara), d1..d5] un tiro · [1, casilla] anotar.
class Generala {
  static const cats = 11;
  static const names = ['1', '2', '3', '4', '5', '6', 'Escalera', 'Full', 'Póker', 'Generala', 'Doble generala'];
  static const escalera = 6, full = 7, poker = 8, generala = 9, doble = 10;
  final int players;
  final bool alAs;
  late final List<List<int?>> table;
  int turn = 0, throws = 0;
  List<int> dice = [1, 2, 3, 4, 5];
  int held = 0; // máscara de los guardados en el último tiro
  int? winner;
  bool servidaWin = false;
  int lastCat = -1, lastPts = 0, lastSeat = -1;
  final List<List<int>> history = [];
  final List<int> movers = [];

  Generala(this.players, {this.alAs = true}) {
    table = List.generate(players, (_) => List<int?>.filled(cats, null));
  }

  bool get over => winner != null;
  bool get servida => throws == 1;
  int total(int s) => table[s].fold<int>(0, (a, v) => a + (v ?? 0));
  bool get tableFull => table.every((t) => t.every((v) => v != null));

  static List<int> counts(List<int> d) {
    final c = List.filled(7, 0);
    for (final x in d) {
      c[x]++;
    }
    return c;
  }

  bool isEscalera(List<int> d) {
    final s = d.toSet();
    if (s.length != 5) return false;
    final l = s.toList()..sort();
    if (l.join() == '12345' || l.join() == '23456') return true;
    return alAs && l.join() == '13456';
  }

  /// Puntos que daría anotar [cat] con estos dados (sin mirar si la casilla está libre).
  int scoreFor(int seat, int cat, List<int> d, {bool? serv}) {
    final sv = serv ?? servida;
    final c = counts(d);
    if (cat < 6) return c[cat + 1] * (cat + 1);
    final mx = c.reduce(max);
    switch (cat) {
      case escalera:
        return isEscalera(d) ? (sv ? 25 : 20) : 0;
      case full:
        return c.contains(3) && c.contains(2) ? (sv ? 35 : 30) : 0;
      case poker:
        return mx >= 4 ? (sv ? 45 : 40) : 0;
      case generala:
        return mx == 5 ? 50 : 0;
      case doble:
        return mx == 5 && table[seat][generala] == 50 ? 100 : 0;
    }
    return 0;
  }

  bool canScore(int seat, int cat) => !over && seat == turn && throws > 0 && cat >= 0 && cat < cats && table[seat][cat] == null;

  bool canThrow(int seat, int mask, List<int> values) {
    if (over || seat != turn || throws >= 3 || values.length != 5) return false;
    if (values.any((v) => v < 1 || v > 6)) return false;
    if (throws == 0) return mask == 0;
    for (var k = 0; k < 5; k++) {
      if (mask & (1 << k) != 0 && values[k] != dice[k]) return false;
    }
    return mask != 31; // algo hay que tirar
  }

  int get actor => over ? -1 : turn;

  bool apply(int seat, List<int> mv) {
    if (mv.isEmpty || seat < 0 || seat >= players) return false;
    if (mv[0] == 0) {
      if (mv.length < 7) return false;
      final vals = mv.sublist(2, 7);
      if (!canThrow(seat, mv[1], vals)) return false;
      dice = List.of(vals);
      held = mv[1];
      throws++;
    } else if (mv[0] == 1) {
      if (mv.length < 2 || !canScore(seat, mv[1])) return false;
      final cat = mv[1];
      final pts = scoreFor(seat, cat, dice);
      table[seat][cat] = pts;
      lastCat = cat;
      lastPts = pts;
      lastSeat = seat;
      if (cat == generala && pts == 50 && servida) {
        winner = seat;
        servidaWin = true;
      }
      turn = (turn + 1) % players;
      throws = 0;
      held = 0;
      if (winner == null && tableFull) {
        var best = 0;
        for (var s = 1; s < players; s++) {
          if (total(s) > total(best)) best = s;
        }
        winner = best;
      }
    } else {
      return false;
    }
    history.add(List.of(mv));
    movers.add(seat);
    return true;
  }

  static Generala replay(int players, bool alAs, List moves) {
    final g = Generala(players, alAs: alAs);
    for (final m in moves) {
      final mv = [for (final x in m as List) (x as num).toInt()];
      if (!g.apply(g.turn, mv)) break;
    }
    return g;
  }

  // ---------------- compu ----------------
  /// Qué dados guardar antes del próximo tiro (máscara).
  int cpuHold(int seat, Random r, {int level = 1}) {
    final d = dice, c = counts(d), t = table[seat];
    bool open(int cat) => t[cat] == null;
    if (level == 0 && r.nextDouble() < .3) return 0;
    // escalera: si faltan una o ninguna y está libre
    if (open(escalera)) {
      for (final run in [
        [1, 2, 3, 4, 5],
        [2, 3, 4, 5, 6],
        if (alAs) [3, 4, 5, 6, 1],
      ]) {
        final have = run.where((v) => d.contains(v)).length;
        final mx = c.reduce(max);
        if (have >= 4 && mx < 3) {
          var m = 0;
          final used = <int>{};
          for (var k = 0; k < 5; k++) {
            if (run.contains(d[k]) && used.add(d[k])) m |= 1 << k;
          }
          return m;
        }
      }
    }
    // full: dos pares o un trío y un par
    if (open(full)) {
      final pairs = [for (var v = 1; v <= 6; v++) if (c[v] >= 2) v];
      if (pairs.length == 2 && c.reduce(max) <= 3) {
        var m = 0;
        for (var k = 0; k < 5; k++) {
          if (pairs.contains(d[k])) m |= 1 << k;
        }
        return m;
      }
    }
    // lo más repetido (ante empate, el número más alto o el que tenga casilla libre)
    var best = 1;
    double score(int v) => c[v] * 10 + (open(v - 1) ? 2 : 0) + v * .3;
    for (var v = 2; v <= 6; v++) {
      if (score(v) > score(best)) best = v;
    }
    var m = 0;
    for (var k = 0; k < 5; k++) {
      if (d[k] == best) m |= 1 << k;
    }
    return m;
  }

  /// Valor «de juego» de anotar [cat] ahora (para elegir y para decidir si plantarse).
  double _value(int seat, int cat) {
    final pts = scoreFor(seat, cat, dice);
    if (cat < 6) {
      // en los números, lo bueno es superar a tres iguales
      return pts - (cat + 1) * 3.0 + (pts == 0 ? -2 : 0);
    }
    if (pts == 0) {
      // tachar: lo que menos duele perder
      return switch (cat) { doble => -9.0, generala => -30.0, poker => -18.0, full => -15.0, _ => -12.0 };
    }
    return pts.toDouble();
  }

  int cpuCategory(int seat) {
    var best = -1;
    var bv = -1e9;
    for (var cat = 0; cat < cats; cat++) {
      if (table[seat][cat] != null) continue;
      final v = _value(seat, cat);
      if (v > bv) {
        bv = v;
        best = cat;
      }
    }
    return best;
  }

  /// ¿La compu se planta y anota ahora? (true) ¿O sigue tirando? (false)
  bool cpuStops(int seat, {int level = 1}) {
    if (throws >= 3) return true;
    final cat = cpuCategory(seat);
    final pts = scoreFor(seat, cat, dice);
    if (cat >= escalera && pts > 0) return true; // juego hecho
    if (level == 0) return throws >= 2;
    return false;
  }
}
