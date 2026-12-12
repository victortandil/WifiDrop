import 'dart:math';

import 'package:flutter/material.dart';

import 'arcade.dart';
import 'arcade_race.dart';

/// Escaladores: subir la montaña rompiendo bloques de hielo con la cabeza, esquivando
/// (o pisando) pingüinos. Gana el que llega primero a la bandera.
class ClimbGame extends RaceBase {
  @override
  String get type => 'climb';
  @override
  String get title => 'Escaladores';
  @override
  double get aspect => 12 / 16;
  @override
  List<Color> get colors => const [Color(0xFF0B1026), Color(0xFF1E40AF), Color(0xFF7DD3FC)];
  @override
  String get hint => 'Izquierda / derecha: caminar · Espacio: saltar (rompé los bloques de arriba)';
  @override
  IconData get iconA => Icons.arrow_upward_rounded;
  @override
  double get length => floors * 4.0;

  static const W = 12, floors = 14;
  static const gap = 4.0;
  // bloques: piso → columnas (0 nada, 1 hielo, 2 piedra)
  late List<List<int>> rows;
  final List<_Peng> pengs = [];
  double x = 6, y = 0, vx = 0, vy = 0, cam = 0, hurt = 0, face = 1;
  bool ground = true;
  int best = 0;

  @override
  void start(List<String> ids, int seed) {
    players = ids;
    final r = Seeded(seed);
    rows = [List.filled(W, 2)]; // el piso de abajo
    pengs.clear();
    for (var f = 1; f <= floors; f++) {
      final row = List.filled(W, 1);
      row[0] = row[W - 1] = 2;
      // uno o dos huecos por piso (por dónde se sube)
      final holes = f < floors ? 1 + r.nextInt(2) : 0;
      for (var h = 0; h < holes; h++) {
        final at = 1 + r.nextInt(W - 4);
        row[at] = row[at + 1] = 0;
      }
      if (r.next() < .25) row[2 + r.nextInt(W - 4)] = 2;
      rows.add(row);
      if (f > 1 && f < floors && r.next() < .5) pengs.add(_Peng(f, 2.0 + r.nextInt(W - 4), r.next() < .5 ? -1 : 1, 1.4 + f * .08));
    }
    x = 6.5;
    y = .25; // parado arriba del piso de abajo (con 0 lo atravesaba y se caía)
    vx = vy = 0;
    ground = true;
    cam = 0;
    hurt = 0;
    dist = 0;
    best = 0;
    finishT = null;
    time = 0;
    over = false;
    for (final p in ids) {
      score[p] = 0;
      lives[p] = 3;
    }
  }

  int _block(int floor, int col) => floor < 0 || floor >= rows.length || col < 0 || col >= W ? 0 : rows[floor][col];

  /// ¿Hay piso firme debajo de [px] a la altura del piso [f]?
  bool _solidAt(int f, double px) => _block(f, px.floor()) != 0;

  @override
  void update(double dt) {
    if (finishT != null || over) return;
    time += dt;
    hurt = max(0, hurt - dt);
    final p = pad(local);
    vx = lerpD(vx, p.x * 5.2, min(1, dt * 12));
    if (p.x.abs() > .2) face = p.x.sign;
    if (p.takeA() && ground) {
      vy = 16.8;
      ground = false;
      sfx('jump', local);
    }
    vy -= 32 * dt;
    // horizontal (paredes de piedra en los costados)
    x = (x + vx * dt).clamp(1.3, W - 1.3);
    // vertical con pisos cada 4
    final ny = y + vy * dt;
    if (vy > 0) {
      // ¿se golpea la cabeza con el piso de arriba?
      final above = (y / gap).floor() + 1;
      final ceil = above * gap - .25;
      if (y + 1.4 <= ceil && ny + 1.4 > ceil && above <= floors) {
        final col = x.floor();
        if (_block(above, col) == 1) {
          rows[above][col] = 0;
          score[local] = (score[local] ?? 0) + 10;
          burst(col + .5, -ceil, const Color(0xFFBAE6FD), 14, 4);
          sfx('hit', local);
          vy = -2;
        } else if (_block(above, col) == 2) {
          vy = -2;
          sfx('place', local);
        } else {
          y = ny;
        }
      } else {
        y = ny;
      }
      ground = false;
    } else {
      final f = (y / gap).floor();
      final top = f * gap + .25;
      if (y >= top && ny <= top && _solidAt(f, x)) {
        y = top;
        vy = 0;
        ground = true;
      } else {
        y = ny;
        ground = false;
      }
    }
    // cámara: sube con el jugador, nunca baja mucho
    cam = max(cam, y - 5);
    final floor = (y / gap).floor();
    if (floor > best) {
      best = floor;
      score[local] = (score[local] ?? 0) + 100;
      if (floor % 4 == 0) say('⛰ Piso $floor', local);
    }
    dist = y;
    // pingüinos
    for (final pg in pengs) {
      pg.x += pg.dir * pg.speed * dt;
      final ahead = pg.x + pg.dir * .5;
      if (!_solidAt(pg.floor, ahead) || ahead < 1.2 || ahead > W - 1.2) pg.dir = -pg.dir;
      pg.anim += dt;
      final py = pg.floor * gap + .25;
      if (pg.dead > 0) {
        pg.dead -= dt;
        continue;
      }
      if (hurt <= 0 && (pg.x - x).abs() < .7 && (py - y).abs() < 1.1) {
        if (vy < -2 && y > py + .3) {
          // lo pisó
          pg.dead = 6;
          vy = 9;
          score[local] = (score[local] ?? 0) + 200;
          burst(pg.x, -(py + .5), Colors.white, 16, 4);
          sfx('capture', local);
        } else {
          _hurt();
        }
      }
    }
    // se cayó fuera de cámara
    if (y < cam - 2) _hurt(fell: true);
    if (y >= floors * gap + .2 && ground) {
      cross();
    }
  }

  void _hurt({bool fell = false}) {
    lives[local] = (lives[local] ?? 1) - 1;
    hurt = 2;
    burst(x, -(y + .7), colorOf(local), 24, 5);
    sfx('sunk', local);
    if ((lives[local] ?? 0) <= 0) {
      over = true;
      say('💀 Sin vidas · llegaste al piso $best', local);
      return;
    }
    say(fell ? '😵 ¡Te caíste!' : '🐧 ¡Te empujó un pingüino!', local);
    // vuelve al piso más alto alcanzado, en un lugar firme
    final f = max(0, min(best, (cam / gap).ceil()));
    y = f * gap + .25;
    var col = W ~/ 2;
    while (col < W - 1 && !_solidAt(f, col + .5)) {
      col++;
    }
    x = col + .5;
    vy = 0;
    cam = max(0, y - 3);
  }

  @override
  bool finished(String id) => id == local ? (finishT != null || over) : ghosts[id]?['done'] == true;

  @override
  Map<String, dynamic> ghostOf(String id) => {
        'x': double.parse(x.toStringAsFixed(2)),
        'y': double.parse(y.toStringAsFixed(2)),
        'd': double.parse(y.toStringAsFixed(1)),
        'done': finishT != null || over,
        if (finishT != null) 'ft': finishT,
      };

  @override
  String status(String me) => finishT != null ? '🏁 ${fmtTime(finishT!)}' : 'Piso $best/$floors';

  @override
  void paint(Canvas c, Size size, String me, String Function(String) name) {
    final k = size.width / W;
    double sy(double wy) => size.height - (wy - cam + 1) * k;
    // cielo que se aclara al subir
    final t = (cam / length).clamp(0.0, 1.0);
    c.drawRect(
        Offset.zero & size,
        Paint()
          ..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [
            Color.lerp(const Color(0xFF0B1026), const Color(0xFF312E81), t)!,
            Color.lerp(const Color(0xFF1E3A8A), const Color(0xFF7C3AED), t)!,
            Color.lerp(const Color(0xFF38BDF8), const Color(0xFFF0ABFC), t)!,
          ]).createShader(Offset.zero & size));
    // montañas de fondo (se mueven más lento)
    for (var layer = 0; layer < 2; layer++) {
      final path = Path()..moveTo(0, size.height);
      final off = cam * (layer == 0 ? .15 : .3) * k;
      for (var i = 0; i <= 12; i++) {
        final xx = size.width * i / 12;
        final hh = size.height * (.55 + layer * .15) - (sin(i * 1.7 + layer) * .12 + .1) * size.height + off;
        path.lineTo(xx, hh);
      }
      path
        ..lineTo(size.width, size.height)
        ..close();
      c.drawPath(path, Paint()..color = (layer == 0 ? const Color(0xFF1E3A8A) : const Color(0xFF1E40AF)).withValues(alpha: .55));
    }
    // nieve que cae
    for (var i = 0; i < 40; i++) {
      final sx = ((i * 97) % 100) / 100 * size.width + sin(time + i) * 10;
      final yy = ((i * 53 + time * 40 * (1 + i % 3)) % size.height);
      c.drawCircle(Offset(sx, yy), 1.2 + i % 3, Paint()..color = Colors.white.withValues(alpha: .6));
    }
    // pisos
    for (var f = 0; f < rows.length; f++) {
      final yy = sy(f * gap + .25);
      if (yy < -k || yy > size.height + k) continue;
      for (var col = 0; col < W; col++) {
        final b = rows[f][col];
        if (b == 0) continue;
        final r = Rect.fromLTWH(col * k, yy, k, k * .7);
        glassBox(c, r.deflate(k * .03), b == 1 ? const Color(0xFF7DD3FC) : const Color(0xFF64748B), radius: .2, glow: b == 1, shine: .45);
      }
      if (f > 0 && f % 2 == 0) label(c, '$f', Offset(k * .5, yy - k * .4), k * .4, Colors.white70);
    }
    // bandera arriba
    final fy = sy(floors * gap + .25);
    final fx0 = W / 2 * k;
    c.drawLine(Offset(fx0, fy), Offset(fx0, fy - k * 2.2), Paint()
      ..color = Colors.white
      ..strokeWidth = k * .08);
    final wave = sin(time * 6) * k * .1;
    c.drawPath(
        Path()
          ..moveTo(fx0, fy - k * 2.2)
          ..lineTo(fx0 + k * 1.2, fy - k * 1.9 + wave)
          ..lineTo(fx0, fy - k * 1.5)
          ..close(),
        Paint()..color = const Color(0xFFF472B6));
    // pingüinos
    for (final pg in pengs) {
      if (pg.dead > 0) continue;
      final o = Offset(pg.x * k, sy(pg.floor * gap + .25) - k * .45);
      final waddle = sin(pg.anim * 12) * .15;
      c.save();
      c.translate(o.dx, o.dy);
      c.rotate(waddle);
      c.drawOval(Rect.fromCenter(center: Offset.zero, width: k * .7, height: k * .9), Paint()..color = const Color(0xFF111827));
      c.drawOval(Rect.fromCenter(center: Offset(0, k * .08), width: k * .45, height: k * .65), Paint()..color = Colors.white);
      c.drawCircle(Offset(pg.dir * k * .1, -k * .22), k * .06, Paint()..color = Colors.black);
      c.drawPath(
          Path()
            ..moveTo(pg.dir * k * .2, -k * .12)
            ..lineTo(pg.dir * k * .42, -k * .08)
            ..lineTo(pg.dir * k * .2, -k * .02)
            ..close(),
          Paint()..color = const Color(0xFFF97316));
      c.restore();
    }
    // fantasmas
    for (final e in ghosts.entries) {
      final gx = (e.value['x'] as num?)?.toDouble() ?? 0, gy = (e.value['y'] as num?)?.toDouble() ?? 0;
      final o = Offset(gx * k, sy(gy));
      if (o.dy < -k || o.dy > size.height + k * 2) {
        // fuera de la pantalla: flechita en el borde
        label(c, '${o.dy < 0 ? '▲' : '▼'} ${name(e.key)}', Offset(gx * k, o.dy < 0 ? k * .5 : size.height - k * .5), k * .4, colorOf(e.key));
        continue;
      }
      c.saveLayer(Rect.fromCircle(center: o, radius: k * 2), Paint()..color = Colors.white.withValues(alpha: .5));
      _climber(c, o, k, colorOf(e.key), 1, false);
      c.restore();
      label(c, name(e.key), o - Offset(0, k * 1.9), k * .36, colorOf(e.key));
    }
    if (hurt <= 0 || (time * 10).floor().isEven) _climber(c, Offset(x * k, sy(y)), k, colorOf(local), face, !ground);
    fx.paint(c, k, oy: -(size.height / k + cam - 1)); // las chispas se guardan con la altura negativa
  }

  void _climber(Canvas c, Offset feet, double k, Color col, double face, bool jumping) {
    final o = feet - Offset(0, k * .75);
    final walk = jumping ? 0.0 : sin(time * 14) * k * .08 * (vx.abs() > .5 ? 1 : 0);
    for (final s in [-1, 1]) {
      c.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: feet + Offset(s * k * .14 + s * walk, -k * .12), width: k * .16, height: k * .26), Radius.circular(k * .05)),
          Paint()..color = const Color(0xFF1E293B));
    }
    glassBox(c, Rect.fromCenter(center: o + Offset(0, k * .15), width: k * .62, height: k * .6), col, radius: .35, glow: true, shine: .25);
    glowBall(c, o - Offset(0, k * .28), k * .24, const Color(0xFFFED7AA), aura: 1.1);
    c.drawArc(Rect.fromCircle(center: o - Offset(0, k * .28), radius: k * .3), pi * 1.05, pi * .9, false, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = k * .12
      ..color = col); // capucha
    c.drawCircle(o + Offset(face * k * .08, -k * .3), k * .04, Paint()..color = Colors.black);
    // martillo: arriba si salta
    final hAng = jumping ? -pi / 2 : -pi / 6 + sin(time * 4) * .1;
    final hand = o + Offset(face * k * .3, 0);
    final head = hand + Offset(cos(hAng) * face * k * .45, sin(hAng) * k * .45);
    c.drawLine(hand, head, Paint()
      ..color = const Color(0xFF92400E)
      ..strokeWidth = k * .07);
    c.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: head, width: k * .3, height: k * .18), Radius.circular(k * .04)), Paint()..color = const Color(0xFF94A3B8));
  }
}

class _Peng {
  final int floor;
  double x, speed, anim = 0, dead = 0;
  int dir;
  _Peng(this.floor, this.x, this.dir, this.speed);
}
