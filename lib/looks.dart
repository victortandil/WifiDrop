import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';

import 'game_art.dart';
import 'widgets.dart';

/// Temas completos de la app. Un tema es la suma de cinco partes que se pueden mezclar:
/// colores, paneles (las «ventanas»), botones, fondo y letra.

/// Cómo se dibujan los paneles.
class PanelLook {
  final String name;
  final double maxRadius; // 99 = el de siempre
  final double border; // grosor mínimo del borde
  final bool blur; // vidrio esmerilado
  final double fill; // 1 = color lleno; menos = translúcido
  final String? frame; // marco dibujado (de los packs de imágenes)
  final bool ink; // borde oscuro, como dibujado
  final bool accentBorder, glow, hardShadow;
  const PanelLook(this.name,
      {this.maxRadius = 99, this.border = 1, this.blur = false, this.fill = 1, this.frame, this.ink = false, this.accentBorder = false, this.glow = false, this.hardShadow = false});
}

const panelLooks = <String, PanelLook>{
  'vidrio': PanelLook('Vidrio', blur: true, fill: .55),
  'suave': PanelLook('Cristal suave', maxRadius: 12, blur: true, fill: .74),
  'solido': PanelLook('Sólido', maxRadius: 14),
  'recto': PanelLook('Ventana recta', maxRadius: 8),
  'plano': PanelLook('Plano sin borde', maxRadius: 12, border: 0),
  'grueso': PanelLook('Borde grueso', maxRadius: 18, border: 3, ink: true, hardShadow: true),
  'pixel': PanelLook('Cuadrado', maxRadius: 0, border: 2, accentBorder: true),
  'neon': PanelLook('Neón', maxRadius: 10, border: 1.6, fill: .82, accentBorder: true, glow: true),
  'madera': PanelLook('Marco de madera', maxRadius: 14, border: 0, frame: 'u_panel'),
  'crema': PanelLook('Marco dulce', maxRadius: 16, border: 0, frame: 'u_panel_cream'),
  'dorado': PanelLook('Marco dorado', maxRadius: 10, border: 0, frame: 'u_frame'),
};

/// Cómo son los botones (y, con ellos, los diálogos, casilleros y etiquetas).
class ButtonLook {
  final String name;
  final double radius; // 99 = píldora
  final bool gradient; // degradado de colores, o color liso
  final double border; // borde oscuro
  const ButtonLook(this.name, {this.radius = 99, this.gradient = true, this.border = 0});
}

const buttonLooks = <String, ButtonLook>{
  'redondo': ButtonLook('Redondos'),
  'suave': ButtonLook('Suaves', radius: 12),
  'plano': ButtonLook('Planos', radius: 8, gradient: false),
  'recto': ButtonLook('Rectos', radius: 4, gradient: false),
  'grueso': ButtonLook('Gorditos', radius: 16, gradient: false, border: 3),
  'pixel': ButtonLook('Cuadrados', radius: 0, gradient: false, border: 2),
};

const bgLooks = <String, String>{
  'auto': 'El de siempre',
  'foto': 'Imagen',
  'degrade': 'Degradé',
  'liso': 'Liso',
  'aurora': 'Aurora',
  'ondas': 'Ondas',
  'puntos': 'Lunares',
  'cuadricula': 'Cuadrícula',
  'diagonal': 'Rayas',
  'papel': 'Papel',
};

const fontLooks = <String, String>{
  'normal': 'Normal',
  'serif': 'Clásica',
  'mono': 'Máquina',
  'redonda': 'Informal',
  'angosta': 'Angosta',
};

/// La familia de letra de cada opción, según el equipo (no se agregan archivos: son las del sistema).
(String?, List<String>) fontOf(String id) => switch (id) {
      'serif' => (Platform.isWindows ? 'Georgia' : 'serif', const ['Georgia', 'Times New Roman', 'serif']),
      'mono' => (Platform.isWindows ? 'Consolas' : 'monospace', const ['Consolas', 'Courier New', 'monospace']),
      'redonda' => (Platform.isWindows ? 'Comic Sans MS' : 'casual', const ['Comic Sans MS', 'casual', 'cursive']),
      'angosta' => (Platform.isWindows ? 'Bahnschrift Condensed' : 'sans-serif-condensed', const ['Arial Narrow', 'sans-serif-condensed']),
      _ => (null, const <String>[]),
    };

/// Lo elegido ahora (lo carga la app al arrancar y cada vez que cambia).
String curPanel = 'vidrio', curButtons = 'redondo', curBg = 'auto', curFont = 'normal';
PanelLook get panelLook => panelLooks[curPanel] ?? panelLooks['vidrio']!;
ButtonLook get buttonLook => buttonLooks[curButtons] ?? buttonLooks['redondo']!;

/// Carga (una sola vez) los marcos dibujados; avisa cuando están para volver a pintar.
bool _framesAsked = false;
void ensureFrameArt(VoidCallback done) {
  if (_framesAsked) return;
  _framesAsked = true;
  loadArt(const ['u_frame', 'u_panel_cream', 'u_panel'], done);
}

/// Un tema armado: de qué tema sale cada parte.
class AppTheme {
  final String id, name, desc, colors, panel, buttons, bg, font;
  final String? mode; // dark | light | null (no toca claro/oscuro)
  const AppTheme(this.id, this.name, this.desc, {required this.colors, this.mode, required this.panel, required this.buttons, required this.bg, this.font = 'normal'});
}

const appThemes = <AppTheme>[
  AppTheme('clasico', 'Clásico', 'El de siempre: vidrio y colores', colors: 'oceano', mode: 'dark', panel: 'vidrio', buttons: 'redondo', bg: 'auto'),
  AppTheme('ventanas', 'Ventanas', 'Sobrio, de escritorio de PC', colors: 'sistema', panel: 'recto', buttons: 'recto', bg: 'ondas'),
  AppTheme('cristal', 'Cristal', 'Claro, translúcido y redondeado', colors: 'plata', mode: 'light', panel: 'suave', buttons: 'suave', bg: 'aurora'),
  AppTheme('pinguino', 'Pingüino', 'Plano y simple, de escritorio libre', colors: 'adwa', mode: 'dark', panel: 'plano', buttons: 'plano', bg: 'liso'),
  AppTheme('terminal', 'Terminal', 'Negro y verde, letra de máquina', colors: 'terminal', mode: 'dark', panel: 'pixel', buttons: 'pixel', bg: 'cuadricula', font: 'mono'),
  AppTheme('oficina', 'Oficina', 'Profesional y discreto', colors: 'pizarra', panel: 'solido', buttons: 'plano', bg: 'liso'),
  AppTheme('ejecutivo', 'Ejecutivo', 'Oscuro, elegante, letra clásica', colors: 'arena', mode: 'dark', panel: 'solido', buttons: 'recto', bg: 'degrade', font: 'serif'),
  AppTheme('papel', 'Papel', 'Claro como una hoja, para leer', colors: 'arena', mode: 'light', panel: 'plano', buttons: 'plano', bg: 'papel', font: 'serif'),
  AppTheme('madera', 'Madera', 'Marcos de madera y botones gorditos', colors: 'bosque', mode: 'dark', panel: 'madera', buttons: 'grueso', bg: 'diagonal'),
  AppTheme('caramelo', 'Caramelo', 'Marcos dulces y lunares', colors: 'uva', mode: 'light', panel: 'crema', buttons: 'redondo', bg: 'puntos', font: 'redonda'),
  AppTheme('dorado', 'Dorado', 'Marcos dorados sobre vino', colors: 'vino', mode: 'dark', panel: 'dorado', buttons: 'suave', bg: 'degrade', font: 'serif'),
  AppTheme('neon', 'Neón', 'Bordes que brillan en la oscuridad', colors: 'neon', mode: 'dark', panel: 'neon', buttons: 'suave', bg: 'cuadricula'),
  AppTheme('historieta', 'Historieta', 'Bordes gruesos y colores vivos', colors: 'atardecer', mode: 'light', panel: 'grueso', buttons: 'grueso', bg: 'puntos', font: 'redonda'),
  AppTheme('aurora', 'Aurora', 'Vidrio sobre luces de colores', colors: 'uva', mode: 'dark', panel: 'vidrio', buttons: 'redondo', bg: 'aurora'),
];

/// El marco dibujado de un panel: solo el borde (el centro queda del color del tema, para que se lea).
class PanelFramePainter extends CustomPainter {
  final String art;
  final double radius;
  PanelFramePainter(this.art, this.radius);
  static const _corner = {'u_frame': 70.0, 'u_panel_cream': 52.0, 'u_panel': 40.0};
  static const _thick = {'u_frame': 11.0, 'u_panel_cream': 9.0, 'u_panel': 9.0};

  @override
  void paint(Canvas canvas, Size size) {
    final img = gemArt[art];
    if (img == null) return;
    final t = min(_thick[art]!, min(size.width, size.height) / 5);
    final inner = RRect.fromRectAndRadius((Offset.zero & size).deflate(t), Radius.circular(max(0, radius - t * .6)));
    canvas.save();
    canvas.clipPath(Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addRRect(inner));
    Slice9(img, corner: _corner[art]!, show: min(22, min(size.width, size.height) / 2.4)).paint(canvas, size);
    canvas.restore();
    canvas.drawRRect(inner, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = const Color(0x55000000));
  }

  @override
  bool shouldRepaint(covariant PanelFramePainter old) => old.art != art || old.radius != radius || gemArt.length != _n;
  final int _n = gemArt.length;
}

/// Los fondos dibujados (los que no son imagen): se pintan con los colores del tema.
class BgPainter extends CustomPainter {
  final String kind;
  final Color bg, a, b;
  final bool dark;
  /// Para que se mueva: un reloj que da vueltas de 0 a 1 (sin él, queda quieto).
  final Animation<double>? clock;
  BgPainter(this.kind, this.bg, this.a, this.b, this.dark, {this.clock}) : super(repaint: clock);

  @override
  void paint(Canvas canvas, Size size) {
    final r = Offset.zero & size;
    final w = size.width, h = size.height;
    canvas.drawRect(r, Paint()..color = bg);
    final soft = dark ? .16 : .12;
    // todo el movimiento da vueltas enteras: al terminar el ciclo queda justo donde empezó (sin saltos)
    final t = clock?.value ?? 0;
    double wave(double turns, [double phase = 0]) => sin(2 * pi * (t * turns + phase));
    switch (kind) {
      case 'aurora':
        // manchas grandes de luz de colores
        void blob(double fx, double fy, double rad, Color c, double al) => canvas.drawCircle(
            Offset(w * fx, h * fy),
            max(w, h) * rad,
            Paint()
              ..shader = RadialGradient(colors: [c.withValues(alpha: al), c.withValues(alpha: 0)]).createShader(Rect.fromCircle(center: Offset(w * fx, h * fy), radius: max(w, h) * rad)));
        blob(.12 + .10 * wave(1), .1 + .08 * wave(1, .25), .55, a, dark ? .5 : .38);
        blob(.92 + .09 * wave(1, .4), .3 + .12 * wave(2, .1), .5, b, dark ? .45 : .34);
        blob(.3 + .14 * wave(1, .7), .95 + .07 * wave(2, .5), .6, Color.lerp(a, b, .5)!, dark ? .4 : .3);
      case 'ondas':
        // cintas curvas, como un fondo de escritorio
        for (var i = 0; i < 5; i++) {
          final y0 = h * (.25 + i * .14 + .025 * wave(1, i * .2));
          final p = Path()
            ..moveTo(0, y0)
            ..cubicTo(w * .3, y0 - h * (.22 + .07 * wave(2, i * .15)), w * .62, y0 + h * (.2 + .07 * wave(1, .5 + i * .1)), w, y0 - h * .08)
            ..lineTo(w, h)
            ..lineTo(0, h)
            ..close();
          canvas.drawPath(p, Paint()..color = Color.lerp(a, b, i / 4)!.withValues(alpha: soft * .75));
        }
      case 'puntos':
        final gap = 34.0;
        final pt = Paint()..color = a.withValues(alpha: soft + .04);
        var row = 0;
        // los lunares bajan despacio en diagonal (dos filas por ciclo: la trama queda igual al volver a empezar)
        final dy = gap * 2 * t, dx = gap * t;
        for (var y = gap / 2 - gap * 2 + dy; y < h + gap; y += gap, row++) {
          for (var x = (row.isEven ? gap / 2 : gap) - gap + dx; x < w + gap; x += gap) {
            canvas.drawCircle(Offset(x, y), 5 + .8 * wave(2, row * .1), pt);
          }
        }
      case 'cuadricula':
        final pt = Paint()
          ..color = a.withValues(alpha: soft)
          ..strokeWidth = 1;
        final sh = 32 * 2 * t; // la cuadrícula se desliza hacia abajo y a la derecha
        for (var x = sh % 32 - 32; x < w; x += 32) {
          canvas.drawLine(Offset(x, 0), Offset(x, h), pt);
        }
        for (var y = sh % 32 - 32; y < h; y += 32) {
          canvas.drawLine(Offset(0, y), Offset(w, y), pt);
        }
        // y una franja de luz que la recorre
        final gy = h * ((t * 2) % 1.0);
        canvas.drawRect(Rect.fromLTWH(0, gy - 60, w, 120), Paint()..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [a.withValues(alpha: 0), a.withValues(alpha: soft * .6), a.withValues(alpha: 0)]).createShader(Rect.fromLTWH(0, gy - 60, w, 120)));
      case 'diagonal':
        final pt = Paint()
          ..color = a.withValues(alpha: soft * .7)
          ..strokeWidth = 14;
        for (var x = -h - 44 + 44 * 3 * t % 44; x < w; x += 44) {
          canvas.drawLine(Offset(x, h), Offset(x + h, 0), pt);
        }
      case 'papel':
        // fibras y renglones apenas marcados
        final rnd = Random(5);
        final fp = Paint()
          ..color = (dark ? Colors.white : Colors.black).withValues(alpha: .045)
          ..strokeWidth = 1;
        for (var i = 0; i < 260; i++) {
          final o = Offset(rnd.nextDouble() * w, rnd.nextDouble() * h);
          canvas.drawLine(o, o + Offset(4 + rnd.nextDouble() * 10, rnd.nextDouble() * 2 - 1), fp);
        }
        canvas.drawRect(r, Paint()..shader = RadialGradient(radius: 1.1, colors: [const Color(0x00000000), a.withValues(alpha: .1)]).createShader(r));
      case 'degrade':
        canvas.drawRect(
            r,
            Paint()
              ..shader = LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color.alphaBlend(a.withValues(alpha: .22 + .1 * wave(1)), bg), bg, Color.alphaBlend(b.withValues(alpha: .2 + .1 * wave(1, .5)), bg)])
                  .createShader(r));
    }
  }

  @override
  bool shouldRepaint(covariant BgPainter old) => old.kind != kind || old.bg != bg || old.a != a || old.b != b || old.dark != dark || old.clock != clock;
}

/// El fondo dibujado de un tema, con un movimiento lento y continuo (se queda quieto en modo ahorro de batería).
class ThemedBackground extends StatefulWidget {
  final String kind;
  final Color bg, a, b;
  final bool dark, still;
  const ThemedBackground({super.key, required this.kind, required this.bg, required this.a, required this.b, required this.dark, this.still = false});
  @override
  State<ThemedBackground> createState() => _ThemedBackgroundState();
}

class _ThemedBackgroundState extends State<ThemedBackground> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(seconds: 40));
  bool get _moves => !widget.still && widget.kind != 'papel' && widget.kind != 'liso';

  void _sync() {
    if (_moves && !_c.isAnimating) _c.repeat();
    if (!_moves && _c.isAnimating) _c.stop();
  }

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(covariant ThemedBackground old) {
    super.didUpdateWidget(old);
    _sync();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      RepaintBoundary(child: CustomPaint(size: Size.infinite, painter: BgPainter(widget.kind, widget.bg, widget.a, widget.b, widget.dark, clock: _moves ? _c : null)));
}

/// Muestra chiquita de un tema (para elegirlo de un vistazo).
class ThemeSwatch extends StatelessWidget {
  final AppTheme t;
  final bool dark; // claro/oscuro en uso (para los temas que no lo fijan)
  const ThemeSwatch({super.key, required this.t, required this.dark});

  @override
  Widget build(BuildContext context) {
    final ct = colorThemes.firstWhere((c) => c.id == t.colors, orElse: () => colorThemes.first);
    final d = t.mode == null ? dark : t.mode == 'dark';
    final p = ct.flat ? (d ? ct.dark! : ct.light!) : (d ? Palette.dark : Palette.light).withAccent(d ? ct.accentDark : ct.accentLight, Colors.white);
    final pl = panelLooks[t.panel]!, bl = buttonLooks[t.buttons]!;
    final (fam, fb) = fontOf(t.font);
    final pr = min(pl.maxRadius, 12.0);
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: CustomPaint(
        painter: BgPainter(t.bg == 'auto' || t.bg == 'foto' ? 'degrade' : t.bg, p.bg, ct.colors.first, ct.colors.last, d),
        child: Padding(
          padding: const EdgeInsets.all(9),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(
              child: CustomPaint(
                foregroundPainter: pl.frame == null ? null : PanelFramePainter(pl.frame!, pr),
                child: Container(
                  padding: EdgeInsets.all(pl.frame == null ? 6 : 11),
                  decoration: BoxDecoration(
                    color: p.card.withValues(alpha: pl.fill.clamp(.6, 1.0)),
                    borderRadius: BorderRadius.circular(pr),
                    border: pl.border <= 0 ? null : Border.all(color: pl.ink ? Colors.black : (pl.accentBorder ? p.accent : p.muted.withValues(alpha: .35)), width: min(pl.border, 2.5)),
                    boxShadow: pl.glow
                        ? [BoxShadow(color: p.accent.withValues(alpha: .7), blurRadius: 8)]
                        : pl.hardShadow
                            ? const [BoxShadow(color: Colors.black, offset: Offset(2, 3))]
                            : null,
                  ),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Aa', style: TextStyle(color: p.text, fontSize: 15, fontWeight: FontWeight.w800, fontFamily: fam, fontFamilyFallback: fb, height: 1)),
                    const SizedBox(height: 4),
                    Container(height: 3, width: 34, color: p.muted.withValues(alpha: .7)),
                    const SizedBox(height: 3),
                    Container(height: 3, width: 22, color: p.muted.withValues(alpha: .45)),
                  ]),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Container(
              height: 16,
              decoration: BoxDecoration(
                color: bl.gradient ? null : p.accent,
                gradient: bl.gradient ? LinearGradient(colors: ct.colors) : null,
                borderRadius: BorderRadius.circular(min(bl.radius, 8)),
                border: bl.border > 0 ? Border.all(color: Colors.black, width: 1.6) : null,
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Muestrario de todos los temas (para revisarlos de un vistazo en las capturas de prueba).
class ThemesDemo extends StatefulWidget {
  const ThemesDemo({super.key});
  @override
  State<ThemesDemo> createState() => _ThemesDemoState();
}

class _ThemesDemoState extends State<ThemesDemo> {
  @override
  void initState() {
    super.initState();
    _framesAsked = false;
    ensureFrameArt(() {
      if (mounted) setState(() {});
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: const Color(0xFF111827),
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(10),
            child: Wrap(spacing: 10, runSpacing: 10, children: [
              for (final t in appThemes)
                SizedBox(
                  width: 150,
                  child: Column(children: [
                    SizedBox(height: 140, child: ThemeSwatch(t: t, dark: true)),
                    Text(t.name, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
                  ]),
                ),
            ]),
          ),
        ),
      );
}
