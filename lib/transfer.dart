import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;

import 'net_util.dart';
import 'state.dart';

/// Archivo a enviar. [rel] es la ruta relativa cuando viene de una carpeta ("Fotos/2024/a.jpg").
class OutFile {
  final String path;
  final String name;
  final int size;
  final String? rel;
  OutFile(this.path, this.name, this.size, {this.rel});

  static Future<OutFile> fromPath(String path, {String? name}) async {
    final f = File(path);
    final n = name ?? path.split(RegExp(r'[\\/]')).last;
    return OutFile(path, n, await f.length());
  }
}

/// Convierte rutas (archivos y/o carpetas) en la lista de archivos a enviar.
/// Las carpetas se recorren completas y conservan su estructura.
Future<List<OutFile>> expandPaths(List<String> paths) async {
  final out = <OutFile>[];
  final sep = RegExp(r'[\\/]');
  for (final raw in paths) {
    final path = raw.replaceAll(RegExp(r'[\\/]+$'), '');
    try {
      final type = await FileSystemEntity.type(path);
      if (type == FileSystemEntityType.file) {
        out.add(await OutFile.fromPath(path));
      } else if (type == FileSystemEntityType.directory) {
        final root = path.split(sep).last;
        await for (final e in Directory(path).list(recursive: true, followLinks: false)) {
          if (e is! File) continue;
          final sub = e.path.substring(path.length).replaceAll(RegExp(r'^[\\/]+'), '').replaceAll('\\', '/');
          out.add(OutFile(e.path, e.path.split(sep).last, await e.length(), rel: '$root/$sub'));
        }
      }
    } catch (_) {}
  }
  return out;
}

/// Etiqueta corta para una lista de archivos (nombre, "N archivos" o "📁 Carpeta").
String filesLabel(List<OutFile> files) {
  final roots = {for (final f in files) if (f.rel != null) f.rel!.split('/').first};
  if (roots.length == 1 && files.every((f) => f.rel != null)) return '📁 ${roots.first}';
  return files.length == 1 ? files.first.name : '${files.length} archivos';
}

enum SendResult { ok, rejected, failed, cancelled }

String _randomId() {
  final r = Random.secure();
  return List.generate(16, (_) => r.nextInt(16).toRadixString(16)).join();
}

/// Avisa al otro dispositivo que se canceló la transferencia [tid].
Future<void> notifyCancel(Peer p, String tid) async {
  final http = HttpClient()..connectionTimeout = const Duration(seconds: 4);
  try {
    final req = await http.postUrl(Uri(
        scheme: 'http',
        host: p.ip,
        port: p.port == 0 ? AppState.httpPort : p.port,
        path: '/api/cancel',
        queryParameters: {'tid': tid}));
    final res = await req.close();
    await res.drain<void>();
  } catch (_) {
  } finally {
    http.close(force: true);
  }
}

class _Cancelled implements Exception {
  const _Cancelled();
}

/// Archivos o texto recibidos desde el menú "Compartir" de otra app.
class PendingShare {
  final List<OutFile> files;
  final String? text;
  PendingShare(this.files, this.text);

  bool get isText => files.isEmpty;
  int get totalSize => files.fold(0, (a, f) => a + f.size);
}

String _sanitize(String name) {
  var n = name.split(RegExp(r'[\\/]')).last.replaceAll(RegExp(r'[<>:"|?*\x00-\x1F]'), '_').trim();
  if (n.isEmpty || n == '.' || n == '..') n = 'archivo';
  return n;
}

Future<File> _uniqueFile(Directory dir, String name) async {
  final sep = Platform.pathSeparator;
  final dot = name.lastIndexOf('.');
  final base = dot > 0 ? name.substring(0, dot) : name;
  final ext = dot > 0 ? name.substring(dot) : '';
  var f = File('${dir.path}$sep$name');
  var i = 1;
  while (await f.exists()) {
    f = File('${dir.path}$sep$base ($i)$ext');
    i++;
  }
  return f;
}

class _Session {
  final Peer from;
  final List<IncomingFile> files;
  final int total;
  final Transfer transfer;
  int received = 0;
  int done = 0;
  bool cancelled = false;
  /// Si es una nota de voz: su duración (va al chat, no a la bandeja).
  int? voiceMs;
  /// Carpeta raíz original → nombre final en disco (por si ya existía una igual).
  final Map<String, String> roots = {};
  /// Carpetas raíz recibidas en esta sesión (para una sola entrada en la bandeja).
  final Map<String, int> rootSizes = {};
  /// Por archivo: destino en disco y bytes ya recibidos (para reanudar si se corta).
  final Map<int, File> out = {};
  final Map<int, int> have = {};
  final Set<int> finished = {};
  DateTime lastActivity = DateTime.now();
  _Session(this.from, this.files, this.transfer) : total = files.fold(0, (a, f) => a + f.size);

  int get receivedTotal => have.values.fold(0, (a, b) => a + b);
}

/// Servidor HTTP que recibe textos y archivos de otros dispositivos.
class TransferServer {
  final AppState state;
  HttpServer? _server;
  final Map<String, _Session> _sessions = {};
  final Map<String, IncomingRequest> _pending = {}; // pedidos esperando ✓/✗, por tid

  TransferServer(this.state);

  String _webPage = '<h1>WiFiDrop</h1>';

  Future<void> start() async {
    try {
      _webPage = await rootBundle.loadString('assets/web/index.html');
    } catch (_) {}
    _server = await HttpServer.bind(InternetAddress.anyIPv4, AppState.httpPort, shared: true);
    _server!.listen(_handle);
    Timer.periodic(const Duration(minutes: 1), (_) => _cleanStale());
  }

  static String _mime(String name) {
    final n = name.toLowerCase();
    const m = {
      '.jpg': 'image/jpeg', '.jpeg': 'image/jpeg', '.png': 'image/png', '.gif': 'image/gif', '.webp': 'image/webp',
      '.mp4': 'video/mp4', '.mov': 'video/quicktime', '.mp3': 'audio/mpeg', '.pdf': 'application/pdf',
      '.txt': 'text/plain; charset=utf-8',
    };
    for (final e in m.entries) {
      if (n.endsWith(e.key)) return e.value;
    }
    return 'application/octet-stream';
  }

  /// Entrega un archivo ofrecido a un navegador, con progreso visible en la app.
  Future<void> _serveWebFile(HttpRequest req, WebOffer o) async {
    final file = File(o.path!);
    if (!await file.exists()) return _json(req, 404, {'error': 'El archivo ya no existe'});
    final inline = req.uri.queryParameters['inline'] == '1';
    final size = await file.length();
    req.response.headers
      ..set('Content-Type', _mime(o.name!))
      ..set('Content-Length', '$size')
      ..set('Content-Disposition', "${inline ? 'inline' : 'attachment'}; filename*=UTF-8''${Uri.encodeComponent(o.name!)}");
    if (inline) {
      await req.response.addStream(file.openRead());
      return req.response.close();
    }
    final ip = req.connectionInfo?.remoteAddress.address ?? '';
    final peer = state.peers.values.where((p) => p.web && p.ip == ip).firstOrNull ??
        Peer(id: 'web-$ip', name: 'Navegador', type: DeviceType.phone, ip: ip, web: true);
    final t = state.startTransfer(peer, id: o.token, sending: true, total: size, label: o.name!);
    var stop = false;
    t.onCancel = (_) => stop = true;
    var sent = 0;
    try {
      await req.response.addStream(file.openRead().takeWhile((_) => !stop).map((c) {
        sent += c.length;
        state.updateTransfer(t, sent);
        return c;
      }));
      await req.response.close();
    } finally {
      state.endTransfer(t);
    }
  }

  void stop() => _server?.close(force: true);

  /// Borra los archivos incompletos de una sesión y la cierra.
  void _discard(String sid, _Session s) {
    _sessions.remove(sid);
    for (final e in s.out.entries) {
      if (!s.finished.contains(e.key)) {
        e.value.delete().catchError((_) => e.value);
      }
    }
    state.endTransfer(s.transfer);
  }

  /// Sesiones sin actividad por 5 minutos: el emisor no volvió, se descartan.
  void _cleanStale() {
    final limit = DateTime.now().subtract(const Duration(minutes: 5));
    for (final e in _sessions.entries.toList()) {
      if (e.value.lastActivity.isBefore(limit)) _discard(e.key, e.value);
    }
  }

  Peer _peerFrom(Object? m, HttpRequest req) {
    final ip = req.connectionInfo?.remoteAddress.address ?? '';
    final p = Peer.fromJson(m is Map<String, dynamic> ? m : <String, dynamic>{'id': ip}, ip: ip);
    return state.peers[p.id] ?? p;
  }

  Future<void> _json(HttpRequest req, int code, Object body) async {
    req.response
      ..statusCode = code
      ..headers.contentType = ContentType.json
      ..write(jsonEncode(body));
    await req.response.close();
  }

  Future<void> _handle(HttpRequest req) async {
    try {
      final path = req.uri.path;
      if (req.method == 'POST' && path == '/api/text') {
        final body = jsonDecode(await utf8.decoder.bind(req).join()) as Map<String, dynamic>;
        final text = '${body['text'] ?? ''}';
        if (text.isEmpty) return await _json(req, 400, {'error': 'text'});
        state.receiveText(_peerFrom(body['from'], req), text);
        return await _json(req, 200, {'ok': true});
      }

      if (req.method == 'POST' && path == '/api/ask') {
        final body = jsonDecode(await utf8.decoder.bind(req).join()) as Map<String, dynamic>;
        final from = _peerFrom(body['from'], req);
        final thumbs = body['thumbs'] is Map ? body['thumbs'] as Map : const {};
        var index = -1;
        final files = (body['files'] as List).map((f) {
          index++;
          final rel = f['path'] as String?;
          Uint8List? thumb;
          final t64 = thumbs['$index'];
          if (t64 is String && t64.length < 400000) {
            try {
              thumb = base64Decode(t64);
            } catch (_) {}
          }
          final dirs = rel == null
              ? <String>[]
              : (rel.split('/')..removeLast())
                  .where((d) => d.isNotEmpty && d != '.' && d != '..')
                  .map(_sanitize)
                  .toList();
          return IncomingFile(_sanitize('${f['name']}'), (f['size'] as num).toInt(), dirs: dirs, thumb: thumb);
        }).toList();
        if (files.isEmpty) return await _json(req, 400, {'error': 'files'});
        final tid = '${body['tid'] ?? _randomId()}';
        final voice = body['voice'];
        final voiceMs = voice is Map ? (voice['ms'] as num?)?.toInt() : null;
        final isVoice = voiceMs != null && files.length == 1 && files.first.size < 20 * 1024 * 1024;
        final r = IncomingRequest(from, files);
        _pending[tid] = r;
        bool ok;
        try {
          ok = isVoice || // las notas de voz van directo al chat
              state.autoAccept ||
              state.isTrusted(from.id) ||
              await state.askIncoming(r).timeout(const Duration(seconds: 90), onTimeout: () {
                r.decide(false);
                return false;
              });
        } finally {
          _pending.remove(tid);
        }
        if (!ok) return await _json(req, 403, {'accepted': false});
        final sid = _randomId();
        final total = files.fold<int>(0, (a, f) => a + f.size);
        final t = state.startTransfer(from,
            id: tid,
            sending: false,
            total: total,
            label: files.length == 1 ? files.first.name : '${files.length} archivos',
            files: files.length);
        final session = _Session(from, files, t)..voiceMs = isVoice ? voiceMs : null;
        // Si ya existe una carpeta con el mismo nombre, usar "Nombre (1)", etc.
        for (final root in {for (final f in files) if (f.dirs.isNotEmpty) f.dirs.first}) {
          var name = root;
          var i = 1;
          while (await Directory('${state.saveDir.path}${Platform.pathSeparator}$name').exists()) {
            name = '$root ($i)';
            i++;
          }
          session.roots[root] = name;
        }
        _sessions[sid] = session;
        t.onCancel = (notifyPeer) {
          session.cancelled = true;
          _discard(sid, session);
          if (notifyPeer) notifyCancel(from, tid);
        };
        return await _json(req, 200, {'accepted': true, 'session': sid});
      }

      if (path == '/api/upload') {
        final q = req.uri.queryParameters;
        final sid = q['session'] ?? '';
        final idx = int.tryParse(q['index'] ?? '') ?? -1;
        final s = _sessions[sid];
        if (s == null || idx < 0 || idx >= s.files.length) return await _json(req, 403, {'error': 'session'});
        s.lastActivity = DateTime.now();
        // Consulta: cuántos bytes de este archivo ya llegaron (para reanudar)
        if (req.method == 'GET') return await _json(req, 200, {'have': s.have[idx] ?? 0});
        if (req.method != 'POST') return await _json(req, 405, {'error': 'método'});
        if (s.finished.contains(idx)) {
          await req.drain<void>();
          return await _json(req, 200, {'ok': true});
        }
        final meta = s.files[idx];
        final offset = int.tryParse(q['offset'] ?? '0') ?? 0;
        final have = s.have[idx] ?? 0;
        if (offset != have) {
          await req.drain<void>();
          return await _json(req, 409, {'have': have});
        }
        var file = s.out[idx];
        if (file == null) {
          var dir = s.voiceMs != null ? state.voiceDir : state.saveDir;
          if (meta.dirs.isNotEmpty) {
            final parts = [s.roots[meta.dirs.first] ?? meta.dirs.first, ...meta.dirs.skip(1)];
            dir = Directory([state.saveDir.path, ...parts].join(Platform.pathSeparator));
            await dir.create(recursive: true);
          }
          file = await _uniqueFile(dir, meta.name);
          s.out[idx] = file;
        }
        if (s.transfer.waiting) state.setTransferWaiting(s.transfer, false);
        final sink = file.openWrite(mode: offset == 0 ? FileMode.write : FileMode.append);
        var complete = false;
        try {
          // Si no llega nada en 30 s, el emisor se desconectó
          await for (final chunk in req.timeout(const Duration(seconds: 30))) {
            if (s.cancelled) throw const _Cancelled();
            sink.add(chunk);
            s.have[idx] = (s.have[idx] ?? 0) + chunk.length;
            s.lastActivity = DateTime.now();
            state.updateTransfer(s.transfer, s.receivedTotal);
          }
          complete = (s.have[idx] ?? 0) >= meta.size;
        } catch (_) {
          complete = false;
        } finally {
          await sink.close();
        }
        if (!complete) {
          if (s.cancelled || s.from.web || !s.from.caps.contains('resume')) {
            // Sin posibilidad de reanudar: borrar lo incompleto y cerrar
            _discard(sid, s);
          } else {
            // Se cortó: guardar lo recibido y esperar a que el emisor reintente
            state.setTransferWaiting(s.transfer, true, 'Reconectando…');
          }
          return await _json(req, 500, {'error': 'incompleto', 'have': s.have[idx] ?? 0});
        }
        s.finished.add(idx);
        final len = await file.length();
        if (s.voiceMs != null) {
          state.receiveVoice(s.from, file.path, s.voiceMs!);
        } else if (meta.dirs.isEmpty) {
          state.addInbox(InboxItem.file(s.from, file.path, file.path.split(RegExp(r'[\\/]')).last, len));
        } else {
          final root = s.roots[meta.dirs.first] ?? meta.dirs.first;
          s.rootSizes[root] = (s.rootSizes[root] ?? 0) + len;
        }
        if (++s.done >= s.files.length) {
          _sessions.remove(sid);
          state.endTransfer(s.transfer);
          // Una sola entrada en la bandeja por cada carpeta recibida
          for (final e in s.rootSizes.entries) {
            final path = '${state.saveDir.path}${Platform.pathSeparator}${e.key}';
            state.addInbox(InboxItem.file(s.from, path, e.key, e.value, folder: true));
          }
        }
        return await _json(req, 200, {'ok': true});
      }

      // ----- Página para navegadores (dispositivos sin la app) -----
      if (req.method == 'GET' && (path == '/' || path == '/index.html')) {
        req.response.headers.contentType = ContentType.html;
        req.response.write(_webPage);
        return await req.response.close();
      }

      if (req.method == 'GET' && path == '/web/poll') {
        final q = req.uri.queryParameters;
        final vid = (q['id'] ?? '').replaceAll(RegExp(r'[^a-zA-Z0-9]'), '');
        if (vid.isEmpty) return await _json(req, 400, {'error': 'id'});
        final ip = req.connectionInfo?.remoteAddress.address ?? '';
        final peer = Peer(
          id: 'web-$vid',
          name: (q['name'] ?? 'Navegador').substring(0, min(40, (q['name'] ?? 'Navegador').length)),
          type: parseType(q['type']),
          ip: ip,
          web: true,
        );
        state.upsertPeer(peer);
        return await _json(req, 200, {
          'me': state.me.toJson(),
          'apk': Platform.isAndroid, // este equipo puede entregar el instalador de Android
          'download': releaseUrl,
          'offers': [for (final o in state.offersFor(peer.id)) o.toJson()],
        });
      }

      // Instalador de WiFiDrop servido por este mismo equipo (Android, sin internet)
      if (req.method == 'GET' && path == '/download/app') {
        final apk = await Invite.apkPath();
        if (apk == null) {
          req.response
            ..statusCode = 302
            ..headers.set('Location', releaseUrl);
          return await req.response.close();
        }
        final f = File(apk);
        req.response.headers
          ..set('Content-Type', 'application/vnd.android.package-archive')
          ..set('Content-Length', '${await f.length()}')
          ..set('Content-Disposition', 'attachment; filename="WiFiDrop.apk"');
        await req.response.addStream(f.openRead());
        return await req.response.close();
      }

      final fm = RegExp(r'^/web/file/([a-f0-9]{24})$').firstMatch(path);
      if (req.method == 'GET' && fm != null) {
        final o = state.webTokens[fm.group(1)];
        if (o == null || o.path == null) return await _json(req, 404, {'error': 'Expiró'});
        return await _serveWebFile(req, o);
      }

      // ----- Conexión manual y portapapeles -----
      if (req.method == 'POST' && path == '/api/hello') {
        final body = jsonDecode(await utf8.decoder.bind(req).join()) as Map<String, dynamic>;
        final ip = req.connectionInfo?.remoteAddress.address ?? '';
        state.upsertPeer(Peer.fromJson(Map<String, dynamic>.from(body['from'] as Map), ip: ip));
        return await _json(req, 200, state.me.toJson());
      }

      if (req.method == 'POST' && path == '/api/clip') {
        final body = jsonDecode(await utf8.decoder.bind(req).join()) as Map<String, dynamic>;
        final text = '${body['text'] ?? ''}';
        if (text.isEmpty) return await _json(req, 400, {'error': 'text'});
        state.receiveClipboard(_peerFrom(body['from'], req), text);
        return await _json(req, 200, {'ok': true});
      }

      // ----- Solo desde esta misma PC (otra instancia de WiFiDrop) -----
      if (path.startsWith('/api/local/')) {
        if (req.connectionInfo?.remoteAddress.isLoopback != true) return await _json(req, 403, {'error': 'local'});
        final body = jsonDecode(await utf8.decoder.bind(req).join()) as Map<String, dynamic>;
        final paths = [for (final p in (body['paths'] as List? ?? const [])) '$p'];
        await state.openPaths(paths);
        if (paths.isEmpty) state.requestFocus();
        return await _json(req, 200, {'app': 'wifidrop'});
      }

      if (req.method == 'POST' && path == '/api/cancel') {
        final tid = req.uri.queryParameters['tid'] ?? '';
        _pending.remove(tid)?.decide(false);
        for (final t in state.transfers.where((t) => t.id == tid).toList()) {
          state.cancelTransfer(t, notifyPeer: false);
        }
        return await _json(req, 200, {'ok': true});
      }

      if (path == '/api/ping') return await _json(req, 200, state.me.toJson());
      return await _json(req, 404, {'error': 'no encontrado'});
    } catch (e) {
      try {
        await _json(req, 500, {'error': '$e'});
      } catch (_) {}
    }
  }
}

/// Cliente que envía textos y archivos a otro dispositivo.
class TransferClient {
  final AppState state;
  final HttpClient _http = HttpClient()..connectionTimeout = const Duration(seconds: 6);

  TransferClient(this.state);

  Uri _uri(Peer p, String path, [Map<String, String>? q]) =>
      Uri(scheme: 'http', host: p.ip, port: p.port == 0 ? AppState.httpPort : p.port, path: path, queryParameters: q);

  Future<bool> sendText(Peer p, String text) async {
    if (p.web) {
      state.offerWebText(p, text);
      return true;
    }
    try {
      final req = await _http.postUrl(_uri(p, '/api/text'));
      req.headers.contentType = ContentType.json;
      req.add(utf8.encode(jsonEncode({'from': state.me.toJson(), 'text': text})));
      final res = await req.close();
      await res.drain<void>();
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  /// Manda el texto del portapapeles para que el otro lo tenga listo para pegar.
  Future<bool> sendClipboard(Peer p, String text) async {
    if (p.web) {
      state.offerWebText(p, text);
      return true;
    }
    // Versión vieja sin portapapeles: llega como mensaje común (no se copia solo)
    if (!p.has('clip')) return sendText(p, '📋 $text');
    try {
      final req = await _http.postUrl(_uri(p, '/api/clip'));
      req.headers.contentType = ContentType.json;
      req.add(utf8.encode(jsonEncode({'from': state.me.toJson(), 'text': text})));
      final res = await req.close();
      await res.drain<void>();
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  /// Conecta con un dispositivo por su IP (para redes donde no se descubren solos).
  Future<bool> connectHost(String host) async {
    final parts = host.split(':');
    final p = Peer(
      id: 'tmp',
      name: host,
      type: DeviceType.desktop,
      ip: parts[0],
      port: parts.length > 1 ? int.tryParse(parts[1]) ?? AppState.httpPort : AppState.httpPort,
    );
    try {
      final req = await _http.postUrl(_uri(p, '/api/hello'));
      req.headers.contentType = ContentType.json;
      req.add(utf8.encode(jsonEncode({'from': state.me.toJson()})));
      final res = await req.close().timeout(const Duration(seconds: 6));
      var body = await utf8.decoder.bind(res).join();
      if (res.statusCode == 404) {
        // Versión vieja sin /api/hello: al menos lo vemos nosotros (vía /api/ping)
        final ping = await _http.getUrl(_uri(p, '/api/ping'));
        final pr = await ping.close().timeout(const Duration(seconds: 6));
        body = await utf8.decoder.bind(pr).join();
        if (pr.statusCode != 200) return false;
      } else if (res.statusCode != 200) {
        return false;
      }
      final info = jsonDecode(body) as Map<String, dynamic>;
      state.upsertPeer(Peer.fromJson(info, ip: p.ip)..port = p.port);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<SendResult> sendFiles(Peer p, List<OutFile> files, {Map<int, String>? thumbs, int? voiceMs}) async {
    if (p.web) {
      for (final f in files) {
        state.offerWebFile(p, f.path, f.name, f.size);
      }
      return SendResult.ok;
    }
    final tid = _randomId();
    final total = files.fold<int>(0, (a, f) => a + f.size);
    final t = state.startTransfer(p,
        id: tid,
        sending: true,
        total: total,
        label: filesLabel(files),
        files: files.length,
        waiting: true);
    HttpClientRequest? current;
    t.onCancel = (notifyPeer) {
      current?.abort(const _Cancelled());
      if (notifyPeer) notifyCancel(p, tid);
    };
    try {
      // 1) Pedir permiso al receptor
      final ask = await _http.postUrl(_uri(p, '/api/ask'));
      current = ask;
      if (t.cancelled) throw const _Cancelled();
      ask.headers.contentType = ContentType.json;
      ask.add(utf8.encode(jsonEncode({
        'from': state.me.toJson(),
        'tid': tid,
        'files': [
          for (final f in files) {'name': f.name, 'size': f.size, if (f.rel != null) 'path': f.rel},
        ],
        if (voiceMs != null) 'voice': {'ms': voiceMs},
        if (thumbs != null && thumbs.isNotEmpty && p.has('preview'))
          'thumbs': {for (final e in thumbs.entries) '${e.key}': e.value},
      })));
      final res = await ask.close();
      final body = await utf8.decoder.bind(res).join();
      if (res.statusCode == 403) return SendResult.rejected;
      if (res.statusCode != 200) return SendResult.failed;
      final sid = '${(jsonDecode(body) as Map<String, dynamic>)['session']}';
      state.transferAccepted(t);

      // 2) Enviar cada archivo en streaming; si se corta el WiFi, reintentar desde donde quedó
      var sentBefore = 0;
      for (var i = 0; i < files.length; i++) {
        final f = files[i];
        var offset = 0;
        var attempts = 0;
        while (true) {
          if (t.cancelled) return SendResult.cancelled;
          try {
            final up = await _http.postUrl(
                _uri(p, '/api/upload', {'session': sid, 'index': '$i', 'offset': '$offset'}));
            current = up;
            up.headers.contentType = ContentType.binary;
            up.contentLength = f.size - offset;
            var here = offset;
            // Vigilante: si en 15 s no avanza nada (WiFi caído), cortar para reintentar
            var last = DateTime.now();
            final watchdog = Timer.periodic(const Duration(seconds: 3), (_) {
              if (DateTime.now().difference(last).inSeconds > 15) up.abort(const SocketException('sin progreso'));
            });
            HttpClientResponse r;
            String rb;
            try {
              await up.addStream(File(f.path).openRead(offset).map((chunk) {
                here += chunk.length;
                last = DateTime.now();
                state.updateTransfer(t, sentBefore + here);
                return chunk;
              }));
              last = DateTime.now();
              r = await up.close();
              rb = await utf8.decoder.bind(r).join();
            } finally {
              watchdog.cancel();
            }
            if (r.statusCode == 200) break;
            if (r.statusCode == 409) {
              offset = ((jsonDecode(rb) as Map)['have'] as num).toInt();
              continue;
            }
            if (r.statusCode == 403) return t.cancelled ? SendResult.cancelled : SendResult.failed;
            throw HttpException('HTTP ${r.statusCode}');
          } catch (_) {
            if (t.cancelled) return SendResult.cancelled;
            if (!p.has('resume') || ++attempts > 12) rethrow;
            state.setTransferWaiting(t, true, 'Reconectando… (intento $attempts de 12)');
            await Future<void>.delayed(Duration(seconds: min(2 * attempts, 10)));
            if (t.cancelled) return SendResult.cancelled;
            // Preguntar cuánto llegó para seguir desde ahí
            try {
              final g = await _http.getUrl(_uri(p, '/api/upload', {'session': sid, 'index': '$i'}));
              final gr = await g.close().timeout(const Duration(seconds: 6));
              final gb = await utf8.decoder.bind(gr).join();
              if (gr.statusCode == 200) offset = ((jsonDecode(gb) as Map)['have'] as num).toInt();
              if (gr.statusCode == 403) return SendResult.failed; // el receptor descartó la sesión
            } catch (_) {}
            state.setTransferWaiting(t, false);
          }
        }
        sentBefore += f.size;
      }
      return SendResult.ok;
    } catch (_) {
      // Si el receptor canceló, su aviso puede llegar un instante después del corte
      if (!t.cancelled) await Future<void>.delayed(const Duration(milliseconds: 400));
      return t.cancelled ? SendResult.cancelled : SendResult.failed;
    } finally {
      state.endTransfer(t);
    }
  }
}
