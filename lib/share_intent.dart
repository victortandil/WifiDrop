import 'dart:typed_data';
import 'dart:io';

import 'package:flutter/services.dart';

import 'calls.dart';
import 'home_widget.dart';
import 'sound_cast.dart';

import 'mirror.dart';
import 'schedule.dart';
import 'phone_link.dart';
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
      if (call.method == 'quickReady') await _takeQuick(state);
      if (call.method == 'mirrorFrame' && call.arguments is Uint8List) Mirror.onFrame(call.arguments as Uint8List);
      if (call.method == 'mirrorStopped') Mirror.onStopped();
      if (call.method == 'scheduledTick') await Scheduled.tickNow();
      if (call.method == 'pip') Calls.inPip.value = call.arguments == true;
      if (call.method.startsWith('sound')) SoundCast.onNative(call.method, call.arguments);
      if (call.method == 'phoneNotification' && call.arguments is Map) PhoneLink.onPhoneNotification(call.arguments as Map);
      return null;
    });
    await _take(state);
    await _takeLink(state);
    await _takeQuick(state);
  }

  /// Botón de ajustes rápidos / widget: dejar listo el portapapeles para enviar.
  static Future<void> _takeQuick(AppState state) async {
    try {
      final q = await _ch.invokeMethod<String>('takeQuick');
      if (q == null) return;
      if (q != 'clipboard') {
        await HomeWidget.act(q, state);
        return;
      }
      // Android solo deja leer el portapapeles con la app ya visible: esperar un instante
      for (var i = 0; i < 6; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 350));
        final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text?.trim() ?? '';
        if (text.isNotEmpty) {
          state.setPendingShare(PendingShare([], text));
          return;
        }
      }
    } catch (_) {}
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
