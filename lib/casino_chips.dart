import 'package:flutter/material.dart';

/// Fichas de casino con su valor (de menor a mayor).
const chipValues = [
  (1, 'white', Color(0xFF1E293B)),
  (5, 'red', Colors.white),
  (10, 'blue', Colors.white),
  (25, 'green', Colors.white),
  (50, 'cyan', Colors.white),
  (100, 'black', Colors.white),
  (250, 'pink', Colors.white),
  (500, 'purple', Colors.white),
  (1000, 'yellow', Color(0xFF3B2A00)),
  (5000, 'orange', Colors.white),
];

String _label(int v) => v >= 1000 ? '${v ~/ 1000}K' : '$v';

void precacheChips(BuildContext context) {
  for (final (_, n, _) in chipValues) {
    precacheImage(AssetImage('assets/chips/chip_$n.webp'), context);
  }
}

/// Una ficha vista desde arriba, con el número en el centro.
class CasinoChip extends StatelessWidget {
  final int value;
  final double size;
  final bool label;
  const CasinoChip({super.key, required this.value, required this.size, this.label = true});

  @override
  Widget build(BuildContext context) {
    final c = chipValues.lastWhere((e) => e.$1 <= value, orElse: () => chipValues.first);
    return SizedBox(
      width: size,
      height: size,
      child: Stack(alignment: Alignment.center, children: [
        Container(
          decoration: const BoxDecoration(shape: BoxShape.circle, boxShadow: [BoxShadow(color: Color(0x99000000), blurRadius: 3, offset: Offset(0, 1.5))]),
          child: Image.asset('assets/chips/chip_${c.$2}.webp', width: size, height: size, filterQuality: FilterQuality.medium),
        ),
        if (label && size >= 18)
          Text(_label(c.$1),
              style: TextStyle(fontFamily: 'Roboto', color: c.$3, fontWeight: FontWeight.w900, fontSize: size * (c.$1 >= 1000 ? .3 : .34), height: 1)),
      ]),
    );
  }
}

/// Cómo se arma un monto con fichas (las más grandes primero).
List<int> chipsFor(int amount, {int maxChips = 8}) {
  final out = <int>[];
  var left = amount;
  for (final (v, _, _) in chipValues.reversed) {
    while (left >= v && out.length < maxChips) {
      out.add(v);
      left -= v;
    }
  }
  return out;
}

/// Pila de fichas que representa un monto; cada ficha nueva cae con un rebote.
class ChipPile extends StatelessWidget {
  final int amount;
  final double size;
  final int maxChips;
  const ChipPile({super.key, required this.amount, required this.size, this.maxChips = 6});

  @override
  Widget build(BuildContext context) {
    final chips = chipsFor(amount, maxChips: maxChips);
    if (chips.isEmpty) return SizedBox(width: size, height: size);
    // de a columnas por valor, como se apilan en la mesa
    final cols = <List<int>>[];
    for (final v in chips) {
      if (cols.isEmpty || cols.last.first != v) {
        cols.add([v]);
      } else {
        cols.last.add(v);
      }
    }
    final step = size * .13;
    final tallest = cols.map((c) => c.length).reduce((a, b) => a > b ? a : b);
    return SizedBox(
      width: size * (1 + (cols.length - 1) * .62),
      height: size + (tallest - 1) * step,
      child: Stack(clipBehavior: Clip.none, children: [
        for (var ci = 0; ci < cols.length; ci++)
          for (var k = 0; k < cols[ci].length; k++)
            Positioned(
              left: ci * size * .62,
              bottom: k * step,
              child: TweenAnimationBuilder<double>(
                key: ValueKey('$ci$k${cols[ci].first}'),
                tween: Tween(begin: 0, end: 1),
                duration: Duration(milliseconds: 260 + 50 * k),
                curve: Curves.easeOutBack,
                builder: (_, v, c) => Transform.translate(offset: Offset(0, -18 * (1 - v)), child: Opacity(opacity: v.clamp(0, 1), child: c)),
                child: CasinoChip(value: cols[ci][k], size: size, label: k == cols[ci].length - 1),
              ),
            ),
      ]),
    );
  }
}
