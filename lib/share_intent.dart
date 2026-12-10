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
      if (call.method == 'linkReady') await _takeLink(state);
      return null;
    });
    await _take(state);
    await _takeLink(state);
  }

  /// Función que conecta con un host (la asigna main.dart).
  static Future<bool> Function(String host)? connect;

  static Future<void> _takeLink(AppState state) async {
    try {
      final link = await _ch.invokeMethod<String>('takeLink');
      if (link == null) return;
      final uri = Uri.parse(link);
      final host = uri.queryParameters['host'];
      if (host == null || host.isEmpty) return;
      final port = uri.queryParameters['port'];
      final h = port == null || port == '${AppState.httpPort}' ? host : '$host:$port';
      if (await (connect?.call(h) ?? Future.value(false))) await state.addManualHost(h);
    } catch (_) {}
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
