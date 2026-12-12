import 'dart:io';

import 'win_input.dart';

/// Energía de la PC (Windows): bloquear, apagar la pantalla, suspender, apagar,
/// reiniciar, cerrar sesión, apagado programado, volumen y música.
/// Lo pide otro equipo emparejado; esta PC tiene que permitirlo en Ajustes.
class Power {
  /// Acciones que se aceptan.
  static const actions = {
    'status', 'lock', 'screen_off', 'sleep', 'shutdown', 'restart', 'logoff', 'cancel', //
    'volup', 'voldown', 'mute', 'play', 'next', 'prev',
  };

  /// Hora del apagado programado (si hay uno pedido desde WiFiDrop).
  static DateTime? scheduledAt;
  static String scheduledKind = '';

  /// Segundos de aviso antes de apagar o reiniciar "ya" (para poder cancelar en la PC).
  static const graceSeconds = 30;

  /// Ejecuta [action]. Devuelve null si salió bien, o el motivo si no.
  /// [minutes]: para apagar más tarde (0 = con el aviso de 30 segundos).
  static Future<String?> run(String action, {int minutes = 0, String from = ''}) async {
    if (!Platform.isWindows) return 'Sólo se puede en una PC con Windows';
    if (!actions.contains(action)) return 'Acción desconocida';
    final who = from.isEmpty ? 'otro equipo' : from;
    switch (action) {
      case 'status':
        if (scheduledAt != null && scheduledAt!.isBefore(DateTime.now())) scheduledAt = null;
        return null;
      case 'lock':
        return _proc('rundll32.exe', ['user32.dll,LockWorkStation']);
      case 'screen_off':
        // mensaje de Windows para apagar el monitor (se prende al mover el mouse)
        return _ps(r"(Add-Type -MemberDefinition '[DllImport(""user32.dll"")] public static extern int PostMessage(int h, int m, int w, int l);' -Name P -Namespace W -PassThru)::PostMessage(0xffff, 0x0112, 0xF170, 2) | Out-Null");
      case 'sleep':
        return _ps(r"Add-Type -AssemblyName System.Windows.Forms; [System.Windows.Forms.Application]::SetSuspendState('Suspend', $false, $false) | Out-Null");
      case 'shutdown':
      case 'restart':
        final secs = minutes > 0 ? minutes * 60 : graceSeconds;
        final what = action == 'shutdown' ? 'apagar' : 'reiniciar';
        final when = minutes > 0 ? 'en $minutes minutos' : 'en $graceSeconds segundos';
        // si ya había uno programado, se reemplaza
        await Process.run('shutdown', ['/a']);
        final err = await _proc('shutdown', [action == 'shutdown' ? '/s' : '/r', '/t', '$secs', '/c', 'WiFiDrop: $who pidió $what la PC $when. Para cancelar: abrí WiFiDrop o escribí "shutdown /a".']);
        if (err == null) {
          scheduledAt = DateTime.now().add(Duration(seconds: secs));
          scheduledKind = action;
        }
        return err;
      case 'logoff':
        return _proc('shutdown', ['/l']);
      case 'cancel':
        final r = await Process.run('shutdown', ['/a']);
        final had = scheduledAt != null;
        scheduledAt = null;
        // 1116: no había nada programado
        if (r.exitCode == 1116 && !had) return 'No había ningún apagado programado';
        return null;
      default:
        // volumen y música: las teclas multimedia del teclado
        WinInput.key(action);
        return null;
    }
  }

  static Future<String?> _proc(String exe, List<String> args) async {
    try {
      final r = await Process.run(exe, args);
      return r.exitCode == 0 ? null : 'Windows no lo permitió (código ${r.exitCode})';
    } catch (e) {
      return 'No se pudo: $e';
    }
  }

  static Future<String?> _ps(String script) => _proc('powershell', ['-NoProfile', '-NonInteractive', '-WindowStyle', 'Hidden', '-Command', script]);

  static Map<String, dynamic> status() => {
        'at': scheduledAt?.toIso8601String(),
        'kind': scheduledKind,
      };
}
