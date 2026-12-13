import 'dart:math';

/// Juegos de tablero por turnos para 2 o 4 jugadores, en vivo: damas y cuatro en línea.
/// Asientos: 0 abajo, 1 izquierda, 2 arriba, 3 derecha (en el de 2: 0 abajo y 1 arriba).
abstract class TurnGame {
  int get players;
  int turn = 0;
  late List<bool> alive;
  final List<int> out = []; // en el orden en que quedaron afuera
  int? winner; // asiento; -1 = empate
  String endReason = '';
  final List<List<int>> history = [];
  final List<int> movers = []; // quién hizo cada jugada

  bool get over => winner != null;
  int get aliveCount => alive.where((a) => a).length;

  /// Juega [m] (damas: [desde, hasta] · línea: [columna]). False si no vale.
  bool apply(int seat, List<int> m);

  /// Jugada de la compu para [seat]: 0 fácil, 1 normal, 2 difícil.
  List<int>? cpu(int seat, Random r, {int level = 1});

  static TurnGame create(String type, int players) => type == 'lin4' ? Linea4(players) : Damas4(players);

  static TurnGame replay(String type, int players, List moves) {
    final g = create(type, players);
    for (final m in moves) {
      final l = [for (final x in m as List) (x as num).toInt()];
      if (!g.apply(g.turn, l)) break;
    }
    return g;
  }

  /// Ya no queda ninguna persona en juego: cerrar la partida.
  void endNow(String why) {
    if (over) return;
    winner = -1;
    endReason = why;
  }

  /// Índice donde empieza mi último turno (para deshacer). -1 si no jugué.
  int lastTurnStart(int seat) {
    for (var i = movers.length - 1; i >= 0; i--) {
      if (movers[i] == seat && (i == 0 || movers[i - 1] != seat)) return i;
    }
    return -1;
  }
}

// =====================================================================
// DAMAS
// =====================================================================

/// Damas en 8×8 (de 2) o en la cruz de 14×14 sin esquinas (de 4, 12 fichas cada uno).
/// Los peones avanzan y comen en diagonal hacia adelante; la dama vuela. Comer es obligatorio
/// y se sigue comiendo con la misma ficha. Queda afuera quien no tiene fichas ni jugadas.
/// Si pasan muchas jugadas sin comer, gana quien tenga más (dama = 2).
class Damas4 extends TurnGame {
  static const man = 1, king = 2;
  @override
  final int players;
  final int size;
  late List<int> board; // 0 vacío · -1 fuera · (dueño + 1) * 10 + tipo
  int lock = -1; // ficha que tiene que seguir comiendo
  int quiet = 0;
  int lastFrom = -1, lastTo = -1;

  Damas4(this.players) : size = players == 4 ? 14 : 8 {
    alive = List.filled(players, true);
    board = List.filled(size * size, 0);
    for (var i = 0; i < size * size; i++) {
      if (!valid(i ~/ size, i % size)) board[i] = -1;
    }
    void put(int r, int c, int seat) {
      if ((r + c).isOdd) board[r * size + c] = p(seat, man);
    }

    if (players == 2) {
      for (var r = 0; r < 8; r++) {
        for (var c = 0; c < 8; c++) {
          if (r < 3) put(r, c, 1);
          if (r > 4) put(r, c, 0);
        }
      }
    } else {
      for (var k = 0; k < 8; k++) {
        for (var d = 0; d < 3; d++) {
          put(13 - d, 3 + k, 0);
          put(3 + k, d, 1);
          put(d, 3 + k, 2);
          put(3 + k, 13 - d, 3);
        }
      }
    }
  }

  Damas4 copy() {
    final g = Damas4(players)
      ..board = List.of(board)
      ..lock = lock
      ..quiet = quiet
      ..turn = turn
      ..alive = List.of(alive)
      ..winner = winner;
    return g;
  }

  static int p(int owner, int type) => (owner + 1) * 10 + type;
  static int ownerOf(int piece) => piece <= 0 ? -1 : piece ~/ 10 - 1;
  static int typeOf(int piece) => piece <= 0 ? 0 : piece % 10;

  bool valid(int r, int c) {
    if (r < 0 || c < 0 || r >= size || c >= size) return false;
    if (players == 2) return true;
    return !((r < 3 || r > 10) && (c < 3 || c > 10));
  }

  (int, int) forward(int seat) {
    if (players == 2) return seat == 0 ? (-1, 0) : (1, 0);
    return const [(-1, 0), (0, 1), (1, 0), (0, -1)][seat];
  }

  List<(int, int)> _fwdDiags(int seat) {
    final (fr, fc) = forward(seat);
    return fr != 0 ? [(fr, -1), (fr, 1)] : [(-1, fc), (1, fc)];
  }

  bool _crowns(int seat, int sq) {
    final (fr, fc) = forward(seat);
    return !valid(sq ~/ size + fr, sq % size + fc);
  }

  bool _enemy(int seat, int piece) {
    final o = ownerOf(piece);
    return o >= 0 && o != seat && alive[o];
  }

  /// Jugadas de [seat]: (desde, hasta, comida o -1). Si hay para comer, sólo esas.
  List<(int, int, int)> moves(int seat) {
    final caps = <(int, int, int)>[], plain = <(int, int, int)>[];
    for (var i = 0; i < board.length; i++) {
      final v = board[i];
      if (ownerOf(v) != seat) continue;
      if (lock >= 0 && i != lock) continue;
      final r = i ~/ size, c = i % size;
      if (typeOf(v) == king) {
        for (final (dr, dc) in const [(-1, -1), (-1, 1), (1, -1), (1, 1)]) {
          var rr = r + dr, cc = c + dc;
          while (valid(rr, cc) && board[rr * size + cc] == 0) {
            plain.add((i, rr * size + cc, -1));
            rr += dr;
            cc += dc;
          }
          if (valid(rr, cc) && _enemy(seat, board[rr * size + cc])) {
            final cap = rr * size + cc;
            var lr = rr + dr, lc = cc + dc;
            while (valid(lr, lc) && board[lr * size + lc] == 0) {
              caps.add((i, lr * size + lc, cap));
              lr += dr;
              lc += dc;
            }
          }
        }
      } else {
        for (final (dr, dc) in _fwdDiags(seat)) {
          final rr = r + dr, cc = c + dc;
          if (!valid(rr, cc)) continue;
          final t = board[rr * size + cc];
          if (t == 0) {
            plain.add((i, rr * size + cc, -1));
          } else if (_enemy(seat, t)) {
            final lr = rr + dr, lc = cc + dc;
            if (valid(lr, lc) && board[lr * size + lc] == 0) caps.add((i, lr * size + lc, rr * size + cc));
          }
        }
      }
    }
    if (caps.isNotEmpty || lock >= 0) return caps;
    return plain;
  }

  List<int> targets(int from) => [for (final m in moves(ownerOf(board[from]))) if (m.$1 == from) m.$2];

  int count(int seat) => board.where((v) => ownerOf(v) == seat).length;
  int material(int seat) {
    var s = 0;
    for (final v in board) {
      if (ownerOf(v) == seat) s += typeOf(v) == king ? 2 : 1;
    }
    return s;
  }

  @override
  bool apply(int seat, List<int> m) {
    if (over || seat != turn || m.length < 2) return false;
    final mv = moves(seat).where((x) => x.$1 == m[0] && x.$2 == m[1]).firstOrNull;
    if (mv == null) return false;
    final (from, to, cap) = mv;
    var piece = board[from];
    board[from] = 0;
    var victim = -1;
    if (cap >= 0) {
      victim = ownerOf(board[cap]);
      board[cap] = 0;
    }
    var crowned = false;
    if (typeOf(piece) == man && _crowns(seat, to)) {
      piece = p(seat, king);
      crowned = true;
    }
    board[to] = piece;
    history.add([from, to]);
    movers.add(seat);
    lastFrom = from;
    lastTo = to;
    if (cap >= 0) {
      quiet = 0;
      if (victim >= 0 && count(victim) == 0) _eliminate(victim, 'se quedó sin fichas');
      if (aliveCount <= 1) {
        winner = seat;
        lock = -1;
        return true;
      }
      if (!crowned) {
        lock = to;
        if (moves(seat).isNotEmpty) return true; // sigue comiendo
      }
    } else {
      quiet++;
    }
    lock = -1;
    _next();
    return true;
  }

  @override
  void endNow(String why) {
    if (over) return;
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
    endReason = why;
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

  void _next() {
    for (var guard = 0; guard < 8; guard++) {
      if (aliveCount <= 1) {
        winner = alive.indexWhere((a) => a);
        return;
      }
      if (quiet >= 30 * players) {
        // muchas jugadas sin comer: gana el que tiene más
        var best = -1, top = -1, tie = false;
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
        endReason = 'muchas jugadas sin comer';
        return;
      }
      var t = turn;
      do {
        t = (t + 1) % players;
      } while (!alive[t]);
      turn = t;
      if (moves(t).isNotEmpty) return;
      _eliminate(t, 'se quedó sin jugadas');
    }
  }

  /// Lo más valioso de [seat] que algún rival ([only]: sólo ese) puede comer ya.
  int threat(int seat, {int only = -1}) {
    final keep = lock;
    lock = -1;
    var worst = 0;
    for (var o = 0; o < players; o++) {
      if (o == seat || !alive[o] || (only >= 0 && o != only)) continue;
      for (final m in moves(o)) {
        if (m.$3 >= 0 && ownerOf(board[m.$3]) == seat) worst = max(worst, typeOf(board[m.$3]) == king ? 25 : 10);
      }
    }
    lock = keep;
    return worst;
  }

  /// Fichas de [seat] que algún rival podría comer (sin mirar a quién le toca).
  Set<int> _exposed(int seat) {
    final keep = lock;
    lock = -1;
    final res = <int>{};
    for (var o = 0; o < players; o++) {
      if (o == seat || !alive[o]) continue;
      for (final m in moves(o)) {
        if (m.$3 >= 0 && ownerOf(board[m.$3]) == seat) res.add(m.$3);
      }
    }
    lock = keep;
    return res;
  }

  /// Modo ayuda: fichas propias que quedarían para que se las coman si se juega
  /// [from]→[to] y antes no lo estaban. Si después de esta jugada sigo comiendo, no avisa.
  List<int> newlyHanging(int from, int to) {
    final seat = ownerOf(board[from]);
    if (seat < 0) return const [];
    final before = _exposed(seat);
    final t = copy();
    if (!t.apply(seat, [from, to]) || t.over || t.turn == seat) return const [];
    return [for (final sq in t._exposed(seat)) if (!before.contains(sq == to ? from : sq)) sq];
  }

  int _nextAlive(int seat) {
    var t = seat;
    do {
      t = (t + 1) % players;
    } while (!alive[t] && t != seat);
    return t;
  }

  @override
  List<int>? cpu(int seat, Random r, {int level = 1}) {
    final ms = moves(seat);
    if (ms.isEmpty) return null;
    if (level == 0 && r.nextInt(3) == 0) {
      final m = ms[r.nextInt(ms.length)];
      return [m.$1, m.$2];
    }
    final before = threat(seat);
    var best = ms.first;
    var bestScore = -1 << 30;
    for (final m in ms) {
      final t = copy();
      t.apply(seat, [m.$1, m.$2]);
      var s = r.nextInt(level == 0 ? 20 : 4);
      if (t.winner == seat) s += 10000;
      if (m.$3 >= 0) s += typeOf(board[m.$3]) == king ? 25 : 10;
      if (typeOf(board[m.$1]) == man && typeOf(t.board[m.$2]) == king) s += 14;
      if (!t.over && t.turn == seat) {
        // sigue comiendo: sumar lo mejor que puede seguir comiendo
        s += 8;
      } else if (!t.over) {
        final danger = level == 2 ? t.threat(seat) : t.threat(seat, only: _nextAlive(seat));
        s -= danger;
        if (level == 2) s += max(0, before - danger) ~/ 2; // se salvó de algo
      }
      // avanzar de a poco y no dejar huecos atrás
      final (fr, fc) = forward(seat);
      if (typeOf(board[m.$1]) == man) {
        s += 1;
        final br = m.$2 ~/ size - fr, bc = m.$2 % size - fc;
        if (valid(br, bc) && ownerOf(t.board[br * size + bc]) == seat) s += 1;
      }
      if (s > bestScore) {
        bestScore = s;
        best = m;
      }
    }
    return [best.$1, best.$2];
  }
}

// =====================================================================
// CUATRO EN LÍNEA
// =====================================================================

/// Cuatro en línea: 7×6 de a 2, 9×8 de a 4 (cada uno con su color, de a uno por turno).
class Linea4 extends TurnGame {
  @override
  final int players;
  final int cols, rows;
  late List<int> board; // -1 vacío · asiento
  List<int> line = [];
  int lastCell = -1;

  Linea4(this.players)
      : cols = players == 4 ? 9 : 7,
        rows = players == 4 ? 8 : 6 {
    alive = List.filled(players, true);
    board = List.filled(cols * rows, -1);
  }

  int? dropRow(int col) {
    if (col < 0 || col >= cols) return null;
    for (var r = rows - 1; r >= 0; r--) {
      if (board[r * cols + col] < 0) return r;
    }
    return null;
  }

  List<int> get freeCols => [for (var c = 0; c < cols; c++) if (board[c] < 0) c];

  @override
  bool apply(int seat, List<int> m) {
    if (over || seat != turn || m.isEmpty) return false;
    final r = dropRow(m[0]);
    if (r == null) return false;
    final cell = r * cols + m[0];
    board[cell] = seat;
    history.add([m[0]]);
    movers.add(seat);
    lastCell = cell;
    final l = _lineAt(cell, seat);
    if (l != null) {
      winner = seat;
      line = l;
      endReason = 'cuatro en línea';
      return true;
    }
    if (board.every((v) => v >= 0)) {
      winner = -1;
      endReason = 'tablero lleno';
      return true;
    }
    turn = (turn + 1) % players;
    return true;
  }

  List<int>? _lineAt(int cell, int seat) {
    final r0 = cell ~/ cols, c0 = cell % cols;
    for (final (dr, dc) in const [(0, 1), (1, 0), (1, 1), (1, -1)]) {
      final cells = [cell];
      for (final sgn in const [1, -1]) {
        var r = r0 + dr * sgn, c = c0 + dc * sgn;
        while (r >= 0 && r < rows && c >= 0 && c < cols && board[r * cols + c] == seat) {
          cells.add(r * cols + c);
          r += dr * sgn;
          c += dc * sgn;
        }
      }
      if (cells.length >= 4) return cells;
    }
    return null;
  }

  /// Modo ayuda: si [seat] tira en [col], ¿dónde podría hacer cuatro en línea algún rival
  /// en su próxima jugada? Devuelve (casilla, quién). Vacío si con esa ficha ya gano.
  List<(int, int)> dangerAfter(int seat, int col) {
    final r = dropRow(col);
    if (r == null) return const [];
    final cell = r * cols + col;
    board[cell] = seat;
    final res = <(int, int)>[];
    if (_lineAt(cell, seat) == null && board.any((v) => v < 0)) {
      for (var k = 1; k < players; k++) {
        final o = (seat + k) % players;
        for (final c in freeCols) {
          if (!winsAt(o, c)) continue;
          final cc = dropRow(c)! * cols + c;
          if (!res.any((x) => x.$1 == cc)) res.add((cc, o));
        }
      }
    }
    board[cell] = -1;
    return res;
  }

  /// ¿[seat] gana tirando en [col]?
  bool winsAt(int seat, int col) {
    final r = dropRow(col);
    if (r == null) return false;
    final cell = r * cols + col;
    board[cell] = seat;
    final w = _lineAt(cell, seat) != null;
    board[cell] = -1;
    return w;
  }

  /// Puntaje de las ventanas de 4 que pasan por [cell] para [seat].
  int _windows(int cell, int seat) {
    final r0 = cell ~/ cols, c0 = cell % cols;
    var s = 0;
    for (final (dr, dc) in const [(0, 1), (1, 0), (1, 1), (1, -1)]) {
      for (var k = -3; k <= 0; k++) {
        var mine = 0, ok = true;
        for (var j = 0; j < 4; j++) {
          final r = r0 + dr * (k + j), c = c0 + dc * (k + j);
          if (r < 0 || r >= rows || c < 0 || c >= cols) {
            ok = false;
            break;
          }
          final v = board[r * cols + c];
          if (v == seat) {
            mine++;
          } else if (v >= 0) {
            ok = false;
            break;
          }
        }
        if (ok) s += const [0, 1, 4, 16, 64][mine];
      }
    }
    return s;
  }

  @override
  List<int>? cpu(int seat, Random r, {int level = 1}) {
    final free = freeCols;
    if (free.isEmpty) return null;
    for (final c in free) {
      if (winsAt(seat, c)) return [c];
    }
    // tapar: primero al que juega enseguida
    final order = [for (var k = 1; k < players; k++) (seat + k) % players];
    if (level > 0 || r.nextBool()) {
      for (final o in order) {
        for (final c in free) {
          if (winsAt(o, c)) return [c];
        }
      }
    }
    if (level == 0 && r.nextInt(3) == 0) return [free[r.nextInt(free.length)]];
    var best = free.first, bestScore = -1 << 30;
    final mid = (cols - 1) / 2;
    for (final c in free) {
      final row = dropRow(c)!;
      final cell = row * cols + c;
      var s = (8 - ((c - mid).abs() * 2)).round() + r.nextInt(level == 2 ? 3 : 6);
      board[cell] = seat;
      s += _windows(cell, seat);
      // ¿le dejo la casilla de arriba ganadora a alguien?
      if (row > 0) {
        final above = order.take(level == 2 ? players - 1 : 1);
        for (final o in above) {
          if (winsAt(o, c)) s -= 500;
        }
        if (winsAt(seat, c)) s -= 60; // me tapan mi propia ganadora
      }
      // amenaza doble: dos ganadoras a la vez
      if (level == 2) {
        var wins = 0;
        for (final k in freeCols) {
          if (winsAt(seat, k)) wins++;
        }
        if (wins >= 2) s += 300;
        if (wins == 1) s += 30;
      }
      board[cell] = -1;
      // lo que le arruino a los demás
      if (level >= 1) {
        for (final o in order) {
          board[cell] = o;
          s += _windows(cell, o) ~/ (level == 2 ? 2 : 3);
          board[cell] = -1;
        }
      }
      if (s > bestScore) {
        bestScore = s;
        best = c;
      }
    }
    return [best];
  }
}
