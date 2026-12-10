import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'main.dart';
import 'state.dart';
import 'widgets.dart';

/// IP local más probable de la red WiFi (prioriza 192.168.x, luego 10.x y 172.16-31.x).
Future<String?> bestLocalIp() async {
  try {
    final all = <String>[];
    for (final i in await NetworkInterface.list(type: InternetAddressType.IPv4)) {
      for (final a in i.addresses) {
        if (!a.isLoopback) all.add(a.address);
      }
    }
    int score(String ip) {
      if (ip.startsWith('192.168.')) return 0;
      if (ip.startsWith('10.')) return 1;
      final p = ip.split('.');
      if (p[0] == '172' && (int.tryParse(p[1]) ?? 0) >= 16 && (int.tryParse(p[1]) ?? 0) <= 31) return 2;
      return 3;
    }

    all.sort((a, b) => score(a).compareTo(score(b)));
    return all.firstOrNull;
  } catch (_) {
    return null;
  }
}

class ConnectPage extends StatefulWidget {
  const ConnectPage({super.key});
  @override
  State<ConnectPage> createState() => _ConnectPageState();
}

class _ConnectPageState extends State<ConnectPage> {
  String? _ip;
  final _ctrl = TextEditingController();
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    bestLocalIp().then((ip) {
      if (mounted) setState(() => _ip = ip);
    });
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  String get _url => 'http://$_ip:${AppState.httpPort}';

  void _toast(String text, {bool error = false}) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      behavior: SnackBarBehavior.floating,
      content: Row(children: [
        Icon(error ? Icons.error_outline_rounded : Icons.check_circle_rounded, color: error ? kDanger : kOk),
        const SizedBox(width: 12),
        Expanded(child: Text(text, style: TextStyle(color: kText))),
      ]),
    ));
  }

  Future<void> _connect() async {
    var host = _ctrl.text.trim().replaceAll(RegExp(r'^https?://'), '').replaceAll(RegExp(r'/.*$'), '');
    if (host.isEmpty) return;
    setState(() => _busy = true);
    final ok = await client.connectHost(host);
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) {
      await appState.addManualHost(host);
      _ctrl.clear();
      _toast('Conectado con $host');
    } else {
      _toast('No se encontró WiFiDrop en $host', error: true);
    }
  }

  Widget _card(IconData icon, String title, List<Widget> children) => Container(
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: kCard.withValues(alpha: .72),
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: kGlassBorder),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            GradientIcon(icon, size: 26),
            const SizedBox(width: 10),
            Expanded(child: Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16))),
          ]),
          const SizedBox(height: 14),
          ...children,
        ]),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(title: const GradientIcon(Icons.qr_code_2_rounded, size: 30), centerTitle: true),
      body: ListenableBuilder(
        listenable: appState,
        builder: (context, _) => Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: ListView(padding: const EdgeInsets.all(16), children: [
              _card(Icons.language_rounded, 'Desde cualquier navegador (iPhone, otra PC…)', [
                if (_ip == null)
                  const Center(child: Padding(padding: EdgeInsets.all(30), child: CircularProgressIndicator()))
                else ...[
                  Center(
                    child: Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
                      child: QrImageView(data: _url, size: 220, backgroundColor: Colors.white),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Center(
                    child: Material(
                      color: kCard2.withValues(alpha: .7),
                      borderRadius: BorderRadius.circular(14),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () {
                          Clipboard.setData(ClipboardData(text: _url));
                          _toast('Dirección copiada');
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            Text(_url, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
                            const SizedBox(width: 10),
                            Icon(Icons.copy_rounded, size: 20, color: kMuted),
                          ]),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(children: [
                    Icon(Icons.photo_camera_rounded, size: 18, color: kMuted),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text('Escaneá con la cámara: se abre una página para enviar y recibir sin instalar nada.',
                          style: TextStyle(color: kMuted, fontSize: 13)),
                    ),
                  ]),
                ],
              ]),
              _card(Icons.lan_rounded, 'Conectar por IP', [
                Text('Si los dispositivos no se encuentran solos, escribí la IP que muestra el otro en esta misma pantalla.',
                    style: TextStyle(color: kMuted, fontSize: 13)),
                const SizedBox(height: 12),
                Row(children: [
                  Expanded(
                    child: TextField(
                      controller: _ctrl,
                      keyboardType: TextInputType.url,
                      onSubmitted: (_) => _connect(),
                      style: const TextStyle(fontSize: 17),
                      decoration: InputDecoration(
                        hintText: '192.168.0.15',
                        filled: true,
                        fillColor: kBg.withValues(alpha: .6),
                        prefixIcon: const Icon(Icons.router_rounded),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  _busy
                      ? const SizedBox(width: 56, height: 56, child: Padding(padding: EdgeInsets.all(14), child: CircularProgressIndicator()))
                      : GradientButton(icon: Icons.link_rounded, onTap: _connect, radius: BorderRadius.circular(16)),
                ]),
                if (appState.manualHosts.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  for (final h in appState.manualHosts)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        Icons.circle,
                        size: 14,
                        color: appState.peers.values.any((p) => p.ip == h.split(':').first) ? kOk : kMuted,
                      ),
                      title: Text(h),
                      trailing: IconButton(
                        icon: Icon(Icons.delete_outline_rounded, color: kDanger),
                        onPressed: () => appState.removeManualHost(h),
                      ),
                    ),
                ],
              ]),
            ]),
          ),
        ),
      ),
    );
  }
}
