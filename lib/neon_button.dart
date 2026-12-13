import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Botón de los juegos de cartas: vidrio oscuro con borde de neón, brillo que respira cuando
/// está disponible y un pequeño hundimiento al tocarlo.
class NeonButton extends StatefulWidget {
  final String label;
  final IconData? icon;
  final Color color;
  final VoidCallback? onTap;
  final double height;
  final bool loud; // acción principal: relleno más intenso
  const NeonButton({super.key, required this.label, required this.color, this.icon, this.onTap, this.height = 56, this.loud = false});

  @override
  State<NeonButton> createState() => _NeonButtonState();
}

class _NeonButtonState extends State<NeonButton> with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 1800))..repeat(reverse: true);
  bool _down = false;

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final on = widget.onTap != null;
    final c = widget.color;
    return GestureDetector(
      onTapDown: on ? (_) => setState(() => _down = true) : null,
      onTapCancel: on ? () => setState(() => _down = false) : null,
      onTapUp: on ? (_) => setState(() => _down = false) : null,
      onTap: on
          ? () {
              HapticFeedback.selectionClick();
              widget.onTap!();
            }
          : null,
      child: AnimatedScale(
        scale: _down ? .94 : 1,
        duration: const Duration(milliseconds: 110),
        child: AnimatedBuilder(
          animation: _pulse,
          builder: (_, child) {
            final p = on ? _pulse.value : 0.0;
            return Container(
              height: widget.height,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: on
                      ? [
                          Color.lerp(const Color(0xFF0B1020), c, widget.loud ? .75 : .38)!,
                          Color.lerp(const Color(0xFF05070F), c, widget.loud ? .45 : .14)!,
                        ]
                      : const [Color(0x55202430), Color(0x55101218)],
                ),
                border: Border.all(color: on ? Color.lerp(c, Colors.white, .25)!.withValues(alpha: .65 + .35 * p) : Colors.white12, width: on ? 1.8 : 1),
                boxShadow: on
                    ? [
                        BoxShadow(color: c.withValues(alpha: .25 + .3 * p), blurRadius: 10 + 10 * p, spreadRadius: .5),
                        const BoxShadow(color: Color(0x88000000), blurRadius: 6, offset: Offset(0, 3)),
                      ]
                    : null,
              ),
              child: child,
            );
          },
          child: Stack(children: [
            // reflejo de vidrio en la mitad de arriba
            Positioned(
              left: 6,
              right: 6,
              top: 3,
              height: widget.height * .38,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.white.withValues(alpha: on ? .18 : .05), Colors.white.withValues(alpha: 0)]),
                ),
              ),
            ),
            Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  if (widget.icon != null) ...[
                    Icon(widget.icon, size: 22, color: on ? Colors.white : Colors.white30, shadows: on ? [Shadow(color: c, blurRadius: 10)] : null),
                    const SizedBox(width: 6),
                  ],
                  Flexible(
                    child: Text(
                      widget.label,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: on ? Colors.white : Colors.white30,
                        fontWeight: FontWeight.w900,
                        fontSize: 14,
                        letterSpacing: .6,
                        height: 1.05,
                        shadows: on ? [Shadow(color: c, blurRadius: 8)] : null,
                      ),
                    ),
                  ),
                ]),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}
