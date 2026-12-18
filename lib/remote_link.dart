import 'dart:async';
import 'far_trust.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as c;
import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import 'error_log.dart';
import 'live_room.dart';
import 'main.dart';
import 'security.dart';
import 'state.dart';
import 'calls.dart';
import 'tunnel.dart';

/// Datos de los servicios de internet que usa la conexión desde otro lugar.
class RemoteConfig {
  static const apiKey = 'AIzaSyCMt5FfkNDEzdIBrwwOajSbRmT6O_4ozto';
  static const dbUrl = 'https://wifidrop-remoto-default-rtdb.firebaseio.com';
  /// Servicio propio en Cloudflare (relevo y link de invitación). Vacío = todavía no está.
  static const worker = '';
  static const appKey = 'm3OLI05q5qQqs-RbQBVksVk9PmURK83W';
  static bool get ready => apiKey.isNotEmpty && dbUrl.isNotEmpty;
}

/// Lo mínimo de Firebase por internet (sin instalar nada): entrar anónimo y leer/escribir.
class FireLite {
  static String? _token, _uid, _refresh;
  static DateTime _exp = DateTime(2000);
  static String? get uid => _uid;
  static Future<bool> signIn() => _auth();

  static Future<Map<String, dynamic>?> _post(String url, Map<String, dynamic> body) async {
    final http = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final req = await http.postUrl(Uri.parse(url));
      req.headers.contentType = ContentType.json;
      req.add(utf8.encode(jsonEncode(body)));
      final res = await req.close().timeout(const Duration(seconds: 15));
      final txt = await utf8.decodeStream(res);
      if (res.statusCode != 200) return null;
      return jsonDecode(txt) as Map<String, dynamic>;
    } catch (_) {
      return null;
    } finally {
      http.close();
    }
  }

  static Future<bool> _auth() async {
    if (_token != null && DateTime.now().isBefore(_exp)) return true;
    Map<String, dynamic>? j;
    if (_refresh != null) {
      j = await _post('https://securetoken.googleapis.com/v1/token?key=${RemoteConfig.apiKey}', {'grant_type': 'refresh_token', 'refresh_token': _refresh});
      if (j != null) {
        _token = '${j['id_token']}';
        _refresh = '${j['refresh_token']}';
        _uid = '${j['user_id']}';
      }
    }
    if (j == null) {
      j = await _post('https://identitytoolkit.googleapis.com/v1/accounts:signUp?key=${RemoteConfig.apiKey}', {'returnSecureToken': true});
      if (j == null) return false;
      _token = '${j['idToken']}';
      _refresh = '${j['refreshToken']}';
      _uid = '${j['localId']}';
    }
    _exp = DateTime.now().add(const Duration(minutes: 50));
    return true;
  }

  static Future<(int, dynamic)> _call(String method, String path, [Object? body]) async {
    if (!await _auth()) return (0, null);
    final http = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final req = await http.openUrl(method, Uri.parse('${RemoteConfig.dbUrl}/$path.json?auth=$_token'));
      if (body != null) {
        req.headers.contentType = ContentType.json;
        req.add(utf8.encode(jsonEncode(body)));
      }
      final res = await req.close().timeout(const Duration(seconds: 15));
      final txt = await utf8.decodeStream(res);
      return (res.statusCode, txt.isEmpty ? null : jsonDecode(txt));
    } catch (_) {
      return (0, null);
    } finally {
      http.close();
    }
  }

  static Future<dynamic> get(String path) async => (await _call('GET', path)).$2;
  static Future<bool> put(String path, Object value) async => (await _call('PUT', path, value)).$1 == 200;
  static Future<bool> delete(String path) async => (await _call('DELETE', path)).$1 == 200;
}

/// Un canal de datos WebRTC visto como caño para el túnel.
class DataChannelLink implements TunnelLink {
  final RTCDataChannel dc;
  final _in = StreamController<Uint8List>();
  DataChannelLink(this.dc) {
    dc.onMessage = (m) {
      if (m.isBinary && !_in.isClosed) _in.add(m.binary);
    };
    dc.onDataChannelState = (st) {
      if (st == RTCDataChannelState.RTCDataChannelClosed && !_in.isClosed) _in.close();
    };
  }

  @override
  Stream<Uint8List> get messages => _in.stream;

  @override
  Future<void> send(Uint8List data) async {
    // no llenar la memoria: si hay mucho esperando para salir, se espera un poco
    var waits = 0;
    while ((dc.bufferedAmount ?? 0) > (1 << 20) && waits < 3000) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
      waits++;
    }
    await dc.send(RTCDataChannelMessage.fromBinary(data));
  }

  @override
  Future<void> close() async {
    try {
      await dc.close();
    } catch (_) {}
    if (!_in.isClosed) await _in.close();
  }
}

/// Una conexión activa con un equipo de otro lugar.
class RemoteSession {
  final bool host; // true = este equipo mandó la invitación
  final RTCPeerConnection pc;
  final Tunnel tunnel;
  String peerId = '', peerName = '';
  bool tempPaired = false;
  /// Clave de ESTA conexión (la arma el que la abrió y viaja por el canal cifrado). Con ella se firman
  /// las señales que van por el túnel, tengan o no los equipos un emparejamiento viejo guardado.
  String? sessionKey;
  String? myPairKey;
  String? pendingSecret; // clave propuesta para recordarse (equipo de confianza)
  bool gotHello = false;
  int idleMinutes; // 0 = sin límite
  DateTime lastActivity = DateTime.now();
  /// La confianza se propuso sola (por la invitación), sin preguntar.
  bool autoTrust = false;
  /// Conectado solo para llamarse: el otro no puede ver archivos, chatear ni nada más hasta que se acepte.
  bool limited = false;
  bool tlsOn = false;
  /// Segundos que quedan (lo calcula el que invitó y se lo pasa al otro). null = sin límite.
  int? left;
  Timer? _tick;
  RemoteSession({required this.host, required this.pc, required this.tunnel, required this.idleMinutes});
}

/// Invitar y unirse desde otro lugar, y las conexiones activas.
class RemoteSessions {
  static final List<RemoteSession> active = [];
  /// Cambia cuando cambia algo de las conexiones (para la pantalla).
  static final ValueNotifier<int> changed = ValueNotifier(0);

  /// Pedidos automáticos que no cuentan como «actividad en conjunto».
  static const quiet = {'/api/notes', '/api/hello', '/api/ping', '/api/status', '/api/notif', '/api/clip'};

  static const _alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

  static String _hash(String code, String key) => c.sha256.convert(utf8.encode('${code.toUpperCase().replaceAll('-', '')}|$key')).toString();

  static RemoteSession? of(String peerId) => active.where((s) => s.peerId == peerId).firstOrNull;
  static String sessionKeyOf(String peerId) => of(peerId)?.sessionKey ?? '';

  /// El mismo equipo, pero alcanzado por la conexión de lejos (si hay una abierta con él).
  static Peer? tunnelPeer(String peerId) {
    final s = of(peerId);
    final p = appState.peers[peerId];
    if (s == null || p == null) return null;
    return Peer(
      id: p.id,
      name: p.realName,
      type: p.type,
      ip: '127.0.0.1',
      port: s.tunnel.localPortFor(0),
      tlsPort: s.tlsOn ? s.tunnel.localPortFor(1) : 0,
      version: p.version,
      caps: p.caps,
      fp: p.fp,
      av: p.av,
    );
  }

  /// Saca el código de un texto pegado (link o mensaje completo).
  static String? codeFrom(String text) {
    final m = RegExp(r'\b([A-HJ-NP-Z2-9]{4})-?([A-HJ-NP-Z2-9]{4})\b').firstMatch(text.toUpperCase());
    return m == null ? null : '${m.group(1)}-${m.group(2)}';
  }

  static String? keyFrom(String text) => RegExp(r'\b(\d{6})\b').firstMatch(text)?.group(1);

  static Future<Map<String, dynamic>> _iceConfig() async {
    final servers = <Map<String, dynamic>>[
      {'urls': ['stun:stun.cloudflare.com:3478', 'stun:stun.l.google.com:19302']},
    ];
    if (RemoteConfig.worker.isNotEmpty) {
      final http = HttpClient()..connectionTimeout = const Duration(seconds: 8);
      try {
        final req = await http.postUrl(Uri.parse('${RemoteConfig.worker}/turn'));
        req.headers.set('x-wifidrop', RemoteConfig.appKey);
        final res = await req.close().timeout(const Duration(seconds: 10));
        final j = jsonDecode(await utf8.decodeStream(res));
        if (res.statusCode < 300 && j is Map && j['iceServers'] is List) {
          servers
            ..clear()
            ..addAll([for (final s in j['iceServers'] as List) Map<String, dynamic>.from(s as Map)]);
        }
      } catch (_) {
      } finally {
        http.close();
      }
    }
    return {'iceServers': servers, 'sdpSemantics': 'unified-plan'};
  }

  /// Espera a que se junten todas las formas de llegar a este equipo (o un rato) y devuelve la descripción.
  static Future<RTCSessionDescription?> _gathered(RTCPeerConnection pc) async {
    final done = Completer<void>();
    pc.onIceGatheringState = (st) {
      if (st == RTCIceGatheringState.RTCIceGatheringStateComplete && !done.isCompleted) done.complete();
    };
    await done.future.timeout(const Duration(seconds: 5), onTimeout: () {});
    return pc.getLocalDescription();
  }

  // para «equipos de confianza» (far_trust.dart)
  static Future<Map<String, dynamic>> iceConfig() => _iceConfig();
  static Future<RTCSessionDescription?> gathered(RTCPeerConnection pc) => _gathered(pc);
  static Future<void> whenOpen(RTCDataChannel dc) => _whenOpen(dc);
  static Future<RemoteSession> startSession(bool host, RTCPeerConnection pc, RTCDataChannel dc, int idleMinutes, {DataChannelLink? link, bool limited = false}) async {
    await _start(host, pc, dc, idleMinutes, link: link, limited: limited);
    return active.last;
  }

  // ---------------- invitar ----------------

  /// Crea una invitación. Devuelve (código, clave) y queda esperando a que el otro se una.
  /// [onStatus] cuenta qué está pasando; [cancel] la corta.
  static Future<(String, String)?> invite({
    required int idleMinutes,
    required void Function(String) onStatus,
    required Future<void> cancel,
  }) async {
    final r = Random.secure();
    final raw = List.generate(8, (_) => _alphabet[r.nextInt(_alphabet.length)]).join();
    final code = '${raw.substring(0, 4)}-${raw.substring(4)}';
    final key = List.generate(6, (_) => r.nextInt(10)).join();
    final id = _hash(code, key);
    final me = appState.me;
    if (!await FireLite.signIn()) return null;
    final ok = await FireLite.put('invites/$id/host', {
      'uid': FireLite.uid,
      'name': me.name,
      'type': me.type.name,
      'at': DateTime.now().millisecondsSinceEpoch,
    });
    if (!ok) return null;
    unawaited(_waitGuest(id, idleMinutes, onStatus, cancel));
    return (code, key);
  }

  static Future<void> _waitGuest(String id, int idleMinutes, void Function(String) onStatus, Future<void> cancel) async {
    var cancelled = false;
    unawaited(cancel.then((_) => cancelled = true));
    final until = DateTime.now().add(const Duration(minutes: 30));
    onStatus('Esperando que la otra persona se una…');
    Map? guest;
    while (!cancelled && DateTime.now().isBefore(until)) {
      final g = await FireLite.get('invites/$id/guest');
      if (g is Map && g['offer'] is Map) {
        guest = g;
        break;
      }
      await Future<void>.delayed(const Duration(seconds: 2));
    }
    if (guest == null) {
      await FireLite.delete('invites/$id');
      onStatus(cancelled ? 'Invitación cancelada' : 'La invitación venció sin que nadie se una');
      return;
    }
    onStatus('${guest['name'] ?? 'Alguien'} se está conectando…');
    try {
      final pc = await createPeerConnection(await _iceConfig());
      final dcReady = Completer<RTCDataChannel>();
      DataChannelLink? link;
      pc.onDataChannel = (dc) {
        link ??= DataChannelLink(dc); // escuchar desde ya: lo primero que manda el otro no se pierde
        if (!dcReady.isCompleted) dcReady.complete(dc);
      };
      final offer = guest['offer'] as Map;
      await pc.setRemoteDescription(RTCSessionDescription('${offer['sdp']}', '${offer['type']}'));
      await pc.setLocalDescription(await pc.createAnswer({}));
      final answer = await _gathered(pc);
      final host = await FireLite.get('invites/$id/host');
      await FireLite.put('invites/$id/host', {...(host is Map ? Map<String, dynamic>.from(host) : {}), 'answer': {'sdp': answer?.sdp, 'type': answer?.type}});
      final dc = await dcReady.future.timeout(const Duration(seconds: 40));
      await _whenOpen(dc);
      await _start(true, pc, dc, idleMinutes, link: link);
      unawaited(FireLite.delete('invites/$id'));
      onStatus('✓ Conectado con ${guest['name'] ?? 'el otro equipo'}');
    } catch (_) {
      await FireLite.delete('invites/$id');
      onStatus('No se pudo conectar. Puede ser la red de alguno de los dos: probá de nuevo.');
    }
  }

  // ---------------- unirse ----------------

  /// Se une con el código y la clave. Devuelve null si salió bien, o el motivo si no.
  static Future<String?> join(String code, String key, void Function(String) onStatus) async {
    final id = _hash(code, key);
    onStatus('Buscando la invitación…');
    final host = await FireLite.get('invites/$id/host');
    if (host is! Map) return 'El código o la clave no son correctos, o la invitación ya venció.';
    onStatus('Conectando con ${host['name']}…');
    try {
      final pc = await createPeerConnection(await _iceConfig());
      final dc = await pc.createDataChannel('wifidrop', RTCDataChannelInit()..ordered = true);
      final link = DataChannelLink(dc);
      await pc.setLocalDescription(await pc.createOffer({}));
      final offer = await _gathered(pc);
      final me = appState.me;
      await FireLite.signIn();
      if (!await FireLite.put('invites/$id/guest', {'uid': FireLite.uid ?? '', 'name': me.name, 'offer': {'sdp': offer?.sdp, 'type': offer?.type}})) {
        await pc.close();
        return 'No se pudo hablar con el servicio de invitaciones. ¿Hay internet?';
      }
      Map? answer;
      for (var i = 0; i < 40 && answer == null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 1500));
        final h = await FireLite.get('invites/$id/host');
        if (h is Map && h['answer'] is Map) answer = h['answer'] as Map;
      }
      if (answer == null) {
        await pc.close();
        return 'El otro equipo no respondió. ¿Tiene WiFiDrop abierto?';
      }
      await pc.setRemoteDescription(RTCSessionDescription('${answer['sdp']}', '${answer['type']}'));
      await _whenOpen(dc);
      await _start(false, pc, dc, 60, link: link);
      return null;
    } catch (_) {
      return 'No se pudo conectar. Puede ser la red de alguno de los dos: probá de nuevo.';
    }
  }

  static Future<void> _whenOpen(RTCDataChannel dc) async {
    if (dc.state == RTCDataChannelState.RTCDataChannelOpen) return;
    final open = Completer<void>();
    final prev = dc.onDataChannelState;
    dc.onDataChannelState = (st) {
      prev?.call(st);
      if (st == RTCDataChannelState.RTCDataChannelOpen && !open.isCompleted) open.complete();
    };
    await open.future.timeout(const Duration(seconds: 30));
  }

  // ---------------- la conexión en marcha ----------------

  static Future<void> _start(bool host, RTCPeerConnection pc, RTCDataChannel dc, int idleMinutes, {DataChannelLink? link, bool limited = false}) async {
    final me = appState.me;
    final tunnel = Tunnel(link ?? DataChannelLink(dc), targets: [me.port, me.tlsPort], remoteTargets: 2, initiator: !host);
    await tunnel.start();
    final s = RemoteSession(host: host, pc: pc, tunnel: tunnel, idleMinutes: idleMinutes)..limited = limited;
    active.add(s);
    final pairKey = host ? base64Url.encode(List.generate(24, (_) => Random.secure().nextInt(256))) : null;
    s.myPairKey = pairKey;
    tunnel.controls.listen((m) => _onControl(s, m));
    final hello = {
      'hello': me.toJson(),
      'fp': Security.fingerprint,
      if (pairKey != null) 'pairKey': pairKey,
      if (host) 'idle': idleMinutes,
    };
    await tunnel.sendControl(hello);
    // por las dudas, se repite hasta saber del otro (si el primero se perdió, el otro no nos vería)
    unawaited(() async {
      for (var i = 0; i < 20 && active.contains(s) && !s.gotHello; i++) {
        await Future<void>.delayed(const Duration(seconds: 2));
        if (active.contains(s) && !s.gotHello) await tunnel.sendControl({...hello, 'again': true});
      }
    }());
    pc.onConnectionState = (st) {
      if (st == RTCPeerConnectionState.RTCPeerConnectionStateFailed || st == RTCPeerConnectionState.RTCPeerConnectionStateClosed) end(s);
    };
    unawaited(tunnel.closed.future.then((_) => end(s)));
    s._tick = Timer.periodic(const Duration(seconds: 1), (_) => _onTick(s));
    changed.value++;
  }

  static Future<void> _onControl(RemoteSession s, Map<String, dynamic> m) async {
    if (m['hello'] is Map) {
      final first = !s.gotHello;
      s.gotHello = true;
      // si el otro repite su saludo porque no supo de nosotros, le contestamos
      if (m['again'] == true || first) {
        if (m['again'] == true) {
          await s.tunnel.sendControl({
            'hello': appState.me.toJson(),
            'fp': Security.fingerprint,
            if (s.myPairKey != null) 'pairKey': s.myPairKey,
            if (s.host) 'idle': s.idleMinutes,
          });
        }
      }
      final h = Map<String, dynamic>.from(m['hello'] as Map);
      final id = '${h['id']}';
      s.peerId = id;
      s.peerName = '${h['name']}';
      if (first) Trace.add('lejos', 'se presentó ${h['name']}: versión ${h['ver']}, canal cifrado ${((h['tls'] as num?) ?? 0) > 0 ? 'sí' : 'NO'}${s.limited ? ', solo llamadas' : ''}');
      if (FarTrust.isBlocked(id)) {
        // un contacto bloqueado no entra, ni con un código
        await end(s);
        return;
      }
      final tls = (h['tls'] as num?)?.toInt() ?? 0;
      s.tlsOn = tls > 0;
      final seenHere = appState.peers[id]?.lanAt;
      // si en este momento se lo ve en la misma red, se sigue usando la red local (es más rápida)
      final onLan = seenHere != null && DateTime.now().difference(seenHere).inSeconds <= 12;
      final p = onLan ? appState.peers[id]! : Peer(
        id: id,
        name: s.peerName,
        type: parseType(h['type']),
        ip: '127.0.0.1',
        port: s.tunnel.localPortFor(0),
        tlsPort: tls > 0 ? s.tunnel.localPortFor(1) : 0,
        version: h['ver'] as String?,
        caps: [for (final x in (h['caps'] as List? ?? const [])) '$x'],
        fp: m['fp'] as String?,
        av: h['av'] is String ? h['av'] as String : null,
      );
      if (!onLan) appState.upsertPeer(p);
      // emparejados mientras dure la conexión (la clave viaja cifrada por el canal)
      final key = (m['pairKey'] as String?) ?? s.myPairKey;
      s.sessionKey = key;
      final had = appState.isTrusted(id);
      // (un equipo sin canal cifrado no manda huella: igual queda emparejado mientras dure la conexión)
      if (key != null && !had) {
        s.tempPaired = true;
        await appState.markTempPair(id, true);
        await appState.setPaired(id, m['fp'] is String ? m['fp'] as String : '', key, s.peerName);
      }
      if (first) Trace.add('lejos', 'clave con ${s.peerName}: ${key == null ? 'NO llegó' : had ? 'la de esta conexión (había otra guardada de antes)' : 'la de esta conexión'}');
      if (m['idle'] is num) s.idleMinutes = (m['idle'] as num).toInt();
      changed.value++;
      if (first) unawaited(FarTrust.touched(id));
      // el que invitó deja al otro como contacto: desde ahora se llaman directo, sin código
      if (first && s.host && !FarTrust.isTrusted(id)) unawaited(FarTrust.propose(s, auto: true));
    }
    if (m['touch'] == true) s.lastActivity = DateTime.now();
    if (m.containsKey('left')) {
      s.left = (m['left'] as num?)?.toInt();
      s.idleMinutes = (m['idle'] as num?)?.toInt() ?? s.idleMinutes;
      changed.value++;
    }
    if (m['bye'] == true) end(s, notify: false);
    if (m.containsKey('trust') || m.containsKey('trustOk') || m.containsKey('full')) await FarTrust.onControl(s, m);
  }

  static void _onTick(RemoteSession s) {
    // que el equipo no desaparezca de la lista (no lo ve la búsqueda de la red)
    final p = appState.peers[s.peerId];
    if (p != null) {
      p.lastSeen = DateTime.now();
      // Estaba en esta misma red y dejó de verse acá (por ejemplo, apagó el WiFi):
      // se lo vuelve a alcanzar por la conexión de lejos, que sigue abierta.
      final lan = p.lanAt;
      // (los que se alcanzan por su dirección sabida, sin anuncio de red, se confirman más espaciado)
      if (p.ip != '127.0.0.1' && (lan == null || DateTime.now().difference(lan).inSeconds > (appState.autoHosts.containsKey(p.id) ? 45 : 12))) {
        p
          ..ip = '127.0.0.1'
          ..port = s.tunnel.localPortFor(0)
          ..tlsPort = s.tlsOn ? s.tunnel.localPortFor(1) : 0
          ..lanAt = null;
        appState.refresh();
      }
    }
    if (!s.host) return;
    if (s.idleMinutes <= 0) {
      s.left = null;
    } else {
      final passed = DateTime.now().difference(s.lastActivity).inSeconds;
      s.left = max(0, s.idleMinutes * 60 - passed);
    }
    if (DateTime.now().second % 5 == 0 || s.left == 0) {
      s.tunnel.sendControl({'left': s.left, 'idle': s.idleMinutes});
    }
    changed.value++;
    // en plena llamada con ese equipo no se corta: se corta cuando la llamada termina
    final c = Calls.current;
    final inCall = c != null && c.endedReason == null && (c.host == s.peerId || c.invited.contains(s.peerId) || c.pcs.containsKey(s.peerId));
    // ni en medio de una partida en vivo con ese equipo
    final inGame = LiveRoom.active.value?.others.contains(s.peerId) ?? false;
    if (s.left == 0 && !inCall && !inGame) end(s);
  }

  static const _callOnlyPaths = {'/api/call', '/api/hello', '/api/ping', '/api/avatar', '/api/watchpage'};

  /// ¿Hay que rechazar este pedido que llegó por un túnel? (conexión solo para llamadas)
  static bool limitedBlocks(String? verifiedId, String path, {required bool viaTunnel}) {
    if (active.isEmpty || _callOnlyPaths.contains(path) || path.startsWith('/api/local/')) return false;
    if (verifiedId != null) {
      // el permiso prestado (solo para llamar) no da acceso a lo demás, llegue por donde llegue;
      // si ya estaban emparejados de antes, por la red local conservan lo de siempre
      final s = of(verifiedId);
      return s != null && s.limited && (viaTunnel || s.tempPaired);
    }
    // sin firma no se sabe de cuál túnel vino: si hay alguno limitado, no pasa
    return viaTunnel && active.any((s) => s.limited);
  }

  /// Actividad de un contacto de lejos que llegó por la red local.
  static void touchPeer(String id, String path) {
    final s = of(id);
    if (s == null || quiet.contains(path)) return;
    s.lastActivity = DateTime.now();
    if (!s.host) s.tunnel.sendControl({'touch': true});
  }

  /// Llamado por el servidor cuando llega un pedido por el túnel.
  static void touch(String path) {
    if (quiet.contains(path) || active.isEmpty) return;
    for (final s in active) {
      s.lastActivity = DateTime.now();
      if (!s.host) s.tunnel.sendControl({'touch': true});
    }
  }

  /// El que invitó cambia el tiempo sin actividad (0 = sin límite).
  static void setIdle(RemoteSession s, int minutes) {
    s.idleMinutes = minutes;
    s.lastActivity = DateTime.now();
    _onTick(s);
    s.tunnel.sendControl({'left': s.left, 'idle': minutes});
  }

  static Future<void> end(RemoteSession s, {bool notify = true}) async {
    if (!active.remove(s)) return;
    Trace.add('lejos', 'se cerró la conexión con ${s.peerName.isEmpty ? '(sin presentarse)' : s.peerName}${notify ? '' : ' (la cerró el otro)'}');
    s._tick?.cancel();
    if (notify) {
      try {
        await s.tunnel.sendControl({'bye': true}).timeout(const Duration(seconds: 2));
      } catch (_) {}
    }
    await s.tunnel.close();
    try {
      await s.pc.close();
    } catch (_) {}
    if (s.peerId.isNotEmpty) {
      // si ahora está en esta misma red, sigue en la lista (como un equipo más de la red)
      final p = appState.peers[s.peerId];
      final lan = p?.lanAt;
      final onLan = p != null && p.ip != '127.0.0.1' && lan != null && DateTime.now().difference(lan).inSeconds <= 15;
      if (!onLan) appState.peers.remove(s.peerId);
      if (s.tempPaired) {
        await appState.removeTrusted(s.peerId);
        await appState.markTempPair(s.peerId, false);
      }
      appState.refresh();
    }
    changed.value++;
  }
}
