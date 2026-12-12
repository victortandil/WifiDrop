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
  int quiet = 0; // medias jugadas sin captura ni peón (regla de 50)
  int lastFrom = -1, lastTo = -1;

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
    if (over || seat != turn || ownerOf(board[from]) != seat) return false;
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
    lastFrom = from;
    lastTo = to;
    quiet = wasCapture || wasPawn ? 0 : quiet + 1;
    if (capturedKing && victimOwner >= 0) _eliminate(victimOwner, 'perdió el rey');
    _next();
    return true;
  }

  /// Se le terminó el tiempo a [seat]: en el de 2 pierde; en el de 4 queda afuera.
  /// Queda en el historial como [-1, asiento, 0] para poder rearmar la partida.
  bool timeout(int seat) {
    if (over || !alive[seat]) return false;
    history.add([-1, seat, 0]);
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
        final s = -_search(1 - seat, depth, -1 << 30, 1 << 30) + r.nextInt(level == 0 ? 60 : 8);
        _undo(u);
        if (s > bestScore) {
          bestScore = s;
          best = m;
        }
      }
      return best;
    }
    var best = moves.first;
    var bestScore = -1 << 30;
    for (final m in moves) {
      var s = r.nextInt(12);
      final victim = board[m.$2];
      if (typeOf(victim) == king) s += 100000;
      s += values[typeOf(victim)];
      final mover = typeOf(board[m.$1]);
      final u = _apply(m.$1, m.$2, queen);
      if (_attacked(m.$2, seat)) s -= values[mover] * 9 ~/ 10;
      if (level == 2) {
        // difícil: también cuida las otras piezas que quedan atacadas
        var worst = 0;
        for (var i = 0; i < board.length; i++) {
          final q = board[i];
          if (ownerOf(q) == seat && i != m.$2 && typeOf(q) != king && _attacked(i, seat)) worst = max(worst, values[typeOf(q)]);
        }
        s -= worst * 7 ~/ 10;
      }
      if (level == 0) s += r.nextInt(250);
      // dar jaque a alguien suma un poco
      for (var o = 0; o < players; o++) {
        if (o != seat && alive[o] && inCheck(o)) s += 40;
      }
      if (mover == pawn) s += 6;
      if (mover == king) s -= 15;
      _undo(u);
      if (s > bestScore) {
        bestScore = s;
        best = m;
      }
    }
    return best;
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
      final l = [for (final x in m as List) (x as num).toInt()];
      if (l[0] < 0) {
        g.timeout(l[1]);
        continue;
      }
      if (!g.play(g.turn, l[0], l[1], promo: l[2])) break;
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
