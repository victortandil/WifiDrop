import 'dart:math';

import 'personas.dart';

/// Póker para 2 a 4: Texas Hold'em o tradicional (5 cartas con un cambio).
/// Cartas 0..51 (palo = id ~/ 13, número = id % 13 con 0 = As). Sin límite, ciegas que se
/// duplican cada [blindEvery] manos. Pierde quien se queda sin fichas; gana el último.
/// Jugadas: [0] me retiro · [1] paso o igualo · [2, total] subo hasta ese total en la ronda
/// · [3, máscara] cambio cartas (tradicional) · [8] siguiente mano.
class Poker {
  static const holdem = 0, draw = 1;
  static const blindEvery = 8;
  final int variant, players, seed, startChips;
  late List<int> chips;
  int handNo = -1, dealer = -1;
  List<List<int>> hole = [];
  List<int> board = [];
  List<int> _deck = [];
  int _deckPos = 0;
  List<bool> folded = [], allIn = [], acted = [], drew = [];
  /// Cuántas cartas cambió cada uno en el tradicional (lo ven todos; -1 = todavía no cambió)
  /// y cuáles tiró cada uno (eso solo lo sabe él).
  List<int> changed = [];
  // ---- cómo juega cada uno (a la vista; se rearma igual) ----
  /// Subió en esta mano · quién subió último.
  List<bool> raised = [];
  int lastRaiser = -1;
  /// Veces que subió y se vieron las cartas, y cuántas de esas perdió (farol o se agrandó).
  late List<int> shownRaises = List.filled(players, 0), lostRaises = List.filled(players, 0);
  /// Veces que le apostaron y cuántas se retiró.
  late List<int> facedBets = List.filled(players, 0), foldsToBet = List.filled(players, 0);
  /// Lo de partidas anteriores: [subidas vistas, perdidas, le apostaron, se retiró].
  late List<List<int>> prior = List.generate(players, (_) => [0, 0, 0, 0]);
  List<int> profileOf(int s) => [shownRaises[s], lostRaises[s], facedBets[s], foldsToBet[s]];
  /// Qué tan seguido sube sin tener (0..1); al principio 1 de cada 4.
  double bluffRate(int s) => (lostRaises[s] + prior[s][1] + 1) / (shownRaises[s] + prior[s][0] + 4);
  /// Qué tan seguido se retira cuando le apuestan; al principio 1 de cada 3.
  double foldRate(int s) => (foldsToBet[s] + prior[s][3] + 1) / (facedBets[s] + prior[s][2] + 3);
  List<List<int>> thrown = [];
  List<int> bet = [], put = [];
  int street = 0; // holdem 0..3 + 4 final · tradicional 0 apuesta, 1 cambio, 2 apuesta, 3 final
  int turn = 0, curBet = 0, minRaise = 0;
  bool handOver = false;
  List<int> won = [];
  List<int> handWinners = [];
  bool showdown = false; // si se mostraron las cartas
  int? winner; // de la partida
  final List<List<int>> history = [];
  final List<int> movers = [];

  Poker(this.variant, this.players, this.seed, {this.startChips = 1000}) {
    chips = List.filled(players, startChips);
    _startHand();
  }

  bool get over => winner != null;
  int get sb => 10 << (max(0, handNo) ~/ blindEvery);
  int get bb => sb * 2;
  int get pot => put.fold(0, (a, b) => a + b);
  bool inHand(int s) => !folded[s];
  int get maxDiscard => 4;

  int _next(int s, bool Function(int) ok) {
    for (var k = 1; k <= players; k++) {
      final t = (s + k) % players;
      if (ok(t)) return t;
    }
    return -1;
  }

  int _draw() => _deck[_deckPos++];

  void _startHand() {
    final live = [for (var s = 0; s < players; s++) if (chips[s] > 0) s];
    if (live.length <= 1) {
      winner = live.isEmpty ? -1 : live.first;
      return;
    }
    handNo++;
    dealer = _next(dealer < 0 ? players - 1 : dealer, (s) => chips[s] > 0);
    _deck = List.generate(52, (i) => i)..shuffle(Random(seed * 7919 + handNo * 104729));
    _deckPos = 0;
    folded = [for (var s = 0; s < players; s++) chips[s] <= 0];
    allIn = List.filled(players, false);
    acted = List.filled(players, false);
    drew = List.filled(players, false);
    changed = List.filled(players, -1);
    thrown = List.generate(players, (_) => <int>[]);
    bet = List.filled(players, 0);
    put = List.filled(players, 0);
    won = List.filled(players, 0);
    handWinners = [];
    showdown = false;
    raised = List.filled(players, false);
    lastRaiser = -1;
    board = [];
    handOver = false;
    hole = List.generate(players, (_) => <int>[]);
    final n = variant == holdem ? 2 : 5;
    for (var k = 0; k < n; k++) {
      for (var j = 1; j <= players; j++) {
        final s = (dealer + j) % players;
        if (!folded[s]) hole[s].add(_draw());
      }
    }
    street = 0;
    final heads = live.length == 2;
    final sbSeat = heads ? dealer : _next(dealer, (s) => !folded[s]);
    final bbSeat = _next(sbSeat, (s) => !folded[s]);
    _pay(sbSeat, sb);
    _pay(bbSeat, bb);
    curBet = bb;
    minRaise = bb;
    turn = _next(bbSeat, _canAct);
    if (turn < 0 || _roundDone()) _nextStreet();
  }

  void _pay(int s, int amount) {
    final a = min(amount, chips[s]);
    chips[s] -= a;
    bet[s] += a;
    put[s] += a;
    if (chips[s] == 0) allIn[s] = true;
  }

  bool _canAct(int s) => !folded[s] && !allIn[s];
  int get toCall => max(0, curBet - bet[turn]);
  bool get drawPhase => variant == draw && street == 1 && !handOver;

  bool _roundDone() {
    final actors = [for (var s = 0; s < players; s++) if (_canAct(s)) s];
    if (actors.isEmpty) return true;
    // el único que puede actuar ya igualó: no hay contra quién seguir apostando
    if (actors.length == 1 && bet[actors.first] >= curBet) return true;
    return actors.every((s) => acted[s] && bet[s] == curBet);
  }

  bool apply(int seat, List<int> m) {
    if (over || m.isEmpty || seat < 0 || seat >= players) return false;
    if (m[0] == 8) {
      if (!handOver) return false;
      history.add(List.of(m));
      movers.add(seat);
      _startHand();
      return true;
    }
    if (handOver || seat != turn) return false;
    if (drawPhase) {
      if (m[0] != 3 || m.length < 2) return false;
      final mask = m[1];
      final idx = [for (var k = 0; k < 5; k++) if (mask & (1 << k) != 0) k];
      if (idx.length > maxDiscard) return false;
      changed[seat] = idx.length;
      for (final k in idx) {
        thrown[seat].add(hole[seat][k]);
        hole[seat][k] = _draw();
      }
      drew[seat] = true;
      _record(seat, m);
      final nx = _next(seat, (s) => !folded[s] && !drew[s]);
      if (nx < 0) {
        _nextStreet();
      } else {
        turn = nx;
      }
      return true;
    }
    final facing = toCall > 0;
    if (facing && (m[0] == 0 || m[0] == 1 || m[0] == 2)) {
      facedBets[seat]++;
      if (m[0] == 0) foldsToBet[seat]++;
    }
    switch (m[0]) {
      case 0:
        folded[seat] = true;
      case 1:
        _pay(seat, toCall);
      case 2:
        if (m.length < 2) return false;
        final to = m[1];
        final maxTo = bet[seat] + chips[seat];
        if (to <= curBet || to > maxTo) return false;
        if (to - curBet < minRaise && to != maxTo) return false;
        if (to - curBet >= minRaise) minRaise = to - curBet;
        _pay(seat, to - bet[seat]);
        curBet = max(curBet, bet[seat]);
        raised[seat] = true;
        lastRaiser = seat;
        for (var s = 0; s < players; s++) {
          if (s != seat) acted[s] = false;
        }
      default:
        return false;
    }
    acted[seat] = true;
    _record(seat, m);
    final left = [for (var s = 0; s < players; s++) if (!folded[s]) s];
    if (left.length == 1) {
      _award([left.first], show: false);
      return true;
    }
    if (_roundDone()) {
      _nextStreet();
    } else {
      turn = _next(seat, _canAct);
    }
    return true;
  }

  void _record(int seat, List<int> m) {
    history.add(List.of(m));
    movers.add(seat);
  }

  void _nextStreet() {
    for (var s = 0; s < players; s++) {
      bet[s] = 0;
      acted[s] = false;
    }
    curBet = 0;
    minRaise = bb;
    street++;
    final finalStreet = variant == holdem ? 4 : 3;
    if (variant == holdem) {
      if (street == 1) board.addAll([_draw(), _draw(), _draw()]);
      if (street == 2 || street == 3) board.add(_draw());
    }
    if (street >= finalStreet) {
      _showdown();
      return;
    }
    if (variant == draw && street == 1) {
      turn = _next(dealer, (s) => !folded[s]);
      return;
    }
    // si ya no puede apostar más de uno, se reparte todo hasta el final
    if ([for (var s = 0; s < players; s++) if (_canAct(s)) s].length <= 1) {
      if (variant == draw && street == 2) {
        _showdown();
      } else {
        _nextStreet();
      }
      return;
    }
    turn = _next(dealer, _canAct);
  }

  /// Puntaje de la mejor mano de 5 entre las cartas dadas (más alto = mejor).
  static int score(List<int> cards) {
    final n = cards.length;
    if (n <= 5) return _score5(cards);
    var best = 0;
    for (var mask = 0; mask < (1 << n); mask++) {
      if (_bits(mask) != 5) continue;
      best = max(best, _score5([for (var k = 0; k < n; k++) if (mask & (1 << k) != 0) cards[k]]));
    }
    return best;
  }

  static int _bits(int x) {
    var c = 0;
    while (x > 0) {
      c += x & 1;
      x >>= 1;
    }
    return c;
  }

  static int value(int card) => card % 13 == 0 ? 14 : card % 13 + 1;

  static int _score5(List<int> c) {
    final v = [for (final x in c) value(x)]..sort((a, b) => b - a);
    final flush = c.length == 5 && c.every((x) => x ~/ 13 == c.first ~/ 13);
    final uniq = v.toSet().toList()..sort((a, b) => b - a);
    var straightHigh = 0;
    if (uniq.length == 5) {
      if (uniq.first - uniq.last == 4) straightHigh = uniq.first;
      if (uniq.join(',') == '14,5,4,3,2') straightHigh = 5;
    }
    final counts = <int, int>{};
    for (final x in v) {
      counts[x] = (counts[x] ?? 0) + 1;
    }
    final groups = counts.entries.toList()..sort((a, b) => b.value != a.value ? b.value - a.value : b.key - a.key);
    final order = [for (final e in groups) for (var k = 0; k < e.value; k++) e.key];
    int pack(int cat, List<int> ks) {
      var r = cat;
      for (var k = 0; k < 5; k++) {
        r = r * 15 + (k < ks.length ? ks[k] : 0);
      }
      return r;
    }

    if (straightHigh > 0 && flush) return pack(8, [straightHigh]);
    if (groups.first.value == 4) return pack(7, order);
    if (groups.first.value == 3 && groups.length > 1 && groups[1].value == 2) return pack(6, order);
    if (flush) return pack(5, v);
    if (straightHigh > 0) return pack(4, [straightHigh]);
    if (groups.first.value == 3) return pack(3, order);
    if (groups.first.value == 2 && groups.length > 1 && groups[1].value == 2) return pack(2, order);
    if (groups.first.value == 2) return pack(1, order);
    return pack(0, v);
  }

  static const _names = ['Carta alta', 'Par', 'Doble par', 'Trío', 'Escalera', 'Color', 'Full', 'Póker', 'Escalera de color'];
  static const _valNames = {14: 'A', 13: 'K', 12: 'Q', 11: 'J'};

  /// Nombre de la mano para mostrar: «Par de K», «Full», «Escalera real»…
  static String handName(int score) {
    var s = score;
    final ks = List.filled(5, 0);
    for (var k = 4; k >= 0; k--) {
      ks[k] = s % 15;
      s ~/= 15;
    }
    final cat = s;
    String v(int x) => _valNames[x] ?? '$x';
    if (cat == 8 && ks[0] == 14) return 'Escalera real';
    if (cat == 1) return 'Par de ${v(ks[0])}';
    if (cat == 2) return 'Doble par (${v(ks[0])} y ${v(ks[2])})';
    if (cat == 3) return 'Trío de ${v(ks[0])}';
    if (cat == 7) return 'Póker de ${v(ks[0])}';
    if (cat == 0) return 'Carta alta (${v(ks[0])})';
    return _names[cat];
  }

  List<int> cardsOf(int s) => [...hole[s], ...board];

  void _showdown() {
    final contenders = [for (var s = 0; s < players; s++) if (!folded[s]) s];
    _award(contenders, show: true);
  }

  /// Reparte el pozo (con pozos laterales si alguien fue con todo).
  void _award(List<int> contenders, {required bool show}) {
    showdown = show && contenders.length > 1;
    final sc = {for (final s in contenders) s: contenders.length == 1 ? 0 : score(cardsOf(s))};
    final remaining = List.of(put);
    while (remaining.any((x) => x > 0)) {
      final inPot = [for (final s in contenders) if (remaining[s] > 0) s];
      if (inPot.isEmpty) {
        // lo que sobra (de quienes se retiraron) va al mejor que queda
        final best = contenders.reduce((a, b) => sc[a]! >= sc[b]! ? a : b);
        won[best] += remaining.fold(0, (a, b) => a + b);
        break;
      }
      final lvl = inPot.map((s) => remaining[s]).reduce(min);
      var p = 0;
      for (var s = 0; s < players; s++) {
        final t = min(remaining[s], lvl);
        p += t;
        remaining[s] -= t;
      }
      final top = inPot.map((s) => sc[s]!).reduce(max);
      final ws = [for (var k = 1; k <= players; k++) (dealer + k) % players].where((s) => inPot.contains(s) && sc[s] == top).toList();
      for (var k = 0; k < ws.length; k++) {
        won[ws[k]] += p ~/ ws.length + (k < p % ws.length ? 1 : 0);
      }
    }
    for (var s = 0; s < players; s++) {
      chips[s] += won[s];
    }
    final topWon = won.reduce(max);
    handWinners = [for (var s = 0; s < players; s++) if (won[s] == topWon && topWon > 0) s];
    if (showdown) {
      for (final s in contenders) {
        if (s < raised.length && raised[s]) {
          shownRaises[s]++;
          if (!handWinners.contains(s)) lostRaises[s]++;
        }
      }
    }
    handOver = true;
    final live = [for (var s = 0; s < players; s++) if (chips[s] > 0) s];
    if (live.length <= 1) winner = live.isEmpty ? -1 : live.first;
  }

  static Poker replay(int variant, int players, int seed, List moves, {int startChips = 1000}) {
    final g = Poker(variant, players, seed, startChips: startChips);
    for (final m in moves) {
      final l = [for (final x in m as List) (x as num).toInt()];
      if (!g.apply(l[0] == 8 ? 0 : g.turn, l)) break;
    }
    return g;
  }

  // ---------------- la compu ----------------
  /// Probabilidad aproximada de ganar la mano (simulando cartas al azar de los demás).
  /// Ejemplos de las cartas que se guarda alguien que cambió [want] cartas (para imaginar su mano).
  List<List<int>> _keptLike(int want, List<int> pool, Random r) {
    final out = <List<int>>[];
    final deck = List.of(pool);
    for (var tries = 0; tries < 2500 && out.length < 40; tries++) {
      for (var k = 0; k < 5; k++) {
        final j = k + r.nextInt(deck.length - k);
        final t = deck[k];
        deck[k] = deck[j];
        deck[j] = t;
      }
      final cand = deck.sublist(0, 5);
      final m = discardMask(cand);
      var cnt = 0;
      for (var k = 0; k < 5; k++) {
        if (m & (1 << k) != 0) cnt++;
      }
      if (cnt == want) out.add([for (var k = 0; k < 5; k++) if (m & (1 << k) == 0) cand[k]]);
    }
    return out;
  }

  double equity(int seat, Random r, {int sims = 200}) {
    final opp = [for (var s = 0; s < players; s++) if (s != seat && !folded[s]) s].length;
    if (opp == 0) return 1;
    final known = {...hole[seat], ...board, if (variant == draw) ...thrown[seat]};
    final oppSeats = [for (var s = 0; s < players; s++) if (s != seat && !folded[s]) s];
    final rest = [for (var i = 0; i < 52; i++) if (!known.contains(i)) i];
    // tradicional: lo que se ve de cada rival es cuántas cartas cambió
    final kept = <List<List<int>>?>[
      for (final o in oppSeats)
        if (variant == draw && changed[o] >= 0) _keptLike(changed[o], rest, r) else null
    ];
    var wins = 0.0;
    for (var k = 0; k < sims; k++) {
      rest.shuffle(r);
      var p = 0;
      final mine = variant == holdem ? [...hole[seat], ...board, ...rest.sublist(0, 5 - board.length)] : hole[seat];
      p = variant == holdem ? 5 - board.length : 0;
      final my = score(mine);
      var best = true, tie = 0;
      final used = <int>{};
      for (var o = 0; o < opp; o++) {
        final List<int> theirs;
        if (variant == holdem) {
          theirs = [rest[p], rest[p + 1], ...mine.sublist(2)];
          p += 2;
        } else if (kept[o] != null && kept[o]!.isNotEmpty) {
          // memoria: si cambió pocas cartas es que ya tenía algo; uso lo que se habría guardado
          // una mano que, jugada con lógica, cambia esa misma cantidad
          final opts = kept[o]!;
          var base = opts[r.nextInt(opts.length)];
          if (base.any(used.contains)) base = const [];
          final free = [for (final c in rest.skip(p)) if (!used.contains(c) && !base.contains(c)) c];
          theirs = [...base, ...free.take(5 - base.length)];
          p += 5;
          used.addAll(theirs);
        } else {
          final free = [for (final c in rest.skip(p)) if (!used.contains(c)) c];
          theirs = free.sublist(0, 5);
          p += 5;
          used.addAll(theirs);
        }
        final ts = score(theirs);
        if (ts > my) {
          best = false;
          break;
        }
        if (ts == my) tie++;
      }
      if (best) wins += tie > 0 ? 1 / (tie + 1) : 1;
    }
    return wins / sims;
  }

  /// Qué cartas cambiar en el tradicional (máscara de bits): se queda con pares, tríos,
  /// color o escalera de 4, y si no, con las dos más altas.
  int discardFor(int seat) => discardMask(hole[seat]);

  int discardMask(List<int> h) {
    final vals = [for (final c in h) value(c)];
    final counts = <int, int>{};
    for (final v in vals) {
      counts[v] = (counts[v] ?? 0) + 1;
    }
    final cat = score(h) ~/ pow(15, 5).toInt();
    if (cat >= 4) return 0; // escalera o mejor: no se cambia
    // pares, tríos, póker
    if (counts.values.any((c) => c >= 2)) {
      var mask = 0;
      for (var k = 0; k < 5; k++) {
        if (counts[vals[k]]! < 2) mask |= 1 << k;
      }
      return mask;
    }
    // color de 4
    for (var su = 0; su < 4; su++) {
      final same = [for (var k = 0; k < 5; k++) if (h[k] ~/ 13 == su) k];
      if (same.length == 4) return [for (var k = 0; k < 5; k++) if (!same.contains(k)) 1 << k].reduce((a, b) => a | b);
    }
    // escalera de 4 abierta o cerrada
    final sorted = List.generate(5, (k) => k)..sort((a, b) => vals[a] - vals[b]);
    for (var skip = 0; skip < 5; skip++) {
      final keep = [for (final k in sorted) if (k != sorted[skip]) k];
      final kv = [for (final k in keep) vals[k]];
      if (kv.toSet().length == 4 && kv.reduce(max) - kv.reduce(min) <= 4) return 1 << sorted[skip];
    }
    // las dos más altas
    final byVal = List.generate(5, (k) => k)..sort((a, b) => vals[b] - vals[a]);
    var mask = 0;
    for (final k in byVal.skip(2)) {
      mask |= 1 << k;
    }
    return mask;
  }

  /// Jugada de la compu: 0 fácil, 1 normal, 2 difícil.
  List<int> cpu(int seat, Random r, {int level = 1, Persona persona = Persona.normal}) {
    if (drawPhase) return [3, discardFor(seat)];
    final sims = const [60, 160, 320][level];
    var eq = equity(seat, r, sims: sims);
    if (level == 0) eq = (eq + (r.nextDouble() - .5) * .3).clamp(0, 1);
    final call = toCall;
    final potNow = pot;
    final double odds = call == 0 ? 0 : call / (potNow + call);
    final stack = chips[seat] + bet[seat];
    final opp = [for (var s = 0; s < players; s++) if (s != seat && !folded[s]) s].length;
    // con más rivales hace falta más; el agresivo sube con menos, el cuidadoso pide más
    final strong = .5 + .5 / (opp + 1) - (persona.aggr - .5) * .12 + (persona.care - .5) * .06;
    var bluff = (level == 0 ? .03 : (level == 1 ? .06 : .09)) * persona.bluffMul / Persona.normal.bluffMul;
    if (level > 0) {
      // memoria: si al que subió se lo vio subir sin tener, se le cree menos; si los rivales
      // se retiran seguido, conviene tirarles más faroles
      if (call > 0 && lastRaiser >= 0 && lastRaiser != seat) eq = (eq + (bluffRate(lastRaiser) - .25) * (level == 2 ? .3 : .2)).clamp(0, 1);
      final rivals = [for (var s = 0; s < players; s++) if (s != seat && !folded[s]) s];
      if (rivals.isNotEmpty) {
        final fr = rivals.map(foldRate).reduce((a, b) => a + b) / rivals.length;
        bluff *= .5 + 1.5 * fr;
      }
    }
    int raiseTo(double frac) {
      final int want = curBet + max<int>(minRaise, (potNow * frac).round());
      return min<int>(stack, max<int>(want, curBet + minRaise));
    }

    if (eq > strong + .15 || (eq > strong && r.nextInt(3) == 0) || (call == 0 && r.nextDouble() < bluff)) {
      final to = raiseTo(eq > strong + .25 ? .9 : .55);
      if (to > curBet && (to - curBet >= minRaise || to == stack)) return [2, to];
    }
    if (call == 0) return [1];
    if (eq >= odds + (level == 2 ? .02 : .06) + (persona.care - .5) * .08 || call <= bb / 2) return [1];
    return [0];
  }
}
