import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import 'clip_history.dart';
import 'main.dart';
import 'notifier.dart';
import 'state.dart';

/// Funciones para usar los equipos emparejados como uno solo:
/// portapapeles automático, notificaciones del celular en la PC y hacer sonar el celular.
class PhoneLink {
  static const _ch = MethodChannel('wifidrop/net');

  // ---------------- Portapapeles automático ----------------
  static String? _lastLocal; // último texto copiado acá (ya enviado)
  static String? _lastRemote; // último texto que llegó de otro equipo (no reenviar)
  static Timer? _clipTimer;

  static List<Peer> _pairedOnline(String cap) => [
        for (final p in appState.peerList)
          if (!p.web && appState.isTrusted(p.id) && !appState.identityChanged(p) && p.has(cap)) p
      ];

  static void start() {
    _clipTimer ??= Timer.periodic(const Duration(milliseconds: 1200), (_) => _checkClipboard());
  }

  static bool _busy = false;
  static Future<void> _checkClipboard() async {
    if (_busy) return;
    // Android solo deja leer el portapapeles con la app en primer plano
    if (Platform.isAndroid && !Notifier.inForeground) return;
    _busy = true;
    try {
      final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
      if (text == null || text.isEmpty || text.length > 100000) return;
      if (_lastLocal == null) {
        _lastLocal = text; // al arrancar no se reenvía lo que ya estaba copiado
        return;
      }
      if (text == _lastLocal || text == _lastRemote) return;
      _lastLocal = text;
      ClipHistory.add(text); // se guarda siempre en el historial
      if (!appState.autoClip) return;
      for (final p in _pairedOnline('autoclip')) {
        client.sendClipboard(p, text, auto: true);
      }
    } catch (_) {
    } finally {
      _busy = false;
    }
  }

  static String? _fromName;

  /// Llegó el portapapeles de un equipo emparejado: dejarlo listo para pegar, sin avisos.
  static Future<void> applyRemoteClip(String text, {String? from}) async {
    _fromName = from;
    if (!appState.autoClip) return;
    ClipHistory.add(text, from: _fromName);
    _lastRemote = text;
    _lastLocal = text;
    try {
      await Clipboard.setData(ClipboardData(text: text));
    } catch (_) {}
  }

  // ---------------- Notificaciones del celular en la PC ----------------
  static Future<bool> notifAccessEnabled() async {
    if (!Platform.isAndroid) return false;
    try {
      return await _ch.invokeMethod<bool>('notifAccessEnabled') ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> openNotifAccess() async {
    try {
      await _ch.invokeMethod('openNotifAccess');
    } catch (_) {}
  }

  /// Una notificación del celular: reenviarla a las PC emparejadas (si está activado).
  static void onPhoneNotification(Map m) {
    final pkg = '${m['pkg']}';
    final app = '${m['app']}';
    appState.seeNotifApp(pkg, app);
    if (!appState.forwardNotifs || appState.mutedApps.contains(pkg)) return;
    for (final p in _pairedOnline('notif')) {
      if (p.type != DeviceType.desktop) continue; // solo a computadoras
      client.sendNotification(p, app, '${m['title']}', '${m['text']}');
    }
  }

  /// En la PC: mostrar la notificación que llegó del celular.
  static void showPhoneNotification(Peer from, String app, String title, String text) {
    Notifier.showAlways('📱 $app${title.isNotEmpty ? ' · $title' : ''}', text.isEmpty ? from.name : text);
  }

  // ---------------- Hacer sonar el celular ----------------
  static Future<void> ring(bool on) async {
    if (!Platform.isAndroid) return;
    try {
      await _ch.invokeMethod('ring', {'on': on});
    } catch (_) {}
  }
}
