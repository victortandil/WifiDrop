import 'dart:io';

/// Windows: abrir WiFiDrop solo al prender la PC (entrada «Run» del usuario; no necesita administrador).
class Autostart {
  static const _key = r'HKCU\Software\Microsoft\Windows\CurrentVersion\Run';
  static const _name = 'WiFiDrop';

  /// Con esto arranca cuando lo abre Windows al iniciar: queda junto al reloj, sin mostrar la ventana.
  static const bootArg = '--inicio';

  static Future<bool> enabled() async {
    if (!Platform.isWindows) return false;
    try {
      final r = await Process.run('reg', ['query', _key, '/v', _name]);
      return r.exitCode == 0;
    } catch (_) {
      return false;
    }
  }

  /// Devuelve true si quedó como se pidió.
  static Future<bool> set(bool on) async {
    if (!Platform.isWindows) return false;
    try {
      final r = on
          ? await Process.run('reg', ['add', _key, '/v', _name, '/t', 'REG_SZ', '/d', '"${Platform.resolvedExecutable}" $bootArg', '/f'])
          : await Process.run('reg', ['delete', _key, '/v', _name, '/f']);
      return r.exitCode == 0 || (!on && !(await enabled()));
    } catch (_) {
      return false;
    }
  }
}
