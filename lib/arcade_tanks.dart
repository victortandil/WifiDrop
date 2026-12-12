import 'dart:math';

import 'package:flutter/material.dart';

import 'arcade.dart';

/// Tanques: de 1 a 4 defienden el núcleo contra oleadas de tanques enemigos.
/// Ladrillos que se rompen, acero, agua y arbustos. Mejoras al voltear a los que brillan.
class TanksGame extends Arcade {
  @override
  String get type => 'tank';
  @override
  String get title => 'Tanques';
  @override
  bool get shared => true;
  @override
  double get aspect => 1;
  @override
  List<Color> get colors => const [Color(0xFF0B1410), Color(0xFF14532D), Color(0xFF84CC16)];
  @override
  String get hint => 'Flechas o W A S D: mover · Espacio: disparar';
  @override
  IconData get iconA => Icons.gps_fixed_rounded;

  static const n = 13;
  // 0 vacío · 1 ladrillo · 2 acero · 3 agua · 4 arbusto · 5 núcleo · 6 núcleo roto
  List<int> tiles = List.filled(n * n, 0);
  List<int> hp = List.filled(n * n, 0);
  final List<_Tank> tanks = [];
  final List<_Bullet> bullets = [];
  final List<_Power> powers = [];
  int level = 1, remaining = 0, _nextId = 0, _killed = 0;
  double _spawnT = 0, freezeT = 0, _levelT = 0;
  late Seeded _r;
  late int _seed;

  static const _playerSpawns = [(4.5, 12.5), (8.5, 12.5), (2.5, 12.5), (10.5, 12.5)];
  static const _enemySpawns = [(.5, .5), (6.5, .5), (12.5, .5)];

  @override
  void start(List<String> ids, int seed) {
    players = ids;
    over = false;
    time = 0;
    level = 1;
    _seed = seed;
    for (final p in ids) {
      score[p] = 0;
      lives[p] = 3;
    }
    _newLevel();
  }

  void _newLevel() {
    _r = Seeded(_seed + level * 7919);
    tiles = List.filled(n * n, 0);
    hp = List.filled(n * n, 0);
    for (var y = 1; y < 11; y++) {
      for (var x = 0; x < 7; x++) {
        final v = _r.next();
        int t = 0;
        if (v < .30) {
          t = 1;
        } else if (v < .35) {
          t = 2;
        } else if (v < .39) {
          t = 3;
        } else if (v < .47) {
          t = 4;
        }
        // columnas de paso para que siempre se pueda llegar
        if (x == 2 || (x == 6 && y < 4)) t = t == 1 || t == 4 ? t : 0;
        _set(x, y, t);
        _set(n - 1 - x, y, t);
      }
    }
    for (var x = 0; x < n; x++) {
      _set(x, 0, 0);
      _set(x, 12, 0);
    }
    for (final (x, y) in [(5, 11), (6, 11), (7, 11), (5, 12), (7, 12)]) {
      _set(x, y, 1);
    }
    for (final (x, y) in [(4, 11), (8, 11), (2, 11), (10, 11)]) {
      _set(x, y, 0);
    }
    _set(6, 12, 5);
    tanks.removeWhere((t) => !t.player);
    bullets.clear();
    powers.clear();
    remaining = 12 + 4 * players.length + level * 2;
    _killed = 0;
    _spawnT = 1;
    freezeT = 0;
    for (final p in players) {
      if ((lives[p] ?? 0) > 0) _spawnPlayer(p);
    }
  }

  void _set(int x, int y, int t) {
    tiles[y * n + x] = t;
    hp[y * n + x] = t == 1 ? 2 : 0;
  }

  int _tile(int x, int y) => x < 0 || y < 0 || x >= n || y >= n ? 2 : tiles[y * n + x];

  void _spawnPlayer(String p) {
    tanks.removeWhere((t) => t.owner == p);
    final i = max(0, players.indexOf(p)) % 4;
    final s = _playerSpawns[i];
    tanks.add(_Tank(_nextId++, s.$1, s.$2, true, p)
      ..dir = (0, -1)
      ..shield = 3
      ..speed = 3.4);
  }

  bool _blocked(_Tank t, double x, double y) {
    const h = .44;
    for (final (cx, cy) in [(x - h, y - h), (x + h, y - h), (x - h, y + h), (x + h, y + h)]) {
      final tt = _tile(cx.floor(), cy.floor());
      if (cx < 0 || cy < 0 || cx >= n || cy >= n || tt == 1 || tt == 2 || tt == 3 || tt == 5 || tt == 6) return true;
    }
    for (final o in tanks) {
      if (o == t || o.spawnT > 0) continue;
      if ((o.x - x).abs() < .88 && (o.y - y).abs() < .88 && ((o.x - t.x).abs() >= .88 || (o.y - t.y).abs() >= .88)) return true;
    }
    return false;
  }

  void _drive(_Tank t, (int, int) d, double dt) {
    if (d == (0, 0)) {
      t.moving = false;
      return;
    }
    if (d.$1 != 0 && t.dir.$1 == 0 || d.$2 != 0 && t.dir.$2 == 0) {
      // al doblar, se acomoda a la grilla de medias casillas
      if (d.$1 != 0) t.y = (t.y * 2).round() / 2;
      if (d.$2 != 0) t.x = (t.x * 2).round() / 2;
    }
    t.dir = d;
    final nx = t.x + d.$1 * t.speed * dt, ny = t.y + d.$2 * t.speed * dt;
    if (!_blocked(t, nx, ny)) {
      t.x = nx;
      t.y = ny;
      t.moving = true;
    } else {
      t.moving = false;
      t.stuck += dt;
    }
  }

  void _fire(_Tank t) {
    final mine = bullets.where((b) => b.owner == t.id).length;
    if (t.cool > 0 || mine >= (t.stars >= 2 ? 2 : 1)) return;
    t.cool = t.player ? .25 : .9;
    bullets.add(_Bullet(t.x + t.dir.$1 * .5, t.y + t.dir.$2 * .5, t.dir, t.id, t.player, t.stars >= 1 || !t.player && t.kind == 2 ? 11 : 8, t.stars >= 3));
    if (t.player) sfx('shoot', t.owner);
  }

  @override
  void update(double dt) {
    if (over) return;
    time += dt;
    freezeT = max(0, freezeT - dt);
    if (_levelT > 0) {
      _levelT -= dt;
      if (_levelT <= 0) {
        level++;
        say('🛡 ¡Nivel $level!');
        sfx('powerup');
        _newLevel();
      }
      return;
    }
    // aparecen enemigos
    final active = tanks.where((t) => !t.player).length;
    _spawnT -= dt;
    if (remaining > 0 && active < 3 + players.length && _spawnT <= 0) {
      final s = _enemySpawns[_r.nextInt(3)];
      if (!tanks.any((t) => (t.x - s.$1).abs() < 1 && (t.y - s.$2).abs() < 1)) {
        final kind = level >= 2 && _r.next() < .25 ? 2 : (level >= 3 && _r.next() < .2 ? 3 : 1);
        tanks.add(_Tank(_nextId++, s.$1, s.$2, false, '')
          ..kind = kind
          ..hp = kind == 3 ? 3 : 1
          ..speed = kind == 2 ? 3.6 : (kind == 3 ? 1.8 : 2.4)
          ..bonus = (_killed + active) % 4 == 3
          ..spawnT = 1
          ..dir = (0, 1));
        remaining--;
      }
      _spawnT = max(1.2, 2.8 - level * .2);
    }
    for (final t in List.of(tanks)) {
      t.cool = max(0, t.cool - dt);
      t.shield = max(0, t.shield - dt);
      t.stun = max(0, t.stun - dt);
      if (t.spawnT > 0) {
        t.spawnT -= dt;
        continue;
      }
      if (t.player) {
        final p = pad(t.owner);
        if (t.stun > 0) continue;
        _drive(t, p.dir4, dt);
        if (p.takeA() || p.a) _fire(t);
      } else {
        if (freezeT > 0) continue;
        t.think -= dt;
        if (t.think <= 0 || t.stuck > .3) {
          t.stuck = 0;
          t.think = .6 + _r.next() * 1.6;
          final v = _r.next();
          final target = tanks.where((o) => o.player).firstOrNull;
          if (v < .4) {
            t.ai = (0, 1);
          } else if (v < .7 && target != null) {
            t.ai = (target.x - t.x).abs() > (target.y - t.y).abs() ? ((target.x > t.x ? 1 : -1), 0) : (0, target.y > t.y ? 1 : -1);
          } else {
            t.ai = [(1, 0), (-1, 0), (0, 1), (0, -1)][_r.nextInt(4)];
          }
        }
        _drive(t, t.ai, dt);
        if (_r.next() < dt * .9) _fire(t);
      }
    }
    _moveBullets(dt);
    // mejoras
    for (final pw in List.of(powers)) {
      pw.t += dt;
      if (pw.t > 12) powers.remove(pw);
      final t = tanks.where((t) => t.player && t.spawnT <= 0 && (t.x - pw.x).abs() < .9 && (t.y - pw.y).abs() < .9).firstOrNull;
      if (t == null) continue;
      powers.remove(pw);
      score[t.owner] = (score[t.owner] ?? 0) + 500;
      sfx('powerup');
      switch (pw.kind) {
        case 0:
          t.stars = min(3, t.stars + 1);
          say('⭐ Disparo mejorado', t.owner);
        case 1:
          t.shield = 8;
          say('🛡 Escudo', t.owner);
        case 2:
          freezeT = 8;
          say('⏱ ¡Enemigos congelados!');
        case 3:
          for (final e in tanks.where((e) => !e.player).toList()) {
            _destroy(e, t.owner);
          }
          say('💣 ¡Bomba!');
        default:
          lives[t.owner] = (lives[t.owner] ?? 0) + 1;
          say('❤ Vida extra', t.owner);
      }
    }
    // jugadores que reaparecen
    for (final p in players) {
      final t = tanks.where((t) => t.owner == p).firstOrNull;
      if (t == null && (lives[p] ?? 0) > 0) {
        final w = _respawnWait[p] = (_respawnWait[p] ?? 1.5) - dt;
        if (w <= 0) {
          _respawnWait.remove(p);
          _spawnPlayer(p);
        }
      }
    }
    if (players.every((p) => (lives[p] ?? 0) <= 0 && !tanks.any((t) => t.owner == p))) _gameOver('Se acabaron los tanques');
    if (remaining <= 0 && !tanks.any((t) => !t.player) && _levelT <= 0) {
      _levelT = 3;
      sfx('win');
      say('✨ ¡Oleada superada!');
    }
  }

  final Map<String, double> _respawnWait = {};

  void _gameOver(String why) {
    if (over) return;
    over = true;
    say(why);
    sfx('sunk');
  }

  void _moveBullets(double dt) {
    for (final b in List.of(bullets)) {
      final steps = 3;
      for (var s = 0; s < steps && bullets.contains(b); s++) {
        b.x += b.d.$1 * b.speed * dt / steps;
        b.y += b.d.$2 * b.speed * dt / steps;
        if (b.x < 0 || b.y < 0 || b.x >= n || b.y >= n) {
          bullets.remove(b);
          burst(b.x.clamp(0, n.toDouble()), b.y.clamp(0, n.toDouble()), const Color(0xFFFDE68A), 6, 2);
          break;
        }
        // pega en la casilla (y en la de al lado, como en el original)
        var hit = false;
        final perp = (b.d.$2, b.d.$1);
        for (final off in [-.3, .3]) {
          final cx = (b.x + perp.$1 * off).floor(), cy = (b.y + perp.$2 * off).floor();
          final t = _tile(cx, cy);
          if (t == 1) {
            hp[cy * n + cx]--;
            if (hp[cy * n + cx] <= 0) tiles[cy * n + cx] = 0;
            hit = true;
          } else if (t == 2) {
            if (b.strong) tiles[cy * n + cx] = 0;
            hit = true;
          } else if (t == 5 && b.player) {
            hit = true; // los disparos propios no rompen el núcleo
          } else if (t == 5) {
            tiles[cy * n + cx] = 6;
            burst(cx + .5, cy + .5, const Color(0xFF22D3EE), 40, 6);
            _gameOver('💥 ¡Destruyeron el núcleo!');
            hit = true;
          }
        }
        if (hit) {
          bullets.remove(b);
          burst(b.x, b.y, const Color(0xFFFB923C), 10, 3);
          sfx('hit');
          break;
        }
        for (final t in List.of(tanks)) {
          if (t.id == b.owner || t.spawnT > 0 || (t.x - b.x).abs() > .45 || (t.y - b.y).abs() > .45) continue;
          bullets.remove(b);
          _hit(t, b);
          break;
        }
        for (final o in List.of(bullets)) {
          if (o != b && (o.x - b.x).abs() < .25 && (o.y - b.y).abs() < .25 && o.player != b.player) {
            bullets.remove(o);
            bullets.remove(b);
            burst(b.x, b.y, Colors.white, 6, 2);
          }
        }
      }
    }
  }

  void _hit(_Tank t, _Bullet b) {
    final shooter = tanks.where((x) => x.id == b.owner).firstOrNull;
    if (t.player && b.player) {
      t.stun = 1.2; // fuego amigo: lo deja quieto un ratito
      sfx('hit');
      return;
    }
    if (!t.player && b.player) {
      t.hp--;
      if (t.hp <= 0) {
        _destroy(t, shooter?.owner ?? '');
      } else {
        burst(t.x, t.y, Colors.white, 8, 2);
        sfx('hit');
      }
      return;
    }
    if (t.player && !b.player) {
      if (t.shield > 0) return;
      tanks.remove(t);
      lives[t.owner] = (lives[t.owner] ?? 1) - 1;
      t.stars = 0;
      burst(t.x, t.y, colorOf(t.owner), 36, 6);
      sfx('boom');
      say(lives[t.owner]! > 0 ? '💥 ¡Te dieron!' : '💀 Te quedaste sin tanques', t.owner);
    }
  }

  void _destroy(_Tank t, String by) {
    tanks.remove(t);
    _killed++;
    if (by.isNotEmpty) score[by] = (score[by] ?? 0) + 100 * t.kind;
    burst(t.x, t.y, const Color(0xFFF97316), 32, 6);
    burst(t.x, t.y, const Color(0xFFFDE047), 14, 3);
    sfx('boom');
    if (t.bonus) {
      // sólo donde se puede llegar: piso libre o arbusto, y lejos del núcleo
      final free = [
        for (var y = 1; y < 11; y++)
          for (var x = 1; x < n - 1; x++)
            if (tiles[y * n + x] == 0 || tiles[y * n + x] == 4) (x, y)
      ];
      if (free.isNotEmpty) {
        final (px, py) = free[_r.nextInt(free.length)];
        powers.add(_Power(px + .5, py + .5, _r.nextInt(5)));
        sfx('coin');
      }
    }
  }

  // ---------------- red ----------------
  @override
  Map<String, dynamic> snapshot() => {
        'T': [for (var i = 0; i < tiles.length; i++) tiles[i] == 1 && hp[i] == 1 ? 7 : tiles[i]].join(),
        'K': [
          for (final t in tanks)
            [t.owner, (t.x * 100).round(), (t.y * 100).round(), t.dir.$1, t.dir.$2, t.kind, (t.player ? 1 : 0) | (t.bonus ? 2 : 0) | (t.shield > 0 ? 4 : 0) | (t.moving ? 8 : 0) | (t.spawnT > 0 ? 16 : 0) | (t.stun > 0 ? 32 : 0), t.hp, t.speed]
        ],
        'B': [for (final b in bullets) [(b.x * 100).round(), (b.y * 100).round(), b.d.$1, b.d.$2, b.speed]],
        'P': [for (final p in powers) [p.x, p.y, p.kind]],
        'lv': level,
        'rm': remaining,
        'fz': freezeT > 0,
        'sc': score,
        'li': lives,
      };

  @override
  void apply(Map<String, dynamic> s) {
    final t = '${s['T']}';
    if (t.length == n * n) {
      for (var i = 0; i < t.length; i++) {
        final v = int.parse(t[i]);
        tiles[i] = v == 7 ? 1 : v;
        hp[i] = v == 7 ? 1 : (v == 1 ? 2 : 0);
      }
    }
    tanks
      ..clear()
      ..addAll([
        for (final k in (s['K'] as List))
          () {
            final l = k as List;
            final f = (l[6] as num).toInt();
            return _Tank(0, (l[1] as num) / 100, (l[2] as num) / 100, f & 1 != 0, '${l[0]}')
              ..dir = ((l[3] as num).toInt(), (l[4] as num).toInt())
              ..kind = (l[5] as num).toInt()
              ..bonus = f & 2 != 0
              ..shield = f & 4 != 0 ? 1 : 0
              ..moving = f & 8 != 0
              ..spawnT = f & 16 != 0 ? .5 : 0
              ..stun = f & 32 != 0 ? .5 : 0
              ..hp = (l[7] as num).toInt()
              ..speed = (l[8] as num).toDouble();
          }()
      ]);
    bullets
      ..clear()
      ..addAll([
        for (final b in (s['B'] as List))
          () {
            final l = b as List;
            return _Bullet((l[0] as num) / 100, (l[1] as num) / 100, ((l[2] as num).toInt(), (l[3] as num).toInt()), -1, false, (l[4] as num).toDouble(), false);
          }()
      ]);
    powers
      ..clear()
      ..addAll([for (final p in (s['P'] as List)) _Power(((p as List)[0] as num).toDouble(), (p[1] as num).toDouble(), (p[2] as num).toInt())]);
    level = (s['lv'] as num).toInt();
    remaining = (s['rm'] as num).toInt();
    freezeT = s['fz'] == true ? 1 : 0;
    (s['sc'] as Map).forEach((k, v) => score['$k'] = (v as num).toInt());
    (s['li'] as Map).forEach((k, v) => lives['$k'] = (v as num).toInt());
  }

  @override
  void guestStep(double dt) {
    time += dt;
    for (final t in tanks) {
      if (t.moving && t.spawnT <= 0 && t.stun <= 0) {
        t.x += t.dir.$1 * t.speed * dt;
        t.y += t.dir.$2 * t.speed * dt;
      }
    }
    for (final b in bullets) {
      b.x += b.d.$1 * b.speed * dt;
      b.y += b.d.$2 * b.speed * dt;
    }
  }

  @override
  String status(String me) => 'Nivel $level · quedan ${remaining + tanks.where((t) => !t.player).length}';

  // ---------------- dibujo ----------------
  @override
  void paint(Canvas c, Size size, String me, String Function(String) name) {
    final k = size.width / n;
    // piso
    c.drawRect(
        Offset.zero & size,
        Paint()
          ..shader = const RadialGradient(colors: [Color(0xFF1F2A1C), Color(0xFF0A0F09)], radius: .9).createShader(Offset.zero & size));
    final grid = Paint()
      ..color = Colors.white.withValues(alpha: .035)
      ..strokeWidth = 1;
    for (var i = 1; i < n; i++) {
      c.drawLine(Offset(i * k, 0), Offset(i * k, size.height), grid);
      c.drawLine(Offset(0, i * k), Offset(size.width, i * k), grid);
    }
    for (var y = 0; y < n; y++) {
      for (var x = 0; x < n; x++) {
        final t = tiles[y * n + x];
        final r = Rect.fromLTWH(x * k, y * k, k, k);
        switch (t) {
          case 1:
            _brick(c, r, hp[y * n + x]);
          case 2:
            glassBox(c, r.deflate(k * .04), const Color(0xFF94A3B8), radius: .12, glow: false, shine: .4);
            for (final o in [Offset(.2, .2), Offset(.8, .2), Offset(.2, .8), Offset(.8, .8)]) {
              c.drawCircle(r.topLeft + o * k, k * .05, Paint()..color = const Color(0xFF475569));
            }
          case 3:
            c.drawRect(r, Paint()..color = const Color(0xFF0E4A7A));
            for (var w = 0; w < 3; w++) {
              final yy = r.top + k * (.25 + w * .25);
              final path = Path()..moveTo(r.left, yy);
              for (var s = 0; s <= 8; s++) {
                path.lineTo(r.left + s * k / 8, yy + sin(time * 3 + s + x + w) * k * .05);
              }
              c.drawPath(path, Paint()
                ..style = PaintingStyle.stroke
                ..strokeWidth = k * .05
                ..color = const Color(0xFF7DD3FC).withValues(alpha: .6));
            }
          case 5:
            final o = r.center;
            final pulse = 1 + .08 * sin(time * 4);
            final dia = Path()
              ..moveTo(o.dx, o.dy - k * .42 * pulse)
              ..lineTo(o.dx + k * .32 * pulse, o.dy)
              ..lineTo(o.dx, o.dy + k * .42 * pulse)
              ..lineTo(o.dx - k * .32 * pulse, o.dy)
              ..close();
            c.drawPath(dia, Paint()
              ..color = const Color(0xFF22D3EE).withValues(alpha: .6)
              ..maskFilter = MaskFilter.blur(BlurStyle.normal, k * .3));
            c.drawPath(dia, Paint()..shader = const LinearGradient(colors: [Color(0xFFE0F2FE), Color(0xFF22D3EE), Color(0xFF0E7490)]).createShader(r));
          case 6:
            c.drawCircle(r.center, k * .3, Paint()..color = const Color(0xFF334155));
        }
      }
    }
    for (final p in powers) {
      if (p.t > 9 && (time * 8).floor().isEven) continue;
      final r = Rect.fromCenter(center: Offset(p.x * k, p.y * k), width: k * .8, height: k * .8);
      glassBox(c, r, const Color(0xFFF472B6), radius: .25);
      label(c, ['⭐', '🛡', '⏱', '💣', '❤'][p.kind % 5], r.center, k * .45, Colors.white);
    }
    for (final t in tanks) {
      _tank(c, t, k, me, name);
    }
    for (final b in bullets) {
      final o = Offset(b.x * k, b.y * k);
      c.drawLine(o, o - Offset(b.d.$1 * k * .5, b.d.$2 * k * .5), Paint()
        ..color = const Color(0xFFFDE68A).withValues(alpha: .5)
        ..strokeWidth = k * .12
        ..strokeCap = StrokeCap.round
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, k * .08));
      glowBall(c, o, k * .09, Colors.white);
    }
    // arbustos por encima
    for (var y = 0; y < n; y++) {
      for (var x = 0; x < n; x++) {
        if (tiles[y * n + x] != 4) continue;
        final o = Offset((x + .5) * k, (y + .5) * k);
        for (final (dx, dy, r) in [(-.22, -.18, .3), (.22, -.15, .28), (-.18, .2, .3), (.2, .22, .3), (0.0, 0.0, .32)]) {
          glowBall(c, o + Offset(dx * k, dy * k), r * k, const Color(0xFF16A34A), aura: 1.1);
        }
      }
    }
    fx.paint(c, k);
    if (freezeT > 0) c.drawRect(Offset.zero & size, Paint()..color = const Color(0xFF7DD3FC).withValues(alpha: .08));
  }

  void _brick(Canvas c, Rect r, int h) {
    c.drawRect(r, Paint()..shader = const LinearGradient(colors: [Color(0xFFEA580C), Color(0xFF9A3412)], begin: Alignment.topLeft, end: Alignment.bottomRight).createShader(r));
    final mortar = Paint()
      ..color = const Color(0xFF431407)
      ..strokeWidth = r.width * .05;
    for (var i = 1; i < 4; i++) {
      c.drawLine(Offset(r.left, r.top + r.height * i / 4), Offset(r.right, r.top + r.height * i / 4), mortar);
    }
    for (var row = 0; row < 4; row++) {
      final off = row.isEven ? 0.0 : .25;
      for (final xx in [.25 + off, .75 + off]) {
        if (xx >= 1) continue;
        c.drawLine(Offset(r.left + r.width * xx, r.top + r.height * row / 4), Offset(r.left + r.width * xx, r.top + r.height * (row + 1) / 4), mortar);
      }
    }
    if (h == 1) {
      c.drawLine(r.topLeft + Offset(r.width * .2, r.height * .1), r.center, Paint()
        ..color = Colors.black54
        ..strokeWidth = r.width * .06);
      c.drawLine(r.center, r.bottomRight - Offset(r.width * .3, r.height * .1), Paint()
        ..color = Colors.black54
        ..strokeWidth = r.width * .06);
    }
  }

  void _tank(Canvas c, _Tank t, double k, String me, String Function(String) name) {
    final o = Offset(t.x * k, t.y * k);
    if (t.spawnT > 0) {
      // estrella de aparición
      for (var i = 0; i < 4; i++) {
        final a = time * 6 + i * pi / 2;
        c.drawLine(o, o + Offset(cos(a), sin(a)) * k * .45, Paint()
          ..color = Colors.white
          ..strokeWidth = k * .08
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, k * .05));
      }
      return;
    }
    final color = t.player
        ? colorOf(t.owner)
        : (t.bonus && (time * 6).floor().isEven
            ? Colors.white
            : switch (t.kind) { 2 => const Color(0xFFFB923C), 3 => Color.lerp(const Color(0xFF64748B), const Color(0xFFEF4444), (3 - t.hp) / 2)!, _ => const Color(0xFFF87171) });
    c.save();
    c.translate(o.dx, o.dy);
    c.rotate(atan2(t.dir.$2.toDouble(), t.dir.$1.toDouble()) + pi / 2);
    // orugas
    final tread = Paint()..color = const Color(0xFF1C1917);
    for (final sx in [-1, 1]) {
      final r = Rect.fromCenter(center: Offset(sx * k * .33, 0), width: k * .22, height: k * .86);
      c.drawRRect(RRect.fromRectAndRadius(r, Radius.circular(k * .06)), tread);
      final phase = t.moving ? (time * 8) % 1 : 0;
      for (var i = 0; i < 5; i++) {
        final y = r.top + ((i + phase) / 5) * r.height;
        c.drawLine(Offset(r.left, y), Offset(r.right, y), Paint()
          ..color = const Color(0xFF57534E)
          ..strokeWidth = k * .03);
      }
    }
    glassBox(c, Rect.fromCenter(center: Offset.zero, width: k * .5, height: k * .7), color, radius: .25, glow: true);
    c.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(0, -k * .38), width: k * .12, height: k * .42), Radius.circular(k * .04)),
        Paint()..color = Color.lerp(color, Colors.black, .25)!);
    glowBall(c, Offset.zero, k * .17, Color.lerp(color, Colors.white, .2)!, aura: 1.2);
    c.restore();
    if (t.shield > 0) {
      for (var i = 0; i < 8; i++) {
        final a = time * 4 + i * pi / 4;
        c.drawArc(Rect.fromCircle(center: o, radius: k * .62), a, .4, false, Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = k * .06
          ..color = const Color(0xFF67E8F9));
      }
    }
    if (t.stun > 0) label(c, '💫', o - Offset(0, k * .6), k * .4, Colors.white);
    if (t.player && players.length > 1) label(c, name(t.owner), o - Offset(0, k * .72), k * .32, colorOf(t.owner));
  }
}

class _Tank {
  final int id;
  double x, y;
  final bool player;
  final String owner;
  (int, int) dir = (0, 1), ai = (0, 1);
  int kind = 1, hp = 1, stars = 0;
  double speed = 2.4, cool = 0, shield = 0, stun = 0, spawnT = 0, think = 0, stuck = 0;
  bool bonus = false, moving = false;
  _Tank(this.id, this.x, this.y, this.player, this.owner);
}

class _Bullet {
  double x, y;
  final (int, int) d;
  final int owner;
  final bool player, strong;
  final double speed;
  _Bullet(this.x, this.y, this.d, this.owner, this.player, this.speed, this.strong);
}

class _Power {
  final double x, y;
  final int kind;
  double t = 0;
  _Power(this.x, this.y, this.kind);
}
