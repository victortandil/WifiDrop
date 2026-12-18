import 'dart:math';
import 'dart:ui';

import 'package:flutter/material.dart';

/// Lo que maneja cada jugador: palanca (-1 a 1) y dos botones.
class Pad {
  double x = 0, y = 0;
  bool a = false, b = false;
  bool aHit = false, bHit = false; // recién apretados (se consumen en el juego)

  /// Dirección dominante en 4 sentidos (o (0,0) si está suelta).
  (int, int) get dir4 {
    if (x.abs() < .35 && y.abs() < .35) return (0, 0);
    return x.abs() > y.abs() ? (x > 0 ? 1 : -1, 0) : (0, y > 0 ? 1 : -1);
  }

  Map<String, dynamic> toJson() => {'x': double.parse(x.toStringAsFixed(2)), 'y': double.parse(y.toStringAsFixed(2)), 'a': a, 'b': b};

  void fromJson(Map d) {
    x = (d['x'] as num?)?.toDouble() ?? 0;
    y = (d['y'] as num?)?.toDouble() ?? 0;
    final na = d['a'] == true, nb = d['b'] == true;
    if (na && !a) aHit = true;
    if (nb && !b) bHit = true;
    a = na;
    b = nb;
  }

  bool takeA() {
    final v = aHit;
    aHit = false;
    return v;
  }

  bool takeB() {
    final v = bHit;
    bHit = false;
    return v;
  }
}

/// Un juego de acción. Hay dos clases:
/// - mundo compartido ([shared] true): todos en el mismo escenario; el anfitrión simula
///   y manda fotos; los demás mandan su palanca.
/// - carrera ([shared] false): cada uno juega su pista (la misma para todos, por la semilla)
///   y ve a los otros como fantasmas.
abstract class Arcade {
  String get type;
  String get title;
  bool get shared;

  /// Ancho / alto del área de juego.
  double get aspect;
  List<Color> get colors;
  String get music => 'music2';
  String get hint; // teclas
  IconData get iconA;
  IconData? get iconB => null;

  List<String> players = [];

  /// El jugador de este equipo (en las carreras sólo se simula a él).
  String local = '';
  final Map<String, Pad> pads = {};
  final Map<String, int> score = {};
  final Map<String, int> lives = {};
  bool over = false;
  double time = 0;

  /// Eventos del último paso: {'s': sonido, 'p': sólo para este jugador, 't': texto,
  /// 'x','y','c','n': chispas}. Se mandan a los invitados con cada foto.
  final List<Map<String, dynamic>> events = [];
  final Particles fx = Particles();

  void start(List<String> ids, int seed);
  void update(double dt);

  // mundo compartido
  Map<String, dynamic> snapshot() => {};
  void apply(Map<String, dynamic> s) {}

  /// Invitado: mover un poco entre foto y foto para que no salte.
  void guestStep(double dt) {}

  // carreras
  Map<String, dynamic> ghostOf(String id) => {};
  void setGhost(String id, Map<String, dynamic> g) {}
  bool finished(String id) => false;

  void paint(Canvas c, Size s, String me, String Function(String) name);

  /// Texto chico arriba (nivel, metros, etc.).
  String status(String me) => '';

  /// Posiciones finales: de mejor a peor.
  List<(String, int)> ranking() => [for (final p in players) (p, score[p] ?? 0)]..sort((a, b) => b.$2.compareTo(a.$2));

  Pad pad(String id) => pads.putIfAbsent(id, Pad.new);

  void say(String text, [String? only]) => events.add({'t': text, if (only != null) 'p': only});
  void sfx(String name, [String? only]) => events.add({'s': name, if (only != null) 'p': only});
  void burst(double x, double y, Color c, [int n = 18, double speed = 4]) {
    events.add({'x': x, 'y': y, 'c': c.toARGB32(), 'n': n, 'v': speed});
    fx.burst(x, y, c, n, speed);
  }

  /// Colores de los jugadores (en orden de llegada).
  static const playerColors = [Color(0xFFFDE047), Color(0xFF4ADE80), Color(0xFFC084FC), Color(0xFFF8FAFC)];
  Color colorOf(String id) => playerColors[max(0, players.indexOf(id)) % 4];
}

/// Chispas y humo: se agregan con [burst] y se dibujan en coordenadas del juego.
class Particles {
  final List<_P> _ps = [];
  final _r = Random();

  void burst(double x, double y, Color c, int n, double speed) {
    for (var i = 0; i < n; i++) {
      final a = _r.nextDouble() * 2 * pi;
      final v = speed * (.3 + _r.nextDouble() * .7);
      _ps.add(_P(x, y, cos(a) * v, sin(a) * v, .4 + _r.nextDouble() * .5, c, .06 + _r.nextDouble() * .1));
    }
    if (_ps.length > 600) _ps.removeRange(0, _ps.length - 600);
  }

  void update(double dt, {double gravity = 0}) {
    for (final p in _ps) {
      p.x += p.vx * dt;
      p.y += p.vy * dt;
      p.vy += gravity * dt;
      p.vx *= .96;
      p.vy *= .96;
      p.t += dt;
    }
    _ps.removeWhere((p) => p.t >= p.life);
  }

  /// [k]: tamaño de una unidad del juego en píxeles; [ox], [oy]: corrimiento de cámara.
  void paint(Canvas c, double k, {double ox = 0, double oy = 0}) {
    for (final p in _ps) {
      final f = 1 - p.t / p.life;
      final o = Offset((p.x - ox) * k, (p.y - oy) * k);
      c.drawCircle(o, p.size * k * (0.6 + f), Paint()
        ..color = p.c.withValues(alpha: .5 * f)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, p.size * k));
      c.drawCircle(o, p.size * k * .5 * (0.5 + f), Paint()..color = Color.lerp(Colors.white, p.c, .3)!.withValues(alpha: f));
    }
  }
}

class _P {
  double x, y, vx, vy, life, size, t = 0;
  Color c;
  _P(this.x, this.y, this.vx, this.vy, this.life, this.c, this.size);
}

// ---------------- ayudas para dibujar con estilo ----------------

/// Rectángulo redondeado con degradé, borde de luz y brillo de vidrio.
void glassBox(Canvas c, Rect r, Color color, {double radius = .2, bool glow = true, double shine = .35}) {
  final rr = RRect.fromRectAndRadius(r, Radius.circular(r.shortestSide * radius));
  if (glow) {
    c.drawRRect(rr, Paint()
      ..color = color.withValues(alpha: .45)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, r.shortestSide * .25));
  }
  c.drawRRect(
      rr,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color.lerp(color, Colors.white, .45)!, color, Color.lerp(color, Colors.black, .35)!],
          stops: const [0, .5, 1],
        ).createShader(r));
  if (shine > 0) {
    c.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(r.left + r.width * .12, r.top + r.height * .08, r.width * .76, r.height * .26), Radius.circular(r.shortestSide * .12)),
        Paint()..color = Colors.white.withValues(alpha: shine));
  }
}

/// Círculo con degradé radial y aura.
void glowBall(Canvas c, Offset o, double r, Color color, {double aura = 1.6}) {
  c.drawCircle(o, r * aura, Paint()
    ..color = color.withValues(alpha: .35)
    ..maskFilter = MaskFilter.blur(BlurStyle.normal, r * .8));
  c.drawCircle(
      o,
      r,
      Paint()
        ..shader = RadialGradient(center: const Alignment(-.35, -.4), colors: [Color.lerp(color, Colors.white, .7)!, color, Color.lerp(color, Colors.black, .35)!])
            .createShader(Rect.fromCircle(center: o, radius: r)));
}

/// Texto con brillo (para nombres arriba de los jugadores).
void label(Canvas c, String s, Offset center, double size, Color color) {
  final tp = TextPainter(
    text: TextSpan(text: s, style: TextStyle(fontFamily: 'Lilita', color: color, fontSize: size, fontWeight: FontWeight.w800, shadows: const [Shadow(blurRadius: 4)])),
    textDirection: TextDirection.ltr,
  )..layout();
  tp.paint(c, center - Offset(tp.width / 2, tp.height / 2));
}

/// Generador de números con semilla (igual en todos los equipos).
class Seeded {
  int _s;
  Seeded(int seed) : _s = seed & 0x7fffffff;
  double next() {
    _s = (_s * 1103515245 + 12345) & 0x7fffffff;
    return _s / 0x7fffffff;
  }

  int nextInt(int n) => (next() * n).floor() % max(1, n);
}

double lerpD(double a, double b, double t) => lerpDouble(a, b, t)!;
