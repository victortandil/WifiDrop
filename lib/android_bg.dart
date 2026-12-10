import 'dart:io';

import 'package:flutter/services.dart';
import 'package:window_manager/window_manager.dart';

import 'notifier.dart';
import 'state.dart';

/// Recepción en segundo plano en Android (servicio en primer plano + wake lock durante transferencias).
class AndroidBackground {
  static const _ch = MethodChannel('wifidrop/net');
  static bool _busy = false;

  static Future<void> setEnabled(bool on, {bool keepAwake = true}) async {
    if (!Platform.isAndroid) return;
    try {
      await _ch.invokeMethod(on ? 'startBgService' : 'stopBgService', {'keepAwake': keepAwake});
    } catch (_) {}
  }

  /// ¿Android le deja a WiFiDrop funcionar sin restricciones de batería?
  static Future<bool> isIgnoringBattery() async {
    if (!Platform.isAndroid) return true;
    try {
      return await _ch.invokeMethod<bool>('isIgnoringBattery') ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> requestIgnoreBattery() async {
    if (!Platform.isAndroid) return;
    try {
      await _ch.invokeMethod('requestIgnoreBattery');
    } catch (_) {}
  }

  static DateTime _lastStatus = DateTime.fromMillisecondsSinceEpoch(0);
  static bool _statusShown = false;

  static String _size(int b) {
    const u = ['B', 'KB', 'MB', 'GB'];
    var v = b.toDouble();
    var i = 0;
    while (v >= 1024 && i < 3) {
      v /= 1024;
      i++;
    }
    return '${v.toStringAsFixed(i == 0 ? 0 : 1)} ${u[i]}';
  }

  /// CPU despierta durante transferencias (Android), progreso en la notificación fija (Android)
  /// y en el botón de la barra de tareas (Windows).
  static void watch(AppState s) {
    if (!Platform.isAndroid && !Platform.isWindows) return;
    s.addListener(() {
      final active = s.transfers.where((t) => !t.id.startsWith('cmp-')).toList();
      final busy = active.isNotEmpty;
      if (Platform.isAndroid && busy != _busy) {
        _ch.invokeMethod('setBusy', busy).catchError((_) => null);
      }
      final changed = busy != _busy;
      _busy = busy;
      final now = DateTime.now();
      if (!changed && busy && now.difference(_lastStatus).inMilliseconds < 900) return;
      _lastStatus = now;
      if (!busy) {
        if (!_statusShown) return;
        _statusShown = false;
        if (Platform.isAndroid) {
          _ch.invokeMethod('updateStatus', {
            'title': 'WiFiDrop está activo',
            'text': 'Listo para recibir archivos',
            'progress': 0,
            'max': 0,
            'active': false,
          }).catchError((_) => null);
        } else if (Notifier.taskbarReady) {
          windowManager.setProgressBar(-1).catchError((_) {});
        }
        return;
      }
      _statusShown = true;
      final total = active.fold<int>(0, (a, t) => a + t.total);
      final done = active.fold<int>(0, (a, t) => a + t.done);
      final speed = active.fold<double>(0, (a, t) => a + t.speed);
      final waiting = active.every((t) => t.waiting);
      final pct = total > 0 ? (done * 100 ~/ total).clamp(0, 100) : 0;
      if (Platform.isWindows) {
        if (Notifier.taskbarReady) windowManager.setProgressBar(waiting ? 0.01 : pct / 100).catchError((_) {});
        return;
      }
      final sending = active.where((t) => t.sending).length;
      final receiving = active.length - sending;
      final title = [
        if (sending > 0) 'Enviando ${sending == 1 ? active.firstWhere((t) => t.sending).label : '$sending envíos'}',
        if (receiving > 0) 'Recibiendo ${receiving == 1 ? active.firstWhere((t) => !t.sending).label : '$receiving envíos'}',
      ].join(' · ');
      String text;
      if (waiting) {
        text = active.first.waitingText;
      } else {
        final eta = speed > 0 ? ((total - done) / speed).round() : -1;
        text = '$pct% · ${_size(done)} de ${_size(total)}'
            '${speed > 0 ? ' · ${_size(speed.round())}/s' : ''}'
            '${eta >= 0 ? ' · quedan ${eta ~/ 60}:${(eta % 60).toString().padLeft(2, '0')}' : ''}';
      }
      _ch.invokeMethod('updateStatus', {
        'title': title,
        'text': text,
        'progress': waiting ? -1 : pct,
        'max': 100,
        'active': true,
      }).catchError((_) => null);
    });
  }
}
