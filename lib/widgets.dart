import 'dart:io';

import 'package:flutter/material.dart';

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
const kOk = Color(0xFF4ADE80);
const kDanger = Color(0xFFF87171);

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
  Widget build(BuildContext context) {
    final isAll = type == null;
    final circle = AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: isAll ? null : colorFor(id),
        gradient: isAll ? const LinearGradient(colors: [Color(0xFF6366F1), Color(0xFFEC4899)]) : null,
        border: highlight ? Border.all(color: kAccent, width: 4) : null,
        boxShadow: highlight ? [BoxShadow(color: kAccent.withValues(alpha: .5), blurRadius: 24)] : null,
      ),
      child: Icon(isAll ? Icons.groups_rounded : iconFor(type!), color: Colors.white, size: size * .48),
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
    return Material(
      color: kCard2,
      borderRadius: BorderRadius.circular(22),
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: onTap,
        child: AspectRatio(
          aspectRatio: 1,
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(icon, size: 48, color: color ?? kAccent),
            const SizedBox(height: 6),
            Text(label, style: TextStyle(color: kMuted, fontSize: 13)),
          ]),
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
          color: kCard,
          boxShadow: [
            BoxShadow(
              color: kAccent.withValues(alpha: .45 * (1 - _c.value)),
              spreadRadius: 30 * _c.value,
            ),
          ],
        ),
        child: Icon(Icons.wifi_rounded, size: 58, color: kAccent),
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
        ? 'Esperando ✓'
        : [
            '$pct%',
            '${fmtSize(t.done)} / ${fmtSize(t.total)}',
            if (t.speed > 0) '${fmtSize(t.speed.round())}/s',
          ].join(' · ');
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(color: kCard, borderRadius: BorderRadius.circular(20)),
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
