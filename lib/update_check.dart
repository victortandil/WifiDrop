import 'package:tray_manager/tray_manager.dart';
import 'live_room.dart';
import 'error_log.dart';
import 'calls.dart';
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
      if (compareVersions(latest, appVersion) > 0) {
        state.setLatest(latest, '${j['html_url']}');
        // «Actualizarse sola» (Windows): si nadie la está usando para algo que se cortaría, se instala ahora
        if (Platform.isWindows && state.autoUpdate && _idle() && latest != _tried) {
          _tried = latest; // una sola vez por versión (si falla, no insiste en cada revisión)
          Trace.add('actualización', 'hay $latest: me actualizo sola');
          unawaited(install().then((e) {
            if (e != null) Trace.add('actualización', 'no se pudo: $e');
          }));
        }
      }
    } catch (_) {
      // sin internet o GitHub no responde: no pasa nada
    } finally {
      http.close(force: true);
    }
  }

  static String _tried = '';

  /// Nada en curso que una actualización cortaría (llamada o juego en vivo).
  static bool _idle() => Calls.current == null && LiveRoom.active.value == null;

  /// Si la carpeta de la app se puede escribir sin permisos de administrador (entonces la
  /// actualización no necesita que nadie acepte el cartel de Windows).
  static bool get windowsNoAdmin {
    try {
      final dir = File(Platform.resolvedExecutable).parent.path;
      final t = File('$dir\\.prueba_escritura');
      t.writeAsStringSync('x');
      t.deleteSync();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Lanza un guion de PowerShell que sigue vivo cuando esta app se cierra.
  /// (Se abre con «start» para que tenga su propia consola: lanzado suelto, PowerShell no arrancaba y
  /// por eso la app no volvía a abrirse después de actualizar.)
  static Future<bool> _helper(String script) async {
    try {
      final dir = Directory('${Directory.systemTemp.path}\\wifidrop_update');
      await dir.create(recursive: true);
      final f = File('${dir.path}\\ayudante.ps1');
      await f.writeAsString(script);
      final r = await Process.run('cmd', ['/c', 'start', '', '/min', 'powershell', '-NoProfile', '-NonInteractive', '-WindowStyle', 'Hidden', '-ExecutionPolicy', 'Bypass', '-File', f.path]);
      return r.exitCode == 0;
    } catch (e) {
      Trace.add('actualización', 'no se pudo lanzar el ayudante: $e');
      return false;
    }
  }

  static String _ps(String s) => "'${s.replaceAll("'", "''")}'";

  /// Si en este equipo se puede instalar sola (si no, se abre la página de descarga).
  static bool get canInstall => Platform.isWindows || Platform.isAndroid;

  /// Descarga e instala. Devuelve null si arrancó la instalación, o el error.
  static Future<String?> install() async {
    if (progress.value != null) return 'Ya se está descargando';
    String file;
    final swap = Platform.isWindows && windowsNoAdmin; // sin instalador: se reemplazan los archivos
    if (Platform.isWindows) {
      file = swap ? 'WiFiDrop-windows.zip' : 'WiFiDrop-instalador.exe';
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
      final exe = Platform.resolvedExecutable, appDir = File(exe).parent.path;
      final log = '${Directory.systemTemp.path}\\wifidrop_update.log';
      if (swap) {
        // Sin instalador y sin cartel de permisos: un ayudante espera a que esta copia se cierre,
        // descomprime la versión nueva encima y vuelve a abrir WiFiDrop.
        final ok = await _helper('''
\$log = ${_ps(log)}
"inicio \$(Get-Date -Format s)" | Out-File \$log
try {
  \$n = 0; while ((Get-Process -Id $pid -ErrorAction SilentlyContinue) -and \$n -lt 40) { Start-Sleep -Milliseconds 500; \$n++ }
  Get-Process wifidrop -ErrorAction SilentlyContinue | Where-Object { \$_.Path -eq ${_ps(exe)} } | Stop-Process -Force -ErrorAction SilentlyContinue
  Start-Sleep 1
  \$new = Join-Path \$env:TEMP 'wifidrop_update\\nuevo'
  Remove-Item \$new -Recurse -Force -ErrorAction SilentlyContinue
  # (sin Expand-Archive: en algunas PC carga un módulo incompatible y falla)
  try {
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    [System.IO.Compression.ZipFile]::ExtractToDirectory(${_ps(out.path)}, \$new)
  } catch {
    "descompresión con .NET falló (\$_): pruebo con tar" | Add-Content \$log
    New-Item -ItemType Directory -Force \$new | Out-Null
    & "\$env:WINDIR\\System32\\tar.exe" -xf ${_ps(out.path)} -C \$new
  }
  if (-not (Test-Path (Join-Path \$new 'wifidrop.exe'))) { throw 'el paquete no trae wifidrop.exe' }
  Copy-Item (Join-Path \$new '*') ${_ps(appDir)} -Recurse -Force
  "archivos reemplazados" | Add-Content \$log
  Remove-Item \$new -Recurse -Force -ErrorAction SilentlyContinue
} catch { "ERROR \$_" | Add-Content \$log }
"1" | Out-File (Join-Path \$env:TEMP 'wifidrop_update\\recien_actualizado.txt')
Start-Process -FilePath ${_ps(exe)} -WorkingDirectory ${_ps(appDir)}
"reabierto \$(Get-Date -Format s)" | Add-Content \$log
''');
        if (!ok) return 'No se pudo iniciar la actualización';
      } else {
        // Instalador (pide permiso de administrador la primera vez; después la carpeta queda habilitada
        // y las siguientes actualizaciones ya no lo necesitan).
        final ok = await openWindows(out.path, ['/SILENT', '/SUPPRESSMSGBOXES', '/NORESTART', '/CLOSEAPPLICATIONS']);
        if (!ok) return 'No se pudo abrir el instalador';
        // el ayudante espera a que el instalador aparezca y termine, y vuelve a abrir WiFiDrop
        await _helper('''
\$log = ${_ps(log)}
"inicio (instalador) \$(Get-Date -Format s)" | Out-File \$log
\$i = 'WiFiDrop-instalador*'
\$n = 0; while (-not (Get-Process \$i -ErrorAction SilentlyContinue) -and \$n -lt 180) { Start-Sleep 1; \$n++ }
"instalador visto: \$([bool](Get-Process \$i -ErrorAction SilentlyContinue))" | Add-Content \$log
\$n = 0; while ((Get-Process \$i -ErrorAction SilentlyContinue) -and \$n -lt 900) { Start-Sleep 1; \$n++ }
Start-Sleep 2
if (-not (Get-Process wifidrop -ErrorAction SilentlyContinue)) {
  "1" | Out-File (Join-Path \$env:TEMP 'wifidrop_update\\recien_actualizado.txt')
  Start-Process -FilePath ${_ps(exe)} -WorkingDirectory ${_ps(appDir)}
  "reabierto \$(Get-Date -Format s)" | Add-Content \$log
} else { "ya estaba abierto" | Add-Content \$log }
''');
      }
      Trace.add('actualización', swap ? 'bajada: reemplazo los archivos y me reabro' : 'bajada: abro el instalador');
      Future<void>.delayed(const Duration(seconds: 2), () async {
        // sacar el ícono de al lado del reloj antes de cerrar (si no, queda «colgado» hasta pasarle el mouse)
        try {
          await trayManager.destroy();
        } catch (_) {}
        exit(0);
      });
      return null;
    }
    final r = await Invite.installApk(out.path);
    if (r == 'permission') return 'Android pide permitir "Instalar apps desconocidas" para WiFiDrop. Activalo y tocá de nuevo.';
    return r == 'ok' ? null : 'No se pudo abrir el instalador ($r)';
  }
}
