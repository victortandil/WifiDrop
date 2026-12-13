import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:sensors_plus/sensors_plus.dart';

import 'dice_physics.dart';
import 'game_fx.dart';

/// Colores de dados y paños para elegir.
class DiceStyle {
  final String name;
  final Color body, pip, one;
  /// 1 = opaco; menos = de cristal (se ven las caras de atrás).
  final double alpha;
  /// Brillo: cuánto refleja y qué tan chico es el reflejo.
  final double spec, shine;
  final bool metal, pearl, neon;
  const DiceStyle(this.name, this.body, this.pip, this.one, {this.alpha = 1, this.spec = .55, this.shine = 36, this.metal = false, this.pearl = false, this.neon = false});
  static const dice = [
    DiceStyle('Marfil', Color(0xFFF5F1E6), Color(0xFF1C1917), Color(0xFFB91C1C)),
    DiceStyle('Rojo', Color(0xFFCD1E2D), Color(0xFFFFFFFF), Color(0xFFFFFFFF)),
    DiceStyle('Negro', Color(0xFF26262B), Color(0xFFF5F5F5), Color(0xFFE6B422)),
    DiceStyle('Azul', Color(0xFF1E5AD2), Color(0xFFFFFFFF), Color(0xFFFFFFFF)),
    DiceStyle('Rubí', Color(0xFFE11D48), Color(0xFFFFFFFF), Color(0xFFFFFFFF), alpha: .58, spec: .9, shine: 60),
    DiceStyle('Esmeralda', Color(0xFF10B981), Color(0xFFFFFFFF), Color(0xFFFFFFFF), alpha: .58, spec: .9, shine: 60),
    DiceStyle('Zafiro', Color(0xFF3B82F6), Color(0xFFFFFFFF), Color(0xFFFFFFFF), alpha: .58, spec: .9, shine: 60),
    DiceStyle('Ámbar', Color(0xFFF59E0B), Color(0xFFFFFFFF), Color(0xFFFFFFFF), alpha: .6, spec: .9, shine: 60),
    DiceStyle('Oro', Color(0xFFD4A62A), Color(0xFF3B2A05), Color(0xFF7F1D1D), spec: 1.1, shine: 18, metal: true),
    DiceStyle('Plata', Color(0xFFC3C9D2), Color(0xFF111827), Color(0xFF1D4ED8), spec: 1.1, shine: 18, metal: true),
    DiceStyle('Nácar', Color(0xFFF8F5F0), Color(0xFF1E293B), Color(0xFFBE185D), spec: .8, shine: 30, pearl: true),
    DiceStyle('Neón', Color(0xFF14121F), Color(0xFF22D3EE), Color(0xFFF472B6), spec: .7, shine: 50, neon: true),
  ];
  static const felts = [
    ('Verde', [Color(0xFF178046), Color(0xFF0C522C), Color(0xFF07331B)]),
    ('Azul', [Color(0xFF1D4ED8), Color(0xFF1E3A8A), Color(0xFF0F1D4A)]),
    ('Bordó', [Color(0xFF9F1239), Color(0xFF6B0F26), Color(0xFF3B0716)]),
    ('Negro', [Color(0xFF3F3F46), Color(0xFF1F1F23), Color(0xFF0A0A0C)]),
    ('Violeta', [Color(0xFF7C3AED), Color(0xFF4C1D95), Color(0xFF2A0F55)]),
    ('Turquesa', [Color(0xFF0D9488), Color(0xFF115E59), Color(0xFF07332F)]),
    ('Naranja', [Color(0xFFEA580C), Color(0xFF9A3412), Color(0xFF4A1A08)]),
    ('Gris', [Color(0xFF6B7280), Color(0xFF374151), Color(0xFF1F2937)]),
  ];
}

class DiceTableController {
  _DiceTableState? _s;
  /// Tira los dados que no están guardados (botón o compu).
  void toss({double power = 1}) => _s?._toss(power);
  /// Muestra un tiro ya hecho: los no guardados caen con esas caras.
  void show(List<int> faces) => _s?._show(faces);
  List<int> get faces => _s?._world?.faces() ?? const [];
  bool get rolling => _s?._rolling ?? false;
}

/// Caja de dados con física: con [armed] responde a sacudir el teléfono, arrastrar y tirar,
/// y avisa cuando empieza un tiro y cuando quedan quietos. Los dados de [held] se muestran
/// apartados abajo y no se mueven.
class DiceTable extends StatefulWidget {
  final DiceTableController controller;
  final bool armed;
  final List<bool> held;
  final int diceStyle, felt;
  final double gain;
  final void Function(int die)? onTapDie;
  final VoidCallback? onRollStart;
  final void Function(List<int> faces)? onSettled;
  final List<int>? initialFaces;
  final bool frozen; // para capturas de prueba
  /// Cuántos dados, el estilo de cada uno (si no, [diceStyle]) y si se muestra la bandeja de guardados.
  final int count;
  final List<int>? styles;
  final bool tray;
  const DiceTable({
    this.count = 5,
    this.styles,
    this.tray = true,
    super.key,
    required this.controller,
    required this.armed,
    required this.held,
    this.diceStyle = 0,
    this.felt = 0,
    this.gain = 1.6,
    this.onTapDie,
    this.onRollStart,
    this.onSettled,
    this.initialFaces,
    this.frozen = false,
  });

  @override
  State<DiceTable> createState() => _DiceTableState();
}

class _DiceTableState extends State<DiceTable> with SingleTickerProviderStateMixin {
  final _audio = GameAudio.instance;
  final _rnd = Random();
  late final Ticker _ticker;
  DiceWorld? _world;
  Size _size = Size.zero;
  Duration _last = Duration.zero;
  StreamSubscription? _accSub;
  bool _hasSensor = false, _rolling = false;
  DateTime _lastSensor = DateTime(2000);
  V3? _sensor, _sensorAvg;
  int _landSign = 1; // en horizontal: hacia qué lado está girado el teléfono
  bool _landscape = false;
  double _shake = 0; // cuánto se está sacudiendo (m/s² fuera de lo normal)
  double _rollStart = 0, _lastShakeAt = -10, _stable = 0;
  double _lastSoundAt = -1, _lastBuzzAt = -1;
  int _soundFlip = 0;
  final List<double> _recentSounds = [];
  int _drag = -1;
  Offset _dragPos = Offset.zero;
  List<bool> _held = List.filled(5, false);
  int get _n => widget.count;

  static const _depthScale = 1.13;

  @override
  void initState() {
    super.initState();
    widget.controller._s = this;
    _held = List.of(widget.held);
    _audio.load();
    _ticker = createTicker(_tick);
    if (!widget.frozen) _ticker.start();
    try {
      _accSub = accelerometerEventStream(samplingPeriod: SensorInterval.gameInterval).listen((e) {
        _hasSensor = true;
        _lastSensor = DateTime.now();
        // el sensor mide en ejes del aparato (como si estuviera vertical); con la pantalla
        // acostada hay que girarlos para que coincidan con la caja que se ve
        if (e.x > 3.5) _landSign = 1;
        if (e.x < -3.5) _landSign = -1;
        final v = _landscape ? (_landSign > 0 ? V3(-e.y, e.x, e.z) : V3(e.y, -e.x, e.z)) : V3(e.x, e.y, e.z);
        _sensor = v;
        // sacudida = cuánto se aparta la lectura de su promedio reciente (la gravedad sola no cuenta)
        final avg = _sensorAvg ?? v;
        _shake = _shake * .7 + (v - avg).len * .3;
        _sensorAvg = avg * .92 + v * .08;
      }, onError: (_) {}, cancelOnError: false);
    } catch (_) {}
  }

  @override
  void didUpdateWidget(DiceTable old) {
    super.didUpdateWidget(old);
    widget.controller._s = this;
    if (old.count != widget.count) {
      _world = null;
      _size = Size.zero;
      _held = List.of(widget.held);
      return;
    }
    final w = _world;
    if (w == null) return;
    for (var k = 0; k < _n && k < w.dice.length && k < widget.held.length; k++) {
      final now = widget.held[k];
      if (now == _held[k]) continue;
      final d = w.dice[k];
      if (now) {
        d.held = true;
      } else {
        // vuelve a la caja con la misma cara arriba
        final face = w.topFace(d);
        d.held = false;
        d.asleep = false;
        d.q = DiceWorld.faceUp(face, _rnd.nextDouble() * pi * 2);
        d.p = V3(w.size + _rnd.nextDouble() * (w.width - 2 * w.size), w.size + _rnd.nextDouble() * (w.height - 2 * w.size), w.depth * .6);
        d.v = const V3(0, 0, -100);
        d.w = V3.zero;
      }
    }
    _held = List.of(widget.held);
  }

  @override
  void dispose() {
    if (widget.controller._s == this) widget.controller._s = null;
    _ticker.dispose();
    _accSub?.cancel();
    super.dispose();
  }

  bool get _sensorOk => _hasSensor && DateTime.now().difference(_lastSensor).inMilliseconds < 800;

  void _ensureWorld(Size s) {
    if (_world != null && (s.width - _size.width).abs() < 1 && (s.height - _size.height).abs() < 1 && _world!.dice.length == _n) return;
    final old = _world;
    _size = s;
    final die = (min(s.width, s.height) * (_n <= 5 ? .17 : .2)).clamp(40.0, 80.0);
    final w = DiceWorld(width: s.width / _depthScale, height: s.height / _depthScale, size: die);
    final r = Random(widget.frozen ? 7 : _rnd.nextInt(1 << 30));
    w.place(_n, r);
    final f0 = old?.faces();
    final faces = f0 != null && f0.length == _n ? f0 : widget.initialFaces;
    if (faces != null) {
      w.dropShowing(faces, r);
      if (widget.frozen) {
        for (var k = 0; k < 90; k++) {
          w.step(1 / 60);
        }
      }
    } else if (widget.frozen) {
      w.toss(r);
      for (var k = 0; k < 14; k++) {
        w.step(1 / 60);
      }
    } else {
      w.toss(r, power: .5);
    }
    for (var k = 0; k < _n && k < _held.length; k++) {
      w.dice[k].held = _held[k];
    }
    _world = w;
  }

  void _toss(double power) {
    final w = _world;
    if (w == null) return;
    w.toss(_rnd, power: power);
    _startRoll();
  }

  void _show(List<int> faces) {
    final w = _world;
    if (w == null) return;
    w.dropShowing(faces, _rnd, skip: {for (var k = 0; k < _n && k < _held.length; k++) if (_held[k]) k});
  }

  void _startRoll() {
    if (_rolling) return;
    _rolling = true;
    _stable = 0;
    _rollStart = _world?.time ?? 0;
    widget.onRollStart?.call();
  }

  void _tick(Duration now) {
    final w = _world;
    if (w == null) {
      _last = now;
      return;
    }
    final dt = ((now - _last).inMicroseconds / 1e6).clamp(0.0, 1 / 20);
    _last = now;
    // el tiro empieza recién cuando se sacude de verdad (no por la inclinación ni por un dado que se acomoda)
    final shaking = _sensorOk && _shake > 2.4;
    if (shaking) _lastShakeAt = w.time;
    if (widget.armed && !_rolling && shaking) _startRoll();
    // los dados sienten el teléfono solo mientras dura mi tiro; si no, quedan como sobre una mesa plana
    final sens = _sensor;
    if (widget.armed && _rolling && _sensorOk && sens != null && _drag < 0) {
      w.setSensor(sens.x, sens.y, sens.z, gain: widget.gain);
    } else if (_drag < 0) {
      w.accel = const V3(0, 0, -9.81 * DiceWorld.pxPerMeter);
    }
    w.noWake = !_rolling;
    if (_drag >= 0) _dragStep(w);
    w.step(dt);
    _sounds(w);
    if (_rolling) {
      // termina cuando ningún dado puede darse vuelta solo: cada uno con una cara bien arriba,
      // sin girar y a lo sumo deslizándose despacio (por si el teléfono no está del todo derecho)
      final calm = w.time - _lastShakeAt > .35 && w.time - _rollStart > .5 && _drag < 0;
      final settled = w.dice.every((d) => d.held || d.asleep || (w.flatness(d) > .96 && d.w.len < 2 && d.v.len < 160 && d.contact));
      _stable = calm && settled ? _stable + dt : 0;
      // por las dudas: si pasan varios segundos sin sacudir, el tiro termina igual
      final tooLong = w.time - _lastShakeAt > 5 && w.time - _rollStart > 5;
      if (_stable > .4 || (calm && w.allAsleep) || tooLong) {
        _rolling = false;
        for (final d in w.dice) {
          if (!d.held) {
            d.asleep = true;
            d.v = V3.zero;
            d.w = V3.zero;
          }
        }
        HapticFeedback.selectionClick();
        widget.onSettled?.call(w.faces());
      }
    }
    setState(() {});
  }

  void _sounds(DiceWorld w) {
    final t = w.time;
    _recentSounds.removeWhere((x) => t - x > 1);
    for (final h in w.hits) {
      final d = w.dice[h.die];
      if (t - d.lastSound < .08 || t - _lastSoundAt < .035 || _recentSounds.length >= 14) continue;
      d.lastSound = t;
      _lastSoundAt = t;
      _recentSounds.add(t);
      final vol = (h.speed / 2600).clamp(.12, 1.0);
      _soundFlip++;
      final name = h.wall ? 'dice_wall' : (_soundFlip.isEven ? 'dice_hit1' : 'dice_hit2');
      _audio.play(name, volume: vol);
      if (widget.armed && h.speed > 1700 && t - _lastBuzzAt > .13) {
        _lastBuzzAt = t;
        h.speed > 3800 ? HapticFeedback.mediumImpact() : HapticFeedback.lightImpact();
      }
    }
    w.hits.clear();
  }

  // ---------------- dedo ----------------
  double get _camH => (_world?.depth ?? 160) * _depthScale / (_depthScale - 1);

  Offset _proj(V3 p) {
    final w = _world!;
    final k = _camH / (_camH - p.z);
    return Offset(_size.width / 2 + (p.x - w.width / 2) * k, _size.height / 2 + (p.y - w.height / 2) * k);
  }

  V3 _unproj(Offset o, double z) {
    final w = _world!;
    final k = _camH / (_camH - z);
    return V3(w.width / 2 + (o.dx - _size.width / 2) / k, w.height / 2 + (o.dy - _size.height / 2) / k, z);
  }

  int _dieAt(Offset o) {
    final w = _world;
    if (w == null) return -1;
    var best = -1;
    var bd = w.size * .9;
    for (var k = 0; k < w.dice.length; k++) {
      if (w.dice[k].held) continue;
      final dist = (_proj(w.dice[k].p) - o).distance;
      if (dist < bd) {
        bd = dist;
        best = k;
      }
    }
    return best;
  }

  void _panStart(DragStartDetails d) {
    if (!widget.armed) return;
    final k = _dieAt(d.localPosition);
    _drag = k;
    _dragPos = d.localPosition;
    if (k >= 0) {
      _world!.dice[k].asleep = false;
      _startRoll();
    }
  }

  void _dragStep(DiceWorld w) {
    final die = w.dice[_drag];
    final target = _unproj(_dragPos, w.size * 1.3);
    die.v = (target - die.p) * 18;
    die.w = die.w * .9 + V3(die.v.y, -die.v.x, 0) * .004;
    die.asleep = false;
  }

  void _panEnd(DragEndDetails d) {
    final w = _world;
    if (w == null || _drag < 0) return;
    final die = w.dice[_drag];
    final v = d.velocity.pixelsPerSecond;
    die.v = V3(v.dx, v.dy, 600 + v.distance * .25);
    die.w = V3(v.dy, -v.dx, (_rnd.nextDouble() - .5) * 600) * .02;
    _drag = -1;
    for (final o in w.dice) {
      if (o != die && !o.held) {
        o.asleep = false;
        o.still = 0;
        o.v = o.v + V3(v.dx * .25, v.dy * .25, 400) * (.6 + _rnd.nextDouble() * .4);
        o.w = o.w + V3(_rnd.nextDouble() - .5, _rnd.nextDouble() - .5, _rnd.nextDouble() - .5) * 30;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    _landscape = MediaQuery.of(context).orientation == Orientation.landscape;
    final style = DiceStyle.dice[widget.diceStyle % DiceStyle.dice.length];
    final styles = [for (var k = 0; k < _n; k++) DiceStyle.dice[(widget.styles != null && k < widget.styles!.length ? widget.styles![k] : widget.diceStyle) % DiceStyle.dice.length]];
    final felt = DiceStyle.felts[widget.felt % DiceStyle.felts.length].$2;
    return LayoutBuilder(builder: (context, box) {
      final trayH = widget.tray ? min(70.0, box.maxHeight * .14) : 0.0;
      final boxSize = Size(box.maxWidth, box.maxHeight - trayH);
      _ensureWorld(boxSize);
      final w = _world!;
      final heldIdx = [for (var k = 0; k < _n && k < _held.length; k++) if (_held[k]) k];
      return Column(children: [
        GestureDetector(
          onPanStart: _panStart,
          onPanUpdate: (d) => _dragPos = d.localPosition,
          onPanEnd: _panEnd,
          onTapUp: (d) {
            if (_rolling || widget.onTapDie == null) return;
            final k = _dieAt(d.localPosition);
            if (k >= 0) widget.onTapDie!(k);
          },
          child: CustomPaint(size: boxSize, painter: _BoxPainter(w, _camH, styles, felt, _last.inMicroseconds)),
        ),
        // guardados, apartados
        if (widget.tray) SizedBox(
          height: trayH,
          child: Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF2B160A), Color(0xFF160B04)]),
            ),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              if (heldIdx.isEmpty)
                Text(widget.onTapDie != null && widget.armed ? 'Tocá un dado para guardarlo' : '', style: const TextStyle(color: Colors.white38, fontSize: 12, fontWeight: FontWeight.w700)),
              for (final k in heldIdx)
                GestureDetector(
                  onTap: widget.onTapDie == null || _rolling ? null : () => widget.onTapDie!(k),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 5),
                    child: TweenAnimationBuilder<double>(
                      key: ValueKey('held$k'),
                      tween: Tween(begin: 0, end: 1),
                      duration: const Duration(milliseconds: 380),
                      curve: Curves.easeOutBack,
                      builder: (_, v, c) => Transform.scale(scale: .4 + .6 * v, child: c),
                      child: CustomPaint(
                        size: Size.square(trayH * .78),
                        painter: _StillDiePainter(w.topFace(w.dice[k]), style, trayH * .62, glow: true),
                      ),
                    ),
                  ),
                ),
            ]),
          ),
        ),
      ]);
    });
  }
}

/// Malla de un dado de puntas redondeadas, compartida.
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

  static final Map<int, _Mesh> _cache = {};
  static _Mesh of(double size) => _cache.putIfAbsent(size.round(), () => _Mesh(size / 2, size * .17));
}

const _faceAxes = {
  1: (V3(0, 0, 1), V3(1, 0, 0), V3(0, 1, 0)),
  6: (V3(0, 0, -1), V3(1, 0, 0), V3(0, 1, 0)),
  2: (V3(1, 0, 0), V3(0, 1, 0), V3(0, 0, 1)),
  5: (V3(-1, 0, 0), V3(0, 1, 0), V3(0, 0, 1)),
  3: (V3(0, 1, 0), V3(1, 0, 0), V3(0, 0, 1)),
  4: (V3(0, -1, 0), V3(1, 0, 0), V3(0, 0, 1)),
};
const _pips = {
  1: [(0.0, 0.0)],
  2: [(-1.0, -1.0), (1.0, 1.0)],
  3: [(-1.0, -1.0), (0.0, 0.0), (1.0, 1.0)],
  4: [(-1.0, -1.0), (1.0, -1.0), (-1.0, 1.0), (1.0, 1.0)],
  5: [(-1.0, -1.0), (1.0, -1.0), (0.0, 0.0), (-1.0, 1.0), (1.0, 1.0)],
  6: [(-1.0, -1.0), (-1.0, 0.0), (-1.0, 1.0), (1.0, -1.0), (1.0, 0.0), (1.0, 1.0)],
};

/// Color de un punto de la superficie según el material.
Color _shade(DiceStyle st, V3 n, V3 lu, V3 hv, {double alphaMul = 1, double dark = 1}) {
  final dif = max(0.0, n.dot(lu));
  final sp = pow(max(0.0, n.dot(hv)), st.shine).toDouble() * st.spec;
  var r = st.body.r, g = st.body.g, b = st.body.b;
  if (st.pearl) {
    // nácar: un tornasolado suave que cambia con la inclinación
    final h = (n.x * 140 + n.y * 90 + 200) % 360;
    final ir = HSVColor.fromAHSV(1, h, .22, 1).toColor();
    r = r * .75 + ir.r * .25;
    g = g * .75 + ir.g * .25;
    b = b * .75 + ir.b * .25;
  }
  double k;
  double sr, sg, sb;
  if (st.metal) {
    // metal: poco difuso, reflejo del «cielo» arriba y brillo del mismo color
    final env = .35 + .45 * max(0.0, -n.y) + .25 * n.z;
    k = .2 + .35 * dif + .45 * env;
    sr = 1 * .4 + r * .6;
    sg = 1 * .4 + g * .6;
    sb = 1 * .4 + b * .6;
  } else {
    k = .42 + .1 * n.z + .55 * dif;
    sr = sg = sb = 1;
  }
  k *= dark;
  return Color.from(
    alpha: (st.alpha + (1 - st.alpha) * min(1.0, sp)) * alphaMul,
    red: (r * k + sr * sp).clamp(0.0, 1.0),
    green: (g * k + sg * sp).clamp(0.0, 1.0),
    blue: (b * k + sb * sp).clamp(0.0, 1.0),
  );
}

/// Dibuja un dado (malla con luz + puntos) con una proyección dada.
void _drawDie(Canvas canvas, double size, V3 p, Quat q, DiceStyle style, Offset Function(V3) proj, V3 cam) {
  final mesh = _Mesh.of(size);
  const light = V3(-.45, -.55, .7);
  final lu = light.unit;
  final hv = (lu + const V3(0, 0, 1)).unit;
  final glass = style.alpha < 1;
  final wp = [for (final v in mesh.pos) p + q.rot(v)];
  final wn = [for (final n in mesh.nrm) q.rot(n)];
  final sp = [for (final x in wp) proj(x)];
  final front = <Offset>[], fcol = <Color>[], back = <Offset>[], bcol = <Color>[];
  final colF = [for (final n in wn) _shade(style, n, lu, hv)];
  for (var t = 0; t < mesh.tri.length; t += 3) {
    final a = mesh.tri[t], b = mesh.tri[t + 1], c = mesh.tri[t + 2];
    final n = wn[a] + wn[b] + wn[c];
    final vis = n.dot(cam - wp[a]) > 0;
    if (vis) {
      front.addAll([sp[a], sp[b], sp[c]]);
      fcol.addAll([colF[a], colF[b], colF[c]]);
    } else if (glass) {
      // las caras de atrás se ven a través del cristal, más oscuras
      back.addAll([sp[a], sp[b], sp[c]]);
      for (final k in [a, b, c]) {
        bcol.add(_shade(style, -wn[k], lu, hv, dark: .55, alphaMul: .9));
      }
    }
  }
  final half = size / 2;
  void pips(bool backSide) {
    for (final e in _faceAxes.entries) {
      final (fn, fu, fv) = e.value;
      final n = q.rot(fn);
      final center = p + n * half;
      final facing = n.dot((cam - center).unit);
      if (backSide ? facing > -.08 : facing < .08) continue;
      final u = q.rot(fu), v = q.rot(fv);
      final lit = backSide ? .5 : (.45 + .55 * max(0.0, n.dot(lu))).clamp(0.0, 1.0);
      final one = e.key == 1;
      final pr = size * (one ? .13 : .085);
      final gap = size * .235;
      for (final (ox, oy) in _pips[e.key]!) {
        final pc = center + u * (ox * gap) + v * (oy * gap);
        final path = Path();
        for (var k = 0; k <= 14; k++) {
          final a = k / 14 * pi * 2;
          final o = proj(pc + u * (cos(a) * pr) + v * (sin(a) * pr));
          k == 0 ? path.moveTo(o.dx, o.dy) : path.lineTo(o.dx, o.dy);
        }
        final base = one ? style.one : style.pip;
        if (style.neon && !backSide) {
          // los puntos brillan
          canvas.drawPath(
            path,
            Paint()
              ..color = base.withValues(alpha: .8)
              ..maskFilter = MaskFilter.blur(BlurStyle.normal, size * .06),
          );
          canvas.drawPath(path, Paint()..color = Color.lerp(base, Colors.white, .35)!);
        } else {
          final c = style.neon ? base : Color.lerp(Colors.black, base, lit)!;
          canvas.drawPath(path, Paint()..color = backSide ? c.withValues(alpha: .45) : c);
        }
      }
    }
  }

  if (back.isNotEmpty) {
    canvas.drawVertices(ui.Vertices(VertexMode.triangles, back, colors: bcol), BlendMode.dst, Paint());
    pips(true);
  }
  if (front.isNotEmpty) canvas.drawVertices(ui.Vertices(VertexMode.triangles, front, colors: fcol), BlendMode.dst, Paint());
  pips(false);
}

class _BoxPainter extends CustomPainter {
  final DiceWorld world;
  final double camH;
  final List<DiceStyle> styles;
  final List<Color> felt;
  final int tag;
  _BoxPainter(this.world, this.camH, this.styles, this.felt, this.tag);

  @override
  void paint(Canvas canvas, Size size) {
    final w = world;
    Offset proj(V3 p) {
      final k = camH / (camH - p.z);
      return Offset(size.width / 2 + (p.x - w.width / 2) * k, size.height / 2 + (p.y - w.height / 2) * k);
    }

    final rect = Offset.zero & size;
    final floor = Rect.fromCenter(center: rect.center, width: w.width, height: w.height);
    canvas.drawRect(rect, Paint()..color = const Color(0xFF1A0E06));
    Path quad(Offset a, Offset b, Offset c, Offset d) => Path()
      ..moveTo(a.dx, a.dy)
      ..lineTo(b.dx, b.dy)
      ..lineTo(c.dx, c.dy)
      ..lineTo(d.dx, d.dy)
      ..close();
    void wall(Path p, Offset top, Offset bottom, Color light, Color dark) => canvas.drawPath(p, Paint()..shader = ui.Gradient.linear(top, bottom, [light, dark]));
    wall(quad(rect.topLeft, rect.topRight, floor.topRight, floor.topLeft), Offset(0, rect.top), Offset(0, floor.top), const Color(0xFF7A4A22), const Color(0xFF2B160A));
    wall(quad(rect.bottomLeft, rect.bottomRight, floor.bottomRight, floor.bottomLeft), Offset(0, rect.bottom), Offset(0, floor.bottom), const Color(0xFF3A200D), const Color(0xFF160B04));
    wall(quad(rect.topLeft, rect.bottomLeft, floor.bottomLeft, floor.topLeft), Offset(rect.left, 0), Offset(floor.left, 0), const Color(0xFF6A3E1C), const Color(0xFF261308));
    wall(quad(rect.topRight, rect.bottomRight, floor.bottomRight, floor.topRight), Offset(rect.right, 0), Offset(floor.right, 0), const Color(0xFF452611), const Color(0xFF1C0E05));
    final edge = Paint()
      ..color = const Color(0x55FDE68A)
      ..strokeWidth = 1;
    for (final (a, b) in [(rect.topLeft, floor.topLeft), (rect.topRight, floor.topRight), (rect.bottomLeft, floor.bottomLeft), (rect.bottomRight, floor.bottomRight)]) {
      canvas.drawLine(a, b, edge);
    }
    canvas.drawRect(floor, Paint()..shader = ui.Gradient.radial(floor.center, floor.longestSide * .7, felt, const [0, .6, 1]));
    for (var k = 0; k < 3; k++) {
      canvas.drawRect(
        floor.deflate(k * 5.0 + 2),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 5
          ..color = Colors.black.withValues(alpha: .22 - k * .07),
      );
    }
    canvas.drawRect(
      rect.deflate(1.5),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..color = const Color(0xFF8A5A2B),
    );
    final cam = V3(w.width / 2, w.height / 2, camH);
    for (var di = 0; di < w.dice.length; di++) {
      final d = w.dice[di];
      final style = styles[di % styles.length];
      if (d.held) continue;
      final hgt = (d.p.z - w.half).clamp(0.0, w.depth);
      final c = floor.topLeft + Offset(d.p.x + 4 + hgt * .35, d.p.y + 6 + hgt * .45);
      final rad = w.size * (.62 + hgt / w.depth * .35);
      canvas.drawOval(
        Rect.fromCenter(center: c, width: rad * 2, height: rad * 1.85),
        Paint()
          ..color = (style.alpha < 1 ? Color.lerp(Colors.black, style.body, .45)! : Colors.black).withValues(alpha: .42 * (1 - .55 * hgt / w.depth))
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, 5 + hgt * .08),
      );
    }
    final order = [for (var i = 0; i < w.dice.length; i++) if (!w.dice[i].held) i]..sort((a, b) => w.dice[a].p.z.compareTo(w.dice[b].p.z));
    for (final i in order) {
      final d = w.dice[i];
      _drawDie(canvas, w.size, d.p, d.q, styles[i % styles.length], proj, cam);
    }
  }

  @override
  bool shouldRepaint(_BoxPainter old) => true;
}

/// Un dado quieto mostrando una cara (para la bandeja de guardados y la tabla).
class _StillDiePainter extends CustomPainter {
  final int face;
  final DiceStyle style;
  final double dieSize;
  final bool glow;
  _StillDiePainter(this.face, this.style, this.dieSize, {this.glow = false});

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    if (glow) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromCenter(center: c, width: dieSize * 1.12, height: dieSize * 1.12), Radius.circular(dieSize * .25)),
        Paint()
          ..color = const Color(0xAAFDE68A)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
      );
    }
    // un poco inclinado para que se vea que es 3D
    final q = Quat.axisAngle(const V3(1, -1, 0), .35) * DiceWorld.faceUp(face, .3);
    const camH = 2000.0;
    Offset proj(V3 p) {
      final k = camH / (camH - p.z);
      return Offset(c.dx + p.x * k, c.dy + p.y * k);
    }

    _drawDie(canvas, dieSize, V3.zero, q, style, proj, const V3(0, 0, camH));
  }

  @override
  bool shouldRepaint(_StillDiePainter old) => old.face != face || old.style != style;
}

/// Un dado chico mostrando una cara (para usar fuera de la caja).
class StillDie extends StatelessWidget {
  final int face, style;
  final double size;
  const StillDie({super.key, required this.face, this.style = 0, this.size = 30});
  @override
  Widget build(BuildContext context) => CustomPaint(size: Size.square(size * 1.25), painter: _StillDiePainter(face, DiceStyle.dice[style % DiceStyle.dice.length], size));
}
