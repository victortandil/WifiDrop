import 'dart:io';

import 'package:flutter/material.dart';

import 'gallery_page.dart';
import 'main.dart';
import 'mobile_data.dart';
import 'state.dart';
import 'stats.dart';
import 'widgets.dart';

/// Cuánto se envió y recibió, con quién, y limpieza de recibidos viejos.
class StatsPage extends StatefulWidget {
  const StatsPage({super.key});

  @override
  State<StatsPage> createState() => _StatsPageState();
}

/// 'AAAA-MM-DD' → 'DD/MM' (como se lee en Argentina).
String _dm(String k) => '${k.substring(8)}/${k.substring(5, 7)}';

class _StatsPageState extends State<StatsPage> {
  int? _period = 30; // días; null = todo
  int? _onDisk; // bytes de recibidos que siguen en el disco
  bool _cleaning = false;

  @override
  void initState() {
    super.initState();
    _measure();
    _measureThumbs();
  }

  Future<void> _measure() async {
    var total = 0;
    for (final it in appState.inbox) {
      final p = it.path;
      if (p == null) continue;
      try {
        if (it.folder) {
          await for (final f in Directory(p).list(recursive: true)) {
            if (f is File) total += await f.length();
          }
        } else if (await File(p).exists()) {
          total += await File(p).length();
        }
      } catch (_) {}
    }
    if (mounted) setState(() => _onDisk = total);
  }

  List<InboxItem> _olderThan(int days) {
    final limit = DateTime.now().subtract(Duration(days: days));
    return [for (final it in appState.inbox) if (it.path != null && it.at.isBefore(limit)) it];
  }

  Future<void> _clean(int days) async {
    final items = _olderThan(days);
    if (items.isEmpty) {
      _msg('No hay archivos recibidos de hace más de $days días');
      return;
    }
    final size = items.fold<int>(0, (a, it) => a + it.size);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kCard,
        title: Text('¿Borrar ${items.length} ${items.length == 1 ? 'archivo' : 'archivos'}?'),
        content: Text('Son los recibidos hace más de $days días (unos ${fmtSize(size)}). '
            'Se borran del ${Platform.isAndroid ? 'celular' : 'equipo'} y no se pueden recuperar.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: kDanger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Borrar'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _cleaning = true);
    var freed = 0;
    for (final it in items) {
      try {
        final p = it.path!;
        if (it.folder) {
          final d = Directory(p);
          if (await d.exists()) await d.delete(recursive: true);
        } else {
          final f = File(p);
          if (await f.exists()) {
            freed += await f.length();
            await f.delete();
          }
        }
      } catch (_) {}
      appState.removeInbox(it);
    }
    if (!mounted) return;
    setState(() => _cleaning = false);
    _msg('Listo: se liberaron ${fmtSize(freed)}');
    _measure();
  }

  void _msg(String t) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(behavior: SnackBarBehavior.floating, content: Text(t, style: TextStyle(color: kText))));

  @override
  Widget build(BuildContext context) {
    final t = UsageStats.totals(_period);
    final devs = UsageStats.devices.entries.toList()
      ..sort((a, b) => ((b.value['sb'] as num) + (b.value['rb'] as num)).compareTo((a.value['sb'] as num) + (a.value['rb'] as num)));
    return Scaffold(
      appBar: AppBar(title: const Text('Estadísticas de uso')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Wrap(spacing: 8, children: [
          for (final (label, v) in [('7 días', 7), ('30 días', 30), ('Todo', null)])
            ChoiceChip(label: Text(label), selected: _period == v, onSelected: (_) => setState(() => _period = v)),
        ]),
        const SizedBox(height: 14),
        // las dos tarjetas a la misma altura
        IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(child: _total(Icons.upload_rounded, 'Enviado', t['sb']!, t['sf']!)),
          const SizedBox(width: 12),
          Expanded(child: _total(Icons.download_rounded, 'Recibido', t['rb']!, t['rf']!)),
        ]),
        ),
        const SizedBox(height: 18),
        _card('Por día', _chart()),
        const SizedBox(height: 18),
        _card(
          'Con quién',
          devs.isEmpty
              ? Text('Todavía no hay envíos', style: TextStyle(color: kMuted))
              : Column(children: [
                  for (final e in devs.take(8))
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const GradientIcon(Icons.devices_rounded, size: 28),
                      title: Text('${e.value['name']}'),
                      subtitle: Text(
                          '↑ ${fmtSize((e.value['sb'] as num).toInt())} (${e.value['sf']})   '
                          '↓ ${fmtSize((e.value['rb'] as num).toInt())} (${e.value['rf']})',
                          style: TextStyle(color: kMuted)),
                    ),
                ]),
        ),
        const SizedBox(height: 18),
        if (Platform.isAndroid) ...[
          _card('Datos móviles usados', const MobileDataCard()),
          const SizedBox(height: 18),
        ],
        _card(
          'Limpiar archivos recibidos',
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(_onDisk == null ? 'Midiendo…' : 'Ocupan ${fmtSize(_onDisk!)} en este ${Platform.isAndroid ? 'celular' : 'equipo'}',
                style: const TextStyle(fontSize: 16)),
            const SizedBox(height: 12),
            if (_cleaning)
              const FatBar(value: null, height: 8)
            else
              Wrap(spacing: 10, runSpacing: 10, children: [
                for (final d in [30, 90, 365])
                  OutlinedButton.icon(
                    onPressed: () => _clean(d),
                    icon: const Icon(Icons.cleaning_services_rounded),
                    label: Text('Más de ${d == 365 ? '1 año' : '$d días'} (${_olderThan(d).length})'),
                  ),
              ]),
          ]),
        ),
        const SizedBox(height: 18),
        _card(
          'Miniaturas guardadas',
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(_thumbs == null ? 'Midiendo…' : (_thumbs == 0 ? 'No hay ninguna guardada' : 'Ocupan ${fmtSize(_thumbs!)} en este ${Platform.isAndroid ? 'celular' : 'equipo'}'),
                style: const TextStyle(fontSize: 16)),
            const SizedBox(height: 4),
            Text('Son las copias chiquitas de las fotos que viste en otros equipos. Borrarlas no toca ninguna foto.', style: TextStyle(color: kMuted)),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: (_thumbs ?? 0) == 0 ? null : _clearThumbs,
              icon: const Icon(Icons.delete_sweep_rounded),
              label: const Text('Borrar miniaturas'),
            ),
          ]),
        ),
      ]),
    );
  }

  int? _thumbs;
  Future<void> _measureThumbs() async {
    final n = await client.savedThumbsSize();
    if (mounted) setState(() => _thumbs = n);
  }

  Future<void> _clearThumbs() async {
    final messenger = ScaffoldMessenger.of(context);
    final freed = await client.clearSavedThumbs();
    GalleryPage.forget();
    if (!mounted) return;
    messenger.showSnackBar(SnackBar(content: Text('Listo: se liberaron ${fmtSize(freed)}.')));
    setState(() => _thumbs = 0);
  }

  Widget _total(IconData icon, String label, int bytes, int files) => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: kCard.withValues(alpha: .8), borderRadius: BorderRadius.circular(22)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          GradientIcon(icon, size: 32),
          const SizedBox(height: 8),
          // el número en una sola línea (se achica en pantallas chicas)
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(fmtSize(bytes), maxLines: 1, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
          ),
          Text('$label · $files ${files == 1 ? 'archivo' : 'archivos'}', maxLines: 2, style: TextStyle(color: kMuted)),
        ]),
      );

  Widget _card(String title, Widget child) => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: kCard.withValues(alpha: .8), borderRadius: BorderRadius.circular(22)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
          const SizedBox(height: 12),
          child,
        ]),
      );

  /// Barras por día: enviado (arriba, color 1) y recibido (color 2).
  Widget _chart() {
    final n = _period == 7 ? 7 : 30;
    final now = DateTime.now();
    final keys = [for (var i = n - 1; i >= 0; i--) UsageStats.dayKey(now.subtract(Duration(days: i)))];
    final sent = [for (final k in keys) UsageStats.days[k]?['sb'] ?? 0];
    final recv = [for (final k in keys) UsageStats.days[k]?['rb'] ?? 0];
    final maxV = [...sent, ...recv].fold<int>(1, (a, b) => b > a ? b : a);
    const sentColor = Color(0xFF22D3EE), recvColor = Color(0xFFA78BFA);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SizedBox(
        height: 140,
        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          for (var i = 0; i < n; i++)
            Expanded(
              child: Tooltip(
                message: '${_dm(keys[i])}: ↑ ${fmtSize(sent[i])}  ↓ ${fmtSize(recv[i])}',
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 1.5),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    Expanded(child: _bar(sent[i] / maxV, sentColor)),
                    Expanded(child: _bar(recv[i] / maxV, recvColor)),
                  ]),
                ),
              ),
            ),
        ]),
      ),
      const SizedBox(height: 6),
      Row(children: [
        Text(_dm(keys.first), style: TextStyle(color: kMuted, fontSize: 12)),
        const Spacer(),
        _legend(sentColor, 'Enviado'),
        const SizedBox(width: 12),
        _legend(recvColor, 'Recibido'),
        const Spacer(),
        Text('Hoy', style: TextStyle(color: kMuted, fontSize: 12)),
      ]),
    ]);
  }

  Widget _bar(double f, Color c) => Container(
        height: f <= 0 ? 0 : (140 * f).clamp(3, 140).toDouble(),
        decoration: BoxDecoration(color: c, borderRadius: const BorderRadius.vertical(top: Radius.circular(3))),
      );

  Widget _legend(Color c, String t) => Row(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 10, height: 10, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(3))),
        const SizedBox(width: 4),
        Text(t, style: TextStyle(color: kMuted, fontSize: 12)),
      ]);
}
