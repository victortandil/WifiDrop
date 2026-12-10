import 'package:flutter/material.dart';

import 'main.dart';
import 'net_util.dart';
import 'widgets.dart';

/// Equipos que responden en la red local, con la opción de invitarlos a WiFiDrop.
class NetworkPage extends StatefulWidget {
  const NetworkPage({super.key});
  @override
  State<NetworkPage> createState() => _NetworkPageState();
}

class _NetworkPageState extends State<NetworkPage> {
  List<NetDevice> _devices = [];
  bool _scanning = false;
  double _progress = 0;
  bool _stop = false;

  @override
  void initState() {
    super.initState();
    _scan();
  }

  @override
  void dispose() {
    _stop = true;
    super.dispose();
  }

  Future<void> _scan() async {
    setState(() {
      _scanning = true;
      _progress = 0;
    });
    final appIps = {for (final p in appState.peers.values) if (!p.web) p.ip};
    final list = await scanNetwork(
      appIps: appIps,
      cancelled: () => _stop,
      onProgress: (d, n) {
        if (mounted) setState(() => _progress = d / n);
      },
    );
    if (!mounted) return;
    setState(() {
      _devices = list;
      _scanning = false;
    });
  }

  Future<void> _invite() async {
    final r = await Invite.shareMessage();
    if (!mounted || r == 'shared') return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      behavior: SnackBarBehavior.floating,
      content: Text(r == 'copied' ? 'Invitación copiada: pegala en WhatsApp, mail o donde quieras' : 'No se pudo compartir',
          style: TextStyle(color: kText)),
    ));
  }

  IconData _icon(String kind) => switch (kind) {
        'WiFiDrop' => Icons.check_circle_rounded,
        'iPhone / iPad' => Icons.phone_iphone_rounded,
        'Celular Android' => Icons.phone_android_rounded,
        'Computadora' || 'Computadora / servidor' => Icons.computer_rounded,
        'Apple (Mac / AirPlay)' => Icons.laptop_mac_rounded,
        'TV / Chromecast' => Icons.tv_rounded,
        'Impresora' => Icons.print_rounded,
        'Router' => Icons.router_rounded,
        _ => Icons.devices_other_rounded,
      };

  bool _invitable(String kind) => !{'WiFiDrop', 'Router', 'Impresora', 'TV / Chromecast'}.contains(kind);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        title: const GradientIcon(Icons.wifi_find_rounded, size: 30),
        centerTitle: true,
        actions: [
          IconButton(onPressed: _scanning ? null : _scan, icon: const Icon(Icons.refresh_rounded), iconSize: 28),
          const SizedBox(width: 6),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: ListView(padding: const EdgeInsets.all(16), children: [
            Glass(
              padding: const EdgeInsets.all(14),
              radius: BorderRadius.circular(18),
              child: Row(children: [
                Icon(Icons.info_outline_rounded, color: kMuted),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Lista aproximada: muchos celulares (sobre todo iPhone) no responden por privacidad y no aparecen. '
                    'No se les puede mandar un aviso a equipos sin la app: usá "Invitar" para mandarles el enlace por WhatsApp o mail.',
                    style: TextStyle(color: kMuted, fontSize: 13),
                  ),
                ),
              ]),
            ),
            const SizedBox(height: 14),
            if (_scanning) ...[
              FatBar(value: _progress),
              const SizedBox(height: 6),
              Text('Buscando… ${(_progress * 100).round()}%', style: TextStyle(color: kMuted, fontSize: 13)),
              const SizedBox(height: 14),
            ],
            if (!_scanning && _devices.isEmpty)
              Padding(
                padding: const EdgeInsets.all(30),
                child: Icon(Icons.wifi_off_rounded, size: 80, color: kCard2),
              ),
            for (final d in _devices)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: kCard.withValues(alpha: .72),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: d.hasApp ? kOk.withValues(alpha: .6) : kGlassBorder),
                  ),
                  child: Row(children: [
                    Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(color: kBg.withValues(alpha: .6), borderRadius: BorderRadius.circular(14)),
                      child: d.hasApp
                          ? Icon(_icon(d.kind), color: kOk, size: 28)
                          : GradientIcon(_icon(d.kind), size: 28),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(d.shortHost ?? d.kind,
                            maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
                        Text('${d.ip}${d.shortHost != null ? ' · ${d.kind}' : ''}',
                            style: TextStyle(color: kMuted, fontSize: 13)),
                      ]),
                    ),
                    if (d.hasApp)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(color: kOk.withValues(alpha: .18), borderRadius: BorderRadius.circular(12)),
                        child: Text('Tiene WiFiDrop', style: TextStyle(color: kOk, fontWeight: FontWeight.w600, fontSize: 12)),
                      )
                    else if (_invitable(d.kind))
                      GradientButton(icon: Icons.person_add_alt_1_rounded, size: 48, iconSize: 24, onTap: _invite,
                          radius: BorderRadius.circular(14)),
                  ]),
                ),
              ),
          ]),
        ),
      ),
    );
  }
}
