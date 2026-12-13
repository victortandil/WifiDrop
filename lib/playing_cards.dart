import 'package:flutter/material.dart';

/// Naipes franceses dibujados (sin imágenes): 0..51, palo = id ~/ 13 (0 ♠, 1 ♥, 2 ♦, 3 ♣),
/// número = id % 13 (0 = A … 12 = K).
const cardRanks = ['A', '2', '3', '4', '5', '6', '7', '8', '9', '10', 'J', 'Q', 'K'];
bool cardRed(int id) => id ~/ 13 == 1 || id ~/ 13 == 2;

/// Carga las imágenes de las cartas de antemano (así no aparecen en blanco al repartir).
void precacheCards(BuildContext context) {
  for (var i = 0; i < 52; i++) {
    precacheImage(AssetImage('assets/cards/c$i.webp'), context);
  }
  precacheImage(const AssetImage('assets/cards/back.webp'), context);
}

/// El tapete verde con marco dorado, estirado sin deformar las esquinas.
class FeltMat extends StatelessWidget {
  final Widget? child;
  const FeltMat({super.key, this.child});
  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: const BoxDecoration(
          image: DecorationImage(
            image: AssetImage('assets/cards_es/tapete.webp'),
            fit: BoxFit.fill,
            scale: 3.2,
            centerSlice: Rect.fromLTRB(200, 200, 1144, 556),
          ),
        ),
        child: child,
      );
}

class PlayingCard extends StatelessWidget {
  final int id;
  final bool up;
  final double w;
  const PlayingCard({super.key, required this.id, required this.up, required this.w});

  static const _gold = Color(0xFFD4AF37);

  /// Si se usan las cartas ilustradas (imágenes) o las dibujadas.
  static bool illustrated = true;

  @override
  Widget build(BuildContext context) {
    if (illustrated) return _image(context);
    return _drawn(context);
  }

  /// Carta ilustrada: la imagen, con el número y el palo bien grandes arriba a la izquierda
  /// (las esquinas originales son muy chicas para cuando las cartas están encimadas).
  Widget _image(BuildContext context) {
    final r = BorderRadius.circular(w * .09);
    const shadow = [BoxShadow(color: Color(0x55000000), blurRadius: 4, offset: Offset(0, 2))];
    final img = Image.asset(
      up ? 'assets/cards/c$id.webp' : 'assets/cards/back.webp',
      fit: BoxFit.fill,
      filterQuality: FilterQuality.medium,
      gaplessPlayback: true,
      errorBuilder: (c, _, __) => _drawn(c),
    );
    if (!up) return DecoratedBox(decoration: BoxDecoration(borderRadius: r, boxShadow: shadow), child: ClipRRect(borderRadius: r, child: img));
    final red = cardRed(id);
    final color = red ? const Color(0xFFC81E1E) : const Color(0xFF0F172A);
    return DecoratedBox(
      decoration: BoxDecoration(borderRadius: r, boxShadow: shadow),
      child: ClipRRect(
        borderRadius: r,
        child: Stack(fit: StackFit.expand, children: [
          img,
          Positioned(
            left: 0,
            top: 0,
            child: Container(
              padding: EdgeInsets.fromLTRB(w * .05, w * .03, w * .04, w * .03),
              decoration: BoxDecoration(color: const Color(0xFFFDF8EC), borderRadius: BorderRadius.only(bottomRight: Radius.circular(w * .1))),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Text(cardRanks[id % 13], style: TextStyle(color: color, fontWeight: FontWeight.w900, fontSize: w * .27, height: 1, letterSpacing: -1)),
                SizedBox(width: w * .17, height: w * .17, child: CustomPaint(painter: SuitPainter(id ~/ 13, color))),
              ]),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _drawn(BuildContext context) {
    final r = BorderRadius.circular(w * .12);
    const shadow = [BoxShadow(color: Color(0x55000000), blurRadius: 4, offset: Offset(0, 2))];
    if (!up) {
      // dorso: bordó con marco dorado y trama
      return Container(
        decoration: BoxDecoration(
          borderRadius: r,
          gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF9F1239), Color(0xFF4C0519)]),
          border: Border.all(color: Colors.white, width: 1.2),
          boxShadow: shadow,
        ),
        child: ClipRRect(borderRadius: r, child: CustomPaint(painter: CardBackPainter())),
      );
    }
    final red = cardRed(id);
    final color = red ? const Color(0xFFC81E1E) : const Color(0xFF0F172A);
    final n = id % 13, suit = id ~/ 13;
    final rank = cardRanks[n];
    Widget index() => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.center, children: [
          Text(rank, style: TextStyle(color: color, fontWeight: FontWeight.w900, fontSize: w * .27, height: 1, letterSpacing: -1)),
          SizedBox(width: w * .17, height: w * .17, child: CustomPaint(painter: SuitPainter(suit, color))),
        ]);
    final Widget center;
    if (n >= 10) {
      // J, Q, K: un recuadro con marco dorado, la letra y una coronita
      center = Container(
        width: w * .56,
        height: w * .7,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(w * .08),
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: red ? const [Color(0xFFFEE2E2), Color(0xFFFCA5A5)] : const [Color(0xFFE0E7FF), Color(0xFFA5B4FC)],
          ),
          border: Border.all(color: _gold, width: 1.5),
        ),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          SizedBox(width: w * .26, height: w * .16, child: CustomPaint(painter: CrownPainter(n == 12 ? _gold : (n == 11 ? const Color(0xFFE879F9) : const Color(0xFF38BDF8))))),
          Text(rank, style: TextStyle(color: color, fontWeight: FontWeight.w900, fontSize: w * .3, height: 1.05)),
        ]),
      );
    } else {
      final big = n == 0 ? .58 : .44;
      center = SizedBox(width: w * big, height: w * big, child: CustomPaint(painter: SuitPainter(suit, color)));
    }
    return Container(
      decoration: BoxDecoration(
        borderRadius: r,
        gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFFFFFEFA), Color(0xFFF1EBDD)]),
        border: Border.all(color: const Color(0x33000000)),
        boxShadow: shadow,
      ),
      padding: EdgeInsets.all(w * .045),
      child: Stack(children: [
        Positioned(left: 0, top: 0, child: index()),
        Align(alignment: const Alignment(.15, .45), child: center),
        Positioned(right: 0, bottom: 0, child: RotatedBox(quarterTurns: 2, child: index())),
      ]),
    );
  }
}

/// Trama del dorso: rombos dorados y un medallón en el medio.
class CardBackPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    const gold = Color(0xFFD4AF37);
    final inset = size.width * .09;
    final inner = Rect.fromLTRB(inset, inset, size.width - inset, size.height - inset);
    final line = Paint()
      ..color = gold.withValues(alpha: .35)
      ..strokeWidth = 1;
    canvas.save();
    canvas.clipRect(inner);
    final step = size.width * .16;
    for (var x = -size.height; x < size.width + size.height; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x + size.height, size.height), line);
      canvas.drawLine(Offset(x + size.height, 0), Offset(x, size.height), line);
    }
    canvas.restore();
    canvas.drawRRect(
        RRect.fromRectAndRadius(inner, Radius.circular(size.width * .06)),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = gold);
    final c = size.center(Offset.zero);
    canvas.drawCircle(c, size.width * .2, Paint()..color = const Color(0xFF7F1D1D));
    canvas.drawCircle(c, size.width * .2, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..color = gold);
    canvas.drawCircle(c, size.width * .07, Paint()..color = gold);
  }

  @override
  bool shouldRepaint(CardBackPainter old) => false;
}

/// Coronita para las figuras.
class CrownPainter extends CustomPainter {
  final Color color;
  CrownPainter(this.color);
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final p = Path()
      ..moveTo(0, h)
      ..lineTo(0, h * .25)
      ..lineTo(w * .27, h * .6)
      ..lineTo(w * .5, 0)
      ..lineTo(w * .73, h * .6)
      ..lineTo(w, h * .25)
      ..lineTo(w, h)
      ..close();
    canvas.drawPath(p, Paint()..color = color);
    canvas.drawPath(p, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = const Color(0xFF78350F));
  }

  @override
  bool shouldRepaint(CrownPainter old) => old.color != color;
}

/// Palo dibujado (no depende de que la letra tenga ♠♥♦♣).
class SuitPainter extends CustomPainter {
  final int suit;
  final Color color;
  SuitPainter(this.suit, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width, size.height);
    final p = Paint()..color = color;
    switch (suit) {
      case 1: // corazón
        canvas.drawPath(
            Path()
              ..moveTo(.5, .92)
              ..cubicTo(.2, .7, 0, .5, 0, .3)
              ..cubicTo(0, .12, .14, 0, .28, 0)
              ..cubicTo(.4, 0, .48, .08, .5, .18)
              ..cubicTo(.52, .08, .6, 0, .72, 0)
              ..cubicTo(.86, 0, 1, .12, 1, .3)
              ..cubicTo(1, .5, .8, .7, .5, .92)
              ..close(),
            p);
      case 2: // diamante
        canvas.drawPath(
            Path()
              ..moveTo(.5, 0)
              ..lineTo(.88, .5)
              ..lineTo(.5, 1)
              ..lineTo(.12, .5)
              ..close(),
            p);
      case 3: // trébol
        canvas.drawCircle(const Offset(.5, .27), .22, p);
        canvas.drawCircle(const Offset(.26, .58), .22, p);
        canvas.drawCircle(const Offset(.74, .58), .22, p);
        canvas.drawPath(
            Path()
              ..moveTo(.45, .5)
              ..lineTo(.36, 1)
              ..lineTo(.64, 1)
              ..lineTo(.55, .5)
              ..close(),
            p);
      default: // pica
        canvas.drawPath(
            Path()
              ..moveTo(.5, 0)
              ..cubicTo(.8, .25, 1, .42, 1, .6)
              ..cubicTo(1, .76, .88, .86, .74, .86)
              ..cubicTo(.64, .86, .56, .8, .53, .74)
              ..lineTo(.6, 1)
              ..lineTo(.4, 1)
              ..lineTo(.47, .74)
              ..cubicTo(.44, .8, .36, .86, .26, .86)
              ..cubicTo(.12, .86, 0, .76, 0, .6)
              ..cubicTo(0, .42, .2, .25, .5, 0)
              ..close(),
            p);
    }
  }

  @override
  bool shouldRepaint(SuitPainter old) => old.suit != suit || old.color != color;
}
