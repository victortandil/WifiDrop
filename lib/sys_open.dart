import 'dart:io';

/// Abre algo de Windows como si se hiciera doble clic (pasa por el Shell: respeta permisos,
/// pide confirmación de administrador si hace falta y acepta direcciones ms-settings:).
/// Devuelve false si no se pudo.
Future<bool> openWindows(String target, [List<String> args = const []]) async {
  if (!Platform.isWindows) return false;
  try {
    final r = await Process.run('powershell', [
      '-NoProfile',
      '-NonInteractive',
      '-Command',
      'Start-Process -FilePath ${_q(target)}${args.isEmpty ? '' : ' -ArgumentList ${args.map(_q).join(',')}'}',
    ]);
    return r.exitCode == 0;
  } catch (_) {
    return false;
  }
}

String _q(String s) => "'${s.replaceAll("'", "''")}'";

/// Lista de programas que arrancan con Windows, donde se pueden activar o desactivar.
Future<bool> openStartupApps() async =>
    await openWindows('ms-settings:startupapps') || await openWindows('taskmgr', ['/0', '/startup']);
