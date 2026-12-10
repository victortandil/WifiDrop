import 'dart:io';

import 'package:flutter/services.dart';

import 'state.dart';
import 'transfer.dart';

/// Recibe lo que el usuario comparte desde otras apps de Android (galería, Chrome, etc.).
class ShareIntent {
  static const _ch = MethodChannel('wifidrop/net');

  static Future<void> init(AppState state) async {
    if (!Platform.isAndroid) return;
    _ch.setMethodCallHandler((call) async {
      if (call.method == 'sharedLoading') state.setShareLoading(true);
      if (call.method == 'sharedReady') await _take(state);
      return null;
    });
    await _take(state);
  }

  static Future<void> _take(AppState state) async {
    try {
      final m = await _ch.invokeMethod<Map>('takeShared');
      if (m == null) {
        if (state.shareLoading) state.setShareLoading(false);
        return;
      }
      final files = <OutFile>[];
      for (final f in (m['files'] as List? ?? const [])) {
        final path = (f as Map)['path'] as String?;
        if (path == null) continue;
        try {
          files.add(await OutFile.fromPath(path, name: f['name'] as String?));
        } catch (_) {}
      }
      final text = m['text'] as String?;
      if (files.isEmpty && (text == null || text.trim().isEmpty)) {
        state.setPendingShare(null);
        return;
      }
      state.setPendingShare(PendingShare(files, files.isEmpty ? text : null));
    } catch (_) {
      state.setShareLoading(false);
    }
  }
}
