import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'transfer.dart';

enum DeviceType { phone, tablet, desktop }

DeviceType parseType(Object? s) =>
    DeviceType.values.firstWhere((t) => t.name == s, orElse: () => DeviceType.desktop);

class Peer {
  final String id;
  String name;
  DeviceType type;
  String ip;
  int port;
  DateTime lastSeen;

  Peer({
    required this.id,
    required this.name,
    required this.type,
    this.ip = '',
    this.port = 0,
    DateTime? lastSeen,
  }) : lastSeen = lastSeen ?? DateTime.now();

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'type': type.name, 'port': port};

  factory Peer.fromJson(Map<String, dynamic> m, {String ip = ''}) => Peer(
        id: '${m['id']}',
        name: '${m['name'] ?? 'Dispositivo'}',
        type: parseType(m['type']),
        ip: ip,
        port: (m['port'] as num?)?.toInt() ?? 0,
      );
}

class InboxItem {
  final Peer from;
  final String? text;
  final String? path;
  final String? name;
  final int size;
  final DateTime at;

  InboxItem.text(this.from, String this.text, {DateTime? at})
      : path = null,
        name = null,
        size = 0,
        at = at ?? DateTime.now();
  InboxItem.file(this.from, String this.path, String this.name, this.size, {DateTime? at})
      : text = null,
        at = at ?? DateTime.now();

  bool get isText => text != null;

  Map<String, dynamic> toJson() => {
        'from': {'id': from.id, 'name': from.name, 'type': from.type.name},
        'text': text,
        'path': path,
        'name': name,
        'size': size,
        'at': at.millisecondsSinceEpoch,
      };

  static InboxItem? fromJson(Map<String, dynamic> m) {
    final from = Peer.fromJson(Map<String, dynamic>.from(m['from'] as Map));
    final at = DateTime.fromMillisecondsSinceEpoch((m['at'] as num).toInt());
    if (m['text'] != null) return InboxItem.text(from, '${m['text']}', at: at);
    final path = m['path'] as String?;
    if (path == null || !File(path).existsSync()) return null; // el archivo fue borrado
    return InboxItem.file(from, path, '${m['name']}', (m['size'] as num).toInt(), at: at);
  }
}

class IncomingFile {
  final String name;
  final int size;
  IncomingFile(this.name, this.size);
}

/// Pedido de envío entrante que el usuario debe aceptar o rechazar.
class IncomingRequest {
  final Peer from;
  final List<IncomingFile> files;
  final Completer<bool> _c = Completer<bool>();
  IncomingRequest(this.from, this.files);

  Future<bool> get decision => _c.future;
  bool get decided => _c.isCompleted;
  void decide(bool ok) {
    if (!_c.isCompleted) _c.complete(ok);
  }

  int get totalSize => files.fold(0, (a, f) => a + f.size);
}

const _animals = ['Zorro', 'Búho', 'Panda', 'Tigre', 'Delfín', 'Koala', 'Lobo', 'Pingüino', 'Halcón', 'Gato', 'Oso', 'Ciervo', 'Puma', 'Cóndor'];
const _traits = ['Azul', 'Veloz', 'Dorado', 'Sabio', 'Feliz', 'Valiente', 'Tranquilo', 'Brillante', 'Ágil', 'Curioso'];

class AppState extends ChangeNotifier {
  static const httpPort = 53318;

  late Peer me;
  late Directory saveDir;
  final Map<String, Peer> peers = {};
  final List<InboxItem> inbox = [];

  /// Progreso (0..1) por id de dispositivo, para envíos y recepciones en curso.
  final Map<String, double> progress = {};
  int unread = 0;

  final _incoming = StreamController<IncomingRequest>.broadcast();
  final _received = StreamController<InboxItem>.broadcast();
  Stream<IncomingRequest> get incoming => _incoming.stream;
  Stream<InboxItem> get received => _received.stream;

  late SharedPreferences _prefs;
  File? _historyFile;

  /// Contenido compartido desde otra app (Android) esperando que elijas destino.
  PendingShare? pendingShare;
  bool shareLoading = false;

  void setShareLoading(bool v) {
    shareLoading = v;
    notifyListeners();
  }

  void setPendingShare(PendingShare? p) {
    pendingShare = p;
    shareLoading = false;
    notifyListeners();
  }

  Future<void> init(DeviceType type) async {
    _prefs = await SharedPreferences.getInstance();
    final rnd = Random();
    var id = _prefs.getString('id');
    if (id == null) {
      id = List.generate(16, (_) => rnd.nextInt(16).toRadixString(16)).join();
      await _prefs.setString('id', id);
    }
    var name = _prefs.getString('name');
    if (name == null) {
      name = '${_animals[rnd.nextInt(_animals.length)]} ${_traits[rnd.nextInt(_traits.length)]}';
      await _prefs.setString('name', name);
    }
    me = Peer(id: id, name: name, type: type, port: httpPort);
    saveDir = await _resolveSaveDir();
    await _loadHistory();
  }

  // ---------- Historial persistente ----------
  static const _maxHistory = 300;

  Future<void> _loadHistory() async {
    try {
      final dir = await getApplicationSupportDirectory();
      _historyFile = File('${dir.path}${Platform.pathSeparator}historial.json');
      if (!await _historyFile!.exists()) return;
      final list = jsonDecode(await _historyFile!.readAsString()) as List;
      for (final m in list) {
        try {
          final it = InboxItem.fromJson(Map<String, dynamic>.from(m as Map));
          if (it != null) inbox.add(it);
        } catch (_) {}
      }
    } catch (_) {}
  }

  Future<void>? _saving;
  bool _dirty = false;

  /// Guarda el historial sin bloquear la interfaz (agrupa varios cambios seguidos).
  void _saveHistory() {
    _dirty = true;
    _saving ??= Future(() async {
      while (_dirty) {
        _dirty = false;
        try {
          final data = jsonEncode(inbox.take(_maxHistory).map((e) => e.toJson()).toList());
          final tmp = File('${_historyFile!.path}.tmp');
          await tmp.writeAsString(data, flush: true);
          await tmp.rename(_historyFile!.path);
        } catch (_) {}
      }
      _saving = null;
    });
  }

  Future<void> rename(String name) async {
    me.name = name;
    await _prefs.setString('name', name);
    notifyListeners();
  }

  // ---------- Dispositivos ----------
  List<Peer> get peerList {
    final l = peers.values.toList()..sort((a, b) => a.name.compareTo(b.name));
    return l;
  }

  /// Devuelve true si el dispositivo es nuevo.
  bool upsertPeer(Peer p) {
    final old = peers[p.id];
    if (old == null) {
      peers[p.id] = p;
      notifyListeners();
      return true;
    }
    final changed = old.name != p.name || old.ip != p.ip || old.type != p.type || old.port != p.port;
    old
      ..name = p.name
      ..ip = p.ip
      ..type = p.type
      ..port = p.port
      ..lastSeen = DateTime.now();
    if (changed) notifyListeners();
    return false;
  }

  void removePeer(String id) {
    if (peers.remove(id) != null) notifyListeners();
  }

  void prunePeers(Duration maxAge) {
    final now = DateTime.now();
    final before = peers.length;
    peers.removeWhere((_, p) => now.difference(p.lastSeen) > maxAge && !progress.containsKey(p.id));
    if (peers.length != before) notifyListeners();
  }

  // ---------- Progreso ----------
  DateTime _lastNotify = DateTime.fromMillisecondsSinceEpoch(0);
  void setProgress(String peerId, double? value) {
    if (value == null) {
      progress.remove(peerId);
      notifyListeners();
      return;
    }
    progress[peerId] = value;
    final now = DateTime.now();
    if (now.difference(_lastNotify).inMilliseconds > 80 || value >= 1) {
      _lastNotify = now;
      notifyListeners();
    }
  }

  // ---------- Recepción ----------
  Future<bool> askIncoming(IncomingRequest r) {
    _incoming.add(r);
    return r.decision;
  }

  void addInbox(InboxItem item) {
    inbox.insert(0, item);
    if (inbox.length > _maxHistory) inbox.removeRange(_maxHistory, inbox.length);
    unread++;
    _received.add(item);
    _saveHistory();
    notifyListeners();
  }

  void removeInbox(InboxItem item) {
    inbox.remove(item);
    _saveHistory();
    notifyListeners();
  }

  void markRead() {
    unread = 0;
    notifyListeners();
  }

  void clearInbox() {
    inbox.clear();
    _saveHistory();
    notifyListeners();
  }

  Future<Directory> _resolveSaveDir() async {
    Future<Directory?> tryDir(String path) async {
      try {
        final d = Directory(path);
        await d.create(recursive: true);
        final t = File('${d.path}${Platform.pathSeparator}wifidrop_test.tmp');
        await t.writeAsString('ok');
        await t.delete();
        return d;
      } catch (_) {
        return null;
      }
    }

    final sep = Platform.pathSeparator;
    if (Platform.isAndroid) {
      final pub = await tryDir('/storage/emulated/0/Download/WiFiDrop');
      if (pub != null) return pub;
      final ext = await getExternalStorageDirectory() ?? await getApplicationDocumentsDirectory();
      return (await tryDir('${ext.path}${sep}WiFiDrop')) ?? ext;
    }
    final dl = await getDownloadsDirectory() ?? await getApplicationDocumentsDirectory();
    return (await tryDir('${dl.path}${sep}WiFiDrop')) ?? dl;
  }
}
