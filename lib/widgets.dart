import 'dart:io';
import 'dart:math';
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'aliases.dart';
import 'looks.dart';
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
  /// Temas sobrios: traen sus propios fondos y van sin imagen ni degradados de fondo.
  final Palette? dark, light;
  const ColorTheme(this.id, this.name, this.colors, this.accentDark, this.accentLight, {this.dark, this.light});
  bool get flat => dark != null;
}

Palette _p(int bg, int card, int card2, int muted, int text, int accent, bool dark) => Palette(
      bg: Color(bg), card: Color(card), card2: Color(card2), muted: Color(muted), text: Color(text), accent: Color(accent),
      onAccent: dark ? const Color(0xFF0B1220) : Colors.white, track: dark ? const Color(0x1FFFFFFF) : const Color(0x1F000000));

ColorTheme _sober(String id, String name, List<int> d, List<int> l) => ColorTheme(
    id, name, [Color(d[5]), Color(l[5])], Color(d[5]), Color(l[5]),
    dark: _p(d[0], d[1], d[2], d[3], d[4], d[5], true), light: _p(l[0], l[1], l[2], l[3], l[4], l[5], false));

final colorThemes = <ColorTheme>[
  // sobrios (estilo de sistema y de apps de mensajes): colores planos, sin fantasía
  _sober('sistema', 'Sistema', [0xFF202020, 0xFF2B2B2B, 0xFF373737, 0xFF9E9E9E, 0xFFFFFFFF, 0xFF60CDFF], [0xFFF3F3F3, 0xFFFFFFFF, 0xFFE5E5E5, 0xFF5F5F5F, 0xFF1A1A1A, 0xFF0067C0]),
  _sober('verde', 'Verde mensajes', [0xFF0B141A, 0xFF1F2C34, 0xFF2A3942, 0xFF8696A0, 0xFFE9EDEF, 0xFF00A884], [0xFFF0F2F5, 0xFFFFFFFF, 0xFFE9EDEF, 0xFF667781, 0xFF111B21, 0xFF008069]),
  _sober('azul', 'Azul mensajes', [0xFF0E1621, 0xFF17212B, 0xFF242F3D, 0xFF7F91A4, 0xFFF5F5F5, 0xFF5EB5F7], [0xFFF4F4F5, 0xFFFFFFFF, 0xFFE7EBF0, 0xFF707579, 0xFF0F1419, 0xFF3390EC]),
  _sober('carbon', 'Carbón', [0xFF121212, 0xFF1E1E1E, 0xFF2A2A2A, 0xFF9AA0A6, 0xFFE8EAED, 0xFF8AB4F8], [0xFFFAFAFA, 0xFFFFFFFF, 0xFFECEFF1, 0xFF5F6368, 0xFF202124, 0xFF1A73E8]),
  _sober('pizarra', 'Pizarra', [0xFF111827, 0xFF1F2937, 0xFF374151, 0xFF9CA3AF, 0xFFF9FAFB, 0xFF93C5FD], [0xFFF9FAFB, 0xFFFFFFFF, 0xFFE5E7EB, 0xFF6B7280, 0xFF111827, 0xFF1D4ED8]),
  _sober('arena', 'Arena', [0xFF1C1917, 0xFF292524, 0xFF44403C, 0xFFA8A29E, 0xFFFAFAF9, 0xFFD6B38A], [0xFFFAF7F2, 0xFFFFFFFF, 0xFFEDE6DA, 0xFF78716C, 0xFF1C1917, 0xFF92400E]),
  _sober('vino', 'Vino', [0xFF1A1416, 0xFF261C1F, 0xFF35272B, 0xFFA3989B, 0xFFF5F0F1, 0xFFD98A9A], [0xFFFAF6F7, 0xFFFFFFFF, 0xFFEFE4E6, 0xFF7A6B6F, 0xFF231A1C, 0xFF9F1239]),

  _sober('plata', 'Plata', [0xFF1E1E1F, 0xFF2C2C2E, 0xFF3A3A3C, 0xFF98989D, 0xFFF5F5F7, 0xFF0A84FF], [0xFFECECEE, 0xFFFFFFFF, 0xFFE2E2E6, 0xFF6E6E73, 0xFF1D1D1F, 0xFF007AFF]),
  _sober('adwa', 'Grafito azul', [0xFF242424, 0xFF303030, 0xFF3D3D3D, 0xFF9A9996, 0xFFFFFFFF, 0xFF78AEED], [0xFFFAFAFA, 0xFFFFFFFF, 0xFFEBEBEB, 0xFF5E5C64, 0xFF241F31, 0xFF1C71D8]),
  _sober('terminal', 'Terminal', [0xFF050805, 0xFF0C140C, 0xFF142014, 0xFF5FA36A, 0xFFB6F5BF, 0xFF39FF6A], [0xFFF2F7F2, 0xFFFFFFFF, 0xFFDDEBDD, 0xFF4B6B50, 0xFF0B2A12, 0xFF0A7A2A]),
  _sober('neon', 'Neón', [0xFF07070F, 0xFF10101E, 0xFF1A1A30, 0xFF8B8BB5, 0xFFF4F4FF, 0xFF22D3EE], [0xFFF5F3FF, 0xFFFFFFFF, 0xFFE9E5FF, 0xFF6B6594, 0xFF1A1433, 0xFFC026D3]),

  ColorTheme('oceano', 'Océano', [Color(0xFF38BDF8), Color(0xFF818CF8), Color(0xFFF472B6)], Color(0xFF38BDF8), Color(0xFF0284C7)),
  ColorTheme('atardecer', 'Atardecer', [Color(0xFFFB923C), Color(0xFFF43F5E), Color(0xFFA855F7)], Color(0xFFFB923C), Color(0xFFEA580C)),
  ColorTheme('bosque', 'Bosque', [Color(0xFF34D399), Color(0xFF14B8A6), Color(0xFF84CC16)], Color(0xFF34D399), Color(0xFF059669)),
  ColorTheme('uva', 'Uva', [Color(0xFFA78BFA), Color(0xFFC084FC), Color(0xFFF472B6)], Color(0xFFA78BFA), Color(0xFF7C3AED)),
  ColorTheme('fuego', 'Fuego', [Color(0xFFF87171), Color(0xFFFB923C), Color(0xFFFACC15)], Color(0xFFF87171), Color(0xFFDC2626)),
  ColorTheme('grafito', 'Grafito', [Color(0xFF94A3B8), Color(0xFF64748B), Color(0xFF38BDF8)], Color(0xFF94A3B8), Color(0xFF475569)),
];

ColorTheme currentColors = colorThemes.firstWhere((c) => c.id == 'oceano');
bool _isDark = true;

/// Arma la paleta con el modo (oscuro/claro) y los colores elegidos.
void applyPalette({required bool dark, required String colorId}) {
  _isDark = dark;
  currentColors = colorThemes.firstWhere((c) => c.id == colorId, orElse: () => colorThemes.firstWhere((c) => c.id == 'oceano'));
  if (currentColors.flat) {
    pal = dark ? currentColors.dark! : currentColors.light!;
    return;
  }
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
    // un fondo elegido en «Temas» manda; «el de siempre» deja lo de antes
    if (curBg == 'liso') return Stack(fit: StackFit.expand, children: [ColoredBox(color: kBg), child]);
    if (curBg != 'auto' && curBg != 'foto') {
      return Stack(fit: StackFit.expand, children: [
        ThemedBackground(kind: curBg, bg: kBg, a: currentColors.colors.first, b: currentColors.colors.last, dark: isDarkPalette, still: appState.batterySaver),
        child,
      ]);
    }
    if (currentColors.flat && curBg == 'auto') return Stack(fit: StackFit.expand, children: [ColoredBox(color: kBg), child]);
    if (plainBackground && curBg == 'auto') {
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
    // la forma del panel sale del tema elegido (vidrio, recto, con marco dibujado…)
    final st = panelLook;
    final r = st.maxRadius >= 99 ? radius : BorderRadius.circular(min(st.maxRadius, radius.topLeft.x));
    final bw = border != null ? max(borderWidth, st.border) : st.border <= 0 ? 0.0 : max(borderWidth, st.border);
    final bc = border ?? (st.ink ? const Color(0xFF0B0B12) : st.accentBorder ? kAccent : kGlassBorder);
    final fp = st.frame == null ? null : PanelFramePainter(st.frame!, r.topLeft.x);
    final box = CustomPaint(
      foregroundPainter: fp,
      child: Container(
        padding: fp == null ? padding : (padding ?? EdgeInsets.zero).add(const EdgeInsets.all(7)),
        decoration: BoxDecoration(
          borderRadius: r,
          border: bw <= 0 ? null : Border.all(color: bc, width: bw),
          color: st.fill >= 1 ? kCard : null,
          gradient: st.fill >= 1
              ? null
              : LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [kCard.withValues(alpha: st.fill + (isDarkPalette ? 0 : .07)), kCard.withValues(alpha: st.fill - (isDarkPalette ? .2 : .05))],
                ),
        ),
        child: child,
      ),
    );
    final clipped = ClipRRect(
      borderRadius: r,
      child: blur && st.blur ? BackdropFilter(filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18), child: box) : box,
    );
    if (!st.glow && !st.hardShadow) return clipped;
    // el resplandor o la sombra dura van por afuera del recorte
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: r,
        boxShadow: [st.glow ? BoxShadow(color: kAccent.withValues(alpha: .45), blurRadius: 14) : const BoxShadow(color: Color(0xCC000000), offset: Offset(3, 4))],
      ),
      child: clipped,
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
    final bl = buttonLook;
    final base = radius ?? BorderRadius.circular(size / 2);
    final r = bl.radius >= 99 ? base : BorderRadius.circular(min(bl.radius, base.topLeft.x));
    final enabled = onTap != null;
    return Opacity(
      opacity: enabled ? 1 : .45,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          gradient: bl.gradient ? kGradient : null,
          color: bl.gradient ? null : kAccent,
          borderRadius: r,
          border: bl.border > 0 ? Border.all(color: const Color(0xFF0B0B12), width: bl.border) : null,
          boxShadow: !enabled
              ? null
              : bl.border > 0
                  ? const [BoxShadow(color: Color(0xCC000000), offset: Offset(2, 3))]
                  : [BoxShadow(color: (bl.gradient ? const Color(0xFF818CF8) : kAccent).withValues(alpha: .45), blurRadius: 16, offset: const Offset(0, 4))],
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: r,
            onTap: onTap,
            child: Icon(icon, size: iconSize, color: bl.gradient ? Colors.white : pal.onAccent),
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


/// Menú en abanico: botones redondos en arco alrededor de donde se tocó. Devuelve la clave elegida.
Future<String?> showFan(BuildContext context, Offset at, List<(String, IconData, String, Color)> items) {
  final screen = MediaQuery.sizeOf(context);
  final n = items.length;
  final r = n <= 3 ? 104.0 : 124.0;
  final spread = n <= 3 ? 52.0 : 66.0; // grados hacia cada lado
  final reach = r * sin(spread * pi / 180) + 40;
  final cx = screen.width < reach * 2 ? screen.width / 2 : at.dx.clamp(reach, screen.width - reach);
  // se abre hacia arriba; si no hay lugar, hacia abajo
  final up = at.dy > r + 70;
  return showGeneralDialog<String>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Cerrar',
    barrierColor: Colors.black45,
    transitionDuration: const Duration(milliseconds: 220),
    pageBuilder: (ctx, a, b) => const SizedBox.shrink(),
    transitionBuilder: (ctx, a, b, child) {
      final t = Curves.easeOutBack.transform(a.value.clamp(0.0, 1.0));
      return Stack(children: [
        for (var i = 0; i < n; i++)
          () {
            final ang = (n == 1 ? 0.0 : -spread + 2 * spread * i / (n - 1)) * pi / 180;
            final (key, icon, label, color) = items[i];
            return Positioned(
              left: cx + r * sin(ang) * t - 36,
              top: at.dy + (up ? -1 : 1) * r * cos(ang) * t - 32,
              width: 72,
              child: Opacity(
                opacity: a.value.clamp(0.0, 1.0),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  // vidrio: deja ver el fondo desenfocado, teñido con el color de la acción y el del tema
                  Container(
                    width: 64,
                    height: 64,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(color: color.withValues(alpha: currentColors.flat ? .25 : .55), blurRadius: currentColors.flat ? 10 : 20, spreadRadius: 1),
                        const BoxShadow(color: Colors.black38, blurRadius: 8, offset: Offset(0, 4)),
                      ],
                    ),
                    child: ClipOval(
                      child: BackdropFilter(
                        filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: currentColors.flat
                                ? null
                                : LinearGradient(
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                    colors: [
                                      Color.alphaBlend(Colors.white.withValues(alpha: .28), color.withValues(alpha: .62)),
                                      color.withValues(alpha: .50),
                                      Color.alphaBlend(kAccent.withValues(alpha: .30), color.withValues(alpha: .58)),
                                    ],
                                  ),
                            // temas sobrios: superficie del tema, con el color solo en el borde y el ícono
                            color: currentColors.flat ? kCard.withValues(alpha: .94) : null,
                            border: Border.all(color: currentColors.flat ? color : Colors.white.withValues(alpha: .55), width: currentColors.flat ? 2 : 1.4),
                          ),
                          child: Material(
                            color: Colors.transparent,
                            child: InkWell(
                              customBorder: const CircleBorder(),
                              onTap: () => Navigator.pop(ctx, key),
                              child: Center(child: Icon(icon, color: currentColors.flat ? color : Colors.white, size: 29, shadows: currentColors.flat ? null : const [Shadow(blurRadius: 8, color: Colors.black45)])),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Material(
                    color: Colors.transparent,
                    child: Text(label,
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12, shadows: [Shadow(blurRadius: 6)])),
                  ),
                ]),
              ),
            );
          }(),
      ]);
    },
  );
}


/// Cambio de pantalla sin tapar el fondo: la que sale se desvanece y la que entra aparece
/// con un leve deslizamiento. (El efecto de fábrica pinta un color liso detrás durante el cambio,
/// y el fondo de la app desaparecía un instante.)
class SoftPageTransitions extends PageTransitionsBuilder {
  const SoftPageTransitions();

  @override
  Widget buildTransitions<T>(PageRoute<T> route, BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation, Widget child) {
    final enter = CurvedAnimation(parent: animation, curve: const Interval(.25, 1, curve: Curves.easeOutCubic), reverseCurve: const Interval(.25, 1, curve: Curves.easeInCubic));
    final leave = CurvedAnimation(parent: secondaryAnimation, curve: const Interval(0, .45, curve: Curves.easeOut), reverseCurve: const Interval(0, .45, curve: Curves.easeIn));
    return FadeTransition(
      opacity: Tween(begin: 1.0, end: 0.0).animate(leave),
      child: FadeTransition(
        opacity: enter,
        child: SlideTransition(position: Tween(begin: const Offset(.04, 0), end: Offset.zero).animate(enter), child: child),
      ),
    );
  }
}
