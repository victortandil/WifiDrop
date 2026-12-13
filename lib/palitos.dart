import 'package:flutter/material.dart';

void precachePalitos(BuildContext context) {
  for (var k = 1; k <= 5; k++) {
    precacheImage(AssetImage('assets/palitos/p$k.webp'), context);
  }
}

/// Tanteador con fósforos, de a cinco (cuatro en cuadrado y uno cruzado), como en la mesa.
/// Cuando se suma un palito, el cuadrado que cambió aparece con un pequeño salto.
class Palitos extends StatelessWidget {
  final int points, target;
  final double size; // lado de cada cuadrado
  final bool twoRows; // a 30: malas arriba y buenas abajo
  const Palitos({super.key, required this.points, required this.target, this.size = 24, this.twoRows = false});

  @override
  Widget build(BuildContext context) {
    final groups = (target / 5).ceil();
    final cells = <Widget>[];
    for (var g = 0; g < groups; g++) {
      final n = (points - g * 5).clamp(0, 5);
      if (target == 30 && g == 3 && !twoRows) {
        // separación entre las malas y las buenas
        cells.add(Container(width: 1.5, height: size, margin: const EdgeInsets.symmetric(horizontal: 3), color: const Color(0x99FDE68A)));
      }
      cells.add(SizedBox(
        width: size,
        height: size,
        child: n == 0
            ? Container(margin: EdgeInsets.all(size * .14), decoration: BoxDecoration(border: Border.all(color: Colors.white12), borderRadius: BorderRadius.circular(3)))
            : TweenAnimationBuilder<double>(
                key: ValueKey('pal$g-$n'),
                tween: Tween(begin: 0, end: 1),
                duration: const Duration(milliseconds: 650),
                curve: Curves.elasticOut,
                builder: (_, v, c) => Transform.scale(scale: .5 + .5 * v, child: c),
                child: Image.asset('assets/palitos/p$n.webp', fit: BoxFit.contain, filterQuality: FilterQuality.medium, gaplessPlayback: true),
              ),
      ));
    }
    if (twoRows && target == 30) {
      return Column(mainAxisSize: MainAxisSize.min, children: [
        Row(mainAxisSize: MainAxisSize.min, children: cells.sublist(0, 3)),
        Container(width: size * 3, height: 1.2, margin: const EdgeInsets.symmetric(vertical: 2), color: const Color(0x88FDE68A)),
        Row(mainAxisSize: MainAxisSize.min, children: cells.sublist(3)),
      ]);
    }
    return Row(mainAxisSize: MainAxisSize.min, children: cells);
  }
}
