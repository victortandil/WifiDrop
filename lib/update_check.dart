import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'net_util.dart';
import 'state.dart';
import 'sys_open.dart';
import 'version.dart';

/// Busca versiones nuevas en GitHub y las instala con un toque.
class UpdateCheck {
  static const _api = 'https://api.github.com/repos/victortandil/WifiDrop/releases/tags/ultima';
  static Timer? _timer;

  /// archivo → (dirección de descarga, tamaño)
  static final Map<String, (String, int)> _assets = {};

  /// Progreso de la descarga (null = no se está descargando).
  static final progress = ValueNotifier<double?>(null);

  /// Revisa ahora y después cada 6 horas.
  static void start(AppState state) {
    Future<void>.delayed(const Duration(seconds: 3), () => run(state));
    _timer ??= Timer.periodic(const Duration(hours: 6), (_) => run(state));
  }

  static Future<void> run(AppState state) async {
    final http = HttpClient()..connectionTimeout = const Duration(seconds: 6);
    try {
      final req = await http.getUrl(Uri.parse(_api));
      req.headers
        ..set('User-Agent', 'WiFiDrop/$appVersion')
        ..set('Accept', 'application/vnd.github+json');
      final res = await req.close().timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) return;
      final j = jsonDecode(await utf8.decoder.bind(res).join()) as Map<String, dynamic>;
      for (final a in (j['assets'] as List? ?? const [])) {
        final m = a as Map;
        _assets['${m['name']}'] = ('${m['browser_download_url']}', (m['size'] as num?)?.toInt() ?? 0);
      }
      final m = RegExp(r'(\d+\.\d+\.\d+)').firstMatch('${j['name']}');
      if (m == null) return;
      final latest = m.group(1)!;
      if (compareVersions(latest, appVersion) > 0) state.setLatest(latest, '${j['html_url']}');
    } catch (_) {
      // sin internet o GitHub no responde: no pasa nada
    } finally {
      http.close(force: true);
    }
  }

  /// Si en este equipo se puede instalar sola (si no, se abre la página de descarga).
  static bool get canInstall => Platform.isWindows || Platform.isAndroid;

  /// Descarga e instala. Devuelve null si arrancó la instalación, o el error.
  static Future<String?> install() async {
    if (progress.value != null) return 'Ya se está descargando';
    String file;
    if (Platform.isWindows) {
      file = 'WiFiDrop-instalador.exe';
    } else if (Platform.isAndroid) {
      var abi = '';
      try {
        abi = await const MethodChannel('wifidrop/net').invokeMethod<String>('abi') ?? '';
      } catch (_) {}
      file = abi.contains('arm64') || abi.contains('x86_64') ? 'WiFiDrop-android.apk' : 'WiFiDrop-android-32bits.apk';
    } else {
      return 'En este sistema no se puede instalar sola';
    }
    final asset = _assets[file];
    if (asset == null) return 'No se encontró el archivo de la versión nueva. Probá de nuevo en un rato.';
    final (url, size) = asset;
    final dir = Platform.isAndroid
        ? Directory('${(await getTemporaryDirectory()).path}/apk')
        : Directory('${Directory.systemTemp.path}\\wifidrop_update');
    await dir.create(recursive: true);
    final out = File('${dir.path}${Platform.pathSeparator}$file');
    final http = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    progress.value = 0;
    try {
      final req = await http.getUrl(Uri.parse(url));
      req.headers.set('User-Agent', 'WiFiDrop/$appVersion');
      final res = await req.close();
      if (res.statusCode != 200) return 'GitHub respondió ${res.statusCode}';
      final total = res.contentLength > 0 ? res.contentLength : size;
      final sink = out.openWrite();
      var got = 0;
      await for (final c in res.timeout(const Duration(seconds: 30))) {
        sink.add(c);
        got += c.length;
        if (total > 0) progress.value = got / total;
      }
      await sink.close();
      if (size > 0 && got != size) return 'La descarga quedó incompleta. Probá de nuevo.';
    } catch (e) {
      return 'No se pudo descargar (¿hay internet?)';
    } finally {
      http.close(force: true);
      progress.value = null;
    }
    if (Platform.isWindows) {
      // Instalación sin preguntas; el instalador cierra esta copia y vuelve a abrir WiFiDrop al terminar
      final ok = await openWindows(out.path, ['/SILENT', '/SUPPRESSMSGBOXES', '/NORESTART', '/CLOSEAPPLICATIONS']);
      if (!ok) return 'No se pudo abrir el instalador';
      // Esta misma copia deja un ayudante que espera a que termine el instalador y vuelve a abrir WiFiDrop
      // (antes lo abría el instalador, y en algunas PC fallaba con un cartel de error).
      try {
        final exe = Platform.resolvedExecutable.replaceAll("'", "''");
        // 1) esperar a que el instalador aparezca (puede tardar: Windows pide permiso antes de abrirlo);
        // 2) esperar a que termine; 3) abrir WiFiDrop si no quedó abierto.
        // (Antes se esperaban 4 segundos fijos: si el permiso tardaba más, se reabría la versión vieja,
        // el instalador la cerraba y después nadie volvía a abrir la nueva.)
        const ps = "\$i='WiFiDrop-instalador*'; \$n=0; while (-not (Get-Process \$i -ErrorAction SilentlyContinue) -and \$n -lt 180) { Start-Sleep 1; \$n++ }; "
            "\$n=0; while ((Get-Process \$i -ErrorAction SilentlyContinue) -and \$n -lt 900) { Start-Sleep 1; \$n++ }; "
            "Start-Sleep 2; if (-not (Get-Process 'wifidrop' -ErrorAction SilentlyContinue)) { ";
        await Process.start('powershell', ['-NoProfile', '-NonInteractive', '-WindowStyle', 'Hidden', '-Command', "${ps}Start-Process '$exe' }"],
            mode: ProcessStartMode.detached);
      } catch (_) {}
      Future<void>.delayed(const Duration(seconds: 2), () => exit(0));
      return null;
    }
    final r = await Invite.installApk(out.path);
    if (r == 'permission') return 'Android pide permitir "Instalar apps desconocidas" para WiFiDrop. Activalo y tocá de nuevo.';
    return r == 'ok' ? null : 'No se pudo abrir el instalador ($r)';
  }
}
