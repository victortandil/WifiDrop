import 'dart:math';

/// Vector de 3 componentes (x a la derecha, y hacia abajo de la pantalla, z hacia quien mira).
class V3 {
  final double x, y, z;
  const V3(this.x, this.y, this.z);
  static const zero = V3(0, 0, 0);
  V3 operator +(V3 o) => V3(x + o.x, y + o.y, z + o.z);
  V3 operator -(V3 o) => V3(x - o.x, y - o.y, z - o.z);
  V3 operator *(double k) => V3(x * k, y * k, z * k);
  V3 operator -() => V3(-x, -y, -z);
  double dot(V3 o) => x * o.x + y * o.y + z * o.z;
  V3 cross(V3 o) => V3(y * o.z - z * o.y, z * o.x - x * o.z, x * o.y - y * o.x);
  double get len => sqrt(x * x + y * y + z * z);
  double get len2 => x * x + y * y + z * z;
  V3 get unit {
    final l = len;
    return l < 1e-9 ? const V3(0, 0, 1) : this * (1 / l);
  }

  bool get finite => x.isFinite && y.isFinite && z.isFinite;
}

/// Cuaternión de rotación.
class Quat {
  final double w, x, y, z;
  const Quat(this.w, this.x, this.y, this.z);
  static const identity = Quat(1, 0, 0, 0);
  Quat operator *(Quat o) => Quat(
        w * o.w - x * o.x - y * o.y - z * o.z,
        w * o.x + x * o.w + y * o.z - z * o.y,
        w * o.y - x * o.z + y * o.w + z * o.x,
        w * o.z + x * o.y - y * o.x + z * o.w,
      );
  Quat get normalized {
    final l = sqrt(w * w + x * x + y * y + z * z);
    return Quat(w / l, x / l, y / l, z / l);
  }

  static Quat axisAngle(V3 axis, double a) {
    final u = axis.unit, s = sin(a / 2);
    return Quat(cos(a / 2), u.x * s, u.y * s, u.z * s);
  }

  /// Rota un vector.
  V3 rot(V3 v) {
    // v' = v + 2w(q×v) + 2 q×(q×v)
    final q = V3(x, y, z);
    final t = q.cross(v) * 2;
    return v + t * w + q.cross(t);
  }

  /// Rota al revés (de mundo a local).
  V3 unrot(V3 v) => Quat(w, -x, -y, -z).rot(v);
}

class Die {
  V3 p, v = V3.zero, w = V3.zero;
  Quat q;
  bool asleep = false, held = false, contact = false;
  double still = 0; // cuánto tiempo lleva casi quieto
  double lastSound = -1;
  Die(this.p, this.q);
}

/// Un golpe para hacer sonar o vibrar: intensidad (velocidad de choque en px/s) y si fue contra la caja.
class Hit {
  final int die;
  final double speed;
  final bool wall;
  Hit(this.die, this.speed, this.wall);
}

/// Caja con dados de puntas redondeadas: el piso es la mesa (z = 0), el techo es el vidrio de la
/// pantalla (z = depth) y las paredes son los bordes. Todo se mide en píxeles lógicos.
/// La aceleración que sienten los dados viene del acelerómetro del teléfono: con el teléfono quieto
/// es la gravedad; al sacudirlo, la caja se mueve y los dados «se quedan atrás» y chocan.
class DiceWorld {
  final double width, height, size, depth, round;
  final List<Die> dice = [];
  /// px por metro: con 1 px lógico ≈ 0,16 mm, un metro son unos 6300 px.
  static const pxPerMeter = 6300.0;
  V3 accel = const V3(0, 0, -9.81 * pxPerMeter); // aceleración relativa a la caja
  double restitution = .36, friction = .62, dieRestitution = .28;
  double time = 0;
  /// Si es true, mover el teléfono no despierta a los dados (entre tiros).
  bool noWake = false;
  final List<Hit> hits = [];
  V3 _lastAccel = const V3(0, 0, -9.81 * pxPerMeter);

  double get half => size / 2;
  double get inner => size / 2 - round; // medio lado del cubo interior
  double get _invMass => 1;
  double get _invI => 6 / (size * size); // cubo macizo: I = m·s²/6

  DiceWorld({required this.width, required this.height, required this.size, double? depth, double? round})
      : depth = depth ?? size * 2.6,
        round = round ?? size * .17;

  /// Arma n dados en el piso, separados.
  void place(int n, Random r) {
    dice.clear();
    for (var k = 0; k < n; k++) {
      final x = width * (.2 + .6 * ((k % 3) / 2));
      final y = height * (.3 + .4 * (k ~/ 3));
      dice.add(Die(V3(x, y, half + 1), randomRotation(r)));
    }
  }

  /// Rotación al azar pareja (todas las orientaciones igual de probables).
  static Quat randomRotation(Random r) {
    final u1 = r.nextDouble(), u2 = r.nextDouble(), u3 = r.nextDouble();
    final a = sqrt(1 - u1), b = sqrt(u1);
    return Quat(a * sin(2 * pi * u2), a * cos(2 * pi * u2), b * sin(2 * pi * u3), b * cos(2 * pi * u3));
  }

  /// Orientación con la cara [face] hacia arriba (+z) y un giro [yaw] sobre la vertical.
  static Quat faceUp(int face, double yaw) {
    const normals = {1: V3(0, 0, 1), 6: V3(0, 0, -1), 2: V3(1, 0, 0), 5: V3(-1, 0, 0), 3: V3(0, 1, 0), 4: V3(0, -1, 0)};
    final n = normals[face]!;
    final Quat align;
    if (face == 1) {
      align = Quat.identity;
    } else if (face == 6) {
      align = Quat.axisAngle(const V3(1, 0, 0), pi);
    } else {
      align = Quat.axisAngle(n.cross(const V3(0, 0, 1)), pi / 2);
    }
    return Quat.axisAngle(const V3(0, 0, 1), yaw) * align;
  }

  /// Muestra un tiro ya hecho (de otro jugador): los dados caen derechos con esas caras.
  void dropShowing(List<int> faces, Random r, {Set<int> skip = const {}}) {
    for (var k = 0; k < dice.length && k < faces.length; k++) {
      if (skip.contains(k)) continue;
      final d = dice[k];
      d.held = false;
      d.asleep = false;
      d.still = 0;
      d.q = faceUp(faces[k], r.nextDouble() * pi * 2);
      d.p = V3(size + r.nextDouble() * (width - 2 * size), size + r.nextDouble() * (height - 2 * size), depth * .7);
      d.v = V3((r.nextDouble() - .5) * 300, (r.nextDouble() - .5) * 300, -200);
      d.w = V3(0, 0, (r.nextDouble() - .5) * 6);
    }
    // que no arranquen encimados
    for (var it = 0; it < 30; it++) {
      for (var i = 0; i < dice.length; i++) {
        for (var j = i + 1; j < dice.length; j++) {
          final a = dice[i], b = dice[j];
          if (a.held || b.held) continue;
          final dv = a.p - b.p;
          if (dv.len < size * 1.5) {
            final n = V3(dv.x, dv.y, 0).unit;
            a.p = V3((a.p.x + n.x * size * .4).clamp(size, width - size), (a.p.y + n.y * size * .4).clamp(size, height - size), a.p.z);
            b.p = V3((b.p.x - n.x * size * .4).clamp(size, width - size), (b.p.y - n.y * size * .4).clamp(size, height - size), b.p.z);
          }
        }
      }
    }
  }

  /// Tirada sin sacudir (botón o arrastre): velocidad y giro al azar hacia arriba.
  void toss(Random r, {double power = 1}) {
    for (final d in dice) {
      if (d.held) continue;
      d.asleep = false;
      d.still = 0;
      final a = r.nextDouble() * pi * 2;
      final sp = (1400 + r.nextDouble() * 1400) * power;
      d.v = V3(cos(a) * sp, sin(a) * sp, (900 + r.nextDouble() * 900) * power);
      d.w = V3(r.nextDouble() - .5, r.nextDouble() - .5, r.nextDouble() - .5) * (40 * power);
    }
  }

  /// Aceleración del teléfono en m/s² tal como la da el acelerómetro (ejes del aparato:
  /// x derecha, y arriba, z saliendo de la pantalla). La de los dados es la contraria.
  void setSensor(double ax, double ay, double az, {double gain = 1}) {
    // en coordenadas de pantalla (y hacia abajo); la parte que no es gravedad se amplifica con gain
    final raw = V3(-ax, ay, -az) * pxPerMeter;
    final g = raw.unit * (9.81 * pxPerMeter);
    accel = g + (raw - g) * gain;
  }

  bool get allAsleep => dice.every((d) => d.asleep || d.held);

  /// Cara que mira hacia arriba (contra la gravedad): 1..6. Los opuestos suman 7.
  int topFace(Die d, {V3? up}) {
    // la cara que mira hacia quien mira la pantalla (el piso de la caja es la mesa)
    final u = (up ?? const V3(0, 0, 1)).unit;
    final l = d.q.unrot(u);
    final ax = l.x.abs(), ay = l.y.abs(), az = l.z.abs();
    if (az >= ax && az >= ay) return l.z > 0 ? 1 : 6;
    if (ax >= ay) return l.x > 0 ? 2 : 5;
    return l.y > 0 ? 3 : 4;
  }

  /// Qué tan derecho quedó (1 = perfecto).
  double flatness(Die d) {
    // qué tan derecho está respecto de las paredes de la caja (apoyado en el piso o contra un borde)
    final l = d.q.unrot(const V3(0, 0, 1));
    return max(l.x.abs(), max(l.y.abs(), l.z.abs()));
  }

  List<int> faces() => [for (final d in dice) topFace(d)];

  static const _corners = [
    V3(-1, -1, -1), V3(1, -1, -1), V3(-1, 1, -1), V3(1, 1, -1), //
    V3(-1, -1, 1), V3(1, -1, 1), V3(-1, 1, 1), V3(1, 1, 1),
  ];

  /// Avanza dt segundos (se parte en pasos chicos para que no atraviese nada).
  void step(double dt) {
    // si el teléfono se movió, se despiertan
    if (!noWake && (accel - _lastAccel).len > 1.2 * pxPerMeter) {
      for (final d in dice) {
        if (!d.held) {
          d.asleep = false;
          d.still = 0;
        }
      }
    }
    _lastAccel = _lastAccel * .9 + accel * .1;
    const sub = 1 / 480;
    var left = min(dt, 1 / 20);
    while (left > 1e-6) {
      final h = min(sub, left);
      _sub(h);
      left -= h;
      time += h;
    }
  }

  void _sub(double h) {
    // integrar
    for (final d in dice) {
      d.contact = false;
      if (d.asleep || d.held) continue;
      d.v = d.v + accel * h;
      // un poco de aire
      d.v = d.v * (1 - .08 * h);
      d.w = d.w * (1 - .35 * h);
      d.p = d.p + d.v * h;
      final wl = d.w.len;
      if (wl > 1e-6) d.q = (Quat.axisAngle(d.w, wl * h) * d.q).normalized;
    }
    // choques (varias vueltas para que se asienten bien)
    for (var it = 0; it < 3; it++) {
      for (var i = 0; i < dice.length; i++) {
        _walls(i, it == 0);
      }
      for (var i = 0; i < dice.length; i++) {
        for (var j = i + 1; j < dice.length; j++) {
          _pair(i, j, it == 0);
        }
      }
    }
    // los que están apoyados y casi quietos: el paño los frena y los termina de asentar
    const up = V3(0, 0, 1); // se asientan contra el piso de la caja
    for (final d in dice) {
      if (d.asleep || d.held) continue;
      // paño áspero: cuando ya va despacio, frena rápido (rozamiento de rodadura)
      if (d.contact && d.v.len < 300 && d.w.len < 9) {
        d.v = d.v * .988;
        d.w = d.w * .978;
      }
      if (d.contact && d.v.len < 110 && d.w.len < 4.5) {
        d.v = d.v * .93;
        d.w = d.w * .9;
        final l = d.q.unrot(up);
        final ax = l.x.abs(), ay = l.y.abs(), az = l.z.abs();
        final t = az >= ax && az >= ay ? V3(0, 0, l.z.sign) : (ax >= ay ? V3(l.x.sign, 0, 0) : V3(0, l.y.sign, 0));
        final c = l.cross(t);
        final sn = c.len;
        if (sn > 1e-6 && sn < .3) d.q = (d.q * Quat.axisAngle(c, -asin(min(1.0, sn)) * .05)).normalized;
      }
      if (d.contact && d.v.len < 30 && d.w.len < .8) {
        d.still += h;
        if (d.still > .25) {
          d.asleep = true;
          d.v = V3.zero;
          d.w = V3.zero;
        }
      } else {
        d.still = 0;
      }
    }
  }

  List<V3> _cornerPoints(Die d) => [for (final c in _corners) d.p + d.q.rot(c * inner)];

  void _walls(int i, bool report) {
    final d = dice[i];
    if (d.asleep || d.held) return;
    // planos: (normal hacia adentro, posición)
    final planes = [
      (const V3(1, 0, 0), 0.0),
      (const V3(-1, 0, 0), -width),
      (const V3(0, 1, 0), 0.0),
      (const V3(0, -1, 0), -height),
      (const V3(0, 0, 1), 0.0),
      (const V3(0, 0, -1), -depth),
    ];
    for (final (n, off) in planes) {
      var deepest = 0.0;
      final pts = <V3>[];
      for (final c in _cornerPoints(d)) {
        final dist = n.dot(c) - off - round;
        if (dist < 0) {
          pts.add(c - n * round);
          deepest = min(deepest, dist);
        }
      }
      if (pts.isEmpty) continue;
      // empujar afuera de la pared
      d.p = d.p - n * deepest;
      d.contact = true;
      // rozamiento de giro contra el paño (frena el trompo sobre una cara)
      d.w = d.w - n * (d.w.dot(n) * .02);
      // los puntos que tocan la misma pared se resuelven juntos (si no, el dado tiembla)
      var cx = 0.0, cy = 0.0, cz = 0.0;
      for (final pt in pts) {
        cx += pt.x;
        cy += pt.y;
        cz += pt.z;
      }
      _impulse(d, null, V3(cx / pts.length, cy / pts.length, cz / pts.length), n, restitution, report ? i : -1, true);
    }
  }

  void _pair(int i, int j, bool report) {
    final a = dice[i], b = dice[j];
    // los guardados están apartados, fuera de la caja
    if (a.held || b.held) return;
    if (a.asleep && b.asleep) return;
    final dc = a.p - b.p;
    if (dc.len > size * 1.8) return;
    // seguridad: que los centros no se metan uno en otro
    final minD = size * .98;
    if (dc.len < minD) {
      final n = dc.unit;
      final push = (minD - dc.len);
      _separate(a, b, n, push);
    }
    // esquinas de cada uno contra el otro (cubo redondeado = cubo chico + esfera)
    for (final (x, y, sgn) in [(a, b, 1.0), (b, a, -1.0)]) {
      for (final c in _cornerPoints(x)) {
        final l = y.q.unrot(c - y.p);
        final cl = V3(l.x.clamp(-inner, inner), l.y.clamp(-inner, inner), l.z.clamp(-inner, inner));
        final diff = l - cl;
        final dist = diff.len;
        if (dist >= 2 * round) continue;
        V3 nl;
        if (dist > 1e-6) {
          nl = diff * (1 / dist);
        } else {
          // la esquina quedó adentro: salir por la cara más cercana
          final ex = inner - l.x.abs(), ey = inner - l.y.abs(), ez = inner - l.z.abs();
          nl = ex <= ey && ex <= ez ? V3(l.x.sign, 0, 0) : (ey <= ez ? V3(0, l.y.sign, 0) : V3(0, 0, l.z.sign));
        }
        final n = y.q.rot(nl); // de y hacia x
        final depthPen = 2 * round - dist;
        _separate(x, y, n, depthPen);
        x.contact = true;
        y.contact = true;
        final pt = c - n * round;
        _impulse(x, y, pt, n, dieRestitution, report ? (sgn > 0 ? i : j) : -1, false);
      }
    }
  }

  void _separate(Die a, Die b, V3 n, double pen) {
    final ma = a.asleep || a.held ? 0.0 : 1.0, mb = b.asleep || b.held ? 0.0 : 1.0;
    // si uno duerme y le pegan fuerte, se despierta
    if (ma + mb == 0) return;
    final ka = ma / (ma + mb), kb = mb / (ma + mb);
    a.p = a.p + n * (pen * ka * .8);
    b.p = b.p - n * (pen * kb * .8);
  }

  /// Impulso en el punto de contacto (b == null: pared fija).
  void _impulse(Die a, Die? b, V3 pt, V3 n, double e, int report, bool wall) {
    final ra = pt - a.p;
    final rb = b == null ? V3.zero : pt - b.p;
    final bFixed = b == null || b.asleep || b.held;
    final va = a.v + a.w.cross(ra);
    final vb = b == null ? V3.zero : b.v + b.w.cross(rb);
    final vrel = va - vb;
    final vn = vrel.dot(n);
    if (vn >= 0) return;
    // un dormido al que le pegan fuerte se despierta
    if (b != null && (b.asleep) && -vn > 120 && !b.held) {
      b.asleep = false;
      b.still = 0;
    }
    final ia = _invMass + n.dot(ra.cross(n).cross(ra) * _invI);
    final ib = bFixed ? 0.0 : _invMass + n.dot(rb.cross(n).cross(rb) * _invI);
    final ee = -vn > 160 ? e : 0.0;
    final jn = -(1 + ee) * vn / (ia + ib);
    var imp = n * jn;
    // rozamiento
    final vt = vrel - n * vn;
    final vtl = vt.len;
    if (vtl > 1e-6) {
      final t = vt * (1 / vtl);
      final ta = _invMass + t.dot(ra.cross(t).cross(ra) * _invI);
      final tb = bFixed ? 0.0 : _invMass + t.dot(rb.cross(t).cross(rb) * _invI);
      final jt = min(vtl / (ta + tb), friction * jn);
      imp = imp - t * jt;
    }
    a.v = a.v + imp * _invMass;
    a.w = a.w + ra.cross(imp) * _invI;
    if (!bFixed) {
      b.v = b.v - imp * _invMass;
      b.w = b.w - rb.cross(imp) * _invI;
    }
    if (report >= 0 && -vn > 260) hits.add(Hit(report, -vn, wall));
  }
}
