import 'dart:math';

import 'package:flutter/material.dart';

import 'arcade.dart';

/// Base de las carreras: cada uno corre su pista (la misma para todos) y ve a los
/// demás como fantasmas. Gana el que llega primero.
abstract class RaceBase extends Arcade {
  @override
  bool get shared => false;

  /// Largo de la pista.
  double get length;
  double dist = 0; // propio
  double? finishT;
  final Map<String, Map<String, dynamic>> ghosts = {};

  @override
  bool finished(String id) => id == local ? (finishT != null || over) : ghosts[id]?['done'] == true;

  @override
  void setGhost(String id, Map<String, dynamic> g) => ghosts[id] = g;

  double distOf(String id) => id == local ? dist : (ghosts[id]?['d'] as num?)?.toDouble() ?? 0;
  double? timeOf(String id) => id == local ? finishT : (ghosts[id]?['ft'] as num?)?.toDouble();

  @override
  List<(String, int)> ranking() {
    final ids = List.of(players);
    ids.sort((a, b) {
      final ta = timeOf(a), tb = timeOf(b);
      if (ta != null && tb != null) return ta.compareTo(tb);
      if (ta != null) return -1;
      if (tb != null) return 1;
      return distOf(b).compareTo(distOf(a));
    });
    return [for (final id in ids) (id, score[id] ?? 0)];
  }

  /// Llegó: puntos por tiempo (más rápido, más puntos).
  void cross() {
    if (finishT != null) return;
    finishT = time;
    score[local] = (score[local] ?? 0) + max(0, (20000 - time * 120)).round();
    sfx('win', local);
    say('🏁 ¡Llegaste! ${time.toStringAsFixed(1)} s', local);
  }

  String fmtTime(double t) => '${t.toStringAsFixed(1)} s';
}

/// Carrera: autos vistos desde arriba, ruta con curvas, tránsito, monedas y turbo.
class RaceGame extends RaceBase {
  @override
  String get type => 'race';
  @override
  String get title => 'Carrera';
  @override
  double get aspect => 10 / 15;
  @override
  List<Color> get colors => const [Color(0xFF0C0A1D), Color(0xFF1E3A8A), Color(0xFFF43F5E)];
  @override
  String get hint => 'Izquierda / derecha: doblar · Abajo: frenar · Espacio: turbo (3 por carrera)';
  @override
  IconData get iconA => Icons.local_fire_department_rounded;
  @override
  double get length => 1100;

  double x = 0, speed = 0, crashT = 0, turboT = 0, wheel = 0;
  int turbos = 3, coins = 0;
  late List<(double, double, double, int)> traffic; // d inicial, lado, velocidad, color
  late Set<int> taken;
  late List<(double, double)> coinsAt;
  late List<(double, double)> trees;
  late double _p1, _p2;
  static const halfW = 3.4, maxV = 18.0;

  /// Curvas más marcadas: una ondulación amplia y otra más cerrada.
  double center(double d) => sin(d / 34 + _p1) * 4.2 + sin(d / 13 + _p2) * 1.6;

  /// Ancho que se ve de pista (más grande = cámara más alta).
  static const viewW = 16.0;

  @override
  void start(List<String> ids, int seed) {
    players = ids;
    final r = Seeded(seed);
    _p1 = r.next() * 6;
    _p2 = r.next() * 6;
    traffic = [];
    for (var d = 40.0; d < length; d += 14 + r.next() * 22) {
      traffic.add((d, (r.next() * 2 - 1) * (halfW - 1), 8 + r.next() * 8, r.nextInt(5)));
    }
    coinsAt = [for (var d = 30.0; d < length; d += 18 + r.next() * 30) (d, (r.next() * 2 - 1) * (halfW - .8))];
    trees = [for (var d = 0.0; d < length + 40; d += 3 + r.next() * 4) (d, (r.next() < .5 ? -1 : 1) * (halfW + 1.2 + r.next() * 3))];
    taken = {};
    x = center(0);
    dist = 0;
    speed = 0;
    crashT = 0;
    turboT = 0;
    turbos = 3;
    coins = 0;
    finishT = null;
    time = 0;
    over = false;
    for (final p in ids) {
      score[p] = 0;
    }
  }

  /// Coordenada de pantalla (para las chispas).
  double _u(double wx, double d) => viewW / 2 + (wx - (center(dist + 6) * .5 + center(dist) * .5));

  double trafficD(int i) => traffic[i].$1 + traffic[i].$3 * time;

  @override
  void update(double dt) {
    if (finishT != null) return;
    time += dt;
    final p = pad(local);
    turboT = max(0, turboT - dt);
    if (p.takeA() && turbos > 0 && turboT <= 0) {
      turbos--;
      turboT = 2.5;
      sfx('powerup', local);
    }
    final c = center(dist);
    final off = (x - c).abs() > halfW - .4;
    if (crashT > 0) {
      crashT -= dt;
      speed = max(0, speed - 20 * dt);
    } else {
      var target = maxV * (turboT > 0 ? 1.4 : 1);
      if (p.y > .4) target = 5;
      if (off) target = 7;
      speed = lerpD(speed, target, min(1, dt * (target > speed ? .9 : 2.5)));
      wheel = lerpD(wheel, p.x, min(1, dt * 8));
      x += wheel * (5.5 + speed * .15) * dt;
    }
    x = x.clamp(c - halfW - 2.5, c + halfW + 2.5);
    dist += speed * dt;
    if (off && speed > 10 && (time * 10).floor() % 3 == 0) burst(_u(x, dist), -dist, const Color(0xFF65A30D), 2, 2);
    for (var i = 0; i < traffic.length; i++) {
      final td = trafficD(i);
      final tx = center(td) + traffic[i].$2;
      if (crashT <= 0 && (td - dist).abs() < 1.7 && (tx - x).abs() < .95) {
        crashT = 1.2;
        speed = 3;
        x += (x - tx).sign * .6;
        burst(_u(x, dist), -dist, const Color(0xFFFB923C), 30, 6);
        sfx('boom', local);
        say('💥 ¡Choque!', local);
      }
    }
    for (var i = 0; i < coinsAt.length; i++) {
      if (taken.contains(i)) continue;
      final (cd, cx) = coinsAt[i];
      if ((cd - dist).abs() < 1.2 && (center(cd) + cx - x).abs() < .9) {
        taken.add(i);
        coins++;
        score[local] = (score[local] ?? 0) + 100;
        sfx('coin', local);
        burst(_u(x, dist), -dist - .5, const Color(0xFFFDE047), 12, 3);
      }
    }
    if (dist >= length) cross();
  }

  @override
  Map<String, dynamic> ghostOf(String id) => {'x': double.parse(x.toStringAsFixed(2)), 'd': double.parse(dist.toStringAsFixed(1)), 'done': finishT != null, if (finishT != null) 'ft': finishT};

  @override
  String status(String me) => finishT != null
      ? '🏁 ${fmtTime(finishT!)}'
      : '${(speed * 7).round()} km/h · ${max(0, (length - dist)).round()} m · 🔥$turbos';

  @override
  void paint(Canvas c, Size size, String me, String Function(String) name) {
    final k = size.width / viewW;
    final cam = dist;
    double sy(double d) => size.height * .84 - (d - cam) * k;
    // la cámara sigue la ruta un poco más adelante del auto, para ver venir las curvas
    final look = center(cam + 6) * .5 + center(cam) * .5;
    double sx(double wx) => size.width / 2 + (wx - look) * k;
    // pasto con franjas
    c.drawRect(Offset.zero & size, Paint()..color = const Color(0xFF14532D));
    for (var band = (cam / 4).floor() - 6; band < (cam / 4).floor() + 6; band++) {
      if (band.isEven) continue;
      c.drawRect(Rect.fromLTRB(0, sy(band * 4.0 + 4), size.width, sy(band * 4.0)), Paint()..color = const Color(0xFF166534));
    }
    // ruta
    final left = Path(), right = Path();
    final steps = 40;
    final dMin = cam - size.height * .2 / k, dMax = cam + size.height * .9 / k;
    final road = Path();
    for (var i = 0; i <= steps; i++) {
      final d = dMin + (dMax - dMin) * i / steps;
      final pt = Offset(sx(center(d) - halfW), sy(d));
      i == 0 ? road.moveTo(pt.dx, pt.dy) : road.lineTo(pt.dx, pt.dy);
      i == 0 ? left.moveTo(pt.dx, pt.dy) : left.lineTo(pt.dx, pt.dy);
    }
    for (var i = steps; i >= 0; i--) {
      final d = dMin + (dMax - dMin) * i / steps;
      final pt = Offset(sx(center(d) + halfW), sy(d));
      road.lineTo(pt.dx, pt.dy);
      i == steps ? right.moveTo(pt.dx, pt.dy) : right.lineTo(pt.dx, pt.dy);
    }
    road.close();
    c.drawPath(road, Paint()..color = const Color(0xFF374151));
    // cordones rojo y blanco
    for (var d = (dMin / 2).floor() * 2.0; d < dMax; d += 2) {
      final col = (d / 2).floor().isEven ? const Color(0xFFEF4444) : Colors.white;
      for (final s in [-1, 1]) {
        final a = Offset(sx(center(d) + s * halfW), sy(d)), b = Offset(sx(center(d + 2) + s * halfW), sy(d + 2));
        c.drawLine(a, b, Paint()
          ..color = col
          ..strokeWidth = k * .22);
      }
      // líneas de carril
      if ((d / 2).floor().isEven) {
        for (final lane in [-halfW / 3, halfW / 3]) {
          c.drawLine(Offset(sx(center(d) + lane), sy(d)), Offset(sx(center(d + 1.2) + lane), sy(d + 1.2)), Paint()
            ..color = Colors.white.withValues(alpha: .6)
            ..strokeWidth = k * .08);
        }
      }
    }
    // llegada
    if (length > dMin && length < dMax) {
      for (var i = 0; i < 14; i++) {
        for (var j = 0; j < 2; j++) {
          final wx = center(length) - halfW + i * (2 * halfW / 14);
          c.drawRect(Rect.fromLTWH(sx(wx), sy(length + j * .5 + .5), 2 * halfW / 14 * k * .9 + 1, k * .5), Paint()..color = (i + j).isEven ? Colors.white : Colors.black);
        }
      }
    }
    // árboles
    for (final (d, side) in trees) {
      if (d < dMin - 2 || d > dMax + 2) continue;
      final o = Offset(sx(center(d) + side), sy(d));
      c.drawCircle(o + Offset(k * .15, k * .15), k * .55, Paint()..color = Colors.black26);
      glowBall(c, o, k * .5, const Color(0xFF15803D), aura: 1.1);
      glowBall(c, o + Offset(-k * .12, -k * .12), k * .25, const Color(0xFF4ADE80), aura: 1);
    }
    // monedas
    for (var i = 0; i < coinsAt.length; i++) {
      if (taken.contains(i)) continue;
      final (d, cx) = coinsAt[i];
      if (d < dMin || d > dMax) continue;
      final o = Offset(sx(center(d) + cx), sy(d));
      final squash = cos(time * 5 + i).abs();
      c.drawOval(Rect.fromCenter(center: o, width: k * .55 * squash + 2, height: k * .55), Paint()..color = const Color(0xFFFDE047).withValues(alpha: .4)..maskFilter = MaskFilter.blur(BlurStyle.normal, k * .2));
      c.drawOval(Rect.fromCenter(center: o, width: k * .45 * squash + 2, height: k * .45), Paint()..shader = const LinearGradient(colors: [Color(0xFFFEF08A), Color(0xFFEAB308)]).createShader(Rect.fromCircle(center: o, radius: k * .3)));
    }
    // tránsito
    const tc = [Color(0xFF60A5FA), Color(0xFFF97316), Color(0xFFA78BFA), Color(0xFF94A3B8), Color(0xFF2DD4BF)];
    for (var i = 0; i < traffic.length; i++) {
      final d = trafficD(i);
      if (d < dMin - 2 || d > dMax + 2) continue;
      _car(c, Offset(sx(center(d) + traffic[i].$2), sy(d)), k, tc[traffic[i].$4], 0);
    }
    // fantasmas (los otros)
    for (final e in ghosts.entries) {
      final gd = (e.value['d'] as num?)?.toDouble() ?? 0, gx = (e.value['x'] as num?)?.toDouble() ?? 0;
      if (gd < dMin - 2 || gd > dMax + 2) continue;
      final o = Offset(sx(gx), sy(gd));
      c.saveLayer(Rect.fromCircle(center: o, radius: k * 2), Paint()..color = Colors.white.withValues(alpha: .55));
      _car(c, o, k, colorOf(e.key), 0);
      c.restore();
      label(c, name(e.key), o - Offset(0, k * 1.3), k * .38, colorOf(e.key));
    }
    // el mío
    final me0 = Offset(sx(x), sy(dist));
    if (turboT > 0) {
      for (var i = 0; i < 6; i++) {
        final xx = me0.dx + (i - 2.5) * k * .3;
        c.drawLine(Offset(xx, me0.dy + k), Offset(xx, me0.dy + k * (2 + (time * 30 + i) % 2)), Paint()
          ..color = const Color(0xFF67E8F9).withValues(alpha: .6)
          ..strokeWidth = k * .06);
      }
    }
    _car(c, me0, k, colorOf(local), crashT > 0 ? time * 12 : wheel * .25, glow: true);
    fx.paint(c, k, oy: -cam - size.height * .84 / k);
  }

  void _car(Canvas c, Offset o, double k, Color col, double rot, {bool glow = false}) {
    c.save();
    c.translate(o.dx, o.dy);
    c.rotate(rot);
    for (final sx in [-1, 1]) {
      for (final sy in [-1, 1]) {
        c.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(sx * k * .42, sy * k * .45), width: k * .18, height: k * .34), Radius.circular(k * .05)),
            Paint()..color = const Color(0xFF111827));
      }
    }
    glassBox(c, Rect.fromCenter(center: Offset.zero, width: k * .78, height: k * 1.5), col, radius: .3, glow: glow);
    c.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(0, -k * .2), width: k * .56, height: k * .38), Radius.circular(k * .1)),
        Paint()..color = const Color(0xFF0F172A).withValues(alpha: .85));
    c.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(0, k * .42), width: k * .5, height: k * .22), Radius.circular(k * .08)),
        Paint()..color = const Color(0xFF0F172A).withValues(alpha: .7));
    for (final s in [-1, 1]) {
      glowBall(c, Offset(s * k * .25, -k * .74), k * .07, const Color(0xFFFEF9C3), aura: 2.5);
      c.drawCircle(Offset(s * k * .25, k * .74), k * .06, Paint()..color = const Color(0xFFEF4444));
    }
    c.restore();
  }
}
