import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Los dibujos de los juegos ya cargados (assets/gems/<nombre>.png): piezas 'p_<tema>_<color>',
/// especiales 's_*', interfaz 'u_*'.
final Map<String, ui.Image> gemArt = {};

/// Carga los dibujos que falten; [each] avisa cada vez que llega uno (para redibujar).
void loadArt(Iterable<String> names, [VoidCallback? each]) {
  for (final name in names) {
    if (gemArt.containsKey(name)) continue;
    rootBundle.load('assets/gems/$name.png').then((d) async {
      final codec = await ui.instantiateImageCodec(d.buffer.asUint8List());
      gemArt[name] = (await codec.getNextFrame()).image;
      each?.call();
    }).catchError((_) {});
  }
}

/// Los botones largos dibujados: el que más se parece al color pedido (por el tono).
const artPills = {0: 'red', 50: 'yellow', 133: 'green', 180: 'teal', 216: 'blue', 248: 'indigo', 280: 'purple', 322: 'pink', 360: 'red'};
String pillFor(Color c) {
  final h = HSVColor.fromColor(c).hue;
  return artPills.entries.reduce((a, b) => (a.key - h).abs() <= (b.key - h).abs() ? a : b).value;
}

/// Botón largo: las dos puntas tal cual y el medio estirado.
class Slice3 extends CustomPainter {
  final ui.Image img;
  final bool grey;
  Slice3(this.img, this.grey);
  @override
  void paint(Canvas canvas, Size size) {
    final ih = img.height.toDouble(), iw = img.width.toDouble();
    final cap = ih * .55, capD = min(cap * size.height / ih, size.width / 2);
    final p = Paint()..filterQuality = FilterQuality.medium;
    // apagado (opción no elegida): gris y más oscuro
    if (grey) p.colorFilter = const ColorFilter.matrix([.2, .35, .1, 0, 0, .2, .35, .1, 0, 0, .25, .4, .15, 0, 0, 0, 0, 0, 1, 0]);
    canvas.drawImageRect(img, Rect.fromLTWH(0, 0, cap, ih), Rect.fromLTWH(0, 0, capD, size.height), p);
    canvas.drawImageRect(img, Rect.fromLTWH(cap, 0, iw - 2 * cap, ih), Rect.fromLTWH(capD - .5, 0, size.width - 2 * capD + 1, size.height), p);
    canvas.drawImageRect(img, Rect.fromLTWH(iw - cap, 0, cap, ih), Rect.fromLTWH(size.width - capD, 0, capD, size.height), p);
  }

  @override
  bool shouldRepaint(covariant Slice3 old) => old.img != img || old.grey != grey;
}

/// Panel: las cuatro esquinas tal cual, los bordes y el centro estirados.
class Slice9 extends CustomPainter {
  final ui.Image img;
  /// [corner]: esquina en la imagen; [show]: esquina en pantalla.
  final double corner, show;
  Slice9(this.img, {this.corner = 40, this.show = 30});
  @override
  void paint(Canvas canvas, Size size) {
    final iw = img.width.toDouble(), ih = img.height.toDouble();
    final c = corner;
    final d = min(show, min(size.width, size.height) / 2);
    final p = Paint()..filterQuality = FilterQuality.medium;
    final sx = [0.0, c, iw - c, iw], sy = [0.0, c, ih - c, ih];
    final dx = [0.0, d, size.width - d, size.width], dy = [0.0, d, size.height - d, size.height];
    for (var y = 0; y < 3; y++) {
      for (var x = 0; x < 3; x++) {
        canvas.drawImageRect(img, Rect.fromLTRB(sx[x], sy[y], sx[x + 1], sy[y + 1]), Rect.fromLTRB(dx[x] - (x > 0 ? .5 : 0), dy[y] - (y > 0 ? .5 : 0), dx[x + 1], dy[y + 1]), p);
      }
    }
  }

  @override
  bool shouldRepaint(covariant Slice9 old) => old.img != img;
}

