import 'package:flutter/material.dart';

import 'spanish_deck.dart';

export 'spanish_deck.dart';

const spanishSuitColors = [Color(0xFF1D4ED8), Color(0xFF15803D), Color(0xFFB45309), Color(0xFFB91C1C)];

void precacheSpanish(BuildContext context) {
  for (var i = 0; i < 48; i++) {
    precacheImage(AssetImage('assets/cards_es/e$i.webp'), context);
  }
  precacheImage(const AssetImage('assets/cards_es/back.webp'), context);
  precacheImage(const AssetImage('assets/cards_es/joker.webp'), context);
}

class SpanishCard extends StatelessWidget {
  final int id;
  final bool up;
  final double w;
  final bool selected, dim;
  const SpanishCard({super.key, required this.id, required this.up, required this.w, this.selected = false, this.dim = false});

  @override
  Widget build(BuildContext context) {
    final r = BorderRadius.circular(w * .09);
    final img = Image.asset(
      up ? (id >= 48 ? 'assets/cards_es/joker.webp' : 'assets/cards_es/e$id.webp') : 'assets/cards_es/back.webp',
      fit: BoxFit.fill,
      filterQuality: FilterQuality.medium,
      gaplessPlayback: true,
      errorBuilder: (_, __, ___) => Container(color: const Color(0xFFFDF8EC), alignment: Alignment.center, child: Text(up ? (id >= 48 ? 'Comodín' : esName(id)) : '', textAlign: TextAlign.center)),
    );
    return AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      width: w,
      height: w * 1.55,
      decoration: BoxDecoration(
        borderRadius: r,
        boxShadow: [
          if (selected) const BoxShadow(color: Color(0xCCFACC15), blurRadius: 14, spreadRadius: 2),
          const BoxShadow(color: Color(0x66000000), blurRadius: 4, offset: Offset(0, 2)),
        ],
      ),
      child: ClipRRect(
        borderRadius: r,
        child: Stack(fit: StackFit.expand, children: [
          img,
          if (up && id < 48)
            Positioned(
              left: 0,
              top: 0,
              child: Container(
                padding: EdgeInsets.symmetric(horizontal: w * .06, vertical: w * .02),
                decoration: BoxDecoration(color: const Color(0xF2FDF8EC), borderRadius: BorderRadius.only(bottomRight: Radius.circular(w * .1))),
                child: Text('${esNumber(id)}', style: TextStyle(color: spanishSuitColors[esSuit(id)], fontWeight: FontWeight.w900, fontSize: w * .26, height: 1)),
              ),
            ),
          if (selected) DecoratedBox(decoration: BoxDecoration(borderRadius: r, border: Border.all(color: const Color(0xFFFACC15), width: 3))),
          if (dim) const ColoredBox(color: Color(0x66000000)),
        ]),
      ),
    );
  }
}
