import 'dart:math';

import 'package:flutter/material.dart';

import 'arcade.dart';
import 'arcade_race.dart';

/// Motos: motocross con rampas. Acelerar calienta el motor (si se pasa, se planta);
/// en el aire hay que inclinar la moto para caer bien. Gana el que llega primero.
class MotoGame extends RaceBase {
  @override
  String get type => 'moto';
  @override
  String get title => 'Motos';
  @override
  double get aspect => 16 / 10;
  @override
  List<Color> get colors => const [Color(0xFF0C1222), Color(0xFF0369A1), Color(0xFFF59E0B)];
  @override
  String get hint => 'Espacio: acelerar · K: turbo (calienta más) · Arriba / abajo en el aire: inclinar';
  @override
  IconData get iconA => Icons.speed_rounded;
  @override
  IconData? get iconB => Icons.local_fire_department_rounded;
  @override
  double get length => 700;

  double x = 0, y = 0, vx = 0, vy = 0, ang = 0, spin = 0, heat = 0, stallT = 0, crashT = 0, wheel = 0;
  bool ground = true;
  late List<_Ramp> ramps;
  late List<(double, double)> mud;

  static const viewW = 18.0;

  @override
  void start(List<String> ids, int seed) {
    players = ids;
    final r = Seeded(seed);
    ramps = [];
    var at = 25.0;
    while (at < length - 20) {
      final big = r.next() < .4;
      final w = big ? 9 + r.next() * 5 : 4 + r.next() * 3;
      ramps.add(_Ramp(at, w, big ? 2.6 + r.next() * 1.2 : 1 + r.next() * .8, r.next() < .3));
      at += w + 10 + r.next() * 20;
    }
    mud = [for (var d = 40.0; d < length - 20; d += 50 + r.next() * 60) (d, 4 + r.next() * 4)];
    x = 0;
    y = 0;
    vx = vy = 0;
    ang = spin = heat = stallT = crashT = 0;
    ground = true;
    dist = 0;
    finishT = null;
    time = 0;
    over = false;
    for (final p in ids) {
      score[p] = 0;
    }
  }

  /// Altura del terreno.
  double groundY(double gx) {
    for (final rp in ramps) {
      if (gx < rp.x || gx > rp.x + rp.w) continue;
      final t = (gx - rp.x) / rp.w;
      if (rp.double_) return rp.h * sin(t * 2 * pi).abs() * .8;
      // subida larga y bajada corta (un salto)
      return t < .7 ? rp.h * t / .7 : rp.h * (1 - (t - .7) / .3);
    }
    return 0;
  }

  double slope(double gx) => atan2(groundY(gx + .2) - groundY(gx - .2), .4);
  bool inMud(double gx) => mud.any((m) => gx > m.$1 && gx < m.$1 + m.$2);

  @override
  void update(double dt) {
    if (finishT != null) return;
    time += dt;
    final p = pad(local);
    heat = max(0, heat - dt * 18);
    if (crashT > 0) {
      crashT -= dt;
      vx = max(0, vx - 15 * dt);
      x += vx * dt;
      if (crashT <= 0) {
        y = groundY(x);
        ang = slope(x);
        ground = true;
      }
      dist = x;
      return;
    }
    if (stallT > 0) stallT -= dt;
    final throttle = stallT <= 0 && (p.a || p.b);
    final turbo = stallT <= 0 && p.b;
    if (throttle) heat += dt * (turbo ? 42 : 16);
    if (heat >= 100) {
      heat = 100;
      stallT = 2.2;
      sfx('bad', local);
      say('🔥 ¡Recalentó el motor!', local);
    }
    final maxV = (turbo ? 21.0 : 15.0) * (inMud(x) && ground ? .45 : 1);
    if (ground) {
      final acc = throttle ? (turbo ? 14.0 : 9.0) : -5.0;
      vx = (vx + acc * dt).clamp(0.0, maxV);
      if (vx > maxV) vx = lerpD(vx, maxV, dt * 4);
      final s = slope(x);
      final nx = x + vx * cos(s) * dt;
      final gy = groundY(nx);
      // al final de una rampa sale volando
      final drop = groundY(x) - gy;
      if (drop > vx * dt * .9 && vx > 6) {
        ground = false;
        vy = vx * sin(slope(x - .8)) * 1.05; // la inclinación de la subida
        spin = 0;
        sfx('jump', local);
      }
      x = nx;
      if (ground) {
        y = gy;
        ang = lerpD(ang, s, min(1, dt * 14));
        if (throttle && (time * 20).floor().isEven) burst(x - .7, -(y + .1), inMud(x) ? const Color(0xFF78350F) : const Color(0xFFD6BC8C), 2, 2);
      }
    } else {
      vy -= 24 * dt;
      x += vx * dt;
      y += vy * dt;
      spin = lerpD(spin, -p.y * 3.4, min(1, dt * 6));
      ang += spin * dt;
      final gy = groundY(x);
      if (y <= gy) {
        // aterrizaje: si la moto está muy torcida respecto del piso, se cae
        final diff = (ang - slope(x)).abs();
        y = gy;
        ground = true;
        if (diff > .75) {
          crashT = 1.6;
          burst(x, -(y + .5), colorOf(local), 34, 6);
          sfx('sunk', local);
          say('💥 ¡Caída!', local);
        } else {
          final airPts = (vx * .6).round() * 10;
          score[local] = (score[local] ?? 0) + airPts + (diff < .2 ? 150 : 0);
          if (diff < .2) say('✨ ¡Aterrizaje perfecto! +150', local);
          sfx('place', local);
          burst(x, -y, const Color(0xFFD6BC8C), 12, 3);
        }
      }
    }
    wheel += vx * dt * 2.4;
    dist = x;
    if (x >= length) cross();
  }

  @override
  Map<String, dynamic> ghostOf(String id) => {
        'x': double.parse(x.toStringAsFixed(2)),
        'y': double.parse(y.toStringAsFixed(2)),
        'a': double.parse(ang.toStringAsFixed(2)),
        'd': double.parse(x.toStringAsFixed(1)),
        'done': finishT != null,
        if (finishT != null) 'ft': finishT,
      };

  @override
  String status(String me) => finishT != null ? '🏁 ${fmtTime(finishT!)}' : '${max(0, (length - x)).round()} m · 🌡${heat.round()}%';

  @override
  void paint(Canvas c, Size size, String me, String Function(String) name) {
    final k = size.width / viewW;
    final cam = x - 5;
    final base = size.height * .78;
    double sx(double wx) => (wx - cam) * k;
    double sy(double wy) => base - wy * k;
    // cielo y sol
    c.drawRect(Offset.zero & size, Paint()..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF0EA5E9), Color(0xFF7DD3FC), Color(0xFFFDE68A)]).createShader(Offset.zero & size));
    glowBall(c, Offset(size.width * .8, size.height * .18), k * 1.1, const Color(0xFFFDE047), aura: 2.4);
    // cerros lejanos (paralaje)
    for (var layer = 0; layer < 2; layer++) {
      final path = Path()..moveTo(0, size.height);
      final off = cam * (layer == 0 ? .1 : .25);
      for (var i = 0; i <= 30; i++) {
        final wx = i * 1.0;
        final hh = (layer == 0 ? 3.4 : 2.2) + sin((wx + off) * .5 + layer) * .8 + sin((wx + off) * 1.3) * .3;
        path.lineTo(i * size.width / 30, base - hh * k - (layer == 0 ? k * 1.5 : 0));
      }
      path
        ..lineTo(size.width, size.height)
        ..close();
      c.drawPath(path, Paint()..color = layer == 0 ? const Color(0xFF65A30D).withValues(alpha: .6) : const Color(0xFF4D7C0F));
    }
    // tribunas con gente
    for (var i = -1; i < 30; i++) {
      final xx = (i * .7 - (cam * .6) % .7) * k;
      final yy = base - k * 2.4 + sin(time * 7 + i) * k * .05;
      c.drawCircle(Offset(xx, yy), k * .18, Paint()..color = [const Color(0xFFF43F5E), const Color(0xFF3B82F6), const Color(0xFFFBBF24), const Color(0xFF10B981)][i.abs() % 4]);
    }
    c.drawRect(Rect.fromLTWH(0, base - k * 2.2, size.width, k * .25), Paint()..color = const Color(0xFF475569));
    // terreno
    final ground0 = Path()..moveTo(0, size.height);
    for (var i = 0; i <= 120; i++) {
      final wx = cam + viewW * i / 120;
      ground0.lineTo(sx(wx), sy(groundY(wx)));
    }
    ground0
      ..lineTo(size.width, size.height)
      ..close();
    c.drawPath(ground0, Paint()..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFB45309), Color(0xFF78350F), Color(0xFF451A03)]).createShader(Rect.fromLTRB(0, base - k * 4, size.width, size.height)));
    // borde de la pista
    final edge = Path();
    for (var i = 0; i <= 120; i++) {
      final wx = cam + viewW * i / 120;
      i == 0 ? edge.moveTo(sx(wx), sy(groundY(wx))) : edge.lineTo(sx(wx), sy(groundY(wx)));
    }
    c.drawPath(edge, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = k * .12
      ..color = const Color(0xFFFDE68A));
    // barro
    for (final (mx, mw) in mud) {
      if (mx + mw < cam || mx > cam + viewW) continue;
      c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTRB(sx(mx), sy(0) - k * .1, sx(mx + mw), sy(0) + k * .25), Radius.circular(k * .2)), Paint()..color = const Color(0xFF3F2A14));
      for (var i = 0; i < 4; i++) {
        c.drawCircle(Offset(sx(mx + mw * (i + .5) / 4), sy(0) + k * .05), k * .08, Paint()..color = const Color(0xFF6B4423));
      }
    }
    // carteles de metros y llegada
    for (var m = (cam / 50).ceil() * 50.0; m < cam + viewW; m += 50) {
      final o = Offset(sx(m), sy(groundY(m)) - k * 1.2);
      c.drawLine(o, o + Offset(0, k * 1.2), Paint()
        ..color = Colors.white
        ..strokeWidth = 2);
      glassBox(c, Rect.fromCenter(center: o, width: k * 1.3, height: k * .6), const Color(0xFF1D4ED8), radius: .2, glow: false);
      label(c, '${m.round()}', o, k * .35, Colors.white);
    }
    if (length - cam < viewW + 1) {
      final fx0 = sx(length);
      for (var i = 0; i < 2; i++) {
        c.drawLine(Offset(fx0 + i * k * 3, sy(0)), Offset(fx0 + i * k * 3, sy(0) - k * 3.5), Paint()
          ..color = Colors.white
          ..strokeWidth = k * .12);
      }
      for (var i = 0; i < 12; i++) {
        c.drawRect(Rect.fromLTWH(fx0 + i * k * .25, sy(0) - k * 3.5, k * .25, k * .5), Paint()..color = i.isEven ? Colors.white : Colors.black);
      }
    }
    // fantasmas
    for (final e in ghosts.entries) {
      final gx = (e.value['x'] as num?)?.toDouble() ?? 0, gy = (e.value['y'] as num?)?.toDouble() ?? 0, ga = (e.value['a'] as num?)?.toDouble() ?? 0;
      if (gx < cam - 2 || gx > cam + viewW + 2) {
        label(c, '${gx > cam ? '▶' : '◀'} ${name(e.key)}', Offset(gx > cam ? size.width - k * 2 : k * 2, k * .7), k * .4, colorOf(e.key));
        continue;
      }
      c.saveLayer(Offset.zero & size, Paint()..color = Colors.white.withValues(alpha: .5));
      _bike(c, Offset(sx(gx), sy(gy)), k, ga, colorOf(e.key), gx * 2.4);
      c.restore();
      label(c, name(e.key), Offset(sx(gx), sy(gy) - k * 2.2), k * .38, colorOf(e.key));
    }
    if (crashT <= 0 || (time * 10).floor().isEven) _bike(c, Offset(sx(x), sy(y)), k, crashT > 0 ? ang + time * 8 : ang, colorOf(local), wheel);
    fx.paint(c, k, ox: cam, oy: -base / k);
    // termómetro del motor
    final hr = Rect.fromLTWH(k * .4, k * .4, k * 3, k * .35);
    c.drawRRect(RRect.fromRectAndRadius(hr, Radius.circular(k * .15)), Paint()..color = Colors.black38);
    c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(hr.left, hr.top, hr.width * heat / 100, hr.height), Radius.circular(k * .15)),
        Paint()..color = Color.lerp(const Color(0xFF22C55E), const Color(0xFFEF4444), heat / 100)!);
    if (stallT > 0) label(c, '🔥 RECALENTADO', hr.center + Offset(0, k * .6), k * .4, const Color(0xFFFCA5A5));
  }

  void _bike(Canvas c, Offset o, double k, double a, Color col, double wheelA) {
    c.save();
    c.translate(o.dx, o.dy);
    c.rotate(-a);
    for (final wx in [-.65, .65]) {
      final wc = Offset(wx * k, -k * .38);
      c.drawCircle(wc, k * .38, Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = k * .12
        ..color = const Color(0xFF111827));
      for (var i = 0; i < 3; i++) {
        final ra = wheelA + i * pi / 3;
        c.drawLine(wc - Offset(cos(ra), sin(ra)) * k * .3, wc + Offset(cos(ra), sin(ra)) * k * .3, Paint()
          ..color = const Color(0xFF9CA3AF)
          ..strokeWidth = k * .035);
      }
    }
    // cuadro
    final frame = Path()
      ..moveTo(-k * .65, -k * .38)
      ..lineTo(-k * .1, -k * .85)
      ..lineTo(k * .45, -k * .8)
      ..lineTo(k * .65, -k * .38);
    c.drawPath(frame, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = k * .1
      ..strokeCap = StrokeCap.round
      ..color = col);
    glassBox(c, Rect.fromCenter(center: Offset(k * .05, -k * .75), width: k * .8, height: k * .3), col, radius: .4, glow: true, shine: .3);
    // piloto
    glassBox(c, Rect.fromCenter(center: Offset(-k * .05, -k * 1.15), width: k * .35, height: k * .55), const Color(0xFF1F2937), radius: .4, glow: false, shine: .2);
    glowBall(c, Offset(k * .05, -k * 1.55), k * .2, col, aura: 1.2);
    c.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(k * .15, -k * 1.55), width: k * .18, height: k * .1), Radius.circular(k * .04)), Paint()..color = const Color(0xFF0F172A));
    c.drawLine(Offset(k * .05, -k * 1.15), Offset(k * .45, -k * .95), Paint()
      ..color = const Color(0xFF1F2937)
      ..strokeWidth = k * .08
      ..strokeCap = StrokeCap.round);
    c.restore();
  }
}

class _Ramp {
  final double x, w, h;
  final bool double_;
  _Ramp(this.x, this.w, this.h, this.double_);
}
