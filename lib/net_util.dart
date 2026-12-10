import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import 'state.dart';

/// Página de descarga de WiFiDrop (repositorio público).
const releaseUrl = 'https://github.com/victortandil/WifiDrop/releases/tag/ultima';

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
      final b = int.tryParse(p[1]) ?? 0;
      if (p[0] == '172' && b >= 16 && b <= 31) return 2;
      return 3;
    }

    all.sort((a, b) => score(a).compareTo(score(b)));
    return all.firstOrNull;
  } catch (_) {
    return null;
  }
}

// ====================== Invitar ======================

class Invite {
  static const _ch = MethodChannel('wifidrop/net');

  static Future<String> message() async {
    final ip = await bestLocalIp();
    return 'Te invito a WiFiDrop 📲 para pasarnos archivos, fotos y mensajes por el WiFi, '
        'rápido y sin cables ni internet.\n\n'
        'Descargala acá: $releaseUrl\n'
        '• Android: WiFiDrop-android.apk\n'
        '• Windows: WiFiDrop-instalador.exe'
        '${ip == null ? '' : '\n\nSi estás en mi misma red, también podés usarla sin instalar nada desde el navegador: http://$ip:${AppState.httpPort}'}';
  }

  /// Android: menú Compartir (WhatsApp, mail…). Windows: copia el mensaje.
  /// Devuelve 'shared', 'copied' o 'error'.
  static Future<String> shareMessage() async {
    final text = await message();
    try {
      if (Platform.isAndroid) {
        await _ch.invokeMethod('shareText', {'text': text});
        return 'shared';
      }
      await Clipboard.setData(ClipboardData(text: text));
      return 'copied';
    } catch (_) {
      return 'error';
    }
  }

  /// Android: envía el instalador de esta app por Quick Share, Bluetooth, WhatsApp…
  static Future<bool> shareApk() async {
    if (!Platform.isAndroid) return false;
    try {
      return await _ch.invokeMethod<bool>('shareApk') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Android: compartir un archivo con otras apps (WhatsApp, mail, Drive…).
  static Future<bool> shareFile(String path) async {
    if (!Platform.isAndroid) return false;
    try {
      return await _ch.invokeMethod<bool>('shareFile', {'path': path}) ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Android: abrir un APK con el instalador del sistema.
  /// Devuelve 'ok', 'permission' (hay que permitir "Instalar apps desconocidas") o 'error: …'.
  static Future<String> installApk(String path) async {
    try {
      return await _ch.invokeMethod<String>('installApk', {'path': path}) ?? 'error';
    } catch (e) {
      return 'error: $e';
    }
  }

  /// Abre una carpeta en el administrador de archivos (Explorador en Windows).
  static Future<bool> openFolder(String path) async {
    try {
      if (Platform.isWindows) {
        await Process.run('explorer', [path]);
        return true;
      }
      if (Platform.isAndroid) return await _ch.invokeMethod<bool>('openFolder', {'path': path}) ?? false;
    } catch (_) {}
    return false;
  }

  /// Android: pide permiso para leer fotos, videos y audios (para compartir carpetas).
  static Future<void> requestMediaPermission() async {
    if (!Platform.isAndroid) return;
    try {
      await _ch.invokeMethod('requestMediaPermission');
    } catch (_) {}
  }

  /// Android: ruta del instalador de esta app (para servirlo a navegadores de la red).
  static Future<String?> apkPath() async {
    if (!Platform.isAndroid) return null;
    try {
      return await _ch.invokeMethod<String>('apkPath');
    } catch (_) {
      return null;
    }
  }
}

// ====================== Escaneo de la red ======================

class NetDevice {
  final String ip;
  final String? host;
  final String kind;
  final bool hasApp;
  NetDevice(this.ip, this.host, this.kind, this.hasApp);

  /// Nombre de red si lo hay (sin el dominio local).
  String? get shortHost {
    final h = host;
    if (h == null || h == ip) return null;
    return h.split('.').first;
  }
}

/// Recorre la red local (/24) buscando equipos que respondan.
/// Es una búsqueda "a mejor esfuerzo": muchos celulares no responden por privacidad.
Future<List<NetDevice>> scanNetwork({
  required Set<String> appIps,
  void Function(int done, int total)? onProgress,
  bool Function()? cancelled,
}) async {
  final me = await bestLocalIp();
  if (me == null) return [];
  final base = me.substring(0, me.lastIndexOf('.'));
  final hosts = [for (var i = 1; i <= 254; i++) '$base.$i']..remove(me);
  const ports = [80, 443, 445, 139, 62078, 8009, 7000, 9100, 22, AppState.httpPort];
  const refused = {111, 10061, 61}; // "conexión rechazada" = el equipo existe (Linux/Android, Windows, macOS)
  final found = <NetDevice>[];
  var done = 0;

  Future<void> probe(String h) async {
    final open = <int>{};
    var alive = false;
    await Future.wait(ports.map((port) async {
      try {
        final s = await Socket.connect(h, port, timeout: const Duration(milliseconds: 700));
        open.add(port);
        alive = true;
        s.destroy();
      } on SocketException catch (e) {
        if (refused.contains(e.osError?.errorCode)) alive = true;
      } catch (_) {}
    }));
    if (alive) {
      String? name;
      try {
        name = (await InternetAddress(h).reverse().timeout(const Duration(milliseconds: 1500))).host;
      } catch (_) {}
      final hasApp = appIps.contains(h) || open.contains(AppState.httpPort);
      found.add(NetDevice(h, name, _guessKind(h, open, name, hasApp), hasApp));
    }
    onProgress?.call(++done, hosts.length);
  }

  for (var i = 0; i < hosts.length; i += 32) {
    if (cancelled?.call() ?? false) break;
    await Future.wait(hosts.skip(i).take(32).map(probe));
  }
  int last(String ip) => int.tryParse(ip.split('.').last) ?? 0;
  found.sort((a, b) => last(a.ip).compareTo(last(b.ip)));
  return found;
}

String _guessKind(String ip, Set<int> open, String? host, bool hasApp) {
  final h = (host ?? '').toLowerCase();
  if (hasApp) return 'WiFiDrop';
  if (h.contains('iphone') || h.contains('ipad') || open.contains(62078)) return 'iPhone / iPad';
  if (h.contains('android') || h.contains('galaxy') || h.contains('xiaomi') || h.contains('redmi') || h.contains('moto')) {
    return 'Celular Android';
  }
  if (open.contains(445) || open.contains(139) || h.startsWith('desktop-') || h.startsWith('laptop-')) return 'Computadora';
  if (open.contains(7000) || h.contains('macbook') || h.contains('imac')) return 'Apple (Mac / AirPlay)';
  if (open.contains(8009) || h.contains('tv') || h.contains('chromecast')) return 'TV / Chromecast';
  if (open.contains(9100) || h.contains('printer') || h.contains('epson') || h.contains('hp')) return 'Impresora';
  if (ip.endsWith('.1') || ip.endsWith('.254')) return 'Router';
  if (open.contains(22)) return 'Computadora / servidor';
  return 'Dispositivo';
}
