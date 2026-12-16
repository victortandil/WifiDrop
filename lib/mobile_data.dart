import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'notifier.dart';
import 'widgets.dart';

/// Cuántos datos móviles gastó WiFiDrop (lo informa Android), con un botón para volver a cero
/// y un aviso cuando se pasa del límite elegido.
class MobileData {
  static const _ch = MethodChannel('wifidrop/net');
  static const limits = [0, 100, 250, 500, 1024, 2048, 5120]; // MB (0: sin aviso)

  static Future<int> _read(int since) async {
    try {
      return (await _ch.invokeMethod<int>('mobileData', {'since': since})) ?? -1;
    } catch (_) {
      return -1;
    }
  }

  /// (bytes usados desde la puesta en cero, o -1 si el teléfono no lo informa; desde cuándo).
  static Future<(int, int)> used({bool reset = false}) async {
    final p = await SharedPreferences.getInstance();
    var t0 = p.getInt('mobT0') ?? 0, base = p.getInt('mobB0') ?? 0;
    if (t0 == 0 || reset) {
      // Android cuenta de a tramos de un par de horas: se anota lo que ya había en el tramo para restarlo
      t0 = DateTime.now().millisecondsSinceEpoch;
      final now = await _read(t0 - 4 * 3600000);
      base = now < 0 ? 0 : now;
      await p.setInt('mobT0', t0);
      await p.setInt('mobB0', base);
      await p.remove('mobWarned');
    }
    final v = await _read(t0 - 4 * 3600000);
    return (v < 0 ? -1 : (v - base < 0 ? 0 : v - base), t0);
  }

  static Future<int> limitMb() async => (await SharedPreferences.getInstance()).getInt('mobLimit') ?? 0;

  static Future<void> setLimit(int mb) async {
    final p = await SharedPreferences.getInstance();
    await p.setInt('mobLimit', mb);
    await p.remove('mobWarned');
    await check();
  }

  /// Cada tanto: ¿se pasó del límite? Avisa una sola vez por cada puesta en cero.
  static void start() {
    if (!Platform.isAndroid) return;
    Timer(const Duration(seconds: 40), check);
    Timer.periodic(const Duration(minutes: 15), (_) => check());
  }

  static Future<void> check() async {
    if (!Platform.isAndroid) return;
    try {
      final p = await SharedPreferences.getInstance();
      final mb = p.getInt('mobLimit') ?? 0;
      if (mb <= 0) return;
      final (b, t0) = await used();
      if (b < mb * 1024 * 1024 || p.getInt('mobWarned') == t0) return;
      await p.setInt('mobWarned', t0);
      await Notifier.showAlways('Datos móviles: pasaste el límite', 'WiFiDrop ya usó ${fmtSize(b)} de datos del celular (tu aviso era a los ${_mb(mb)}).');
    } catch (_) {}
  }

  static String _mb(int mb) => mb >= 1024 ? '${(mb / 1024).toStringAsFixed(mb % 1024 == 0 ? 0 : 1)} GB' : '$mb MB';
  static String limitName(int mb) => mb == 0 ? 'Sin aviso' : _mb(mb);
}

class MobileDataCard extends StatefulWidget {
  const MobileDataCard({super.key});
  @override
  State<MobileDataCard> createState() => _MobileDataCardState();
}

class _MobileDataCardState extends State<MobileDataCard> {
  int? _bytes; // null: cargando; -1: el teléfono no lo informa
  int _t0 = 0, _limit = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool reset = false}) async {
    final (b, t0) = await MobileData.used(reset: reset);
    final l = await MobileData.limitMb();
    if (!mounted) return;
    setState(() {
      _bytes = b;
      _t0 = t0;
      _limit = l;
    });
  }

  @override
  Widget build(BuildContext context) {
    final d = DateTime.fromMillisecondsSinceEpoch(_t0);
    String two(int n) => n.toString().padLeft(2, '0');
    final b = _bytes;
    final over = b != null && _limit > 0 && b >= _limit * 1024 * 1024;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(b == null ? '…' : (b < 0 ? 'No disponible' : fmtSize(b)), style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: over ? Colors.redAccent : null)),
            Text(
                b != null && b < 0
                    ? 'Este teléfono no informa el consumo por app.'
                    : (_t0 == 0 ? '' : 'Desde el ${two(d.day)}/${two(d.month)} a las ${two(d.hour)}:${two(d.minute)}'),
                style: TextStyle(color: kMuted)),
          ]),
        ),
        IconButton(tooltip: 'Actualizar', icon: const Icon(Icons.refresh_rounded), onPressed: () => _load()),
        FilledButton.tonalIcon(onPressed: () => _load(reset: true), icon: const Icon(Icons.restart_alt_rounded), label: const Text('Poner en cero')),
      ]),
      const SizedBox(height: 10),
      Text('Avisarme cuando pase de:', style: TextStyle(color: kMuted)),
      const SizedBox(height: 4),
      Wrap(spacing: 8, runSpacing: 4, children: [
        for (final mb in MobileData.limits)
          ChoiceChip(
            label: Text(MobileData.limitName(mb)),
            selected: _limit == mb,
            onSelected: (_) async {
              await MobileData.setLimit(mb);
              _load();
            },
          ),
      ]),
      const SizedBox(height: 8),
      Text('Lo que WiFiDrop envió y recibió por la red del celular (conexiones lejanas, llamadas, avisos). Lo que va por WiFi no cuenta. Android lo informa con algo de demora, así que el aviso también puede tardar.', style: TextStyle(color: kMuted, fontSize: 12.5)),
    ]);
  }
}
