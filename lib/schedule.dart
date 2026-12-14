import 'dart:async';
import 'notes.dart';
import 'dart:io';

import 'package:flutter/services.dart';

import 'main.dart';
import 'notifier.dart';
import 'pending.dart';
import 'state.dart';
import 'transfer.dart';

/// Envíos programados: se mandan a la hora elegida (con WiFiDrop abierto o en segundo plano).
/// Si el otro equipo no está a esa hora, quedan como pendientes hasta que aparezca.
class Scheduled {
  static final _store = JsonStore('programados.json');

  /// {id, to: [ids], toNames: [..], kind: files|text, files: [{path,name,rel}], text, at (ms)}
  static final List<Map<String, dynamic>> items = [];
  static Timer? _timer;
  static void Function(String)? debug;

  static Future<void> init() async {
    final j = await _store.load();
    if (j is List) items.addAll([for (final x in j) Map<String, dynamic>.from(x as Map)]);
    _timer ??= Timer.periodic(const Duration(seconds: 10), (_) => _tick());
    Future<void>.delayed(const Duration(seconds: 8), _tick); // los que vencieron con la app cerrada
    _armAlarm();
  }

  static void _save() {
    _store.save(() => items);
    _armAlarm();
  }

  /// Android: alarma del sistema para la próxima hora (despierta al celular dormido).
  static void rearm() => _armAlarm();

  static void _armAlarm() {
    if (!Platform.isAndroid) return;
    var next = items.isEmpty ? 0 : items.map((i) => i['at'] as int).reduce((a, b) => a < b ? a : b);
    // también la próxima nota con recordatorio o vencimiento
    final n = Notes.nextReminder;
    if (n > 0 && (next == 0 || n < next)) next = n;
    const MethodChannel('wifidrop/net').invokeMethod('scheduleAlarm', {'at': next}).catchError((_) => null);
  }

  /// Lo llama la alarma de Android al despertar el celular.
  static Future<void> tickNow() async {
    await Notes.checkTimers();
    await _tick();
  }

  static void add({required List<Peer> to, required DateTime at, List<OutFile>? files, String? text}) {
    items.add({
      'id': DateTime.now().microsecondsSinceEpoch.toString(),
      'to': [for (final p in to) p.id],
      'toNames': [for (final p in to) p.name],
      'peers': [for (final p in to) p.toJson()],
      'kind': text != null ? 'text' : 'files',
      if (files != null) 'files': [for (final f in files) {'path': f.path, 'name': f.name, 'rel': f.rel}],
      if (text != null) 'text': text,
      'at': at.millisecondsSinceEpoch,
    });
    items.sort((a, b) => (a['at'] as int).compareTo(b['at'] as int));
    _save();
    appState.refresh();
  }

  static void remove(Map<String, dynamic> it) {
    items.remove(it);
    _save();
    appState.refresh();
  }

  static String describe(Map<String, dynamic> i) =>
      Pending.describe(i); // mismo formato: 💬 texto / 📄 archivo / 📁 n archivos

  static bool _busy = false;
  static Future<void> _tick() async {
    if (_busy) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    final due = [for (final i in items) if ((i['at'] as int) <= now) i];
    if (due.isEmpty) return;
    debug?.call('vencidos: ${due.length}');
    _busy = true;
    try {
      for (final it in due) {
        items.remove(it);
        _save();
        final peersJson = [for (final x in (it['peers'] as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
        var sent = 0, queued = 0;
        for (final pj in peersJson) {
          final id = '${pj['id']}';
          final online = appState.peers[id];
          final target = online ?? Peer.fromJson(pj, ip: '');
          if (it['kind'] == 'text') {
            final text = '${it['text']}';
            final ok = online != null && await client.sendText(online, text);
            debug?.call('texto a ${pj['name']}: ${online == null ? 'no está conectado' : (ok ? 'enviado' : 'falló')}');
            if (ok) {
              appState.setMsgStatus(appState.addOutgoing(id, text), MsgStatus.sent);
              sent++;
            } else {
              Pending.addText(target, text);
              queued++;
            }
          } else {
            final files = <OutFile>[];
            for (final f in it['files'] as List) {
              final path = '${f['path']}';
              if (!await File(path).exists()) continue;
              files.add(OutFile(path, '${f['name']}', await File(path).length(), rel: f['rel'] as String?));
            }
            if (files.isEmpty) continue;
            final r = online == null ? SendResult.failed : await client.sendFiles(online, files);
            if (online != null) appState.logSent(online, files, r.name);
            if (r == SendResult.ok) {
              sent++;
            } else if (r == SendResult.failed) {
              Pending.addFiles(target, files);
              queued++;
            }
          }
        }
        Notifier.showAlways(
          '⏰ Envío programado',
          '${Pending.describe(it)}${sent > 0 ? ' · enviado' : ''}${queued > 0 ? ' · quedó pendiente para $queued' : ''}',
        );
      }
    } finally {
      _busy = false;
      appState.refresh();
    }
  }
}
