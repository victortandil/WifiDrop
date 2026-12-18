import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:math';

import 'aliases.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'transfer.dart';
import 'clip_history.dart';
import 'games.dart';
import 'groups.dart';
import 'stats.dart';
import 'version.dart';

enum DeviceType { phone, tablet, desktop }

DeviceType parseType(Object? s) =>
    DeviceType.values.firstWhere((t) => t.name == s, orElse: () => DeviceType.desktop);

class Peer {
  final String id;
  /// El nombre que el dispositivo se puso.
  String realName;
  /// Cómo lo veo yo: el apodo que le puse (solo en este equipo) o su nombre.
  String get name => Aliases.name(id) ?? realName;
  set name(String v) => realName = v;
  DeviceType type;
  String ip;
  int port;
  DateTime lastSeen;
  /// true = es un navegador (sin la app): recibe lo que le mandamos como descarga.
  bool web;
  /// Versión de WiFiDrop del dispositivo (null = anterior a 1.3, no la anunciaba).
  String? version;
  /// Funciones que entiende.
  List<String> caps;
  /// Puerto del servidor cifrado (0 = no tiene) y huella de su certificado.
  int tlsPort;
  String? fp;
  /// Versión de su foto de perfil (null o vacío = no tiene).
  String? av;
  /// Última vez que se lo vio en esta misma red (null = solo se llega por la conexión de lejos).
  DateTime? lanAt;

  Peer({
    required this.id,
    required String name,
    required this.type,
    this.ip = '',
    this.port = 0,
    this.web = false,
    this.version,
    this.caps = legacyCaps,
    this.tlsPort = 0,
    this.fp,
    this.av,
    DateTime? lastSeen,
  })  : realName = name,
        lastSeen = lastSeen ?? DateTime.now();

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': realName,
        'type': type.name,
        'port': port,
        'ver': version,
        'caps': caps,
        if (tlsPort > 0) 'tls': tlsPort,
        if (fp != null) 'fp': fp,
        if ((av ?? '').isNotEmpty) 'av': av,
      };

  factory Peer.fromJson(Map<String, dynamic> m, {String ip = ''}) => Peer(
        id: '${m['id']}',
        name: '${m['name'] ?? 'Dispositivo'}',
        type: parseType(m['type']),
        ip: ip,
        port: (m['port'] as num?)?.toInt() ?? 0,
        version: m['ver'] as String?,
        caps: m['caps'] is List ? [for (final c in m['caps'] as List) '$c'] : legacyCaps,
        tlsPort: (m['tls'] as num?)?.toInt() ?? 0,
        fp: m['fp'] as String?,
        av: m['av'] is String ? m['av'] as String : null,
      );

  /// Usa el canal cifrado si el otro lo tiene.
  bool get secure => !web && tlsPort > 0 && caps.contains('tls');

  bool has(String cap) => web || caps.contains(cap);

  /// Texto de versión para mostrar.
  String get versionLabel => version ?? 'anterior a 1.3';

  /// < 0: el otro tiene una versión más vieja que la mía; > 0: más nueva; 0: igual.
  int get versionDiff => web ? 0 : compareVersions(version ?? '0.0.0', appVersion);

  /// Por debajo de la versión mínima: no se puede intercambiar.
  bool get incompatible => !web && version != null && compareVersions(version!, minCompatibleVersion) < 0;

  /// Funciones mías que el otro no tiene.
  List<String> get missingCaps => web ? const [] : [for (final c in appCaps) if (!caps.contains(c)) c];
}

/// Algo ofrecido a un navegador para que lo descargue (archivo) o lo vea (texto).
class WebOffer {
  final String token;
  final String? path;
  final String? name;
  final int size;
  final String? text;
  final DateTime at = DateTime.now();
  WebOffer.file(this.token, String this.path, String this.name, this.size) : text = null;
  WebOffer.text(this.token, String this.text)
      : path = null,
        name = null,
        size = 0;

  Map<String, dynamic> toJson() =>
      {'token': token, 'name': name, 'size': size, 'text': text, 'at': at.millisecondsSinceEpoch};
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
        folder = false,
        at = at ?? DateTime.now();
  final bool folder;

  InboxItem.file(this.from, String this.path, String this.name, this.size, {DateTime? at, this.folder = false})
      : text = null,
        at = at ?? DateTime.now();

  bool get isText => text != null;

  Map<String, dynamic> toJson() => {
        'from': {'id': from.id, 'name': from.name, 'type': from.type.name},
        'text': text,
        'path': path,
        'name': name,
        'size': size,
        'folder': folder,
        'at': at.millisecondsSinceEpoch,
      };

  static InboxItem? fromJson(Map<String, dynamic> m) {
    final from = Peer.fromJson(Map<String, dynamic>.from(m['from'] as Map));
    final at = DateTime.fromMillisecondsSinceEpoch((m['at'] as num).toInt());
    if (m['text'] != null) return InboxItem.text(from, '${m['text']}', at: at);
    final path = m['path'] as String?;
    final folder = m['folder'] == true;
    if (path == null || !(folder ? Directory(path).existsSync() : File(path).existsSync())) return null; // fue borrado
    return InboxItem.file(from, path, '${m['name']}', (m['size'] as num).toInt(), at: at, folder: folder);
  }
}

/// Transferencia en curso (envío o recepción), con velocidad y tiempo estimado.
class Transfer {
  final String id; // compartido por emisor y receptor, para poder cancelar de ambos lados
  final Peer peer;
  final bool sending;
  final int total;
  final String label;
  final int files;
  bool waiting; // esperando que el otro acepte
  String waitingText = 'Esperando ✓';
  bool cancelled = false;
  /// Qué hacer al cancelar; notifyPeer = avisarle al otro dispositivo.
  void Function(bool notifyPeer)? onCancel;
  int done = 0;
  double speed = 0; // bytes por segundo (suavizado)
  int _lastBytes = 0;
  DateTime _lastT = DateTime.now();

  Transfer(this.id, this.peer, {required this.sending, required this.total, required this.label, this.files = 1, this.waiting = false});

  double get fraction => total <= 0 ? 0 : (done / total).clamp(0.0, 1.0);

  Duration? get eta {
    if (speed <= 0 || done >= total) return null;
    return Duration(seconds: ((total - done) / speed).ceil());
  }

  void _update(int bytes) {
    done = bytes;
    final now = DateTime.now();
    final dt = now.difference(_lastT).inMilliseconds;
    if (dt >= 400) {
      final inst = (done - _lastBytes) * 1000 / dt;
      speed = speed == 0 ? inst : speed * 0.7 + inst * 0.3;
      _lastBytes = done;
      _lastT = now;
    }
  }
}

enum MsgStatus { sending, sent, failed }

class ChatMessage {
  String text; // se puede editar después de enviado
  /// Lo leyó el otro (mensajes míos) · fue editado · ya avisé que lo leí (mensajes de otros).
  bool read, edited, acked;
  /// En grupos: quiénes lo leyeron (id → nombre) y a quiénes ya les avisé que lo leí.
  final Map<String, String> readBy;
  final Set<String> ackTo;
  final bool mine;
  final DateTime at;
  MsgStatus status;
  /// Nota de voz: ruta del audio y duración en milisegundos.
  final String? audio;
  final int? ms;
  /// Adjunto (foto, video, audio o cualquier archivo): dónde está en este equipo y cuánto pesa.
  final String? file;
  final int? fsize;
  /// En chats grupales: quién lo mandó.
  final String? from;
  /// Identificador (el mismo en todos los equipos): para reaccionar y responder.
  final String id;
  /// Mensaje al que responde: {id, text, from}.
  final Map<String, dynamic>? replyTo;
  /// Reacciones: quién → emoji ('me' = yo).
  final Map<String, String> reactions;
  bool pinned;
  /// Juego (ta-te-ti, etc.): estado completo de la partida.
  Map<String, dynamic>? game;
  ChatMessage(this.text,
      {required this.mine,
      DateTime? at,
      this.status = MsgStatus.sent,
      this.audio,
      this.ms,
      this.file,
      this.fsize,
      this.from,
      String? id,
      this.replyTo,
      Map<String, String>? reactions,
      this.pinned = false,
      this.read = false,
      this.edited = false,
      this.acked = false,
      Map<String, String>? readBy,
      Set<String>? ackTo,
      this.game})
      : at = at ?? DateTime.now(),
        id = id ?? _newMsgId(),
        reactions = reactions ?? {},
        readBy = readBy ?? {},
        ackTo = ackTo ?? {};

  static int _seq = 0;
  static String _newMsgId() =>
      '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}${(_seq++ % 1296).toRadixString(36)}${Random().nextInt(1 << 20).toRadixString(36)}';

  bool get isVoice => audio != null;

  Map<String, dynamic> toJson() => {
        't': text,
        'm': mine,
        'at': at.millisecondsSinceEpoch,
        's': status.index,
        if (audio != null) 'a': audio,
        if (ms != null) 'ms': ms,
        if (file != null) 'fp': file,
        if (fsize != null) 'fz': fsize,
        if (from != null) 'f': from,
        'id': id,
        if (replyTo != null) 'r': replyTo,
        if (reactions.isNotEmpty) 'x': reactions,
        if (pinned) 'p': true,
        if (read) 'rd': true,
        if (edited) 'ed': true,
        if (acked) 'ak': true,
        if (readBy.isNotEmpty) 'rb': readBy,
        if (ackTo.isNotEmpty) 'at2': ackTo.toList(),
        if (game != null) 'g': game,
      };
  factory ChatMessage.fromJson(Map<String, dynamic> j) => ChatMessage(
        '${j['t']}',
        audio: j['a'] as String?,
        ms: (j['ms'] as num?)?.toInt(),
        file: j['fp'] as String?,
        fsize: (j['fz'] as num?)?.toInt(),
        from: j['f'] as String?,
        id: j['id'] as String?,
        replyTo: j['r'] is Map ? Map<String, dynamic>.from(j['r'] as Map) : null,
        reactions: j['x'] is Map ? Map<String, String>.from(j['x'] as Map) : null,
        pinned: j['p'] == true,
        read: j['rd'] == true,
        edited: j['ed'] == true,
        acked: j['ak'] == true,
        readBy: j['rb'] is Map ? Map<String, String>.from(j['rb'] as Map) : null,
        ackTo: j['at2'] is List ? {for (final x in j['at2'] as List) '$x'} : null,
        game: j['g'] is Map ? Map<String, dynamic>.from(j['g'] as Map) : null,
        mine: j['m'] == true,
        at: DateTime.fromMillisecondsSinceEpoch((j['at'] as num).toInt()),
        // un mensaje que quedó "enviando" al cerrar la app, se marca como fallido
        status: MsgStatus.values[((j['s'] as num?)?.toInt() ?? 1)] == MsgStatus.sending
            ? MsgStatus.failed
            : MsgStatus.values[((j['s'] as num?)?.toInt() ?? 1)],
      );
}

/// Guarda un JSON en disco sin bloquear la interfaz, agrupando cambios seguidos.
class JsonStore {
  final String fileName;
  File? _file;
  Future<void>? _saving;
  bool _dirty = false;
  JsonStore(this.fileName);

  Future<Object?> load() async {
    try {
      final dir = await getApplicationSupportDirectory();
      _file = File('${dir.path}${Platform.pathSeparator}$fileName');
      if (!await _file!.exists()) return null;
      return jsonDecode(await _file!.readAsString());
    } catch (_) {
      return null;
    }
  }

  void save(Object? Function() data) {
    _dirty = true;
    _saving ??= Future(() async {
      while (_dirty) {
        _dirty = false;
        final f = _file;
        if (f == null) break;
        try {
          final tmp = File('${f.path}.tmp');
          await tmp.writeAsString(jsonEncode(data()), flush: true);
          await tmp.rename(f.path);
        } catch (_) {}
      }
      _saving = null;
    });
  }
}

class IncomingFile {
  final String name;
  final int size;
  /// Subcarpetas donde va el archivo (vacío = suelto).
  final List<String> dirs;
  /// Miniatura (PNG) para la vista previa, si el emisor la mandó.
  final Uint8List? thumb;
  IncomingFile(this.name, this.size, {this.dirs = const [], this.thumb});
}

/// Pedido de emparejamiento entrante: se muestra el código y el usuario confirma.
class IncomingPairing {
  final Peer from;
  final String code;
  final Completer<bool> _c = Completer<bool>();
  IncomingPairing(this.from, this.code);
  Future<bool> get decision => _c.future;
  void decide(bool ok) {
    if (!_c.isCompleted) _c.complete(ok);
  }
}

/// Registro de un envío (historial de enviados).
class SentItem {
  final String toId;
  final String toName;
  final DeviceType toType;
  final String label;
  final int size;
  final List<Map<String, String?>> files; // path, name, rel (originales, para reenviar)
  final String result; // ok | rejected | failed | cancelled
  final DateTime at;

  SentItem({
    required this.toId,
    required this.toName,
    required this.toType,
    required this.label,
    required this.size,
    required this.files,
    required this.result,
    DateTime? at,
  }) : at = at ?? DateTime.now();

  Map<String, dynamic> toJson() => {
        'toId': toId,
        'toName': toName,
        'toType': toType.name,
        'label': label,
        'size': size,
        'files': files,
        'result': result,
        'at': at.millisecondsSinceEpoch,
      };

  factory SentItem.fromJson(Map<String, dynamic> j) => SentItem(
        toId: '${j['toId']}',
        toName: '${j['toName']}',
        toType: parseType(j['toType']),
        label: '${j['label']}',
        size: (j['size'] as num).toInt(),
        files: [
          for (final f in j['files'] as List)
            {for (final e in (f as Map).entries) '${e.key}': e.value as String?}
        ],
        result: '${j['result']}',
        at: DateTime.fromMillisecondsSinceEpoch((j['at'] as num).toInt()),
      );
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
  static const tlsPort = 53320;

  late Peer me;
  late Directory saveDir;
  final Map<String, Peer> peers = {};
  final List<InboxItem> inbox = [];

  /// Progreso (0..1) por id de dispositivo, para envíos y recepciones en curso.
  final List<Transfer> transfers = [];

  /// Progreso (0..1) por dispositivo, para el anillo de su círculo.
  Map<String, double> get progress => {for (final t in transfers) t.peer.id: t.waiting ? 0 : t.fraction};
  int unread = 0;

  final _incoming = StreamController<IncomingRequest>.broadcast();
  final _received = StreamController<InboxItem>.broadcast();
  Stream<IncomingRequest> get incoming => _incoming.stream;
  Stream<InboxItem> get received => _received.stream;

  late SharedPreferences _prefs;
  File? _historyFile;

  // ---------- Chat ----------
  /// Conversaciones por id de dispositivo ('all' = mensajes enviados a todos).
  final Map<String, List<ChatMessage>> chats = {};
  final Map<String, int> chatUnread = {};
  /// Nombre/tipo conocidos de cada conversación (para mostrarla aunque el otro esté desconectado).
  final Map<String, Map<String, dynamic>> chatPeers = {};
  String? openChat; // conversación visible en pantalla

  /// Quién está escribiendo en cada conversación: (cuándo avisó, nombre).
  final Map<String, (DateTime, String)> typing = {};
  final _chatStore = JsonStore('chats.json');
  final _textIn = StreamController<Peer>.broadcast();
  final _gameOut = StreamController<(String, ChatMessage)>.broadcast();
  final _tetrisIn = StreamController<(String, Map<String, dynamic>)>.broadcast();
  final _rematchIn = StreamController<(String, String, String)>.broadcast();

  /// Revancha recibida: (chat de quien la propone, partida nueva, partida anterior).
  Stream<(String, String, String)> get rematchIn => _rematchIn.stream;
  /// Invitaciones nuevas a jugar: (quién, id de la partida).
  final _inviteIn = StreamController<(String, String)>.broadcast();
  Stream<(String, String)> get gameInvites => _inviteIn.stream;

  /// Tetris de a dos: lo que manda el otro mientras juega (peerId, datos).
  Stream<(String, Map<String, dynamic>)> get tetrisLive => _tetrisIn.stream;
  void receiveTetris(String peerId, Map<String, dynamic> live) => _tetrisIn.add((peerId, live));

  /// Jugadas que este equipo contestó solo (disparo recibido, letra del ahorcado): hay que mandarlas.
  Stream<(String, ChatMessage)> get gameReplies => _gameOut.stream;
  /// Se emite el remitente cada vez que llega un mensaje y su chat no está abierto.
  Stream<Peer> get textReceived => _textIn.stream;

  // ---------- Navegadores (modo web) ----------
  final Map<String, List<WebOffer>> webOutbox = {};
  final Map<String, WebOffer> webTokens = {};

  String _token() {
    final r = Random.secure();
    return List.generate(24, (_) => r.nextInt(16).toRadixString(16)).join();
  }

  void offerWebFile(Peer p, String path, String name, int size) {
    final o = WebOffer.file(_token(), path, name, size);
    webOutbox.putIfAbsent(p.id, () => []).add(o);
    webTokens[o.token] = o;
  }

  void offerWebText(Peer p, String text) {
    final o = WebOffer.text(_token(), text);
    webOutbox.putIfAbsent(p.id, () => []).add(o);
    webTokens[o.token] = o;
  }

  /// Ofertas vigentes para un navegador (las de más de 1 hora se descartan).
  List<WebOffer> offersFor(String id) {
    final list = webOutbox[id];
    if (list == null) return const [];
    final limit = DateTime.now().subtract(const Duration(hours: 1));
    list.removeWhere((o) {
      final old = o.at.isBefore(limit);
      if (old) webTokens.remove(o.token);
      return old;
    });
    return list;
  }

  // ---------- Conexión manual por IP ----------
  List<String> manualHosts = [];

  /// Equipos de la misma casa que no se ven por el anuncio de red (por ejemplo, uno en WiFi de 2,4 y otro
  /// en 5 GHz con el router separando las bandas): su dirección local, sabida por la conexión de lejos.
  final Map<String, String> autoHosts = {};

  Future<void> addManualHost(String host) async {
    if (manualHosts.contains(host)) return;
    manualHosts = [...manualHosts, host];
    await _prefs.setStringList('manualHosts', manualHosts);
    notifyListeners();
  }

  Future<void> removeManualHost(String host) async {
    manualHosts = manualHosts.where((h) => h != host).toList();
    await _prefs.setStringList('manualHosts', manualHosts);
    notifyListeners();
  }

  // ---------- Portapapeles ----------
  final _clipIn = StreamController<(Peer, String)>.broadcast();
  /// Se emite cuando otro dispositivo nos manda su portapapeles.
  Stream<(Peer, String)> get clipboardReceived => _clipIn.stream;

  void receiveClipboard(Peer from, String text) {
    _remember(from.id);
    if (!peers.containsKey(from.id)) chatPeers[from.id] = {'name': from.realName, 'type': from.type.name};
    _push(from.id, ChatMessage('📋 $text', mine: false));
    _saveChats();
    ClipHistory.add(text, from: from.name);
    _clipIn.add((from, text));
    notifyListeners();
  }

  // ---------- Captura rápida (Windows) ----------
  bool captureHotkey = true;
  String? captureTarget; // id del dispositivo al que van las capturas (null = automático)
  final _captures = StreamController<String>.broadcast();
  /// Capturas hechas con el atajo, para que la pantalla principal las envíe.
  Stream<String> get captures => _captures.stream;
  void emitCapture(String path) => _captures.add(path);

  Future<void> setCaptureHotkey(bool v) async {
    captureHotkey = v;
    await _prefs.setBool('captureHotkey', v);
    notifyListeners();
  }

  Future<void> setCaptureTarget(String? id) async {
    captureTarget = id;
    if (id == null) {
      await _prefs.remove('captureTarget');
    } else {
      await _prefs.setString('captureTarget', id);
    }
    notifyListeners();
  }

  // ---------- Carpetas compartidas (las pueden explorar los emparejados) ----------
  /// [{id, name, path}]
  List<Map<String, String>> shares = [];

  static String _normPath(String p) {
    final t = p.trim().replaceAll(RegExp(r'[\\/]+$'), '').replaceAll('\\', '/');
    return Platform.isWindows ? t.toLowerCase() : t;
  }

  bool isShared(String path) => shares.any((s) => _normPath(s['path'] ?? '') == _normPath(path));

  /// Agrega una carpeta compartida. Devuelve false si ya estaba.
  Future<bool> addShare(String path, {String? name}) async {
    if (isShared(path)) return false;
    final n = name ?? path.split(RegExp(r'[\\/]')).where((x) => x.isNotEmpty).last;
    shares = [...shares, {'id': _token().substring(0, 10), 'name': n, 'path': path}];
    await _prefs.setString('shares', jsonEncode(shares));
    notifyListeners();
    return true;
  }

  bool shareWritable(String? id) => shares.any((s) => s['id'] == id && s['write'] == 'true');

  /// Permite (o no) que los emparejados modifiquen esta carpeta (subir, renombrar, borrar).
  Future<void> setShareWritable(String id, bool v) async {
    shares = [
      for (final s in shares) s['id'] == id ? {...s, 'write': v ? 'true' : 'false'} : s,
    ];
    await _prefs.setString('shares', jsonEncode(shares));
    notifyListeners();
  }

  Future<void> removeShare(String id) async {
    shares = shares.where((s) => s['id'] != id).toList();
    await _prefs.setString('shares', jsonEncode(shares));
    notifyListeners();
  }

  // ---------- Equipos como uno solo ----------
  bool autoClip = false; // portapapeles automático entre emparejados
  bool forwardNotifs = false; // reenviar las notificaciones del celular a la PC
  Set<String> mutedApps = {}; // apps cuyas notificaciones no se reenvían
  Map<String, String> seenNotifApps = {}; // paquete → nombre (para elegir cuáles silenciar)

  bool allowRemote = false; // permitir que los celulares emparejados controlen esta PC
  bool allowFind = false; // los emparejados pueden buscar y bajar de mis carpetas personales (solo lectura)

  /// Carpetas personales de Windows (Escritorio, Documentos…) que se suman, solo para leer,
  /// a las compartidas cuando [allowFind] está activado.
  List<Map<String, String>>? _personalCache;
  DateTime _personalAt = DateTime(2000);

  List<Map<String, String>> get personalShares => _personal(allowFind);

  /// [allowed]: si este pedido puede ver las carpetas personales (está activado para todos, o lo pide un equipo propio).
  List<Map<String, String>> _personal(bool allowed) {
    if (!allowed || !Platform.isWindows) return const [];
    // se revisa el disco como mucho cada medio minuto (cada miniatura pasa por acá)
    if (_personalCache != null && DateTime.now().difference(_personalAt).inSeconds < 30) return _personalCache!;
    _personalAt = DateTime.now();
    return _personalCache = _scanPersonal();
  }

  List<Map<String, String>> _scanPersonal() {
    final home = Platform.environment['USERPROFILE'];
    if (home == null || home.isEmpty) return const [];
    const names = {'Desktop': 'Escritorio', 'Documents': 'Documentos', 'Downloads': 'Descargas', 'Pictures': 'Imágenes', 'Videos': 'Videos', 'Music': 'Música'};
    final out = <Map<String, String>>[];
    for (final (base, tag) in [(home, ''), ('$home\\OneDrive', ' (OneDrive)')]) {
      for (final e in names.entries) {
        final path = '$base\\${e.key}';
        try {
          if (Directory(path).existsSync()) out.add({'id': '~${e.key}${tag.isEmpty ? '' : '1'}', 'name': '${e.value}$tag', 'path': path, 'write': 'false', 'personal': 'true'});
        } catch (_) {}
      }
    }
    return out;
  }

  /// Todo lo que los emparejados pueden leer: lo compartido y, si se permite, lo personal.
  List<Map<String, String>> get readableShares => [...shares, ...personalShares];

  /// Lo que puede leer un equipo en particular: a un equipo propio (marcado «entra sin preguntar») se le
  /// muestran también las carpetas personales, aunque no estén abiertas para los demás.
  List<Map<String, String>> readableSharesFor(bool own) => [...shares, ..._personal(allowFind || own)];

  Future<void> setAllowFind(bool v) async {
    allowFind = v;
    await _prefs.setBool('allowFind', v);
    notifyListeners();
  }
  bool allowRemoteClean = true; // permitir que un emparejado limpie temporales de este equipo
  bool allowPower = false; // permitir que un emparejado apague, bloquee o suspenda esta PC
  bool closeToTray = true; // Windows: al cerrar la ventana, seguir junto al reloj
  String colorTheme = 'oceano'; // colores de la app
  bool plainBackground = false; // fondo liso en vez de la imagen

  // Temas completos: cada parte se puede tomar de un tema distinto
  String lookPanel = 'vidrio', lookButtons = 'redondo', lookBg = 'auto', lookFont = 'normal';
  String lookPreset = ''; // el último tema completo aplicado (para marcarlo), o '' si se mezcló a mano

  Future<void> setLook({String? panel, String? buttons, String? bg, String? font, String preset = ''}) async {
    lookPanel = panel ?? lookPanel;
    lookButtons = buttons ?? lookButtons;
    lookBg = bg ?? lookBg;
    lookFont = font ?? lookFont;
    lookPreset = preset;
    await _prefs.setString('look', '$lookPanel|$lookButtons|$lookBg|$lookFont|$lookPreset');
    notifyListeners();
  }

  /// Aplica un tema completo: colores, claro/oscuro (si el tema lo fija) y las cuatro partes de la forma.
  Future<void> applyTheme(String id, String colors, String? mode, String panel, String buttons, String bg, String font) async {
    colorTheme = colors;
    await _prefs.setString('colorTheme', colors);
    if (mode != null) {
      themeMode = mode;
      await _prefs.setString('themeMode', mode);
    }
    await setLook(panel: panel, buttons: buttons, bg: bg, font: font, preset: id);
  }

  Future<void> setColorTheme(String id) async {
    colorTheme = id;
    await _prefs.setString('colorTheme', id);
    notifyListeners();
  }

  Future<void> setPlainBackground(bool v) async {
    plainBackground = v;
    await _prefs.setBool('plainBackground', v);
    notifyListeners();
  }

  Future<void> setCloseToTray(bool v) async {
    closeToTray = v;
    await _prefs.setBool('closeToTray', v);
    notifyListeners();
  }

  Future<void> setAllowPower(bool v) async {
    allowPower = v;
    await _prefs.setBool('allowPower', v);
    notifyListeners();
  }

  Future<void> setAllowRemoteClean(bool v) async {
    allowRemoteClean = v;
    await _prefs.setBool('allowRemoteClean', v);
    notifyListeners();
  }

  // Ajustes del touchpad (celular)
  double remoteSpeed = 1.8;
  double remoteScroll = 1.0;
  bool remoteInvert = false;

  Future<void> setRemoteTouchpad({double? speed, double? scroll, bool? invert}) async {
    if (speed != null) await _prefs.setDouble('remoteSpeed', remoteSpeed = speed);
    if (scroll != null) await _prefs.setDouble('remoteScroll', remoteScroll = scroll);
    if (invert != null) await _prefs.setBool('remoteInvert', remoteInvert = invert);
  }

  /// Windows: instalar sola las versiones nuevas (cuando no hay llamada ni juego en curso).
  bool autoUpdate = false;
  Future<void> setAutoUpdate(bool v) async {
    autoUpdate = v;
    await _prefs.setBool('autoUpdate', v);
    notifyListeners();
  }

  Future<void> setAllowRemote(bool v) async {
    allowRemote = v;
    await _prefs.setBool('allowRemote', v);
    notifyListeners();
  }

  Future<void> setAutoClip(bool v) async {
    autoClip = v;
    await _prefs.setBool('autoClip', v);
    notifyListeners();
  }

  Future<void> setForwardNotifs(bool v) async {
    forwardNotifs = v;
    await _prefs.setBool('forwardNotifs', v);
    notifyListeners();
  }

  Future<void> setAppMuted(String pkg, bool muted) async {
    mutedApps = {...mutedApps};
    muted ? mutedApps.add(pkg) : mutedApps.remove(pkg);
    await _prefs.setStringList('mutedApps', mutedApps.toList());
    notifyListeners();
  }

  void seeNotifApp(String pkg, String name) {
    if (seenNotifApps[pkg] == name) return;
    seenNotifApps = {...seenNotifApps, pkg: name};
    _prefs.setString('seenNotifApps', jsonEncode(seenNotifApps));
  }

  final _talkIn = StreamController<(Peer, bool)>.broadcast();
  /// Alguien empezó (true) o terminó (false) de hablar por walkie-talkie.
  Stream<(Peer, bool)> get talkEvents => _talkIn.stream;
  void emitTalk(Peer from, bool speaking) => _talkIn.add((from, speaking));

  final _ringIn = StreamController<(Peer, bool)>.broadcast();
  /// Otro equipo pide hacer sonar (o dejar de sonar) este celular.
  Stream<(Peer, bool)> get ringRequests => _ringIn.stream;
  void emitRing(Peer from, bool on) => _ringIn.add((from, on));

  // ---------- Sincronizar carpetas ----------
  /// [{id, peerId, peerName, share, shareName, remote, local, mode (up|down|both), auto, last, result}]
  List<Map<String, dynamic>> syncs = [];

  /// Avisar a la pantalla que algo cambió (lo usan módulos externos como la sincronización).
  void refresh() => notifyListeners();

  Future<void> saveSyncs() async {
    await _prefs.setString('syncs', jsonEncode(syncs));
    notifyListeners();
  }

  Future<void> addSync(Map<String, dynamic> job) async {
    syncs = [...syncs, {...job, 'id': _token().substring(0, 10)}];
    await saveSyncs();
  }

  Future<void> removeSync(String id) async {
    syncs = syncs.where((j) => j['id'] != id).toList();
    await saveSyncs();
  }

  // ---------- Emparejamiento (dispositivos verificados) ----------
  /// id → {fp, key, name}. fp: huella del certificado del otro; key: clave compartida.
  Map<String, Map<String, String>> paired = {};
  /// Si está activo, solo se recibe de dispositivos emparejados.
  bool onlyPaired = false;

  bool isTrusted(String id) => paired.containsKey(id);
  String pairedKey(String id) => paired[id]?['key'] ?? '';
  String? pairedFp(String id) => paired[id]?['fp'];

  /// El dispositivo emparejado anuncia otra huella (reinstaló la app o alguien se hace pasar).
  bool identityChanged(Peer p) => paired.containsKey(p.id) && p.fp != null && (pairedFp(p.id) ?? '').isNotEmpty && p.fp != pairedFp(p.id);

  Future<void> setPaired(String id, String fp, String key, String name) async {
    paired = {...paired, id: {'fp': fp, 'key': key, 'name': name}};
    await _prefs.setString('paired', jsonEncode(paired));
    notifyListeners();
  }

  /// Los emparejados solo por la conexión de lejos en curso (no cuentan como «equipo mío»).
  final Set<String> tempPairs = {};
  Future<void> markTempPair(String id, bool on) async {
    if (on ? !tempPairs.add(id) : !tempPairs.remove(id)) return;
    await _prefs.setStringList('tempPairs', tempPairs.toList());
  }

  /// Emparejado de verdad (a mano, en la red local), no solo por la conexión de lejos de ahora.
  bool isPairedForReal(String id) => paired.containsKey(id) && !tempPairs.contains(id);

  Future<void> removeTrusted(String id) async {
    paired = {...paired}..remove(id);
    await _prefs.setString('paired', jsonEncode(paired));
    notifyListeners();
  }

  Future<void> setOnlyPaired(bool v) async {
    onlyPaired = v;
    await _prefs.setBool('onlyPaired', v);
    notifyListeners();
  }

  final _pairIn = StreamController<IncomingPairing>.broadcast();
  /// Pedidos de emparejamiento que llegan (hay que mostrar el código y confirmar).
  Stream<IncomingPairing> get pairingRequests => _pairIn.stream;
  Future<bool> askPairing(IncomingPairing p) {
    _pairIn.add(p);
    return p.decision;
  }

  // ---------- Historial de enviados ----------
  final List<SentItem> sent = [];
  final _sentStore = JsonStore('enviados.json');

  void logSent(Peer to, List<OutFile> files, String result) {
    sent.insert(
      0,
      SentItem(
        toId: to.id,
        toName: to.name,
        toType: to.type,
        label: filesLabel(files),
        size: files.fold(0, (a, f) => a + f.size),
        files: [for (final f in files) {'path': f.path, 'name': f.name, 'rel': f.rel}],
        result: result,
      ),
    );
    if (sent.length > 300) sent.removeRange(300, sent.length);
    _saveSent();
    notifyListeners();
  }

  void removeSent(SentItem it) {
    sent.remove(it);
    _saveSent();
    notifyListeners();
  }

  void clearSent() {
    sent.clear();
    _saveSent();
    notifyListeners();
  }

  void _saveSent() => _sentStore.save(() => [for (final s in sent) s.toJson()]);

  Future<void> _loadSent() async {
    final data = await _sentStore.load();
    if (data is! List) return;
    for (final j in data) {
      try {
        sent.add(SentItem.fromJson(Map<String, dynamic>.from(j as Map)));
      } catch (_) {}
    }
  }

  // ---------- Actualizaciones ----------
  String? latestVersion; // última versión publicada en GitHub (si es más nueva)
  String? latestUrl;

  void setLatest(String version, String url) {
    latestVersion = version;
    latestUrl = url;
    notifyListeners();
  }

  // ---------- Ajustes ----------
  bool autoAccept = false;
  String themeMode = 'dark'; // system | light | dark (oscuro por defecto)
  bool backgroundMode = true; // Android: seguir recibiendo con la app cerrada
  bool keepAwake = true; // Android: mantener la CPU despierta con la pantalla apagada

  /// Android: modo ahorro. En segundo plano no se mantiene despierto el teléfono y se anuncia y consulta mucho menos.
  bool batterySaver = false;
  bool askedBattery = false; // ya se pidió quitar las restricciones de batería
  bool compressMedia = false; // comprimir fotos/videos antes de enviar
  late String defaultSaveDir;

  /// Contenido compartido desde otra app (Android) esperando que elijas destino.
  PendingShare? pendingShare;
  bool shareLoading = false;

  void setShareLoading(bool v) {
    shareLoading = v;
    notifyListeners();
  }

  final _focus = StreamController<void>.broadcast();
  /// Pide traer la ventana al frente (por ejemplo, al usar "Enviar con WiFiDrop").
  Stream<void> get focusRequests => _focus.stream;
  DateTime _lastOpen = DateTime.fromMillisecondsSinceEpoch(0);

  /// Archivos/carpetas abiertos desde Windows (clic derecho o "Enviar a").
  /// Si llegan varios seguidos (selección múltiple), se juntan en un solo envío.
  Future<void> openPaths(List<String> paths) async {
    if (paths.isEmpty) return;
    final files = await expandPaths(paths);
    final now = DateTime.now();
    final prev = pendingShare;
    final merge = prev != null && !prev.isText && now.difference(_lastOpen).inSeconds < 3;
    _lastOpen = now;
    if (files.isNotEmpty) setPendingShare(PendingShare(merge ? [...prev.files, ...files] : files, null));
    _focus.add(null);
  }

  void requestFocus() => _focus.add(null);

  void setPendingShare(PendingShare? p) {
    pendingShare = p;
    shareLoading = false;
    notifyListeners();
  }

  Future<void> init(DeviceType type) async {
    _prefs = await SharedPreferences.getInstance();
    await Aliases.load();
    Aliases.changed.addListener(notifyListeners);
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
    await Profiles.load();
    me = Peer(id: id, name: name, type: type, port: httpPort, version: appVersion, caps: appCaps, av: Profiles.myVersion);
    final def = await _resolveSaveDir();
    defaultSaveDir = def.path;
    saveDir = def;
    final custom = _prefs.getString('saveDir');
    if (custom != null && await _writable(custom)) saveDir = Directory(custom);
    autoAccept = _prefs.getBool('autoAccept') ?? false;
    themeMode = _prefs.getString('themeMode') ?? 'dark';
    backgroundMode = _prefs.getBool('backgroundMode') ?? true;
    keepAwake = _prefs.getBool('keepAwake') ?? true;
    batterySaver = _prefs.getBool('batterySaver') ?? false;
    askedBattery = _prefs.getBool('askedBattery') ?? false;
    manualHosts = _prefs.getStringList('manualHosts') ?? [];
    compressMedia = _prefs.getBool('compressMedia') ?? false;
    captureHotkey = _prefs.getBool('captureHotkey') ?? true;
    captureTarget = _prefs.getString('captureTarget');
    onlyPaired = _prefs.getBool('onlyPaired') ?? false;
    autoClip = _prefs.getBool('autoClip') ?? false;
    allowRemote = _prefs.getBool('allowRemote') ?? false;
    autoUpdate = _prefs.getBool('autoUpdate') ?? false;
    allowFind = _prefs.getBool('allowFind') ?? false;
    allowRemoteClean = _prefs.getBool('allowRemoteClean') ?? true;
    allowPower = _prefs.getBool('allowPower') ?? false;
    closeToTray = _prefs.getBool('closeToTray') ?? true;
    colorTheme = _prefs.getString('colorTheme') ?? 'oceano';
    plainBackground = _prefs.getBool('plainBackground') ?? false;
    final lk = (_prefs.getString('look') ?? '').split('|');
    if (lk.length >= 4) {
      lookPanel = lk[0];
      lookButtons = lk[1];
      lookBg = lk[2];
      lookFont = lk[3];
      lookPreset = lk.length > 4 ? lk[4] : '';
    }
    remoteSpeed = _prefs.getDouble('remoteSpeed') ?? 1.8;
    remoteScroll = _prefs.getDouble('remoteScroll') ?? 1.0;
    remoteInvert = _prefs.getBool('remoteInvert') ?? false;
    forwardNotifs = _prefs.getBool('forwardNotifs') ?? false;
    mutedApps = (_prefs.getStringList('mutedApps') ?? []).toSet();
    try {
      final sa = _prefs.getString('seenNotifApps');
      if (sa != null) seenNotifApps = Map<String, String>.from(jsonDecode(sa) as Map);
    } catch (_) {}
    try {
      final sy = _prefs.getString('syncs');
      if (sy != null) syncs = [for (final m in jsonDecode(sy) as List) Map<String, dynamic>.from(m as Map)];
    } catch (_) {}
    try {
      final sh = _prefs.getString('shares');
      if (sh != null) shares = [for (final m in jsonDecode(sh) as List) Map<String, String>.from(m as Map)];
    } catch (_) {}
    try {
      final t = _prefs.getString('paired');
      if (t != null) {
        paired = {
          for (final e in (jsonDecode(t) as Map).entries) '${e.key}': Map<String, String>.from(e.value as Map),
        };
      }
    } catch (_) {}
    // Emparejamientos «mientras dure la conexión de lejos» que quedaron guardados porque la app se cerró
    // de golpe: se borran al arrancar (si no, parecerían emparejamientos de verdad).
    try {
      final left = _prefs.getStringList('tempPairs') ?? const <String>[];
      if (left.isNotEmpty) {
        paired = {...paired}..removeWhere((k, _) => left.contains(k));
        await _prefs.setString('paired', jsonEncode(paired));
        await _prefs.remove('tempPairs');
      }
    } catch (_) {}
    await _loadHistory();
    voiceDir = Directory('${(await getApplicationSupportDirectory()).path}${Platform.pathSeparator}voz');
    await voiceDir.create(recursive: true);
    await _loadChats();
    await _loadSent();
    await UsageStats.load(this);
    await ClipHistory.load();
  }

  // ---------- Ajustes ----------
  /// Cambia la carpeta de recepción. Devuelve false si no se puede escribir ahí.
  Future<bool> setSaveDir(String path) async {
    if (!await _writable(path)) return false;
    saveDir = Directory(path);
    await _prefs.setString('saveDir', path);
    notifyListeners();
    return true;
  }

  Future<void> resetSaveDir() async {
    saveDir = Directory(defaultSaveDir);
    await _prefs.remove('saveDir');
    notifyListeners();
  }

  Future<void> setThemeMode(String m) async {
    themeMode = m;
    await _prefs.setString('themeMode', m);
    notifyListeners();
  }

  Future<void> setBatterySaver(bool v) async {
    batterySaver = v;
    await _prefs.setBool('batterySaver', v);
    notifyListeners();
  }

  Future<void> setKeepAwake(bool v) async {
    keepAwake = v;
    await _prefs.setBool('keepAwake', v);
    notifyListeners();
  }

  Future<void> setAskedBattery() async {
    askedBattery = true;
    await _prefs.setBool('askedBattery', true);
  }

  Future<void> setBackgroundMode(bool v) async {
    backgroundMode = v;
    await _prefs.setBool('backgroundMode', v);
    notifyListeners();
  }

  Future<void> setCompressMedia(bool v) async {
    compressMedia = v;
    await _prefs.setBool('compressMedia', v);
    notifyListeners();
  }

  Future<void> setAutoAccept(bool v) async {
    autoAccept = v;
    await _prefs.setBool('autoAccept', v);
    notifyListeners();
  }

  static Future<bool> _writable(String path) async {
    try {
      final d = Directory(path);
      await d.create(recursive: true);
      final t = File('${d.path}${Platform.pathSeparator}wifidrop_test.tmp');
      await t.writeAsString('ok');
      await t.delete();
      return true;
    } catch (_) {
      return false;
    }
  }

  // ---------- Chat ----------
  static const _maxPerChat = 500;

  Future<void> _loadChats() async {
    final data = await _chatStore.load();
    if (data is! Map) return;
    try {
      final peersMeta = data['peers'];
      if (peersMeta is Map) {
        peersMeta.forEach((k, v) => chatPeers['$k'] = Map<String, dynamic>.from(v as Map));
      }
      final c = data['chats'];
      if (c is Map) {
        c.forEach((k, v) {
          chats['$k'] = [for (final m in v as List) ChatMessage.fromJson(Map<String, dynamic>.from(m as Map))];
        });
      }
    } catch (_) {}
  }

  void _saveChats() => _chatStore.save(() => {
        'peers': chatPeers,
        'chats': chats.map((k, v) => MapEntry(k, v.map((m) => m.toJson()).toList())),
      });

  List<ChatMessage> chatWith(String id) => chats[id] ?? const [];

  String chatName(String id) => id == 'all'
      ? 'Todos'
      : (peers[id]?.name ?? Aliases.name(id) ?? '${chatPeers[id]?['name'] ?? (id.startsWith('g:') ? 'Grupo' : 'Dispositivo')}');

  /// El nombre propio del otro (sin mi apodo): para lo que se le manda a los demás.
  String realChatName(String id) => peers[id]?.realName ?? '${chatPeers[id]?['name'] ?? 'Dispositivo'}';

  DeviceType? chatType(String id) =>
      id == 'all' ? null : (peers[id]?.type ?? parseType(chatPeers[id]?['type']));

  void _remember(String id) {
    final p = peers[id];
    if (p != null) chatPeers[id] = {'name': p.realName, 'type': p.type.name};
  }

  void _push(String id, ChatMessage m) {
    final list = chats.putIfAbsent(id, () => []);
    list.add(m);
    if (list.length > _maxPerChat) list.removeRange(0, list.length - _maxPerChat);
  }

  /// Mensaje de un chat grupal (llega con los datos del grupo: si no lo conocía, se suma).
  void receiveGroupText(Peer from, String text, Map group, {String? mid, Map<String, dynamic>? reply}) {
    _receiveGroup(from, group, ChatMessage(text, mine: false, from: from.name, id: mid, replyTo: reply));
  }

  void receiveGroupVoice(Peer from, String path, int ms, Map group) =>
      _receiveGroup(from, group, ChatMessage('🎤 Nota de voz', mine: false, from: from.name, audio: path, ms: ms));

  /// Llegó un archivo mandado al grupo: queda en la bandeja y se avisa en el chat del grupo.
  void receiveGroupFileNote(Peer from, String name, Map group, {String? path, int? size}) =>
      _receiveGroup(from, group, ChatMessage('📎 $name', mine: false, from: from.name, file: path, fsize: size));

  void _receiveGroup(Peer from, Map group, ChatMessage msg) {
    final gid = '${group['id']}';
    final key = 'g:$gid';
    Groups.ensure(gid, '${group['name']}', [
      for (final m in (group['members'] as List? ?? const []))
        if ('${(m as Map)['id']}' != me.id) ('${m['id']}', '${m['name']}')
    ]);
    chatPeers[key] = {'name': '${group['name']}', 'type': 'group'};
    _push(key, msg);
    if (openChat != key) {
      chatUnread[key] = (chatUnread[key] ?? 0) + 1;
      // aviso con la "dirección" del chat grupal, para que al tocarlo se abra el grupo
      _textIn.add(Peer.fromJson({'id': key, 'name': '${from.name} · ${group['name']}', 'type': from.type.name}, ip: ''));
    }
    _saveChats();
    notifyListeners();
  }

  /// Mensaje propio en un chat grupal.
  ChatMessage addOutgoingGroup(String gid, String name, String text,
      {Map<String, dynamic>? reply, String? audio, int? ms, String? file, int? fsize}) {
    final key = 'g:$gid';
    chatPeers[key] = {'name': name, 'type': 'group'};
    final m = ChatMessage(text, mine: true, status: MsgStatus.sending, replyTo: reply, audio: audio, ms: ms, file: file, fsize: fsize);
    _push(key, m);
    _saveChats();
    notifyListeners();
    return m;
  }

  void receiveText(Peer from, String text, {String? mid, Map<String, dynamic>? reply}) {
    if (!peers.containsKey(from.id)) chatPeers[from.id] = {'name': from.realName, 'type': from.type.name};
    _remember(from.id);
    _push(from.id, ChatMessage(text, mine: false, id: mid, replyTo: reply));
    if (openChat != from.id) {
      chatUnread[from.id] = (chatUnread[from.id] ?? 0) + 1;
      _textIn.add(from);
    }
    _saveChats();
    notifyListeners();
  }

  /// Lo que se dijo durante un juego en vivo también queda en el chat con esa persona
  /// (sin avisos ni contador de no leídos: ya se vio en la partida).
  void logGameSay(String peerId, String text, {required bool mine}) {
    if (!peers.containsKey(peerId) && !chats.containsKey(peerId)) return; // jugador que no conozco (vino por el anfitrión)
    final p = peers[peerId];
    if (p != null && !chatPeers.containsKey(peerId)) chatPeers[peerId] = {'name': p.realName, 'type': p.type.name};
    _remember(peerId);
    _push(peerId, ChatMessage('🎮 $text', mine: mine, acked: true));
    _saveChats();
    notifyListeners();
  }

  // ---------- Adjuntos del chat ----------
  /// Llegó un archivo adjuntado en el chat: además de la bandeja, se ve en la conversación.
  void receiveChatFile(Peer from, String path, String name, int size) {
    if (!peers.containsKey(from.id)) chatPeers[from.id] = {'name': from.realName, 'type': from.type.name};
    _remember(from.id);
    _push(from.id, ChatMessage('📎 $name', mine: false, file: path, fsize: size));
    if (openChat != from.id) {
      chatUnread[from.id] = (chatUnread[from.id] ?? 0) + 1;
      _textIn.add(from);
    }
    _saveChats();
    notifyListeners();
  }

  ChatMessage addOutgoingFile(String id, String path, String name, int size) {
    _remember(id);
    final m = ChatMessage('📎 $name', mine: true, status: MsgStatus.sending, file: path, fsize: size);
    _push(id, m);
    _saveChats();
    notifyListeners();
    return m;
  }

  // ---------- Notas de voz ----------
  late Directory voiceDir;

  void receiveVoice(Peer from, String path, int ms) {
    if (!peers.containsKey(from.id)) chatPeers[from.id] = {'name': from.realName, 'type': from.type.name};
    _remember(from.id);
    _push(from.id, ChatMessage('🎤 Nota de voz', mine: false, audio: path, ms: ms));
    if (openChat != from.id) {
      chatUnread[from.id] = (chatUnread[from.id] ?? 0) + 1;
      _textIn.add(from);
    }
    _saveChats();
    notifyListeners();
  }

  ChatMessage addOutgoingVoice(String id, String path, int ms) {
    _remember(id);
    final m = ChatMessage('🎤 Nota de voz', mine: true, status: MsgStatus.sending, audio: path, ms: ms);
    _push(id, m);
    _saveChats();
    notifyListeners();
    return m;
  }

  // ---------- Juegos en el chat ----------
  ChatMessage addOutgoingGame(String id, Map<String, dynamic> game, {String? mid}) {
    _remember(id);
    final g = Game.fromJson(game);
    if (g.ensureSecret()) game = g.toJson();
    final m = ChatMessage('🎮 ${Game.names[game['type']] ?? 'Juego'}',
        mine: true, game: game, id: mid);
    _push(id, m);
    _saveChats();
    notifyListeners();
    return m;
  }

  void updateGame(ChatMessage m, Map<String, dynamic> game) {
    m.game = game;
    _saveChats();
    notifyListeners();
  }

  /// Jugada (o partida nueva) que llega del otro equipo.
  void receiveGame(Peer from, String mid, Map<String, dynamic> game) {
    _remember(from.id);
    if (!peers.containsKey(from.id)) chatPeers[from.id] = {'name': from.realName, 'type': from.type.name};
    final list = chats[from.id];
    final existing = list?.where((x) => x.id == mid).firstOrNull;
    game = Game.wire(game); // un secreto ajeno nunca se acepta
    ChatMessage target;
    if (existing != null) {
      final seq = (game['seq'] as num?)?.toInt() ?? 0;
      if (game['type'] == 'ppt' && existing.game != null) {
        // los dos eligen a la vez: juntar las dos elecciones
        final merged = Game.fromJson(existing.game!)..mergeFrom(Game.fromJson(game));
        existing.game = merged.toJson();
      } else {
        if (seq <= ((existing.game?['seq'] as num?)?.toInt() ?? -1)) return; // jugada vieja repetida
        final sec = existing.game?['sec'];
        existing.game = {...game, if (sec != null) 'sec': sec}; // mi secreto queda
      }
      target = existing;
    } else {
      target = ChatMessage('🎮 ${Game.names[game['type']] ?? 'Juego'}', mine: false, id: mid, game: game);
      _push(from.id, target);
      final re = (game['x'] as Map?)?['re'];
      if (re is String && re.isNotEmpty) {
        _rematchIn.add((from.id, mid, re));
      } else {
        _inviteIn.add((from.id, mid));
      }
    }
    // flota propia nueva y respuesta automática a disparos / letras
    final g = Game.fromJson(target.game!);
    final made = g.ensureSecret();
    if (g.resolve(me.id)) {
      target.game = g.toJson();
      _gameOut.add((from.id, target));
    } else if (made) {
      target.game = g.toJson();
    }
    if (openChat != from.id) {
      chatUnread[from.id] = (chatUnread[from.id] ?? 0) + 1;
      _textIn.add(from);
    }
    _saveChats();
    notifyListeners();
  }

  /// Reacción de otro equipo a un mensaje (vacío = la quitó).
  void receiveReaction(Peer from, String mid, String emoji, String? groupId) {
    final key = groupId != null ? 'g:$groupId' : from.id;
    final m = chats[key]?.where((x) => x.id == mid).firstOrNull;
    if (m == null) return;
    emoji.isEmpty ? m.reactions.remove(from.name) : m.reactions[from.name] = emoji;
    _saveChats();
    notifyListeners();
  }

  /// Mi reacción (devuelve el emoji que quedó: vacío si la saqué).
  String react(ChatMessage m, String emoji) {
    final now = m.reactions['me'] == emoji ? '' : emoji;
    now.isEmpty ? m.reactions.remove('me') : m.reactions['me'] = now;
    _saveChats();
    notifyListeners();
    return now;
  }

  /// Otro equipo avisa algo sobre mensajes: que los leyó, que borró uno suyo o que lo editó.
  void receiveMsgOp(Peer from, Map<String, dynamic> body) {
    final g = body['group'];
    final key = g is Map ? 'g:${g['id']}' : from.id;
    final op = '${body['op']}';
    if (op == 'typing') {
      // «está escribiendo»: no se guarda, dura unos segundos
      typing[key] = (DateTime.now(), from.name);
      notifyListeners();
      return;
    }
    final list = chats[key];
    if (list == null) return;
    if (op == 'read') {
      final ids = {for (final x in (body['mids'] as List? ?? const [])) '$x'};
      for (final m in list) {
        if (!m.mine || !ids.contains(m.id)) continue;
        if (g is Map) {
          m.readBy[from.id] = from.name;
        } else {
          m.read = true;
        }
      }
    } else {
      // borrar y editar: solo sobre mensajes que NO son míos (los suyos)
      final m = list.where((x) => x.id == '${body['mid']}' && !x.mine).firstOrNull;
      if (m == null) return;
      if (op == 'del') {
        list.remove(m);
      } else if (op == 'edit' && '${body['text'] ?? ''}'.trim().isNotEmpty && !m.isVoice && m.file == null && m.game == null) {
        m.text = '${body['text']}';
        m.edited = true;
      } else {
        return;
      }
    }
    _saveChats();
    notifyListeners();
  }

  void editMessage(ChatMessage m, String text) {
    m.text = text;
    m.edited = true;
    _saveChats();
    notifyListeners();
  }

  /// Ya le avisé al otro que leí estos.
  void markAcked(Iterable<ChatMessage> ms, {String? to}) {
    for (final m in ms) {
      to == null ? m.acked = true : m.ackTo.add(to);
    }
    _saveChats();
  }

  void setPinned(ChatMessage m, bool v) {
    m.pinned = v;
    _saveChats();
    notifyListeners();
  }

  ChatMessage addOutgoing(String id, String text, {Map<String, dynamic>? reply}) {
    _remember(id);
    final m = ChatMessage(text, mine: true, status: MsgStatus.sending, replyTo: reply);
    _push(id, m);
    _saveChats();
    notifyListeners();
    return m;
  }

  void setMsgStatus(ChatMessage m, MsgStatus s) {
    m.status = s;
    _saveChats();
    notifyListeners();
  }

  void deleteMessage(String id, ChatMessage m) {
    chats[id]?.remove(m);
    if (m.audio != null) File(m.audio!).delete().catchError((_) => File(m.audio!));
    _saveChats();
    notifyListeners();
  }

  /// Cambió mi foto de perfil: se anuncia la versión nueva.
  void myPhotoChanged() {
    me.av = Profiles.myVersion;
    notifyListeners();
  }

  /// Marca como leído un chat (por ejemplo, al entrar a jugar desde el aviso).
  void markChatRead(String id) {
    if (chatUnread.remove(id) != null) notifyListeners();
  }

  void clearChat(String id) {
    chats.remove(id);
    chatUnread.remove(id);
    _saveChats();
    notifyListeners();
  }

  void setOpenChat(String? id) {
    openChat = id;
    if (id != null) chatUnread.remove(id);
    // se llama al abrir la pantalla (en plena construcción): avisar después, no durante
    Future.microtask(notifyListeners);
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
    if (!p.web) unawaited(Profiles.sync(p.id, p.av));
    if (old == null) {
      peers[p.id] = p;
      notifyListeners();
      return true;
    }
    final changed = old.realName != p.realName ||
        old.ip != p.ip ||
        old.type != p.type ||
        old.port != p.port ||
        old.web != p.web ||
        old.version != p.version ||
        old.caps.length != p.caps.length ||
        old.fp != p.fp;
    old
      ..realName = p.realName
      ..ip = p.ip
      ..type = p.type
      ..port = p.port
      ..web = p.web
      ..version = p.version
      ..caps = p.caps
      ..tlsPort = p.tlsPort
      ..fp = p.fp
      ..av = p.av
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

  // ---------- Transferencias ----------
  DateTime _lastNotify = DateTime.fromMillisecondsSinceEpoch(0);

  Transfer startTransfer(Peer p,
      {required String id,
      required bool sending,
      required int total,
      required String label,
      int files = 1,
      bool waiting = false}) {
    final t = Transfer(id, p, sending: sending, total: total, label: label, files: files, waiting: waiting);
    transfers.add(t);
    notifyListeners();
    return t;
  }

  /// Pone una transferencia en espera (por ejemplo "Reconectando…") o la reactiva.
  void setTransferWaiting(Transfer t, bool waiting, [String? text]) {
    t.waiting = waiting;
    if (text != null) t.waitingText = text;
    notifyListeners();
  }

  void setWaitingText(Transfer t, String text) {
    t.waitingText = text;
    notifyListeners();
  }

  void transferAccepted(Transfer t) {
    t.waiting = false;
    t._lastT = DateTime.now();
    notifyListeners();
  }

  void updateTransfer(Transfer t, int bytes) {
    t._update(bytes);
    final now = DateTime.now();
    if (now.difference(_lastNotify).inMilliseconds > 100 || bytes >= t.total) {
      _lastNotify = now;
      notifyListeners();
    }
  }

  void cancelTransfer(Transfer t, {bool notifyPeer = true}) {
    if (t.cancelled) return;
    t.cancelled = true;
    try {
      t.onCancel?.call(notifyPeer);
    } catch (_) {}
    endTransfer(t);
  }

  void endTransfer(Transfer t) {
    transfers.remove(t);
    notifyListeners();
  }

  // ---------- Recepción ----------
  Future<bool> askIncoming(IncomingRequest r) {
    _incoming.add(r);
    return r.decision;
  }

  void addInbox(InboxItem item) {
    if (item.path != null) UsageStats.recordReceived(item.from, item.size, 1);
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
