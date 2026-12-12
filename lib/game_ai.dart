import 'dart:math';

import 'games.dart';

/// Id de la computadora cuando se juega solo.
const cpuId = 'cpu';
const cpuName = 'Compu';

/// La computadora elige su jugada (código para [Game.play]) o null si no tiene.
/// Juega bien pero se equivoca a veces, para que se le pueda ganar.
int? cpuMove(Game g, {Random? rnd}) {
  final r = rnd ?? Random();
  switch (g.type) {
    case 'ttt':
      return _ttt(g, r);
    case 'c4':
      return _c4(g, r);
    case 'ppt':
      return r.nextInt(3);
    case 'dam':
      return _dam(g, r);
    case 'bn':
      return _bn(g, r);
    default:
      return null;
  }
}

// ---------- ta-te-ti: perfecto el 75 % de las veces ----------
int? _ttt(Game g, Random r) {
  final free = [for (var i = 0; i < 9; i++) if (g.board[i].isEmpty) i];
  if (free.isEmpty) return null;
  if (r.nextDouble() < .25) return free[r.nextInt(free.length)];
  final me = g.mark(cpuId), you = me == 'X' ? 'O' : 'X';
  int score(List<String> b, bool myTurn, int depth) {
    final w = _tttWinner(b);
    if (w == me) return 10 - depth;
    if (w == you) return depth - 10;
    if (!b.contains('')) return 0;
    var best = myTurn ? -99 : 99;
    for (var i = 0; i < 9; i++) {
      if (b[i].isNotEmpty) continue;
      b[i] = myTurn ? me : you;
      final s = score(b, !myTurn, depth + 1);
      b[i] = '';
      best = myTurn ? max(best, s) : min(best, s);
    }
    return best;
  }

  final b = List.of(g.board);
  var best = -999;
  final picks = <int>[];
  for (final i in free) {
    b[i] = me;
    final s = score(b, false, 0);
    b[i] = '';
    if (s > best) {
      best = s;
      picks.clear();
    }
    if (s == best) picks.add(i);
  }
  return picks[r.nextInt(picks.length)];
}

String? _tttWinner(List<String> b) {
  const lines = [[0, 1, 2], [3, 4, 5], [6, 7, 8], [0, 3, 6], [1, 4, 7], [2, 5, 8], [0, 4, 8], [2, 4, 6]];
  for (final l in lines) {
    if (b[l[0]].isNotEmpty && b[l[0]] == b[l[1]] && b[l[0]] == b[l[2]]) return b[l[0]];
  }
  return null;
}

// ---------- cuatro en línea: gana si puede, tapa, y evita regalar ----------
int? _c4(Game g, Random r) {
  final cols = [for (var c = 0; c < 7; c++) if (g.board[c].isEmpty) c];
  if (cols.isEmpty) return null;
  Game after(Game base, String who, int c) => Game.fromJson(base.toJson())..play(who, c);
  final you = g.other(cpuId);
  for (final c in cols) {
    if (after(g, cpuId, c).winner == cpuId) return c; // ganar
  }
  for (final c in cols) {
    final t = Game.fromJson(g.toJson())..turn = you;
    if (after(t, you, c).winner == you) return c; // tapar
  }
  if (r.nextDouble() < .15) return cols[r.nextInt(cols.length)];
  // no dejarle una ganadora encima; preferir el centro
  final safe = cols.where((c) {
    final t = after(g, cpuId, c);
    return ![for (var k = 0; k < 7; k++) k].any((k) => t.board[k].isEmpty && after(t, you, k).winner == you);
  }).toList();
  final pool = safe.isEmpty ? cols : safe;
  final near = pool.map((c) => (c - 3).abs()).reduce(min);
  final best = pool.where((c) => (c - 3).abs() <= near + (r.nextInt(3) == 0 ? 1 : 0)).toList();
  return best[r.nextInt(best.length)];
}

// ---------- damas: come lo más que puede, corona, y evita que lo coman ----------
int? _dam(Game g, Random r) {
  final moves = g.damMoves(cpuId);
  if (moves.isEmpty) return null;
  final you = g.other(cpuId);
  var best = -9999.0;
  int? pick;
  for (final (from, to, cap) in moves) {
    final t = Game.fromJson(g.toJson());
    t.play(cpuId, from * 64 + to);
    var s = 0.0;
    if (cap >= 0) s += 10;
    if (t.board[to] == t.board[to].toUpperCase() && g.board[from] == g.board[from].toLowerCase()) s += 8; // coronó
    if (t.winner == cpuId) s += 1000;
    // ¿el otro puede comer después?
    if (t.turn == you && t.damMoves(you).any((m) => m.$3 >= 0)) s -= 9;
    if (t.turn == cpuId) s += 6; // sigue comiendo
    s += r.nextDouble() * 3; // un poco de variedad
    if (s > best) {
      best = s;
      pick = from * 64 + to;
    }
  }
  return pick;
}

// ---------- batalla naval: busca al azar en damero y remata lo tocado ----------
int? _bn(Game g, Random r) {
  final base = g.seaBase(g.other(cpuId));
  final sea = g.board.sublist(base, base + 64);
  final free = [for (var k = 0; k < 64; k++) if (sea[k].isEmpty) k];
  if (free.isEmpty) return null;
  final hits = [for (var k = 0; k < 64; k++) if (sea[k] == 'x') k];
  if (hits.isNotEmpty) {
    final cand = <int>[];
    // si hay dos tocados en línea, seguir la línea
    if (hits.length >= 2) {
      final rows = hits.map((k) => k ~/ 8).toSet(), cs = hits.map((k) => k % 8).toSet();
      if (rows.length == 1) {
        final row = rows.first, mn = cs.reduce(min), mx = cs.reduce(max);
        for (final c in [mn - 1, mx + 1]) {
          if (c >= 0 && c < 8 && sea[row * 8 + c].isEmpty) cand.add(row * 8 + c);
        }
      } else if (cs.length == 1) {
        final col = cs.first, mn = rows.reduce(min), mx = rows.reduce(max);
        for (final rr in [mn - 1, mx + 1]) {
          if (rr >= 0 && rr < 8 && sea[rr * 8 + col].isEmpty) cand.add(rr * 8 + col);
        }
      }
    }
    if (cand.isEmpty) {
      for (final h in hits) {
        for (final (dr, dc) in [(-1, 0), (1, 0), (0, -1), (0, 1)]) {
          final rr = h ~/ 8 + dr, cc = h % 8 + dc;
          if (rr >= 0 && rr < 8 && cc >= 0 && cc < 8 && sea[rr * 8 + cc].isEmpty) cand.add(rr * 8 + cc);
        }
      }
    }
    if (cand.isNotEmpty) return cand[r.nextInt(cand.length)];
  }
  final parity = free.where((k) => ((k ~/ 8) + (k % 8)).isEven).toList();
  final pool = parity.isEmpty ? free : parity;
  return pool[r.nextInt(pool.length)];
}
