import 'dart:math';

/// Un país del mapa: nombre, continente y posición en el dibujo (0..1000 × 0..560).
class Pais {
  final String name;
  final int cont;
  final double lon, lat;
  const Pais(this.name, this.cont, this.lon, this.lat);
  // proyección del dibujo (1000 × 560): longitud -170..190, latitud 82..-58
  double get x => TacticaMap.px(lon);
  double get y => TacticaMap.py(lat);
}

/// Mapa propio de Táctica Global: 44 países en 6 continentes.
class TacticaMap {
  static const conts = ['Norteamérica', 'Sudamérica', 'Europa', 'África', 'Asia', 'Oceanía'];
  static const bonus = [5, 3, 5, 3, 7, 2];
  /// Dónde va el nombre de cada continente en el dibujo.
  static const labels = [(150.0, 18.0), (375.0, 505.0), (510.0, 40.0), (430.0, 352.0), (790.0, 26.0), (840.0, 512.0)];
  /// Dónde se dibuja la ficha cuando el centro real queda muy pegado a un vecino.
  static const badge = {
    16: (428.0, 112.0), 17: (450.0, 172.0), 18: (480.0, 140.0), 19: (500.0, 100.0), 20: (516.0, 162.0), 21: (540.0, 120.0),
    12: (298.0, 470.0), 13: (338.0, 450.0), 14: (262.0, 512.0),
  };
  static double bx(int i) => badge[i]?.$1 ?? paises[i].x;
  static double by(int i) => badge[i]?.$2 ?? paises[i].y;
  static double px(double lon) => (lon + 170) / 360 * 1000;
  static double py(double lat) => (82 - lat) * 4.0;
  static const paises = [
    // Norteamérica (0..7)
    Pais('Alaska', 0, -152, 64), Pais('Yukón', 0, -128, 64), Pais('Canadá', 0, -100, 57), Pais('Groenlandia', 0, -41, 73),
    Pais('EE.UU. Oeste', 0, -114, 41), Pais('EE.UU. Este', 0, -86, 38), Pais('México', 0, -102, 23), Pais('Cuba', 0, -79, 21.6),
    // Sudamérica (8..14)
    Pais('Colombia', 1, -73, 5), Pais('Perú', 1, -75, -9), Pais('Brasil', 1, -50, -9), Pais('Bolivia', 1, -64, -17),
    Pais('Argentina', 1, -64, -35), Pais('Uruguay', 1, -56, -32.5), Pais('Chile', 1, -71.5, -40),
    // Europa (15..22)
    Pais('Islandia', 2, -19, 65), Pais('Gran Bretaña', 2, -3, 53.5), Pais('España', 2, -4, 40), Pais('Francia', 2, 2.5, 46.5),
    Pais('Alemania', 2, 11, 55), Pais('Italia', 2, 13, 43), Pais('Polonia', 2, 22, 52), Pais('Rusia', 2, 40, 59),
    // África (23..29)
    Pais('Marruecos', 3, -6, 29), Pais('Egipto', 3, 28, 25), Pais('Nigeria', 3, 4, 10), Pais('Etiopía', 3, 40, 8),
    Pais('Congo', 3, 22, -3), Pais('Sudáfrica', 3, 24, -27), Pais('Madagascar', 3, 46.8, -19.5),
    // Asia (30..39)
    Pais('Turquía', 4, 35, 39), Pais('Arabia', 4, 45, 23), Pais('Irán', 4, 55, 32), Pais('Kazajistán', 4, 68, 48),
    Pais('Siberia', 4, 110, 64), Pais('Mongolia', 4, 103, 47), Pais('China', 4, 108, 31), Pais('India', 4, 78, 20),
    Pais('Japón', 4, 138.5, 37), Pais('Vietnam', 4, 104, 15),
    // Oceanía (40..43)
    Pais('Indonesia', 5, 112, -1.5), Pais('Papúa', 5, 142, -5.5), Pais('Australia', 5, 134, -25), Pais('Nueva Zelanda', 5, 173, -41),
  ];
  static const _links = [
    (0, 1), (0, 4), (0, 34), (1, 2), (1, 4), (2, 3), (2, 4), (2, 5), (3, 15), (4, 5), (4, 6), (5, 6), (5, 7), (6, 7), (6, 8), (7, 8),
    (8, 9), (8, 10), (9, 10), (9, 11), (9, 14), (10, 11), (10, 12), (10, 13), (10, 25), (11, 12), (11, 14), (12, 13), (12, 14),
    (15, 16), (16, 18), (16, 19), (17, 18), (17, 23), (18, 19), (18, 20), (19, 20), (19, 21), (20, 24), (21, 22), (21, 30), (22, 30), (22, 33), (22, 34),
    (23, 24), (23, 25), (24, 25), (24, 26), (24, 30), (24, 31), (25, 26), (25, 27), (26, 27), (26, 28), (26, 29), (26, 31), (27, 28), (28, 29),
    (30, 31), (30, 32), (31, 32), (31, 37), (32, 37), (32, 33), (33, 34), (33, 35), (33, 36), (33, 37), (34, 35), (34, 38), (35, 36), (35, 38),
    (36, 37), (36, 39), (36, 38), (37, 39), (39, 40), (40, 41), (40, 42), (41, 42), (42, 43),
  ];
  /// Cruces por mar (se dibujan punteados).
  static const sea = {(0, 34), (3, 15), (10, 25), (17, 23), (20, 24), (39, 40), (42, 43), (16, 18), (16, 19), (15, 16), (2, 3), (5, 7), (6, 7), (7, 8), (24, 30), (26, 29), (28, 29), (26, 31), (34, 38), (35, 38), (36, 38), (40, 41), (40, 42), (41, 42)};
  static final List<List<int>> adj = () {
    final a = List.generate(paises.length, (_) => <int>[]);
    for (final (x, y) in _links) {
      a[x].add(y);
      a[y].add(x);
    }
    return a;
  }();
  static List<int> inCont(int c) => [for (var i = 0; i < paises.length; i++) if (paises[i].cont == c) i];
}

/// Objetivo secreto.
class Objetivo {
  final List<int> fullConts; // continentes completos
  final Map<int, int> extra; // continente -> cuántos países además
  final int destroy; // asiento a destruir (-1 si no)
  final int perCont; // al menos tantos países en cada continente (0 si no)
  const Objetivo({this.fullConts = const [], this.extra = const {}, this.destroy = -1, this.perCont = 0});
}

/// Táctica Global: estrategia por turnos con dados. De 2 a 6 jugadores (la compu llena lugares).
/// Turno: 1) refuerzos (y canje de tarjetas), 2) ataques con dados, 3) reagrupar, y fin.
/// Ataque: el atacante tira hasta 3 dados (uno menos que sus ejércitos) y el defensor hasta 3;
/// se comparan de mayor a menor y el empate lo gana quien defiende.
/// Se gana cumpliendo el objetivo secreto o el común: ocupar [common] países.
/// Jugadas: [0, país, n] poner · [1, desde, hacia, dados del atacante..., dados del defensor...]
/// · [2, n] pasar ejércitos al país conquistado · [3] terminar ataques · [4, desde, hacia, n] reagrupar
/// · [5] terminar el turno · [6, i, j, k] canjear tarjetas.
class Tactica {
  static const common = 26;
  final int players, seed;
  late List<int> owner, armies;
  late List<bool> alive;
  late List<Objetivo> goals;
  late List<List<int>> cards; // tarjetas en la mano (índice de país; 44 y 45 son comodines)
  late List<int> exchanges;
  List<int> _deck = [], _discard = [];
  int turn = 0, phase = 0, pending = 0; // fase: 0 inicial, 1 refuerzos, 2 ataque, 3 pasar ejércitos, 4 reagrupar
  int initStage = 0; // en la fase inicial: 0 (poner 5) y 1 (poner 3)
  int conquered = 0; // países conquistados en este turno
  int lastFrom = -1, lastTo = -1, lastWon = -1;
  List<int> lastAtk = [], lastDef = [];
  int lastAtkLoss = 0, lastDefLoss = 0;
  bool lastConquest = false;
  int? winner;
  bool winByCommon = false;
  int eliminatedNow = -1;
  late List<int> eliminatedBy;
  late List<int> arrived; // ejércitos que llegaron reagrupando (no se vuelven a mover)
  final List<List<int>> history = [];
  final List<int> movers = [];
  late final Random _r;

  int get n => TacticaMap.paises.length;

  Tactica(this.players, this.seed) {
    _r = Random(seed * 7919 + 17);
    owner = List.filled(n, 0);
    armies = List.filled(n, 1);
    alive = List.filled(players, true);
    eliminatedBy = List.filled(players, -1);
    arrived = List.filled(n, 0);
    // repartir países
    final order = List.generate(n, (i) => i)..shuffle(_r);
    for (var k = 0; k < n; k++) {
      owner[order[k]] = k % players;
    }
    // objetivos
    final pool = <Objetivo>[
      const Objetivo(fullConts: [1, 3]),
      const Objetivo(fullConts: [0, 5], extra: {3: 2}),
      const Objetivo(fullConts: [2, 1]),
      const Objetivo(fullConts: [4], extra: {1: 2}),
      const Objetivo(fullConts: [2, 5], extra: {4: 3}),
      const Objetivo(fullConts: [3, 5], extra: {2: 4}),
      const Objetivo(fullConts: [0], extra: {2: 4}),
      const Objetivo(perCont: 3),
    ];
    goals = [];
    for (var s = 0; s < players; s++) {
      final opts = [...pool, for (var t = 0; t < players; t++) if (t != s) Objetivo(destroy: t)];
      goals.add(opts[_r.nextInt(opts.length)]);
    }
    cards = List.generate(players, (_) => <int>[]);
    exchanges = List.filled(players, 0);
    _deck = [for (var i = 0; i < n + 2; i++) i]..shuffle(_r);
    phase = 0;
    initStage = 0;
    turn = 0;
    pending = 5;
  }

  bool get over => winner != null;
  int countOf(int s) => owner.where((o) => o == s).length;
  int armiesOf(int s) => [for (var i = 0; i < n; i++) if (owner[i] == s) armies[i]].fold(0, (a, b) => a + b);
  static int symbol(int card) => card >= 44 ? 3 : card % 3; // 0 escudo, 1 ancla, 2 estrella, 3 comodín
  int exchangeValue(int s) => exchanges[s] < 3 ? [4, 7, 10][exchanges[s]] : 10 + 5 * (exchanges[s] - 2);

  List<int> ownedIn(int s, int cont) => [for (final i in TacticaMap.inCont(cont)) if (owner[i] == s) i];
  bool hasCont(int s, int cont) => TacticaMap.inCont(cont).every((i) => owner[i] == s);

  int reinforcements(int s) {
    var r = max(3, countOf(s) ~/ 2);
    for (var c = 0; c < TacticaMap.conts.length; c++) {
      if (hasCont(s, c)) r += TacticaMap.bonus[c];
    }
    return r;
  }

  String goalText(int s) {
    final g = goals[s];
    if (g.destroy >= 0) return 'Destruir al ejército ${colorNames[g.destroy]}';
    if (g.perCont > 0) return 'Ocupar ${g.perCont} países en cada continente';
    final parts = [for (final c in g.fullConts) TacticaMap.conts[c]];
    final ex = [for (final e in g.extra.entries) '${e.value} países de ${TacticaMap.conts[e.key]}'];
    return 'Conquistar ${parts.join(' y ')}${ex.isEmpty ? '' : ', y además ${ex.join(', ')}'}';
  }

  static const colorNames = ['rojo', 'azul', 'verde', 'amarillo', 'violeta', 'naranja'];

  bool goalDone(int s) {
    if (countOf(s) >= common) return true;
    final g = goals[s];
    if (g.destroy >= 0) {
      // si lo destruyó otro (o no está), vale el objetivo común
      return !alive[g.destroy] && eliminatedBy[g.destroy] == s;
    }
    if (g.perCont > 0) {
      for (var c = 0; c < TacticaMap.conts.length; c++) {
        if (ownedIn(s, c).length < min(g.perCont, TacticaMap.inCont(c).length)) return false;
      }
      return true;
    }
    for (final c in g.fullConts) {
      if (!hasCont(s, c)) return false;
    }
    for (final e in g.extra.entries) {
      if (ownedIn(s, e.key).length < e.value) return false;
    }
    return true;
  }

  /// Avance del objetivo: (logrado, total) aproximado, para mostrar.
  (int, int) goalProgress(int s) {
    final g = goals[s];
    if (g.destroy >= 0) return (alive[g.destroy] ? 0 : 1, 1);
    if (g.perCont > 0) {
      var have = 0;
      for (var c = 0; c < 6; c++) {
        have += min(g.perCont, ownedIn(s, c).length);
      }
      return (have, g.perCont * 6);
    }
    var have = 0, tot = 0;
    for (final c in g.fullConts) {
      have += ownedIn(s, c).length;
      tot += TacticaMap.inCont(c).length;
    }
    for (final e in g.extra.entries) {
      have += min(e.value, ownedIn(s, e.key).length);
      tot += e.value;
    }
    return (have, tot);
  }

  int atkDice(int from) => min(3, armies[from] - 1);
  int defDice(int to) => min(3, armies[to]);

  bool canAttack(int s, int from, int to) =>
      phase == 2 && turn == s && owner[from] == s && owner[to] != s && armies[from] >= 2 && TacticaMap.adj[from].contains(to);

  int movable(int c) => max(0, armies[c] - 1 - arrived[c]);

  bool validExchange(List<int> cs) {
    if (cs.length != 3) return false;
    final sy = cs.map(symbol).toList();
    final real = sy.where((x) => x != 3).toList();
    if (real.toSet().length <= 1) return true; // tres iguales (con comodines)
    return real.toSet().length == real.length; // todos distintos
  }

  int get actor => over ? -1 : turn;

  bool apply(int s, List<int> m) {
    if (over || m.isEmpty || s != turn) return false;
    // jugadas con países (poner, atacar, reagrupar): los países tienen que existir
    final countryArgs = switch (m[0]) { 0 => 1, 1 || 4 => 2, _ => 0 };
    if (m.length < 1 + countryArgs) return false;
    for (var i = 1; i <= countryArgs; i++) {
      if (m[i] < 0 || m[i] >= n) return false;
    }
    final ok = _apply(s, m);
    if (ok) {
      history.add(List.of(m));
      movers.add(s);
    }
    return ok;
  }

  bool _apply(int s, List<int> m) {
    switch (m[0]) {
      case 0: // poner
        if (m.length < 3 || (phase != 0 && phase != 1)) return false;
        final c = m[1], k = m[2];
        if (c < 0 || c >= n || owner[c] != s || k < 1 || k > pending) return false;
        if (phase == 1 && cards[s].length >= 5) return false; // con 5 tarjetas hay que canjear primero
        armies[c] += k;
        pending -= k;
        if (pending == 0) {
          if (phase == 0) {
            _nextInit();
          } else {
            phase = 2;
          }
        }
        return true;
      case 6: // canje
        if (phase != 1 || m.length < 4) return false;
        final idx = m.sublist(1, 4);
        if (idx.toSet().length != 3 || idx.any((i) => i < 0 || i >= cards[s].length)) return false;
        final cs = [for (final i in idx) cards[s][i]];
        if (!validExchange(cs)) return false;
        pending += exchangeValue(s);
        exchanges[s]++;
        // si una tarjeta es de un país propio, 2 ejércitos ahí
        for (final c in cs) {
          if (c < n && owner[c] == s) armies[c] += 2;
        }
        for (final c in cs) {
          cards[s].remove(c);
        }
        _discard.addAll(cs);
        return true;
      case 1: // atacar
        if (m.length < 3) return false;
        final from = m[1], to = m[2];
        if (!canAttack(s, from, to)) return false;
        final a = atkDice(from), d = defDice(to);
        if (m.length != 3 + a + d) return false;
        final ad = m.sublist(3, 3 + a), dd = m.sublist(3 + a);
        if ([...ad, ...dd].any((v) => v < 1 || v > 6)) return false;
        final sa = List.of(ad)..sort((x, y) => y - x);
        final sd = List.of(dd)..sort((x, y) => y - x);
        var la = 0, ld = 0;
        for (var k = 0; k < min(a, d); k++) {
          if (sa[k] > sd[k]) {
            ld++;
          } else {
            la++;
          }
        }
        armies[from] -= la;
        armies[to] -= ld;
        lastFrom = from;
        lastTo = to;
        lastAtk = sa;
        lastDef = sd;
        lastAtkLoss = la;
        lastDefLoss = ld;
        lastConquest = false;
        eliminatedNow = -1;
        if (armies[to] <= 0) {
          final prev = owner[to];
          owner[to] = s;
          armies[to] = 0;
          conquered++;
          lastConquest = true;
          phase = 3;
          if (countOf(prev) == 0) {
            alive[prev] = false;
            eliminatedBy[prev] = s;
            eliminatedNow = prev;
            cards[s].addAll(cards[prev]);
            cards[prev].clear();
          }
          _checkWin(s);
        }
        return true;
      case 2: // pasar ejércitos al conquistado
        if (phase != 3 || m.length < 2) return false;
        final k = m[1];
        if (k < 1 || k > min(3, armies[lastFrom] - 1)) return false;
        armies[lastFrom] -= k;
        armies[lastTo] += k;
        phase = 2;
        return true;
      case 3: // terminar ataques
        if (phase != 2) return false;
        phase = 4;
        return true;
      case 4: // reagrupar
        if ((phase != 4 && phase != 2) || m.length < 4) return false;
        final from = m[1], to = m[2], k = m[3];
        if (owner[from] != s || owner[to] != s || !TacticaMap.adj[from].contains(to) || k < 1 || k > movable(from)) return false;
        phase = 4;
        armies[from] -= k;
        armies[to] += k;
        arrived[to] += k;
        return true;
      case 5: // terminar turno
        if (phase != 2 && phase != 4) return false;
        if (conquered > 0) _draw(s);
        _nextTurn();
        return true;
    }
    return false;
  }

  void _draw(int s) {
    if (_deck.isEmpty) {
      _deck = List.of(_discard)..shuffle(_r);
      _discard = [];
    }
    if (_deck.isNotEmpty) cards[s].add(_deck.removeLast());
  }

  void _checkWin(int s) {
    if (goalDone(s)) {
      winner = s;
      winByCommon = countOf(s) >= common && !_specificDone(s);
    }
  }

  bool _specificDone(int s) {
    final saved = countOf(s);
    if (saved < common) return true;
    final g = goals[s];
    if (g.destroy >= 0) return !alive[g.destroy] && eliminatedBy[g.destroy] == s;
    return false;
  }

  void _nextInit() {
    // siguiente jugador en la colocación inicial
    var t = turn + 1;
    if (t >= players) {
      t = 0;
      initStage++;
    }
    if (initStage >= 2) {
      turn = 0;
      _startTurn();
      return;
    }
    turn = t;
    pending = initStage == 0 ? 5 : 3;
  }

  void _nextTurn() {
    var t = turn;
    do {
      t = (t + 1) % players;
    } while (!alive[t]);
    turn = t;
    _startTurn();
  }

  void _startTurn() {
    phase = 1;
    conquered = 0;
    arrived = List.filled(n, 0);
    pending = reinforcements(turn);
  }

  static Tactica replay(int players, int seed, List moves) {
    final g = Tactica(players, seed);
    for (final m in moves) {
      final mv = [for (final x in m as List) (x as num).toInt()];
      if (!g.apply(g.turn, mv)) break;
    }
    return g;
  }

  // ---------------- compu ----------------
  /// El continente que la compu quiere: el que más le conviene completar.
  int _targetCont(int s) {
    final g = goals[s];
    var best = 0;
    var bv = -1e9;
    for (var c = 0; c < 6; c++) {
      final all = TacticaMap.inCont(c).length;
      final mine = ownedIn(s, c).length;
      var v = mine / all * 10 - (all - mine) * .8 + TacticaMap.bonus[c] * .3;
      if (g.fullConts.contains(c)) v += 6;
      if (g.extra.containsKey(c)) v += 2;
      if (v > bv) {
        bv = v;
        best = c;
      }
    }
    return best;
  }

  int _threat(int c) => [for (final o in TacticaMap.adj[c]) if (owner[o] != owner[c]) armies[o]].fold(0, (a, b) => a + b);

  /// Próxima jugada de la compu. Para atacar devuelve [1, desde, hacia] (los dados los pone quien llama).
  List<int> cpu(int s, Random r, {int level = 1}) {
    if (phase == 1 && cards[s].length >= 3) {
      final ex = _findExchange(cards[s]);
      if (ex != null) return [6, ...ex];
    }
    if (phase == 0 || phase == 1) {
      final tc = _targetCont(s);
      final mine = [for (var i = 0; i < n; i++) if (owner[i] == s) i];
      var best = mine.first;
      var bv = -1e9;
      for (final c in mine) {
        final t = _threat(c);
        if (t == 0) continue;
        var v = t - armies[c] * .6 + (TacticaMap.paises[c].cont == tc ? 4 : 0);
        // si tiene un vecino enemigo de su continente objetivo, mejor
        if (TacticaMap.adj[c].any((o) => owner[o] != s && TacticaMap.paises[o].cont == tc)) v += 3;
        if (level == 0) v += r.nextDouble() * 6;
        if (v > bv) {
          bv = v;
          best = c;
        }
      }
      final k = phase == 0 ? pending : max(1, min(pending, 3));
      return [0, best, k];
    }
    if (phase == 3) return [2, min(3, armies[lastFrom] - 1)];
    if (phase == 2) {
      final tc = _targetCont(s);
      final ratio = [1.0, 1.4, 1.2][level];
      var best = (-1, -1);
      var bv = -1e9;
      for (var c = 0; c < n; c++) {
        if (owner[c] != s || armies[c] < 3) continue;
        for (final o in TacticaMap.adj[c]) {
          if (owner[o] == s) continue;
          if (armies[c] - 1 < armies[o] * ratio) continue;
          var v = (armies[c] - armies[o]).toDouble();
          if (TacticaMap.paises[o].cont == tc) v += 5;
          final g = goals[s];
          if (g.destroy == owner[o]) v += 6;
          if (g.fullConts.contains(TacticaMap.paises[o].cont)) v += 3;
          if (v > bv) {
            bv = v;
            best = (c, o);
          }
        }
      }
      // como mucho una cantidad razonable de ataques por turno
      if (best.$1 >= 0 && history.length - _turnStartLen < 60) return [1, best.$1, best.$2];
      return [3];
    }
    if (phase == 4) {
      // mover ejércitos de países sin enemigos al vecino más amenazado
      for (var c = 0; c < n; c++) {
        if (owner[c] != s || movable(c) == 0 || _threat(c) > 0) continue;
        var to = -1, tv = -1;
        for (final o in TacticaMap.adj[c]) {
          if (owner[o] != s) continue;
          final t = _threat(o) + (TacticaMap.adj[o].any((x) => owner[x] != s) ? 1 : 0);
          if (t > tv) {
            tv = t;
            to = o;
          }
        }
        if (to >= 0 && tv > 0) return [4, c, to, movable(c)];
      }
      return [5];
    }
    return [5];
  }

  int get _turnStartLen {
    // jugadas desde que empezó el turno actual
    var k = history.length;
    while (k > 0 && movers[k - 1] == turn && history[k - 1][0] != 5) {
      k--;
    }
    return k;
  }

  List<int>? _findExchange(List<int> hand) {
    for (var a = 0; a < hand.length; a++) {
      for (var b = a + 1; b < hand.length; b++) {
        for (var c = b + 1; c < hand.length; c++) {
          if (validExchange([hand[a], hand[b], hand[c]])) return [a, b, c];
        }
      }
    }
    return null;
  }
}
