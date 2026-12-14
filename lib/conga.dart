import 'dart:math';

import 'personas.dart';
import 'spanish_deck.dart';

/// Una combinación bajada: trío/cuarteto del mismo número o escalera del mismo palo.
class CongaMeld {
  final bool run;
  final int suit, number; // run: palo · grupo: número
  final int start; // run: índice de la primera posición
  final List<int> cards; // en orden (los comodines son 48 y 49)
  CongaMeld(this.run, this.suit, this.number, this.start, this.cards);
  int get end => start + cards.length - 1;
}

/// Resultado de ordenar una mano: combinaciones, cartas sueltas y sus puntos.
class CongaSplit {
  final List<CongaMeld> melds;
  final List<int> loose;
  final int points;
  CongaSplit(this.melds, this.loose, this.points);
}

/// La Conga (el chinchón, como se lo llama en Uruguay), de 2 a 4 jugadores.
/// Siete cartas cada uno. En tu turno tomás una (del mazo o la de arriba del pozo) y tirás una.
/// Se juntan tríos o cuartetos del mismo número y escaleras de 3 o más del mismo palo.
/// Podés cortar al tirar si te queda a lo sumo una carta suelta que valga [cutLimit] o menos.
/// Al cortar: el que corta suma lo suelto, o -10 si bajó todo; los demás suman sus sueltas
/// (después de acomodar las que pueden en las combinaciones del que cortó).
/// Escalera de 7 del mismo palo sin comodín = CONGA: gana la partida.
/// Quien pasa de [target] queda afuera; gana el último que queda.
/// Jugadas: [0] tomar del mazo · [1] tomar del pozo · [2, carta] tirar · [3, carta] tirar y cortar
/// · [-1] siguiente mano.
class Conga {
  static const joker1 = 48, joker2 = 49;
  final int players, seed, target, cutLimit;
  final bool deck40; // baraja de 40 (como en Uruguay) o de 50 (48 + 2 comodines)
  late List<int> scores;
  late List<bool> out;
  int round = -1, dealer = -1, turn = 0;
  bool drew = false; // ya tomó carta en este turno
  int tookFromPile = -1; // la carta que levantó del pozo (no la puede tirar enseguida)
  List<int> _deck = [];
  int _pos = 0, _reshuffles = 0;
  List<List<int>> hands = [];
  List<int> pile = [];
  /// Lo que levantó cada uno del pozo en esta ronda (todos lo vieron): pista de qué juegos arma.
  List<List<int>> picks = [];
  // ---- cómo juega cada uno ----
  /// Turnos jugados en esta ronda por cada uno.
  late List<int> turnsRound = List.filled(players, 0);
  /// Cuántas veces cortó y cuántos turnos le llevó en total.
  late List<int> cuts = List.filled(players, 0), cutTurns = List.filled(players, 0);
  /// Lo de partidas anteriores: [cortes, turnos] (lo pone la pantalla).
  late List<List<int>> prior = List.generate(players, (_) => [0, 0]);
  List<int> profileOf(int s) => [cuts[s], cutTurns[s]];
  /// En cuántos turnos suele cortar (al principio se supone 10).
  double cutSpeed(int s) => (cutTurns[s] + prior[s][1] + 10) / (cuts[s] + prior[s][0] + 1);
  bool roundOver = false;
  int? winner;
  int cutter = -1;
  bool conga = false;
  List<CongaSplit?> reveal = [];
  List<int> roundPts = [];
  List<int> laidOff = [];
  /// Qué cartas acomodó cada uno en lo que bajó el que cortó (para mostrarlas).
  List<List<int>> laidCards = [];
  int lastDrawFrom = -1, lastDiscard = -1, lastActor = -1;
  final List<List<int>> history = [];
  final List<int> movers = [];

  Conga(this.players, this.seed, {this.target = 100, this.deck40 = false, this.cutLimit = 5}) {
    scores = List.filled(players, 0);
    out = List.filled(players, false);
    _newRound();
  }

  bool get over => winner != null;
  static bool isJoker(int c) => c >= 48;

  /// Posición de la carta en la escalera (en la de 40, después del 7 viene la sota).
  int rankIdx(int c) {
    final n = esNumber(c);
    if (!deck40) return n - 1;
    return n <= 7 ? n - 1 : n - 3;
  }

  int get ranks => deck40 ? 10 : 12;
  int numberAt(int idx) => deck40 ? (idx <= 6 ? idx + 1 : idx + 3) : idx + 1;
  static int value(int c) {
    if (c >= 48) return 50;
    final n = esNumber(c);
    return n >= 10 ? 10 : n;
  }

  int get deckLeft => _deck.length - _pos;
  int get deckSize => deck40 ? 40 : 50;

  List<int> _fullDeck() => deck40 ? spanishDeck40() : [for (var i = 0; i < 50; i++) i];

  void _newRound() {
    round++;
    do {
      dealer = (dealer + 1) % players;
    } while (out[dealer]);
    _deck = _fullDeck()..shuffle(Random(seed * 7919 + round * 131));
    _pos = 0;
    _reshuffles = 0;
    hands = List.generate(players, (_) => <int>[]);
    picks = List.generate(players, (_) => <int>[]);
    turnsRound = List.filled(players, 0);
    for (var k = 0; k < 7; k++) {
      for (var j = 1; j <= players; j++) {
        final s = (dealer + j) % players;
        if (!out[s]) hands[s].add(_deck[_pos++]);
      }
    }
    pile = [_deck[_pos++]];
    roundOver = false;
    cutter = -1;
    conga = false;
    reveal = List.filled(players, null);
    roundPts = List.filled(players, 0);
    laidOff = List.filled(players, 0);
    laidCards = List.generate(players, (_) => <int>[]);
    drew = false;
    tookFromPile = -1;
    lastDrawFrom = -1;
    lastDiscard = -1;
    turn = _next(dealer);
  }

  int _next(int s) {
    var t = s;
    do {
      t = (t + 1) % players;
    } while (out[t]);
    return t;
  }

  List<int> get alive => [for (var s = 0; s < players; s++) if (!out[s]) s];

  // ---------------- combinaciones ----------------
  /// La mejor manera de juntar las cartas (la que deja menos puntos sueltos).
  CongaSplit best(List<int> hand) {
    final jokers = [for (final c in hand) if (isJoker(c)) c];
    final real = [for (final c in hand) if (!isJoker(c)) c];
    final cands = <(int, int, CongaMeld Function(List<int>))>[]; // (máscara de reales, comodines, armado)
    // grupos del mismo número
    final byNum = <int, List<int>>{};
    for (var i = 0; i < real.length; i++) {
      (byNum[esNumber(real[i])] ??= []).add(i);
    }
    for (final e in byNum.entries) {
      final idx = e.value;
      for (var m = 1; m < (1 << idx.length); m++) {
        final cnt = _bits(m);
        if (cnt < 2) continue;
        var mask = 0;
        for (var b = 0; b < idx.length; b++) {
          if (m & (1 << b) != 0) mask |= 1 << idx[b];
        }
        for (var j = 0; j <= jokers.length && cnt + j <= 4; j++) {
          if (cnt + j < 3) continue;
          final mk = mask, jj = j, num = e.key;
          cands.add((mk, jj, (js) => CongaMeld(false, -1, num, 0, [for (var b = 0; b < real.length; b++) if (mk & (1 << b) != 0) real[b], ...js.take(jj)])));
        }
      }
    }
    // escaleras del mismo palo
    for (var suit = 0; suit < 4; suit++) {
      final at = <int, int>{}; // posición -> índice en real
      for (var i = 0; i < real.length; i++) {
        if (esSuit(real[i]) == suit) at[rankIdx(real[i])] = i;
      }
      if (at.length + jokers.length < 3 || at.isEmpty) continue;
      for (var st = 0; st < ranks; st++) {
        var mask = 0, need = 0, have = 0;
        for (var len = 1; st + len - 1 < ranks; len++) {
          final p = st + len - 1;
          if (at.containsKey(p)) {
            mask |= 1 << at[p]!;
            have++;
          } else {
            need++;
          }
          if (need > jokers.length) break;
          if (len >= 3 && have >= 2) {
            final mk = mask, jn = need, s0 = st, ln = len, su = suit;
            final atC = Map.of(at);
            cands.add((mk, jn, (js) {
              var ji = 0;
              return CongaMeld(true, su, -1, s0, [for (var q = s0; q < s0 + ln; q++) atC.containsKey(q) ? real[atC[q]!] : js[ji++]]);
            }));
          }
        }
      }
    }
    var bestPts = 1 << 30;
    List<int> bestPick = [];
    final pick = <int>[];
    final totalReal = real.fold<int>(0, (a, c) => a + value(c));
    void dfs(int from, int used, int jUsed, int meldedPts) {
      final pts = totalReal - meldedPts + (jokers.length - jUsed) * 50;
      if (pts < bestPts || (pts == bestPts && pick.length < bestPick.length)) {
        bestPts = pts;
        bestPick = List.of(pick);
      }
      for (var k = from; k < cands.length; k++) {
        final (m, j, _) = cands[k];
        if (m & used != 0 || jUsed + j > jokers.length) continue;
        var add = 0;
        for (var b = 0; b < real.length; b++) {
          if (m & (1 << b) != 0) add += value(real[b]);
        }
        pick.add(k);
        dfs(k + 1, used | m, jUsed + j, meldedPts + add);
        pick.removeLast();
      }
    }

    dfs(0, 0, 0, 0);
    final melds = <CongaMeld>[];
    var used = 0, jUsed = 0;
    for (final k in bestPick) {
      final (m, j, build) = cands[k];
      melds.add(build(jokers.sublist(jUsed, jUsed + j)));
      used |= m;
      jUsed += j;
    }
    final loose = [
      for (var b = 0; b < real.length; b++) if (used & (1 << b) == 0) real[b],
      ...jokers.sublist(jUsed),
    ];
    return CongaSplit(melds, loose, loose.fold<int>(0, (a, c) => a + value(c)));
  }

  static int _bits(int m) {
    var c = 0;
    for (var x = m; x > 0; x &= x - 1) {
      c++;
    }
    return c;
  }

  /// ¿Con estas 7 cartas se puede cortar?
  bool canCutWith(List<int> seven) {
    final b = best(seven);
    return b.loose.isEmpty || (b.loose.length == 1 && !isJoker(b.loose.first) && b.points <= cutLimit);
  }

  /// Escalera de 7 del mismo palo sin comodines.
  bool isConga(List<int> seven) {
    if (seven.length != 7 || seven.any(isJoker)) return false;
    final suit = esSuit(seven.first);
    if (seven.any((c) => esSuit(c) != suit)) return false;
    final idx = seven.map(rankIdx).toList()..sort();
    for (var k = 1; k < 7; k++) {
      if (idx[k] != idx[k - 1] + 1) return false;
    }
    return true;
  }

  bool _fits(CongaMeld m, int c) {
    if (isJoker(c)) return m.run ? m.cards.length < ranks : m.cards.length < 4;
    if (!m.run) return m.cards.length < 4 && esNumber(c) == m.number;
    if (esSuit(c) != m.suit) return false;
    final r = rankIdx(c);
    return r == m.start - 1 || r == m.end + 1;
  }

  // ---------------- jugadas ----------------
  int get actor => roundOver ? -1 : turn;

  bool canMove(int seat, List<int> mv) {
    if (over || mv.isEmpty) return false;
    if (mv[0] == -1) return roundOver;
    if (roundOver || seat != turn) return false;
    switch (mv[0]) {
      case 0:
        return !drew;
      case 1:
        return !drew && pile.isNotEmpty;
      case 2:
      case 3:
        if (!drew || mv.length < 2) return false;
        final c = mv[1];
        if (!hands[seat].contains(c) || c == tookFromPile) return false;
        if (mv[0] == 3) {
          final rest = List.of(hands[seat])..remove(c);
          return canCutWith(rest);
        }
        return true;
    }
    return false;
  }

  bool apply(int seat, List<int> mv) {
    if (seat < 0 || seat >= players || !canMove(seat, mv)) return false;
    history.add(List.of(mv));
    movers.add(seat);
    lastActor = seat;
    switch (mv[0]) {
      case -1:
        _newRound();
      case 0:
        if (deckLeft == 0) _reshuffle();
        hands[seat].add(_deck[_pos++]);
        drew = true;
        tookFromPile = -1;
        lastDrawFrom = 0;
        lastDiscard = -1;
      case 1:
        final c = pile.removeLast();
        hands[seat].add(c);
        picks[seat].add(c);
        drew = true;
        tookFromPile = c;
        lastDrawFrom = 1;
        lastDiscard = -1;
      case 2:
        hands[seat].remove(mv[1]);
        picks[seat].remove(mv[1]);
        pile.add(mv[1]);
        lastDiscard = mv[1];
        turnsRound[seat]++;
        _endTurn();
      case 3:
        hands[seat].remove(mv[1]);
        picks[seat].remove(mv[1]);
        pile.add(mv[1]);
        lastDiscard = mv[1];
        turnsRound[seat]++;
        cuts[seat]++;
        cutTurns[seat] += turnsRound[seat];
        _cut(seat);
    }
    return true;
  }

  void _endTurn() {
    drew = false;
    tookFromPile = -1;
    turn = _next(turn);
    lastDrawFrom = -1;
  }

  void _reshuffle() {
    // el pozo (menos la de arriba) se mezcla y pasa a ser el mazo
    final top = pile.removeLast();
    _reshuffles++;
    _deck = List.of(pile)..shuffle(Random(seed * 31 + round * 977 + _reshuffles));
    _pos = 0;
    pile = [top];
  }

  void _cut(int seat) {
    roundOver = true;
    drew = false;
    tookFromPile = -1;
    cutter = seat;
    final mine = best(hands[seat]);
    reveal[seat] = mine;
    if (isConga(hands[seat])) {
      conga = true;
      roundPts[seat] = 0;
      winner = seat;
      return;
    }
    roundPts[seat] = mine.loose.isEmpty ? -10 : mine.points;
    final table = [for (final m in mine.melds) CongaMeld(m.run, m.suit, m.number, m.start, List.of(m.cards))];
    for (final s in alive) {
      if (s == seat) continue;
      final b = best(hands[s]);
      final loose = List.of(b.loose);
      // acomodar sueltas en lo que bajó el que cortó (sin comodines)
      var changed = true;
      while (changed) {
        changed = false;
        for (final c in List.of(loose)) {
          if (isJoker(c)) continue;
          for (var k = 0; k < table.length; k++) {
            final m = table[k];
            if (!_fits(m, c)) continue;
            if (!m.run) {
              table[k] = CongaMeld(false, -1, m.number, 0, [...m.cards, c]);
            } else if (rankIdx(c) == m.start - 1) {
              table[k] = CongaMeld(true, m.suit, -1, m.start - 1, [c, ...m.cards]);
            } else {
              table[k] = CongaMeld(true, m.suit, -1, m.start, [...m.cards, c]);
            }
            loose.remove(c);
            laidOff[s]++;
            laidCards[s].add(c);
            changed = true;
            break;
          }
        }
      }
      final pts = loose.fold<int>(0, (a, c) => a + value(c));
      reveal[s] = CongaSplit(b.melds, loose, pts);
      roundPts[s] = pts;
    }
    for (final s in alive) {
      scores[s] += roundPts[s];
    }
    final still = [for (final s in alive) if (scores[s] <= target) s];
    if (still.length <= 1) {
      if (still.length == 1) {
        winner = still.first;
      } else {
        // todos se pasaron a la vez: gana el que menos tiene (empate: el que cortó)
        final al = alive;
        al.sort((a, b) => scores[a] != scores[b] ? scores[a] - scores[b] : (a == seat ? -1 : 1));
        winner = al.first;
      }
    }
    for (final s in alive) {
      if (scores[s] > target) out[s] = true;
    }
  }

  // ---------------- compu ----------------
  /// Puntos sueltos con los que quedaría si tira la mejor carta (y cuál).
  (int, int) bestDiscard(List<int> eight, {int avoid = -1}) {
    var bestPts = 1 << 30, bestCard = -1, bestVal = -1;
    for (final c in eight.toSet()) {
      if (c == avoid) continue;
      final rest = List.of(eight)..remove(c);
      final p = best(rest).points;
      final v = value(c);
      if (p < bestPts || (p == bestPts && v > bestVal)) {
        bestPts = p;
        bestCard = c;
        bestVal = v;
      }
    }
    return (bestPts, bestCard);
  }


  // ---------------- memoria (lo que haría una persona) ----------------
  /// ¿Pueden ir juntas en un juego? (mismo número, o mismo palo y cerca en la escalera)
  bool related(int a, int b) {
    if (isJoker(a) || isJoker(b) || a == b) return false;
    if (esNumber(a) == esNumber(b)) return true;
    return esSuit(a) == esSuit(b) && (rankIdx(a) - rankIdx(b)).abs() <= 2;
  }

  /// Cartas que [seat] todavía no vio: ni en su mano, ni en el pozo, ni levantadas por otro.
  Set<int> unseenBy(int seat) {
    final seen = {...hands[seat], ...pile, for (final p in picks) ...p};
    return {for (final c in _fullDeck()) if (!seen.contains(c)) c};
  }

  /// Cuántas cartas todavía «vivas» completarían un juego con [c] y otra de [hand].
  /// Si ya salieron todas (por ejemplo los otros dos 5), ese juego está muerto.
  int outs(int c, List<int> hand, Set<int> unseen) {
    final mates = [for (final h in hand) if (related(h, c)) h];
    if (mates.isEmpty) return 0;
    var n = 0;
    for (final x in unseen) {
      if (isJoker(x)) {
        n++;
      } else if (related(x, c) && mates.any((m) => related(m, x))) {
        n++;
      }
    }
    return n;
  }

  /// ¿Tirar [c] le sirve al que sigue? (se acuerda de lo que levantó del pozo)
  /// Apuro (0..1): si algún rival suele cortar rápido y ya está por llegar a su turno de cortar,
  /// conviene largar las cartas que suman muchos puntos.
  double urgency(int seat) {
    var u = 0.0;
    for (var s = 0; s < players; s++) {
      if (s == seat || out[s]) continue;
      final left = cutSpeed(s) - turnsRound[s];
      u = max(u, ((4 - left) / 4).clamp(0.0, 1.0));
    }
    return u;
  }

  int danger(int c, int nextSeat) => isJoker(c) ? 3 : picks[nextSeat].where((p) => related(p, c)).length;

  /// Descarte pensado: pocos puntos sueltos, sin regalarle al siguiente lo que viene juntando
  /// y largando primero las cartas que ya no tienen con qué completarse.
  int smartDiscard(int seat, List<int> hand, int level, [Persona persona = Persona.normal]) {
    final unseen = unseenBy(seat);
    final nx = _next(seat);
    final hurry = (urgency(seat) + (persona.aggr - .5) * .3).clamp(0.0, 1.0);
    var bestKey = double.infinity;
    var bestCard = -1;
    for (final c in hand.toSet()) {
      if (c == tookFromPile) continue;
      final rest = List.of(hand)..remove(c);
      final key = best(rest).points + danger(c, nx) * (level == 2 ? 6 : 4) * (.5 + persona.care) + outs(c, rest, unseen) * .6 * (1 - hurry * .6) - value(c) * (.05 + hurry * .6);
      if (key < bestKey) {
        bestKey = key;
        bestCard = c;
      }
    }
    return bestCard;
  }

  List<int> cpu(int seat, Random r, {int level = 1, Persona persona = Persona.normal}) {
    if (roundOver) return [-1];
    final hand = hands[seat];
    if (!drew) {
      if (pile.isEmpty) return [0];
      final top = pile.last;
      final now = best(hand).points;
      final (withTop, _) = bestDiscard([...hand, top], avoid: top);
      // la levanta si le sirve de verdad (o siempre los comodines)
      final gain = now - withTop;
      final take = isJoker(top) || gain >= (level == 0 ? 8 : 4) || (level >= 1 && gain > 0 && withTop <= cutLimit);
      return [take ? 1 : 0];
    }
    if (level == 0 && r.nextDouble() < .25) {
      final opts = [for (final c in hand) if (c != tookFromPile && !isJoker(c)) c];
      if (opts.isNotEmpty) {
        final c = opts[r.nextInt(opts.length)];
        final rest = List.of(hand)..remove(c);
        return [canCutWith(rest) ? 3 : 2, c];
      }
    }
    // primero mirar si puede cortar
    var cutCard = -1, cutPts = 1 << 30;
    for (final c in hand.toSet()) {
      if (c == tookFromPile) continue;
      final rest = List.of(hand)..remove(c);
      if (canCutWith(rest)) {
        final p = best(rest).points;
        if (isConga(rest)) return [3, c];
        if (p < cutPts) {
          cutPts = p;
          cutCard = c;
        }
      }
    }
    if (cutCard >= 0) {
      // en difícil espera a bajar todo si todavía tiene tiempo
      // el agresivo corta apenas puede; el cuidadoso a veces espera a bajar todo
      final waitForMinus10 = level >= 2 && cutPts > 0 && deckLeft > 12 && urgency(seat) < .3 && r.nextDouble() < .7 * (1 - persona.aggr);
      if (!waitForMinus10) return [3, cutCard];
    }
    if (level >= 1) {
      final c = smartDiscard(seat, hand, level, persona);
      if (c >= 0) return [2, c];
    }
    final (_, c) = bestDiscard(hand, avoid: tookFromPile);
    return [2, c];
  }

  static Conga replay(int players, int seed, int target, bool deck40, int cutLimit, List moves) {
    final g = Conga(players, seed, target: target, deck40: deck40, cutLimit: cutLimit);
    for (final m in moves) {
      final mv = [for (final x in m as List) (x as num).toInt()];
      final s = mv[0] == -1 ? 0 : g.turn;
      if (!g.apply(s, mv)) break;
    }
    return g;
  }
}
