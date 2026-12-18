import 'dart:async';
import 'dart:io';

import 'device_status.dart';
import 'discovery.dart';
import 'main.dart';
import 'notifier.dart';
import 'state.dart';
import 'transfer.dart';

/// Envíos que esperan a que el otro equipo aparezca en la red, y equipos conocidos sin conexión.
class Pending {
  static final _store = JsonStore('pendientes.json');
  static final _knownStore = JsonStore('equipos_conocidos.json');

  /// {id, peer (json), kind: files|text, files: [{path,name,rel}], text, at}
  static final List<Map<String, dynamic>> items = [];

  /// id → {peer: json, seen: ms}
  static final Map<String, Map<String, dynamic>> known = {};

  static final Set<String> _delivering = {};
  static Timer? _timer;

  static Future<void> init() async {
    final j = await _store.load();
    if (j is List) items.addAll([for (final x in j) Map<String, dynamic>.from(x as Map)]);
    final k = await _knownStore.load();
    if (k is Map) {
      for (final e in k.entries) {
        known['${e.key}'] = Map<String, dynamic>.from(e.value as Map);
      }
    }
    // Olvidar equipos que no se ven hace más de 30 días
    final limit = DateTime.now().subtract(const Duration(days: 30)).millisecondsSinceEpoch;
    known.removeWhere((id, v) => (v['seen'] as num? ?? 0) < limit && !items.any((i) => i['to'] == id));
    Discovery.onNewPeer = _seen;
    _timer ??= Timer.periodic(const Duration(seconds: 45), (_) {
      for (final p in appState.peerList) {
        _remember(p);
        if (forPeer(p.id).isNotEmpty) _deliver(p);
      }
    });
  }

  static void _remember(Peer p) {
    if (p.web || p.id == appState.me.id) return;
    known[p.id] = {'peer': p.toJson(), 'seen': DateTime.now().millisecondsSinceEpoch};
    _knownStore.save(() => known);
  }

  static void _seen(Peer? p) {
    if (p == null) return;
    _remember(p);
    if (Platform.isAndroid && p.type == DeviceType.desktop) {
      Future<void>.delayed(const Duration(seconds: 3), DeviceStatus.report); // batería al aparecer la PC
    }
    if (forPeer(p.id).isNotEmpty) {
      // dar unos segundos a que el otro termine de arrancar
      Future<void>.delayed(const Duration(seconds: 4), () => _deliver(p));
    }
  }

  /// Equipos conocidos que ahora no están en la red.
  /// Cuándo se vio por última vez a un equipo en la red (0 si no se sabe).
  static int lastSeen(String id) => (known[id]?['seen'] as num?)?.toInt() ?? 0;

  static List<Peer> get offline {
    final l = <Peer>[];
    for (final e in known.entries) {
      if (appState.peers.containsKey(e.key)) continue;
      try {
        l.add(Peer.fromJson(Map<String, dynamic>.from(e.value['peer'] as Map), ip: ''));
      } catch (_) {}
    }
    // los vistos más recientemente, primero
    l.sort((a, b) => lastSeen(b.id).compareTo(lastSeen(a.id)));
    return l;
  }

  static void forget(String id) {
    known.remove(id);
    items.removeWhere((i) => i['to'] == id);
    _knownStore.save(() => known);
    _save();
    appState.refresh();
  }

  /// Entregar ya lo que espera a [id] (si está conectado).
  static void kick(String id) {
    final p = appState.peers[id];
    if (p != null && forPeer(id).isNotEmpty) _deliver(p);
  }

  static List<Map<String, dynamic>> forPeer(String id) => [for (final i in items) if (i['to'] == id) i];

  static void _save() => _store.save(() => items);

  static void addFiles(Peer to, List<OutFile> files, {Map<String, dynamic>? group, int? voiceMs}) {
    items.add({
      'to': to.id,
      'toName': to.name,
      'kind': 'files',
      if (group != null) 'group': group,
      if (voiceMs != null) 'voiceMs': voiceMs,
      'files': [for (final f in files) {'path': f.path, 'name': f.name, 'rel': f.rel}],
      'at': DateTime.now().millisecondsSinceEpoch,
    });
    _remember(to);
    _save();
    appState.refresh();
  }

  static void addText(Peer to, String text, {Map<String, dynamic>? group, String? mid}) {
    items.add({
      if (mid != null) 'mid': mid,
      'to': to.id,
      'toName': to.name,
      'kind': 'text',
      'text': text,
      if (group != null) 'group': group,
      'at': DateTime.now().millisecondsSinceEpoch,
    });
    _remember(to);
    _save();
    appState.refresh();
  }

  static void remove(Map<String, dynamic> item) {
    items.remove(item);
    _save();
    appState.refresh();
  }

  static String describe(Map<String, dynamic> i) {
    if (i['kind'] == 'text') {
      final t = '${i['text']}';
      return '💬 ${t.length > 40 ? '${t.substring(0, 40)}…' : t}';
    }
    final n = (i['files'] as List).length;
    return n == 1 ? '📄 ${(i['files'] as List).first['name']}' : '📁 $n archivos';
  }

  static Future<void> _deliver(Peer p) async {
    if (!_delivering.add(p.id)) return;
    try {
      var sentAny = 0;
      for (final it in forPeer(p.id)) {
        if (!appState.peers.containsKey(p.id)) break; // se volvió a ir
        if (it['kind'] == 'text') {
          final text = '${it['text']}';
          final group = it['group'] is Map ? Map<String, dynamic>.from(it['group'] as Map) : null;
          final ok = await client.sendText(p, text, group: group, mid: it['mid'] as String?);
          if (!ok) break; // reintenta más tarde (sin llenar el chat de intentos fallidos)
          // los mensajes grupales ya están en el chat del grupo; los individuales aparecen recién ahora
          if (group == null) {
            // si ya estaba a la vista en el chat (esperando), solo cambia el relojito por el tilde
            final shown = it['mid'] == null ? null : appState.chats[p.id]?.where((x) => x.id == it['mid']).firstOrNull;
            appState.setMsgStatus(shown ?? appState.addOutgoing(p.id, text), MsgStatus.sent);
          }
          remove(it);
          sentAny++;
          continue;
        }
        final files = <OutFile>[];
        for (final f in it['files'] as List) {
          final path = '${f['path']}';
          if (!await File(path).exists()) continue; // se borró mientras esperaba
          files.add(OutFile(path, '${f['name']}', await File(path).length(), rel: f['rel'] as String?));
        }
        if (files.isEmpty) {
          remove(it);
          continue;
        }
        final r = await client.sendFiles(p, files,
            group: it['group'] is Map ? Map<String, dynamic>.from(it['group'] as Map) : null,
            voiceMs: (it['voiceMs'] as num?)?.toInt());
        appState.logSent(p, files, r.name);
        if (r == SendResult.failed) break; // reintenta en un rato
        remove(it); // entregado, rechazado o cancelado: no insistir
        if (r == SendResult.ok) sentAny++;
        if (r == SendResult.rejected) Notifier.showAlways('📭 ${p.name} rechazó lo pendiente', Pending.describe(it));
      }
      if (sentAny > 0) {
        Notifier.showAlways('📬 Entregado a ${p.name}', 'Se envió lo que estaba pendiente ($sentAny)');
      }
    } finally {
      _delivering.remove(p.id);
    }
  }
}
