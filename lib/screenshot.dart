import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:hotkey_manager/hotkey_manager.dart';
import 'package:path_provider/path_provider.dart';
import 'package:window_manager/window_manager.dart';

/// Captura de pantalla en Windows (PowerShell + .NET, sin dependencias extra).
/// Captura el monitor donde está el puntero, en resolución real (DPI).
class ScreenCapture {
  static const shortcutLabel = 'Ctrl + Alt + S';

  static Future<String?> capture({bool hideWindow = false}) async {
    if (!Platform.isWindows) return null;
    final dir = Directory('${(await getTemporaryDirectory()).path}\\wifidrop_capturas');
    await dir.create(recursive: true);
    final now = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    final name = 'Captura ${now.year}-${two(now.month)}-${two(now.day)} ${two(now.hour)}.${two(now.minute)}.${two(now.second)}.png';
    final path = '${dir.path}\\$name';
    final script = '''
Add-Type @"
using System; using System.Runtime.InteropServices;
public class Dpi { [DllImport("user32.dll")] public static extern bool SetProcessDPIAware(); }
"@
[Dpi]::SetProcessDPIAware() | Out-Null
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
\$s = [System.Windows.Forms.Screen]::FromPoint([System.Windows.Forms.Cursor]::Position).Bounds
\$bmp = New-Object System.Drawing.Bitmap \$s.Width, \$s.Height
\$g = [System.Drawing.Graphics]::FromImage(\$bmp)
\$g.CopyFromScreen(\$s.Left, \$s.Top, 0, 0, \$bmp.Size)
\$bmp.Save('${path.replaceAll("'", "''")}', [System.Drawing.Imaging.ImageFormat]::Png)
\$g.Dispose(); \$bmp.Dispose()
''';
    // -EncodedCommand evita problemas con comillas y espacios en la ruta
    final encoded = base64Encode(script.codeUnits.expand((c) => [c & 0xff, c >> 8]).toList());
    var wasVisible = false;
    try {
      if (hideWindow) {
        wasVisible = await windowManager.isVisible() && !await windowManager.isMinimized();
        if (wasVisible) {
          await windowManager.minimize();
          await Future<void>.delayed(const Duration(milliseconds: 450)); // esperar la animación
        }
      }
      final r = await Process.run(
        'powershell',
        ['-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-EncodedCommand', encoded],
      );
      if (r.exitCode != 0 || !await File(path).exists()) return null;
      return path;
    } catch (_) {
      return null;
    } finally {
      if (hideWindow && wasVisible) {
        await windowManager.restore();
      }
    }
  }

  static HotKey? _hotKey;

  /// Registra el atajo global (funciona aunque WiFiDrop esté en segundo plano).
  static Future<void> setHotkey(bool enabled, Future<void> Function() onPressed) async {
    if (!Platform.isWindows) return;
    try {
      if (_hotKey != null) {
        await hotKeyManager.unregister(_hotKey!);
        _hotKey = null;
      }
      if (!enabled) return;
      final hk = HotKey(
        key: PhysicalKeyboardKey.keyS,
        modifiers: [HotKeyModifier.control, HotKeyModifier.alt],
        scope: HotKeyScope.system,
      );
      await hotKeyManager.register(hk, keyDownHandler: (_) => onPressed());
      _hotKey = hk;
    } catch (_) {}
  }
}
