import 'dart:ui' show PointerDeviceKind;
import 'package:flutter/gestures.dart' show PointerScrollEvent;
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';

import 'emoji_data.dart';
import 'game_art.dart';
import 'notes.dart';
import 'widgets.dart';

/// Tipo de letra de una nota, con la fuente que hay en cada sistema.
String? noteFont(String f) {
  final win = Platform.isWindows;
  return switch (f) {
    'mano' => win ? 'Segoe Print' : 'cursive',
    'marcador' => win ? 'Comic Sans MS' : 'casual',
    'clasica' => win ? 'Georgia' : 'serif',
    'maquina' => win ? 'Consolas' : 'monospace',
    _ => null,
  };
}

/// "hoy 21:00", "mañana 9:00" o "16/12 9:00".
String noteWhen(int ms, {bool short = false}) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  final now = DateTime.now();
  final day = DateTime(d.year, d.month, d.day).difference(DateTime(now.year, now.month, now.day)).inDays;
  final hm = '${d.hour}:${d.minute.toString().padLeft(2, '0')}';
  if (day == 0) return short ? hm : 'hoy $hm';
  if (day == 1) return short ? 'mañ. $hm' : 'mañana $hm';
  return '${d.day}/${d.month}${short ? '' : ' $hm'}';
}

/// Estilos de fondo oscuro (o translúcido): llevan la letra clara.
bool noteLightInk(String style) => const {'madera', 'pizarra', 'neon', 'vidrio'}.contains(style);

/// Estilos que no llevan chinche (tienen su propio modo de sostenerse, o no se cuelgan).
bool noteNoPin(String style) => const {'cinta', 'espiral', 'etiqueta', 'globo', 'nube', 'liston', 'pergamino'}.contains(style);

/// Cuánto margen necesita el texto adentro de cada estilo (izquierda, arriba, derecha, abajo; para escala 1).
List<double> notePad(String style) => switch (style) {
      'marco' || 'dulce' || 'madera' => const [17, 19, 17, 13],
      'pizarra' || 'pizarrab' => const [15, 17, 15, 13],
      'polaroid' => const [13, 16, 13, 5],
      'espiral' => const [10, 24, 10, 6],
      'liston' => const [10, 42, 10, 6],
      'etiqueta' => const [12, 28, 12, 8],
      'globo' => const [13, 15, 13, 28],
      'nube' => const [26, 30, 26, 22],
      'pergamino' => const [13, 20, 13, 16],
      'estampilla' || 'cupon' || 'doble' => const [15, 17, 15, 11],
      'pastilla' || 'historieta' || 'neon' || 'vidrio' => const [13, 17, 13, 9],
      'arrancada' => const [10, 16, 10, 14],
      _ => const [10, 16, 10, 6],
    };

TextStyle noteStyle(Map<String, dynamic> n, {double scale = 1}) => TextStyle(
      color: noteLightInk('${n['style']}') ? Colors.white : const Color(0xFF1F2937), // sobre fondos oscuros, letra clara
      fontFamily: noteFont('${n['font']}'),
      fontSize: ((n['size'] as num?)?.toDouble() ?? 18) * scale,
      fontWeight: n['bold'] == true ? FontWeight.w800 : FontWeight.w500,
      fontStyle: n['italic'] == true ? FontStyle.italic : FontStyle.normal,
      decoration: n['under'] == true ? TextDecoration.underline : TextDecoration.none,
      height: 1.2,
    );

/// Marca algo de la pantalla principal (un dispositivo, un botón) que las notas no deben tapar.
class NoteObstacle extends StatefulWidget {
  final Widget child;
  const NoteObstacle({super.key, required this.child});
  @override
  State<NoteObstacle> createState() => _NoteObstacleState();
}

class _NoteObstacleState extends State<NoteObstacle> {
  @override
  Widget build(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback((_) => _report());
    return NotificationListener<SizeChangedLayoutNotification>(
      onNotification: (_) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _report());
        return false;
      },
      child: SizeChangedLayoutNotifier(child: widget.child),
    );
  }

  void _report() {
    if (!mounted) return;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize || !box.attached) return;
    final r = box.localToGlobal(Offset.zero) & box.size;
    if (NoteSpots.obstacles[this] != r) {
      NoteSpots.obstacles[this] = r;
      NoteSpots.changed.value++;
    }
  }

  @override
  void dispose() {
    if (NoteSpots.obstacles.remove(this) != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => NoteSpots.changed.value++);
    }
    super.dispose();
  }
}

/// Dónde poner las notas para que no tapen los dispositivos.
class NoteSpots {
  /// Lo que no hay que tapar, en coordenadas de pantalla.
  static final Map<Object, Rect> obstacles = {};
  static final ValueNotifier<int> changed = ValueNotifier(0);
  // lo último que se vio del tablero (para ubicar notas nuevas)
  static Offset origin = Offset.zero;
  static Size board = Size.zero, note = const Size(150, 158);
  static List<Rect> placed = [];

  /// Lo que no hay que tapar, en coordenadas del tablero y con un poco de margen.
  static List<Rect> localObstacles() => [for (final r in obstacles.values) r.shift(-origin).inflate(6)];

  static bool _hits(Rect r, List<Rect> rs) => rs.any((o) => o.overlaps(r));

  /// La ubicación libre más cercana a [want] (esquina superior izquierda, en píxeles del tablero).
  /// Primero evita los dispositivos y las otras notas; si no hay lugar, al menos los dispositivos.
  static Offset free(Offset want, List<Rect> obs, List<Rect> notes, {Size? size}) => freeOk(want, obs, notes, size: size).$1;

  /// Igual que [free], y además dice si encontró un lugar que no tapa nada.
  static (Offset, bool) freeOk(Offset want, List<Rect> obs, List<Rect> notes, {Size? size}) {
    final w = (size ?? note).width, h = (size ?? note).height;
    final maxX = max(0.0, board.width - w), maxY = max(0.0, board.height - h);
    Rect at(Offset o) => Rect.fromLTWH(o.dx, o.dy, w, h);
    final start = Offset(want.dx.clamp(0.0, maxX), want.dy.clamp(0.0, maxY));
    if (!_hits(at(start), obs)) return (start, true);
    final cands = <Offset>[
      for (var y = 0.0; y <= maxY; y += 12)
        for (var x = 0.0; x <= maxX; x += 12) Offset(x, y),
      Offset(maxX, maxY),
    ]..sort((a, b) => (a - start).distanceSquared.compareTo((b - start).distanceSquared));
    for (final c in cands) {
      if (!_hits(at(c), obs) && !_hits(at(c).deflate(10), notes)) return (c, true);
    }
    // no hay hueco sin pisar otra nota: la que menos pise (así se ven las dos, escalonadas)
    Offset? best;
    var bestArea = double.infinity;
    for (final c in cands) {
      final r = at(c);
      if (_hits(r, obs)) continue;
      var area = 0.0;
      for (final o in notes) {
        final i = r.intersect(o);
        if (i.width > 0 && i.height > 0) area += i.width * i.height;
      }
      if (area < bestArea) {
        bestArea = area;
        best = c;
      }
    }
    // Encimadas, pero apenas corridas: que ninguna quede justo arriba de otra y se vea que atrás hay más.
    var p = best ?? start;
    for (var tries = 0; tries < 24; tries++) {
      final o = notes.where((r) => (r.left - p.dx).abs() < 14 && (r.top - p.dy).abs() < 14).firstOrNull;
      if (o == null) break;
      // se corre en diagonal; si llega al borde, para el otro lado
      final dx = p.dx + 18 <= maxX ? 18.0 : -18.0, dy = p.dy + 18 <= maxY ? 18.0 : -18.0;
      p = Offset((o.left + dx).clamp(0.0, maxX), (o.top + dy).clamp(0.0, maxY));
    }
    return (p, true);
  }

  /// Fracciones (0..1) para una nota nueva: el primer hueco libre empezando arriba a la izquierda.
  static Offset suggest() {
    if (board.isEmpty) return const Offset(.1, .1);
    final maxX = max(1.0, board.width - note.width), maxY = max(1.0, board.height - note.height);
    final p = free(Offset.zero, localObstacles(), placed);
    return Offset((p.dx / maxX).clamp(0.0, 1.0), (p.dy / maxY).clamp(0.0, 1.0));
  }
}

/// Las notas clavadas sobre la pantalla principal. Donde no hay nota, los toques pasan de largo.
class NotesBoard extends StatefulWidget {
  const NotesBoard({super.key});
  @override
  State<NotesBoard> createState() => _NotesBoardState();
}

class _NotesBoardState extends State<NotesBoard> {
  final _key = GlobalKey();
  double _lastW = 0;
  String? _dragging;
  Offset _drag = Offset.zero; // posición mientras se arrastra (fracciones 0..1)

  @override
  void initState() {
    super.initState();
    // los marcos dibujados de algunos estilos de nota
    loadArt(const ['u_frame', 'u_panel_cream', 'u_panel', 'u_ribbon_red', 'u_ribbon_blue', 'u_ribbon_gold'], () {
      if (mounted) setState(() {});
    });
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: NoteSpots.changed,
      builder: (context, _, __) => ValueListenableBuilder<int>(
      valueListenable: Notes.version,
      builder: (context, _, __) => LayoutBuilder(builder: (context, box) {
        final full = (box.maxWidth * .34).clamp(110.0, 180.0);
        // si no entran sin tapar dispositivos, se achican (hasta la mitad)
        final obs0 = NoteSpots.localObstacles();
        var w = full;
        for (final k in _dragging != null && _lastW > 0 ? const <double>[] : const [1.0, .82, .68]) {
          w = full * k;
          final hh = w * 1.05, mx = max(0.0, box.maxWidth - w), my = max(0.0, box.maxHeight - hh);
          final tried = <Rect>[];
          var all = true;
          for (final n in Notes.visible) {
            final want = Offset(((n['x'] as num?)?.toDouble() ?? .1).clamp(0.0, 1.0) * mx, ((n['y'] as num?)?.toDouble() ?? .1).clamp(0.0, 1.0) * my);
            final (p, ok) = NoteSpots.freeOk(want, obs0, tried, size: Size(w, hh));
            if (!ok) {
              all = false;
              break;
            }
            tried.add(Rect.fromLTWH(p.dx, p.dy, w, hh));
          }
          if (all) break;
        }
        if (_dragging != null && _lastW > 0) w = _lastW; // mientras se arrastra no se recalcula
        _lastW = w;
        final h = w * 1.05;
        final scale = w / 170;
        // dónde está el tablero en la pantalla: se mira después de dibujar (nunca mientras se acomoda)
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          final rb = _key.currentContext?.findRenderObject();
          if (rb is RenderBox && rb.attached && rb.hasSize) {
            final o = rb.localToGlobal(Offset.zero);
            if (o != NoteSpots.origin) {
              NoteSpots.origin = o;
              NoteSpots.changed.value++;
            }
          }
        });
        NoteSpots.board = Size(box.maxWidth, box.maxHeight);
        NoteSpots.note = Size(w, h);
        final obs = obs0;
        final maxX = max(0.0, box.maxWidth - w), maxY = max(0.0, box.maxHeight - h);
        // cada nota va donde la dejaron, salvo que acá tape un dispositivo: entonces al hueco más cercano
        final placed = <Rect>[];
        final pos = <String, Offset>{};
        for (final n in Notes.visible) {
          final id = '${n['id']}';
          final fx = _dragging == id ? _drag.dx : ((n['x'] as num?)?.toDouble() ?? .1);
          final fy = _dragging == id ? _drag.dy : ((n['y'] as num?)?.toDouble() ?? .1);
          final want = Offset(fx.clamp(0.0, 1.0) * maxX, fy.clamp(0.0, 1.0) * maxY);
          final p = _dragging == id ? want : NoteSpots.free(want, obs, placed);
          pos[id] = p;
          placed.add(Rect.fromLTWH(p.dx, p.dy, w, h));
        }
        NoteSpots.placed = placed;
        return Stack(key: _key, clipBehavior: Clip.none, children: [
          for (final n in Notes.visible)
            Builder(builder: (context) {
              final id = '${n['id']}';
              final p = pos[id]!;
              final fx = maxX <= 0 ? 0.0 : p.dx / maxX, fy = maxY <= 0 ? 0.0 : p.dy / maxY;
              return AnimatedPositioned(
                duration: Duration(milliseconds: _dragging == id ? 0 : 350),
                curve: Curves.easeOutBack,
                key: ValueKey(id),
                left: p.dx,
                top: p.dy,
                width: w,
                height: h,
                child: GestureDetector(
                  onTap: () => openNoteEditor(context, n),
                  onPanStart: (d) {
                    // se mueve solo agarrándola de la chinche (la franja de arriba) o de los bordes;
                    // sobre el texto, el dedo desplaza el texto
                    final pd = notePad('${n['style']}');
                    final q = d.localPosition;
                    final side = max(16.0, 12 * scale);
                    final inText = q.dx > max(side, pd[0] * scale) && q.dx < w - max(side, pd[2] * scale) && q.dy > 8 + max(22.0, pd[1] * scale) && q.dy < h - pd[3] * scale - 18 * scale;
                    if (inText) return;
                    setState(() {
                      _dragging = id;
                      _drag = Offset(fx, fy);
                    });
                  },
                  onPanUpdate: (d) {
                    if (_dragging != id) return;
                    setState(() {
                    _drag = Offset(
                      (_drag.dx + d.delta.dx / max(1.0, box.maxWidth - w)).clamp(0.0, 1.0),
                      (_drag.dy + d.delta.dy / max(1.0, box.maxHeight - h)).clamp(0.0, 1.0),
                    );
                  });
                  },
                  onPanEnd: (_) {
                    if (_dragging != id) return;
                    // si la soltó arriba de un dispositivo, se corre sola al hueco libre más cercano
                    final want = Offset(_drag.dx * maxX, _drag.dy * maxY);
                    final others = [for (final e in pos.entries) if (e.key != id) Rect.fromLTWH(e.value.dx, e.value.dy, w, h)];
                    final p = NoteSpots.free(want, obs, others);
                    setState(() => _dragging = null);
                    Notes.update(id, {'x': maxX <= 0 ? 0.0 : p.dx / maxX, 'y': maxY <= 0 ? 0.0 : p.dy / maxY}, toTop: true);
                  },
                  child: AnimatedScale(
                    scale: _dragging == id ? 1.06 : 1,
                    duration: const Duration(milliseconds: 150),
                    child: _StickyNote(n: n, scale: scale, lifted: _dragging == id),
                  ),
                ),
              );
            }),
        ]);
      }),
      ),
    );
  }
}

class _StickyNote extends StatelessWidget {
  final Map<String, dynamic> n;
  final double scale;
  final bool lifted;
  const _StickyNote({required this.n, required this.scale, this.lifted = false});

  @override
  Widget build(BuildContext context) {
    final color = Color((n['color'] as num?)?.toInt() ?? Notes.colors.first);
    final replies = (n['replies'] as List? ?? const []).length;
    final text = '${n['text'] ?? ''}';
    final style = '${n['style'] ?? 'postit'}';
    final pad = notePad(style);
    final ink = noteLightInk(style) ? Colors.white : Colors.black87;
    return Transform.rotate(
      angle: lifted ? 0 : ((n['rot'] as num?)?.toDouble() ?? 0),
      child: Stack(clipBehavior: Clip.none, children: [
        Positioned.fill(
          child: Container(
            margin: const EdgeInsets.only(top: 8),
            child: CustomPaint(
              painter: _NotePaper(style, color, lifted, scale, alpha: ((n['alpha'] as num?)?.toDouble() ?? 1).clamp(.5, 1.0).toDouble(), ribbon: '${n['ribbon'] ?? 'auto'}'),
              child: Padding(
                // los marcos dibujados son más gruesos: el texto va más adentro
                padding: EdgeInsets.fromLTRB(pad[0] * scale, pad[1] * scale, pad[2] * scale, pad[3] * scale),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                // si el texto no entra, se desplaza (con su barrita): para arriba y abajo, y también de
                // costado cuando hay una palabra o un enlace más ancho que la nota
                child: _NoteText(text: text, style: noteStyle(n, scale: scale)),
              ),
              Row(children: [
                Expanded(
                  child: Text('— ${n['by'] ?? ''}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: ink.withValues(alpha: .6), fontSize: 10.5 * scale, fontStyle: FontStyle.italic)),
                ),
                if (((n['remindAt'] as num?) ?? 0) > 0)
                  Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: Text(Notes.reminded(n) ? '⏰✓' : '⏰ ${noteWhen((n['remindAt'] as num).toInt(), short: true)}',
                        style: TextStyle(fontSize: 10.5 * scale, color: ink, fontWeight: FontWeight.w700)),
                  ),
                if (replies > 0) Text('💬 $replies', style: TextStyle(fontSize: 11 * scale, color: ink)),
              ]),
            ]),
              ),
            ),
          ),
        ),
        // la chinche que la sostiene
        if (!noteNoPin(style))
        Positioned(
          top: -6,
          left: 0,
          right: 0,
          child: Center(
            child: Transform.rotate(
              angle: .5,
              child: Icon(Icons.push_pin_rounded,
                  size: 26 * scale,
                  color: const Color(0xFFDC2626),
                  shadows: const [Shadow(color: Colors.black45, blurRadius: 4, offset: Offset(1, 2))]),
            ),
          ),
        ),
      ]),
    );
  }
}

/// El texto de la nota: si no entra, se desplaza con su barrita (para arriba y abajo, y de costado
/// cuando hay una palabra o un enlace más ancho que la nota).
class _NoteText extends StatefulWidget {
  final String text;
  final TextStyle style;
  const _NoteText({required this.text, required this.style});
  @override
  State<_NoteText> createState() => _NoteTextState();
}

class _NoteTextState extends State<_NoteText> {
  final _v = ScrollController(), _h = ScrollController();
  @override
  void dispose() {
    _v.dispose();
    _h.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, tb) => Scrollbar(
          controller: _v,
          thickness: 3,
          radius: const Radius.circular(2),
          child: SingleChildScrollView(
            controller: _v,
            child: SingleChildScrollView(
              controller: _h,
              scrollDirection: Axis.horizontal,
              child: ConstrainedBox(
                constraints: BoxConstraints(minWidth: tb.maxWidth, maxWidth: max(tb.maxWidth, _widest(widget.text, widget.style))),
                child: Text(widget.text.isEmpty ? '…' : widget.text, style: widget.style),
              ),
            ),
          ),
        ),
      );
}

/// La palabra más ancha del texto (lo mínimo que necesita de ancho para no cortarse).
double _widest(String text, TextStyle st) {
  var w = 0.0;
  for (final word in text.split(RegExp(r'\s+'))) {
    if (word.length < 12) continue; // las cortas siempre entran
    final tp = TextPainter(text: TextSpan(text: word, style: st), textDirection: TextDirection.ltr, maxLines: 1)..layout();
    w = max(w, tp.width + 2);
    tp.dispose();
  }
  return w;
}

/// El papel de la nota, según su estilo.
class _NotePaper extends CustomPainter {
  final String style;
  final Color color;
  final bool lifted;
  final double scale;
  final double alpha; // transparencia del papel (el texto queda siempre nítido)
  final String ribbon; // color del listón: auto, red, blue o gold
  _NotePaper(this.style, this.color, this.lifted, this.scale, {this.alpha = 1, this.ribbon = 'auto'});

  @override
  void paint(Canvas canvas, Size size) {
    if (alpha < 1) {
      canvas.saveLayer((Offset.zero & size).inflate(30), Paint()..color = Colors.white.withValues(alpha: alpha));
      _paint(canvas, size);
      canvas.restore();
    } else {
      _paint(canvas, size);
    }
  }

  void _paint(Canvas canvas, Size size) {
    final r = Offset.zero & size;
    final shadow = Paint()
      ..color = Colors.black.withValues(alpha: lifted ? .5 : .35)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, lifted ? 12 : 6);
    final art = gemArt[const {'marco': 'u_frame', 'dulce': 'u_panel_cream', 'madera': 'u_panel'}[style]];
    if (art != null) {
      // marcos de los packs de imágenes, estirados sin deformar las esquinas
      canvas.drawRRect(RRect.fromRectAndRadius(r.shift(Offset(2, lifted ? 9 : 4)).deflate(4), const Radius.circular(14)), shadow);
      Slice9(art, corner: style == 'marco' ? 70 : (style == 'dulce' ? 52 : 40), show: (style == 'marco' ? 22.0 : 20.0) * scale.clamp(.6, 1.2).toDouble()).paint(canvas, size);
      if (style != 'madera') {
        // el color elegido tiñe apenas el papel de adentro
        canvas.drawRRect(RRect.fromRectAndRadius(r.deflate(15 * scale), Radius.circular(6 * scale)), Paint()..color = color.withValues(alpha: .28));
      }
      return;
    }
    final w = size.width, h = size.height, k = scale;
    Paint grad(Color a, Color b) => Paint()..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [a, b]).createShader(r);
    Paint stroke(Color c, double sw) => Paint()
      ..color = c
      ..style = PaintingStyle.stroke
      ..strokeWidth = sw
      ..strokeJoin = StrokeJoin.round;
    Path rr(Rect x, double rad) => Path()..addRRect(RRect.fromRectAndRadius(x, Radius.circular(rad)));
    final dark = Color.lerp(color, Colors.black, .35)!;
    // la pizarra toma el tono del color elegido, pero oscuro (con blanco o gris queda negra)
    final hsv0 = HSVColor.fromColor(color);
    final slate = hsv0.saturation < .12 ? const Color(0xFF23272E) : hsv0.withSaturation(.55).withValue(.3).toColor();
    var fill = grad(Color.lerp(color, Colors.white, .25)!, color);
    final sh = Offset(2, lifted ? 9 : 4);
    Path shape;
    switch (style) {
      case 'ondulada':
        // bordes de arriba y de abajo en ondas
        const waves = 6;
        final a = 5.0 * k, step = w / waves;
        shape = Path()..moveTo(0, a);
        for (var i = 0; i < waves; i++) {
          shape.quadraticBezierTo(step * (i + .5), i.isEven ? -a : a * 3, step * (i + 1), a);
        }
        shape.lineTo(w, h - a);
        for (var i = waves - 1; i >= 0; i--) {
          shape.quadraticBezierTo(step * (i + .5), h - (i.isEven ? -a : a * 3), step * i, h - a);
        }
        shape.close();
      case 'arrancada':
        // el borde de abajo, rasgado
        final rnd = Random(7);
        shape = Path()
          ..moveTo(0, 0)
          ..lineTo(w, 0)
          ..lineTo(w, h - 8 * k);
        const teeth = 14;
        for (var i = teeth - 1; i >= 0; i--) {
          shape.lineTo(w * (i + .5) / teeth, h - (i.isEven ? 1 : 7 + rnd.nextInt(4)) * k);
          shape.lineTo(w * i / teeth, h - (4 + rnd.nextInt(5)) * k);
        }
        shape.close();
      case 'doblada':
        final f = 20.0 * k;
        shape = Path()
          ..moveTo(0, 0)
          ..lineTo(w, 0)
          ..lineTo(w, h - f)
          ..lineTo(w - f, h)
          ..lineTo(0, h)
          ..close();
      case 'etiqueta':
        // etiqueta colgante: las dos esquinas de arriba cortadas
        final c = 20.0 * k;
        shape = Path()
          ..moveTo(c, 0)
          ..lineTo(w - c, 0)
          ..lineTo(w, c)
          ..lineTo(w, h)
          ..lineTo(0, h)
          ..lineTo(0, c)
          ..close();
      case 'globo':
        // globo de diálogo, con su piquito abajo
        final bh = h - 20 * k;
        shape = rr(Rect.fromLTWH(0, 0, w, bh), 16 * k)
          ..moveTo(22 * k, bh - 3)
          ..lineTo(48 * k, bh - 3)
          ..lineTo(16 * k, h)
          ..close();
      case 'nube':
        // una nube: panza redondeada y copos en todo el contorno
        final m = 15.0 * k;
        shape = rr(r.deflate(m), 26 * k);
        // copos grandes y desparejos, que tocan el borde: arriba, abajo y a los costados
        void puff(double fx, double fy, double rad) {
          final q = rad * k;
          shape.addOval(Rect.fromCircle(center: Offset((fx * w).clamp(q, w - q), (fy * h).clamp(q, h - q)), radius: q));
        }
        puff(.24, 0, 25);
        puff(.55, 0, 31);
        puff(.83, 0, 22);
        puff(1, .34, 23);
        puff(1, .68, 27);
        puff(.76, 1, 26);
        puff(.44, 1, 30);
        puff(.16, 1, 22);
        puff(0, .7, 24);
        puff(0, .36, 27);
        fill = Paint()..color = Color.lerp(color, Colors.white, .35)!;
      case 'estampilla':
        // borde dentado, como una estampilla
        var p = Path()..addRect(r);
        final rad = 3.6 * k;
        final holes = Path();
        final cx = max(4, (w / (rad * 3.2)).round()), cy = max(4, (h / (rad * 3.2)).round());
        for (var i = 0; i <= cx; i++) {
          holes.addOval(Rect.fromCircle(center: Offset(w * i / cx, 0), radius: rad));
          holes.addOval(Rect.fromCircle(center: Offset(w * i / cx, h), radius: rad));
        }
        for (var i = 1; i < cy; i++) {
          holes.addOval(Rect.fromCircle(center: Offset(0, h * i / cy), radius: rad));
          holes.addOval(Rect.fromCircle(center: Offset(w, h * i / cy), radius: rad));
        }
        try {
          p = Path.combine(PathOperation.difference, p, holes);
        } catch (_) {}
        shape = p;
        fill = Paint()..color = const Color(0xFFFFFBF0);
      case 'historieta' || 'pastilla':
        shape = rr(r, (style == 'pastilla' ? 24 : 14) * k);
      case 'neon' || 'vidrio':
        shape = rr(r, 12 * k);
      case 'cupon' || 'pizarra' || 'pizarrab':
        shape = rr(r, 7 * k);
      case 'polaroid' || 'espiral' || 'cinta' || 'doble' || 'liston' || 'kraft':
        shape = rr(r, 3);
      case 'pergamino':
        shape = Path()..addRect(Rect.fromLTRB(4 * k, 5 * k, w - 4 * k, h - 5 * k));
      default:
        shape = Path()..addRRect(RRect.fromRectAndCorners(r, topLeft: const Radius.circular(3), topRight: const Radius.circular(3), bottomLeft: const Radius.circular(3), bottomRight: const Radius.circular(14)));
    }
    // la sombra (la historieta la lleva dura, como dibujada)
    if (style == 'historieta') {
      canvas.drawPath(shape.shift(Offset(4 * k, 4 * k)), Paint()..color = Colors.black);
    } else if (style == 'neon') {
      canvas.drawPath(shape, Paint()
        ..color = color.withValues(alpha: .8)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, 9 * k));
    } else if (style != 'vidrio') {
      canvas.drawPath(shape.shift(sh), shadow);
    }
    // el relleno
    switch (style) {
      case 'polaroid' || 'pizarrab':
        fill = Paint()..color = style == 'polaroid' ? const Color(0xFFFAFAF7) : const Color(0xFF9CA3AF);
      case 'pizarra':
        fill = grad(const Color(0xFFA9713A), const Color(0xFF7A4A21));
      case 'kraft':
        fill = grad(Color.lerp(const Color(0xFFD2AB78), color, .38)!, Color.lerp(const Color(0xFFB98D58), color, .38)!);
      case 'pergamino':
        fill = grad(Color.lerp(color, const Color(0xFFEAD7A4), .7)!, Color.lerp(color, const Color(0xFFD9BE82), .7)!);
      case 'neon':
        fill = Paint()..color = const Color(0xF20B1220);
      case 'vidrio':
        fill = Paint()..shader = LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Colors.white.withValues(alpha: .34), color.withValues(alpha: .16)]).createShader(r);
      case 'pastilla':
        fill = grad(Color.lerp(color, Colors.white, .35)!, Color.lerp(color, Colors.black, .08)!);
    }
    canvas.drawPath(shape, fill);
    canvas.save();
    canvas.clipPath(shape);
    final line = Paint()
      ..color = const Color(0x553B82F6)
      ..strokeWidth = 1;
    void rules(double from) {
      final gap = 17.0 * k;
      for (var y = from; y < h - 4; y += gap) {
        canvas.drawLine(Offset(0, y), Offset(w, y), line);
      }
    }

    switch (style) {
      case 'renglones':
        rules(22 * k);
        // el margen rojo de las hojas de carpeta
        canvas.drawLine(Offset(9 * k, 0), Offset(9 * k, h), Paint()..color = const Color(0x88EF4444)..strokeWidth = 1.2);
      case 'cuadros':
        rules(22 * k);
        for (var x = 17.0 * k; x < w; x += 17.0 * k) {
          canvas.drawLine(Offset(x, 0), Offset(x, h), line);
        }
      case 'espiral' || 'arrancada':
        rules((style == 'espiral' ? 30 : 22) * k);
      case 'polaroid':
        // la «foto»: el color elegido, con el borde blanco más ancho abajo
        canvas.drawRect(Rect.fromLTRB(7 * k, 7 * k, w - 7 * k, h - 22 * k), grad(Color.lerp(color, Colors.white, .2)!, color));
      case 'pizarra':
        canvas.drawRRect(RRect.fromRectAndRadius(r.deflate(8 * k), Radius.circular(3 * k)), grad(slate, Color.lerp(slate, Colors.black, .3)!));
        // restos de tiza
        canvas.drawLine(Offset(w * .2, h - 13 * k), Offset(w * .7, h - 15 * k), Paint()..color = Colors.white10..strokeWidth = 5 * k..strokeCap = StrokeCap.round);
      case 'pizarrab':
        canvas.drawRRect(RRect.fromRectAndRadius(r.deflate(7 * k), Radius.circular(3 * k)), Paint()..color = Color.lerp(color, Colors.white, .82)!);
        canvas.drawLine(Offset(w * .12, h * .16), Offset(w * .3, h * .1), Paint()..color = Colors.white..strokeWidth = 3 * k..strokeCap = StrokeCap.round);
      case 'kraft':
        // fibras y pintitas del cartón
        final rnd = Random(3);
        final fp = Paint()..color = const Color(0x22000000)..strokeWidth = 1;
        for (var i = 0; i < 46; i++) {
          final o = Offset(rnd.nextDouble() * w, rnd.nextDouble() * h);
          canvas.drawLine(o, o + Offset(2 + rnd.nextDouble() * 5 * k, rnd.nextDouble() - .5), fp);
        }
      case 'pastilla':
        // el brillo de arriba, como un caramelo
        canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTRB(9 * k, 6 * k, w - 9 * k, 6 * k + h * .2), Radius.circular(12 * k)), Paint()..color = Colors.white.withValues(alpha: .38));
      case 'vidrio':
        final gp = Path()
          ..moveTo(w * .08, 0)
          ..lineTo(w * .34, 0)
          ..lineTo(w * .1, h)
          ..lineTo(-w * .16, h)
          ..close();
        canvas.drawPath(gp, Paint()..color = Colors.white.withValues(alpha: .12));
      case 'doblada':
        final f = 20.0 * k;
        canvas.drawPath(
            Path()
              ..moveTo(w - f, h)
              ..lineTo(w - f, h - f)
              ..lineTo(w, h - f)
              ..close(),
            Paint()..color = dark);
    }
    canvas.restore();
    // bordes y adornos por arriba
    switch (style) {
      case 'historieta':
        canvas.drawPath(shape, stroke(Colors.black, 3.5 * k));
      case 'pastilla':
        canvas.drawPath(shape, stroke(dark, 3.5 * k));
      case 'neon':
        canvas.drawPath(shape, stroke(color, 2.6 * k));
        canvas.drawPath(shape, stroke(Colors.white.withValues(alpha: .75), .9 * k));
      case 'vidrio':
        canvas.drawPath(shape, stroke(Colors.white.withValues(alpha: .7), 1.4 * k));
      case 'doble':
        canvas.drawRect(r.deflate(3.5 * k), stroke(dark, 2 * k));
        canvas.drawRect(r.deflate(7.5 * k), stroke(dark, .9 * k));
      case 'estampilla':
        canvas.drawRect(r.deflate(8 * k), Paint()..color = Color.lerp(color, Colors.white, .15)!);
        canvas.drawRect(r.deflate(8 * k), stroke(dark, 1.2 * k));
      case 'cupon':
        // línea de puntos para recortar
        final dp = stroke(dark, 1.6 * k);
        for (final m in rr(r.deflate(5 * k), 4 * k).computeMetrics()) {
          for (var d = 0.0; d < m.length; d += 9 * k) {
            canvas.drawPath(m.extractPath(d, min(m.length, d + 5 * k)), dp);
          }
        }
      case 'globo' || 'nube':
        break;
      case 'espiral':
        // los agujeros y el alambre del cuaderno
        final n = max(5, (w / (15 * k)).floor());
        for (var i = 0; i < n; i++) {
          final cx = w * (i + .5) / n;
          canvas.drawCircle(Offset(cx, 8 * k), 2.6 * k, Paint()..color = const Color(0xCC111827));
          canvas.drawArc(Rect.fromCenter(center: Offset(cx, 3 * k), width: 5 * k, height: 13 * k), pi * .9, pi * 1.3, false, stroke(const Color(0xFF9CA3AF), 1.8 * k));
        }
      case 'cinta':
        // dos pedazos de cinta adhesiva en las esquinas de arriba
        for (final left in const [true, false]) {
          canvas.save();
          canvas.translate(left ? 8 * k : w - 8 * k, 6 * k);
          canvas.rotate(left ? -.7 : .7);
          canvas.drawRect(Rect.fromCenter(center: Offset.zero, width: 40 * k, height: 13 * k), Paint()..color = const Color(0xB3F5EBC8));
          canvas.drawRect(Rect.fromCenter(center: Offset.zero, width: 40 * k, height: 13 * k), stroke(const Color(0x33000000), .6));
          canvas.restore();
        }
      case 'liston':
        // una cinta de color arriba (de los packs): roja, azul o dorada según el color de la nota
        final hsv = HSVColor.fromColor(color);
        final auto = hsv.saturation < .2 || (hsv.hue > 35 && hsv.hue < 75) ? 'u_ribbon_gold' : (hsv.hue >= 75 && hsv.hue < 290 ? 'u_ribbon_blue' : 'u_ribbon_red');
        final img = gemArt[ribbon == 'auto' ? auto : 'u_ribbon_$ribbon'];
        final rw = w * 1.08, rh = rw * 69 / 236;
        final dst = Rect.fromLTWH((w - rw) / 2, -rh * .32, rw, rh);
        if (img != null) {
          canvas.drawImageRect(img, Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()), dst, Paint()..filterQuality = FilterQuality.medium);
        } else {
          canvas.drawRRect(RRect.fromRectAndRadius(dst.deflate(4 * k), Radius.circular(4 * k)), Paint()..color = const Color(0xFFDC2626));
        }
      case 'etiqueta':
        // el agujerito y el hilo
        final c = Offset(w / 2, 13 * k);
        canvas.drawCircle(c, 6 * k, Paint()..color = dark);
        canvas.drawCircle(c, 3.6 * k, Paint()..color = const Color(0xFF0B1220));
        canvas.drawPath(
            Path()
              ..moveTo(c.dx, c.dy)
              ..quadraticBezierTo(c.dx + 10 * k, -6 * k, c.dx + 3 * k, -14 * k),
            stroke(const Color(0xFFE5E7EB), 1.6 * k));
      case 'pergamino':
        // los rollos de arriba y de abajo
        for (final y in [0.0, h - 10 * k]) {
          final bar = RRect.fromRectAndRadius(Rect.fromLTWH(0, y, w, 10 * k), Radius.circular(5 * k));
          canvas.drawRRect(bar, Paint()..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: const [Color(0xFFF1E0B0), Color(0xFFB8935A), Color(0xFF8A6A3A)]).createShader(bar.outerRect));
          canvas.drawRRect(bar, stroke(const Color(0x66000000), .8));
        }
    }
  }

  @override
  bool shouldRepaint(covariant _NotePaper old) => old.style != style || old.color != color || old.lifted != lifted || old.scale != scale || old.alpha != alpha || old.ribbon != ribbon || gemArt.length != _seen;
  final int _seen = gemArt.length;
}

/// Abre el editor de una nota (o de una nueva si [n] es null).
Future<void> openNoteEditor(BuildContext context, Map<String, dynamic>? n, {Offset at = const Offset(.1, .1)}) {
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: kCard,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (_) => _NoteEditor(note: n, at: at),
  );
}

class _NoteEditor extends StatefulWidget {
  final Map<String, dynamic>? note;
  final Offset at;
  const _NoteEditor({this.note, required this.at});
  @override
  State<_NoteEditor> createState() => _NoteEditorState();
}

class _NoteEditorState extends State<_NoteEditor> {
  final _stylesScroll = ScrollController();
  late final TextEditingController _text = TextEditingController(text: '${widget.note?['text'] ?? ''}');
  final _reply = TextEditingController();
  late Map<String, dynamic> _s = {
    'color': widget.note?['color'] ?? Notes.colors.first,
    'font': widget.note?['font'] ?? 'mano',
    'style': widget.note?['style'] ?? 'postit',
    'alpha': (widget.note?['alpha'] as num?)?.toDouble() ?? 1.0,
    'ribbon': widget.note?['ribbon'] ?? 'auto',
    'size': (widget.note?['size'] as num?)?.toDouble() ?? 18.0,
    'bold': widget.note?['bold'] == true,
    'italic': widget.note?['italic'] == true,
    'under': widget.note?['under'] == true,
    'remindAt': (widget.note?['remindAt'] as num?)?.toInt() ?? 0,
    'expireAt': (widget.note?['expireAt'] as num?)?.toInt() ?? 0,
  };
  bool _emojis = false;
  int _cat = 0;

  @override
  void initState() {
    super.initState();
    loadArt(const ['u_frame', 'u_panel_cream', 'u_panel', 'u_ribbon_red', 'u_ribbon_blue', 'u_ribbon_gold'], () {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _stylesScroll.dispose();
    _text.dispose();
    _reply.dispose();
    super.dispose();
  }

  void _insert(String e) {
    final v = _text.value;
    final start = v.selection.isValid ? v.selection.start : v.text.length;
    final end = v.selection.isValid ? v.selection.end : v.text.length;
    final t = v.text.replaceRange(start, end, e);
    _text.value = TextEditingValue(text: t, selection: TextSelection.collapsed(offset: start + e.length));
    setState(() {});
  }

  void _save() {
    final t = _text.text.trim();
    final n = widget.note;
    if (n == null) {
      if (t.isNotEmpty) Notes.create(x: widget.at.dx, y: widget.at.dy, fields: {..._s, 'text': t});
    } else {
      Notes.update('${n['id']}', {..._s, 'text': t}, toTop: true);
    }
    Navigator.pop(context);
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('¿Despegar la nota?'),
        content: const Text('Se borra en todos los equipos.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Borrar')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    Notes.delete('${widget.note!['id']}');
    Navigator.pop(context);
  }

  /// Elegir fecha y hora (desde ahora en adelante).
  Future<int?> _pickWhen(int current) async {
    final now = DateTime.now();
    final init = current > now.millisecondsSinceEpoch ? DateTime.fromMillisecondsSinceEpoch(current) : now.add(const Duration(hours: 1));
    final d = await showDatePicker(context: context, firstDate: DateTime(now.year, now.month, now.day), lastDate: now.add(const Duration(days: 730)), initialDate: init);
    if (d == null || !mounted) return null;
    final t = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(init));
    if (t == null) return null;
    return DateTime(d.year, d.month, d.day, t.hour, t.minute).millisecondsSinceEpoch;
  }

  Widget _whenRow(String key, IconData icon, String label, String none, List<(String, DateTime Function())> quick) {
    final v = (_s[key] as int?) ?? 0;
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(icon, size: 20, color: kMuted),
          const SizedBox(width: 6),
          Expanded(
            child: Text(v == 0 ? '$label: $none' : '$label: ${noteWhen(v)}',
                style: TextStyle(fontWeight: FontWeight.w700, color: v == 0 ? kMuted : kText)),
          ),
          if (v != 0) TextButton(onPressed: () => setState(() => _s[key] = 0), child: const Text('Quitar')),
        ]),
        Wrap(spacing: 6, runSpacing: 4, children: [
          for (final (name, at) in quick)
            ActionChip(label: Text(name), onPressed: () => setState(() => _s[key] = at().millisecondsSinceEpoch)),
          ActionChip(
            avatar: const Icon(Icons.edit_calendar_rounded, size: 18),
            label: const Text('Elegir…'),
            onPressed: () async {
              final w = await _pickWhen(v);
              if (w != null && mounted) setState(() => _s[key] = w);
            },
          ),
        ]),
      ]),
    );
  }

  static DateTime _at(int dayOffset, int hour) {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day + dayOffset, hour);
  }

  Widget _toggle(String key, IconData icon, String tip) {
    final on = _s[key] == true;
    return IconButton(
      tooltip: tip,
      isSelected: on,
      style: IconButton.styleFrom(backgroundColor: on ? kAccent.withValues(alpha: .3) : null),
      icon: Icon(icon),
      onPressed: () => setState(() => _s[key] = !on),
    );
  }

  @override
  Widget build(BuildContext context) {
    final preview = {..._s, 'text': _text.text};
    final replies = [for (final r in (widget.note?['replies'] as List? ?? const [])) r as Map];
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              const Icon(Icons.push_pin_rounded, color: Color(0xFFDC2626)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(widget.note == null ? 'Nota nueva' : 'Nota de ${widget.note!['by']}',
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
              ),
              if (widget.note != null)
                IconButton(tooltip: 'Borrar', icon: Icon(Icons.delete_outline_rounded, color: kDanger), onPressed: _delete),
            ]),
            if (widget.note != null && '${widget.note!['editedBy']}' != '${widget.note!['by']}')
              Text('Último cambio: ${widget.note!['editedBy']}', style: TextStyle(color: kMuted, fontSize: 12)),
            const SizedBox(height: 10),
            // la nota tal como se va a ver, para escribir encima
            // (con su papel, su marco y su transparencia de verdad, sobre un fondo oscuro como el de la pantalla)
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: const Color(0xFF0B1220), borderRadius: BorderRadius.circular(12)),
              child: CustomPaint(
              painter: _NotePaper('${_s['style']}', Color((_s['color'] as num).toInt()), false, 1, alpha: (_s['alpha'] as num).toDouble(), ribbon: '${_s['ribbon']}'),
              child: Padding(
              padding: () {
                final pd = notePad('${_s['style']}');
                return EdgeInsets.fromLTRB(pd[0] * 1.4, pd[1] * 1.1, pd[2] * 1.4, pd[3] * 1.4);
              }(),
              child: TextField(
                controller: _text,
                autofocus: widget.note == null,
                minLines: 3,
                maxLines: 7,
                onChanged: (_) => setState(() {}),
                style: noteStyle(preview),
                cursorColor: noteLightInk('${_s['style']}') ? Colors.white : Colors.black87,
                decoration: const InputDecoration(
                  border: InputBorder.none,
                  hintText: 'Escribí acá…',
                  hintStyle: TextStyle(color: Colors.black38),
                  filled: false,
                ),
              ),
              ),
              ),
            ),
            const SizedBox(height: 10),
            // colores
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final c in Notes.colors)
                GestureDetector(
                  onTap: () => setState(() => _s['color'] = c),
                  child: Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: Color(c),
                      shape: BoxShape.circle,
                      border: Border.all(color: _s['color'] == c ? kAccent : Colors.white24, width: _s['color'] == c ? 3 : 1),
                    ),
                  ),
                ),
            ]),
            const SizedBox(height: 10),
            // estilo del papel
            // (son muchos: van en una tira de miniaturas que se desliza de costado)
            // En la PC: barra de desplazamiento siempre a la vista, y también se arrastra con el mouse o se gira la rueda.
            SizedBox(
              height: 106,
              child: Listener(
                onPointerSignal: (e) {
                  if (e is PointerScrollEvent && _stylesScroll.hasClients) {
                    final d = e.scrollDelta.dy != 0 ? e.scrollDelta.dy : e.scrollDelta.dx;
                    _stylesScroll.jumpTo((_stylesScroll.offset + d).clamp(0.0, _stylesScroll.position.maxScrollExtent));
                  }
                },
                child: ScrollConfiguration(
                behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false, dragDevices: const {PointerDeviceKind.touch, PointerDeviceKind.mouse, PointerDeviceKind.trackpad, PointerDeviceKind.stylus}),
                child: Scrollbar(
                controller: _stylesScroll,
                thumbVisibility: true,
                child: ListView(controller: _stylesScroll, padding: const EdgeInsets.only(bottom: 14), scrollDirection: Axis.horizontal, children: [
                for (final st in Notes.styles)
                  GestureDetector(
                    onTap: () => setState(() => _s['style'] = st),
                    child: Container(
                      width: 78,
                      margin: const EdgeInsets.only(right: 6),
                      padding: const EdgeInsets.fromLTRB(4, 8, 4, 2),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0B1220),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: _s['style'] == st ? kAccent : Colors.white12, width: _s['style'] == st ? 2.5 : 1),
                      ),
                      child: Column(children: [
                        SizedBox(width: 48, height: 50, child: CustomPaint(painter: _NotePaper(st, Color((_s['color'] as num).toInt()), false, .3, ribbon: '${_s['ribbon']}'))),
                        const Spacer(),
                        Text(Notes.styleNames[st]!, maxLines: 2, textAlign: TextAlign.center, overflow: TextOverflow.ellipsis, style: TextStyle(color: _s['style'] == st ? Colors.white : kMuted, fontSize: 9, height: 1.05)),
                        const Spacer(),
                      ]),
                    ),
                  ),
              ]),
              ),
              ),
              ),
            ),
            // el color del listón, aparte del de la nota
            if (_s['style'] == 'liston')
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Wrap(spacing: 6, children: [
                  for (final e in const {'auto': 'Listón según la nota', 'red': 'Rojo', 'blue': 'Azul', 'gold': 'Dorado'}.entries)
                    ChoiceChip(label: Text(e.value), selected: _s['ribbon'] == e.key, onSelected: (_) => setState(() => _s['ribbon'] = e.key)),
                ]),
              ),
            const SizedBox(height: 10),
            // tipo de letra
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final f in Notes.fonts)
                ChoiceChip(
                  label: Text(Notes.fontNames[f]!, style: TextStyle(fontFamily: noteFont(f))),
                  selected: _s['font'] == f,
                  onSelected: (_) => setState(() => _s['font'] = f),
                ),
            ]),
            Row(children: [
              _toggle('bold', Icons.format_bold_rounded, 'Negrita'),
              _toggle('italic', Icons.format_italic_rounded, 'Cursiva'),
              _toggle('under', Icons.format_underlined_rounded, 'Subrayado'),
              IconButton(
                tooltip: 'Emojis',
                isSelected: _emojis,
                icon: const Text('😀', style: TextStyle(fontSize: 22)),
                onPressed: () => setState(() => _emojis = !_emojis),
              ),
              const Icon(Icons.format_size_rounded, size: 20),
              Expanded(
                child: Slider(
                  min: 12,
                  max: 34,
                  value: (_s['size'] as num).toDouble().clamp(12, 34),
                  onChanged: (v) => setState(() => _s['size'] = v.roundToDouble()),
                ),
              ),
            ]),
            // transparencia del papel: hasta la mitad
            Row(children: [
              const SizedBox(width: 12),
              const Icon(Icons.opacity_rounded, size: 20),
              Expanded(
                child: Slider(
                  min: 0,
                  max: 50,
                  divisions: 10,
                  label: '${((1 - (_s['alpha'] as num)) * 100).round()}% transparente',
                  value: ((1 - (_s['alpha'] as num).toDouble()) * 100).clamp(0, 50).toDouble(),
                  onChanged: (v) => setState(() => _s['alpha'] = 1 - v / 100),
                ),
              ),
              SizedBox(width: 44, child: Text('${((1 - (_s['alpha'] as num)) * 100).round()}%', style: TextStyle(color: kMuted, fontSize: 12))),
            ]),
            if (_emojis) ...[
              SizedBox(
                height: 40,
                child: ListView(scrollDirection: Axis.horizontal, children: [
                  for (var i = 0; i < emojiCategories.length; i++)
                    TextButton(
                      onPressed: () => setState(() => _cat = i),
                      style: TextButton.styleFrom(backgroundColor: _cat == i ? kAccent.withValues(alpha: .25) : null),
                      child: Text(emojiCategories[i].icon, style: const TextStyle(fontSize: 20)),
                    ),
                ]),
              ),
              SizedBox(
                height: 170,
                child: GridView.count(
                  crossAxisCount: 8,
                  children: [
                    for (final e in emojiCategories[_cat].emojis)
                      InkWell(onTap: () => _insert(e), child: Center(child: Text(e, style: const TextStyle(fontSize: 24)))),
                  ],
                ),
              ),
            ],
            _whenRow('remindAt', Icons.alarm_rounded, 'Recordar', 'no', [
              ('En 1 hora', () => DateTime.now().add(const Duration(hours: 1))),
              ('Esta noche', () => _at(DateTime.now().hour >= 21 ? 1 : 0, 21)),
              ('Mañana 9:00', () => _at(1, 9)),
            ]),
            _whenRow('expireAt', Icons.event_busy_rounded, 'Se despega sola', 'nunca', [
              ('Mañana', () => _at(1, 23)),
              ('En una semana', () => _at(7, 23)),
            ]),
            const SizedBox(height: 10),
            FilledButton.icon(
              onPressed: _save,
              icon: const Icon(Icons.push_pin_rounded),
              label: Text(widget.note == null ? 'Clavar la nota' : 'Guardar'),
            ),
            // respuestas
            if (widget.note != null) ...[
              const SizedBox(height: 16),
              Text('Respuestas', style: TextStyle(color: kMuted, fontWeight: FontWeight.w700)),
              for (final r in replies)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text.rich(TextSpan(children: [
                    TextSpan(text: '${r['by']}: ', style: const TextStyle(fontWeight: FontWeight.w800)),
                    TextSpan(text: '${r['text']}'),
                  ])),
                ),
              const SizedBox(height: 6),
              TextField(
                controller: _reply,
                textInputAction: TextInputAction.send,
                decoration: InputDecoration(
                  hintText: 'Responder…',
                  suffixIcon: IconButton(
                    icon: const Icon(Icons.send_rounded),
                    onPressed: () {
                      Notes.reply('${widget.note!['id']}', _reply.text);
                      Navigator.pop(context);
                    },
                  ),
                ),
                onSubmitted: (t) {
                  Notes.reply('${widget.note!['id']}', t);
                  Navigator.pop(context);
                },
              ),
            ],
          ]),
        ),
      ),
    );
  }
}

/// Muestrario de todos los estilos de nota (para revisarlos de un vistazo en las capturas de prueba).
class NoteStylesDemo extends StatefulWidget {
  const NoteStylesDemo({super.key});
  @override
  State<NoteStylesDemo> createState() => _NoteStylesDemoState();
}

class _NoteStylesDemoState extends State<NoteStylesDemo> {
  @override
  void initState() {
    super.initState();
    loadArt(const ['u_frame', 'u_panel_cream', 'u_panel', 'u_ribbon_red', 'u_ribbon_blue', 'u_ribbon_gold'], () {
      if (mounted) setState(() {});
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: const Color(0xFF0B1220),
        body: SafeArea(
          child: LayoutBuilder(builder: (context, box) {
            final cols = box.maxWidth > 700 ? 7 : 4;
            final w = (box.maxWidth - 12) / cols - 12;
            return SingleChildScrollView(
              padding: const EdgeInsets.all(12),
              child: Wrap(spacing: 12, runSpacing: 16, children: [
                for (var i = 0; i < Notes.styles.length; i++)
                  SizedBox(
                    width: w,
                    height: w * 1.05,
                    child: _StickyNote(
                      n: {
                        'text': Notes.styleNames[Notes.styles[i]],
                        'style': Notes.styles[i],
                        'color': Notes.colors[i % Notes.colors.length],
                        'font': 'normal',
                        'size': 15,
                        'by': 'Ana',
                        'alpha': 1.0,
                        'ribbon': 'blue',
                        'replies': const [],
                      },
                      scale: w / 170,
                    ),
                  ),
              ]),
            );
          }),
        ),
      );
}
