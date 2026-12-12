import 'dart:math';

import 'package:flutter/material.dart';

import 'arcade.dart';
import 'arcade_race.dart';

/// Circo: un payaso en monociclo salta aros de fuego y ollas con llamas.
/// Los aros chicos dan más puntos. Gana el que llega primero a la salida.
class CircusGame extends RaceBase {
  @override
  String get type => 'circus';
  @override
  String get title => 'Circo';
  @override
  double get aspect => 16 / 10;
  @override
  List<Color> get colors => const [Color(0xFF1A0610), Color(0xFF9F1239), Color(0xFFFBBF24)];
  @override
  String get hint => 'Derecha: más rápido · Izquierda: más lento · Espacio: saltar';
  @override
  IconData get iconA => Icons.arrow_upward_rounded;
  @override
  double get length => 520;

  double x = 0, y = 0, vy = 0, speed = 6, fallT = 0, wheelA = 0;
  late List<_Obs> obs;
  late List<(double, double)> bags;
  final Set<int> gotBag = {}, passed = {};

  static const viewW = 16.0, viewH = 10.0;

  @override
  void start(List<String> ids, int seed) {
    players = ids;
    final r = Seeded(seed);
    obs = [];
    var at = 14.0;
    while (at < length - 10) {
      final v = r.next();
      if (v < .45) {
        obs.add(_Obs(0, at)); // olla con fuego
      } else if (v < .85) {
        obs.add(_Obs(1, at)); // aro grande
      } else {
        obs.add(_Obs(2, at)); // aro chico (más puntos)
      }
      at += 7 + r.next() * 7;
    }
    bags = [for (var d = 20.0; d < length; d += 25 + r.next() * 30) (d, 2.6 + r.next() * .8)];
    x = 0;
    y = 0;
    vy = 0;
    speed = 6;
    fallT = 0;
    gotBag.clear();
    passed.clear();
    dist = 0;
    finishT = null;
    time = 0;
    over = false;
    for (final p in ids) {
      score[p] = 0;
      lives[p] = 3;
    }
  }

  @override
  void update(double dt) {
    if (finishT != null || over) return;
    time += dt;
    final p = pad(local);
    if (fallT > 0) {
      fallT -= dt;
      if (fallT <= 0) {
        y = 0;
        vy = 0;
      }
      return;
    }
    speed = lerpD(speed, 6 + p.x * 2.6, min(1, dt * 3));
    if (p.takeA() && y <= 0) {
      vy = 11.5;
      sfx('jump', local);
    }
    vy -= 28 * dt;
    y = max(0, y + vy * dt);
    if (y <= 0) vy = 0;
    x += speed * dt;
    wheelA += speed * dt * 2.2;
    dist = x;
    // obstáculos
    for (var i = 0; i < obs.length; i++) {
      final o = obs[i];
      final dx = o.x - x;
      if (dx.abs() > .5) {
        if (dx < -.5 && !passed.contains(i)) {
          passed.add(i);
          final pts = o.kind == 0 ? 100 : (o.kind == 1 ? 200 : 500);
          score[local] = (score[local] ?? 0) + pts;
          if (o.kind == 2) {
            sfx('coin', local);
            say('✨ ¡Aro chico! +500', local);
          }
        }
        continue;
      }
      final bodyLo = y, bodyHi = y + 1.25;
      final hit = switch (o.kind) {
        0 => bodyLo < .85,
        1 => bodyLo < .95 || bodyHi > 3.45,
        _ => bodyLo < 1.35 || bodyHi > 3.0,
      };
      if (hit && !passed.contains(i)) {
        passed.add(i);
        _fall();
        return;
      }
    }
    for (var i = 0; i < bags.length; i++) {
      if (gotBag.contains(i)) continue;
      final (bx, by) = bags[i];
      if ((bx - x).abs() < .7 && (by - (y + .9)).abs() < .9) {
        gotBag.add(i);
        score[local] = (score[local] ?? 0) + 300;
        sfx('coin', local);
        burst(bx, -by, const Color(0xFFFDE047), 16, 3);
      }
    }
    if (x >= length) cross();
  }

  void _fall() {
    lives[local] = (lives[local] ?? 1) - 1;
    fallT = 1.4;
    burst(x, -(y + .6), const Color(0xFFF97316), 34, 6);
    sfx('sunk', local);
    if ((lives[local] ?? 0) <= 0) {
      over = true;
      say('💀 Sin vidas · llegaste a ${x.round()} m', local);
    } else {
      say('🔥 ¡Te quemaste!', local);
    }
  }

  @override
  Map<String, dynamic> ghostOf(String id) => {
        'x': double.parse(x.toStringAsFixed(2)),
        'y': double.parse(y.toStringAsFixed(2)),
        'd': double.parse(x.toStringAsFixed(1)),
        'done': finishT != null || over,
        if (finishT != null) 'ft': finishT,
      };

  @override
  String status(String me) => finishT != null ? '🏁 ${fmtTime(finishT!)}' : '${max(0, (length - x)).round()} m';

  @override
  void paint(Canvas c, Size size, String me, String Function(String) name) {
    final k = size.width / viewW;
    final cam = x - 4;
    double sx(double wx) => (wx - cam) * k;
    double sy(double wy) => size.height - (wy + 1.6) * k;
    // carpa: franjas que se mueven más lento (fondo)
    for (var i = -1; i < 12; i++) {
      final xx = (i * 2.0 - (cam * .3) % 4) * k;
      c.drawRect(Rect.fromLTWH(xx, 0, k * 2, size.height), Paint()..color = i.isEven ? const Color(0xFF7F1D1D) : const Color(0xFF450A0A));
    }
    // reflectores que barren
    for (var s = 0; s < 3; s++) {
      final a = sin(time * .7 + s * 2) * .5;
      final top = Offset(size.width * (.2 + s * .3), 0);
      final path = Path()
        ..moveTo(top.dx, top.dy)
        ..lineTo(top.dx + sin(a - .18) * size.height * 1.3, size.height)
        ..lineTo(top.dx + sin(a + .18) * size.height * 1.3, size.height)
        ..close();
      c.drawPath(path, Paint()..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [const Color(0xFFFEF3C7).withValues(alpha: .35), Colors.transparent]).createShader(Offset.zero & size));
    }
    // público en las gradas
    for (var row = 0; row < 3; row++) {
      for (var i = -1; i < 22; i++) {
        final xx = (i * .8 + row * .4 - (cam * .5) % .8) * k;
        final yy = size.height * (.38 + row * .09) + sin(time * 6 + i * 1.3 + row) * k * .05;
        c.drawCircle(Offset(xx, yy), k * .22, Paint()..color = Color.lerp(const Color(0xFF1F2937), const Color(0xFF6B21A8), ((i + row) % 4) / 4)!);
      }
    }
    // piso de aserrín
    c.drawRect(Rect.fromLTRB(0, sy(0), size.width, size.height), Paint()..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFD97706), Color(0xFF78350F)]).createShader(Rect.fromLTRB(0, sy(0), size.width, size.height)));
    for (var m = (cam / 10).floor() * 10.0; m < cam + viewW + 10; m += 10) {
      label(c, '${m.round()}', Offset(sx(m), sy(-.8)), k * .35, Colors.white70);
    }
    // salida
    if (length - cam < viewW + 2) {
      final fx0 = sx(length);
      for (var i = 0; i < 8; i++) {
        c.drawRect(Rect.fromLTWH(fx0, sy(0) - i * k * .5 - k * .5, k * .5, k * .5), Paint()..color = i.isEven ? Colors.white : Colors.black);
      }
      label(c, '🏁', Offset(fx0 + k * .25, sy(0) - k * 4.5), k * .9, Colors.white);
    }
    // bolsas de monedas
    for (var i = 0; i < bags.length; i++) {
      if (gotBag.contains(i)) continue;
      final (bx, by) = bags[i];
      if (bx < cam - 1 || bx > cam + viewW + 1) continue;
      final o = Offset(sx(bx), sy(by) + sin(time * 3 + i) * k * .1);
      glowBall(c, o, k * .32, const Color(0xFFFDE047));
      label(c, '\$', o, k * .4, const Color(0xFF713F12));
    }
    // obstáculos
    for (var i = 0; i < obs.length; i++) {
      final o = obs[i];
      if (o.x < cam - 2 || o.x > cam + viewW + 2) continue;
      if (o.kind == 0) {
        _pot(c, Offset(sx(o.x), sy(0)), k);
      } else {
        _ring(c, Offset(sx(o.x), sy(o.kind == 1 ? 2.2 : 2.17)), k * (o.kind == 1 ? 1.45 : .95), k, i);
      }
    }
    // fantasmas
    for (final e in ghosts.entries) {
      final gx = (e.value['x'] as num?)?.toDouble() ?? 0, gy = (e.value['y'] as num?)?.toDouble() ?? 0;
      if (gx < cam - 2 || gx > cam + viewW + 2) {
        label(c, '${gx > cam ? '▶' : '◀'} ${name(e.key)}', Offset(gx > cam ? size.width - k * 1.6 : k * 1.6, k * .6), k * .38, colorOf(e.key));
        continue;
      }
      c.saveLayer(Offset.zero & size, Paint()..color = Colors.white.withValues(alpha: .5));
      _clown(c, Offset(sx(gx), sy(gy)), k, colorOf(e.key), gx * 2.2, false);
      c.restore();
      label(c, name(e.key), Offset(sx(gx), sy(gy) - k * 2.6), k * .36, colorOf(e.key));
    }
    if (fallT <= 0 || (time * 10).floor().isEven) _clown(c, Offset(sx(x), sy(y)), k, colorOf(local), wheelA, fallT > 0);
    fx.paint(c, k, ox: cam, oy: -(size.height / k - 1.6));
  }

  void _pot(Canvas c, Offset base, double k) {
    final r = Rect.fromCenter(center: base - Offset(0, k * .3), width: k * .9, height: k * .6);
    glassBox(c, r, const Color(0xFFB45309), radius: .3, glow: false);
    for (var f = 0; f < 3; f++) {
      final h = k * (.5 + .2 * sin(time * 12 + f * 2));
      final fo = base - Offset((f - 1) * k * .2, k * .6);
      c.drawOval(Rect.fromCenter(center: fo - Offset(0, h / 2), width: k * .3, height: h), Paint()
        ..shader = const LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: [Color(0xFFFDE047), Color(0xFFF97316), Color(0x00DC2626)]).createShader(Rect.fromCenter(center: fo - Offset(0, h / 2), width: k * .3, height: h)));
    }
  }

  void _ring(Canvas c, Offset o, double r, double k, int seed) {
    c.drawLine(o - Offset(0, r), o - Offset(0, r + k * 3), Paint()
      ..color = Colors.white38
      ..strokeWidth = 1.5);
    c.drawCircle(o, r, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = k * .35
      ..color = const Color(0xFFF97316).withValues(alpha: .5)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, k * .25));
    c.drawCircle(o, r, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = k * .12
      ..color = const Color(0xFFFDE047));
    // llamitas alrededor
    for (var i = 0; i < 12; i++) {
      final a = i * pi / 6 + time * .5;
      final p = o + Offset(cos(a), sin(a)) * r;
      final fl = k * (.12 + .06 * sin(time * 14 + i + seed));
      c.drawCircle(p, fl, Paint()..color = const Color(0xFFFB923C));
    }
  }

  void _clown(Canvas c, Offset base, double k, Color col, double wheel, bool falling) {
    // rueda con rayos que giran
    final wc = base - Offset(0, k * .38);
    c.drawCircle(wc, k * .38, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = k * .09
      ..color = const Color(0xFF1F2937));
    for (var i = 0; i < 4; i++) {
      final a = wheel + i * pi / 4;
      c.drawLine(wc - Offset(cos(a), sin(a)) * k * .34, wc + Offset(cos(a), sin(a)) * k * .34, Paint()
        ..color = const Color(0xFF9CA3AF)
        ..strokeWidth = k * .04);
    }
    c.drawLine(wc, wc - Offset(0, k * .5), Paint()
      ..color = const Color(0xFF9CA3AF)
      ..strokeWidth = k * .07);
    final body = wc - Offset(0, k * .9);
    c.save();
    c.translate(body.dx, body.dy);
    if (falling) c.rotate(sin(time * 20) * .5);
    glassBox(c, Rect.fromCenter(center: Offset.zero, width: k * .6, height: k * .7), col, radius: .4, glow: true, shine: .25);
    // botones de payaso
    for (var b = 0; b < 2; b++) {
      c.drawCircle(Offset(0, -k * .1 + b * k * .22), k * .05, Paint()..color = Colors.white);
    }
    glowBall(c, Offset(0, -k * .58), k * .26, const Color(0xFFFFEDD5), aura: 1.1);
    c.drawCircle(Offset(k * .1, -k * .55), k * .08, Paint()..color = const Color(0xFFEF4444)); // nariz
    c.drawCircle(Offset(k * .02, -k * .65), k * .03, Paint()..color = Colors.black);
    // gorro
    c.drawPath(
        Path()
          ..moveTo(-k * .2, -k * .78)
          ..lineTo(k * .2, -k * .78)
          ..lineTo(k * .05, -k * 1.2)
          ..close(),
        Paint()..color = col);
    glowBall(c, Offset(k * .05, -k * 1.22), k * .06, Colors.white, aura: 1.5);
    // brazos que hacen equilibrio
    final arm = sin(time * 5) * .3;
    for (final s in [-1, 1]) {
      c.drawLine(Offset(s * k * .25, -k * .15), Offset(s * k * .6, -k * (.35 + s * arm * .3)), Paint()
        ..color = col
        ..strokeWidth = k * .09
        ..strokeCap = StrokeCap.round);
    }
    c.restore();
  }
}

class _Obs {
  final int kind; // 0 olla · 1 aro grande · 2 aro chico
  final double x;
  _Obs(this.kind, this.x);
}
