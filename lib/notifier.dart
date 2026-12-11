import 'dart:io';

import 'package:flutter/services.dart';
import 'package:local_notifier/local_notifier.dart';
import 'package:window_manager/window_manager.dart';

/// Notificaciones del sistema cuando la app no está en primer plano.
/// Android: notificaciones nativas (MainActivity.kt). Windows: local_notifier.
class Notifier {
  static const _ch = MethodChannel('wifidrop/net');
  static bool inForeground = true;
  /// Windows: la barra de tareas está lista para mostrar progreso.
  /// (window_manager 0.5 solo la crea en waitUntilReadyToShow; usarla antes cierra la app)
  static bool taskbarReady = false;
  static int _id = 1;

  static Future<void> init() async {
    try {
      if (Platform.isAndroid) {
        await _ch.invokeMethod('requestNotifPermission');
      } else if (Platform.isWindows) {
        await windowManager.ensureInitialized();
        try {
          await windowManager.waitUntilReadyToShow();
          taskbarReady = true;
        } catch (_) {
          taskbarReady = false;
        }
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

  /// Id fijo por dispositivo: los mensajes nuevos de uno se agrupan en una sola notificación.
  static int _msgId(String peerId) => 1000 + (peerId.codeUnits.fold(7, (a, c) => (a * 31 + c) & 0x7fffffff) % 500);
  static const _filesId = 3000;

  /// "3 mensajes nuevos" de un dispositivo (se reemplaza en lugar de acumular avisos).
  static Future<void> showMessages(String peerId, String name, int count, String last) =>
      showWithId(_msgId(peerId), count > 1 ? '💬 $name · $count mensajes nuevos' : '💬 $name', last);

  /// Archivos recibidos mientras la app estaba minimizada (una sola notificación que se actualiza).
  static Future<void> showFiles(int count, String last) =>
      showWithId(_filesId, count > 1 ? '✅ $count archivos recibidos' : '✅ Archivo recibido', last);

  /// Al leer el chat de un dispositivo, borrar su notificación.
  static Future<void> clearMessages(String peerId) => _cancel(_msgId(peerId));
  static Future<void> clearFiles() => _cancel(_filesId);

  static Future<void> _cancel(int id) async {
    if (!Platform.isAndroid) return;
    try {
      await _ch.invokeMethod('cancelNotification', {'id': id});
    } catch (_) {}
  }

  static Future<void> showWithId(int id, String title, String body) async {
    if (inForeground) return;
    try {
      if (Platform.isAndroid) {
        await _ch.invokeMethod('notify', {'id': id, 'title': title, 'body': body});
      } else if (Platform.isWindows) {
        final n = LocalNotification(title: title, body: body);
        n.onClick = bringToFront;
        await n.show();
      }
    } catch (_) {}
  }

  /// Aviso aunque la app esté en primer plano (notificaciones que llegan del celular).
  static Future<void> showAlways(String title, String body) async {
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
