import 'dart:typed_data';
import 'dart:convert';
import 'dart:io';
// Prueba de los juegos: turnos, ganadores, empates y jugadas inválidas.
import 'dart:math';

import 'package:wifidrop/games.dart';
import 'package:wifidrop/game_ai.dart';
import 'package:wifidrop/pacman.dart';
import 'package:wifidrop/tetris.dart';
import 'package:wifidrop/board4.dart';
import 'package:wifidrop/chess.dart';
import 'package:wifidrop/mines.dart';
import 'package:wifidrop/poker.dart';
import 'package:wifidrop/escoba.dart';
import 'package:wifidrop/spanish_deck.dart';
import 'package:wifidrop/personas.dart';
import 'package:wifidrop/file_find.dart';
import 'package:wifidrop/tunnel.dart';
import 'package:wifidrop/call_mesh.dart';
import 'package:wifidrop/gondola.dart';
import 'package:wifidrop/diamantes.dart';
import 'package:wifidrop/truco.dart';
import 'package:wifidrop/conga.dart';
import 'package:wifidrop/doble.dart';
import 'package:wifidrop/dice_physics.dart';
import 'package:wifidrop/generala.dart';
import 'package:wifidrop/tactica.dart';
import 'package:wifidrop/solitaire.dart';
import 'package:wifidrop/trivia_bank.dart';
import 'package:wifidrop/tutti.dart';

Future<void> main() async {
  final pre = <(String, bool)>[];
  await _checkFind((w, c) => pre.add((w, c)));
  await _checkTunnel((w, c) => pre.add((w, c)));
  _checkCalls((w, c) => pre.add((w, c)));
  _checkGondola((w, c) => pre.add((w, c)));
  _checkDiamantes((w, c) => pre.add((w, c)));
  _games(pre);
}

/// Diamantes: el tablero siempre queda lleno y sin líneas, las especiales nacen y se disparan bien.
void _checkDiamantes(void Function(String, bool) expect) {
  const n = Diamantes.n;
  var same = true, clean = true, full = true, invalid = true, hints = true, falls = true, pts = true, played = 0, specials = 0;
  for (var sd = 1; sd <= 25; sd++) {
    final a = Diamantes(sd), b = Diamantes(sd);
    if ('${a.color}' != '${b.color}') same = false;
    if (a.runs().isNotEmpty || a.hint() == null) clean = false;
    final r = Random(sd);
    for (var k = 0; k < 120; k++) {
      final h = a.hint();
      if (h == null) {
        a.reshuffle();
        if (a.runs().isNotEmpty || a.hint() == null) clean = false;
        continue;
      }
      // un cambio que no sirve: no cambia nada
      final x = r.nextInt(Diamantes.cells), y = r.nextInt(Diamantes.cells);
      if (!a.canSwap(x, y)) {
        final before = '${a.color}${a.special}${a.score}';
        if (a.swap(x, y) != null || before != '${a.color}${a.special}${a.score}') invalid = false;
      }
      final ms = a.allMoves();
      if (ms.isEmpty || !a.canSwap(h[0], h[1])) hints = false;
      final m = ms[r.nextInt(ms.length)];
      final s0 = a.score;
      final steps = a.swap(m[0], m[1]);
      played++;
      if (steps == null || steps.isEmpty) {
        hints = false;
        continue;
      }
      if (a.score <= s0 || steps.any((st) => st.points <= 0)) pts = false;
      if (a.runs().isNotEmpty) clean = false;
      if (a.color.any((c) => c < 0 || c > Diamantes.spC)) full = false;
      for (final st in steps) {
        specials += st.made.length;
        // lo que cayó viene de la misma columna, de más arriba (o de afuera), y es la misma gema
        for (var i = 0; i < Diamantes.cells; i++) {
          final fr = st.fromRow[i];
          if (fr > Diamantes.row(i)) falls = false;
          if (fr >= 0) {
            final src = fr * n + Diamantes.col(i);
            final kept = st.made.containsKey(src) || !st.cleared.contains(src);
            if (!kept) falls = false;
            if (st.made[src] == null && st.afterColor[i] != st.color[src]) falls = false;
          }
        }
        if ('${st.afterColor}' != '${steps.last.afterColor}' && st == steps.last) falls = false;
      }
      if ('${steps.last.afterColor}' != '${a.color}' || '${steps.last.afterSpecial}' != '${a.special}') falls = false;
    }
  }
  // tableros con forma (huecos): los huecos no se tocan, el resto queda lleno y las gemas caen bien
  var shaped = true, shapedMoves = 0;
  for (var sh = 0; sh < Diamantes.shapes.length; sh++) {
    if (Diamantes.shapes[sh].length != Diamantes.cells) shaped = false;
    for (var sd = 1; sd <= 6; sd++) {
      final a = Diamantes(sd, shape: sh);
      final r = Random(sd * 31 + sh);
      if (a.runs().isNotEmpty || a.hint() == null) shaped = false;
      for (var k = 0; k < 80; k++) {
        final ms = a.allMoves();
        if (ms.isEmpty) {
          a.reshuffle();
          if (a.runs().isNotEmpty || a.hint() == null) shaped = false;
          continue;
        }
        final m = ms[r.nextInt(ms.length)];
        final steps = a.swap(m[0], m[1]);
        shapedMoves++;
        if (steps == null || steps.isEmpty || a.runs().isNotEmpty) shaped = false;
        for (var i = 0; i < Diamantes.cells; i++) {
          if (a.open(i) ? (a.color[i] < 0 || a.color[i] > Diamantes.spC) : (a.color[i] != Diamantes.hole || a.special[i] != 0)) shaped = false;
        }
        for (final st in steps ?? const <GemStep>[]) {
          if (st.cleared.any((c) => !a.open(c))) shaped = false;
          for (var i = 0; i < Diamantes.cells; i++) {
            final fr = st.fromRow[i];
            if (!a.open(i) || fr < 0) continue;
            final src = fr * n + Diamantes.col(i);
            if (fr > Diamantes.row(i) || !a.open(src)) shaped = false;
            if (st.made[src] == null && st.afterColor[i] != st.color[src]) shaped = false;
          }
        }
      }
    }
  }
  expect('diamantes: los tableros con forma (${Diamantes.shapes.length}) juegan bien y respetan los huecos ($shapedMoves jugadas)', shaped);
  // gemas trabadas (hielo y cadenas): no se mueven, se rompen de a una capa y nunca aparecen de la nada
  var iceOk = true, thaws = 0, iceStart = 0;
  for (var sd = 1; sd <= 12; sd++) {
    final a = Diamantes(sd, shape: sd % Diamantes.shapes.length, frozen: 4 + sd, chains: sd.isEven);
    final r = Random(sd);
    var total = a.ice.fold(0, (x, y) => x + y);
    iceStart += total;
    if (a.hint() == null || a.runs().isNotEmpty) iceOk = false;
    for (var k = 0; k < 120; k++) {
      for (var i = 0; i < Diamantes.cells; i++) {
        if (a.ice[i] < 0 || a.ice[i] > 2 || (a.ice[i] > 0 && (!a.open(i) || a.color[i] < 0))) iceOk = false;
        if (a.ice[i] > 0 && i % n < n - 1 && a.canSwap(i, i + 1)) iceOk = false;
        if (a.ice[i] > 0 && i >= n && a.canSwap(i, i - n)) iceOk = false;
      }
      final ms = a.allMoves();
      if (ms.isEmpty) {
        a.reshuffle();
        if (a.ice.fold(0, (x, y) => x + y) != total) iceOk = false;
        if (a.hint() == null) break;
        continue;
      }
      final m = ms[r.nextInt(ms.length)];
      final steps = a.swap(m[0], m[1]);
      if (steps == null || a.runs().isNotEmpty) iceOk = false;
      for (final st in steps ?? const <GemStep>[]) {
        thaws += st.thawed.length;
        if (st.thawed.any(st.cleared.contains)) iceOk = false;
      }
      final now = a.ice.fold(0, (x, y) => x + y);
      if (now > total) iceOk = false;
      total = now;
      for (var i = 0; i < Diamantes.cells; i++) {
        if (a.open(i) && (a.color[i] < 0 || a.color[i] > Diamantes.spC)) iceOk = false;
      }
    }
  }
  expect('diamantes: las gemas congeladas y encadenadas no se mueven y se rompen de a una capa ($thaws de $iceStart)', iceOk && thaws > 0);
  expect('diamantes: la misma semilla arma el mismo tablero', same);
  expect('diamantes: el tablero nunca queda con líneas sin resolver y siempre hay jugada (o se mezcla)', clean);
  expect('diamantes: el tablero queda siempre lleno', full);
  expect('diamantes: un cambio que no forma línea no cambia nada', invalid);
  expect('diamantes: la pista siempre es una jugada válida', hints);
  // la mejor pista: no toca el tablero, es una jugada válida y nunca es peor que la común
  var bestOk = true, bestBetter = 0, bestTried = 0;
  for (var sd = 1; sd <= 40; sd++) {
    final g = Diamantes(sd);
    for (var k = 0; k < 6; k++) {
      final before = [...g.color], beforeS = [...g.special], sc = g.score, mv = g.moves;
      final b = g.bestHint(), h = g.hint();
      if (b == null) {
        if (h != null) bestOk = false;
        break;
      }
      bestTried++;
      // no cambió nada
      for (var i = 0; i < Diamantes.cells; i++) {
        if (g.color[i] != before[i] || g.special[i] != beforeS[i]) bestOk = false;
      }
      if (g.score != sc || g.moves != mv) bestOk = false;
      if (!g.canSwap(b[0], b[1])) bestOk = false;
      if (h != null && g.gain(b[0], b[1]) > g.gain(h[0], h[1])) bestBetter++;
      if (g.swap(b[0], b[1]) == null) bestOk = false;
    }
  }
  expect('diamantes: la mejor pista es válida y no altera el tablero ($bestTried pistas; $bestBetter mejores que la común)', bestOk && bestTried > 100);
  expect('diamantes: las gemas caen en su columna y son las mismas ($played jugadas)', falls);
  expect('diamantes: toda jugada suma puntos, y aparecen gemas especiales ($specials)', pts && specials > 0);

  // tablero armado a mano: colores 0 a 4 en un dibujo sin líneas, y 5 / 6 para armar los casos
  Diamantes board() {
    final g = Diamantes(1);
    for (var i = 0; i < Diamantes.cells; i++) {
      g.color[i] = (Diamantes.col(i) + 2 * Diamantes.row(i)) % 5;
      g.special[i] = 0;
    }
    return g;
  }

  int at(int row, int col) => row * n + col;
  // cuatro en línea → llama en la gema que se movió
  final f = board();
  for (final c in [0, 1, 3]) {
    f.color[at(7, c)] = 5;
  }
  f.color[at(6, 2)] = 5;
  final fs = f.swap(at(6, 2), at(7, 2));
  expect('diamantes: cuatro en línea dejan un cohete', fs != null && fs.first.made[at(7, 2)] == Diamantes.rocketH && fs.first.cleared.length == 4);
  // tres en diagonal también cuentan
  final dgl = board();
  for (final x in [at(2, 2), at(3, 3), at(4, 5)]) {
    dgl.color[x] = 6;
  }
  final dgs = dgl.canSwap(at(4, 5), at(4, 4)) ? dgl.swap(at(4, 5), at(4, 4)) : null;
  expect('diamantes: tres en diagonal también se van', dgs != null && [at(2, 2), at(3, 3), at(4, 4)].every(dgs.first.cleared.contains));
  // cuatro en diagonal → cohete, y el cohete limpia su fila
  final rk = board();
  for (final x in [at(1, 1), at(2, 2), at(3, 3), at(4, 5)]) {
    rk.color[x] = 6;
  }
  final rks = rk.canSwap(at(4, 5), at(4, 4)) ? rk.swap(at(4, 5), at(4, 4)) : null;
  final rowBlast = board().blast(at(3, 2), Diamantes.rocketH), colBlast = board().blast(at(3, 2), Diamantes.rocketV);
  expect('diamantes: cuatro en diagonal dejan un cohete, que limpia su fila (o su columna)',
      rks != null && rks.first.made[at(4, 4)] == Diamantes.rocketH && rowBlast.length == n && rowBlast.every((c) => Diamantes.row(c) == 3) && colBlast.length == n && colBlast.every((c) => Diamantes.col(c) == 2));
  // ayudas: martillo, rayo e imán dejan el tablero bien armado
  var toolsOk = true, gathered = 0;
  final why = <int>{};
  for (var sd = 1; sd <= 30; sd++) {
    final a = Diamantes(sd, shape: sd % Diamantes.shapes.length, frozen: sd % 5, chains: true, gifts: 3);
    final r = Random(sd);
    if (a.special.where((x) => x != 0).length != 3 || a.runs().isNotEmpty) { toolsOk = false; why.add(1); }
    for (var k = 0; k < 12; k++) {
      final c = r.nextInt(Diamantes.cells);
      if (!a.open(c)) continue;
      final kind = a.color[c], iceC = a.ice[c];
      final before = a.color.where((x) => x == kind).length;
      final steps = switch (k % 3) { 0 => a.hammer(c), 1 => a.zap(c), _ => a.magnet(c) };
      if (k % 3 == 0 && (steps.isEmpty || !(iceC > 0 ? steps.first.thawed.contains(c) : steps.first.cleared.contains(c)))) { toolsOk = false; why.add(2); }
      if (k % 3 == 1 && kind < Diamantes.colors && steps.first.cleared.length + steps.first.thawed.length < before) { toolsOk = false; why.add(3); }
      if (k % 3 == 2 && steps.isNotEmpty) gathered += steps.first.cleared.length;
      if (a.runs().isNotEmpty) { toolsOk = false; why.add(4); }
      for (var i = 0; i < Diamantes.cells; i++) {
        if (a.open(i) ? (a.color[i] < 0 || a.color[i] > Diamantes.spC) : a.color[i] != Diamantes.hole) { toolsOk = false; why.add(5); }
      }
    }
  }
  expect('diamantes: martillo, rayo e imán funcionan y dejan el tablero completo (el imán juntó $gathered) $why', toolsOk && gathered > 50);
  // cinco en línea → cubo
  final h = board();
  for (final c in [0, 1, 3, 4]) {
    h.color[at(7, c)] = 5;
  }
  h.color[at(6, 2)] = 5;
  final hs = h.swap(at(6, 2), at(7, 2));
  expect('diamantes: cinco en línea dejan un cubo', hs != null && hs.first.made[at(7, 2)] == Diamantes.hyper && hs.first.afterColor.contains(Diamantes.cube));
  // L → estrella en la esquina
  final l = board();
  for (final c in [0, 1]) {
    l.color[at(7, c)] = 6;
  }
  l.color[at(6, 2)] = 6;
  l.color[at(5, 2)] = 6;
  l.color[at(7, 3)] = 6;
  final ls = l.swap(at(7, 3), at(7, 2));
  expect('diamantes: una L de 3 y 3 deja una bomba en la esquina', ls != null && ls.first.made[at(7, 2)] == Diamantes.bomb);
  // cuadrado de 2×2 → bomba; al moverla explota donde cae
  final sq = board();
  for (final x in [at(6, 3), at(7, 3), at(7, 4), at(5, 4)]) {
    sq.color[x] = 6;
  }
  final ss = sq.swap(at(5, 4), at(6, 4));
  final bombOk = ss != null && ss.first.made[at(6, 4)] == Diamantes.bomb && ss.first.cleared.length == 4;
  var bombAt = -1;
  for (var i = 0; i < Diamantes.cells; i++) {
    if (sq.color[i] == Diamantes.bombC) bombAt = i;
  }
  var blastOk = false;
  if (bombAt >= 0 && sq.special[bombAt] == Diamantes.bomb) {
    final to = Diamantes.row(bombAt) > 0 ? bombAt - n : bombAt + n;
    final bs = sq.swap(bombAt, to);
    blastOk = bs != null && bs.first.fx.any((x) => x.$1 == 4) && sq.blast(to, Diamantes.bomb).every(bs.first.cleared.contains) && bs.first.cleared.length >= 9 && bs.first.cleared.contains(to);
  }
  expect('diamantes: un cuadrado de 2×2 deja una bomba, y al moverla explota donde cae ($bombOk $blastOk $bombAt)', bombOk && blastOk);
  // T → aspa (limpia las diagonales)
  final t3 = board();
  for (final x in [at(6, 1), at(6, 3), at(5, 2), at(4, 2), at(7, 2)]) {
    t3.color[x] = 6;
  }
  final t3s = t3.swap(at(7, 2), at(6, 2));
  expect('diamantes: una T deja un aspa', t3s != null && t3s.first.made[at(6, 2)] == Diamantes.cross);
  final d = board();
  final dg = d.blast(at(3, 3), Diamantes.cross);
  expect('diamantes: el aspa rompe las dos diagonales', dg.contains(at(0, 0)) && dg.contains(at(7, 7)) && dg.contains(at(6, 0)) && dg.contains(at(0, 6)) && !dg.contains(at(3, 4)));
  // las especiales no tienen color: se mueven a cualquier casilla vecina y se activan ahí
  Diamantes withSp(Map<int, int> sp) {
    final g = board();
    sp.forEach((i, v) {
      g.special[i] = v;
      g.color[i] = v == Diamantes.hyper ? Diamantes.cube : (v == Diamantes.bomb ? Diamantes.bombC : Diamantes.spC);
    });
    return g;
  }

  bool whole(Set<int> cl, {int? r, int? c}) => [for (var k = 0; k < n; k++) r != null ? at(r, k) : at(k, c!)].every(cl.contains);
  final mov = withSp({at(4, 3): Diamantes.star});
  final mvOk = mov.canSwap(at(4, 3), at(4, 4)) && mov.canSwap(at(4, 3), at(3, 3));
  final mvs = mov.swap(at(4, 3), at(4, 4));
  expect('diamantes: una especial se activa al moverla, en la casilla a la que llega',
      mvOk && mvs != null && whole(mvs.first.cleared, r: 4) && whole(mvs.first.cleared, c: 4) && !whole(mvs.first.cleared, c: 3));
  final fl = withSp({at(4, 4): Diamantes.flame});
  final fls = fl.swap(at(4, 4), at(4, 5));
  expect('diamantes: la llama explota las 8 de alrededor', fls != null && fls.first.cleared.length == 9 && fls.first.fx.any((x) => x.$1 == 1) && fls.first.cleared.contains(at(3, 6)));
  // tocándola dos veces se activa en su lugar (y cuenta como jugada); una gema común no
  final tp = withSp({at(4, 3): Diamantes.star, at(1, 1): Diamantes.hyper});
  final tpMoves = tp.moves, tpNo = tp.fire(at(6, 6)) == null && tp.moves == tpMoves;
  final tps = tp.fire(at(4, 3));
  final tpTop = [for (var k = 0; k < 5; k++) tp.color.where((x) => x == k).length].reduce(max);
  final tpc = tp.color[at(1, 1)] == Diamantes.cube ? tp.fire(at(1, 1)) : null;
  expect('diamantes: una especial se activa en su lugar al tocarla dos veces',
      tpNo && tps != null && tp.moves >= tpMoves + 1 && whole(tps.first.cleared, r: 4) && whole(tps.first.cleared, c: 3) && (tpc == null || tpc.first.cleared.length >= tpTop) && tp.runs().isEmpty);
  // una especial alcanzada por otra explosión también se dispara
  final ch = withSp({at(4, 3): Diamantes.rocketH, at(4, 6): Diamantes.rocketV});
  final chs = ch.swap(at(4, 3), at(4, 2));
  expect('diamantes: una especial alcanzada por otra se dispara también', chs != null && whole(chs.first.cleared, r: 4) && whole(chs.first.cleared, c: 6));
  // nunca se alinean con las de color ni entre ellas
  final al = withSp({at(2, 2): Diamantes.star, at(2, 3): Diamantes.star, at(2, 4): Diamantes.star});
  expect('diamantes: las especiales no se alinean entre sí', al.runs().isEmpty);
  // combinaciones de dos especiales
  final c1 = withSp({at(4, 3): Diamantes.rocketH, at(4, 4): Diamantes.rocketH});
  final c1s = c1.swap(at(4, 3), at(4, 4));
  expect('diamantes: cohete + cohete limpian la fila y la columna', c1s != null && whole(c1s.first.cleared, r: 4) && whole(c1s.first.cleared, c: 4) && c1s.first.cleared.length == 2 * n - 1);
  final c2 = withSp({at(4, 3): Diamantes.rocketV, at(4, 4): Diamantes.bomb});
  final c2s = c2.swap(at(4, 3), at(4, 4));
  expect('diamantes: cohete + bomba limpian 3 filas y 3 columnas',
      c2s != null && [3, 4, 5].every((k) => whole(c2s.first.cleared, r: k) && whole(c2s.first.cleared, c: k)) && c2s.first.cleared.length == 6 * n - 9);
  final c3 = withSp({at(4, 3): Diamantes.bomb, at(4, 4): Diamantes.bomb});
  final c3s = c3.swap(at(4, 3), at(4, 4));
  expect('diamantes: bomba + bomba hacen una explosión grande', c3s != null && c3s.first.cleared.length >= 37 && c3s.first.cleared.contains(at(1, 4)) && c3s.first.cleared.contains(at(4, 7)));
  final c4 = withSp({at(4, 3): Diamantes.star, at(4, 4): Diamantes.cross});
  final c4s = c4.swap(at(4, 3), at(4, 4));
  expect('diamantes: estrella + aspa limpian filas, columnas y diagonales',
      c4s != null && whole(c4s.first.cleared, r: 4) && whole(c4s.first.cleared, c: 4) && c4s.first.cleared.contains(at(0, 0)) && c4s.first.cleared.contains(at(7, 1)));
  final c5 = withSp({at(4, 3): Diamantes.nova, at(4, 4): Diamantes.nova});
  final c5s = c5.swap(at(4, 3), at(4, 4));
  expect('diamantes: supernova + supernova limpian todo el tablero', c5s != null && c5s.first.cleared.length == Diamantes.cells);
  final c6 = withSp({at(4, 3): Diamantes.hyper, at(4, 4): Diamantes.rocketH});
  final c6top = [for (var k = 0; k < 5; k++) c6.color.where((x) => x == k).length].reduce(max);
  final c6s = c6.swap(at(4, 3), at(4, 4));
  expect('diamantes: cubo + cohete vuelve cohetes a todo un color y los dispara',
      c6s != null && c6s.first.fx.where((x) => x.$1 == Diamantes.rocketH || x.$1 == Diamantes.rocketV).length >= c6top && c6s.first.cleared.length > 40);
  final c7 = withSp({at(4, 3): Diamantes.hyper, at(4, 4): Diamantes.hyper});
  final c7s = c7.swap(at(4, 3), at(4, 4));
  expect('diamantes: cubo + cubo limpian todo el tablero', c7s != null && c7s.first.cleared.length == Diamantes.cells);
  for (final g in [mov, fl, ch, c1, c2, c3, c4, c5, c6, c7]) {
    if (g.runs().isNotEmpty || g.color.any((x) => x < 0 || x > Diamantes.spC)) expect('diamantes: después de un combo el tablero queda bien', false);
  }
  // el cubo se lleva todo un color
  final q = board();
  q.color[at(4, 4)] = Diamantes.cube;
  q.special[at(4, 4)] = Diamantes.hyper;
  final target = q.color[at(4, 5)];
  final howMany = q.color.where((c) => c == target).length;
  final qs = q.swap(at(4, 4), at(4, 5));
  expect('diamantes: el cubo se lleva todas las gemas de ese color', qs != null && qs.first.cleared.length == howMany + 1 && qs.first.fx.any((x) => x.$1 == 3));
  expect('diamantes: no se cambian gemas que no son vecinas', !q.canSwap(0, 2) && !q.canSwap(n - 1, n) && q.swap(0, n + 1) == null && !q.canSwap(-1, 0) && !q.canSwap(Diamantes.cells - 1, Diamantes.cells));
}

/// La Góndola: tableros parejos, nunca se traba del todo y jugando al azar con pistas se termina.
void _checkGondola(void Function(String, bool) expect) {
  var same = true, triples = true, noStart = true, free = true, locks = true, deep = true, pinsOk = true, pinsSeen = 0, bombsOk = true, blasts = 0, ends = 0, played = 0, doors = 0, stuckN = 0, stepsSum = 0;
  for (var lvl = 1; lvl <= 10; lvl++) {
    for (var sd = 1; sd <= 6; sd++) {
      final a = Gondola(sd, lvl), b = Gondola(sd, lvl);
      if ('${a.stock}${a.lock}' != '${b.stock}${b.lock}') same = false;
      if (a.layers < 3 || a.stock.any((sh) => sh.length != a.layers)) deep = false;
      final count = <int, int>{};
      for (final x in a.belt) {
        count[x] = (count[x] ?? 0) + 1;
      }
      for (final sh in a.stock) {
        for (final l in sh) {
          for (final x in l) {
            if (x >= 0) count[x] = (count[x] ?? 0) + 1;
          }
        }
      }
      if (count.values.any((v) => v % 3 != 0) || a.left != a.total) triples = false;
      for (var s = 0; s < a.shelves; s++) {
        final f = a.front(s);
        if (f[0] >= 0 && f[0] == f[1] && f[1] == f[2]) noStart = false;
      }
      if (lvl >= 3 && (a.lock.every((x) => x == 0) || !a.glass.contains(true))) locks = false;
      pinsSeen += a.pinsLeft;
      if (lvl < 3 && a.pinsLeft > 0) pinsOk = false;
      // un producto con candadito no se puede sacar de su lugar
      for (var sh = 0; sh < a.shelves; sh++) {
        for (var c = 0; c < 3; c++) {
          if (a.pinned(sh, c) && [for (var t = 0; t < a.shelves; t++) for (var tc = 0; tc < 3; tc++) a.canMove(sh, c, t, tc)].any((x) => x)) pinsOk = false;
        }
      }
      final lk = a.lock.indexWhere((x) => x > 0);
      if (lk >= 0 && [for (var t = 0; t < a.shelves; t++) a.move(lk, 0, t, 0)].any((x) => x != -2)) locks = false;
      // jugar: la pista si hay, si no una jugada al azar; cada tanto, mezclar
      final r = Random(sd * 100 + lvl);
      var guard = 0;
      while (!a.done && guard++ < 60000) {
        if (a.emptyFront < 1) free = false;
        if (a.stuck) {
          stuckN++;
          a.shuffle(r);
          if (a.stuck) break; // ni mezclando: partida trabada de verdad
          continue;
        }
        // casi siempre la jugada razonable; cada tanto una cualquiera (como alguien que se equivoca)
        final m = r.nextInt(6) == 0 ? null : a.smart(r);
        if (m != null) {
          a.move(m[0], m[1], m[2], m[3], nowMs: guard * 1000);
        } else {
          final from = [for (var i = 0; i < a.belt.length; i++) if (a.belt[i] >= 0) (-1, i), for (var s = 0; s < a.shelves; s++) for (var c = 0; c < 3; c++) if (a.usable(s) && a.front(s)[c] >= 0) (s, c)];
          final to = [for (var s = 0; s < a.shelves; s++) for (var c = 0; c < 3; c++) if (a.usable(s) && a.front(s)[c] < 0) (s, c)];
          if (from.isEmpty || to.isEmpty) break;
          var moved = false;
          for (var tr = 0; tr < 40 && !moved; tr++) {
            final f = from[r.nextInt(from.length)], t = to[r.nextInt(to.length)];
            moved = a.move(f.$1, f.$2, t.$1, t.$2, nowMs: guard * 1000) != -2;
          }
          if (!moved || guard % 400 == 399) a.shuffle(r);
        }
        if (a.left % 3 != 0) triples = false;
        if (a.justBlasted.isNotEmpty) {
          blasts++;
          // después de una explosión, de cada producto sigue habiendo de a tres
          final cnt = <int, int>{};
          for (final x in a.belt) {
            if (x >= 0) cnt[x] = (cnt[x] ?? 0) + 1;
          }
          for (final sh in a.stock) {
            for (final l in sh) {
              for (final x in l) {
                if (x >= 0) cnt[x] = (cnt[x] ?? 0) + 1;
              }
            }
          }
          if (cnt.values.any((v) => v % 3 != 0)) bombsOk = false;
        }
      }
      played++;
      stepsSum += guard;
      if (a.done) ends++;
      doors += a.closed.where((x) => x).length;
      if (a.done && a.lock.any((x) => x > 0)) locks = false;
      if (a.done && a.pinsLeft > 0) pinsOk = false;
    }
  }
  final steps = played == 0 ? 0 : stepsSum ~/ played;
  expect('góndola: la misma semilla arma el mismo tablero', same);
  expect('góndola: de cada producto hay de a tres', triples);
  expect('góndola: ningún casillero empieza con tres iguales', noStart);
  expect('góndola: todos los casilleros tienen 3 o más filas de fondo', deep);
  expect('góndola: el mueble es de 2 casilleros por fila y hasta 5 filas', [for (var l = 1; l <= 30; l++) Gondola(1, l)].every((x) => x.cols == 2 && x.rows <= 5 && x.shelves >= 6));
  expect('góndola: desde el nivel 4 hay cinta con productos que pasan, y antes no', Gondola(1, 3).belt.isEmpty && Gondola(1, 4).belt.length >= 4 && Gondola(1, 9).belt.length >= 9);
  expect('góndola: mucha variedad (nivel 1: ${Gondola(1, 1).kinds} productos; nivel 6: ${Gondola(1, 6).kinds})', Gondola(1, 1).kinds >= 9 && Gondola(1, 6).kinds >= 30);
  expect('góndola: hay casilleros de vidrio y con cadena, y de ahí no se saca nada hasta abrirlos', locks);
  expect('góndola: siempre queda un lugar libre adelante (sin movidas: $stuckN veces)', free);
  expect('góndola: desde el nivel 3 hay productos con candadito que no se mueven ($pinsSeen en total)', pinsOk && pinsSeen > 0);
  expect('góndola: las bombas se llevan tríos completos ($blasts explosiones)', bombsOk && blasts > 0);
  expect('góndola: se cierran puertas de casilleros vacíos ($doors en total)', doors > 0);
  expect('góndola: jugando razonablemente (con errores) se vacían todos los tableros ($ends de $played, $steps jugadas en promedio)', ends == played);
  final g = Gondola(5, 1);
  final h0 = g.hint();
  expect('góndola: jugadas inválidas no cambian nada', g.move(0, 0, 0, 1) == -2 && g.move(-1, 0, 1, 0) == -2 && g.move(0, 9, 1, 0) == -2 && g.moves == 0 && (h0 == null || g.canMove(h0[0], h0[1], h0[2], h0[3])));
  // el vidrio se rompe cuando un vecino junta tres
  var broke = false;
  for (var sd = 1; sd < 40 && !broke; sd++) {
    final x = Gondola(sd, 4);
    final r = Random(sd);
    for (var k = 0; k < 4000 && !x.done; k++) {
      final before = [...x.lock];
      final h = x.hint();
      var hit = -1;
      if (h != null) {
        hit = x.move(h[0], h[1], h[2], h[3], nowMs: k * 1000);
      } else {
        final from = [for (var i = 0; i < x.belt.length; i++) if (x.belt[i] >= 0) (-1, i), for (var s = 0; s < x.shelves; s++) for (var c = 0; c < 3; c++) if (x.usable(s) && x.front(s)[c] >= 0) (s, c)];
        final to = [for (var s = 0; s < x.shelves; s++) for (var c = 0; c < 3; c++) if (x.usable(s) && x.front(s)[c] < 0) (s, c)];
        if (from.isEmpty || to.isEmpty) break;
        final f = from[r.nextInt(from.length)], t = to[r.nextInt(to.length)];
        hit = x.move(f.$1, f.$2, t.$1, t.$2, nowMs: k * 1000);
      }
      if (hit >= 0) {
        final near = x.around(hit).toSet();
        final changed = [for (var s = 0; s < x.shelves; s++) if (x.lock[s] != before[s]) s];
        if (changed.isNotEmpty && changed.every(near.contains)) broke = true;
        if (changed.any((s) => !near.contains(s))) {
          broke = false;
          break;
        }
      }
    }
  }
  expect('góndola: lo trabado se abre solo con jugadas de los casilleros de alrededor', broke);
  // la pista: si hay tres iguales a la vista (aunque estén en tres casilleros distintos), los encuentra
  var hintOk = true, hintSeen = 0;
  for (var sd = 1; sd <= 30; sd++) {
    final x = Gondola(sd, 3);
    final seen = <int, int>{};
    for (var sh = 0; sh < x.shelves; sh++) {
      if (!x.usable(sh)) continue;
      for (final k in x.front(sh)) {
        if (k >= 0) seen[k] = (seen[k] ?? 0) + 1;
      }
    }
    final any = seen.values.any((v) => v >= 3);
    final t = x.visibleTriple();
    if (any) hintSeen++;
    if (any != (t != null)) hintOk = false;
    if (t != null) {
      final ks = {for (final (sh, c) in t) x.front(sh)[c]};
      if (t.length != 3 || ks.length != 1 || t.toSet().length != 3 || t.any((e) => !x.usable(e.$1))) hintOk = false;
    }
  }
  expect('góndola: la pista marca tres iguales a la vista aunque estén separados ($hintSeen de 30 tableros los tenían)', hintOk && hintSeen > 0);
  final mg = Gondola(3, 2);
  final l0 = mg.left;
  final mk = mg.magnet();
  expect('góndola: el imán se lleva tres iguales', mk < 0 ? mg.left == l0 : mg.left == l0 - 3);
}

/// Llamadas en grupo: con cualquier orden de llegada de las señales, cada par se conecta una sola vez.
void _checkCalls(void Function(String, bool) expect) {
  // simula N equipos que se mandan señales en desorden
  (bool, String) run(int n, Set<String> answer, Random r, {Set<String> decline = const {}}) {
    final ids = [for (var i = 0; i < n; i++) 'e$i'];
    final host = ids.first;
    final mesh = <String, CallMesh>{
      for (final x in ids) x: CallMesh(me: x, host: host, invited: ids, outgoing: x == host),
    };
    final queue = <(String from, String to, String kind, List<String> peers)>[];
    final offers = <String>[];
    void doSteps(String me, List<CallStep> steps) {
      for (final st in steps) {
        if (st.kind == 'end') continue;
        queue.add((me, st.to, st.kind, st.peers));
        if (st.kind == 'offer') offers.add('$me>${st.to}');
      }
    }

    // los invitados atienden (o no) en cualquier orden
    for (final x in ids.skip(1)) {
      if (answer.contains(x)) queue.add((x, host, 'accept', const []));
      if (decline.contains(x)) queue.add((x, host, 'decline', const []));
    }
    var guard = 0;
    while (queue.isNotEmpty && guard++ < 5000) {
      final (from, to, kind, peers) = queue.removeAt(r.nextInt(queue.length)); // desorden total
      final m = mesh[to]!;
      switch (kind) {
        case 'accept':
          doSteps(to, m.accept(from));
        case 'decline':
          doSteps(to, m.decline(from));
        case 'peers':
          doSteps(to, m.peers(peers));
        case 'offer':
          doSteps(to, m.offer(from));
        case 'answer':
          m.connected(from);
          mesh[from]!.connected(to);
      }
    }
    final inside = [host, ...answer];
    final pairs = <String>{};
    for (final o in offers) {
      final p = o.split('>')..sort();
      if (!pairs.add(p.join('-'))) return (false, 'par repetido $p');
    }
    for (var i = 0; i < inside.length; i++) {
      for (var j = i + 1; j < inside.length; j++) {
        final p = [inside[i], inside[j]]..sort();
        if (!pairs.contains(p.join('-'))) return (false, 'faltó conectar $p');
        if (!mesh[inside[i]]!.inCall.contains(inside[j])) return (false, '${inside[i]} no ve a ${inside[j]}');
      }
    }
    return (true, '${offers.length} conexiones');
  }

  var ok = true;
  var why = '';
  for (var k = 0; k < 400 && ok; k++) {
    final r = Random(k);
    final n = 2 + r.nextInt(5); // de 2 a 6
    final ans = {for (var i = 1; i < n; i++) if (r.nextDouble() < .75) 'e$i'};
    final dec = {for (var i = 1; i < n; i++) if (!ans.contains('e$i')) 'e$i'};
    final (good, w) = run(n, ans, r, decline: dec);
    if (!good) {
      ok = false;
      why = 'n=$n atienden=$ans: $w';
    }
  }
  expect('llamadas en grupo: cada par se conecta una sola vez, aunque atiendan a la vez (400 casos al azar) ${why.isEmpty ? '' : why}', ok);

  final one = CallMesh(me: 'a', host: 'a', invited: ['a', 'b'], outgoing: true);
  expect('llamadas: si el único invitado no atiende, se corta', one.decline('b').any((s) => s.kind == 'end'));
  final g = CallMesh(me: 'a', host: 'a', invited: ['a', 'b', 'c'], outgoing: true);
  g.accept('b');
  expect('llamadas: si en un grupo uno no atiende, sigue con los demás', g.decline('c').isEmpty && !g.ended);
  expect('llamadas: cuando se va el último, se corta', g.bye('b').any((s) => s.kind == 'end'));
  final w = CallMesh(me: 'a', host: 'a', invited: ['a', 'b', 'c'], outgoing: true);
  w.accept('b');
  expect('llamadas: si se va uno pero otro todavía está sonando, no se corta', w.bye('b').isEmpty);
  // sumar a alguien con la llamada empezada: lo suma uno que NO es el que llamó
  final ha = CallMesh(me: 'a', host: 'a', invited: ['a', 'b'], outgoing: true);
  final hb = CallMesh(me: 'b', host: 'a', invited: ['a', 'b'], outgoing: false);
  ha.accept('b');
  hb.offer('a');
  hb.connected('a');
  final noInv = hb.accept('c').isEmpty; // sin invitarlo no se acepta
  hb.invite('c');
  final hc = CallMesh(me: 'c', host: 'b', invited: ['a', 'b', 'c'], outgoing: false);
  final st = hb.accept('c');
  final lista = st.where((x) => x.kind == 'peers').firstOrNull?.peers ?? const [];
  final ofC = hc.peers(lista);
  expect('llamadas: sumar a alguien en plena llamada lo conecta con todos, una sola vez',
      noInv && st.any((x) => x.kind == 'offer' && x.to == 'c') && lista.join() == 'a' && ofC.length == 1 && ofC.first.to == 'a' && ha.offer('c').length == 1);
  expect('llamadas: si el sumado no atiende, la llamada sigue', hb.decline('c').isEmpty && !hb.ended && !hb.invite('a'));
  final dup = CallMesh(me: 'a', host: 'a', invited: ['a', 'b'], outgoing: true);
  dup.accept('b');
  expect('llamadas: un «atendí» repetido no conecta dos veces', dup.accept('b').isEmpty);
}

/// Conexión desde otro lugar: el túnel lleva HTTP, subidas grandes y websockets como en la misma red.
Future<void> _checkTunnel(void Function(String, bool) expect) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((req) async {
    if (req.uri.path == '/ws') {
      final ws = await WebSocketTransformer.upgrade(req);
      ws.listen((m) => ws.add('eco: $m'));
      return;
    }
    if (req.method == 'POST') {
      var n = 0, sum = 0;
      await for (final b in req) {
        n += b.length;
        for (final x in b) {
          sum = (sum + x) & 0xFFFFFF;
        }
      }
      req.response.write('$n/$sum');
    } else {
      req.response.write('hola desde lejos');
    }
    await req.response.close();
  });
  final pair = MemoryLinkPair();
  final a = Tunnel(pair.a, targetPort: 1, initiator: true);
  final b = Tunnel(pair.b, targetPort: server.port, initiator: false);
  final port = await a.start();
  await b.start();
  final http = HttpClient();
  try {
    final r1 = await (await http.get('127.0.0.1', port, '/')).close();
    final t1 = await utf8.decodeStream(r1);
    expect('túnel: un pedido común llega al otro equipo ($t1)', t1 == 'hola desde lejos');
    // 3 MB que tienen que llegar enteros y sin cambios
    final data = Uint8List.fromList(List.generate(3 << 20, (i) => (i * 31 + 7) & 0xFF));
    var sum = 0;
    for (final x in data) {
      sum = (sum + x) & 0xFFFFFF;
    }
    final req = await http.post('127.0.0.1', port, '/up');
    req.contentLength = data.length;
    req.add(data);
    final t2 = await utf8.decodeStream(await req.close());
    expect('túnel: un archivo de 3 MB llega entero ($t2)', t2 == '${data.length}/$sum');
    // varias conexiones a la vez
    final many = await Future.wait([for (var i = 0; i < 8; i++) http.get('127.0.0.1', port, '/').then((q) => q.close()).then(utf8.decodeStream)]);
    expect('túnel: 8 conexiones a la vez', many.every((x) => x == 'hola desde lejos'));
    final ws = await WebSocket.connect('ws://127.0.0.1:$port/ws');
    ws.add('truco');
    final echo = await ws.first.timeout(const Duration(seconds: 5));
    await ws.close();
    expect('túnel: los juegos en vivo (websocket) andan ($echo)', echo == 'eco: truco');
    final ctl = b.controls.first.timeout(const Duration(seconds: 3));
    await a.sendControl({'expira': 123});
    expect('túnel: mensajes de control (tiempo restante)', (await ctl)['expira'] == 123);
  } catch (e) {
    expect('túnel: sin errores ($e)', false);
  } finally {
    http.close(force: true);
    await a.close();
    await b.close();
    await server.close(force: true);
  }
}

/// Herramienta «Buscar en la PC»: busca por nombre sin importar tildes ni mayúsculas.
Future<void> _checkFind(void Function(String, bool) expect) async {
  final tmp = await Directory.systemTemp.createTemp('wdfind');
  try {
    final sep = Platform.pathSeparator;
    await Directory('${tmp.path}${sep}Facturas 2026${sep}Luz').create(recursive: true);
    await File('${tmp.path}${sep}Facturas 2026${sep}Luz${sep}Factura Enero.pdf').writeAsString('x');
    await File('${tmp.path}${sep}Fotos de Mamá.jpg').writeAsString('x');
    await Directory('${tmp.path}${sep}node_modules').create();
    await File('${tmp.path}${sep}node_modules${sep}factura.js').writeAsString('x');
    await File('${tmp.path}$sep.oculto factura.txt').writeAsString('x');
    final roots = [
      {'id': 's1', 'name': 'Compartida', 'path': tmp.path}
    ];
    final a = await findFiles(roots, 'FACTURA');
    final names = a.map((e) => e['name']).toSet();
    expect('buscar en la PC: encuentra carpetas y archivos en subcarpetas, sin mirar ocultos ni node_modules ($names)',
        names.containsAll({'Facturas 2026', 'Factura Enero.pdf'}) && !names.contains('factura.js') && !names.contains('.oculto factura.txt'));
    final b = await findFiles(roots, 'fotos mama');
    expect('buscar en la PC: no importan tildes ni mayúsculas, y todas las palabras', b.length == 1 && b.first['path'] == 'Fotos de Mamá.jpg');
    final c = await findFiles(roots, 'enero luz');
    expect('buscar en la PC: la ruta queda relativa a la carpeta', c.isEmpty);
    final d = await findFiles(roots, 'enero');
    expect('buscar en la PC: ruta relativa con barras', d.length == 1 && d.first['path'] == 'Facturas 2026/Luz/Factura Enero.pdf' && d.first['share'] == 's1');
  } finally {
    await tmp.delete(recursive: true);
  }
}

void _games(List<(String, bool)> pre) {
  var ok = true;
  void expect(String what, bool cond) {
    print('${cond ? 'OK   ' : 'FALLA'} $what');
    if (!cond) ok = false;
  }

  for (final (w, c) in pre) {
    expect(w, c);
  }

  var g = Game(type: 'ttt', a: 'A', b: 'B', aName: 'Ana', bName: 'Beto');
  expect('ta-te-ti: empieza A', g.turn == 'A');
  expect('ta-te-ti: B no puede jugar fuera de turno', !g.play('B', 0));
  for (final (p, c) in [('A', 0), ('B', 3), ('A', 1), ('B', 4), ('A', 2)]) {
    g.play(p, c);
  }
  expect('ta-te-ti: gana A con la fila de arriba', g.winner == 'A' && g.line.join(',') == '0,1,2');
  expect('ta-te-ti: terminado no acepta más jugadas', !g.play('B', 8));
  g = Game(type: 'ttt', a: 'A', b: 'B', aName: '', bName: '');
  for (final (p, c) in [('A', 0), ('B', 1), ('A', 2), ('B', 4), ('A', 3), ('B', 5), ('A', 7), ('B', 6), ('A', 8)]) {
    g.play(p, c);
  }
  expect('ta-te-ti: empate', g.winner == 'empate');
  expect('ta-te-ti: viaja y vuelve igual', Game.fromJson(g.toJson()).board.join() == g.board.join());

  var c = Game(type: 'c4', a: 'A', b: 'B', aName: '', bName: '');
  for (final (p, col) in [('A', 0), ('B', 1), ('A', 0), ('B', 1), ('A', 0), ('B', 1), ('A', 0)]) {
    c.play(p, col);
  }
  expect('cuatro en línea: gana A en vertical', c.winner == 'A' && c.line.length == 4);
  c = Game(type: 'c4', a: 'A', b: 'B', aName: '', bName: '');
  for (final (p, col) in [('A', 0), ('B', 0), ('A', 1), ('B', 1), ('A', 2), ('B', 2), ('A', 3)]) {
    c.play(p, col);
  }
  expect('cuatro en línea: gana A en horizontal', c.winner == 'A');
  c = Game(type: 'c4', a: 'A', b: 'B', aName: '', bName: '');
  var full = true;
  for (var i = 0; i < 6; i++) {
    full = c.play(c.turn, 0) && full;
  }
  expect('cuatro en línea: columna llena no acepta más', !c.play(c.turn, 0) && full);

  final p = Game(type: 'ppt', a: 'A', b: 'B', aName: '', bName: '');
  p.play('A', 0); // piedra
  expect('piedra-papel-tijera: no se ve hasta que eligen los dos', p.hidden(0) && p.winner == null);
  p.play('B', 2); // tijera
  expect('piedra-papel-tijera: piedra gana a tijera', p.winner == 'A');
  final r = p.rematch();
  expect('revancha: empieza el otro y tablero limpio', r.a == 'B' && r.board.every((x) => x.isEmpty));

  // ---------- damas ----------
  var d = Game(type: 'dam', a: 'A', b: 'B', aName: '', bName: '');
  expect('damas: 12 fichas por lado', d.board.where((x) => x == 'a').length == 12 && d.board.where((x) => x == 'b').length == 12);
  expect('damas: empieza A con 7 jugadas', d.turn == 'A' && d.damMoves('A').length == 7);
  final back = Game(type: 'dam', a: 'A', b: 'B', aName: '', bName: '', board: List.filled(64, ''))
    ..board[37] = 'a'
    ..board[1] = 'b';
  expect('damas: el peón no va hacia atrás', !back.play('A', 37 * 64 + 46) && back.play('A', 37 * 64 + 28));
  // tablero armado a mano (casillas oscuras): A en 37 y B en 28 y 12 → come dos y corona
  d = Game(type: 'dam', a: 'A', b: 'B', aName: '', bName: '', board: List.filled(64, ''));
  d.board[37] = 'a';
  d.board[28] = 'b';
  d.board[12] = 'b';
  d.board[57] = 'a'; // otra ficha propia que podría moverse sin comer
  final ms = d.damMoves('A');
  expect('damas: comer es obligatorio', ms.isNotEmpty && ms.every((m) => m.$3 >= 0));
  expect('damas: come y salta', d.play('A', 37 * 64 + 19) && d.board[28].isEmpty && d.board[19] == 'a');
  expect('damas: sigue comiendo con la misma ficha', d.turn == 'A' && (d.x['lock'] as int) == 19);
  expect('damas: con la otra no puede', !d.play('A', 57 * 64 + 48));
  expect('damas: segunda comida', d.play('A', 19 * 64 + 5) && d.board[12].isEmpty);
  expect('damas: corona al llegar arriba', d.board[5] == 'A');
  expect('damas: B sin fichas → gana A', d.winner == 'A');
  // dama voladora
  d = Game(type: 'dam', a: 'A', b: 'B', aName: '', bName: '', board: List.filled(64, ''));
  d.board[62] = 'A';
  d.board[35] = 'b';
  d.board[1] = 'b';
  expect('damas: la dama come de lejos', d.damMoves('A').any((m) => m.$1 == 62 && m.$3 == 35 && m.$2 == 26));
  expect('damas: viaja y vuelve igual', Game.fromJson(d.toJson()).board.join(',') == d.board.join(','));

  // ---------- batalla naval ----------
  final fl = Game.randomFleet();
  final cells = fl.expand((s) => s).toList();
  expect('naval: flota de 5 barcos sin superponerse', fl.length == 5 && cells.toSet().length == 14);
  final ga = Game(type: 'bn', a: 'A', b: 'B', aName: '', bName: '', sec: [[0, 1], [10, 11, 12]]);
  final gb = Game.fromJson(Game.wire(ga.toJson()))..sec = [[63, 62]];
  expect('naval: la flota no viaja', !Game.wire(ga.toJson()).containsKey('sec'));
  expect('naval: dispara A', ga.play('A', 63) && !ga.play('A', 5));
  var atB = Game.fromJson(Game.wire(ga.toJson()))..sec = gb.sec;
  expect('naval: B contesta solo (tocado) y A vuelve a tirar', atB.resolve('B') && atB.board[64 + 63] == 'x' && atB.turn == 'A');
  var atA = Game.fromJson(Game.wire(atB.toJson()))..sec = ga.sec;
  atA.play('A', 62);
  atB = Game.fromJson(Game.wire(atA.toJson()))..sec = gb.sec;
  atB.resolve('B');
  expect('naval: hundido y gana A', atB.board[127] == 's' && atB.board[126] == 's' && atB.winner == 'A');
  final w = Game(type: 'bn', a: 'A', b: 'B', aName: '', bName: '');
  w.play('A', 7);
  final wb = Game.fromJson(w.toJson())..sec = [[0, 1]];
  wb.resolve('B');
  expect('naval: agua → le toca a B', wb.board[64 + 7] == 'o' && wb.turn == 'B');

  // ---------- ahorcado ----------
  expect('ahorcado: normaliza tildes y deja la ñ', Game.normalizeWord(' Pingüino ñandú ') == 'PINGUINO ÑANDU');
  expect('ahorcado: rechaza números', Game.normalizeWord('abc1') == null);
  final h = Game(type: 'ahg', a: 'A', b: 'B', aName: '', bName: '')..setWord('OSO');
  final hb = Game.fromJson(Game.wire(h.toJson()));
  expect('ahorcado: la palabra no viaja', hb.sec == null && hb.board.length == 3);
  expect('ahorcado: A no adivina', !hb.play('A', 'O'.codeUnitAt(0)));
  expect('ahorcado: B elige letra', hb.play('B', 'O'.codeUnitAt(0)) && !hb.play('B', 'S'.codeUnitAt(0)));
  var ha = Game.fromJson(Game.wire(hb.toJson()))..sec = 'OSO';
  expect('ahorcado: A contesta solo', ha.resolve('A') && ha.board.join(',') == 'O,,O' && ha.turn == 'B');
  ha.play('B', 'S'.codeUnitAt(0));
  ha.resolve('A');
  expect('ahorcado: B adivina y gana', ha.winner == 'B');
  final hl = Game(type: 'ahg', a: 'A', b: 'B', aName: '', bName: '')..setWord('SOL');
  for (final l in 'QWERTY'.split('')) {
    hl.play('B', l.codeUnitAt(0));
    hl.resolve('A');
  }
  expect('ahorcado: 6 errores → gana A y se ve la palabra', hl.winner == 'A' && hl.board.join() == 'SOL');

  // ---------- tetris ----------
  var tt = Tetris(seed: 1);
  expect('tetris: arranca con pieza y 5 próximas', !tt.over && tt.next.length == 5);
  var moves = 0;
  while (tt.move(-1)) {
    moves++;
  }
  expect('tetris: no se sale por la izquierda', moves <= 3 && tt.current.every((c) => c.$1 >= 0));
  tt = Tetris(seed: 2);
  tt.piece = 'I';
  tt.rot = 0;
  tt.px = 3;
  tt.py = -1;
  for (var x = 0; x < 10; x++) {
    if (x < 3 || x > 6) tt.cells[19 * 10 + x] = 'G';
  }
  tt.hardDrop();
  expect('tetris: la I acostada cae al fondo y borra la línea', tt.lines == 1 && tt.cells.sublist(190).every((c) => c.isEmpty));
  tt = Tetris(seed: 3);
  for (var y = 16; y < 20; y++) {
    for (var x = 0; x < 9; x++) {
      tt.cells[y * 10 + x] = 'G';
    }
  }
  tt.piece = 'I';
  tt.rot = 1;
  tt.px = 7;
  tt.py = 0;
  tt.hardDrop();
  expect('tetris: TETRIS (4 líneas) manda 4 de basura', tt.lines == 4 && tt.lastSent == 4 && tt.garbageSent == 4);
  tt = Tetris(seed: 5);
  tt.pendingGarbage = 2;
  tt.hardDrop();
  final bottom = tt.cells.sublist(180);
  expect('tetris: la basura sube desde abajo con un agujero por fila', bottom.where((c) => c == 'G').length == 18);
  tt = Tetris(seed: 6);
  tt.pendingGarbage = 3;
  for (var x = 0; x < 10; x++) {
    if (x != 4) tt.cells[19 * 10 + x] = 'G';
    if (x != 4) tt.cells[18 * 10 + x] = 'G';
  }
  tt.piece = 'I';
  tt.rot = 1;
  tt.px = 2;
  tt.py = 0;
  tt.hardDrop();
  expect('tetris: hacer líneas descuenta la basura que venía', tt.pendingGarbage == 2 && tt.garbageSent == 0);
  tt = Tetris(seed: 7);
  for (var i = 0; i < 40; i++) {
    if (i % 10 != 9) tt.cells[i] = 'G'; // filas de arriba casi llenas (con hueco: no se borran)
  }
  tt.hardDrop();
  expect('tetris: lleno hasta arriba → perdió', tt.over);
  tt = Tetris(seed: 8);
  tt.piece = 'T';
  tt.rot = 0;
  tt.px = 8; // contra la pared derecha
  expect('tetris: gira contra la pared corriéndose', tt.rotate() || tt.rotate());
  expect('tetris: guardar cambia la pieza una vez por turno', tt.holdPiece() && !tt.holdPiece());
  expect('tetris: foto de 200 casillas', tt.snapshot().length == 200);

  // ---------- la computadora ----------
  final rnd = Random(1);
  var ai = Game(type: 'ttt', a: 'A', b: cpuId, aName: '', bName: '');
  ai.play('A', 0);
  ai.play(cpuId, 4);
  ai.play('A', 1);
  var tapa = 0;
  for (var k = 0; k < 40; k++) {
    if (cpuMove(ai, rnd: Random(k)) == 2) tapa++;
  }
  expect('compu ta-te-ti: casi siempre tapa la línea ($tapa/40)', tapa >= 25);
  ai = Game(type: 'c4', a: cpuId, b: 'B', aName: '', bName: '');
  for (final (pl, c) in [(cpuId, 0), ('B', 6), (cpuId, 0), ('B', 6), (cpuId, 0), ('B', 5)]) {
    ai.play(pl, c);
  }
  expect('compu cuatro en línea: gana si puede', cpuMove(ai, rnd: rnd) == 0);
  ai = Game(type: 'c4', a: 'A', b: cpuId, aName: '', bName: '');
  for (final (pl, c) in [('A', 2), (cpuId, 6), ('A', 3), (cpuId, 6), ('A', 4)]) {
    ai.play(pl, c);
  }
  final blk = cpuMove(ai, rnd: rnd);
  expect('compu cuatro en línea: tapa (jugó $blk)', blk == 1 || blk == 5);
  ai = Game(type: 'dam', a: 'A', b: cpuId, aName: '', bName: '');
  ai.play('A', 42 * 64 + 33);
  final dm = cpuMove(ai, rnd: rnd);
  expect('compu damas: jugada válida', dm != null && ai.damMoves(cpuId).any((m) => m.$1 * 64 + m.$2 == dm));
  ai = Game(type: 'bn', a: cpuId, b: 'B', aName: '', bName: '');
  ai.board[64 + 27] = 'x';
  final shot = cpuMove(ai, rnd: rnd)!;
  expect('compu naval: remata al lado del tocado (tiró $shot)', [19, 26, 28, 35].contains(shot));

  // ---------- pac-man ----------
  var pm = Pacman(seed: 1)..readyT = 0;
  final startScore = pm.score;
  pm.steer((-1, 0));
  for (var k = 0; k < 30; k++) {
    pm.update(1 / 30);
  }
  expect('pac-man: come puntitos al moverse (${pm.score})', pm.score > startScore && !pm.over);
  expect('pac-man: 150 puntitos y pastillas', Pacman(seed: 2).pelletsLeft == 150);
  pm = Pacman(seed: 3)..readyT = 0;
  pm.steer((0, 1)); // abajo de la salida hay pared
  pm.update(.2);
  expect('pac-man: las paredes frenan', !pm.wall(pm.pac.x, pm.pac.y));
  pm = Pacman(seed: 4)..readyT = 0;
  pm.food[1 * Pacman.w + 1] = 2;
  pm.pac
    ..x = 2
    ..y = 1
    ..dir = (-1, 0)
    ..prog = 0;
  pm.ghosts[0]
    ..x = 5
    ..y = 1;
  pm.wanted = (-1, 0);
  for (var k = 0; k < 10; k++) {
    pm.update(1 / 30);
  }
  expect('pac-man: la pastilla asusta a los fantasmas', pm.frightT > 0 && pm.ghosts[0].scared);
  pm.ghosts[0]
    ..x = pm.pac.x
    ..y = pm.pac.y
    ..prog = 0;
  final before = pm.score;
  pm.update(1 / 60);
  expect('pac-man: comerse un fantasma da puntos', pm.score >= before + 200 && pm.ghostsEaten == 1);
  pm = Pacman(seed: 5)..readyT = 0;
  pm.ghosts[0]
    ..x = pm.pac.x
    ..y = pm.pac.y
    ..prog = 0
    ..state = 'out';
  pm.update(1 / 60);
  expect('pac-man: lo agarra un fantasma → pierde una vida', pm.lives == 2 && pm.dying);
  pm = Pacman(seed: 6)..readyT = 0;
  for (var i = 0; i < pm.food.length; i++) {
    pm.food[i] = 0;
  }
  pm.food[15 * Pacman.w + 8] = 1;
  pm.steer((-1, 0));
  for (var k = 0; k < 30; k++) {
    pm.update(1 / 30);
  }
  expect('pac-man: sin puntitos pasa de nivel y cambia el laberinto', pm.level == 2 && pm.pelletsLeft > 100 && pm.mazeIndex != 0);
  // laberintos: todos alcanzables y sin callejones
  var mazesOk = true;
  for (final name in Pacman.mazeNames) {
    final mz = Pacman.mazes[name]!;
    bool walk(int x, int y) => y >= 0 && y < Pacman.h && !Pacman.wallIn(mz, x, y);
    final seen = <int>{15 * Pacman.w + 9};
    final st = [(9, 15)];
    while (st.isNotEmpty) {
      final (x, y) = st.removeLast();
      for (final (dx, dy) in Pacman.dirs) {
        final nx = (x + dx) % Pacman.w, ny = y + dy;
        if (walk(nx, ny) && seen.add(ny * Pacman.w + nx)) st.add((nx, ny));
      }
    }
    for (var y = 0; y < Pacman.h; y++) {
      for (var x = 0; x < Pacman.w; x++) {
        if ('.o'.contains(mz[y][x]) && !seen.contains(y * Pacman.w + x)) mazesOk = false;
      }
    }
    for (final (sx, sy) in Pacman.spawns) {
      if (!seen.contains(sy * Pacman.w + sx)) mazesOk = false;
    }
  }
  expect('pac-man: ${Pacman.mazeNames.length} laberintos, todo alcanzable', mazesOk && Pacman.mazeNames.length >= 5);
  // de a dos en el mismo laberinto
  Pacman duo() {
    final m = Pacman(seed: 9, ids: ['a', 'b'])..readyT = 0;
    for (final g in m.ghosts) {
      g
        ..state = 'house'
        ..wait = 999;
    }
    final a = m.byId('a')!, b = m.byId('b')!;
    a.a = Actor(5, 3, (1, 0));
    b.a = Actor(8, 3, (-1, 0));
    a.shieldT = b.shieldT = 0;
    return m;
  }

  var du = duo();
  for (var k = 0; k < 12; k++) {
    du.update(1 / 30);
  }
  expect('pac-man de a dos: al chocar rebotan', du.byId('a')!.a.dir == (-1, 0) && du.byId('b')!.a.dir == (1, 0) && du.byId('a')!.lives == 3);
  du = duo();
  du.byId('a')!.powerT = 4;
  for (var k = 0; k < 12; k++) {
    du.update(1 / 30);
  }
  expect('pac-man de a dos: con la pastilla te comés al otro', du.byId('b')!.lives == 2 && du.byId('a')!.score >= 500);
  expect('pac-man de a dos: foto con los dos', (du.snapshot()['P'] as List).length == 2);
  pm = Pacman(seed: 8);
  var guard = 0;
  while (!pm.over && guard++ < 30 * 600) {
    pm.update(1 / 30); // sin tocar nada: lo terminan agarrando
  }
  expect('pac-man: sin vidas termina (${guard ~/ 30} s)', pm.over && pm.lives == 0);
  expect('pac-man: foto para el otro', (pm.snapshot()['f'] as String).length == Pacman.w * Pacman.h);

  // ---------- ajedrez ----------
  int sq(String s) => (8 - int.parse(s[1])) * 8 + s.codeUnitAt(0) - 97;
  final ch = Chess(2);
  expect('ajedrez: 20 jugadas al empezar', ch.legal(0).length == 20);
  // mate del loco: f3 e5 g4 Dh4#
  for (final (f, t) in [('f2', 'f3'), ('e7', 'e5'), ('g2', 'g4'), ('d8', 'h4')]) {
    ch.play(ch.turn, sq(f), sq(t));
  }
  expect('ajedrez: mate del loco (gana negro)', ch.over && ch.winner == 1);
  final ca = Chess(2);
  for (final (f, t) in [('e2', 'e4'), ('e7', 'e5'), ('g1', 'f3'), ('b8', 'c6'), ('f1', 'c4'), ('g8', 'f6')]) {
    ca.play(ca.turn, sq(f), sq(t));
  }
  expect('ajedrez: enroque corto posible', ca.targets(sq('e1')).contains(sq('g1')));
  ca.play(0, sq('e1'), sq('g1'));
  expect('ajedrez: la torre salta al enrocar', Chess.typeOf(ca.board[sq('f1')]) == Chess.rook && ca.board[sq('h1')] == 0);
  final ep = Chess(2);
  for (final (f, t) in [('e2', 'e4'), ('a7', 'a6'), ('e4', 'e5'), ('d7', 'd5')]) {
    ep.play(ep.turn, sq(f), sq(t));
  }
  expect('ajedrez: captura al paso', ep.targets(sq('e5')).contains(sq('d6')));
  ep.play(0, sq('e5'), sq('d6'));
  expect('ajedrez: al paso se lleva el peón', ep.board[sq('d5')] == 0);
  final pr = Chess(2);
  pr.board.fillRange(0, 64, 0);
  pr.board[sq('e1')] = 16;
  pr.board[sq('e8')] = 26;
  pr.board[sq('a7')] = 11;
  pr.board[sq('h2')] = 21;
  expect('ajedrez: el peón llega y corona en caballo', pr.play(0, sq('a7'), sq('a8'), promo: Chess.knight) && Chess.typeOf(pr.board[sq('a8')]) == Chess.knight);
  final c4 = Chess(4);
  expect('ajedrez de 4: cada uno empieza con 20 jugadas', [for (var s = 0; s < 4; s++) c4.legal(s).length].every((n) => n == 20));
  expect('ajedrez de 4: 160 casillas en la cruz', c4.board.where((p) => p >= 0).length == 160);
  // partidas al azar y con la compu: nunca se rompe y termina con un ganador
  var finished = 0;
  for (var k = 0; k < 6; k++) {
    final g = Chess(k.isEven ? 4 : 2);
    final r = Random(k);
    for (var t = 0; t < 700 && !g.over; t++) {
      final ms = g.legal(g.turn);
      if (ms.isEmpty) break;
      final m = t % (g.players == 2 ? 7 : 2) == 0 ? g.bestMove(g.turn, r)! : ms[r.nextInt(ms.length)];
      if (!g.play(g.turn, m.$1, m.$2)) break;
    }
    if (g.over) finished++;
    final again = Chess.replay(g.players, g.history);
    expect('ajedrez: rearmar la partida desde las jugadas da lo mismo ($k)', again.board.join() == g.board.join() && again.turn == g.turn);
  }
  expect('ajedrez: varias partidas terminan ($finished de 6)', finished >= 2);
  final to4 = Chess(4);
  to4.play(0, 12 * 14 + 7, 10 * 14 + 7);
  to4.timeout(1);
  expect('ajedrez de 4: sin tiempo queda afuera y sigue el siguiente', !to4.alive[1] && to4.turn == 2 && Chess.replay(4, to4.history).turn == 2);
  final to2 = Chess(2);
  to2.timeout(0);
  expect('ajedrez: sin tiempo en el de 2 gana el otro', to2.over && to2.winner == 1);
  final easy = Chess(2);
  expect('ajedrez: la compu fácil y la difícil juegan', easy.bestMove(0, Random(1), level: 0) != null && easy.bestMove(0, Random(1), level: 2) != null);
  // modo ayuda: avisar si la dama queda donde la come el alfil
  final hg = Chess(2)
    ..play(0, 52, 36)
    ..play(1, 11, 27);
  expect('ajedrez: aviso de pieza en peligro (dama a g4 sí, a f3 no)', hg.newlyHanging(59, 38).contains(38) && hg.newlyHanging(59, 45).isEmpty);
  // tablas por repetición (caballos que van y vienen)
  final rp = Chess(2);
  for (var k = 0; k < 3; k++) {
    rp
      ..play(0, 62, 45)
      ..play(1, 6, 21)
      ..play(0, 45, 62)
      ..play(1, 21, 6);
  }
  expect('ajedrez: tablas por posición repetida tres veces', rp.over && rp.winner == -1 && rp.endReason.contains('repetida'));
  // de 4 sin personas: las partidas de la compu siempre terminan
  var ends4 = 0;
  for (var k = 0; k < 3; k++) {
    final cg = Chess(4);
    final rr = Random(300 + k);
    for (var ply = 0; ply < 3000 && !cg.over; ply++) {
      final m = cg.bestMove(cg.turn, rr, level: 0)!;
      cg.play(cg.turn, m.$1, m.$2);
    }
    if (cg.over) ends4++;
  }
  expect('ajedrez de 4: las partidas de la compu sola terminan ($ends4 de 3)', ends4 == 3);
  final en = Chess(4)..endNow('prueba');
  expect('ajedrez de 4: cerrar la partida cuando no quedan personas', en.over);
  // deshacer: volver a antes de mi última jugada (las de la compu también se van)
  final ud = Chess(4);
  final ur = Random(5);
  for (var k = 0; k < 9; k++) {
    final m = ud.bestMove(ud.turn, ur)!;
    ud.play(ud.turn, m.$1, m.$2);
  }
  final cut = ud.movers.lastIndexOf(0);
  final back2 = Chess.replay(4, ud.history.sublist(0, cut));
  expect('ajedrez: deshacer vuelve a mi turno (jugada $cut)', back2.turn == 0 && back2.history.length == cut && ud.movers.length == ud.history.length);
  // la compu difícil contra tres fáciles en el de 4 (medición; no corta la prueba)
  var hardWins = 0, hardAlive = 0;
  const games4 = 6;
  for (var k = 0; k < games4; k++) {
    final cg = Chess(4);
    final rr = Random(100 + k);
    final hard = k % 4;
    for (var ply = 0; ply < 700 && !cg.over; ply++) {
      final m = cg.bestMove(cg.turn, rr, level: cg.turn == hard ? 2 : 0)!;
      cg.play(cg.turn, m.$1, m.$2);
    }
    if (cg.winner == hard) hardWins++;
    if (cg.alive[hard]) hardAlive++;
  }
  expect('ajedrez de 4: difícil contra 3 fáciles · ganó $hardWins de $games4, siguió en pie en $hardAlive', hardAlive >= games4 ~/ 2);
  final pw = Chess(4);
  expect('ajedrez de 4: el peón rojo corona en el borde amarillo', pw.isPromotion(12 * 14 + 4, 0 * 14 + 4) && !pw.isPromotion(12 * 14 + 4, 5 * 14 + 4));

  // ---------- damas y cuatro en línea de 2 y de 4 ----------
  final d4 = Damas4(4);
  expect('damas de 4: 12 fichas cada uno', [for (var k = 0; k < 4; k++) d4.count(k)].every((n) => n == 12));
  expect('damas de 4: todos pueden mover al empezar', [for (var k = 0; k < 4; k++) d4.moves(k).length].every((n) => n > 0));
  final d2 = Damas4(2);
  expect('damas de 2: 12 fichas y 7 jugadas al empezar', d2.count(0) == 12 && d2.count(1) == 12 && d2.moves(0).length == 7);
  // comer es obligatorio y se sigue comiendo
  final dc = Damas4(2)..board = List.filled(64, 0);
  dc.board[6 * 8 + 1] = Damas4.p(0, Damas4.man);
  dc.board[5 * 8 + 2] = Damas4.p(1, Damas4.man);
  dc.board[3 * 8 + 4] = Damas4.p(1, Damas4.man);
  dc.board[0 * 8 + 1] = Damas4.p(1, Damas4.man);
  final dcm = dc.moves(0);
  expect('damas: comer es obligatorio', dcm.length == 1 && dcm.first.$3 == 5 * 8 + 2);
  dc.apply(0, [6 * 8 + 1, 4 * 8 + 3]);
  expect('damas: sigue comiendo con la misma ficha', dc.turn == 0 && dc.lock == 4 * 8 + 3);
  dc.apply(0, [4 * 8 + 3, 2 * 8 + 5]);
  expect('damas: después de comer dos, le toca al otro', dc.turn == 1 && dc.count(1) == 1);
  final dk = Damas4(4)..board = [for (final v in Damas4(4).board) v < 0 ? -1 : 0];
  dk.board[1 * 14 + 4] = Damas4.p(0, Damas4.man);
  dk.board[12 * 14 + 5] = Damas4.p(2, Damas4.man);
  dk.apply(0, [1 * 14 + 4, 0 * 14 + 5]);
  expect('damas de 4: la blanca corona en el borde de enfrente', Damas4.typeOf(dk.board[5]) == Damas4.king);
  // modo ayuda: avanzar al lado de una ficha rival que puede comerla
  final dh = Damas4(2)..board = List.filled(64, 0);
  dh.board[5 * 8 + 2] = Damas4.p(0, Damas4.man);
  dh.board[5 * 8 + 6] = Damas4.p(0, Damas4.man);
  dh.board[3 * 8 + 4] = Damas4.p(1, Damas4.man);
  expect('damas: aviso si la ficha queda para que la coman', dh.newlyHanging(5 * 8 + 6, 4 * 8 + 5).contains(4 * 8 + 5));
  expect('damas: sin aviso si queda a salvo', dh.newlyHanging(5 * 8 + 2, 4 * 8 + 1).isEmpty);
  var dEnded = 0, dSame = true;
  for (var k = 0; k < 6; k++) {
    final g = Damas4(k.isEven ? 4 : 2);
    final r = Random(40 + k);
    for (var ply = 0; ply < 900 && !g.over; ply++) {
      g.apply(g.turn, g.cpu(g.turn, r, level: k % 3)!);
    }
    if (g.over) dEnded++;
    final re = TurnGame.replay('dam4', g.players, g.history) as Damas4;
    if (re.board.join(',') != g.board.join(',') || re.winner != g.winner) dSame = false;
  }
  expect('damas: partidas de la compu terminan ($dEnded de 6) y se rearman igual', dEnded >= 5 && dSame);
  final l2 = Linea4(2);
  for (final c in [0, 0, 1, 1, 2, 2]) {
    l2.apply(l2.turn, [c]);
  }
  expect('cuatro en línea: la compu gana o tapa en la columna justa', l2.cpu(0, Random(1))!.first == 3 && l2.cpu(1, Random(1))!.first == 3);
  l2.apply(0, [3]);
  expect('cuatro en línea: cuatro de costado gana', l2.winner == 0 && l2.line.length == 4);
  // modo ayuda: tirar al lado deja que el otro complete
  final lh = Linea4(2);
  for (final c in [0, 6, 1, 6, 2]) {
    lh.apply(lh.turn, [c]);
  }
  expect('cuatro en línea: aviso si no tapás la ganadora del otro', lh.dangerAfter(1, 5).isNotEmpty && lh.dangerAfter(1, 3).isEmpty);
  final l4 = Linea4(4);
  expect('cuatro en línea de 4: tablero de 9×8', l4.cols == 9 && l4.rows == 8);
  var lEnded = 0;
  for (var k = 0; k < 6; k++) {
    final g = Linea4(k.isEven ? 4 : 2);
    final r = Random(70 + k);
    for (var ply = 0; ply < 200 && !g.over; ply++) {
      g.apply(g.turn, g.cpu(g.turn, r, level: k % 3)!);
    }
    if (g.over) lEnded++;
  }
  expect('cuatro en línea: partidas de la compu terminan ($lEnded de 6)', lEnded == 6);
  final lu = Linea4(4);
  final lr = Random(9);
  for (var k = 0; k < 7; k++) {
    lu.apply(lu.turn, lu.cpu(lu.turn, lr)!);
  }
  final cutL = lu.lastTurnStart(0);
  expect('cuatro en línea: deshacer vuelve a mi turno', TurnGame.replay('lin4', 4, lu.history.sublist(0, cutL)).turn == 0);

  // ---------- buscaminas ----------
  final mn = Mines.create(4, 99);
  mn.apply(0, [8 * 16 + 8]);
  expect('buscaminas: la primera casilla nunca es mina y abre algo', !mn.mine[8 * 16 + 8] && mn.score[0] > 0 && mn.mine.where((x) => x).length == 45);
  expect('buscaminas: los números cuentan bien las minas', [for (var i = 0; i < 256; i++) mn.adj[i] == mn.around(i).where((j) => mn.mine[j]).length].every((x) => x));
  var mEnded = 0, mSame = true, mScore = true;
  for (var k = 0; k < 6; k++) {
    final g = Mines.create(k % 3 + 2, 500 + k);
    final r = Random(k);
    for (var ply = 0; ply < 400 && !g.over; ply++) {
      g.apply(g.turn, g.cpu(g.turn, r, level: k % 3)!);
    }
    if (g.over) mEnded++;
    final re = Mines.replay(g.players, g.seed, 1, g.history);
    if (re.opened.join(',') != g.opened.join(',') || re.winner != g.winner) mSame = false;
    final safe = g.mine.where((x) => !x).length;
    if (g.score.fold(0, (a, b) => a + b) != safe - Mines.penalty * g.booms.length) mScore = false;
  }
  expect('buscaminas: partidas de la compu terminan ($mEnded de 6), se rearman igual y los puntos cierran', mEnded == 6 && mSame && mScore);
  // la compu difícil casi nunca pisa minas que se podían deducir
  var cWins = 0;
  for (var k = 0; k < 10; k++) {
    final g = Mines.create(1, 900 + k, level: 0);
    final r = Random(k);
    while (!g.over) {
      g.apply(0, g.cpu(0, r, level: 2)!);
    }
    if (g.winner == 0) cWins++;
  }
  expect('buscaminas clásico fácil: la compu difícil gana $cWins de 10 (medición)', cWins >= 3);
  final mc = Mines.create(1, 5, level: 0);
  mc.apply(0, [40]);
  final boom = [for (var i = 0; i < 81; i++) if (mc.mine[i]) i].first;
  mc.apply(0, [boom]);
  expect('buscaminas clásico: pisar una mina termina la partida', mc.over && mc.winner == -1);

  // ---------- solitario ----------
  final sk = Klondike(3);
  expect('solitario: 28 cartas en la mesa, 24 en el mazo, 7 boca arriba',
      sk.tab.fold<int>(0, (a, c) => a + c.length) == 28 && sk.stock.length == 24 && [for (var c = 0; c < 7; c++) sk.tab[c].length - sk.down[c]].every((x) => x == 1));
  final allCards = {...sk.stock, for (final c in sk.tab) ...c};
  expect('solitario: las 52 cartas, sin repetir', allCards.length == 52);
  var sWon = 0, sSame = true, sValid = true;
  for (var k = 0; k < 40; k++) {
    final g = Klondike(1000 + k);
    final r = Random(k);
    for (var ply = 0; ply < 2000; ply++) {
      final m = g.cpu(r, level: 2);
      if (m == null) break;
      if (!g.apply(m)) {
        sValid = false;
        break;
      }
    }
    if (g.won) sWon++;
    final re = Klondike.replay(g.seed, g.history);
    if (re.progress != g.progress) sSame = false;
    final cards = [...re.stock, ...re.discard, for (final c in re.tab) ...c, for (final f in re.found) ...f];
    if (cards.toSet().length != 52) sValid = false;
  }
  expect('solitario: la compu juega bien las reglas y gana $sWon de 40 (medición)', sValid && sSame);
  final sm = Klondike(7);
  expect('solitario: no se puede poner nada salvo un rey en una columna vacía', () {
    final t = Klondike(7);
    t.tab[0].clear();
    t.down[0] = 0;
    return t.canTab(12, 0) && !t.canTab(11, 0);
  }() && sm.valid([0]));

  // ---------- póker ----------
  int pc(String s) {
    // 'As', 'Kh', '10d', '2c' → carta
    final suit = 'shdc'.indexOf(s[s.length - 1]);
    final r = s.substring(0, s.length - 1);
    final n = r == 'A' ? 0 : (r == 'K' ? 12 : (r == 'Q' ? 11 : (r == 'J' ? 10 : int.parse(r) - 1)));
    return suit * 13 + n;
  }

  int sc(String h) => Poker.score([for (final x in h.split(' ')) pc(x)]);
  expect('póker: el orden de las manos', [
    sc('As Ks Qs Js 10s'), sc('9h 9d 9s 9c 2h'), sc('3h 3d 3s 7c 7h'), sc('2h 7h 9h Jh Kh'), sc('5c 6d 7h 8s 9c'),
    sc('Qc Qd Qs 2h 7c'), sc('Jc Jd 4s 4h Ac'), sc('10c 10d 3s 8h Kc'), sc('Ac Kd 9s 6h 3c'),
  ].fold<(bool, int)>((true, 1 << 62), (a, b) => (a.$1 && b < a.$2, b)).$1);
  expect('póker: la escalera más baja es A-2-3-4-5', sc('Ah 2d 3s 4c 5h') > sc('Kh Kd Qs 4c 5h') && sc('Ah 2d 3s 4c 5h') < sc('2h 3d 4s 5c 6h'));
  expect('póker: mejor de 7 cartas', Poker.handName(sc('Ah Kh 2c 7d Qh Jh 10h')) == 'Escalera real' && Poker.handName(sc('9c 9d 2s 2h 9h Kc 3d')) == 'Full');
  expect('póker: desempate por kicker', sc('Ac Ad Ks 7h 3c') > sc('Ah As Qs 7c 3d'));
  {
    // tradicional: si el rival no cambió ninguna carta, tiene juego hecho; si cambió tres, un par
    final g = Poker(Poker.draw, 2, 11);
    g.hole[0] = [pc('8h'), pc('8d'), pc('Ks'), pc('5c'), pc('2h')];
    g.changed[1] = 0;
    final vsServed = g.equity(0, Random(5), sims: 300);
    g.changed[1] = 3;
    final vsPair = g.equity(0, Random(5), sims: 300);
    expect('póker: la compu se acuerda de cuántas cambió el rival (vs servido ${vsServed.toStringAsFixed(2)}, vs par ${vsPair.toStringAsFixed(2)})', vsServed < .2 && vsPair > vsServed + .2);
  }
  var pEnded = 0, pChips = true, pSame = true;
  for (var k = 0; k < 8; k++) {
    final g = Poker(k % 2, 2 + k % 3, 700 + k);
    final r = Random(k);
    for (var ply = 0; ply < 6000 && !g.over; ply++) {
      if (g.handOver) {
        g.apply(0, [8]);
      } else {
        if (!g.apply(g.turn, g.cpu(g.turn, r, level: k % 3))) {
          g.apply(g.turn, [1]);
        }
      }
      final total = g.chips.fold(0, (a, b) => a + b) + (g.handOver ? 0 : g.pot);
      if (total != 1000 * g.players) pChips = false;
    }
    if (g.over) pEnded++;
    final re = Poker.replay(g.variant, g.players, g.seed, g.history);
    if (re.chips.join(',') != g.chips.join(',') || re.winner != g.winner) pSame = false;
  }
  expect('póker: las fichas nunca aparecen ni desaparecen', pChips);
  expect('póker: partidas de la compu terminan ($pEnded de 8) y se rearman igual', pEnded >= 6 && pSame);

  // ---------- escoba ----------
  var eEnded = 0, eSame = true, eCards = true, eValid = true;
  for (var k = 0; k < 8; k++) {
    final g = Escoba(2 + k % 3, 60 + k, target: 15);
    final r = Random(k);
    for (var ply = 0; ply < 3000 && !g.over; ply++) {
      if (g.roundOver) {
        g.apply(0, [-1]);
        continue;
      }
      final m = g.cpu(g.turn, r, level: k % 3);
      if (m[1] != 0) {
        final sum = Escoba.value(m[0]) + [for (var b = 0; b < g.table.length; b++) if (m[1] & (1 << b) != 0) Escoba.value(g.table[b])].fold(0, (a, b) => a + b);
        if (sum != 15) eValid = false;
      }
      if (!g.apply(g.turn, m)) eValid = false;
      if (g.roundOver && g.taken.fold<int>(0, (a, t) => a + t.length) != 40) eCards = false;
    }
    if (g.over) eEnded++;
    final re = Escoba.replay(g.players, g.seed, g.target, g.history);
    if (re.scores.join(',') != g.scores.join(',')) eSame = false;
  }
  expect('escoba: la compu solo levanta sumas de 15 y las 40 cartas se reparten al final de cada mano', eValid && eCards);
  expect('escoba: partidas terminan ($eEnded de 8) y se rearman igual', eEnded == 8 && eSame);

  // ---------- truco ----------
  int tc(int n, int suit) => suit * 12 + n - 1; // 0 espadas, 1 bastos, 2 oros, 3 copas
  expect('truco: el orden de las cartas',
      Truco.power(tc(1, 0)) > Truco.power(tc(1, 1)) && Truco.power(tc(1, 1)) > Truco.power(tc(7, 0)) && Truco.power(tc(7, 0)) > Truco.power(tc(7, 2)) &&
          Truco.power(tc(7, 2)) > Truco.power(tc(3, 3)) && Truco.power(tc(3, 3)) > Truco.power(tc(2, 1)) && Truco.power(tc(2, 1)) > Truco.power(tc(1, 3)) &&
          Truco.power(tc(1, 3)) > Truco.power(tc(12, 0)) && Truco.power(tc(10, 2)) > Truco.power(tc(7, 3)) && Truco.power(tc(7, 3)) > Truco.power(tc(6, 0)) &&
          Truco.power(tc(5, 1)) > Truco.power(tc(4, 0)) && Truco.power(tc(1, 2)) == Truco.power(tc(1, 3)));
  expect('truco: envido (33 con 7 y 6 del mismo palo; figuras valen 0)',
      Truco.envidoOf([tc(7, 2), tc(6, 2), tc(1, 0)]) == 33 && Truco.envidoOf([tc(12, 1), tc(11, 1), tc(4, 0)]) == 20 && Truco.envidoOf([tc(7, 0), tc(5, 1), tc(12, 2)]) == 7);
  var trEnded = 0, trSame = true, trMono = true;
  for (var k = 0; k < 12; k++) {
    final g = Truco(k.isEven ? 2 : 4, 900 + k, target: k % 3 == 0 ? 15 : 30, flor: k % 4 == 1);
    final r = Random(k);
    var last = [0, 0];
    for (var ply = 0; ply < 8000 && !g.over; ply++) {
      if (g.handOver) {
        g.apply(0, [-1]);
        continue;
      }
      final a = g.actor;
      if (!g.apply(a, g.cpu(a, r, level: k % 3))) {
        // si la compu pidió algo que no vale, que tire una carta o responda
        if (!g.apply(a, g.pending != 0 ? [2] : [0, g.hands[a].first])) break;
      }
      if (g.score[0] < last[0] || g.score[1] < last[1]) trMono = false;
      last = List.of(g.score);
    }
    if (g.over) trEnded++;
    final re = Truco.replay(g.players, g.seed, g.target, g.flor, g.history);
    if (re.score.join(',') != g.score.join(',') || re.winner != g.winner) trSame = false;
  }
  expect('truco: partidas de la compu terminan ($trEnded de 12), los puntos solo suben y se rearman igual', trEnded == 12 && trMono && trSame);
  // mano decidida: gana la primera y tira el as de espadas en la segunda -> termina ahí
  {
    final d = Truco(2, 77);
    final m = d.mano, o = 1 - d.mano;
    d.hands[m] = [tc(1, 1), tc(1, 0), tc(4, 2)];
    d.hands[o] = [tc(4, 0), tc(5, 3), tc(6, 1)];
    final s0 = d.score[d.team(m)];
    d.apply(m, [0, tc(1, 1)]);
    d.apply(o, [0, tc(4, 0)]);
    d.apply(m, [0, tc(1, 0)]);
    expect('truco: si la mano ya está decidida, termina sin tirar las cartas que quedan', d.handOver && d.score[d.team(m)] == s0 + 1 && d.hands[o].length == 2);
    // con el ancho de bastos (sin que haya salido el de espadas) NO termina: el otro podría tenerlo
    final e = Truco(2, 79);
    final m2 = e.mano, o2 = 1 - e.mano;
    e.hands[m2] = [tc(3, 2), tc(1, 1), tc(4, 2)];
    e.hands[o2] = [tc(4, 0), tc(5, 3), tc(6, 1)];
    e.apply(m2, [0, tc(3, 2)]);
    e.apply(o2, [0, tc(4, 0)]);
    e.apply(m2, [0, tc(1, 1)]);
    expect('truco: con el ancho de bastos la mano sigue (se puede mentir con un truco)', !e.handOver && e.turn == o2);
  }
  // perdido por perdido: si el no quiero le da la partida al otro, la compu quiere
  {
    final p = Truco(2, 78, target: 15);
    final caller = p.turn;
    p.score[p.team(caller)] = 14;
    p.apply(caller, [1, Truco.truco]);
    var allQuiero = true;
    for (var k = 0; k < 20; k++) {
      final mv = p.cpu(p.responder, Random(k), level: k % 3);
      if (mv[0] == 3) allQuiero = false;
    }
    expect('truco: con el último punto en juego la compu no dice no quiero', allQuiero);
  }
  // no quiero al truco: 1 punto para quien cantó
  final tq = Truco(2, 5);
  final who = tq.turn;
  tq.apply(who, [1, Truco.truco]);
  final tqBefore = tq.score[who % 2];
  tq.apply(tq.responder, [3]);
  expect('truco: no querido vale 1', tq.handOver && tq.score[who % 2] == tqBefore + 1);

  // memoria: lo que se cantó y lo que salió
  {
    int cc(int n, int suit) => suit * 12 + n - 1;
    final g = Truco(2, 3);
    // J2 cantó 33 y tiró el 6 de copas: casi seguro le queda el 7 de copas
    g.mano = 1;
    g.hands = [
      [cc(1, 0), cc(4, 2), cc(12, 3)],
      [cc(7, 1), cc(10, 2)]
    ];
    g.played = [[], [cc(6, 1)]];
    g.envValues = [Truco.envidoOf([cc(1, 0), cc(4, 2), cc(12, 3)]), 33];
    g.envWinner = 1;
    final guesses = g.guessHands(0, Random(1), 60);
    expect('truco: si cantó 33 y tiró el 6 de copas, la compu cuenta con que tiene el 7 de copas',
        guesses.where((d) => d[1].contains(cc(7, 1))).length >= 48 &&
            guesses.every((d) => Truco.envidoOf([...d[1], cc(6, 1)]) == 33 && !d[1].any((c) => g.hands[0].contains(c))));
    // cartas que ya salieron no las tiene nadie
    final g2 = Truco(2, 4);
    final out = g2.played.expand((x) => x).toSet();
    expect('truco: lo imaginado nunca incluye cartas ya jugadas ni las propias',
        g2.guessHands(0, Random(2), 40).every((d) => !d[1].any((c) => out.contains(c) || g2.hands[0].contains(c)) && d[1].length == g2.hands[1].length));
    // con las dos mejores cartas del mazo, la chance de ganar es alta
    final g3 = Truco(2, 5);
    g3.hands[g3.turn] = [cc(1, 0), cc(1, 1), cc(7, 0)];
    final rest = [for (var i = 0; i < 48; i++) if (esNumber(i) != 8 && esNumber(i) != 9 && !g3.hands[g3.turn].contains(i)) i];
    g3.hands[1 - g3.turn] = rest.where((c) => Truco.power(c) < 6).take(3).toList();
    final hi = g3.winChance(g3.turn, Random(3), samples: 100);
    g3.hands[g3.turn] = [cc(4, 2), cc(5, 3), cc(6, 2)];
    final lo = g3.winChance(g3.turn, Random(3), samples: 100);
    expect('truco: calcula chances (ancho de espadas+bastos ${hi.toStringAsFixed(2)} vs cartas bajas ${lo.toStringAsFixed(2)})', hi > .9 && lo < .4);
    // el envido: con 33 a la vista de un 7 de copas jugado por el rival, menos confianza
    final g4 = Truco(2, 6);
    final e1 = g4.envChance(0, 27, Random(4), samples: 200);
    expect('truco: chance de ganar el envido con 27 es razonable (${e1.toStringAsFixed(2)})', e1 > .45 && e1 < .95);
  }

  // leer al rival: quien canta truco sin nada queda marcado como mentiroso
  {
    int cc(int n, int suit) => suit * 12 + n - 1;
    final g = Truco(2, 7);
    final a = g.turn, b = 1 - a;
    g.hands[a] = [cc(4, 1), cc(5, 1), cc(6, 2)];
    g.hands[b] = [cc(12, 1), cc(11, 1), cc(10, 2)];
    g.envValues = [for (var s = 0; s < 2; s++) Truco.envidoOf(g.hands[s])];
    final before = g.lieRate(a);
    g.apply(a, [1, Truco.truco]);
    g.apply(b, [2]);
    for (var k = 0; k < 8 && !g.handOver; k++) {
      g.apply(g.turn, [0, g.hands[g.turn].first]);
    }
    expect('truco: la compu se acuerda de quien cantó truco sin nada (${before.toStringAsFixed(2)} → ${g.lieRate(a).toStringAsFixed(2)})',
        g.handOver && g.trucoLies[a] == 1 && g.lieRate(a) > before && g.faced[b] == 1 && g.folds[b] == 0);
    // lo que se recuerda de partidas anteriores también cuenta
    final pr = Truco(2, 8);
    final r0 = pr.lieRate(0);
    pr.prior[0] = [10, 8, 0, 0, 0, 0];
    expect('truco: recuerda al mentiroso de otras partidas (${r0.toStringAsFixed(2)} → ${pr.lieRate(0).toStringAsFixed(2)})', pr.lieRate(0) > .6 && pr.judged(0) == 10);
    // estilo: la mentirosa canta truco con cartas malas mucho más que la prudente
    int calls(int style) {
      var n = 0;
      for (var k = 0; k < 300; k++) {
        final t = Truco(2, 9);
        final s = t.turn;
        t.hands[s] = [cc(4, 1), cc(5, 3), cc(6, 2)];
        t.hands[1 - s] = [cc(12, 1), cc(11, 1), cc(10, 2)];
        t.envValues = [for (var x = 0; x < 2; x++) Truco.envidoOf(t.hands[x])];
        final m = t.cpu(s, Random(k), level: 1, style: style);
        if (m[0] == 1 && m[1] == Truco.truco) n++;
      }
      return n;
    }

    final shy = calls(0), liar = calls(2);
    expect('truco: la compu mentirosa canta más truco con cartas malas que la prudente ($liar vs $shy de 300)', liar > shy + 15);
  }

  // memoria del estilo en escoba, conga y póker
  {
    // escoba: si tira una carta con la que podía levantar y no levanta, se le anota
    final e = Escoba(2, 21);
    var found = false;
    for (var k = 0; k < 60 && !found && !e.over; k++) {
      final s = e.turn;
      final cs = e.hands[s].where((x) => e.captures(x).isNotEmpty).toList();
      final c = cs.isEmpty ? null : cs.first;
      if (c != null) {
        e.apply(s, [c, 0]);
        found = true;
        expect('escoba: se acuerda de las jugadas que se le pasan a cada uno (${e.misses[s]} de ${e.chances[s]})', e.misses[s] == 1 && e.chances[s] == 1 && e.missRate(s) > .12);
      } else {
        e.apply(s, e.cpu(s, Random(k)));
      }
    }
    final c = Conga(2, 4);
    c.prior[1] = [5, 20];
    c.turnsRound[1] = 3;
    expect('conga: recuerda al que corta rápido (${c.cutSpeed(1).toStringAsFixed(1)} turnos) y se apura', c.cutSpeed(1) < 6 && c.urgency(0) > 0);
    final p = Poker(Poker.holdem, 2, 3);
    final b0 = p.bluffRate(1);
    p.prior[1] = [10, 7, 10, 1];
    expect('póker: recuerda al farolero (${b0.toStringAsFixed(2)} → ${p.bluffRate(1).toStringAsFixed(2)}) y al que no se retira (${p.foldRate(1).toStringAsFixed(2)})', p.bluffRate(1) > .55 && p.foldRate(1) < .2);
  }

  // envido: la primera vez que me toca decidir en la mano (tirar o responder un truco), se puede cantar
  {
    var checked = 0, bad = 0;
    final why = <String>[];
    for (var k = 0; k < 30; k++) {
      final g = Truco(2, 900 + k, target: 15);
      final r = Random(k);
      final seen = <int>{};
      for (var ply = 0; ply < 3000 && !g.over; ply++) {
        if (g.handOver) {
          g.apply(0, [-1]);
          continue;
        }
        final a = g.actor;
        if (a == 0 && !seen.contains(g.handNo) && g.envCalls.isEmpty && (g.pending == 0 || g.pending == Truco.truco)) {
          seen.add(g.handNo);
          checked++;
          if (g.envidoOptions(0).isEmpty) {
            bad++;
            if (why.length < 3) why.add('mano ${g.handNo}: envDone=${g.envDone} bazas=${g.trickWinner} jugadas=${g.played[0].length} nivel=${g.trucoLevel} pend=${g.pending} turno=${g.turn} mano=${g.mano}');
          }
        }
        final m = g.cpu(a, r, level: 1);
        if (!g.apply(a, m)) g.apply(a, [0, g.hands[a].isNotEmpty ? g.hands[a].first : 0]);
      }
    }
    expect('truco: siempre se puede cantar envido la primera vez que te toca (o al responder el truco) ($checked casos, $bad mal) ${why.join(' | ')}', bad == 0 && checked > 50);
  }

  // flor: se canta en el turno; flor contra flor: achico, contraflor y contraflor al resto
  {
    int seedBoth = -1, seedOne = -1;
    for (var sd = 1; sd < 40000 && (seedBoth < 0 || seedOne < 0); sd++) {
      final g = Truco(2, sd, target: 30, flor: true);
      final f0 = g.hasFlorNow(0), f1 = g.hasFlorNow(1);
      if (f0 && f1 && seedBoth < 0) seedBoth = sd;
      if (f0 != f1 && seedOne < 0) seedOne = sd;
    }
    expect('truco: se encontraron repartos con flor', seedBoth > 0 && seedOne > 0);
    if (seedBoth > 0 && seedOne > 0) {
      // una sola flor: no se canta sola; en su turno la canta y suma 3; no hay envido
      final o = Truco(2, seedOne, target: 30, flor: true);
      final holder = o.hasFlorNow(0) ? 0 : 1;
      final before = o.score[o.team(holder)];
      final noEnv = o.envidoOptions(holder).isEmpty;
      if (o.turn != holder) o.apply(o.turn, [1, Truco.envido]); // el otro canta envido: la flor lo tapa
      final could = o.canFlor(holder);
      o.apply(holder, [7]);
      expect('truco: la flor se canta en el turno (también tapando un envido) y suma 3', noEnv && could && o.score[o.team(holder)] == before + 3 && o.pending == 0 && o.envCalls.isEmpty && !o.canFlor(holder));
      // si tira sin cantarla, la pierde
      final l = Truco(2, seedOne, target: 30, flor: true);
      final h2 = l.hasFlorNow(0) ? 0 : 1;
      if (l.turn != h2) l.apply(l.turn, [0, l.hands[l.turn].first]);
      l.apply(h2, [0, l.hands[h2].first]);
      expect('truco: si tira sin cantar la flor, la pierde', l.florLost.contains(h2) && l.florPts.every((x) => x == 0));

      // pelea de envido: el mano tira, el otro canta, y el mano puede subir aunque ya tiró
      for (var sd = 1; sd < 400; sd++) {
        final e = Truco(2, sd, target: 15, flor: false);
        final mano = e.turn;
        if (!e.apply(mano, [0, e.hands[mano].first])) continue;
        final otro = e.turn;
        if (!e.apply(otro, [1, Truco.envido])) continue;
        final o1 = e.envidoOptions(mano);
        expect('truco: me cantan envido después de tirar y puedo subir (envido, real, falta)',
            o1.contains(Truco.envido) && o1.contains(Truco.realEnvido) && o1.contains(Truco.faltaEnvido));
        e.apply(mano, [1, Truco.realEnvido]);
        final o2 = e.envidoOptions(otro);
        expect('truco: después del real envido solo se sube a falta envido (no se vuelve a envido)', o2.length == 1 && o2.first == Truco.faltaEnvido);
        e.apply(otro, [1, Truco.faltaEnvido]);
        expect('truco: después de la falta envido no se sube más', e.envidoOptions(mano).isEmpty);
        e.apply(mano, [2]);
        expect('truco: falta envido querida a 15 desde 0: gana la partida y la mano no sigue',
            e.over && e.handOver && !e.canPlay(0) && !e.canPlay(1) && !e.apply(e.turn, [-1]));
        break;
      }

      Truco duel() {
        final g = Truco(2, seedBoth, target: 30, flor: true);
        g.apply(g.turn, [7]);
        return g;
      }

      final a = duel();
      final first = a.florFirst, resp = a.florResponder;
      final noPlay = a.florPending == 1 && !a.canPlay(a.turn) && a.actor == resp && a.trucoOption(a.turn) == 0;
      a.apply(resp, [6, Truco.florAchico]);
      expect('truco: flor contra flor sin contraflor: 3 para cada uno', noPlay && a.score[a.team(first)] == 3 && a.score[a.team(resp)] == 3 && a.florPending == 0 && a.canPlay(a.turn) && !a.canFlor(resp));
      final n4 = duel();
      final contraT = n4.team(n4.florResponder);
      n4.apply(n4.florResponder, [6, Truco.florContra]);
      n4.apply(n4.florFirst, [6, Truco.florNoQuiero]);
      expect('truco: contraflor no querida: 4 para quien la cantó', n4.score[contraT] == 4 && n4.score[1 - contraT] == 0);
      final rs = duel();
      rs.score[0] = 12;
      rs.score[1] = 20;
      rs.apply(rs.florResponder, [6, Truco.florResto]);
      final beforeR = [...rs.score];
      rs.apply(rs.actor, [6, Truco.florQuiero]);
      final wT = rs.score[0] != beforeR[0] ? 0 : 1;
      expect('truco: contraflor al resto querida: lo que le falta al que pierde para ganar', rs.score[wT] - beforeR[wT] == 30 - beforeR[1 - wT]);
      final b = duel();
      b.apply(b.florResponder, [6, Truco.florContra]);
      final askFirst = b.actor == b.florFirst && b.florOptions(b.florFirst).contains(Truco.florQuiero);
      b.apply(b.florFirst, [6, Truco.florQuiero]);
      expect('truco: contraflor querida: la flor más alta se lleva 6', askFirst && (b.score[0] == 6 || b.score[1] == 6) && b.florPending == 0);
      final c = duel();
      final contraTeam = c.team(c.florResponder);
      c.apply(c.florResponder, [6, Truco.florContra]);
      c.apply(c.florFirst, [6, Truco.florResto]);
      c.apply(c.actor, [6, Truco.florNoQuiero]);
      expect('truco: contraflor al resto no querida: 6 para quien la cantó', c.score[1 - contraTeam] == 6 && c.florPending == 0);
      final re = Truco.replay(2, c.seed, 30, true, c.history);
      expect('truco: el duelo de flor se rearma igual', re.score.join(',') == c.score.join(','));
      final d = Truco(2, seedBoth, target: 30, flor: true);
      for (var k = 0; k < 6 && (d.florPending != 0 || d.florSung.isEmpty); k++) {
        d.apply(d.actor, d.cpu(d.actor, Random(k), level: 2));
      }
      expect('truco: la compu canta su flor y sabe responder la contraflor', d.florPending == 0 && d.score.any((x) => x >= 4));
    }
    // personajes: la mentirosa canta truco con cartas malas mucho más que el abuelo
    int cc(int n, int suit) => suit * 12 + n - 1;
    int calls(Persona p) {
      var n = 0;
      for (var k = 0; k < 300; k++) {
        final t = Truco(2, 9);
        final s0 = t.turn;
        t.hands[s0] = [cc(4, 1), cc(5, 3), cc(6, 2)];
        t.hands[1 - s0] = [cc(12, 1), cc(11, 1), cc(10, 2)];
        t.envValues = [for (var x = 0; x < 2; x++) Truco.envidoOf(t.hands[x])];
        final m = t.cpu(s0, Random(k), level: 1, persona: p);
        if (m[0] == 1 && m[1] == Truco.truco) n++;
      }
      return n;
    }

    final tana = calls(Persona.all[1]), tito = calls(Persona.all[7]);
    expect('personajes: ${Persona.all[1].name} miente mucho más que ${Persona.all[7].name} ($tana vs $tito de 300)', tana > tito + 30);
    final names = {for (var s = 1; s < 4; s++) Persona.forSeat(77, s, [false, true, true, true]).name};
    expect('personajes: cada compu de la mesa es alguien distinto ($names)', names.length == 3);
  }

  // a prueba de jugadas rotas: lo que llega de otro equipo puede venir mal y nunca debe colgar el juego
  {
    final errors = <String>[];
    void fuzz(String name, dynamic Function(int k) make, List<int> Function(dynamic g, int seat, Random r)? cpu, {int Function(dynamic g)? actor}) {
      for (var k = 0; k < 25; k++) {
        final g = make(k);
        final r = Random(k * 7 + 1);
        for (var step = 0; step < 1500; step++) {
          try {
            if (g.over == true) break;
          } catch (_) {}
          final players = g.players as int;
          final seat = r.nextInt(players + 1) - (r.nextInt(8) == 0 ? 1 : 0);
          final garbage = [for (var i = 0; i < r.nextInt(5); i++) r.nextInt(70) - 4];
          try {
            g.apply(seat, garbage);
          } catch (e, st) {
            if (errors.length < 6) errors.add('$name con jugada rota $garbage de $seat: $e ${st.toString().split('\n').firstWhere((l) => l.contains('lib/'), orElse: () => '')}');
            break;
          }
          if (cpu != null && r.nextBool()) {
            try {
              final a = actor != null ? actor(g) : g.actor as int;
              if (a >= 0) g.apply(a, cpu(g, a, r));
              else g.apply(0, [-1]);
            } catch (e, st) {
              if (errors.length < 6) errors.add('$name jugando la compu: $e ${st.toString().split('\n').where((l) => l.contains('wifidrop/')).take(3).join(' < ')}');
              break;
            }
          }
        }
      }
    }

    fuzz('truco', (k) => Truco([2, 4, 6][k % 3], k, target: 15, flor: k.isOdd), (g, a, r) => (g as Truco).cpu(a, r, level: 2));
    fuzz('escoba', (k) => Escoba([2, 3, 4][k % 3], k), (g, a, r) => (g as Escoba).cpu(a, r, level: 2), actor: (g) => (g as Escoba).turn);
    fuzz('conga', (k) => Conga([2, 3, 4][k % 3], k, deck40: k.isOdd), (g, a, r) => (g as Conga).cpu(a, r, level: 2));
    fuzz('doble', (k) => Doble([2, 3, 4][k % 3], k), (g, a, r) => (g as Doble).cpu(a, r, level: 2));
    fuzz('poker', (k) => Poker(k.isOdd ? Poker.draw : Poker.holdem, [2, 3, 5][k % 3], k), (g, a, r) => (g as Poker).cpu(a, r, level: 2), actor: (g) => (g as Poker).turn);
    fuzz('generala', (k) => Generala([1, 2, 4][k % 3]), null);
    fuzz('tactica', (k) => Tactica([2, 3, 4][k % 3], k), (g, a, r) => (g as Tactica).cpu(a, r, level: 1));
    fuzz('ajedrez', (k) => _ChessFuzz(Chess(k.isOdd ? 4 : 2)), null);
    fuzz('damas', (k) => Damas4([2, 4][k % 2]), null);
    fuzz('4 en línea', (k) => Linea4([2, 3, 4][k % 3]), null);
    expect('jugadas rotas: ningún juego se cae (${errors.isEmpty ? 'ok' : errors.join(' || ')})', errors.isEmpty);
  }

  // ---------- conga ----------
  {
    int cc(int n, int suit) => suit * 12 + n - 1;
    final cg = Conga(2, 1);
    // 1-2-3 de oros, tres 5, y un 7 suelto
    final h1 = [cc(1, 2), cc(2, 2), cc(3, 2), cc(5, 0), cc(5, 1), cc(5, 3), cc(7, 0)];
    final b1 = cg.best(h1);
    expect('conga: junta escalera y trío, deja el 7 suelto', b1.melds.length == 2 && b1.loose.length == 1 && b1.points == 7);
    expect('conga: con una suelta de 7 no se corta (límite 5)', !cg.canCutWith(h1));
    final h2 = [cc(1, 2), cc(2, 2), cc(3, 2), cc(5, 0), cc(5, 1), cc(5, 3), cc(4, 1)];
    expect('conga: con un 4 suelto sí se corta', cg.canCutWith(h2));
    // escalera con comodín: 4, comodín, 6 de copas
    final b3 = cg.best([cc(4, 3), Conga.joker1, cc(6, 3), cc(12, 0), cc(12, 1), cc(12, 2), cc(12, 3)]);
    expect('conga: el comodín completa la escalera y el cuarteto de reyes', b3.loose.isEmpty);
    expect('conga: siete seguidas del mismo palo es CONGA', cg.isConga([for (var n = 3; n <= 9; n++) cc(n, 1)]));
    cg.picks[1] = [cc(5, 1)];
    expect('conga: se acuerda de lo que levantó el otro y no le tira lo que le sirve', cg.danger(cc(5, 0), 1) == 1 && cg.danger(cc(9, 0), 1) == 0);
    final c40 = Conga(2, 1, deck40: true);
    expect('conga: en la de 40, el 7 sigue con la sota', c40.best([cc(6, 0), cc(7, 0), cc(10, 0)]).loose.isEmpty);
    expect('conga: el rey no sigue con el as', cg.best([cc(11, 0), cc(12, 0), cc(1, 0)]).loose.length == 3);
    var cEnded = 0, cSame = true, cCards = true;
    for (var k = 0; k < 8; k++) {
      final g = Conga(2 + k % 3, 700 + k, target: k.isEven ? 50 : 100, deck40: k % 4 == 3, cutLimit: 3 + k % 3);
      final r = Random(k);
      for (var ply = 0; ply < 20000 && !g.over; ply++) {
        final s = g.roundOver ? 0 : g.turn;
        if (!g.apply(s, g.cpu(s, r, level: k % 3))) break;
        if (!g.roundOver) {
          final total = g.hands.fold<int>(0, (a, h) => a + h.length) + g.pile.length + g.deckLeft;
          if (total != g.deckSize) cCards = false;
        }
      }
      if (g.over) cEnded++;
      final re = Conga.replay(g.players, g.seed, g.target, g.deck40, g.cutLimit, g.history);
      if (re.scores.join(',') != g.scores.join(',') || re.winner != g.winner) cSame = false;
    }
    expect('conga: partidas de la compu terminan ($cEnded de 8), no se pierden cartas y se rearman igual', cEnded == 8 && cSame && cCards);
  }

  // ---------- doble cara ----------
  {
    final d = Doble(2, 3);
    final lc = List.filled(54, 0), dc = List.filled(54, 0);
    for (var i = 0; i < 112; i++) {
      lc[d.light[i]]++;
      dc[d.dark[i]]++;
    }
    expect('doble: 112 cartas, 2 de cada una por color y 4 de cada comodín en los dos lados',
        lc.sublist(0, 52).every((x) => x == 2) && lc[52] == 4 && lc[53] == 4 && dc.sublist(0, 52).every((x) => x == 2) && dc[52] == 4 && dc[53] == 4);
    expect('doble: se empieza del lado claro con un número', !d.darkSide && Doble.kindOf(d.topFace) <= 8 && d.hands.every((h) => h.length == 7));
    {
      // memoria: si el siguiente robó con un color, la compu elige ese color con el comodín
      final m = Doble(2, 3);
      m.lacks[1].add(2);
      final only = m.hands[0].first;
      m.hands[0] = [only];
      expect('doble: con el comodín elige el color con el que el otro tuvo que robar',
          Doble.colorOf(m.face(only)) == 2 || Doble.colorOf(m.face(only)) < 0 ? m.smartColor(0, -1, 2) == 2 : m.smartColor(0, -1, 2) == 2 && m.smartColor(0, -1, 0) == Doble.colorOf(m.face(only)));
    }
    var dEnded = 0, dSame = true, dCards = true, dFlipped = 0, dRules = true;
    for (var k = 0; k < 12; k++) {
      final g = Doble(2 + k % 3, 500 + k, target: k % 4 == 0 ? 250 : 0);
      final r = Random(k);
      for (var ply = 0; ply < 30000 && !g.over; ply++) {
        final s = g.roundOver ? 0 : g.turn;
        final mv = g.cpu(s, r, level: k % 3);
        // nunca tirar algo que no pega con el color ni con el número
        if (mv[0] == 0 && !g.roundOver) {
          final f = g.face(mv[1]), t = g.topFace;
          if (!(Doble.isWild(f) || Doble.colorOf(f) == g.color || (!Doble.isWild(t) && Doble.kindOf(f) == Doble.kindOf(t)))) dRules = false;
        }
        if (!g.apply(s, mv)) break;
        if (!g.roundOver) {
          final total = g.hands.fold<int>(0, (a, h) => a + h.length) + g.pile.length + g.deckLeft;
          if (total != 112) dCards = false;
        }
      }
      if (g.over) dEnded++;
      if (g.flips > 0) dFlipped++;
      final re = Doble.replay(g.players, g.seed, g.target, g.history);
      if (re.scores.join(',') != g.scores.join(',') || re.winner != g.winner || re.flips != g.flips) dSame = false;
    }
    expect('doble: partidas terminan ($dEnded de 12), se volteó en $dFlipped, no se pierden cartas, se respetan las reglas y se rearman igual',
        dEnded == 12 && dCards && dSame && dRules && dFlipped > 0);
    // +5 del lado oscuro: el siguiente roba 5 y pierde el turno
    final e = Doble(3, 9);
    e.darkSide = true;
    final c5 = e.hands[e.turn].first;
    e.dark[c5] = 9; // +5 rosa
    e.color = 0;
    final who = e.turn, nx = (who + 1) % 3, before5 = e.hands[nx].length;
    e.apply(who, [0, c5, 0]);
    expect('doble: +5 hace robar 5 y saltea', e.hands[nx].length == before5 + 5 && e.turn == (who + 2) % 3);
  }

  // ---------- dados (física) ----------
  {
    bool inside(DiceWorld w) => w.dice.every((d) =>
        d.p.finite && d.p.x > -2 && d.p.x < w.width + 2 && d.p.y > -2 && d.p.y < w.height + 2 && d.p.z > w.half * .6 && d.p.z < w.depth + 2);
    double settle(DiceWorld w, {double limit = 12}) {
      var t = 0.0;
      while (t < limit && !w.allAsleep) {
        w.step(1 / 60);
        t += 1 / 60;
      }
      return t;
    }

    var ok = 0, flat = true, ins = true, worst = 0.0;
    for (var k = 0; k < 12; k++) {
      final w = DiceWorld(width: 400, height: 760, size: 64);
      final r = Random(k);
      w.place(5, r);
      w.toss(r, power: 1 + k % 3 * .5);
      final t = settle(w);
      worst = max(worst, t);
      if (w.allAsleep) ok++;
      if (!inside(w)) ins = false;
      for (final d in w.dice) {
        if (w.flatness(d) < .96) flat = false;
      }
    }
    expect('dados: después de tirar se quedan quietos (12 de 12: $ok, el más lento ${worst.toStringAsFixed(1)} s), derechos y adentro de la caja', ok == 12 && flat && ins);
    // sacudir en los tres ejes y después dejarlo quieto en la mesa
    var shakeOk = true;
    for (var k = 0; k < 6; k++) {
      final w = DiceWorld(width: 400, height: 760, size: 64);
      final r = Random(50 + k);
      w.place(5, r);
      for (var t = 0.0; t < 1.6; t += 1 / 60) {
        final f = 7 + k;
        w.setSensor(18 * sin(t * f), 14 * cos(t * f * 1.3), 9.81 + 16 * sin(t * f * .8), gain: 1.6);
        w.step(1 / 60);
        if (!inside(w)) shakeOk = false;
      }
      w.setSensor(0, 0, 9.81);
      settle(w);
      if (!w.allAsleep || !inside(w)) shakeOk = false;
    }
    expect('dados: sacudiendo en los tres ejes no se escapan y al dejarlo quieto se detienen', shakeOk);
    // que salgan todas las caras más o menos parejo
    final cnt = List.filled(7, 0);
    for (var k = 0; k < 360; k++) {
      final w = DiceWorld(width: 360, height: 640, size: 64);
      final r = Random(1000 + k);
      w.place(1, r);
      w.toss(r);
      settle(w, limit: 10);
      cnt[w.topFace(w.dice.first)]++;
    }
    expect('dados: caras parejas en 360 tiros ${cnt.sublist(1)}', cnt.sublist(1).every((c) => c >= 30 && c <= 95));
  }

  // ---------- generala ----------
  {
    final g = Generala(2);
    int sc(List<int> d, int cat, {bool serv = false}) => g.scoreFor(0, cat, d, serv: serv);
    expect('generala: números suman', sc([3, 3, 5, 3, 1], 2) == 9 && sc([3, 3, 5, 3, 1], 0) == 1 && sc([3, 3, 5, 3, 1], 5) == 0);
    expect('generala: escaleras (y 3-4-5-6-1)', sc([5, 4, 3, 2, 1], Generala.escalera) == 20 && sc([2, 3, 4, 5, 6], Generala.escalera, serv: true) == 25 &&
        sc([3, 4, 5, 6, 1], Generala.escalera) == 20 && sc([1, 2, 3, 4, 6], Generala.escalera) == 0 && Generala(2, alAs: false).scoreFor(0, Generala.escalera, [3, 4, 5, 6, 1], serv: false) == 0);
    expect('generala: full, póker y generala', sc([2, 2, 5, 5, 5], Generala.full) == 30 && sc([2, 2, 5, 5, 5], Generala.full, serv: true) == 35 && sc([2, 2, 2, 2, 2], Generala.full) == 0 &&
        sc([4, 4, 4, 4, 1], Generala.poker) == 40 && sc([4, 4, 4, 4, 4], Generala.poker, serv: true) == 45 && sc([6, 6, 6, 6, 6], Generala.generala) == 50);
    expect('generala: doble solo con la generala anotada', sc([6, 6, 6, 6, 6], Generala.doble) == 0);
    // tiros: guardados no pueden cambiar, máximo 3, primero hay que tirar todo
    final t = Generala(2);
    final okFirst = !t.apply(0, [0, 3, 1, 2, 3, 4, 5]) && t.apply(0, [0, 0, 1, 2, 3, 4, 5]);
    final badHeld = !t.apply(0, [0, 1, 6, 2, 3, 4, 5]);
    final goodHeld = t.apply(0, [0, 1, 1, 6, 6, 6, 6]) && t.apply(0, [0, 1, 1, 6, 6, 6, 5]);
    final noFourth = !t.apply(0, [0, 1, 1, 2, 2, 2, 2]);
    expect('generala: reglas de los tiros', okFirst && badHeld && goodHeld && noFourth);
    // generala servida gana
    final sv = Generala(2);
    sv.apply(0, [0, 0, 4, 4, 4, 4, 4]);
    sv.apply(0, [1, Generala.generala]);
    expect('generala: la servida gana la partida', sv.over && sv.winner == 0 && sv.servidaWin);
    // partidas de la compu completas
    var ended = 0, same = true, full = true;
    for (var k = 0; k < 10; k++) {
      final r = Random(k);
      final n = 1 + k % 4;
      final p = Generala(n, alAs: k.isEven);
      for (var ply = 0; ply < 400 && !p.over; ply++) {
        final s = p.turn;
        if (p.throws > 0 && p.cpuStops(s, level: k % 3)) {
          if (!p.apply(s, [1, p.cpuCategory(s)])) break;
        } else {
          final mask = p.throws == 0 ? 0 : p.cpuHold(s, r, level: k % 3);
          final vals = [for (var i = 0; i < 5; i++) mask & (1 << i) != 0 ? p.dice[i] : 1 + r.nextInt(6)];
          if (!p.apply(s, [0, mask, ...vals])) break;
        }
      }
      if (p.over) ended++;
      if (!p.servidaWin && !p.tableFull) full = false;
      final re = Generala.replay(n, p.alAs, p.history);
      if (re.winner != p.winner || [for (var s = 0; s < n; s++) re.total(s)].join() != [for (var s = 0; s < n; s++) p.total(s)].join()) same = false;
    }
    expect('generala: partidas de la compu terminan ($ended de 10), con la tabla llena y se rearman igual', ended == 10 && full && same);
  }

  // ---------- táctica global ----------
  {
    var sym = true;
    for (var i = 0; i < TacticaMap.adj.length; i++) {
      for (final j in TacticaMap.adj[i]) {
        if (!TacticaMap.adj[j].contains(i) || i == j) sym = false;
      }
    }
    // todo el mapa conectado
    final seen = <int>{0};
    final q = [0];
    while (q.isNotEmpty) {
      for (final o in TacticaMap.adj[q.removeLast()]) {
        if (seen.add(o)) q.add(o);
      }
    }
    expect('táctica: 44 países, 6 continentes, vecinos de ida y vuelta y todo conectado',
        TacticaMap.paises.length == 44 && sym && seen.length == 44 && [for (var c = 0; c < 6; c++) TacticaMap.inCont(c).length].join(',') == '8,7,8,7,10,4');
    // dados: empate gana el que defiende
    final t = Tactica(2, 3);
    while (t.phase == 0) {
      t.apply(t.turn, t.cpu(t.turn, Random(1)));
    }
    t.apply(t.turn, [0, t.owner.indexOf(t.turn), t.pending]);
    final s0 = t.turn;
    var from = -1, to = -1;
    for (var c = 0; c < 44 && from < 0; c++) {
      if (t.owner[c] == s0 && t.armies[c] >= 2) {
        for (final o in TacticaMap.adj[c]) {
          if (t.owner[o] != s0) {
            from = c;
            to = o;
            break;
          }
        }
      }
    }
    var diceOk = false;
    if (from >= 0) {
      final a = t.atkDice(from), d = t.defDice(to);
      final fa = t.armies[from], fd = t.armies[to];
      t.apply(s0, [1, from, to, ...List.filled(a, 4), ...List.filled(d, 4)]);
      diceOk = t.armies[from] == fa - min(a, d) && t.armies[to] == fd;
    }
    expect('táctica: en el empate gana el que defiende', diceOk);
    expect('táctica: canjes (3 iguales, 3 distintos, comodín)', t.validExchange([0, 3, 6]) && t.validExchange([0, 1, 2]) && t.validExchange([0, 3, 44]) && !t.validExchange([0, 3, 1]));
    var ended = 0, same = true, sane = true, plies = 0;
    for (var k = 0; k < 10; k++) {
      final np = 2 + k % 5;
      final g = Tactica(np, 300 + k);
      final r = Random(k);
      for (var ply = 0; ply < 40000 && !g.over; ply++) {
        final s = g.turn;
        var m = g.cpu(s, r, level: k % 3);
        if (m[0] == 1) m = [...m, for (var i = 0; i < g.atkDice(m[1]) + g.defDice(m[2]); i++) 1 + r.nextInt(6)];
        if (!g.apply(s, m)) {
          sane = false;
          break;
        }
        plies++;
        if (g.armies.any((a) => a < 0) || g.owner.any((o) => o < 0 || o >= np)) sane = false;
      }
      if (g.over) ended++;
      final re = Tactica.replay(np, g.seed, g.history);
      if (re.winner != g.winner || re.owner.join(',') != g.owner.join(',') || re.armies.join(',') != g.armies.join(',')) same = false;
    }
    expect('táctica: partidas de la compu terminan ($ended de 10, ${plies ~/ 10} jugadas en promedio), todo válido y se rearman igual', ended == 10 && same && sane);
  }

  // ---------- sabelotodo ----------
  final bank = TriviaBank.all();
  final perCat = TriviaBank.counts();
  final badQ = [
    for (final q in bank)
      if (q.o.length != 4 || q.o.toSet().length != 4 || q.c != 0 || q.o.any((o) => o.trim().isEmpty) || q.d < 1 || q.d > 3 || q.q.trim().isEmpty) '${q.cat}: ${q.q} ${q.o}'
  ];
  expect('sabelotodo: ${bank.length} preguntas, todas con 4 opciones distintas (${badQ.take(5).join(' / ')})', badQ.isEmpty);
  expect('sabelotodo: miles de preguntas (${bank.length})', bank.length >= 2000);
  final most = perCat.values.reduce(max), least = perCat.values.reduce(min);
  expect('sabelotodo: categorías niveladas (de $least a $most)', least >= 40 && most <= TriviaBank.maxPerCat);
  final thin = [for (final c in TriviaBank.cats) if ((perCat[c.id] ?? 0) < 8) '${c.id}=${perCat[c.id] ?? 0}'];
  expect('sabelotodo: cada categoría tiene preguntas ($thin) · $perCat', thin.isEmpty);
  final unknown = perCat.keys.where((k) => !TriviaBank.cats.any((c) => c.id == k)).toList();
  expect('sabelotodo: no hay categorías sin nombre ($unknown)', unknown.isEmpty);
  final dupes = <String>{}, seenQ = <String>{};
  for (final q in bank) {
    if (!seenQ.add('${q.q}|${q.o[q.c]}'.toLowerCase())) dupes.add(q.q);
  }
  expect('sabelotodo: preguntas repetidas (${dupes.length}: ${dupes.take(5).join(' / ')})', dupes.length <= 3);
  final qr = Random(5);
  final round = TriviaBank.pick({'capitales', 'ciencia'}, 20, qr);
  expect('sabelotodo: elige de las categorías pedidas', round.length == 20 && round.every((q) => q.cat == 'capitales' || q.cat == 'ciencia') && round.every((q) => q.c >= 0 && q.c < 4));
  final round2 = TriviaBank.pick(const {}, 30, qr);
  expect('sabelotodo: no repite en la misma sesión', round2.toSet().length == 30 && round2.map((q) => q.q).toSet().intersection(round.map((q) => q.q).toSet()).isEmpty);
  final pubQ = TQ.fromJson(round.first.toPublic());
  expect('sabelotodo: al invitado no le llega la respuesta', pubQ.c == -1 && pubQ.q == round.first.q);
  expect('sabelotodo: romanos', TriviaBank.roman(1994) == 'MCMXCIV' && TriviaBank.roman(49) == 'XLIX');
  expect('sabelotodo: números con punto de miles', TriviaBank.fmt(1500) == '1.500' && TriviaBank.fmt(999) == '999');

  // ---------- tutti frutti ----------
  final tr = Random(3);
  final used = <String>{};
  for (var k = 0; k < Tutti.letters.length; k++) {
    used.add(Tutti.pickLetter(used, tr));
  }
  expect('tutti: las letras no se repiten hasta usar todas (${used.length})', used.length == Tutti.letters.length);
  final c1 = Tutti.pickCats(tr), c2 = Tutti.pickCats(tr, avoid: c1);
  expect('tutti: categorías cambian de una ronda a otra', c1.length == Tutti.perRound && c2.toSet().intersection(c1.toSet()).isEmpty);
  expect('tutti: valida la letra y las tildes', Tutti.valid('Álamo', 'A') && !Tutti.valid('Pera', 'A') && !Tutti.valid('A', 'A'));
  final pts = Tutti.score(['Mono', 'Manzana', 'Marrón', '', 'Mesa'], ['mono', 'Mandarina', '', 'Mexico', 'Silla'], 'M');
  expect('tutti: 5 iguales · 10 distintas · 20 solo · 0 vacía ($pts)', pts.join(',') == '5,10,20,0,20');
  final an = Tutti.score(['Mono'], ['Mula'], 'M', annulTheirs: {0});
  expect('tutti: si anulan la del otro, la mía vale 20', an.first == 20);
  var cpuOk = true, withWords = 0;
  for (final cat in Tutti.cats) {
    final a = Tutti.cpuAnswer(cat.id, 'M', Random(1), skill: 1);
    if (a.isNotEmpty && !Tutti.valid(a, 'M')) cpuOk = false;
    if (Tutti.words(cat.id).length >= 25) withWords++;
  }
  expect('tutti: la Compu contesta con la letra', cpuOk);
  expect('tutti: muchas categorías (${Tutti.cats.length}, $withWords con vocabulario)', Tutti.cats.length >= 45 && withWords >= 40);
  final all = Tutti.scoreAll({
    'a': ['Mono', 'Mesa', 'Mar'],
    'b': ['mono', 'Mate', ''],
    'c': ['Mula', 'Mesa', 'X'],
  }, 'M', annulled: {'c': {0}});
  expect('tutti de a 3: iguales 5, distintas 10, único 20, anulada 0 (${all['a']} ${all['b']} ${all['c']})',
      all['a']!.join(',') == '5,5,20' && all['b']!.join(',') == '5,10,0' && all['c']!.join(',') == '0,5,0');
  expect('tutti: una palabra con Ü/Ñ se reconoce', Tutti.known('ave', 'cigüeña') && Tutti.known('ave', 'Ñandú'));

  print(ok ? 'JUEGOS: OK' : 'JUEGOS: FALLA');
  if (!ok) throw Exception('juegos');
}


/// Para probar el ajedrez con jugadas rotas con la misma herramienta que los demás juegos.
class _ChessFuzz {
  final Chess c;
  _ChessFuzz(this.c);
  int get players => c.players;
  bool get over => c.over;
  bool apply(int s, List<int> m) {
    if (m.length >= 2 && m[0] < 0) return c.timeout(m[1]);
    return m.length >= 2 && c.play(s, m[0], m[1], promo: m.length > 2 ? m[2] : Chess.queen);
  }
}
