import 'dart:convert';
import 'error_log.dart';
import 'package:open_filex/open_filex.dart';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'android_bg.dart';
import 'main.dart';
import 'net_util.dart';
import 'security.dart';
import 'state.dart';
import 'version.dart';
import 'widgets.dart';

enum _Lv { ok, warn, bad, wait }

class _Check {
  final String title;
  _Lv level = _Lv.wait;
  String detail = 'Revisando…';
  String? fixLabel;
  Future<void> Function()? fix;
  _Check(this.title);
}

/// Revisa red, recepción, cifrado, descubrimiento, firewall y cada equipo, y explica qué hacer.
class DiagnosticsPage extends StatefulWidget {
  const DiagnosticsPage({super.key});
  @override
  State<DiagnosticsPage> createState() => _DiagnosticsPageState();
}

class _DiagnosticsPageState extends State<DiagnosticsPage> {
  final List<_Check> _checks = [];
  final Map<String, String> _peerInfo = {}; // id → resultado
  final Map<String, double?> _speed = {};
  final Set<String> _testing = {};
  bool _running = false;

  @override
  void initState() {
    super.initState();
    _run();
  }

  _Check _add(String t) {
    final c = _Check(t);
    _checks.add(c);
    return c;
  }

  void _set(_Check c, _Lv l, String d, {String? fixLabel, Future<void> Function()? fix}) {
    if (!mounted) return;
    setState(() {
      c.level = l;
      c.detail = d;
      c.fixLabel = fixLabel;
      c.fix = fix;
    });
  }

  Future<void> _run() async {
    if (_running) return;
    setState(() {
      _running = true;
      _checks.clear();
      _peerInfo.clear();
    });

    // 1) Red
    final net = _add('Red WiFi');
    final ip = await bestLocalIp();
    ip == null
        ? _set(net, _Lv.bad, 'No hay conexión a una red. Conectate a la WiFi (las dos puntas a la misma).')
        : _set(net, _Lv.ok, 'Conectado. Tu dirección es $ip');

    // 2) Recepción (servidor propio, desde afuera)
    final srv = _add('Recibir archivos');
    final local = await _get('http://127.0.0.1:${AppState.httpPort}/api/ping');
    final lan = ip == null ? false : await _get('http://$ip:${AppState.httpPort}/api/ping');
    if (!local) {
      _set(srv, _Lv.bad, 'El receptor no está funcionando. Cerrá WiFiDrop del todo y abrilo de nuevo.');
    } else if (!lan) {
      _set(srv, _Lv.warn,
          'Funciona, pero no responde por la red. ${Platform.isWindows ? 'Probablemente el firewall de Windows lo bloquea: reinstalá WiFiDrop con el instalador (agrega el permiso).' : 'Revisá que no haya una VPN activa.'}');
    } else {
      _set(srv, _Lv.ok, 'Responde en el puerto ${AppState.httpPort}');
    }

    // 3) Cifrado
    final tls = _add('Cifrado');
    if (server.tlsReady) {
      _set(tls, _Lv.ok, 'Activo (huella ${Security.fingerprint.length > 8 ? Security.fingerprint.substring(0, 8) : Security.fingerprint})');
    } else {
      _set(tls, _Lv.warn, 'No disponible${Security.lastError != null ? ': ${Security.lastError}' : ''}. Se puede usar igual, sin cifrar.');
    }

    // 4) Descubrimiento
    final disc = _add('Encontrar equipos');
    final n = appState.peerList.where((p) => !p.web).length;
    if (!discovery.running) {
      _set(disc, _Lv.bad, 'No se pudo abrir el puerto de anuncios (53317). Otra app lo puede estar usando; reiniciá el equipo.');
    } else if (n == 0) {
      _set(disc, _Lv.warn,
          'No se ve ningún equipo. Revisá: 1) que estén en la misma WiFi (no la de invitados); '
          '2) que el router no tenga "aislamiento de clientes/AP isolation"; 3) que la otra app esté abierta. '
          'Si no aparecen, conectá con el botón QR / IP.');
    } else {
      _set(disc, _Lv.ok, '$n ${n == 1 ? 'equipo encontrado' : 'equipos encontrados'}');
    }

    // 5) Específico de cada sistema
    if (Platform.isWindows) {
      final fw = _add('Firewall de Windows');
      final r = await _ps('(Get-NetFirewallRule -DisplayName "WiFiDrop" -ErrorAction SilentlyContinue | '
          'Where-Object { \$_.Enabled -eq "True" }).Count; (Get-NetConnectionProfile | Select-Object -First 1).NetworkCategory');
      final lines = r.split(RegExp(r'\r?\n')).map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
      final rules = int.tryParse(lines.isNotEmpty ? lines.first : '') ?? 0;
      final profile = lines.length > 1 ? lines[1] : '';
      if (rules == 0) {
        _set(fw, _Lv.warn,
            'No encontré el permiso de WiFiDrop en el firewall. Si los demás no te ven, instalá con el instalador (WiFiDrop-instalador.exe).');
      } else {
        _set(fw, _Lv.ok, 'Permiso instalado${profile.isNotEmpty ? ' · red ${profile == 'Public' ? 'pública' : (profile == 'Private' ? 'privada' : profile)}' : ''}');
      }
    }
    if (Platform.isAndroid) {
      final bat = _add('Funcionar con la pantalla apagada');
      final ok = await AndroidBackground.isIgnoringBattery();
      ok
          ? _set(bat, _Lv.ok, 'Android no la frena para ahorrar batería')
          : _set(bat, _Lv.warn, 'Android puede pausarla con la pantalla apagada y dejar de recibir.',
              fixLabel: 'Permitir', fix: () async {
              await AndroidBackground.requestIgnoreBattery();
              await Future<void>.delayed(const Duration(seconds: 2));
              _run();
            });
      final bg = _add('Segundo plano');
      appState.backgroundMode
          ? _set(bg, _Lv.ok, 'Sigue recibiendo minimizada')
          : _set(bg, _Lv.warn, 'Está desactivado en Ajustes: al salir de la app deja de recibir.');
    }

    // 6) Cada equipo
    for (final p in appState.peerList) {
      if (p.web) continue;
      _peerInfo[p.id] = 'Probando…';
      if (mounted) setState(() {});
      final ms = await client.pingMs(p);
      final parts = <String>[];
      if (ms == null) {
        parts.add('❌ No responde (lo anuncia la red, pero no se puede conectar: firewall o red de invitados)');
      } else {
        parts.add('✅ Responde en $ms ms');
      }
      parts.add(p.secure ? '🔒 cifrado' : '🔓 sin cifrar');
      parts.add(appState.isTrusted(p.id)
          ? (appState.identityChanged(p) ? '⚠️ cambió su identidad: volvé a emparejar' : '🛡️ emparejado')
          : 'sin emparejar');
      if (p.version != appVersion) parts.add('versión ${p.versionLabel}${p.versionDiff < 0 ? ' (más vieja: conviene actualizar)' : ''}');
      _peerInfo[p.id] = parts.join(' · ');
      if (mounted) setState(() {});
    }
    if (mounted) setState(() => _running = false);
  }

  Future<bool> _get(String url) async {
    final c = HttpClient()..connectionTimeout = const Duration(seconds: 3);
    try {
      final req = await c.getUrl(Uri.parse(url));
      final res = await req.close().timeout(const Duration(seconds: 4));
      await res.drain<void>();
      return res.statusCode == 200;
    } catch (_) {
      return false;
    } finally {
      c.close(force: true);
    }
  }

  Future<String> _ps(String cmd) async {
    try {
      final r = await Process.run('powershell', ['-NoProfile', '-NonInteractive', '-Command', cmd],
          stdoutEncoding: utf8);
      return '${r.stdout}';
    } catch (_) {
      return '';
    }
  }

  Future<void> _speedTest(Peer p) async {
    setState(() => _testing.add(p.id));
    final v = await client.speedTest(p);
    if (!mounted) return;
    setState(() {
      _testing.remove(p.id);
      _speed[p.id] = v;
    });
  }

  Widget _icon(_Lv l) => switch (l) {
        _Lv.ok => Icon(Icons.check_circle_rounded, color: kOk, size: 30),
        _Lv.warn => const Icon(Icons.warning_amber_rounded, color: Color(0xFFF59E0B), size: 30),
        _Lv.bad => Icon(Icons.error_rounded, color: kDanger, size: 30),
        _Lv.wait => const SizedBox(width: 30, height: 30, child: Padding(padding: EdgeInsets.all(4), child: CircularProgressIndicator(strokeWidth: 3))),
      };

  /// El registro como archivo de texto: en el teléfono se comparte (WhatsApp, mail…); en la PC se guarda
  /// en la carpeta de recibidos y se abre.
  Future<void> _shareTrace() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final n = DateTime.now();
      String two(int v) => v.toString().padLeft(2, '0');
      final name = 'WiFiDrop-registro-${appState.me.name.replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_')}-${n.year}${two(n.month)}${two(n.day)}-${two(n.hour)}${two(n.minute)}.txt';
      final f = File('${appState.saveDir.path}${Platform.pathSeparator}$name');
      await f.writeAsString('WiFiDrop $appVersion · ${appState.me.name} · ${Platform.operatingSystem}\n\n${Trace.lines.join('\n')}\n');
      if (Platform.isAndroid && await Invite.shareFile(f.path)) return;
      messenger.showSnackBar(SnackBar(
        content: Text('Guardado en ${f.path}'),
        action: SnackBarAction(label: 'Abrir', onPressed: () => OpenFilex.open(f.path)),
      ));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('No se pudo guardar el registro: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Diagnóstico'), actions: [
        IconButton(tooltip: 'Revisar de nuevo', onPressed: _running ? null : _run, icon: const Icon(Icons.refresh_rounded)),
      ]),
      body: ListView(padding: const EdgeInsets.all(14), children: [
        // el registro de conexiones, llamadas y errores (para copiarlo y mandarlo)
        Card(
          child: ExpansionTile(
            leading: const Icon(Icons.receipt_long_rounded),
            title: Text('Registro (${Trace.lines.length} líneas)'),
            subtitle: const Text('Conexiones, llamadas y errores. Copialo y mandalo cuando algo no conecte'),
            children: [
              Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                TextButton.icon(
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: Trace.lines.join('\n')));
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Registro copiado: pegalo donde quieras mandarlo')));
                  },
                  icon: const Icon(Icons.copy_rounded),
                  label: const Text('Copiar todo'),
                ),
                TextButton.icon(
                  onPressed: _shareTrace,
                  icon: Icon(Platform.isAndroid ? Icons.share_rounded : Icons.save_alt_rounded),
                  label: Text(Platform.isAndroid ? 'Compartir archivo' : 'Guardar archivo'),
                ),
                TextButton.icon(
                  onPressed: () async {
                    await Trace.clear();
                    if (mounted) setState(() {});
                  },
                  icon: const Icon(Icons.delete_outline_rounded),
                  label: const Text('Borrar'),
                ),
              ]),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                child: SelectableText(Trace.lines.isEmpty ? 'Todavía no hay nada anotado.' : Trace.lines.reversed.take(60).join('\n'),
                    style: const TextStyle(fontSize: 11, fontFamily: 'monospace')),
              ),
            ],
          ),
        ),
        // errores escondidos que quedaron anotados (para mandárselos a quien arregla la app)
        if (ErrorLog.recent.isNotEmpty)
          Card(
            child: ExpansionTile(
              leading: const Icon(Icons.bug_report_rounded),
              title: Text('Errores recientes (${ErrorLog.recent.length})'),
              subtitle: const Text('Copialos y mandalos si algo anduvo mal'),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
                  child: SelectableText(ErrorLog.recent.reversed.take(8).join('\n\n'), style: const TextStyle(fontSize: 11.5, fontFamily: 'monospace')),
                ),
                Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                  TextButton.icon(
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: ErrorLog.recent.join('\n\n')));
                      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Copiados')));
                    },
                    icon: const Icon(Icons.copy_rounded),
                    label: const Text('Copiar'),
                  ),
                  TextButton.icon(
                    onPressed: () async {
                      await ErrorLog.clear();
                      if (mounted) setState(() {});
                    },
                    icon: const Icon(Icons.delete_outline_rounded),
                    label: const Text('Borrar'),
                  ),
                ]),
              ],
            ),
          ),
        for (final c in _checks)
          Card(
            color: kCard.withValues(alpha: .8),
            child: ListTile(
              leading: _icon(c.level),
              title: Text(c.title, style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text(c.detail, style: TextStyle(color: kMuted)),
              trailing: c.fix == null ? null : FilledButton(onPressed: c.fix, child: Text(c.fixLabel ?? 'Arreglar')),
            ),
          ),
        if (_peerInfo.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text('Equipos', style: TextStyle(color: kMuted, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          for (final p in appState.peerList)
            if (_peerInfo.containsKey(p.id))
              Card(
                color: kCard.withValues(alpha: .8),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(p.name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                    const SizedBox(height: 4),
                    Text(_peerInfo[p.id]!, style: TextStyle(color: kMuted)),
                    const SizedBox(height: 8),
                    Row(children: [
                      OutlinedButton.icon(
                        onPressed: _testing.contains(p.id) ? null : () => _speedTest(p),
                        icon: const Icon(Icons.speed_rounded),
                        label: Text(_testing.contains(p.id) ? 'Midiendo…' : 'Medir velocidad'),
                      ),
                      const SizedBox(width: 12),
                      if (_speed.containsKey(p.id))
                        Expanded(
                          child: Text(
                            _speed[p.id] == null
                                ? 'No se pudo medir'
                                : '${_speed[p.id]!.toStringAsFixed(0)} Mbit/s (~${(_speed[p.id]! / 8).toStringAsFixed(1)} MB/s)',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                    ]),
                  ]),
                ),
              ),
        ],
      ]),
    );
  }
}
