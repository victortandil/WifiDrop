import 'dart:math';

import 'personas.dart';

/// Doble Cara: cartas de colores con dos lados (claro y oscuro). De 2 a 4 jugadores.
/// Cada carta física tiene una cara clara y una oscura; se juega con el lado activo y los demás
/// ven el otro lado de tus cartas. Al tirar un VOLTEAR se dan vuelta todas las cartas.
///
/// Caras (color*13 + tipo, o comodín):
///   tipos 0..8 = números 1..9 · 9 = +1 (claro) / +5 (oscuro) · 10 = reversa
///   11 = saltea (claro) / saltea a todos (oscuro) · 12 = voltear
///   52 = comodín · 53 = comodín +2 (claro) / comodín «robá color» (oscuro)
/// Colores claros: azul, rojo, verde, amarillo. Oscuros: rosa, turquesa, naranja, violeta.
///
/// Jugadas: [0, carta, color] tirar (el color solo cuenta para comodines) · [1] robar
/// · [3] pasar (después de robar) · [-1] siguiente mano.
class Doble {
  static const wild = 52, wildDraw = 53;
  static const lightNames = ['azul', 'rojo', 'verde', 'amarillo'];
  static const darkNames = ['rosa', 'turquesa', 'naranja', 'violeta'];
  final int players, seed, target; // target 0 = una sola mano
  late List<int> scores;
  late List<int> light, dark; // cara de cada carta física
  int round = -1, dealer = -1, turn = 0, dir = 1;
  bool darkSide = false;
  int color = 0; // color activo
  List<int> _deck = [];
  int _pos = 0, _reshuffles = 0;
  List<List<int>> hands = [];
  List<int> pile = [];
  int drawnCard = -1; // la que acaba de robar (solo esa puede tirar)
  bool roundOver = false;
  /// Colores con los que cada uno tuvo que robar (se acuerdan todos): probablemente no los tiene.
  List<Set<int>> lacks = [];
  int? winner, roundWinner;
  int roundPoints = 0;
  // para animaciones y mensajes
  String lastEvent = '';
  int lastActor = -1, lastPlayed = -1, lastDrawCount = 0, lastVictim = -1, flips = 0;
  final List<List<int>> history = [];
  final List<int> movers = [];

  Doble(this.players, this.seed, {this.target = 0}) {
    scores = List.filled(players, 0);
    // armar las 112 cartas: cada lado con su composición, emparejados al azar
    final r = Random(seed * 131 + 7);
    List<int> side() {
      final s = <int>[];
      for (var c = 0; c < 4; c++) {
        for (var t = 0; t <= 12; t++) {
          s.add(c * 13 + t);
          s.add(c * 13 + t);
        }
      }
      for (var k = 0; k < 4; k++) {
        s.add(wild);
        s.add(wildDraw);
      }
      return s;
    }

    light = side()..shuffle(r);
    dark = side()..shuffle(r);
    _newRound();
  }

  bool get over => winner != null;
  int face(int card) => darkSide ? dark[card] : light[card];
  int backFace(int card) => darkSide ? light[card] : dark[card];
  static bool isWild(int f) => f >= 52;
  static int colorOf(int f) => f >= 52 ? -1 : f ~/ 13;
  static int kindOf(int f) => f >= 52 ? f : f % 13;
  int get top => pile.last;
  int get topFace => face(top);
  int get deckLeft => _deck.length - _pos;
  int get deckTop => deckLeft > 0 ? _deck[_pos] : -1;

  /// Puntos de una cara para el que gana la mano.
  int points(int f) {
    if (f == wild) return 40;
    if (f == wildDraw) return darkSide ? 60 : 50;
    final k = f % 13;
    if (k <= 8) return k + 1;
    if (k == 9) return darkSide ? 20 : 10;
    if (k == 11 && darkSide) return 30;
    return 20;
  }

  String faceName(int f) {
    if (f == wild) return 'comodín';
    if (f == wildDraw) return darkSide ? 'comodín robá color' : 'comodín +2';
    final c = (darkSide ? darkNames : lightNames)[f ~/ 13];
    final k = f % 13;
    if (k <= 8) return '${k + 1} $c';
    return '${switch (k) {
      9 => darkSide ? '+5' : '+1',
      10 => 'reversa',
      11 => darkSide ? 'saltea a todos' : 'saltea',
      _ => 'voltear',
    }} $c';
  }

  void _newRound() {
    round++;
    dealer = (dealer + 1) % players;
    darkSide = false;
    dir = 1;
    _deck = [for (var i = 0; i < 112; i++) i]..shuffle(Random(seed * 7919 + round * 131));
    _pos = 0;
    _reshuffles = 0;
    hands = List.generate(players, (_) => <int>[]);
    for (var k = 0; k < 7; k++) {
      for (var j = 1; j <= players; j++) {
        hands[(dealer + j) % players].add(_deck[_pos++]);
      }
    }
    // la primera del pozo: un número (las demás vuelven al fondo)
    while (kindOf(light[_deck[_pos]]) > 8 || isWild(light[_deck[_pos]])) {
      final c = _deck.removeAt(_pos);
      _deck.add(c);
    }
    pile = [_deck[_pos++]];
    color = colorOf(topFace);
    turn = (dealer + 1) % players;
    roundOver = false;
    lacks = List.generate(players, (_) => <int>{});
    roundWinner = null;
    roundPoints = 0;
    drawnCard = -1;
    lastEvent = '';
    lastPlayed = -1;
    lastDrawCount = 0;
    lastVictim = -1;
  }

  int _step(int s, [int n = 1]) => ((s + dir * n) % players + players) % players;

  bool _matches(int f) {
    if (isWild(f)) return true;
    final tf = topFace;
    if (colorOf(f) == color) return true;
    return !isWild(tf) && kindOf(f) == kindOf(tf);
  }

  /// ¿Puede tirar esta carta? (Los comodines que hacen robar solo si no tenés el color.)
  bool canPlay(int seat, int card) {
    if (!hands[seat].contains(card)) return false;
    if (drawnCard >= 0 && card != drawnCard) return false;
    final f = face(card);
    if (!_matches(f)) return false;
    if (f == wildDraw) return !hands[seat].any((c) => c != card && colorOf(face(c)) == color);
    return true;
  }

  List<int> playable(int seat) => [for (final c in hands[seat]) if (canPlay(seat, c)) c];

  int get actor => roundOver ? -1 : turn;

  bool canMove(int seat, List<int> mv) {
    if (over || mv.isEmpty) return false;
    if (mv[0] == -1) return roundOver;
    if (roundOver || seat != turn) return false;
    switch (mv[0]) {
      case 0:
        if (mv.length < 2 || !canPlay(seat, mv[1])) return false;
        if (isWild(face(mv[1])) && (mv.length < 3 || mv[2] < 0 || mv[2] > 3)) return false;
        return true;
      case 1:
        return drawnCard < 0;
      case 3:
        return drawnCard >= 0;
    }
    return false;
  }

  int _drawOne(int seat) {
    if (deckLeft == 0) _reshuffle();
    if (deckLeft == 0) return -1; // no queda nada (rarísimo)
    final c = _deck[_pos++];
    hands[seat].add(c);
    return c;
  }

  void _reshuffle() {
    if (pile.length <= 1) return;
    final t = pile.removeLast();
    _reshuffles++;
    _deck = List.of(pile)..shuffle(Random(seed * 31 + round * 977 + _reshuffles));
    _pos = 0;
    pile = [t];
  }

  bool apply(int seat, List<int> mv) {
    if (seat < 0 || seat >= players || !canMove(seat, mv)) return false;
    history.add(List.of(mv));
    movers.add(seat);
    lastActor = seat;
    lastDrawCount = 0;
    lastVictim = -1;
    switch (mv[0]) {
      case -1:
        _newRound();
      case 1:
        if (seat < lacks.length) lacks[seat].add(color);
        drawnCard = _drawOne(seat);
        lastPlayed = -1;
        lastEvent = 'J${seat + 1} roba';
        if (drawnCard < 0 || !canPlay(seat, drawnCard)) {
          drawnCard = -1;
          turn = _step(seat);
        }
      case 3:
        drawnCard = -1;
        lastPlayed = -1;
        lastEvent = 'J${seat + 1} pasa';
        turn = _step(seat);
      case 0:
        _play(seat, mv[1], mv.length > 2 ? mv[2] : -1);
    }
    return true;
  }

  void _play(int seat, int card, int pick) {
    final f = face(card);
    hands[seat].remove(card);
    pile.add(card);
    drawnCard = -1;
    lastPlayed = card;
    lastEvent = 'J${seat + 1} tira ${faceName(f)}';
    color = isWild(f) ? pick : colorOf(f);
    if (seat < lacks.length && !isWild(f)) lacks[seat].remove(colorOf(f));
    if (hands[seat].isEmpty) {
      // los castigos de la última carta igual se aplican
      _effects(seat, f);
      _endRound(seat);
      return;
    }
    turn = _effects(seat, f);
  }

  /// Aplica el efecto y devuelve a quién le toca.
  int _effects(int seat, int f) {
    final next = _step(seat);
    if (f == wildDraw) {
      if (!darkSide) {
        _give(next, 2);
      } else {
        // roba hasta que le salga el color elegido
        var n = 0;
        while (n < 40) {
          final c = _drawOne(next);
          if (c < 0) break;
          n++;
          if (colorOf(face(c)) == color) break;
        }
        lastDrawCount = n;
        lastVictim = next;
      }
      return _step(seat, 2);
    }
    if (isWild(f)) return next;
    switch (kindOf(f)) {
      case 9:
        _give(next, darkSide ? 5 : 1);
        return _step(seat, 2);
      case 10:
        dir = -dir;
        return players == 2 ? seat : _step(seat);
      case 11:
        return darkSide ? seat : _step(seat, 2);
      case 12:
        _flip(seat);
        return _step(seat);
    }
    return next;
  }

  void _give(int s, int n) {
    for (var k = 0; k < n; k++) {
      _drawOne(s);
    }
    lastDrawCount = n;
    lastVictim = s;
  }

  void _flip(int seat) {
    darkSide = !darkSide;
    flips++;
    for (final l in lacks) {
      l.clear(); // del otro lado los colores son otros
    }
    // el mazo y el pozo se dan vuelta (se invierte el orden)
    final rest = _deck.sublist(_pos).reversed.toList();
    _deck = rest;
    _pos = 0;
    pile = pile.reversed.toList();
    final tf = topFace;
    if (isWild(tf)) {
      // si arriba queda un comodín, elige el color quien volteó: el que más tiene
      final cnt = List.filled(4, 0);
      for (final c in hands[seat]) {
        final cc = colorOf(face(c));
        if (cc >= 0) cnt[cc]++;
      }
      color = cnt.indexOf(cnt.reduce(max));
    } else {
      color = colorOf(tf);
    }
  }

  void _endRound(int s) {
    roundOver = true;
    roundWinner = s;
    var pts = 0;
    for (var p = 0; p < players; p++) {
      for (final c in hands[p]) {
        pts += points(face(c));
      }
    }
    roundPoints = pts;
    scores[s] += pts;
    if (target == 0 || scores[s] >= target) winner = s;
  }

  // ---------------- compu ----------------
  int bestColor(int seat, {int except = -1}) {
    final cnt = List.filled(4, 0);
    for (final c in hands[seat]) {
      if (c == except) continue;
      final cc = colorOf(face(c));
      if (cc >= 0) cnt[cc]++;
    }
    return cnt.indexOf(cnt.reduce(max));
  }

  /// Color a elegir con un comodín: de los que tengo, y si me acuerdo de que el siguiente
  /// tuvo que robar con algún color, mejor ese.
  int smartColor(int seat, int except, int level) {
    final cnt = List.filled(4, 0.0);
    for (final c in hands[seat]) {
      if (c == except) continue;
      final cc = colorOf(face(c));
      if (cc >= 0) cnt[cc] += 1;
    }
    if (level >= 1 && lacks.isNotEmpty) {
      for (final cc in lacks[_step(seat)]) {
        cnt[cc] += level == 2 ? 1.6 : 1.1;
      }
    }
    var b = 0;
    for (var k = 1; k < 4; k++) {
      if (cnt[k] > cnt[b]) b = k;
    }
    return b;
  }

  List<int> cpu(int seat, Random r, {int level = 1, Persona persona = Persona.normal}) {
    if (roundOver) return [-1];
    final opts = playable(seat);
    if (opts.isEmpty) return drawnCard >= 0 ? [3] : [1];
    final next = _step(seat);
    final nextFew = hands[next].length <= 2;
    int score(int c) {
      final f = face(c);
      var v = 0;
      if (level == 0) return r.nextInt(10);
      // guardar comodines para después, salvo apuro
      // el cuidadoso se guarda los comodines; el impulsivo los larga
      if (isWild(f)) v -= nextFew ? -10 : (4 + 8 * persona.care).round();
      final k = kindOf(f);
      if (!isWild(f) && k >= 9) v += nextFew ? 12 : (1 + 5 * persona.aggr).round(); // el agresivo castiga enseguida // castigos: mejor cuando el otro está por ganar
      if (!isWild(f) && k <= 8) v += 2 + k ~/ 3; // largar los números altos
      if (!isWild(f) && colorOf(f) == bestColor(seat, except: c)) v += 3;
      // voltear: conviene si mis cartas del otro lado son mejores (menos castigos de 5 en contra)
      if (!isWild(f) && k == 12) v += level >= 2 ? (hands[seat].length > 3 ? 1 : 5) : 2;
      if (f == wildDraw) v += nextFew ? 15 : 4;
      // memoria: si el siguiente robó con este color, dejárselo así lo hace robar otra vez
      if (!isWild(f) && lacks.isNotEmpty && lacks[next].contains(colorOf(f))) v += level == 2 ? 5 : 3;
      return v;
    }

    opts.sort((a, b) => score(b) - score(a));
    final c = opts.first;
    final f = face(c);
    return [0, c, isWild(f) ? smartColor(seat, c, level) : 0];
  }

  static Doble replay(int players, int seed, int target, List moves) {
    final g = Doble(players, seed, target: target);
    for (final m in moves) {
      final mv = [for (final x in m as List) (x as num).toInt()];
      final s = mv[0] == -1 ? 0 : g.turn;
      if (!g.apply(s, mv)) break;
    }
    return g;
  }
}
