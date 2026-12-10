import 'dart:io';

import 'package:flutter/services.dart';
import 'package:local_notifier/local_notifier.dart';
import 'package:window_manager/window_manager.dart';

/// Notificaciones del sistema cuando la app no está en primer plano.
/// Android: notificaciones nativas (MainActivity.kt). Windows: local_notifier.
class Notifier {
  static const _ch = MethodChannel('wifidrop/net');
  static bool inForeground = true;
  static int _id = 1;

  static Future<void> init() async {
    try {
      if (Platform.isAndroid) {
        await _ch.invokeMethod('requestNotifPermission');
      } else if (Platform.isWindows) {
        await windowManager.ensureInitialized();
        await localNotifier.setup(appName: 'WiFiDrop', shortcutPolicy: ShortcutPolicy.requireCreate);
      }
    } catch (_) {}
  }

  /// Trae la ventana de WiFiDrop al frente (Windows).
  static Future<void> bringToFront() async {
    if (!Platform.isWindows) return;
    try {
      if (await windowManager.isMinimized()) await windowManager.restore();
      await windowManager.show();
      await windowManager.focus();
    } catch (_) {}
  }

  static Future<void> show(String title, String body) async {
    if (inForeground) return;
    try {
      if (Platform.isAndroid) {
        await _ch.invokeMethod('notify', {'id': _id++, 'title': title, 'body': body});
      } else if (Platform.isWindows) {
        final n = LocalNotification(title: title, body: body);
        n.onClick = bringToFront;
        await n.show();
      }
    } catch (_) {}
  }
}
