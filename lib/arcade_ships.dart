import 'dart:math';

import 'package:flutter/material.dart';

import 'arcade.dart';

/// Naves: de 1 a 4 contra oleadas de bichos espaciales que se mueven en formación
/// y se tiran en picada. Disparo doble con la mejora.
class ShipsGame extends Arcade {
  @override
  String get type => 'ship';
  @override
  String get title => 'Naves';
  @override
  bool get shared => true;
  @override
  double get aspect => W / H;
  @override
  List<Color> get colors => const [Color(0xFF02010A), Color(0xFF1E1B4B), Color(0xFF22D3EE)];
  @override
  String get hint => 'Flechas o W A S D: mover · Espacio: disparar (mantené apretado)';
  @override
  IconData get iconA => Icons.bolt_rounded;

  static const W = 16.0, H = 22.0;
  final List<_Ship> ships = [];
  final List<_Alien> aliens = [];
  final List<_Shot> shots = [];
  final List<_Power> powers = [];
  int wave = 0;
  double _diveT = 2, _waveT = 0, _sway = 0;
  late Seeded _r;
  late final List<(double, double, double)> _stars = [
    for (var i = 0; i < 90; i++) (Random(i).nextDouble() * W, Random(i * 7 + 1).nextDouble() * H, .3 + Random(i * 3 + 2).nextDouble())
  ];

  @override
  void start(List<String> ids, int seed) {
    players = ids;
    _r = Seeded(seed);
    over = false;
    time = 0;
    wave = 0;
    ships.clear();
    shots.clear();
    powers.clear();
    for (var i = 0; i < ids.length; i++) {
      ships.add(_Ship(ids[i], W * (i + 1) / (ids.length + 1), H - 2));
      score[ids[i]] = 0;
      lives[ids[i]] = 3;
    }
    _nextWave();
  }

  void _nextWave() {
    wave++;
    aliens.clear();
    final rows = min(5, 3 + wave ~/ 2);
    for (var r = 0; r < rows; r++) {
      for (var c = 0; c < 8; c++) {
        aliens.add(_Alien(2.2 + c * 1.6, 2.5 + r * 1.4, r == 0 ? 3 : (r < 3 ? 2 : 1))..x = W / 2..y = -2.0 - r);
      }
    }
    _waveT = 2;
    if (wave > 1) {
      say('🚀 Oleada $wave');
      sfx('powerup');
    }
  }

  @override
  void update(double dt) {
    if (over) return;
    time += dt;
    _sway = sin(time * .8) * 1.4;
    for (final s in ships) {
      s.shield = max(0, s.shield - dt);
      s.cool = max(0, s.cool - dt);
      s.double_ = max(0, s.double_ - dt);
      if (s.dead > 0) {
        s.dead -= dt;
        if (s.dead <= 0 && (lives[s.id] ?? 0) > 0) {
          s.x = W / 2;
          s.y = H - 2;
          s.shield = 3;
        }
        continue;
      }
      if ((lives[s.id] ?? 0) <= 0) continue;
      final p = pad(s.id);
      s.vx = lerpD(s.vx, p.x * 9, min(1, dt * 10));
      s.x = (s.x + s.vx * dt).clamp(.8, W - .8);
      s.y = (s.y + p.y * 6 * dt).clamp(H * .62, H - 1);
      if ((p.a || p.takeA()) && s.cool <= 0) {
        s.cool = .22;
        if (s.double_ > 0) {
          shots.add(_Shot(s.x - .35, s.y - .6, -16, s.id));
          shots.add(_Shot(s.x + .35, s.y - .6, -16, s.id));
        } else {
          shots.add(_Shot(s.x, s.y - .7, -16, s.id));
        }
        sfx('shoot', s.id);
      }
    }
    // bichos: entran a su lugar, se balancean y algunos bajan en picada
    _waveT = max(0, _waveT - dt);
    _diveT -= dt;
    final speedUp = 1 + wave * .06;
    if (_diveT <= 0 && aliens.isNotEmpty) {
      _diveT = max(1.6, 3.6 - wave * .2);
      final idle = aliens.where((a) => !a.diving).toList();
      if (idle.isNotEmpty) {
        final a = idle[_r.nextInt(idle.length)];
        a.diving = true;
        a.dt = 0;
        a.sx = a.x;
        a.sy = a.y;
        final alive = ships.where((s) => s.dead <= 0 && (lives[s.id] ?? 0) > 0).toList();
        a.tx = alive.isEmpty ? W / 2 : alive[_r.nextInt(alive.length)].x;
      }
    }
    for (final a in aliens) {
      a.flap += dt;
      if (a.diving) {
        a.dt += dt * speedUp * .26;
        final t = a.dt;
        // curva: sale para el costado, baja hacia la nave y vuelve por arriba
        a.x = a.sx + sin(t * pi * 1.5) * 3 + (a.tx - a.sx) * min(1, t);
        a.y = a.sy + t * (H + 4);
        if (_r.next() < dt * .6 && a.y < H - 5) shots.add(_Shot(a.x, a.y + .5, 6.5 + wave * .3, ''));
        if (a.y > H + 1) {
          a.diving = false;
          a.y = -1;
        }
      } else {
        final tx = a.hx + _sway, ty = a.hy + sin(time * 2 + a.hx) * .15;
        a.x = lerpD(a.x, tx, min(1, dt * 3));
        a.y = lerpD(a.y, ty, min(1, dt * 3));
        if (_waveT <= 0 && _r.next() < dt * .025 * speedUp) shots.add(_Shot(a.x, a.y + .5, 6, ''));
      }
    }
    for (final sh in List.of(shots)) {
      sh.y += sh.vy * dt;
      if (sh.y < -1 || sh.y > H + 1) {
        shots.remove(sh);
        continue;
      }
      if (sh.owner.isNotEmpty) {
        final a = aliens.where((a) => (a.x - sh.x).abs() < .6 && (a.y - sh.y).abs() < .5).firstOrNull;
        if (a != null) {
          shots.remove(sh);
          a.hp--;
          if (a.hp <= 0) {
            aliens.remove(a);
            score[sh.owner] = (score[sh.owner] ?? 0) + (a.diving ? 2 : 1) * 50 * a.kind;
            burst(a.x, a.y, _alienColor(a.kind), 24, 5);
            sfx('boom');
            if (_r.next() < .08) powers.add(_Power(a.x, a.y));
          } else {
            burst(a.x, a.y, Colors.white, 6, 2);
            sfx('hit');
          }
        }
      } else {
        for (final s in ships) {
          if (s.dead > 0 || s.shield > 0 || (lives[s.id] ?? 0) <= 0) continue;
          if ((s.x - sh.x).abs() < .55 && (s.y - sh.y).abs() < .6) {
            shots.remove(sh);
            _lose(s);
            break;
          }
        }
      }
    }
    // choque con un bicho en picada
    for (final s in ships) {
      if (s.dead > 0 || s.shield > 0 || (lives[s.id] ?? 0) <= 0) continue;
      final a = aliens.where((a) => (a.x - s.x).abs() < .8 && (a.y - s.y).abs() < .8).firstOrNull;
      if (a != null) {
        aliens.remove(a);
        burst(a.x, a.y, _alienColor(a.kind), 20, 4);
        _lose(s);
      }
    }
    for (final p in List.of(powers)) {
      p.y += 3 * dt;
      if (p.y > H) powers.remove(p);
      final s = ships.where((s) => s.dead <= 0 && (s.x - p.x).abs() < .9 && (s.y - p.y).abs() < .9).firstOrNull;
      if (s != null) {
        powers.remove(p);
        s.double_ = 12;
        sfx('powerup', s.id);
        say('⚡ ¡Disparo doble!', s.id);
      }
    }
    if (aliens.isEmpty) _nextWave();
    if (ships.every((s) => (lives[s.id] ?? 0) <= 0)) {
      over = true;
      sfx('lose');
    }
  }

  void _lose(_Ship s) {
    lives[s.id] = (lives[s.id] ?? 1) - 1;
    s.dead = 1.5;
    burst(s.x, s.y, colorOf(s.id), 40, 6);
    sfx('sunk');
    say(lives[s.id]! > 0 ? '💥 ¡Te dieron!' : '💀 Sin naves', s.id);
  }

  Color _alienColor(int k) => switch (k) { 3 => const Color(0xFFF472B6), 2 => const Color(0xFF4ADE80), _ => const Color(0xFF60A5FA) };

  @override
  String status(String me) => 'Oleada $wave';

  // ---------------- red ----------------
  @override
  Map<String, dynamic> snapshot() => {
        'S': [for (final s in ships) [s.id, (s.x * 100).round(), (s.y * 100).round(), (s.vx * 10).round(), s.dead > 0 ? 1 : 0, s.shield > 0 ? 1 : 0, s.double_ > 0 ? 1 : 0]],
        'A': [for (final a in aliens) [(a.x * 100).round(), (a.y * 100).round(), a.kind, a.diving ? 1 : 0]],
        'X': [for (final s in shots) [(s.x * 100).round(), (s.y * 100).round(), (s.vy * 10).round(), s.owner.isEmpty ? 0 : 1]],
        'W': [for (final p in powers) [(p.x * 100).round(), (p.y * 100).round()]],
        'wv': wave,
        'sc': score,
        'li': lives,
      };

  @override
  void apply(Map<String, dynamic> s) {
    ships
      ..clear()
      ..addAll([
        for (final e in (s['S'] as List))
          () {
            final l = e as List;
            return _Ship('${l[0]}', (l[1] as num) / 100, (l[2] as num) / 100)
              ..vx = (l[3] as num) / 10
              ..dead = l[4] == 1 ? 1 : 0
              ..shield = l[5] == 1 ? 1 : 0
              ..double_ = l[6] == 1 ? 1 : 0;
          }()
      ]);
    players = [for (final sh in ships) sh.id];
    aliens
      ..clear()
      ..addAll([
        for (final e in (s['A'] as List))
          () {
            final l = e as List;
            return _Alien(0, 0, (l[2] as num).toInt())
              ..x = (l[0] as num) / 100
              ..y = (l[1] as num) / 100
              ..diving = l[3] == 1;
          }()
      ]);
    shots
      ..clear()
      ..addAll([
        for (final e in (s['X'] as List))
          () {
            final l = e as List;
            return _Shot((l[0] as num) / 100, (l[1] as num) / 100, (l[2] as num) / 10, l[3] == 1 ? 'p' : '');
          }()
      ]);
    powers
      ..clear()
      ..addAll([for (final e in (s['W'] as List)) _Power(((e as List)[0] as num) / 100, (e[1] as num) / 100)]);
    wave = (s['wv'] as num).toInt();
    (s['sc'] as Map).forEach((k, v) => score['$k'] = (v as num).toInt());
    (s['li'] as Map).forEach((k, v) => lives['$k'] = (v as num).toInt());
  }

  @override
  void guestStep(double dt) {
    time += dt;
    for (final s in shots) {
      s.y += s.vy * dt;
    }
    for (final s in ships) {
      s.x = (s.x + s.vx * dt).clamp(.8, W - .8);
    }
    for (final a in aliens) {
      a.flap += dt;
    }
  }

  // ---------------- dibujo ----------------
  @override
  void paint(Canvas c, Size size, String me, String Function(String) name) {
    final k = size.width / W;
    c.drawRect(Offset.zero & size, Paint()..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF02010A), Color(0xFF1E1B4B), Color(0xFF0F172A)]).createShader(Offset.zero & size));
    // nebulosa
    c.drawCircle(Offset(size.width * .3, size.height * .3), size.width * .5, Paint()
      ..color = const Color(0xFF7C3AED).withValues(alpha: .12)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, size.width * .2));
    c.drawCircle(Offset(size.width * .8, size.height * .6), size.width * .4, Paint()
      ..color = const Color(0xFF0EA5E9).withValues(alpha: .1)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, size.width * .2));
    // estrellas que pasan (tres velocidades)
    for (final (x, y, z) in _stars) {
      final yy = (y + time * z * 4) % H;
      c.drawCircle(Offset(x * k, yy * k), z * k * .06, Paint()..color = Colors.white.withValues(alpha: .3 + .5 * z));
    }
    for (final p in powers) {
      final r = Rect.fromCenter(center: Offset(p.x * k, p.y * k), width: k * .8, height: k * .8);
      glassBox(c, r, const Color(0xFFFDE047), radius: .5);
      label(c, '⚡', r.center, k * .45, Colors.white);
    }
    for (final a in aliens) {
      _alien(c, a, k);
    }
    for (final s in shots) {
      final o = Offset(s.x * k, s.y * k);
      final col = s.owner.isEmpty ? const Color(0xFFF87171) : const Color(0xFF67E8F9);
      c.drawLine(o, o + Offset(0, k * .6 * s.vy.sign * -1), Paint()
        ..color = col
        ..strokeWidth = k * .14
        ..strokeCap = StrokeCap.round
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, k * .1));
      c.drawLine(o, o + Offset(0, k * .5 * s.vy.sign * -1), Paint()
        ..color = Colors.white
        ..strokeWidth = k * .05
        ..strokeCap = StrokeCap.round);
    }
    for (final s in ships) {
      if (s.dead > 0 || (lives[s.id] ?? 0) <= 0) continue;
      _ship(c, s, k, name);
    }
    fx.paint(c, k);
  }

  void _ship(Canvas c, _Ship s, double k, String Function(String) name) {
    final o = Offset(s.x * k, s.y * k);
    final color = colorOf(s.id);
    final tilt = (s.vx / 9).clamp(-1.0, 1.0) * .25;
    c.save();
    c.translate(o.dx, o.dy);
    c.rotate(tilt);
    // fuego del motor
    final flame = .5 + .25 * sin(time * 40);
    c.drawOval(Rect.fromCenter(center: Offset(0, k * (.55 + flame * .2)), width: k * .3, height: k * (.5 + flame * .3)), Paint()
      ..shader = const RadialGradient(colors: [Colors.white, Color(0xFF67E8F9), Colors.transparent]).createShader(Rect.fromCircle(center: Offset(0, k * .7), radius: k * .4)));
    final body = Path()
      ..moveTo(0, -k * .7)
      ..lineTo(k * .55, k * .45)
      ..lineTo(k * .15, k * .3)
      ..lineTo(0, k * .5)
      ..lineTo(-k * .15, k * .3)
      ..lineTo(-k * .55, k * .45)
      ..close();
    c.drawPath(body, Paint()
      ..color = color.withValues(alpha: .6)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, k * .25));
    c.drawPath(body, Paint()..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.white, color, Color.lerp(color, Colors.black, .4)!]).createShader(Rect.fromCircle(center: Offset.zero, radius: k * .7)));
    glowBall(c, Offset(0, -k * .12), k * .12, const Color(0xFF38BDF8), aura: 1.4);
    c.restore();
    if (s.shield > 0 && (time * 8).floor().isEven) {
      c.drawCircle(o, k * .85, Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = k * .06
        ..color = const Color(0xFF67E8F9));
    }
    if (s.double_ > 0) glowBall(c, o + Offset(0, k * .8), k * .06, const Color(0xFFFDE047));
    if (players.length > 1) label(c, name(s.id), o + Offset(0, k * 1.15), k * .34, color);
  }

  void _alien(Canvas c, _Alien a, double k) {
    final o = Offset(a.x * k, a.y * k);
    final color = _alienColor(a.kind);
    final flap = sin(a.flap * 10) * .3;
    // alas
    for (final s in [-1, 1]) {
      c.save();
      c.translate(o.dx + s * k * .25, o.dy);
      c.rotate(s * (flap + .3));
      c.drawOval(Rect.fromCenter(center: Offset(s * k * .25, 0), width: k * .5, height: k * .22), Paint()..color = color.withValues(alpha: .75));
      c.restore();
    }
    glowBall(c, o, k * .3, color, aura: 1.5);
    // ojos
    for (final s in [-1, 1]) {
      c.drawCircle(o + Offset(s * k * .11, -k * .04), k * .08, Paint()..color = Colors.white);
      c.drawCircle(o + Offset(s * k * .11, -k * .02), k * .04, Paint()..color = const Color(0xFF111827));
    }
    // antenitas
    for (final s in [-1, 1]) {
      c.drawLine(o + Offset(s * k * .1, -k * .26), o + Offset(s * k * .2, -k * .48), Paint()
        ..color = color
        ..strokeWidth = k * .04);
      glowBall(c, o + Offset(s * k * .2, -k * .5), k * .05, Colors.white, aura: 2);
    }
    if (a.hp > 1) c.drawCircle(o, k * .4, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = k * .04
      ..color = Colors.white54);
  }
}

class _Ship {
  final String id;
  double x, y, vx = 0, cool = 0, shield = 2, dead = 0, double_ = 0;
  _Ship(this.id, this.x, this.y);
}

class _Alien {
  final double hx, hy;
  final int kind;
  int hp;
  double x = 0, y = 0, flap = 0, dt = 0, sx = 0, sy = 0, tx = 0;
  bool diving = false;
  _Alien(this.hx, this.hy, this.kind) : hp = kind == 3 ? 2 : 1;
}

class _Shot {
  double x, y;
  final double vy;
  final String owner;
  _Shot(this.x, this.y, this.vy, this.owner);
}

class _Power {
  double x, y;
  _Power(this.x, this.y);
}
