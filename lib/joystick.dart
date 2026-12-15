import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Pad circular que se maneja arrastrando el dedo.
/// Avisa la posición del dedo de -1 a 1 en cada eje ([onMove]) y, si se pide,
/// la dirección en 4 sentidos cuando cambia ([onDir]).
class Joystick extends StatefulWidget {
  final double size;
  final Color color;
  final void Function(Offset v)? onMove;
  final void Function((int, int) d)? onDir;
  const Joystick({super.key, this.size = 150, this.color = const Color(0xFF22D3EE), this.onMove, this.onDir});

  @override
  State<Joystick> createState() => _JoystickState();
}

class _JoystickState extends State<Joystick> {
  Offset _knob = Offset.zero; // -1..1
  (int, int)? _dir;
  bool _down = false;

  void _set(Offset local) {
    final r = widget.size / 2;
    var v = (local - Offset(r, r)) / (r * .72);
    if (v.distance > 1) v = v / v.distance;
    setState(() => _knob = v);
    widget.onMove?.call(v);
    if (widget.onDir != null && v.distance > .42) {
      final d = v.dx.abs() > v.dy.abs() ? (v.dx > 0 ? 1 : -1, 0) : (0, v.dy > 0 ? 1 : -1);
      // para cambiar de dirección, la nueva tiene que ganar con claridad: cerca de la diagonal no salta de una a otra
      final cur = _dir;
      final major = max(v.dx.abs(), v.dy.abs()), minor = min(v.dx.abs(), v.dy.abs());
      final clear = cur == null || (d.$1 == -cur.$1 && d.$2 == -cur.$2) || major > minor * 1.5;
      if (d != _dir && clear) {
        _dir = d;
        HapticFeedback.selectionClick();
        widget.onDir!(d);
      }
    }
  }

  void _release() {
    setState(() {
      _knob = Offset.zero;
      _down = false;
      _dir = null;
    });
    widget.onMove?.call(Offset.zero);
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.size, c = widget.color;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onPanDown: (d) {
        _down = true;
        _set(d.localPosition);
      },
      onPanUpdate: (d) => _set(d.localPosition),
      onPanEnd: (_) => _release(),
      onPanCancel: _release,
      child: SizedBox(
        width: s,
        height: s,
        child: CustomPaint(painter: _PadPainter(_knob, c, _down, _dir)),
      ),
    );
  }
}

class _PadPainter extends CustomPainter {
  final Offset knob;
  final Color color;
  final bool down;
  final (int, int)? dir;
  _PadPainter(this.knob, this.color, this.down, this.dir);

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.width / 2;
    final o = Offset(r, r);
    // base de vidrio con anillo de luz
    canvas.drawCircle(
        o,
        r * .95,
        Paint()
          ..shader = RadialGradient(colors: [Colors.white.withValues(alpha: .10), Colors.white.withValues(alpha: .03)])
              .createShader(Rect.fromCircle(center: o, radius: r)));
    canvas.drawCircle(
        o,
        r * .93,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..color = color.withValues(alpha: down ? .9 : .5)
          ..maskFilter = const MaskFilter.blur(BlurStyle.solid, 4));
    // flechitas de guía (la elegida se ilumina)
    for (final (dx, dy) in const [(0, -1), (-1, 0), (0, 1), (1, 0)]) {
      final on = dir == (dx, dy);
      final c = o + Offset(dx * r * .72, dy * r * .72);
      final ang = atan2(dy.toDouble(), dx.toDouble());
      final path = Path()
        ..moveTo(c.dx + cos(ang) * r * .1, c.dy + sin(ang) * r * .1)
        ..lineTo(c.dx + cos(ang + 2.3) * r * .09, c.dy + sin(ang + 2.3) * r * .09)
        ..lineTo(c.dx + cos(ang - 2.3) * r * .09, c.dy + sin(ang - 2.3) * r * .09)
        ..close();
      canvas.drawPath(path, Paint()..color = on ? color : Colors.white.withValues(alpha: .35));
    }
    // perilla
    final k = o + knob * (r * .55);
    canvas.drawCircle(k, r * .36, Paint()
      ..color = color.withValues(alpha: .45)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, r * .18));
    canvas.drawCircle(
        k,
        r * .3,
        Paint()
          ..shader = RadialGradient(center: const Alignment(-.35, -.4), colors: [Colors.white, color, Color.lerp(color, Colors.black, .4)!])
              .createShader(Rect.fromCircle(center: k, radius: r * .3)));
  }

  @override
  bool shouldRepaint(_PadPainter old) => old.knob != knob || old.down != down || old.dir != dir;
}
