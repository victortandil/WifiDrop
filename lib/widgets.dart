import 'dart:io';
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'aliases.dart';
import 'main.dart';
import 'state.dart';

final bool isDesktopPlatform = Platform.isWindows || Platform.isMacOS || Platform.isLinux;

/// Paleta de colores: cambia según el tema (claro u oscuro).
class Palette {
  final Color bg, card, card2, muted, text, accent, onAccent, track;
  const Palette({
    required this.bg,
    required this.card,
    required this.card2,
    required this.muted,
    required this.text,
    required this.accent,
    required this.onAccent,
    required this.track,
  });

  static const dark = Palette(
    bg: Color(0xFF0F172A),
    card: Color(0xFF1E293B),
    card2: Color(0xFF273449),
    muted: Color(0xFF94A3B8),
    text: Color(0xFFF1F5F9),
    accent: Color(0xFF38BDF8),
    onAccent: Color(0xFF082F49),
    track: Color(0x1FFFFFFF),
  );

  static const light = Palette(
    bg: Color(0xFFF1F5F9),
    card: Color(0xFFFFFFFF),
    card2: Color(0xFFE2E8F0),
    muted: Color(0xFF64748B),
    text: Color(0xFF0F172A),
    accent: Color(0xFF0284C7),
    onAccent: Color(0xFFFFFFFF),
    track: Color(0x1F000000),
  );

  Palette withAccent(Color a, Color on) =>
      Palette(bg: bg, card: card, card2: card2, muted: muted, text: text, accent: a, onAccent: on, track: track);
}

/// Combinación de colores elegible en Ajustes.
class ColorTheme {
  final String id, name;
  final List<Color> colors; // degradado de íconos y botones
  final Color accentDark, accentLight;
  const ColorTheme(this.id, this.name, this.colors, this.accentDark, this.accentLight);
}

const colorThemes = [
  ColorTheme('oceano', 'Océano', [Color(0xFF38BDF8), Color(0xFF818CF8), Color(0xFFF472B6)], Color(0xFF38BDF8), Color(0xFF0284C7)),
  ColorTheme('atardecer', 'Atardecer', [Color(0xFFFB923C), Color(0xFFF43F5E), Color(0xFFA855F7)], Color(0xFFFB923C), Color(0xFFEA580C)),
  ColorTheme('bosque', 'Bosque', [Color(0xFF34D399), Color(0xFF14B8A6), Color(0xFF84CC16)], Color(0xFF34D399), Color(0xFF059669)),
  ColorTheme('uva', 'Uva', [Color(0xFFA78BFA), Color(0xFFC084FC), Color(0xFFF472B6)], Color(0xFFA78BFA), Color(0xFF7C3AED)),
  ColorTheme('fuego', 'Fuego', [Color(0xFFF87171), Color(0xFFFB923C), Color(0xFFFACC15)], Color(0xFFF87171), Color(0xFFDC2626)),
  ColorTheme('grafito', 'Grafito', [Color(0xFF94A3B8), Color(0xFF64748B), Color(0xFF38BDF8)], Color(0xFF94A3B8), Color(0xFF475569)),
];

ColorTheme currentColors = colorThemes.first;
bool _isDark = true;

/// Arma la paleta con el modo (oscuro/claro) y los colores elegidos.
void applyPalette({required bool dark, required String colorId}) {
  _isDark = dark;
  currentColors = colorThemes.firstWhere((c) => c.id == colorId, orElse: () => colorThemes.first);
  pal = dark
      ? Palette.dark.withAccent(currentColors.accentDark, const Color(0xFF0B1220))
      : Palette.light.withAccent(currentColors.accentLight, Colors.white);
}

Palette pal = Palette.dark;
Color get kBg => pal.bg;
Color get kCard => pal.card;
Color get kCard2 => pal.card2;
Color get kMuted => pal.muted;
Color get kText => pal.text;
Color get kAccent => pal.accent;
Color get kOnAccent => pal.onAccent;
Color get kTrack => pal.track;
Color get kOk => isDarkPalette ? const Color(0xFF4ADE80) : const Color(0xFF16A34A);
Color get kDanger => isDarkPalette ? const Color(0xFFF87171) : const Color(0xFFDC2626);

const _colors = [
  Color(0xFF0EA5E9), Color(0xFF8B5CF6), Color(0xFFF97316), Color(0xFF10B981), Color(0xFFEF4444),
  Color(0xFFEAB308), Color(0xFFEC4899), Color(0xFF14B8A6), Color(0xFF6366F1),
];

Color colorFor(String id) {
  var h = 7;
  for (final c in id.codeUnits) {
    h = (h * 31 + c) & 0x7fffffff;
  }
  return _colors[h % _colors.length];
}

IconData iconFor(DeviceType t) => switch (t) {
      DeviceType.phone => Icons.smartphone_rounded,
      DeviceType.tablet => Icons.tablet_android_rounded,
      DeviceType.desktop => Icons.computer_rounded,
    };

String fmtSize(int b) {
  const u = ['B', 'KB', 'MB', 'GB'];
  var v = b.toDouble();
  var i = 0;
  while (v >= 1024 && i < 3) {
    v /= 1024;
    i++;
  }
  return '${v.toStringAsFixed(i == 0 ? 0 : 1)} ${u[i]}';
}

/// Círculo con el ícono del dispositivo y, opcionalmente, anillo de progreso.
class Avatar extends StatelessWidget {
  final String id;
  final DeviceType? type; // null = "Todos"
  final double size;
  final double? progress;
  final bool highlight;

  const Avatar({super.key, required this.id, this.type, this.size = 96, this.progress, this.highlight = false});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(valueListenable: Aliases.changed, builder: (context, v, c) => _build(context));

  Widget _build(BuildContext context) {
    final isAll = type == null;
    final photo = isAll ? null : (id == appState.me.id ? Profiles.myPath : photoFor(id));
    final circle = AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: isAll ? null : colorFor(id),
        image: photo == null ? null : DecorationImage(image: ResizeImage(FileImage(File(photo)), width: 256), fit: BoxFit.cover),
        gradient: isAll ? const LinearGradient(colors: [Color(0xFF6366F1), Color(0xFFEC4899)]) : null,
        border: highlight
            ? Border.all(color: kAccent, width: 4)
            : Border.all(color: Colors.white.withValues(alpha: size >= 60 ? .35 : .25), width: size >= 60 ? 3 : 1.5),
        boxShadow: highlight
            ? [BoxShadow(color: kAccent.withValues(alpha: .5), blurRadius: 24)]
            : (size >= 60 ? [BoxShadow(color: (isAll ? const Color(0xFF818CF8) : colorFor(id)).withValues(alpha: .45), blurRadius: 22, offset: const Offset(0, 6))] : null),
      ),
      child: photo != null ? null : Icon(isAll ? Icons.groups_rounded : iconFor(type ?? DeviceType.phone), color: Colors.white, size: size * .48),
    );
    if (progress == null) return circle;
    return SizedBox(
      width: size + 16,
      height: size + 16,
      child: Stack(alignment: Alignment.center, children: [
        circle,
        SizedBox(
          width: size + 14,
          height: size + 14,
          child: CircularProgressIndicator(
            value: progress! <= 0 ? null : progress,
            strokeWidth: 5,
            color: kOk,
            backgroundColor: kTrack,
            strokeCap: StrokeCap.round,
          ),
        ),
        Positioned(
          right: 0,
          bottom: 0,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
            decoration: BoxDecoration(color: kOk, borderRadius: BorderRadius.circular(10)),
            child: Text('${((progress ?? 0) * 100).round()}%',
                style: const TextStyle(color: Color(0xFF052E16), fontWeight: FontWeight.w800, fontSize: 12)),
          ),
        ),
      ]),
    );
  }
}

/// Botón cuadrado grande con ícono y una etiqueta corta.
class BigAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color? color;
  BigAction({super.key, required this.icon, required this.label, required this.onTap, this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: kCard2.withValues(alpha: .55),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: kGlassBorder),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(22),
          onTap: onTap,
          child: AspectRatio(
            aspectRatio: 1,
            // en pantallas chicas el ícono se achica para que entre el texto
            child: LayoutBuilder(builder: (context, c) {
              final size = (c.maxHeight * .5).clamp(24.0, 40.0);
              return Padding(
                padding: const EdgeInsets.all(4),
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  color == null ? GradientIcon(icon, size: size) : Icon(icon, size: size, color: color),
                  SizedBox(height: c.maxHeight < 70 ? 2 : 4),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(label, maxLines: 1, style: TextStyle(color: kMuted, fontSize: c.maxHeight < 70 ? 11 : 12)),
                  ),
                ]),
              );
            }),
          ),
        ),
      ),
    );
  }
}

/// Ícono WiFi con pulso animado para el estado "buscando".
class Pulse extends StatefulWidget {
  const Pulse({super.key});
  @override
  State<Pulse> createState() => _PulseState();
}

class _PulseState extends State<Pulse> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(seconds: 2))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (_, __) => Container(
        width: 120,
        height: 120,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: kGlassFill,
          border: Border.all(color: kGlassBorder),
          boxShadow: [
            BoxShadow(
              color: kAccent.withValues(alpha: .45 * (1 - _c.value)),
              spreadRadius: 30 * _c.value,
            ),
          ],
        ),
        child: const GradientIcon(Icons.wifi_rounded, size: 58),
      ),
    );
  }
}

String fmtEta(Duration d) {
  final h = d.inHours, m = d.inMinutes % 60, s = d.inSeconds % 60;
  String two(int n) => n.toString().padLeft(2, '0');
  return h > 0 ? '$h:${two(m)}:${two(s)}' : '$m:${two(s)}';
}

/// Barra gruesa y colorida de progreso.
class FatBar extends StatelessWidget {
  final double? value; // null = indeterminada (esperando)
  final double height;
  const FatBar({super.key, required this.value, this.height = 16});

  static const gradient = LinearGradient(colors: [Color(0xFF22D3EE), Color(0xFF818CF8), Color(0xFFF472B6), Color(0xFFFBBF24)]);

  @override
  Widget build(BuildContext context) {
    final r = BorderRadius.circular(height / 2);
    if (value == null) {
      return ClipRRect(
        borderRadius: r,
        child: LinearProgressIndicator(minHeight: height, color: const Color(0xFF818CF8), backgroundColor: kTrack),
      );
    }
    return Container(
      height: height,
      decoration: BoxDecoration(color: kTrack, borderRadius: r),
      alignment: Alignment.centerLeft,
      child: AnimatedFractionallySizedBox(
        duration: const Duration(milliseconds: 250),
        widthFactor: value!.clamp(0.0, 1.0),
        heightFactor: 1,
        child: Container(
          decoration: BoxDecoration(
            gradient: gradient,
            borderRadius: r,
            boxShadow: [BoxShadow(color: const Color(0xFF818CF8).withValues(alpha: .45), blurRadius: 10)],
          ),
        ),
      ),
    );
  }
}

/// Tarjeta de una transferencia: quién, qué, barra, %, velocidad y tiempo restante.
class TransferCard extends StatelessWidget {
  final Transfer t;
  final VoidCallback? onCancel;
  const TransferCard({super.key, required this.t, this.onCancel});

  @override
  Widget build(BuildContext context) {
    final pct = (t.fraction * 100).floor();
    final eta = t.eta;
    final details = t.waiting
        ? t.waitingText
        : [
            '$pct%',
            '${fmtSize(t.done)} / ${fmtSize(t.total)}',
            if (t.speed > 0) '${fmtSize(t.speed.round())}/s',
          ].join(' · ');
    return Glass(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      radius: BorderRadius.circular(20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Avatar(id: t.peer.id, type: t.peer.type, size: 34),
          const SizedBox(width: 8),
          Icon(t.sending ? Icons.north_east_rounded : Icons.south_west_rounded,
              color: t.sending ? kAccent : kOk, size: 22),
          const SizedBox(width: 8),
          Expanded(
            child: Text('${t.peer.name} · ${t.label}',
                maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
          ),
          if (eta != null && !t.waiting) ...[
            Icon(Icons.timer_outlined, size: 18, color: kMuted),
            const SizedBox(width: 4),
            Text(fmtEta(eta), style: const TextStyle(fontWeight: FontWeight.w700, fontFeatures: [FontFeature.tabularFigures()])),
          ],
          if (onCancel != null) ...[
            const SizedBox(width: 6),
            SizedBox(
              width: 40,
              height: 40,
              child: IconButton.filledTonal(
                padding: EdgeInsets.zero,
                onPressed: onCancel,
                style: IconButton.styleFrom(backgroundColor: kDanger.withValues(alpha: .18), foregroundColor: kDanger),
                icon: const Icon(Icons.close_rounded, size: 24),
              ),
            ),
          ],
        ]),
        const SizedBox(height: 10),
        FatBar(value: t.waiting ? null : t.fraction),
        const SizedBox(height: 6),
        Text(details, style: TextStyle(color: kMuted, fontSize: 13, fontFeatures: [FontFeature.tabularFigures()])),
      ]),
    );
  }
}

// ====================== Estilo "vidrio" ======================

LinearGradient get kGradient => LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: currentColors.colors,
    );

/// Degradado de mis mensajes en el chat.
LinearGradient get kBubbleGradient => LinearGradient(colors: [currentColors.colors[0], currentColors.colors[1]]);

/// Fondo liso en lugar de la imagen (Ajustes → Apariencia).
bool plainBackground = false;

bool get isDarkPalette => _isDark;
Color get kGlassBorder => isDarkPalette ? const Color(0x24FFFFFF) : const Color(0x14000000);
Color get kGlassFill => kCard.withValues(alpha: isDarkPalette ? .55 : .62);

/// Fondo de la app: imagen desenfocada (celular o PC) con un velo según el tema.
class AppBackground extends StatelessWidget {
  final Widget child;
  const AppBackground({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final asset = size.width > size.height ? 'assets/bg_desktop.jpg' : 'assets/bg_phone.jpg';
    if (plainBackground) {
      // fondo liso con un toque del color elegido
      return Stack(fit: StackFit.expand, children: [
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color.alphaBlend(currentColors.colors.first.withValues(alpha: .10), kBg), kBg,
                Color.alphaBlend(currentColors.colors.last.withValues(alpha: .08), kBg)],
            ),
          ),
        ),
        child,
      ]);
    }
    return Stack(fit: StackFit.expand, children: [
      ColoredBox(color: kBg),
      Image.asset(asset, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox()),
      ColoredBox(color: isDarkPalette ? const Color(0x22000000) : const Color(0xC8F1F5F9)),
      // tinte suave del color elegido
      ColoredBox(color: currentColors.colors.first.withValues(alpha: currentColors.id == 'oceano' ? 0 : .07)),
      child,
    ]);
  }
}

/// Panel translúcido con desenfoque del fondo.
class Glass extends StatelessWidget {
  final Widget child;
  final BorderRadius radius;
  final EdgeInsetsGeometry? padding;
  final bool blur;
  final Color? border;
  final double borderWidth;

  const Glass({
    super.key,
    required this.child,
    this.radius = const BorderRadius.all(Radius.circular(22)),
    this.padding,
    this.blur = true,
    this.border,
    this.borderWidth = 1,
  });

  @override
  Widget build(BuildContext context) {
    final box = Container(
      padding: padding,
      decoration: BoxDecoration(
        borderRadius: radius,
        border: Border.all(color: border ?? kGlassBorder, width: borderWidth),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [kGlassFill, kCard.withValues(alpha: isDarkPalette ? .35 : .5)],
        ),
      ),
      child: child,
    );
    return ClipRRect(
      borderRadius: radius,
      child: blur ? BackdropFilter(filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18), child: box) : box,
    );
  }
}

/// Ícono pintado con el degradado de la marca.
class GradientIcon extends StatelessWidget {
  final IconData icon;
  final double size;
  const GradientIcon(this.icon, {super.key, this.size = 28});

  @override
  Widget build(BuildContext context) => ShaderMask(
        blendMode: BlendMode.srcIn,
        shaderCallback: (r) => kGradient.createShader(r),
        child: Icon(icon, size: size, color: Colors.white),
      );
}

/// Botón redondo (o redondeado) con fondo degradado.
class GradientButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onTap;
  final double size;
  final double iconSize;
  final BorderRadius? radius;
  const GradientButton({super.key, required this.icon, this.onTap, this.size = 56, this.iconSize = 28, this.radius});

  @override
  Widget build(BuildContext context) {
    final r = radius ?? BorderRadius.circular(size / 2);
    final enabled = onTap != null;
    return Opacity(
      opacity: enabled ? 1 : .45,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          gradient: kGradient,
          borderRadius: r,
          boxShadow: enabled ? [BoxShadow(color: const Color(0xFF818CF8).withValues(alpha: .45), blurRadius: 16, offset: const Offset(0, 4))] : null,
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: r,
            onTap: onTap,
            child: Icon(icon, size: iconSize, color: Colors.white),
          ),
        ),
      ),
    );
  }
}

/// Botón cuadrado de vidrio con ícono (barra superior).
class GlassIconButton extends StatelessWidget {
  final Widget icon;
  final VoidCallback onTap;
  final double size;
  const GlassIconButton({super.key, required this.icon, required this.onTap, this.size = 56});

  @override
  Widget build(BuildContext context) => SizedBox(
        width: size,
        height: size,
        child: Glass(
          radius: BorderRadius.circular(18),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(onTap: onTap, child: Center(child: icon)),
          ),
        ),
      );
}

/// Abre una hoja inferior con estilo vidrio.
Future<T?> showGlassSheet<T>(BuildContext context, WidgetBuilder builder) => showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      elevation: 0,
      builder: (ctx) => Glass(
        radius: const BorderRadius.vertical(top: Radius.circular(28)),
        child: SafeArea(top: false, child: builder(ctx)),
      ),
    );


/// Android: no apagar la pantalla mientras se usa (presentación, espejo, walkie-talkie, control).
void keepScreenOn(bool on) {
  if (!Platform.isAndroid) return;
  const MethodChannel('wifidrop/net').invokeMethod('keepScreenOn', {'on': on}).catchError((_) => null);
}
