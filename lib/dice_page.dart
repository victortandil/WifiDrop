import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:sensors_plus/sensors_plus.dart';

import 'dice_physics.dart';
import 'game_fx.dart';
import 'neon_button.dart';

/// Caja de dados: se tiran sacudiendo el teléfono (o con el botón, o arrastrándolos).
/// Primera parte de la Generala: para probar cómo se sienten los dados.
class DicePage extends StatefulWidget {
  const DicePage({super.key});

  /// Pruebas: '' normal, '1' dados en el aire (quietos para la captura).
  static String demo = '';

  @override
  State<DicePage> createState() => _DicePageState();
}

class _DicePageState extends State<DicePage> with SingleTickerProviderStateMixin {
  final _audio = GameAudio.instance;
  final _rnd = Random();
  late final Ticker _ticker;
  DiceWorld? _world;
  Size _size = Size.zero;
  Duration _last = Duration.zero;
  StreamSubscription? _accSub;
  bool _hasSensor = false;
  DateTime _lastSensor = DateTime(2000);
  double _gain = 1.6;
  double _shake = 0; // qué tan fuerte se está sacudiendo (para mostrarlo)
  // sonidos y vibración, dosificados
  double _lastSoundAt = -1, _lastBuzzAt = -1;
  int _soundFlip = 0;
  final List<double> _recentSounds = [];
  bool _wasAwake = false;
  List<int>? _result;
  // arrastrar un dado con el dedo
  int _drag = -1;
  Offset _dragPos = Offset.zero;
  final List<(Offset, double)> _dragTrail = [];

  @override
  void initState() {
    super.initState();
    SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    _audio.load();
    _ticker = createTicker(_tick);
    if (DicePage.demo.isEmpty) _ticker.start();
    try {
      _accSub = accelerometerEventStream(samplingPeriod: SensorInterval.gameInterval).listen((e) {
        _hasSensor = true;
        _lastSensor = DateTime.now();
        final w = _world;
        if (w == null || _drag >= 0) return;
        w.setSensor(e.x, e.y, e.z, gain: _gain);
        final m = sqrt(e.x * e.x + e.y * e.y + e.z * e.z);
        _shake = _shake * .85 + (m - 9.81).abs() * .15;
      }, onError: (_) {}, cancelOnError: false);
    } catch (_) {}
  }

  @override
  void dispose() {
    _ticker.dispose();
    _accSub?.cancel();
    SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    super.dispose();
  }

  /// Cuánto más grande se ve algo pegado al vidrio que apoyado en el piso.
  static const _depthScale = 1.13;

  void _ensureWorld(Size s) {
    if (_world != null && (s.width - _size.width).abs() < 1 && (s.height - _size.height).abs() < 1) return;
    _size = s;
    final die = (min(s.width, s.height) * .16).clamp(44.0, 82.0);
    final w = DiceWorld(width: s.width / _depthScale, height: s.height / _depthScale, size: die);
    final r = Random(DicePage.demo.isEmpty ? _rnd.nextInt(1 << 30) : 7);
    w.place(5, r);
    if (DicePage.demo == '1') {
      w.toss(r);
      for (var k = 0; k < 14; k++) {
        w.step(1 / 60);
      }
    } else {
      // que caigan solos al entrar
      w.toss(r, power: .6);
    }
    _world = w;
  }

  void _tick(Duration now) {
    final w = _world;
    if (w == null) {
      _last = now;
      return;
    }
    final dt = ((now - _last).inMicroseconds / 1e6).clamp(0.0, 1 / 20);
    _last = now;
    // sin sensor (o sin datos hace rato): gravedad normal hacia la mesa
    if (!_hasSensor || DateTime.now().difference(_lastSensor).inMilliseconds > 800) {
      if (_drag < 0) w.accel = const V3(0, 0, -9.81 * DiceWorld.pxPerMeter);
      _shake *= .9;
    }
    if (_drag >= 0) _dragStep(w);
    w.step(dt);
    _sounds(w);
    final awake = !w.allAsleep;
    if (awake) {
      _result = null;
    } else if (_wasAwake || _result == null) {
      _result = w.faces();
      if (_wasAwake) HapticFeedback.selectionClick();
    }
    _wasAwake = awake;
    setState(() {});
  }

  void _sounds(DiceWorld w) {
    final t = w.time;
    _recentSounds.removeWhere((x) => t - x > 1);
    for (final h in w.hits) {
      final d = w.dice[h.die];
      // cada dado suena como mucho cada 80 ms; en total, no más de 14 golpes por segundo
      if (t - d.lastSound < .08 || t - _lastSoundAt < .035 || _recentSounds.length >= 14) continue;
      d.lastSound = t;
      _lastSoundAt = t;
      _recentSounds.add(t);
      final vol = (h.speed / 2600).clamp(.12, 1.0);
      _soundFlip++;
      final name = h.wall ? 'dice_wall' : (_soundFlip.isEven ? 'dice_hit1' : 'dice_hit2');
      _audio.play(name, volume: vol);
      if (h.speed > 1700 && t - _lastBuzzAt > .13) {
        _lastBuzzAt = t;
        h.speed > 3800 ? HapticFeedback.mediumImpact() : HapticFeedback.lightImpact();
      }
    }
    w.hits.clear();
  }

  // ---------------- tirar con el dedo ----------------
  /// Altura de la cámara: así el techo de la caja (el vidrio) ocupa justo toda la pantalla.
  double get _camH => (_world?.depth ?? 160) * _depthScale / (_depthScale - 1);

  Offset _proj(V3 p) {
    final w = _world!;
    final k = _camH / (_camH - p.z);
    return Offset(_size.width / 2 + (p.x - w.width / 2) * k, _size.height / 2 + (p.y - w.height / 2) * k);
  }

  /// Del dedo a la caja, a cierta altura.
  V3 _unproj(Offset o, double z) {
    final w = _world!;
    final k = _camH / (_camH - z);
    return V3(w.width / 2 + (o.dx - _size.width / 2) / k, w.height / 2 + (o.dy - _size.height / 2) / k, z);
  }

  void _panStart(DragStartDetails d) {
    final w = _world;
    if (w == null) return;
    var best = -1;
    var bd = w.size * 1.2;
    for (var k = 0; k < w.dice.length; k++) {
      final dist = (_proj(w.dice[k].p) - d.localPosition).distance;
      if (dist < bd) {
        bd = dist;
        best = k;
      }
    }
    _drag = best;
    _dragPos = d.localPosition;
    _dragTrail.clear();
    if (best >= 0) {
      final die = w.dice[best];
      die.asleep = false;
      die.still = 0;
    }
  }

  void _panUpdate(DragUpdateDetails d) {
    _dragPos = d.localPosition;
  }

  void _dragStep(DiceWorld w) {
    final die = w.dice[_drag];
    final target = _unproj(_dragPos, w.size * 1.3);
    // el dado sigue al dedo como si lo tuviera agarrado, girando un poco
    die.v = (target - die.p) * 18;
    die.w = die.w * .9 + V3(die.v.y, -die.v.x, 0) * (.004);
    die.asleep = false;
    _dragTrail.add((_dragPos, w.time));
    _dragTrail.removeWhere((e) => w.time - e.$2 > .12);
  }

  void _panEnd(DragEndDetails d) {
    final w = _world;
    if (w == null || _drag < 0) return;
    final die = w.dice[_drag];
    final v = d.velocity.pixelsPerSecond;
    die.v = V3(v.dx, v.dy, 600 + v.distance * .25);
    die.w = V3(v.dy, -v.dx, (_rnd.nextDouble() - .5) * 600) * (.02);
    _drag = -1;
    // los demás también se mueven un poco, como si se empujara la caja
    for (final o in w.dice) {
      if (o != die) {
        o.asleep = false;
        o.still = 0;
        o.v = o.v + V3((v.dx) * .25, (v.dy) * .25, 400) * (.6 + _rnd.nextDouble() * .4);
        o.w = o.w + V3(_rnd.nextDouble() - .5, _rnd.nextDouble() - .5, _rnd.nextDouble() - .5) * 30;
      }
    }
  }

  // ---------------- pantalla ----------------
  @override
  Widget build(BuildContext context) {
    final sensorOk = _hasSensor && DateTime.now().difference(_lastSensor).inMilliseconds < 800;
    return Scaffold(
      backgroundColor: const Color(0xFF051A10),
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        foregroundColor: Colors.white,
        elevation: 0,
        title: const Text('DADOS', style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: 4)),
      ),
      body: Column(children: [
        Expanded(
          child: Padding(
            padding: EdgeInsets.only(top: MediaQuery.of(context).padding.top + 56),
            child: LayoutBuilder(builder: (context, box) {
              _ensureWorld(Size(box.maxWidth, box.maxHeight));
              return GestureDetector(
                onPanStart: _panStart,
                onPanUpdate: _panUpdate,
                onPanEnd: _panEnd,
                child: CustomPaint(size: Size(box.maxWidth, box.maxHeight), painter: _BoxPainter(_world!, _camH, _tickTag)),
              );
            }),
          ),
        ),
        Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 16),
          decoration: const BoxDecoration(
            color: Color(0xFF07130D),
            border: Border(top: BorderSide(color: Color(0x44D4AF37))),
          ),
          child: SafeArea(
            top: false,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              SizedBox(
                height: 30,
                child: _result != null
                    ? Text('Salió: ${_result!.join(' · ')}   (suman ${_result!.fold<int>(0, (a, b) => a + b)})',
                        style: const TextStyle(color: Color(0xFFFDE68A), fontWeight: FontWeight.w900, fontSize: 18))
                    : Text(
                        sensorOk ? (_shake > 2.5 ? '¡Sacudiendo!' : 'Rodando…') : 'Rodando…',
                        style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w800, fontSize: 16),
                      ),
              ),
              Text(
                sensorOk ? 'Sacudí el teléfono (también arriba y abajo) y dejalo quieto sobre la mesa.' : 'Sin sensor de movimiento: tocá Tirar o arrastrá un dado y soltalo.',
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white54, fontSize: 12),
              ),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(
                  child: NeonButton(
                    label: 'Tirar',
                    icon: Icons.casino_rounded,
                    color: const Color(0xFFD4AF37),
                    loud: true,
                    onTap: () => _world?.toss(_rnd),
                  ),
                ),
                const SizedBox(width: 8),
                for (final (g, label) in const [(1.0, 'Suave'), (1.6, 'Normal'), (2.4, 'Fuerte')])
                  Padding(
                    padding: const EdgeInsets.only(left: 4),
                    child: ChoiceChip(
                      label: Text(label, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                      selected: _gain == g,
                      onSelected: (_) => setState(() => _gain = g),
                    ),
                  ),
              ]),
            ]),
          ),
        ),
      ]),
    );
  }

  int get _tickTag => _last.inMicroseconds;
}

/// Malla de un dado de puntas redondeadas (lado 1), compartida por todos.
class _Mesh {
  final List<V3> pos = [], nrm = [];
  final List<int> tri = [];
  _Mesh(double half, double r) {
    const n = 7;
    final inner = half - r;
    final faces = [
      (const V3(0, 0, 1), const V3(1, 0, 0), const V3(0, 1, 0)),
      (const V3(0, 0, -1), const V3(1, 0, 0), const V3(0, -1, 0)),
      (const V3(1, 0, 0), const V3(0, 1, 0), const V3(0, 0, 1)),
      (const V3(-1, 0, 0), const V3(0, -1, 0), const V3(0, 0, 1)),
      (const V3(0, 1, 0), const V3(0, 0, 1), const V3(1, 0, 0)),
      (const V3(0, -1, 0), const V3(0, 0, -1), const V3(1, 0, 0)),
    ];
    for (final (f, u, v) in faces) {
      final base = pos.length;
      for (var i = 0; i <= n; i++) {
        for (var j = 0; j <= n; j++) {
          // puntos más juntos cerca de los bordes, donde está la curva
          double t(int k) {
            final x = k / n * 2 - 1;
            return x.sign * pow(x.abs(), .6).toDouble();
          }

          final c = f * half + u * (t(i) * half) + v * (t(j) * half);
          final cl = V3(c.x.clamp(-inner, inner), c.y.clamp(-inner, inner), c.z.clamp(-inner, inner));
          final d = c - cl;
          final nn = d.len < 1e-9 ? f : d.unit;
          pos.add(cl + nn * r);
          nrm.add(nn);
        }
      }
      for (var i = 0; i < n; i++) {
        for (var j = 0; j < n; j++) {
          final a = base + i * (n + 1) + j, b = a + 1, c = a + n + 1, d = c + 1;
          tri.addAll([a, c, b, b, c, d]);
        }
      }
    }
  }
}

class _BoxPainter extends CustomPainter {
  final DiceWorld world;
  final double camH;
  final int tag;
  _BoxPainter(this.world, this.camH, this.tag);

  static _Mesh? _mesh;
  static double _meshSize = 0;

  // caras: normal local y sus dos ejes para ubicar los puntos; los opuestos suman 7
  static const _faceAxes = {
    1: (V3(0, 0, 1), V3(1, 0, 0), V3(0, 1, 0)),
    6: (V3(0, 0, -1), V3(1, 0, 0), V3(0, 1, 0)),
    2: (V3(1, 0, 0), V3(0, 1, 0), V3(0, 0, 1)),
    5: (V3(-1, 0, 0), V3(0, 1, 0), V3(0, 0, 1)),
    3: (V3(0, 1, 0), V3(1, 0, 0), V3(0, 0, 1)),
    4: (V3(0, -1, 0), V3(1, 0, 0), V3(0, 0, 1)),
  };
  static const _pips = {
    1: [(0.0, 0.0)],
    2: [(-1.0, -1.0), (1.0, 1.0)],
    3: [(-1.0, -1.0), (0.0, 0.0), (1.0, 1.0)],
    4: [(-1.0, -1.0), (1.0, -1.0), (-1.0, 1.0), (1.0, 1.0)],
    5: [(-1.0, -1.0), (1.0, -1.0), (0.0, 0.0), (-1.0, 1.0), (1.0, 1.0)],
    6: [(-1.0, -1.0), (-1.0, 0.0), (-1.0, 1.0), (1.0, -1.0), (1.0, 0.0), (1.0, 1.0)],
  };

  Offset _proj(V3 p, Size s) {
    final k = camH / (camH - p.z);
    return Offset(s.width / 2 + (p.x - world.width / 2) * k, s.height / 2 + (p.y - world.height / 2) * k);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final w = world;
    if (_mesh == null || _meshSize != w.size) {
      _mesh = _Mesh(w.half, w.round);
      _meshSize = w.size;
    }
    final mesh = _mesh!;
    final rect = Offset.zero & size;
    // el piso de la caja (más chico) y las cuatro paredes que suben hasta el vidrio
    final floor = Rect.fromCenter(center: rect.center, width: w.width, height: w.height);
    canvas.drawRect(rect, Paint()..color = const Color(0xFF1A0E06));
    Path quad(Offset a, Offset b, Offset c, Offset d) => Path()
      ..moveTo(a.dx, a.dy)
      ..lineTo(b.dx, b.dy)
      ..lineTo(c.dx, c.dy)
      ..lineTo(d.dx, d.dy)
      ..close();
    // cada pared: más clara arriba (cerca del vidrio) y más oscura donde toca el paño
    void wall(Path p, Offset top, Offset bottom, Color light, Color dark) => canvas.drawPath(p, Paint()..shader = ui.Gradient.linear(top, bottom, [light, dark]));
    wall(quad(rect.topLeft, rect.topRight, floor.topRight, floor.topLeft), Offset(0, rect.top), Offset(0, floor.top), const Color(0xFF7A4A22), const Color(0xFF2B160A));
    wall(quad(rect.bottomLeft, rect.bottomRight, floor.bottomRight, floor.bottomLeft), Offset(0, rect.bottom), Offset(0, floor.bottom), const Color(0xFF3A200D), const Color(0xFF160B04));
    wall(quad(rect.topLeft, rect.bottomLeft, floor.bottomLeft, floor.topLeft), Offset(rect.left, 0), Offset(floor.left, 0), const Color(0xFF6A3E1C), const Color(0xFF261308));
    wall(quad(rect.topRight, rect.bottomRight, floor.bottomRight, floor.topRight), Offset(rect.right, 0), Offset(floor.right, 0), const Color(0xFF452611), const Color(0xFF1C0E05));
    // aristas de la caja
    final edge = Paint()
      ..color = const Color(0x55FDE68A)
      ..strokeWidth = 1;
    for (final (a, b) in [(rect.topLeft, floor.topLeft), (rect.topRight, floor.topRight), (rect.bottomLeft, floor.bottomLeft), (rect.bottomRight, floor.bottomRight)]) {
      canvas.drawLine(a, b, edge);
    }
    // paño
    canvas.drawRect(floor, Paint()..shader = ui.Gradient.radial(floor.center, floor.longestSide * .7, const [Color(0xFF178046), Color(0xFF0C522C), Color(0xFF07331B)], const [0, .6, 1]));
    for (var k = 0; k < 3; k++) {
      canvas.drawRect(
        floor.deflate(k * 5.0 + 2),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 5
          ..color = Colors.black.withValues(alpha: .22 - k * .07),
      );
    }
    // borde del vidrio
    canvas.drawRect(
      rect.deflate(1.5),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..color = const Color(0xFF8A5A2B),
    );
    final cam = V3(size.width / 2, size.height / 2, camH);
    const light = V3(-.45, -.55, .7);
    final lu = light.unit;
    final half = (lu + const V3(0, 0, 1)).unit;
    // sombras primero
    for (final d in w.dice) {
      final hgt = (d.p.z - w.half).clamp(0.0, w.depth);
      final c = floor.topLeft + Offset(d.p.x + 4 + hgt * .35, d.p.y + 6 + hgt * .45);
      final rad = w.size * (.62 + hgt / w.depth * .35);
      canvas.drawOval(
        Rect.fromCenter(center: c, width: rad * 2, height: rad * 1.85),
        Paint()
          ..color = Colors.black.withValues(alpha: .42 * (1 - .55 * hgt / w.depth))
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, 5 + hgt * .08),
      );
    }
    // dados de abajo hacia arriba (los más altos tapan a los más bajos)
    final order = List.generate(w.dice.length, (i) => i)..sort((a, b) => w.dice[a].p.z.compareTo(w.dice[b].p.z));
    for (final i in order) {
      final d = w.dice[i];
      final wp = [for (final v in mesh.pos) d.p + d.q.rot(v)];
      final wn = [for (final n in mesh.nrm) d.q.rot(n)];
      final sp = [for (final p in wp) _proj(p, size)];
      final col = <Color>[];
      for (var k = 0; k < wn.length; k++) {
        final n = wn[k];
        final dif = max(0.0, n.dot(lu));
        final spec = pow(max(0.0, n.dot(half)), 36).toDouble() * .55;
        final amb = .42 + .1 * n.z;
        final r = (245 * (amb + .55 * dif) + 255 * spec).clamp(0, 255).toInt();
        final g = (241 * (amb + .55 * dif) + 255 * spec).clamp(0, 255).toInt();
        final b = (230 * (amb + .55 * dif) + 255 * spec).clamp(0, 255).toInt();
        col.add(Color.fromARGB(255, r, g, b));
      }
      final pts = <Offset>[], cols = <Color>[];
      for (var t = 0; t < mesh.tri.length; t += 3) {
        final a = mesh.tri[t], b = mesh.tri[t + 1], c = mesh.tri[t + 2];
        final n = wn[a] + wn[b] + wn[c];
        if (n.dot(cam - wp[a]) <= 0) continue;
        pts
          ..add(sp[a])
          ..add(sp[b])
          ..add(sp[c]);
        cols
          ..add(col[a])
          ..add(col[b])
          ..add(col[c]);
      }
      if (pts.isNotEmpty) {
        canvas.drawVertices(ui.Vertices(VertexMode.triangles, pts, colors: cols), BlendMode.dst, Paint());
      }
      // puntos de las caras que se ven
      for (final e in _faceAxes.entries) {
        final (fn, fu, fv) = e.value;
        final n = d.q.rot(fn);
        final center = d.p + n * w.half;
        final view = (cam - center).unit;
        final facing = n.dot(view);
        if (facing < .08) continue;
        final u = d.q.rot(fu), v = d.q.rot(fv);
        final lit = .45 + .55 * max(0.0, n.dot(lu));
        final one = e.key == 1;
        final pr = w.size * (one ? .13 : .085);
        final gap = w.size * .235;
        for (final (ox, oy) in _pips[e.key]!) {
          final pc = center + u * (ox * gap) + v * (oy * gap);
          final path = Path();
          for (var k = 0; k <= 14; k++) {
            final a = k / 14 * pi * 2;
            final q = _proj(pc + u * (cos(a) * pr) + v * (sin(a) * pr), size);
            k == 0 ? path.moveTo(q.dx, q.dy) : path.lineTo(q.dx, q.dy);
          }
          final base = one ? const Color(0xFFB91C1C) : const Color(0xFF1C1917);
          canvas.drawPath(
            path,
            Paint()
              ..color = Color.lerp(Colors.black, base, lit.clamp(0, 1))!
              ..isAntiAlias = true,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(_BoxPainter old) => true;
}
