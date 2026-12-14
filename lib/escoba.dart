import 'dart:math';

import 'personas.dart';
import 'spanish_deck.dart';

/// Escoba de 15 (baraja de 40), de 2 a 4 jugadores, cada uno para sí.
/// Valores: 1..7 lo que dicen, sota (10) = 8, caballo (11) = 9, rey (12) = 10.
/// En tu turno tirás una carta: si con cartas de la mesa suma 15, te las llevás (si limpiás la
/// mesa es escoba). Al final de cada mano se cuentan: escobas, más cartas, más oros, el siete de
/// oros y más sietes (1 punto cada cosa). Gana el primero que llega a [target].
/// Jugadas: [carta, máscara de la mesa] (máscara 0 = la dejo en la mesa) · [-1] siguiente mano.
class Escoba {
  final int players, seed, target;
  late List<int> scores;
  int round = -1, dealer = -1;
  List<int> _deck = [];
  int _pos = 0;
  List<List<int>> hands = [];
  List<int> table = [];
  List<List<int>> taken = [];
  List<int> escobas = [];
  int lastTaker = -1, turn = 0;
  // ---- cómo juega cada uno (a la vista de todos; se rearma igual) ----
  /// Veces que tiró una carta con la que podía levantar, y cuántas no levantó (o no hizo la escoba que tenía).
  late List<int> chances = List.filled(players, 0), misses = List.filled(players, 0);
  /// Lo que se sabía de partidas anteriores: [chances, misses] por asiento (lo pone la pantalla).
  late List<List<int>> prior = List.generate(players, (_) => [0, 0]);
  List<int> profileOf(int s) => [chances[s], misses[s]];
  /// Qué tan seguido se le pasan las jugadas (0..1); al principio se supone 1 de cada 8.
  double missRate(int s) => (misses[s] + prior[s][1] + .5) / (chances[s] + prior[s][0] + 4);
  bool roundOver = false;
  int? winner;
  List<List<String>> breakdown = []; // por jugador: qué puntos sumó en la mano
  List<int> roundPts = [];
  int lastCard = -1;
  List<int> lastTaken = [];
  bool lastEscoba = false;
  final List<List<int>> history = [];
  final List<int> movers = [];

  Escoba(this.players, this.seed, {this.target = 15}) {
    scores = List.filled(players, 0);
    _newRound();
  }

  bool get over => winner != null;
  static int value(int id) {
    final n = esNumber(id);
    return n >= 10 ? n - 2 : n;
  }

  int get deckLeft => _deck.length - _pos;

  void _newRound() {
    round++;
    dealer = (dealer + 1) % players;
    _deck = spanishDeck40()..shuffle(Random(seed * 7919 + round * 131));
    _pos = 0;
    hands = List.generate(players, (_) => <int>[]);
    taken = List.generate(players, (_) => <int>[]);
    escobas = List.filled(players, 0);
    table = [for (var k = 0; k < 4; k++) _deck[_pos++]];
    lastTaker = -1;
    roundOver = false;
    breakdown = [];
    roundPts = [];
    lastCard = -1;
    lastTaken = [];
    lastEscoba = false;
    // si la mesa suma 15 (o 30) al repartir, el que reparte se la lleva
    final sum = table.fold(0, (a, c) => a + value(c));
    if (sum == 15 || sum == 30) {
      taken[dealer].addAll(table);
      escobas[dealer] += sum == 30 ? 2 : 1;
      table = [];
      lastTaker = dealer;
    }
    _deal();
    turn = (dealer + 1) % players;
  }

  void _deal() {
    for (var k = 0; k < 3; k++) {
      for (var j = 1; j <= players; j++) {
        if (_pos < _deck.length) hands[(dealer + j) % players].add(_deck[_pos++]);
      }
    }
  }

  /// Formas de llevarse cartas con [card]: máscaras de la mesa que suman 15 con ella.
  List<int> captures(int card) {
    final need = 15 - value(card);
    final res = <int>[];
    final n = table.length;
    for (var m = 1; m < (1 << n); m++) {
      var s = 0;
      for (var k = 0; k < n; k++) {
        if (m & (1 << k) != 0) s += value(table[k]);
      }
      if (s == need) res.add(m);
    }
    return res;
  }

  bool apply(int seat, List<int> mv) {
    if (over || mv.isEmpty || seat < 0 || seat >= players) return false;
    if (mv[0] == -1) {
      if (!roundOver) return false;
      history.add(List.of(mv));
      movers.add(seat);
      _newRound();
      return true;
    }
    if (roundOver || seat != turn || mv.length < 2) return false;
    final card = mv[0], mask = mv[1];
    if (!hands[seat].contains(card)) return false;
    final caps = captures(card);
    if (mask != 0 && !caps.contains(mask)) return false;
    if (caps.isNotEmpty) {
      chances[seat]++;
      final full = (1 << table.length) - 1;
      if (mask == 0 || (caps.contains(full) && mask != full)) misses[seat]++;
    }
    hands[seat].remove(card);
    history.add(List.of(mv));
    movers.add(seat);
    lastCard = card;
    lastEscoba = false;
    if (mask == 0) {
      table.add(card);
      lastTaken = [];
    } else {
      final got = [for (var k = 0; k < table.length; k++) if (mask & (1 << k) != 0) table[k]];
      table = [for (var k = 0; k < table.length; k++) if (mask & (1 << k) == 0) table[k]];
      taken[seat]
        ..addAll(got)
        ..add(card);
      lastTaken = got;
      lastTaker = seat;
      if (table.isEmpty) {
        escobas[seat]++;
        lastEscoba = true;
      }
    }
    turn = (turn + 1) % players;
    if (hands.every((h) => h.isEmpty)) {
      if (deckLeft > 0) {
        _deal();
      } else {
        _endRound();
      }
    }
    return true;
  }

  void _endRound() {
    if (table.isNotEmpty && lastTaker >= 0) taken[lastTaker].addAll(table);
    table = [];
    roundPts = List.filled(players, 0);
    breakdown = List.generate(players, (_) => <String>[]);
    for (var s = 0; s < players; s++) {
      if (escobas[s] > 0) {
        roundPts[s] += escobas[s];
        breakdown[s].add(escobas[s] == 1 ? '1 escoba' : '${escobas[s]} escobas');
      }
    }
    void most(String label, int Function(int s) count) {
      final c = [for (var s = 0; s < players; s++) count(s)];
      final top = c.reduce(max);
      final who = [for (var s = 0; s < players; s++) if (c[s] == top) s];
      if (who.length == 1 && top > 0) {
        roundPts[who.first]++;
        breakdown[who.first].add(label);
      }
    }

    most('más cartas', (s) => taken[s].length);
    most('más oros', (s) => taken[s].where((c) => esSuit(c) == 2).length);
    most('más sietes', (s) => taken[s].where((c) => esNumber(c) == 7).length);
    for (var s = 0; s < players; s++) {
      if (taken[s].contains(2 * 12 + 6)) {
        roundPts[s]++;
        breakdown[s].add('el siete de oros');
      }
      scores[s] += roundPts[s];
    }
    roundOver = true;
    final top = scores.reduce(max);
    final who = [for (var s = 0; s < players; s++) if (scores[s] == top) s];
    if (top >= target && who.length == 1) winner = who.first;
  }

  static Escoba replay(int players, int seed, int target, List moves) {
    final g = Escoba(players, seed, target: target);
    for (final m in moves) {
      final l = [for (final x in m as List) (x as num).toInt()];
      if (!g.apply(l[0] == -1 ? 0 : g.turn, l)) break;
    }
    return g;
  }

  // ---------------- la compu ----------------
  /// ¿Qué tan probable es que el siguiente haga 15 (o escoba) si dejo así la mesa?
  /// Como una persona: cuenta las cartas que ya salieron (las suyas, las de la mesa y las levantadas)
  /// y, para cada valor que sirva, mira cuántas de esas quedan sin aparecer.
  double _risk(List<int> t, int seat) {
    final seen = {...hands[seat], ...table, for (final p in taken) ...p};
    final unseen = [for (final c in spanishDeck40()) if (!seen.contains(c)) c];
    final u = unseen.length;
    final next = (seat + 1) % players;
    final h = hands[next].length;
    if (u == 0 || h == 0) return 0;
    // si al siguiente se le pasan seguido las jugadas, el peligro es menor
    final careless = (1.15 - missRate(next) * 1.5).clamp(.4, 1.2);
    var r = 0.0;
    final n = t.length;
    for (var v = 1; v <= 10; v++) {
      final left = unseen.where((c) => value(c) == v).length;
      if (left == 0) continue; // ya salieron todas: no hay peligro con ese valor
      // chance de que el siguiente tenga al menos una de esas
      var none = 1.0;
      for (var k = 0; k < h; k++) {
        none *= max(0, u - left - k) / (u - k);
      }
      final pv = 1 - none;
      for (var m = 1; m < (1 << n); m++) {
        var s = v;
        for (var k = 0; k < n; k++) {
          if (m & (1 << k) != 0) s += value(t[k]);
        }
        if (s == 15) {
          r += pv * (m == (1 << n) - 1 ? 6 : 1) * 2.5; // dejar una escoba servida es lo peor
          break;
        }
      }
    }
    return r * careless;
  }

  List<int> cpu(int seat, Random r, {int level = 1, Persona persona = Persona.normal}) {
    final hand = hands[seat];
    if (hand.isEmpty) return [-1]; // sin cartas no hay jugada (por ejemplo, entre rondas)
    var best = [hand.first, 0];
    var bestScore = -1 << 30;
    for (final c in hand) {
      final opts = [0, ...captures(c)];
      for (final m in opts) {
        // el impulsivo decide más a ojo; el cuidadoso mira más el peligro; el agresivo va por más cartas
        var s = r.nextInt(level == 0 ? 30 : 4 + ((1 - persona.care) * 6).round());
        final got = [for (var k = 0; k < table.length; k++) if (m & (1 << k) != 0) table[k]];
        final rest = [for (var k = 0; k < table.length; k++) if (m & (1 << k) == 0) table[k]];
        if (m != 0) {
          final all = [...got, c];
          s += 20 + (all.length * (3 + 2 * persona.aggr)).round();
          s += all.where((x) => esSuit(x) == 2).length * 5;
          s += all.where((x) => esNumber(x) == 7).length * 8;
          if (all.contains(2 * 12 + 6)) s += 30;
          if (rest.isEmpty) s += 60; // escoba
          if (level > 0) s -= (_risk(rest, seat) * 3 * (.5 + persona.care)).round();
        } else {
          // tirar: mejor una carta que no regale nada (ni oros ni sietes)
          final after = [...table, c];
          if (level > 0) s -= (_risk(after, seat) * (level == 2 ? 6 : 4) * (.5 + persona.care)).round();
          if (esNumber(c) == 7) s -= 12;
          if (esSuit(c) == 2) s -= 6;
          if (c == 2 * 12 + 6) s -= 30;
          s -= 10;
        }
        if (s > bestScore) {
          bestScore = s;
          best = [c, m];
        }
      }
    }
    return best;
  }
}
