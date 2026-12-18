import 'dart:math';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'game_art.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Sonidos y música de los juegos (archivos en assets/sfx, generados con tool/make_sounds.py).
class GameAudio {
  static final instance = GameAudio._();
  GameAudio._();

  /// En las pruebas no hay audio.
  static bool disabled = false;

  bool music = true, sounds = true;
  bool _loaded = false;
  AudioPlayer? _music;
  final _pool = <AudioPlayer>[];
  int _next = 0;

  // no le saca el audio a otras apps (si hay música sonando, se mezcla)
  static final _ctx = AudioContextConfig(focus: AudioContextConfigFocus.mixWithOthers).build();

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final p = await SharedPreferences.getInstance();
      music = p.getBool('game_music') ?? true;
      sounds = p.getBool('game_sounds') ?? true;
    } catch (_) {}
  }

  Future<void> _save() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setBool('game_music', music);
      await p.setBool('game_sounds', sounds);
    } catch (_) {}
  }

  Future<void> setMusic(bool on) async {
    music = on;
    await _save();
    on ? await startMusic(_track) : await stopMusic();
  }

  Future<void> setSounds(bool on) async {
    sounds = on;
    await _save();
  }

  String _track = 'music';

  /// [track]: 'music' (suave) o 'music2' (acción).
  Future<void> startMusic([String track = 'music']) async {
    await load();
    _track = track;
    if (!music || disabled) return;
    try {
      if (_music == null) {
        _music = AudioPlayer();
        await _music!.setAudioContext(_ctx);
        await _music!.setReleaseMode(ReleaseMode.loop);
      }
      await _music!.setVolume(.32);
      await _music!.play(AssetSource('sfx/$_track.wav'));
    } catch (_) {}
  }

  Future<void> stopMusic() async {
    try {
      await _music?.stop();
    } catch (_) {}
  }

  Future<void> pauseMusic() async {
    try {
      await _music?.pause();
    } catch (_) {}
  }

  Future<void> resumeMusic() async {
    if (!music || disabled) return;
    try {
      await _music?.resume();
    } catch (_) {}
  }

  /// Efecto corto (tap, place, drop, capture, crown, splash, boom, sunk, good, bad, win, lose, draw, start, shake).
  Future<void> play(String name, {double volume = .9}) async {
    await load();
    if (!sounds || disabled) return;
    try {
      if (_pool.length < 5) {
        final p = AudioPlayer();
        await p.setAudioContext(_ctx);
        _pool.add(p);
      }
      final p = _pool[_next++ % _pool.length];
      await p.stop();
      await p.play(AssetSource('sfx/$name.wav'), volume: volume);
    } catch (_) {}
  }
}

/// Fondo animado: degradé que respira y burbujas de luz que flotan.
class GameBackdrop extends StatefulWidget {
  final List<Color> colors;
  final Widget child;
  const GameBackdrop({super.key, required this.colors, required this.child});

  @override
  State<GameBackdrop> createState() => _GameBackdropState();
}

class _GameBackdropState extends State<GameBackdrop> with SingleTickerProviderStateMixin {
  // una vuelta completa dura 48 s y todo vuelve exactamente al punto de partida (sin cortes)
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(seconds: 48))..repeat();
  final _dots = List.generate(26, (i) {
    final r = Random(i * 31 + 7);
    // velocidad: 1, 2 o 3 vueltas enteras por ciclo, así al reiniciar quedan en el mismo lugar
    return (r.nextDouble(), r.nextDouble(), 6 + r.nextDouble() * 26, (1 + r.nextInt(3)).toDouble(), r.nextDouble());
  });

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (_, child) => CustomPaint(
        painter: _BackdropPainter(_c.value, widget.colors, _dots),
        child: child,
      ),
      child: widget.child,
    );
  }
}

class _BackdropPainter extends CustomPainter {
  final double v;
  final List<Color> colors;
  final List<(double, double, double, double, double)> dots;
  _BackdropPainter(this.v, this.colors, this.dots);

  @override
  void paint(Canvas canvas, Size size) {
    final a = v * 2 * pi;
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment(cos(a), sin(a)),
          end: Alignment(-cos(a), -sin(a)),
          colors: colors,
        ).createShader(rect),
    );
    // manchas de luz grandes
    for (var k = 0; k < 3; k++) {
      final c = Offset(
        size.width * (.5 + .4 * sin(a + k * 2.1)),
        size.height * (.5 + .35 * cos(a * 2 + k * 1.7)),
      );
      canvas.drawCircle(
        c,
        size.shortestSide * .45,
        Paint()
          ..shader = RadialGradient(colors: [Colors.white.withValues(alpha: .10), Colors.white.withValues(alpha: 0)])
              .createShader(Rect.fromCircle(center: c, radius: size.shortestSide * .45)),
      );
    }
    // burbujas que suben
    for (final (x, y, r, speed, phase) in dots) {
      final yy = ((y - v * speed) % 1.0 + 1.0) % 1.0;
      final xx = x + .03 * sin(a * 3 + phase * 6);
      // se desvanecen al llegar arriba y aparecen suave abajo (no saltan de un borde al otro)
      final edge = (min(yy, 1 - yy) / .12).clamp(0.0, 1.0);
      canvas.drawCircle(
        Offset(xx * size.width, yy * size.height),
        r,
        Paint()..color = Colors.white.withValues(alpha: (.05 + .06 * sin(a * 2 + phase * 6).abs()) * edge),
      );
    }
  }

  @override
  bool shouldRepaint(_BackdropPainter old) => old.v != v;
}

/// Lluvia de papelitos. Cambiá [shot] para dispararla.
class Confetti extends StatefulWidget {
  final int shot;
  const Confetti({super.key, required this.shot});

  @override
  State<Confetti> createState() => _ConfettiState();
}

class _ConfettiState extends State<Confetti> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 3200));
  List<_Bit> _bits = [];

  @override
  void didUpdateWidget(Confetti old) {
    super.didUpdateWidget(old);
    if (widget.shot != old.shot && widget.shot > 0) _fire();
  }

  @override
  void initState() {
    super.initState();
    if (widget.shot > 0) _fire();
  }

  void _fire() {
    final r = Random();
    const palette = [Color(0xFFF43F5E), Color(0xFFFACC15), Color(0xFF22D3EE), Color(0xFFA78BFA), Color(0xFF4ADE80), Color(0xFFFB923C)];
    _bits = List.generate(140, (_) {
      final ang = -pi / 2 + (r.nextDouble() - .5) * 1.9;
      final sp = .7 + r.nextDouble() * .9;
      return _Bit(
        x: .5 + (r.nextDouble() - .5) * .3,
        vx: cos(ang) * sp * .55,
        vy: sin(ang) * sp * 1.3,
        rot: r.nextDouble() * pi,
        vr: (r.nextDouble() - .5) * 14,
        color: palette[r.nextInt(palette.length)],
        w: 6 + r.nextDouble() * 6,
        round: r.nextInt(4) == 0,
      );
    });
    _c.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: AnimatedBuilder(
          animation: _c,
          builder: (context, child) => _c.isAnimating ? CustomPaint(painter: _ConfettiPainter(_c.value, _bits), size: Size.infinite) : const SizedBox.expand(),
        ),
      );
}

class _Bit {
  final double x, vx, vy, rot, vr, w;
  final Color color;
  final bool round;
  _Bit({required this.x, required this.vx, required this.vy, required this.rot, required this.vr, required this.color, required this.w, required this.round});
}

class _ConfettiPainter extends CustomPainter {
  final double t;
  final List<_Bit> bits;
  _ConfettiPainter(this.t, this.bits);

  @override
  void paint(Canvas canvas, Size size) {
    final time = t * 3.2;
    final fade = t < .75 ? 1.0 : (1 - (t - .75) / .25);
    for (final b in bits) {
      final x = (b.x + b.vx * time) * size.width;
      final y = size.height * (.78 + b.vy * time * .55 + .5 * 1.1 * time * time * .55);
      if (y > size.height + 20) continue;
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(b.rot + b.vr * time);
      final p = Paint()..color = b.color.withValues(alpha: fade);
      if (b.round) {
        canvas.drawCircle(Offset.zero, b.w / 2, p);
      } else {
        canvas.drawRect(Rect.fromCenter(center: Offset.zero, width: b.w, height: b.w * .45 * (1 + sin(time * 9 + b.rot).abs())), p);
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_ConfettiPainter old) => old.t != t;
}

/// Algo que late suave (para el turno activo, las casillas posibles, etc.).
class Beat extends StatefulWidget {
  final Widget child;
  final bool on;
  final double scale;
  final Duration period;
  const Beat({super.key, required this.child, this.on = true, this.scale = 1.08, this.period = const Duration(milliseconds: 900)});

  @override
  State<Beat> createState() => _BeatState();
}

class _BeatState extends State<Beat> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: widget.period);

  @override
  void initState() {
    super.initState();
    if (widget.on) _c.repeat(reverse: true);
  }

  @override
  void didUpdateWidget(Beat old) {
    super.didUpdateWidget(old);
    if (widget.on && !_c.isAnimating) _c.repeat(reverse: true);
    if (!widget.on && _c.isAnimating) {
      _c.stop();
      _c.value = 0;
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ScaleTransition(
        scale: Tween(begin: 1.0, end: widget.scale).animate(CurvedAnimation(parent: _c, curve: Curves.easeInOut)),
        child: widget.child,
      );
}

/// Aparece con un rebote (cada vez que cambia [k]).
class PopIn extends StatelessWidget {
  final Object k;
  final Widget child;
  final Duration duration;
  const PopIn({super.key, required this.k, required this.child, this.duration = const Duration(milliseconds: 420)});

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        key: ValueKey(k),
        tween: Tween(begin: 0, end: 1),
        duration: duration,
        curve: Curves.elasticOut,
        builder: (_, v, c) => Transform.scale(scale: v.clamp(0, 1.4), child: c),
        child: child,
      );
}

/// Envuelve la pantalla de un juego: al tocar «atrás» (el gesto o el botón del teléfono, la flecha de
/// arriba o Esc en la PC) pregunta antes de salir, para no perder la partida por un toque sin querer.
/// Los botones propios del juego para salir siguen saliendo directo.
class ExitGuard extends StatefulWidget {
  final Widget child;
  const ExitGuard({super.key, required this.child});
  @override
  State<ExitGuard> createState() => _ExitGuardState();
}

class _ExitGuardState extends State<ExitGuard> {
  bool _asking = false;

  Future<void> _ask() async {
    if (_asking || !mounted) return;
    _asking = true;
    final go = await showDialog<bool>(
      context: context,
      barrierColor: Colors.black54,
      builder: (c) => const Dialog(backgroundColor: Colors.transparent, elevation: 0, insetPadding: EdgeInsets.all(24), child: _ExitCard()),
    );
    _asking = false;
    if (go == true && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    // todos los juegos usan la letra gordita y redonda (los textos que cada juego dibuja a mano quedan como estaban)
    final th = Theme.of(context);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _ask();
      },
      child: CallbackShortcuts(
        bindings: {const SingleActivator(LogicalKeyboardKey.escape): _ask},
        child: Theme(
          data: th.copyWith(textTheme: th.textTheme.apply(fontFamily: 'Lilita'), primaryTextTheme: th.primaryTextTheme.apply(fontFamily: 'Lilita')),
          child: widget.child,
        ),
      ),
    );
  }
}

/// El cartel de «¿salir?» con el mismo estilo de los juegos: tablón de madera y botones dibujados.
class _ExitCard extends StatefulWidget {
  const _ExitCard();
  @override
  State<_ExitCard> createState() => _ExitCardState();
}

class _ExitCardState extends State<_ExitCard> {
  @override
  void initState() {
    super.initState();
    loadArt(const ['u_panel', 'u_pill_red', 'u_pill_green'], () {
      if (mounted) setState(() {});
    });
  }

  Widget _pill(String label, String art, Color fallback, VoidCallback onTap) {
    final img = gemArt[art];
    return GestureDetector(
      onTap: onTap,
      child: CustomPaint(
        painter: img == null ? null : Slice3(img, false),
        child: Container(
          height: 52,
          padding: const EdgeInsets.symmetric(horizontal: 20),
          alignment: Alignment.center,
          decoration: img != null ? null : BoxDecoration(color: fallback, borderRadius: BorderRadius.circular(26), border: Border.all(color: const Color(0xFF0B0B12), width: 3)),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(label,
                maxLines: 1,
                style: const TextStyle(fontFamily: 'Lilita', color: Colors.white, fontSize: 19, shadows: [Shadow(color: Color(0xAA000000), offset: Offset(0, 2), blurRadius: 2)])),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final panel = gemArt['u_panel'];
    final body = Padding(
      padding: const EdgeInsets.fromLTRB(26, 26, 26, 24),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Text('¿Salir del juego?',
            textAlign: TextAlign.center,
            style: TextStyle(fontFamily: 'Lilita', color: Colors.white, fontSize: 27, shadows: [Shadow(color: Color(0xCC000000), offset: Offset(0, 3), blurRadius: 3)])),
        const SizedBox(height: 8),
        const Text('Si salís ahora, podés perder la partida.',
            textAlign: TextAlign.center, style: TextStyle(fontFamily: 'Lilita', color: Color(0xFFFDE68A), fontSize: 16, height: 1.2)),
        const SizedBox(height: 20),
        Row(children: [
          Expanded(child: _pill('Salir', 'u_pill_red', const Color(0xFFDC2626), () => Navigator.pop(context, true))),
          const SizedBox(width: 12),
          Expanded(flex: 2, child: _pill('Seguir jugando', 'u_pill_green', const Color(0xFF16A34A), () => Navigator.pop(context, false))),
        ]),
      ]),
    );
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 400),
      child: panel != null
          ? CustomPaint(painter: Slice9(panel), child: body)
          : Container(
              decoration: BoxDecoration(color: const Color(0xFF7A4A21), borderRadius: BorderRadius.circular(24), border: Border.all(color: const Color(0xFF0B0B12), width: 4)),
              child: body,
            ),
    );
  }
}

/// Mover fichas arrastrándolas sobre un tablero en cuadrícula (además de tocar origen y destino).
/// Al empezar a arrastrar una ficha propia la elige; mientras se arrastra, un aro sigue al dedo y se
/// marca la casilla de abajo si se puede soltar ahí; al soltar, mueve.
/// [columns] solo: para juegos donde se elige una columna (se arrastra la ficha por arriba y se suelta).
class BoardDrag extends StatefulWidget {
  final Widget child;
  final int cols, rows;
  final bool columnsOnly;
  final bool Function(int row, int col) canStart;
  final void Function(int row, int col) onStart;
  final bool Function(int row, int col) isTarget;
  final void Function(int row, int col) onDrop;
  /// Avisa cuando empieza o termina un arrastre (para frenar el desplazamiento del tablero ampliado).
  final void Function(bool dragging)? onDragging;
  final Color color;
  const BoardDrag({
    super.key,
    required this.child,
    required this.cols,
    required this.rows,
    required this.canStart,
    required this.onStart,
    required this.isTarget,
    required this.onDrop,
    this.onDragging,
    this.columnsOnly = false,
    this.color = Colors.white,
  });
  @override
  State<BoardDrag> createState() => _BoardDragState();
}

class _BoardDragState extends State<BoardDrag> {
  Offset? _down, _pos;
  (int, int)? _from;
  bool _drag = false;
  int? _pointer;

  void _end() {
    if (_drag) widget.onDragging?.call(false);
    setState(() {
      _down = _pos = null;
      _from = null;
      _drag = false;
      _pointer = null;
    });
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final cw = box.maxWidth / widget.cols, ch = box.maxHeight / widget.rows;
        (int, int) cell(Offset o) => ((o.dy / ch).floor().clamp(0, widget.rows - 1), (o.dx / cw).floor().clamp(0, widget.cols - 1));
        return Listener(
          onPointerDown: (e) {
            if (_pointer != null) return; // un solo dedo (con dos es el pellizco para acercar)
            final c = cell(e.localPosition);
            if (!widget.canStart(c.$1, c.$2)) return;
            _pointer = e.pointer;
            _down = e.localPosition;
            _from = c;
          },
          onPointerMove: (e) {
            if (e.pointer != _pointer || _down == null) return;
            if (!_drag) {
              // hasta que no se corre un poco es un toque común
              if ((e.localPosition - _down!).distance < 20) return;
              _drag = true;
              widget.onDragging?.call(true);
              widget.onStart(_from!.$1, _from!.$2);
            }
            setState(() => _pos = e.localPosition);
          },
          onPointerUp: (e) {
            if (e.pointer != _pointer) return;
            final was = _drag, from = _from;
            final c = cell(e.localPosition);
            _end();
            if (!was || from == null) return;
            if (widget.columnsOnly) {
              widget.onDrop(0, c.$2);
            } else if (c != from && widget.isTarget(c.$1, c.$2)) {
              widget.onDrop(c.$1, c.$2);
            }
          },
          onPointerCancel: (e) {
            if (e.pointer == _pointer) _end();
          },
          child: Stack(children: [
            widget.child,
            if (_drag && _pos != null)
              Positioned.fill(
                child: IgnorePointer(
                  child: CustomPaint(painter: _DragPainter(_pos!, cell(_pos!), cw, ch, widget.columnsOnly, widget.columnsOnly || widget.isTarget(cell(_pos!).$1, cell(_pos!).$2), widget.color)),
                ),
              ),
          ]),
        );
      });
}

class _DragPainter extends CustomPainter {
  final Offset pos;
  final (int, int) cell;
  final double cw, ch;
  final bool column, ok;
  final Color color;
  _DragPainter(this.pos, this.cell, this.cw, this.ch, this.column, this.ok, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    // dónde caería: la casilla (o la columna entera) de abajo del dedo
    final target = column ? Rect.fromLTWH(cell.$2 * cw, 0, cw, size.height) : Rect.fromLTWH(cell.$2 * cw, cell.$1 * ch, cw, ch);
    if (ok) {
      canvas.drawRect(target, Paint()..color = const Color(0xFF4ADE80).withValues(alpha: column ? .18 : .42));
      canvas.drawRect(target.deflate(1.5), Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..color = const Color(0xFF4ADE80));
    }
    // la ficha «en la mano»: un aro que sigue al dedo (un poco más arriba, para que no lo tape)
    final c = column ? Offset(pos.dx.clamp(cw / 2, size.width - cw / 2), ch / 2) : pos - Offset(0, ch * .55);
    final r = (cw < ch ? cw : ch) * .44;
    canvas.drawCircle(c, r, Paint()
      ..color = color.withValues(alpha: .28)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6));
    canvas.drawCircle(c, r, Paint()..color = color.withValues(alpha: .35));
    canvas.drawCircle(c, r, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.5
      ..color = ok ? Colors.white : Colors.white54);
  }

  @override
  bool shouldRepaint(covariant _DragPainter old) => old.pos != pos || old.ok != ok || old.cell != cell;
}
