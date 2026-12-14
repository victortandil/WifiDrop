import 'package:flutter/material.dart';

import 'main.dart';
import 'state.dart';
import 'transfer.dart';
import 'widgets.dart';

/// Mide la conexión real entre este equipo y otro (velocidad y demora) y aconseja qué hacer.
class SpeedPage extends StatefulWidget {
  const SpeedPage({super.key});
  @override
  State<SpeedPage> createState() => _SpeedPageState();
}

class _SpeedPageState extends State<SpeedPage> {
  Peer? _peer;
  bool _running = false;
  String _step = '';
  int? _ping;
  double? _down, _up;
  String? _error;

  List<Peer> get _peers => appState.peerList.where((p) => !p.web && p.has('speed')).toList();

  @override
  void initState() {
    super.initState();
    final ps = _peers;
    if (ps.length == 1) _peer = ps.first;
  }

  Future<void> _run() async {
    final p = _peer;
    if (p == null || _running) return;
    setState(() {
      _running = true;
      _error = null;
      _ping = null;
      _down = null;
      _up = null;
      _step = 'Midiendo la demora…';
    });
    final pings = <int>[];
    for (var i = 0; i < 5; i++) {
      final t = await client.speedPing(p);
      if (t != null) pings.add(t);
    }
    if (!mounted) return;
    if (pings.isEmpty) {
      setState(() {
        _running = false;
        _error = 'No responde ${p.name}. ¿Está prendido y en la misma WiFi?';
      });
      return;
    }
    pings.sort();
    setState(() {
      _ping = pings[pings.length ~/ 2];
      _step = 'Bajando datos de ${p.name}…';
    });
    // una prueba corta para calcular cuánto mandar en unos 3 segundos
    final probe = await client.speedDown(p, 2 << 20);
    final mb = probe == null ? 8 : (probe * 3 / 8).clamp(4, 48).round();
    final down = await client.speedDown(p, mb << 20);
    if (!mounted) return;
    setState(() {
      _down = down ?? probe;
      _step = 'Subiendo datos a ${p.name}…';
    });
    final up = await client.speedUp(p, mb << 20);
    if (!mounted) return;
    setState(() {
      _up = up;
      _running = false;
      if (_down == null && _up == null) _error = 'Se cortó la prueba. Probá de nuevo.';
    });
  }

  String _mbps(double? v) => v == null ? '—' : (v >= 100 ? v.toStringAsFixed(0) : v.toStringAsFixed(1));

  /// Cuánto tardaría en pasar un archivo de [mb] megas a esa velocidad.
  String _time(double mbps, int mb) {
    final s = mb * 8 / mbps;
    if (s < 60) return '${s.round()} segundos';
    if (s < 3600) return '${(s / 60).round()} minutos';
    return '${(s / 3600).toStringAsFixed(1)} horas';
  }

  (String, String, Color) _verdict(double v, int ping) {
    if (v >= 200) return ('Excelente', 'La conexión entre los dos vuela. No hace falta cambiar nada.', kOk);
    if (v >= 60) return ('Buena', 'Anda bien para pasar fotos, videos y usar el control remoto.', kOk);
    if (v >= 15) {
      return (
        'Regular',
        'Para mejorar: acercá los equipos al router, o conectalos a la red de 5 GHz si el router la tiene (suele llamarse igual con "5G" al final).',
        const Color(0xFFF59E0B)
      );
    }
    return (
      'Lenta',
      'Algo está frenando la conexión: puede ser la distancia al router, paredes, muchos equipos usando la red o la red de 2,4 GHz. '
          'Probá cerca del router y, si se puede, conectá la PC con cable.',
      kDanger
    );
  }

  @override
  Widget build(BuildContext context) {
    final peers = _peers;
    final best = [_down, _up].whereType<double>().fold<double?>(null, (a, b) => a == null || b < a ? b : a);
    return Scaffold(
      appBar: AppBar(title: const Text('Medir la conexión')),
      body: ListView(padding: const EdgeInsets.all(18), children: [
        Text('Mide la velocidad real entre este equipo y otro de tu red (no la de internet).', style: TextStyle(color: kMuted)),
        const SizedBox(height: 14),
        if (peers.isEmpty)
          Text('No hay otro equipo conectado que lo permita. Abrí WiFiDrop actualizado en el otro equipo.', style: TextStyle(color: kMuted))
        else
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final p in peers)
              ChoiceChip(
                label: Text(p.name),
                selected: _peer?.id == p.id,
                onSelected: _running ? null : (_) => setState(() => _peer = p),
              ),
          ]),
        const SizedBox(height: 18),
        FilledButton.icon(
          onPressed: _peer == null || _running ? null : _run,
          icon: const Icon(Icons.speed_rounded),
          label: Text(_running ? 'Midiendo…' : 'Medir'),
        ),
        if (_running) ...[
          const SizedBox(height: 18),
          const LinearProgressIndicator(),
          const SizedBox(height: 8),
          Text(_step, textAlign: TextAlign.center, style: TextStyle(color: kMuted)),
        ],
        if (_error != null) ...[
          const SizedBox(height: 18),
          Text(_error!, style: TextStyle(color: kDanger)),
        ],
        if (_ping != null) ...[
          const SizedBox(height: 22),
          IntrinsicHeight(
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Expanded(child: _box(Icons.download_rounded, 'Baja', '${_mbps(_down)} Mb/s')),
              const SizedBox(width: 10),
              Expanded(child: _box(Icons.upload_rounded, 'Sube', '${_mbps(_up)} Mb/s')),
              const SizedBox(width: 10),
              Expanded(child: _box(Icons.timer_outlined, 'Demora', '$_ping ms')),
            ]),
          ),
        ],
        if (best != null && !_running) ...[
          const SizedBox(height: 18),
          Builder(builder: (_) {
            final (title, advice, color) = _verdict(best, _ping ?? 0);
            return Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: color.withValues(alpha: .14),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: color.withValues(alpha: .6)),
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: TextStyle(color: color, fontSize: 20, fontWeight: FontWeight.w900)),
                const SizedBox(height: 6),
                Text(advice),
                const SizedBox(height: 10),
                Text('A esta velocidad, un video de 1 GB tarda unos ${_time(best, 1024)}, y 100 fotos (300 MB), unos ${_time(best, 300)}.',
                    style: TextStyle(color: kMuted)),
              ]),
            );
          }),
        ],
      ]),
    );
  }

  Widget _box(IconData icon, String label, String value) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: kCard.withValues(alpha: .8), borderRadius: BorderRadius.circular(18)),
        child: Column(children: [
          GradientIcon(icon, size: 28),
          const SizedBox(height: 6),
          FittedBox(child: Text(value, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800))),
          Text(label, style: TextStyle(color: kMuted)),
        ]),
      );
}
