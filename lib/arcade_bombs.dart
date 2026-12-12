import 'dart:collection';
import 'dart:math';

import 'package:flutter/material.dart';

import 'arcade.dart';

/// Bombas: de 2 a 4 en el mismo tablero (solo: contra robots). Bombas con mecha,
/// explosiones en cruz que se encadenan, cajas que se rompen y mejoras.
/// Gana el último que queda en pie.
class BombsGame extends Arcade {
  @override
  String get type => 'bomb';
  @override
  String get title => 'Bombas';
  @override
  bool get shared => true;
  @override
  double get aspect => w / h;
  @override
  List<Color> get colors => const [Color(0xFF120B1F), Color(0xFF4C1D95), Color(0xFFF97316)];
  @override
  String get hint => 'Flechas o W A S D: mover · Espacio: poner bomba';
  @override
  IconData get iconA => Icons.brightness_7_rounded;

  static const w = 15, h = 13;
  // 0 piso · 1 pared fija · 2 caja
  List<int> grid = List.filled(w * h, 0);
  final Map<int, int> powerAt = {}; // casilla → mejora escondida/visible (0 bomba, 1 fuego, 2 velocidad)
  final Set<int> shown = {};
  final List<_Bomber> bombers = [];
  final List<_Bomb> bombs = [];
  final Map<int, double> flames = {}; // casilla → tiempo que le queda
  final List<String> deadOrder = [];
  late Seeded _r;
  double _end = 0;

  static const _corners = [(1, 1), (13, 11), (13, 1), (1, 11)];

  @override
  void start(List<String> ids, int seed) {
    players = List.of(ids);
    if (players.length == 1) players.addAll(['bot1', 'bot2', 'bot3']); // solo: contra robots
    over = false;
    time = 0;
    _end = 0;
    _r = Seeded(seed);
    grid = List.filled(w * h, 0);
    powerAt.clear();
    shown.clear();
    bombs.clear();
    flames.clear();
    deadOrder.clear();
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        if (x == 0 || y == 0 || x == w - 1 || y == h - 1 || (x.isEven && y.isEven)) {
          grid[y * w + x] = 1;
        } else if (_r.next() < .62 && !_nearCorner(x, y)) {
          grid[y * w + x] = 2;
          if (_r.next() < .32) powerAt[y * w + x] = _r.nextInt(3);
        }
      }
    }
    bombers.clear();
    for (var i = 0; i < players.length; i++) {
      final c = _corners[i % 4];
      bombers.add(_Bomber(players[i], c.$1 + .5, c.$2 + .5));
      score[players[i]] = 0;
    }
  }

  bool _nearCorner(int x, int y) => _corners.any((c) => (c.$1 - x).abs() + (c.$2 - y).abs() <= 2);

  bool _solid(int x, int y, _Bomber? who) {
    if (x < 0 || y < 0 || x >= w || y >= h) return true;
    final t = grid[y * w + x];
    if (t != 0) return true;
    final b = bombs.where((b) => b.x == x && b.y == y).firstOrNull;
    if (b != null && !(who != null && b.passable.contains(who.id))) return true;
    return false;
  }

  @override
  void update(double dt) {
    if (over) return;
    time += dt;
    for (final b in bombers.where((b) => b.alive)) {
      final p = b.id.startsWith('bot') ? _bot(b, dt) : pad(b.id);
      _walk(b, p.dir4, dt);
      if (p.takeA() || (b.id.startsWith('bot') && p.a)) _place(b);
      // deja de poder pisar su bomba al salir
      for (final bm in bombs) {
        if (bm.passable.contains(b.id) && ((b.x - (bm.x + .5)).abs() > .85 || (b.y - (bm.y + .5)).abs() > .85)) bm.passable.remove(b.id);
      }
      // mejoras
      final cell = b.cy * w + b.cx;
      if (shown.contains(cell) && powerAt.containsKey(cell)) {
        final k = powerAt.remove(cell)!;
        shown.remove(cell);
        switch (k) {
          case 0:
            b.maxBombs++;
          case 1:
            b.fire++;
          default:
            b.speed += .5;
        }
        score[b.id] = (score[b.id] ?? 0) + 50;
        sfx('powerup', b.id);
        burst(b.x, b.y, const Color(0xFFFDE047), 14, 3);
      }
    }
    for (final bm in List.of(bombs)) {
      bm.t -= dt;
      if (bm.t <= 0) _explode(bm);
    }
    for (final k in flames.keys.toList()) {
      flames[k] = flames[k]! - dt;
      if (flames[k]! <= 0) flames.remove(k);
    }
    // el fuego quema
    for (final b in bombers.where((b) => b.alive)) {
      if (flames.containsKey(b.cy * w + b.cx)) {
        b.alive = false;
        deadOrder.add(b.id);
        burst(b.x, b.y, colorOf(b.id), 40, 6);
        sfx('sunk');
        say('💥 ${b.id.startsWith('bot') ? 'Cayó un robot' : '¡Cayó alguien!'}');
        say('💀 ¡Te volaron!', b.id);
      }
    }
    final alive = bombers.where((b) => b.alive).toList();
    if (alive.length <= 1 && _end == 0) _end = 1.6;
    if (_end > 0) {
      _end -= dt;
      if (_end <= 0) {
        over = true;
        if (alive.isNotEmpty) {
          score[alive.first.id] = (score[alive.first.id] ?? 0) + 1000;
          say('🏆 ¡Último en pie!', alive.first.id);
        }
      }
    }
  }

  void _walk(_Bomber b, (int, int) d, double dt) {
    b.moving = d != (0, 0);
    if (!b.moving) return;
    b.dir = d;
    final step = b.speed * dt;
    if (d.$1 != 0) {
      // ayuda en las esquinas: se acomoda al centro de la fila
      final ty = b.y.floor() + .5;
      if ((b.y - ty).abs() > .05) {
        final nx = b.cx + d.$1;
        if (!_solid(nx, b.cy, b)) {
          b.y += (ty - b.y).sign * min(step, (ty - b.y).abs());
          return;
        }
      }
      final nx = b.x + d.$1 * step;
      final edge = (nx + d.$1 * .45).floor();
      if (!_solid(edge, b.cy, b) || edge == b.cx) b.x = nx;
    } else {
      final tx = b.x.floor() + .5;
      if ((b.x - tx).abs() > .05) {
        final ny = b.cy + d.$2;
        if (!_solid(b.cx, ny, b)) {
          b.x += (tx - b.x).sign * min(step, (tx - b.x).abs());
          return;
        }
      }
      final ny = b.y + d.$2 * step;
      final edge = (ny + d.$2 * .45).floor();
      if (!_solid(b.cx, edge, b) || edge == b.cy) b.y = ny;
    }
  }

  void _place(_Bomber b) {
    if (bombs.where((x) => x.owner == b.id).length >= b.maxBombs) return;
    if (bombs.any((x) => x.x == b.cx && x.y == b.cy)) return;
    bombs.add(_Bomb(b.cx, b.cy, b.id, b.fire)..passable.addAll(bombers.where((o) => o.alive && o.cx == b.cx && o.cy == b.cy).map((o) => o.id)));
    sfx('place');
  }

  void _explode(_Bomb bm) {
    if (!bombs.remove(bm)) return;
    sfx('boom');
    burst(bm.x + .5, bm.y + .5, const Color(0xFFF97316), 26, 5);
    flames[bm.y * w + bm.x] = .55;
    for (final (dx, dy) in const [(1, 0), (-1, 0), (0, 1), (0, -1)]) {
      for (var i = 1; i <= bm.fire; i++) {
        final x = bm.x + dx * i, y = bm.y + dy * i;
        if (x < 0 || y < 0 || x >= w || y >= h) break;
        final t = grid[y * w + x];
        if (t == 1) break;
        flames[y * w + x] = .55;
        if (t == 2) {
          grid[y * w + x] = 0;
          if (powerAt.containsKey(y * w + x)) shown.add(y * w + x);
          score[bm.owner] = (score[bm.owner] ?? 0) + 10;
          burst(x + .5, y + .5, const Color(0xFFB45309), 12, 3);
          break;
        }
        // mejora a la vista: el fuego la quema
        if (shown.remove(y * w + x)) powerAt.remove(y * w + x);
        final other = bombs.where((o) => o.x == x && o.y == y).firstOrNull;
        if (other != null) other.t = min(other.t, .08); // en cadena
      }
    }
  }

  // ---------------- robots ----------------
  final Map<String, Pad> _botPads = {};

  /// Peligro: casillas que van a explotar pronto.
  Set<int> _danger() {
    final d = <int>{...flames.keys};
    for (final bm in bombs) {
      d.add(bm.y * w + bm.x);
      for (final (dx, dy) in const [(1, 0), (-1, 0), (0, 1), (0, -1)]) {
        for (var i = 1; i <= bm.fire; i++) {
          final x = bm.x + dx * i, y = bm.y + dy * i;
          if (x < 0 || y < 0 || x >= w || y >= h || grid[y * w + x] != 0) break;
          d.add(y * w + x);
        }
      }
    }
    return d;
  }

  /// Primer paso del camino más corto hacia una casilla que cumpla [goal].
  (int, int)? _path(_Bomber b, bool Function(int x, int y) goal, Set<int> avoid, {int maxDepth = 12}) {
    final start = (b.cx, b.cy);
    final seen = {start};
    final q = Queue<((int, int), (int, int)?, int)>()..add((start, null, 0));
    while (q.isNotEmpty) {
      final (pos, first, depth) = q.removeFirst();
      if (goal(pos.$1, pos.$2) && first != null) return first;
      if (goal(pos.$1, pos.$2) && pos == start) return (0, 0);
      if (depth >= maxDepth) continue;
      for (final (dx, dy) in const [(1, 0), (-1, 0), (0, 1), (0, -1)]) {
        final np = (pos.$1 + dx, pos.$2 + dy);
        if (seen.contains(np) || _solid(np.$1, np.$2, b) || avoid.contains(np.$2 * w + np.$1)) continue;
        seen.add(np);
        q.add((np, first ?? (dx, dy), depth + 1));
      }
    }
    return null;
  }

  Pad _bot(_Bomber b, double dt) {
    final p = _botPads.putIfAbsent(b.id, Pad.new);
    p.a = false;
    b.think -= dt;
    // centrado en la casilla: recién ahí decide
    final centered = (b.x - (b.cx + .5)).abs() < .12 && (b.y - (b.cy + .5)).abs() < .12;
    if (!centered && b.think > 0) return p;
    b.think = .15;
    final danger = _danger();
    (int, int)? go;
    if (danger.contains(b.cy * w + b.cx)) {
      go = _path(b, (x, y) => !danger.contains(y * w + x), const {});
    } else {
      // ¿conviene poner bomba? (caja o rival al lado, y hay por dónde escapar)
      final rivalNear = bombers.any((o) => o != b && o.alive && ((o.cx == b.cx && (o.cy - b.cy).abs() <= b.fire) || (o.cy == b.cy && (o.cx - b.cx).abs() <= b.fire)));
      final boxNear = const [(1, 0), (-1, 0), (0, 1), (0, -1)].any((d) => grid[(b.cy + d.$2) * w + b.cx + d.$1] == 2);
      if ((rivalNear || boxNear) && _r.next() < .7 && bombs.where((x) => x.owner == b.id).length < b.maxBombs) {
        final future = {...danger, b.cy * w + b.cx};
        for (final (dx, dy) in const [(1, 0), (-1, 0), (0, 1), (0, -1)]) {
          for (var i = 1; i <= b.fire; i++) {
            final x = b.cx + dx * i, y = b.cy + dy * i;
            if (x < 0 || y < 0 || x >= w || y >= h || grid[y * w + x] != 0) break;
            future.add(y * w + x);
          }
        }
        final escape = _path(b, (x, y) => !future.contains(y * w + x), danger);
        if (escape != null) {
          p.a = true;
          go = escape;
        }
      }
      go ??= _path(b, (x, y) {
        if (shown.contains(y * w + x)) return true;
        if (bombers.any((o) => o != b && o.alive && o.cx == x && o.cy == y)) return true;
        return const [(1, 0), (-1, 0), (0, 1), (0, -1)].any((d) {
          final xx = x + d.$1, yy = y + d.$2;
          return xx >= 0 && yy >= 0 && xx < w && yy < h && grid[yy * w + xx] == 2;
        });
      }, danger);
      if (go == (0, 0) && !p.a) go = null;
      go ??= _r.next() < .3 ? [(1, 0), (-1, 0), (0, 1), (0, -1)][_r.nextInt(4)] : (0, 0);
      // no meterse en el fuego
      if (go != (0, 0) && danger.contains((b.cy + go.$2) * w + b.cx + go.$1)) go = (0, 0);
    }
    p.x = (go ?? (0, 0)).$1.toDouble();
    p.y = (go ?? (0, 0)).$2.toDouble();
    return p;
  }

  @override
  List<(String, int)> ranking() {
    final alive = bombers.where((b) => b.alive).map((b) => b.id).toList();
    return [for (final id in [...alive, ...deadOrder.reversed]) (id, score[id] ?? 0)];
  }

  @override
  String status(String me) => '${bombers.where((b) => b.alive).length} en pie';

  // ---------------- red ----------------
  @override
  Map<String, dynamic> snapshot() => {
        'G': grid.join(),
        'S': [for (final c in shown) [c, powerAt[c] ?? 0]],
        'P': [for (final b in bombers) [b.id, (b.x * 100).round(), (b.y * 100).round(), b.dir.$1, b.dir.$2, b.alive ? 1 : 0, b.moving ? 1 : 0, b.speed, b.fire, b.maxBombs]],
        'B': [for (final b in bombs) [b.x, b.y, (b.t * 100).round(), b.fire]],
        'F': [for (final e in flames.entries) e.key],
        'D': deadOrder,
        'sc': score,
      };

  @override
  void apply(Map<String, dynamic> s) {
    final g = '${s['G']}';
    if (g.length == w * h) grid = [for (final c in g.split('')) int.parse(c)];
    shown.clear();
    powerAt.clear();
    for (final e in (s['S'] as List)) {
      final l = e as List;
      shown.add((l[0] as num).toInt());
      powerAt[(l[0] as num).toInt()] = (l[1] as num).toInt();
    }
    final ps = s['P'] as List;
    players = [for (final p in ps) '${(p as List)[0]}'];
    bombers
      ..clear()
      ..addAll([
        for (final p in ps)
          () {
            final l = p as List;
            return _Bomber('${l[0]}', (l[1] as num) / 100, (l[2] as num) / 100)
              ..dir = ((l[3] as num).toInt(), (l[4] as num).toInt())
              ..alive = l[5] == 1
              ..moving = l[6] == 1
              ..speed = (l[7] as num).toDouble()
              ..fire = (l[8] as num).toInt()
              ..maxBombs = (l[9] as num).toInt();
          }()
      ]);
    bombs
      ..clear()
      ..addAll([for (final b in (s['B'] as List)) _Bomb(((b as List)[0] as num).toInt(), (b[1] as num).toInt(), '', (b[3] as num).toInt())..t = (b[2] as num) / 100]);
    flames
      ..clear()
      ..addAll({for (final f in (s['F'] as List)) (f as num).toInt(): .3});
    deadOrder
      ..clear()
      ..addAll([for (final d in (s['D'] as List)) '$d']);
    (s['sc'] as Map).forEach((k, v) => score['$k'] = (v as num).toInt());
  }

  @override
  void guestStep(double dt) {
    time += dt;
    for (final b in bombs) {
      b.t -= dt;
    }
  }

  // ---------------- dibujo ----------------
  @override
  void paint(Canvas c, Size size, String me, String Function(String) name) {
    final k = size.width / w;
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final r = Rect.fromLTWH(x * k, y * k, k, k);
        final t = grid[y * w + x];
        if (t == 1) {
          glassBox(c, r.deflate(k * .03), x == 0 || y == 0 || x == w - 1 || y == h - 1 ? const Color(0xFF312E81) : const Color(0xFF6D28D9), radius: .18, glow: false, shine: .3);
          continue;
        }
        c.drawRect(r, Paint()..color = (x + y).isEven ? const Color(0xFF1E3A2F) : const Color(0xFF1A3328));
        if (t == 2) {
          // caja de madera
          final rr = r.deflate(k * .06);
          glassBox(c, rr, const Color(0xFFB45309), radius: .12, glow: false, shine: .18);
          final line = Paint()
            ..color = const Color(0xFF78350F)
            ..strokeWidth = k * .05;
          c.drawLine(rr.topLeft, rr.bottomRight, line);
          c.drawLine(rr.topRight, rr.bottomLeft, line);
          c.drawRect(rr, line..style = PaintingStyle.stroke);
        }
      }
    }
    for (final cell in shown) {
      final o = Offset((cell % w + .5) * k, (cell ~/ w + .5) * k);
      final kind = powerAt[cell] ?? 0;
      final col = [const Color(0xFF60A5FA), const Color(0xFFF97316), const Color(0xFF4ADE80)][kind];
      final r = Rect.fromCenter(center: o + Offset(0, sin(time * 4 + cell) * k * .05), width: k * .74, height: k * .74);
      glassBox(c, r, col, radius: .3);
      label(c, ['💣', '🔥', '⚡'][kind], r.center, k * .42, Colors.white);
    }
    for (final b in bombs) {
      final o = Offset((b.x + .5) * k, (b.y + .5) * k);
      final pulse = 1 + .1 * sin(time * (b.t < .8 ? 30 : 10));
      glowBall(c, o + Offset(0, k * .05), k * .36 * pulse, const Color(0xFF1F2937), aura: 1.3);
      c.drawCircle(o + Offset(-k * .1, -k * .08), k * .08, Paint()..color = Colors.white38);
      final fuse = o + Offset(k * .2, -k * .3);
      c.drawLine(o + Offset(k * .1, -k * .25), fuse, Paint()
        ..color = const Color(0xFFD6D3D1)
        ..strokeWidth = k * .05);
      glowBall(c, fuse, k * (.07 + .04 * sin(time * 25)), const Color(0xFFFDE047), aura: 2.4);
    }
    for (final e in flames.entries) {
      final o = Offset((e.key % w + .5) * k, (e.key ~/ w + .5) * k);
      final f = (e.value / .55).clamp(0.0, 1.0);
      c.drawCircle(o, k * .55 * (0.6 + .4 * f), Paint()
        ..color = const Color(0xFFF97316).withValues(alpha: .7 * f)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, k * .25));
      c.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: o, width: k * .9, height: k * .9), Radius.circular(k * .3)),
          Paint()..shader = RadialGradient(colors: [Colors.white.withValues(alpha: f), const Color(0xFFFDE047).withValues(alpha: f), const Color(0xFFEA580C).withValues(alpha: .6 * f)]).createShader(Rect.fromCircle(center: o, radius: k * .5)));
    }
    for (final b in bombers) {
      if (!b.alive) continue;
      _bomber(c, b, k, name);
    }
    fx.paint(c, k);
  }

  void _bomber(Canvas c, _Bomber b, double k, String Function(String) name) {
    final color = colorOf(b.id);
    final bob = b.moving ? sin(time * 18) * k * .04 : 0.0;
    final o = Offset(b.x * k, b.y * k + bob);
    // pies que caminan
    final step = b.moving ? sin(time * 18) * k * .08 : 0.0;
    for (final s in [-1, 1]) {
      c.drawOval(Rect.fromCenter(center: o + Offset(s * k * .15 + (b.dir.$1 != 0 ? s * step : 0), k * .36 + (b.dir.$2 != 0 ? s * step : 0)), width: k * .22, height: k * .13),
          Paint()..color = const Color(0xFF1E1B4B));
    }
    // cuerpo y cabeza
    glassBox(c, Rect.fromCenter(center: o + Offset(0, k * .14), width: k * .48, height: k * .38), color, radius: .4, glow: true, shine: .2);
    glowBall(c, o - Offset(0, k * .14), k * .27, const Color(0xFFF8FAFC), aura: 1.15);
    // casco del color del jugador
    c.drawArc(Rect.fromCircle(center: o - Offset(0, k * .14), radius: k * .28), pi, pi, true, Paint()..color = color);
    glowBall(c, o - Offset(0, k * .46), k * .07, const Color(0xFFF472B6), aura: 2);
    // ojos según para dónde mira
    final look = Offset(b.dir.$1 * k * .05, b.dir.$2 * k * .04);
    if (b.dir != (0, -1)) {
      for (final s in [-1, 1]) {
        c.drawOval(Rect.fromCenter(center: o + Offset(s * k * .09, -k * .1) + look, width: k * .07, height: k * .11), Paint()..color = const Color(0xFF111827));
      }
    }
    if (players.length > 1) label(c, name(b.id), o - Offset(0, k * .72), k * .3, color);
  }
}

class _Bomber {
  final String id;
  double x, y, speed = 3.4, think = 0;
  (int, int) dir = (0, 1);
  int fire = 2, maxBombs = 1;
  bool alive = true, moving = false;
  _Bomber(this.id, this.x, this.y);
  int get cx => x.floor();
  int get cy => y.floor();
}

class _Bomb {
  final int x, y, fire;
  final String owner;
  double t = 2.4;
  final Set<String> passable = {};
  _Bomb(this.x, this.y, this.owner, this.fire);
}
