import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Una carta de la mano que se puede jugar deslizándola hacia la mesa (hacia arriba).
/// Mientras se arrastra, la carta sigue al dedo; si se suelta con poco recorrido, vuelve a su lugar.
class SwipeCard extends StatefulWidget {
  final Widget child;
  final bool enabled;
  final VoidCallback onPlay;
  final VoidCallback? onTap;
  const SwipeCard({super.key, required this.child, required this.enabled, required this.onPlay, this.onTap});

  @override
  State<SwipeCard> createState() => _SwipeCardState();
}

class _SwipeCardState extends State<SwipeCard> {
  Offset _d = Offset.zero;
  bool _drag = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: widget.onTap,
      onPanStart: widget.enabled ? (_) => setState(() => _drag = true) : null,
      onPanUpdate: widget.enabled ? (e) => setState(() => _d += e.delta) : null,
      onPanEnd: widget.enabled
          ? (e) {
              final v = e.velocity.pixelsPerSecond.dy;
              final play = _d.dy < -70 || v < -650;
              setState(() {
                _drag = false;
                _d = Offset.zero;
              });
              if (play) {
                HapticFeedback.mediumImpact();
                widget.onPlay();
              }
            }
          : null,
      child: AnimatedContainer(
        duration: _drag ? Duration.zero : const Duration(milliseconds: 220),
        curve: Curves.easeOutBack,
        transform: Matrix4.translationValues(_d.dx * .6, _d.dy.clamp(-400.0, 40.0), 0)..rotateZ(_d.dx * .002),
        child: AnimatedScale(scale: _drag ? 1.08 : 1, duration: const Duration(milliseconds: 150), child: widget.child),
      ),
    );
  }
}
