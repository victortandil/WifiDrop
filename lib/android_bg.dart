import 'dart:io';

import 'package:flutter/services.dart';

import 'state.dart';

/// Recepción en segundo plano en Android (servicio en primer plano + wake lock durante transferencias).
class AndroidBackground {
  static const _ch = MethodChannel('wifidrop/net');
  static bool _busy = false;

  static Future<void> setEnabled(bool on) async {
    if (!Platform.isAndroid) return;
    try {
      await _ch.invokeMethod(on ? 'startBgService' : 'stopBgService');
    } catch (_) {}
  }

  /// Mantiene la CPU despierta mientras haya transferencias en curso.
  static void watch(AppState s) {
    if (!Platform.isAndroid) return;
    s.addListener(() {
      final busy = s.transfers.isNotEmpty;
      if (busy == _busy) return;
      _busy = busy;
      _ch.invokeMethod('setBusy', busy).catchError((_) => null);
    });
  }
}
