import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'state.dart';

/// Archivo a enviar.
class OutFile {
  final String path;
  final String name;
  final int size;
  OutFile(this.path, this.name, this.size);

  static Future<OutFile> fromPath(String path, {String? name}) async {
    final f = File(path);
    final n = name ?? path.split(RegExp(r'[\\/]')).last;
    return OutFile(path, n, await f.length());
  }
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
  _Session(this.from, this.files, this.transfer) : total = files.fold(0, (a, f) => a + f.size);
}

/// Servidor HTTP que recibe textos y archivos de otros dispositivos.
class TransferServer {
  final AppState state;
  HttpServer? _server;
  final Map<String, _Session> _sessions = {};
  final Map<String, IncomingRequest> _pending = {}; // pedidos esperando ✓/✗, por tid

  TransferServer(this.state);

  Future<void> start() async {
    _server = await HttpServer.bind(InternetAddress.anyIPv4, AppState.httpPort, shared: true);
    _server!.listen(_handle);
  }

  void stop() => _server?.close(force: true);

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
        final files = (body['files'] as List)
            .map((f) => IncomingFile(_sanitize('${f['name']}'), (f['size'] as num).toInt()))
            .toList();
        if (files.isEmpty) return await _json(req, 400, {'error': 'files'});
        final tid = '${body['tid'] ?? _randomId()}';
        final r = IncomingRequest(from, files);
        _pending[tid] = r;
        bool ok;
        try {
          ok = state.autoAccept ||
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
        final session = _Session(from, files, t);
        _sessions[sid] = session;
        t.onCancel = (notifyPeer) {
          session.cancelled = true;
          _sessions.remove(sid);
          if (notifyPeer) notifyCancel(from, tid);
        };
        return await _json(req, 200, {'accepted': true, 'session': sid});
      }

      if (req.method == 'POST' && path == '/api/upload') {
        final sid = req.uri.queryParameters['session'] ?? '';
        final idx = int.tryParse(req.uri.queryParameters['index'] ?? '') ?? -1;
        final s = _sessions[sid];
        if (s == null || idx < 0 || idx >= s.files.length) return await _json(req, 403, {'error': 'session'});
        final meta = s.files[idx];
        final file = await _uniqueFile(state.saveDir, meta.name);
        final sink = file.openWrite();
        var ok = false;
        try {
          await for (final chunk in req) {
            if (s.cancelled) throw const _Cancelled();
            sink.add(chunk);
            s.received += chunk.length;
            state.updateTransfer(s.transfer, s.received);
          }
          ok = true;
        } finally {
          await sink.close();
          if (!ok) {
            // El envío se cortó: borrar el archivo a medias y cerrar la transferencia
            try {
              await file.delete();
            } catch (_) {}
            _sessions.remove(sid);
            state.endTransfer(s.transfer);
          }
        }
        state.addInbox(InboxItem.file(s.from, file.path, file.path.split(RegExp(r'[\\/]')).last, await file.length()));
        if (++s.done >= s.files.length) {
          _sessions.remove(sid);
          state.endTransfer(s.transfer);
        }
        return await _json(req, 200, {'ok': true});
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

  Future<SendResult> sendFiles(Peer p, List<OutFile> files) async {
    final tid = _randomId();
    final total = files.fold<int>(0, (a, f) => a + f.size);
    final t = state.startTransfer(p,
        id: tid,
        sending: true,
        total: total,
        label: files.length == 1 ? files.first.name : '${files.length} archivos',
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
        'files': [for (final f in files) {'name': f.name, 'size': f.size}],
      })));
      final res = await ask.close();
      final body = await utf8.decoder.bind(res).join();
      if (res.statusCode == 403) return SendResult.rejected;
      if (res.statusCode != 200) return SendResult.failed;
      final sid = '${(jsonDecode(body) as Map<String, dynamic>)['session']}';
      state.transferAccepted(t);

      // 2) Enviar cada archivo en streaming
      var sent = 0;
      for (var i = 0; i < files.length; i++) {
        final f = files[i];
        if (t.cancelled) return SendResult.cancelled;
        final up = await _http.postUrl(_uri(p, '/api/upload', {'session': sid, 'index': '$i'}));
        current = up;
        up.headers.contentType = ContentType.binary;
        up.contentLength = f.size;
        await up.addStream(File(f.path).openRead().map((chunk) {
          sent += chunk.length;
          state.updateTransfer(t, sent);
          return chunk;
        }));
        final r = await up.close();
        await r.drain<void>();
        if (r.statusCode != 200) return t.cancelled ? SendResult.cancelled : SendResult.failed;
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
