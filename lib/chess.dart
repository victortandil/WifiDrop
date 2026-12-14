import 'dart:math';

/// Ajedrez de 2 (tablero clásico) o de 4 jugadores (tablero en cruz de 14×14 sin las
/// esquinas de 3×3, como el ajedrez de cuatro clásico). Reglas normales; en el de 4 juegan de a uno
/// por turno y gana el último en pie (se queda afuera quien recibe mate o pierde el rey).
///
/// Casillas: índice r * size + c. Pieza = (dueño + 1) * 10 + tipo; 0 vacío; -1 fuera de la cruz.
class Chess {
  static const pawn = 1, knight = 2, bishop = 3, rook = 4, queen = 5, king = 6;
  static const values = [0, 100, 300, 320, 500, 900, 0];

  final int players; // 2 o 4
  final int size; // 8 o 14
  late List<int> board;
  int turn = 0;
  late List<bool> alive;
  final List<int> out = []; // en el orden en que quedaron afuera
  int? winner; // asiento ganador; -1 = tablas
  String endReason = '';
  int ep = -1, epOwner = -1; // casilla de captura al paso disponible (solo en la jugada siguiente)
  final Set<int> moved = {}; // casillas de origen de reyes y torres que ya se movieron
  final List<List<int>> history = []; // [desde, hasta, coronación]
  final List<int> movers = []; // quién hizo cada jugada del historial
  int quiet = 0; // medias jugadas sin captura ni peón (regla de 50)
  int lastFrom = -1, lastTo = -1;
  final Map<int, int> reps = {}; // cuántas veces se vio cada posición (para tablas por repetición)

  Chess(this.players) : size = players == 4 ? 14 : 8 {
    alive = List.filled(players, true);
    board = List.filled(size * size, 0);
    for (var i = 0; i < size * size; i++) {
      if (!valid(i ~/ size, i % size)) board[i] = -1;
    }
    const back = [rook, knight, bishop, queen, king, bishop, knight, rook];
    if (players == 2) {
      for (var c = 0; c < 8; c++) {
        board[7 * 8 + c] = _p(0, back[c]);
        board[6 * 8 + c] = _p(0, pawn);
        board[c] = _p(1, back[c]);
        board[8 + c] = _p(1, pawn);
      }
    } else {
      // como el tablero de 4 clásico: rojo abajo, azul a la izquierda, amarillo arriba, verde a la derecha
      const top = [rook, knight, bishop, king, queen, bishop, knight, rook]; // amarillo: rey y dama cambiados
      for (var k = 0; k < 8; k++) {
        board[13 * 14 + 3 + k] = _p(0, back[k]); // sur (rojo)
        board[12 * 14 + 3 + k] = _p(0, pawn);
        board[(3 + k) * 14] = _p(1, top[k]); // oeste (azul): de arriba abajo
        board[(3 + k) * 14 + 1] = _p(1, pawn);
        board[3 + k] = _p(2, top[k]); // norte (amarillo)
        board[14 + 3 + k] = _p(2, pawn);
        board[(3 + k) * 14 + 13] = _p(3, back[k]); // este (verde): de arriba abajo
        board[(3 + k) * 14 + 12] = _p(3, pawn);
      }
    }
  }

  static int _p(int owner, int type) => (owner + 1) * 10 + type;
  static int ownerOf(int piece) => piece <= 0 ? -1 : piece ~/ 10 - 1;
  static int typeOf(int piece) => piece <= 0 ? 0 : piece % 10;

  bool valid(int r, int c) {
    if (r < 0 || c < 0 || r >= size || c >= size) return false;
    if (players == 2) return true;
    return !((r < 3 || r > 10) && (c < 3 || c > 10));
  }

  bool get over => winner != null;
  int get aliveCount => alive.where((a) => a).length;

  /// Hacia dónde avanzan los peones de cada asiento (fila, columna).
  (int, int) forward(int seat) {
    if (players == 2) return seat == 0 ? (-1, 0) : (1, 0);
    return const [(-1, 0), (0, 1), (1, 0), (0, -1)][seat];
  }

  bool _onStart(int seat, int r, int c) {
    if (players == 2) return r == (seat == 0 ? 6 : 1);
    return switch (seat) { 0 => r == 12, 1 => c == 1, 2 => r == 1, _ => c == 12 };
  }

  /// Corona al llegar a una base: cuando ya no puede avanzar más (borde o fin de tablero).
  bool _promotes(int seat, int to) {
    final (dr, dc) = forward(seat);
    return !valid(to ~/ size + dr, to % size + dc);
  }

  int kingOf(int seat) => board.indexWhere((p) => ownerOf(p) == seat && typeOf(p) == king);

  // ---------------- movimientos ----------------
  static const _kn = [(-2, -1), (-2, 1), (-1, -2), (-1, 2), (1, -2), (1, 2), (2, -1), (2, 1)];
  static const _diag = [(-1, -1), (-1, 1), (1, -1), (1, 1)];
  static const _orto = [(-1, 0), (1, 0), (0, -1), (0, 1)];

  bool _enemy(int seat, int piece) {
    final o = ownerOf(piece);
    return o >= 0 && o != seat && alive[o];
  }

  /// Movimientos sin mirar si el rey propio queda en jaque. Cada uno: (desde, hasta).
  List<(int, int)> pseudo(int seat, {bool castles = true}) {
    final out = <(int, int)>[];
    for (var i = 0; i < board.length; i++) {
      if (ownerOf(board[i]) == seat) _pieceMoves(i, out, castles: castles);
    }
    return out;
  }

  void _pieceMoves(int from, List<(int, int)> out, {bool castles = true}) {
    final piece = board[from];
    final seat = ownerOf(piece), t = typeOf(piece);
    final r = from ~/ size, c = from % size;
    void slide(List<(int, int)> dirs, bool many) {
      for (final (dr, dc) in dirs) {
        var rr = r + dr, cc = c + dc;
        while (valid(rr, cc)) {
          final to = rr * size + cc, q = board[to];
          if (q == 0) {
            out.add((from, to));
          } else {
            if (ownerOf(q) != seat) out.add((from, to));
            break;
          }
          if (!many) break;
          rr += dr;
          cc += dc;
        }
      }
    }

    switch (t) {
      case pawn:
        final (dr, dc) = forward(seat);
        final r1 = r + dr, c1 = c + dc;
        if (valid(r1, c1) && board[r1 * size + c1] == 0) {
          out.add((from, r1 * size + c1));
          final r2 = r1 + dr, c2 = c1 + dc;
          if (_onStart(seat, r, c) && valid(r2, c2) && board[r2 * size + c2] == 0) out.add((from, r2 * size + c2));
        }
        // capturas en diagonal hacia adelante
        final side = dr != 0 ? [(0, -1), (0, 1)] : [(-1, 0), (1, 0)];
        for (final (sr, sc) in side) {
          final rr = r1 + sr, cc = c1 + sc;
          if (!valid(rr, cc)) continue;
          final to = rr * size + cc;
          if (_enemy(seat, board[to]) || (to == ep && epOwner != seat && board[to] == 0)) out.add((from, to));
        }
      case knight:
        for (final (dr, dc) in _kn) {
          final rr = r + dr, cc = c + dc;
          if (valid(rr, cc) && ownerOf(board[rr * size + cc]) != seat) out.add((from, rr * size + cc));
        }
      case bishop:
        slide(_diag, true);
      case rook:
        slide(_orto, true);
      case queen:
        slide([..._diag, ..._orto], true);
      case king:
        slide([..._diag, ..._orto], false);
        if (castles) _castles(from, seat, out);
    }
  }

  void _castles(int from, int seat, List<(int, int)> out) {
    if (moved.contains(from) || inCheck(seat)) return;
    final (fr, fc) = forward(seat);
    // la fila de atrás va perpendicular al avance
    final dirs = fr != 0 ? [(0, -1), (0, 1)] : [(-1, 0), (1, 0)];
    final r = from ~/ size, c = from % size;
    for (final (dr, dc) in dirs) {
      var rr = r + dr, cc = c + dc;
      var steps = 0;
      while (valid(rr, cc) && board[rr * size + cc] == 0) {
        rr += dr;
        cc += dc;
        steps++;
      }
      if (!valid(rr, cc) || steps < 2) continue;
      final rookSq = rr * size + cc, q = board[rookSq];
      if (ownerOf(q) != seat || typeOf(q) != rook || moved.contains(rookSq)) continue;
      final mid = (r + dr) * size + (c + dc), dest = (r + 2 * dr) * size + (c + 2 * dc);
      if (_attacked(mid, seat) || _attacked(dest, seat)) continue;
      out.add((from, dest));
    }
  }

  /// ¿Algún rival vivo ataca [sq]?
  bool _attacked(int sq, int seat) {
    final r = sq ~/ size, c = sq % size;
    // caballos
    for (final (dr, dc) in _kn) {
      final rr = r + dr, cc = c + dc;
      if (!valid(rr, cc)) continue;
      final q = board[rr * size + cc];
      if (_enemy(seat, q) && typeOf(q) == knight) return true;
    }
    // líneas
    for (final (dr, dc) in [..._diag, ..._orto]) {
      final diag = dr != 0 && dc != 0;
      var rr = r + dr, cc = c + dc, dist = 1;
      while (valid(rr, cc)) {
        final q = board[rr * size + cc];
        if (q != 0) {
          if (_enemy(seat, q)) {
            final t = typeOf(q);
            if (t == queen || (diag && t == bishop) || (!diag && t == rook) || (dist == 1 && t == king)) return true;
            if (dist == 1 && t == pawn && diag) {
              // el peón ataca si [sq] queda adelante en diagonal según su dueño
              final (fr, fc) = forward(ownerOf(q));
              if ((fr != 0 && -dr == fr) || (fc != 0 && -dc == fc)) return true;
            }
          }
          break;
        }
        rr += dr;
        cc += dc;
        dist++;
      }
    }
    return false;
  }

  bool inCheck(int seat) {
    final k = kingOf(seat);
    return k >= 0 && _attacked(k, seat);
  }

  /// Movimientos legales (no dejan al rey propio en jaque).
  List<(int, int)> legal(int seat) {
    final res = <(int, int)>[];
    for (final m in pseudo(seat)) {
      final undo = _apply(m.$1, m.$2, queen);
      if (!inCheck(seat)) res.add(m);
      _undo(undo);
    }
    return res;
  }

  List<int> targets(int from) => [for (final m in legal(ownerOf(board[from]))) if (m.$1 == from) m.$2];

  bool isPromotion(int from, int to) => typeOf(board[from]) == pawn && _promotes(ownerOf(board[from]), to);

  // aplicar / deshacer (para buscar jugadas)
  _Undo _apply(int from, int to, int promo) {
    final u = _Undo(from, to, board[from], board[to], ep, epOwner, -1, -1, 0, quiet, moved.contains(from), moved.contains(to));
    final piece = board[from];
    final seat = ownerOf(piece), t = typeOf(piece);
    // al paso
    if (t == pawn && to == ep && board[to] == 0 && epOwner != seat) {
      final (vr, vc) = forward(epOwner);
      final victim = (to ~/ size + vr) * size + (to % size + vc);
      u.extraSq = victim;
      u.extraPiece = board[victim];
      board[victim] = 0;
    }
    // enroque: la torre salta al lado del rey
    if (t == king) {
      final r0 = from ~/ size, c0 = from % size, r1 = to ~/ size, c1 = to % size;
      if ((r1 - r0).abs() == 2 || (c1 - c0).abs() == 2) {
        final dr = (r1 - r0).sign, dc = (c1 - c0).sign;
        var rr = r1 + dr, cc = c1 + dc;
        while (valid(rr, cc) && board[rr * size + cc] == 0) {
          rr += dr;
          cc += dc;
        }
        final rookSq = rr * size + cc, mid = (r0 + dr) * size + (c0 + dc);
        u.rookFrom = rookSq;
        u.rookTo = mid;
        board[mid] = board[rookSq];
        board[rookSq] = 0;
      }
    }
    board[to] = t == pawn && _promotes(seat, to) ? _p(seat, promo) : piece;
    board[from] = 0;
    // nueva casilla al paso
    ep = -1;
    epOwner = -1;
    if (t == pawn) {
      final r0 = from ~/ size, c0 = from % size, r1 = to ~/ size, c1 = to % size;
      if ((r1 - r0).abs() == 2 || (c1 - c0).abs() == 2) {
        ep = ((r0 + r1) ~/ 2) * size + (c0 + c1) ~/ 2;
        epOwner = seat;
      }
    }
    return u;
  }

  void _undo(_Undo u) {
    board[u.from] = u.piece;
    board[u.to] = u.captured;
    if (u.extraSq >= 0) board[u.extraSq] = u.extraPiece;
    if (u.rookFrom >= 0) {
      board[u.rookFrom] = board[u.rookTo];
      board[u.rookTo] = 0;
    }
    ep = u.ep;
    epOwner = u.epOwner;
    quiet = u.quiet;
  }

  /// Jugada real del asiento [seat]. Devuelve false si no vale.
  bool play(int seat, int from, int to, {int promo = queen}) {
    if (over || seat != turn || from < 0 || from >= board.length || to < 0 || to >= board.length || ownerOf(board[from]) != seat) return false;
    if (!legal(seat).contains((from, to))) return false;
    if (promo < knight || promo > queen) promo = queen;
    final victimOwner = ownerOf(board[to]);
    final capturedKing = typeOf(board[to]) == king;
    final wasCapture = board[to] > 0 || (typeOf(board[from]) == pawn && to == ep);
    final wasPawn = typeOf(board[from]) == pawn;
    _apply(from, to, promo);
    moved.add(from);
    moved.add(to);
    history.add([from, to, promo]);
    movers.add(seat);
    lastFrom = from;
    lastTo = to;
    quiet = wasCapture || wasPawn ? 0 : quiet + 1;
    if (capturedKing && victimOwner >= 0) _eliminate(victimOwner, 'perdió el rey');
    _next();
    if (!over) {
      final h = _posKey();
      final n = (reps[h] ?? 0) + 1;
      reps[h] = n;
      if (n >= 3) _endByLeader('posición repetida tres veces');
    }
    return true;
  }

  int _posKey() => Object.hashAll([...board, turn]);

  /// Material de [seat] (sin el rey).
  int material(int seat) {
    var m = 0;
    for (final p in board) {
      if (ownerOf(p) == seat) m += values[typeOf(p)];
    }
    return m;
  }

  /// Termina la partida: en el de 2 son tablas; en el de 4 gana quien tiene más material
  /// (si hay empate arriba, tablas).
  void _endByLeader(String why) {
    endReason = why;
    if (players == 2) {
      winner = -1;
      return;
    }
    var best = -1, top = -1;
    var tie = false;
    for (var s = 0; s < players; s++) {
      if (!alive[s]) continue;
      final m = material(s);
      if (m > top) {
        top = m;
        best = s;
        tie = false;
      } else if (m == top) {
        tie = true;
      }
    }
    winner = tie ? -1 : best;
  }

  /// Ya no queda ninguna persona en juego: se cierra la partida.
  void endNow(String why) {
    if (!over) _endByLeader(why);
  }

  /// Se le terminó el tiempo a [seat]: en el de 2 pierde; en el de 4 queda afuera.
  /// Queda en el historial como [-1, asiento, 0] para poder rearmar la partida.
  bool timeout(int seat) {
    if (over || seat < 0 || seat >= players || !alive[seat]) return false;
    history.add([-1, seat, 0]);
    movers.add(seat);
    if (players == 2) {
      alive[seat] = false;
      out.add(seat);
      endReason = 'se le terminó el tiempo';
      winner = 1 - seat;
      return true;
    }
    _eliminate(seat, 'se le terminó el tiempo');
    if (turn == seat) {
      _next();
    } else if (aliveCount <= 1) {
      winner = alive.indexWhere((a) => a);
    }
    return true;
  }

  void _eliminate(int seat, String why) {
    if (!alive[seat]) return;
    alive[seat] = false;
    out.add(seat);
    endReason = why;
    for (var i = 0; i < board.length; i++) {
      if (ownerOf(board[i]) == seat) board[i] = 0;
    }
  }

  /// Pasa el turno y resuelve mates, ahogados y fin de partida.
  void _next() {
    for (var guard = 0; guard < 8; guard++) {
      if (aliveCount <= 1) {
        winner = alive.indexWhere((a) => a);
        return;
      }
      if (players == 2 && (quiet >= 100 || _onlyKings())) {
        winner = -1;
        endReason = quiet >= 100 ? 'tablas por 50 jugadas' : 'tablas: solo quedan los reyes';
        return;
      }
      if (players == 4 && (_onlyKings() || quiet >= 50 * aliveCount)) {
        _endByLeader(_onlyKings() ? 'solo quedan los reyes' : 'muchas jugadas sin capturas ni peones');
        return;
      }
      var t = turn;
      do {
        t = (t + 1) % players;
      } while (!alive[t]);
      turn = t;
      if (legal(t).isNotEmpty) return;
      if (players == 2 && !inCheck(t)) {
        winner = -1;
        endReason = 'tablas por ahogado';
        return;
      }
      _eliminate(t, inCheck(t) ? 'jaque mate' : 'ahogado');
    }
  }

  bool _onlyKings() => board.every((p) => p <= 0 || typeOf(p) == king);

  // ---------------- compu ----------------
  /// Elige una jugada para [seat]: en el de 2 busca 3 jugadas adelante; en el de 4,
  /// mira capturas, jaques y qué piezas quedan colgadas.
  (int, int)? bestMove(int seat, Random r, {int level = 1}) {
    final moves = legal(seat);
    if (moves.isEmpty) return null;
    // fácil: a veces juega cualquier cosa y casi no mira adelante
    if (level == 0 && r.nextInt(3) == 0) return moves[r.nextInt(moves.length)];
    if (players == 2) {
      final depth = level == 0 ? 0 : (level == 1 ? 2 : 3);
      moves.shuffle(r);
      moves.sort((a, b) => values[typeOf(board[b.$2])] - values[typeOf(board[a.$2])]);
      var best = moves.first;
      var bestScore = -1 << 30;
      for (final m in moves) {
        final u = _apply(m.$1, m.$2, queen);
        final s = -_search(1 - seat, depth, -1 << 30, 1 << 30) + r.nextInt(level == 0 ? 60 : 8) - 40 * (reps[_posKeyAfter(seat)] ?? 0);
        _undo(u);
        if (s > bestScore) {
          bestScore = s;
          best = m;
        }
      }
      return best;
    }
    // de 4: mira lo que gana, lo que arriesga (con quién defiende y quién ataca),
    // jaques, mates y el desarrollo de las piezas
    final early = history.length < players * 8;
    var best = moves.first;
    var bestScore = -1 << 30;
    for (final m in moves) {
      final victim = board[m.$2];
      final mover = typeOf(board[m.$1]);
      final fr = m.$1 ~/ size, fc = m.$1 % size;
      var s = r.nextInt(level == 0 ? 250 : 10);
      if (typeOf(victim) == king) s += 100000;
      s += values[typeOf(victim)];
      final riskBefore = level == 2 ? _exposure(seat) : 0;
      final u = _apply(m.$1, m.$2, queen);
      final tr = m.$2 ~/ size, tc = m.$2 % size;
      // lo que puede perder la pieza que se mueve
      s -= _risk(m.$2, seat);
      if (level >= 1) {
        // lo que queda colgado del resto (en difícil, contra lo que ya estaba colgado)
        final after = _exposure(seat, skip: m.$2);
        s -= level == 2 ? max(0, after - riskBefore ~/ 2) : after ~/ 2;
      }
      // no repetir posiciones (así no se queda dando vueltas con los reyes)
      s -= 90 * (reps[_posKeyAfter(seat)] ?? 0);
      // jaques y mates a los demás
      for (var o = 0; o < players; o++) {
        if (o == seat || !alive[o] || !inCheck(o)) continue;
        s += 12;
        if (level == 2 && legal(o).isEmpty) s += 3000;
      }
      // posición: centro, desarrollo, peones que avanzan
      final mid = (size - 1) / 2;
      double dist(int rr, int cc) => (rr - mid).abs() + (cc - mid).abs();
      if (mover == knight || mover == bishop) {
        s += ((dist(fr, fc) - dist(tr, tc)) * 4).round();
        if (early && _onBack(seat, fr, fc)) s += 25;
      }
      if (mover == pawn) {
        s += 8;
        if (_promotes(seat, m.$2)) s += 800;
      }
      if (mover == queen && early) s -= 20;
      if (mover == king) s += (fr - tr).abs() + (fc - tc).abs() == 2 ? 40 : -25;
      if (mover == rook && early) s -= 10;
      _undo(u);
      if (s > bestScore) {
        bestScore = s;
        best = m;
      }
    }
    return best;
  }

  /// Piezas propias que quedarían para ser comidas si se juega [from]→[to] y antes no
  /// lo estaban (o arriesgan más). Devuelve las casillas como quedan después de mover.
  List<int> newlyHanging(int from, int to) {
    final seat = ownerOf(board[from]);
    if (seat < 0) return const [];
    final before = <int, int>{};
    for (var i = 0; i < board.length; i++) {
      if (ownerOf(board[i]) == seat) before[i] = _risk(i, seat);
    }
    final u = _apply(from, to, queen);
    final res = <int>[];
    for (var i = 0; i < board.length; i++) {
      if (ownerOf(board[i]) != seat || typeOf(board[i]) == pawn) continue; // los peones no se avisan
      final r = _risk(i, seat);
      if (r == 0) continue;
      final was = i == to ? before[from]! : (before[i] ?? 0);
      if (r > was) res.add(i);
    }
    _undo(u);
    return res;
  }

  /// Clave de la posición después de una jugada de [seat] (le tocaría al siguiente vivo).
  int _posKeyAfter(int seat) {
    var t = seat;
    do {
      t = (t + 1) % players;
    } while (!alive[t] && t != seat);
    return Object.hashAll([...board, t]);
  }

  bool _onBack(int seat, int r, int c) {
    if (players == 2) return r == (seat == 0 ? 7 : 0);
    return switch (seat) { 0 => r == 13, 1 => c == 0, 2 => r == 0, _ => c == 13 };
  }

  /// Valor de la pieza atacante más barata de [who] que llega a [sq] (0 si ninguna).
  int _cheapest(int sq, bool Function(int owner) who) {
    final r = sq ~/ size, c = sq % size;
    var best = 0;
    void take(int v) {
      if (best == 0 || v < best) best = v;
    }

    for (final (dr, dc) in _kn) {
      final rr = r + dr, cc = c + dc;
      if (!valid(rr, cc)) continue;
      final q = board[rr * size + cc];
      if (q > 0 && typeOf(q) == knight && who(ownerOf(q))) take(values[knight]);
    }
    for (final (dr, dc) in [..._diag, ..._orto]) {
      final diag = dr != 0 && dc != 0;
      var rr = r + dr, cc = c + dc, d = 1;
      while (valid(rr, cc)) {
        final q = board[rr * size + cc];
        if (q != 0) {
          if (q > 0 && who(ownerOf(q))) {
            final t = typeOf(q);
            if (t == queen || (diag && t == bishop) || (!diag && t == rook)) take(values[t]);
            if (d == 1 && t == king) take(2000);
            if (d == 1 && t == pawn && diag) {
              final (fr, fc) = forward(ownerOf(q));
              if ((fr != 0 && -dr == fr) || (fc != 0 && -dc == fc)) take(values[pawn]);
            }
          }
          break;
        }
        rr += dr;
        cc += dc;
        d++;
      }
    }
    return best;
  }

  /// Cuánto puede perder la pieza de [seat] en [sq] si la atacan.
  int _risk(int sq, int seat) {
    final p = board[sq];
    final t = typeOf(p);
    if (t == 0 || t == king) return 0;
    final att = _cheapest(sq, (o) => o != seat && alive[o]);
    if (att == 0) return 0;
    final def = _cheapest(sq, (o) => o == seat);
    if (def == 0) return values[t];
    return max(0, values[t] - att);
  }

  /// Lo peor que tiene colgado [seat] (sin contar [skip]).
  int _exposure(int seat, {int skip = -1}) {
    var worst = 0;
    for (var i = 0; i < board.length; i++) {
      if (i == skip || ownerOf(board[i]) != seat) continue;
      worst = max(worst, _risk(i, seat));
    }
    return worst;
  }

  int _search(int seat, int depth, int alpha, int beta) {
    if (depth == 0) return _eval(seat);
    final moves = legal(seat);
    if (moves.isEmpty) return inCheck(seat) ? -100000 - depth : 0;
    moves.sort((a, b) => (board[b.$2] > 0 ? 1 : 0) - (board[a.$2] > 0 ? 1 : 0));
    for (final m in moves) {
      final u = _apply(m.$1, m.$2, queen);
      final s = -_search(1 - seat, depth - 1, -beta, -alpha);
      _undo(u);
      if (s > alpha) alpha = s;
      if (alpha >= beta) break;
    }
    return alpha;
  }

  int _eval(int seat) {
    var s = 0;
    for (var i = 0; i < board.length; i++) {
      final p = board[i];
      if (p <= 0) continue;
      final t = typeOf(p), o = ownerOf(p);
      var v = values[t];
      final r = i ~/ size, c = i % size;
      if (t == pawn) v += (o == 0 ? 6 - r : r - 1) * 8;
      if (t == knight || t == bishop) v += 12 - ((r - 3.5).abs() + (c - 3.5).abs()).round() * 3;
      s += o == seat ? v : -v;
    }
    return s;
  }

  // ---------------- red ----------------
  /// Rearma la partida desde la lista de jugadas.
  static Chess replay(int players, List moves) {
    final g = Chess(players);
    for (final m in moves) {
      if (m is! List || m.length < 2 || m.any((x) => x is! num)) continue; // jugada rota: se ignora
      final l = [for (final x in m) (x as num).toInt()];
      if (l[0] < 0) {
        g.timeout(l[1]);
        continue;
      }
      if (!g.play(g.turn, l[0], l[1], promo: l.length > 2 ? l[2] : queen)) break;
    }
    return g;
  }
}

class _Undo {
  final int from, to, piece, captured, ep, epOwner;
  int extraSq, extraPiece = 0, rookFrom, rookTo, quiet;
  final bool movedFrom, movedTo;
  _Undo(this.from, this.to, this.piece, this.captured, this.ep, this.epOwner, this.extraSq, this.rookFrom, this.rookTo, this.quiet, this.movedFrom, this.movedTo);
}
