import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:open_filex/open_filex.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:flutter/services.dart' show rootBundle;

import 'error_log.dart';
import 'far_trust.dart';
import 'version.dart';
import 'update_check.dart';
import 'file_find.dart';
import 'aliases.dart';
import 'calls.dart';
import 'locate.dart';
import 'sound_cast.dart';
import 'watch.dart';
import 'notes.dart';
import 'remote_link.dart';
import 'thumbs.dart';

import 'net_util.dart';
import 'device_status.dart';
import 'notifier.dart';
import 'phone_link.dart';
import 'clean_scan.dart';
import 'stats.dart';
import 'widgets.dart' show fmtSize;
import 'win_input.dart';
import 'win_print.dart';
import 'pcm_out.dart';
import 'slideshow.dart';
import 'mirror.dart';
import 'win_screen.dart';
import 'security.dart';
import 'games.dart';
import 'power.dart';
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

enum SendResult { ok, rejected, failed, cancelled, needsPairing }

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
  /// Si viene de un chat grupal: los datos del grupo.
  Map? group;
  /// Adjuntado desde un chat: además de la bandeja, se muestra en la conversación.
  bool chat = false;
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
class _PairState {
  final String commit; // hash del número secreto del que inicia
  final String fpI; // huella del certificado del que inicia
  final String nR; // número aleatorio nuestro
  _PairState(this.commit, this.fpI, this.nR);
}

class TransferServer {
  /// Búsquedas de limpieza pedidas por otros equipos: token → (resultado, cuándo).
  final Map<String, (LocalScan, DateTime)> _cleanScans = {};

  final AppState state;
  HttpServer? _server;
  HttpServer? _tls;
  bool tlsReady = false;
  final Map<String, _PairState> _pairing = {};
  final Map<String, IncomingPairing> _pairDialogs = {};
  final Map<String, _Session> _sessions = {};
  final Map<String, IncomingRequest> _pending = {}; // pedidos esperando ✓/✗, por tid

  TransferServer(this.state);

  String _webPage = '<h1>WiFiDrop</h1>';

  Future<void> start() async {
    try {
      _webPage = await rootBundle.loadString('assets/web/index.html');
    } catch (_) {}
    _server = await HttpServer.bind(InternetAddress.anyIPv4, AppState.httpPort, shared: true);
    _server!.listen((r) => _handle(r));
    // Servidor cifrado (TLS) para la comunicación entre apps
    try {
      _tls = await HttpServer.bindSecure(InternetAddress.anyIPv4, AppState.tlsPort, Security.serverContext(), shared: true);
      _tls!.listen((r) => _handle(r, secure: true));
      tlsReady = true;
    } catch (e) {
      tlsReady = false;
      Security.lastError ??= 'servidor cifrado: $e';
    }
    Timer.periodic(const Duration(minutes: 1), (_) => _cleanStale());
  }

  static String _mime(String name) {
    final n = name.toLowerCase();
    const m = {
      '.jpg': 'image/jpeg', '.jpeg': 'image/jpeg', '.png': 'image/png', '.gif': 'image/gif', '.webp': 'image/webp',
      '.mp4': 'video/mp4', '.m4v': 'video/mp4', '.mov': 'video/quicktime', '.webm': 'video/webm',
      '.mkv': 'video/x-matroska', '.3gp': 'video/3gpp', '.mp3': 'audio/mpeg', '.m4a': 'audio/mp4',
      '.aac': 'audio/aac', '.wav': 'audio/wav', '.ogg': 'audio/ogg', '.opus': 'audio/ogg', '.flac': 'audio/flac',
      '.pdf': 'application/pdf', '.heic': 'image/heic',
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

  void stop() {
    _server?.close(force: true);
    _tls?.close(force: true);
  }

  /// Id del emisor si el pedido llegó cifrado y firmado por un dispositivo emparejado.
  String? _verified(HttpRequest req, bool secure) => secure
      ? Security.verifyAuth(req.headers.value('x-wd-auth'), state.pairedKey, req.method, req.uri.path)
      : null;

  static const _gated = {'/api/text', '/api/ask', '/api/clip', '/api/hello', '/api/notes', '/api/speed'};

  /// Ruta real dentro de una carpeta compartida, o null si intenta salir de ella.
  String? _resolveShared(String? shareId, String rel, {bool own = false}) {
    final sh = state.readableSharesFor(own).where((x) => x['id'] == shareId).firstOrNull;
    if (sh == null) return null;
    final parts = rel.split(RegExp(r'[\\/]')).where((x) => x.isNotEmpty).toList();
    if (parts.any((x) => x == '..' || x == '.' || x.contains(':'))) return null;
    final sep = Platform.pathSeparator;
    final root = sh['path']!.replaceAll(RegExp(r'[\\/]+$'), '');
    return parts.isEmpty ? root : '$root$sep${parts.join(sep)}';
  }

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

  Future<void> _handle(HttpRequest req, {bool secure = false}) async {
    try {
      final path = req.uri.path;
      // lo que llega por el túnel de «Conectar desde lejos» cuenta como actividad en conjunto
      final viaTunnel = req.connectionInfo?.remoteAddress.isLoopback == true;
      // La firma vale por el canal cifrado, y también por el túnel de lejos (que ya viaja cifrado de punta
      // a punta): así un equipo que no pudo levantar su canal cifrado igual puede recibir llamadas.
      // Por el túnel vale primero la clave de esa conexión (los dos la tienen igual seguro); si no, la guardada.
      final verifiedId = (viaTunnel ? Security.verifyAuth(req.headers.value('x-wd-auth'), RemoteSessions.sessionKeyOf, req.method, req.uri.path) : null) ??
          _verified(req, secure || viaTunnel);
      if (viaTunnel) {
        RemoteSessions.touch(path);
      } else if (verifiedId != null) {
        // el contacto de lejos ahora está en esta misma red: lo que hace por acá también cuenta
        RemoteSessions.touchPeer(verifiedId, path);
      }
      // conexión de lejos «solo para llamadas»: no puede pedir nada más, venga por el túnel o por la red local
      if (RemoteSessions.limitedBlocks(verifiedId, path, viaTunnel: viaTunnel)) {
        Trace.add('servidor', 'rechazado $path: la conexión de lejos es solo para llamadas');
        return await _json(req, 403, {'error': 'limited'});
      }
      // Modo "solo emparejados": rechazar lo que no venga firmado por un emparejado
      if (state.onlyPaired && verifiedId == null) {
        if (_gated.contains(path) || path.startsWith('/web/')) return await _json(req, 403, {'error': 'pairing'});
        if (req.method == 'GET' && (path == '/' || path == '/index.html')) {
          req.response.headers.contentType = ContentType.html;
          req.response.write('<!DOCTYPE html><meta charset="utf-8"><meta name="viewport" content="width=device-width">'
              '<body style="background:#0f172a;color:#f1f5f9;font-family:sans-serif;text-align:center;padding:40px">'
              '<h2>🔒 WiFiDrop</h2><p>Este dispositivo solo acepta dispositivos emparejados.</p></body>');
          return await req.response.close();
        }
      }

      // ----- Explorar carpetas compartidas (solo emparejados, por canal cifrado) -----
      if (req.method == 'GET' && const {'/api/shares', '/api/browse', '/api/fetch', '/api/thumb', '/api/find'}.contains(path)) {
        if (verifiedId == null) return await _json(req, 403, {'error': 'pairing'});
        final own = FarTrust.isOwn(verifiedId); // equipo propio: ve también las carpetas personales
        if (path == '/api/shares') {
          return await _json(req, 200, {
            'shares': [
              for (final sh in state.readableSharesFor(own)) {'id': sh['id'], 'name': sh['name'], 'write': sh['write'] == 'true', 'personal': sh['personal'] == 'true'},
            ],
          });
        }
        if (path == '/api/find') {
          final q = req.uri.queryParameters['q'] ?? '';
          final found = await findFiles(state.readableSharesFor(own), q);
          return await _json(req, 200, {'results': found, 'personal': state.allowFind || own, 'windows': Platform.isWindows});
        }
        final target = _resolveShared(req.uri.queryParameters['share'], req.uri.queryParameters['path'] ?? '', own: own);
        if (target == null) return await _json(req, 404, {'error': 'ruta'});
        if (path == '/api/browse') {
          final dir = Directory(target);
          if (!await dir.exists()) return await _json(req, 404, {'error': 'carpeta'});
          final entries = <Map<String, dynamic>>[];
          await for (final e in dir.list(followLinks: false)) {
            final name = e.path.split(RegExp(r'[\\/]')).last;
            if (name.startsWith('.')) continue;
            try {
              final st = await e.stat();
              entries.add({
                'name': name,
                'dir': st.type == FileSystemEntityType.directory,
                'size': st.size,
                'mtime': st.modified.millisecondsSinceEpoch,
              });
            } catch (_) {}
          }
          entries.sort((a, b) {
            if (a['dir'] != b['dir']) return a['dir'] == true ? -1 : 1;
            return (b['mtime'] as int).compareTo(a['mtime'] as int); // lo más nuevo primero
          });
          return await _json(req, 200, {'entries': entries});
        }
        final file = File(target);
        if (!await file.exists()) return await _json(req, 404, {'error': 'archivo'});
        if (path == '/api/thumb') {
          final jpg = await serverThumb(target);
          if (jpg == null) return await _json(req, 404, {'error': 'sin miniatura'});
          req.response.headers
            ..set('Content-Type', 'image/jpeg')
            ..set('Content-Length', '${jpg.length}')
            ..set('Cache-Control', 'max-age=600');
          req.response.add(jpg);
          return await req.response.close();
        }
        // /api/fetch: el archivo completo o un tramo ("Range"), para reanudar y para reproducir
        final size = await file.length();
        final m = RegExp(r'bytes=(\d*)-(\d*)').firstMatch(req.headers.value('range') ?? '');
        var start = 0, end = size - 1;
        if (m != null) {
          if (m.group(1)!.isNotEmpty) start = int.parse(m.group(1)!);
          if (m.group(2)!.isNotEmpty) end = min(int.parse(m.group(2)!), size - 1);
          if (m.group(1)!.isEmpty && m.group(2)!.isNotEmpty) {
            // "bytes=-N": los últimos N bytes
            start = max(0, size - int.parse(m.group(2)!));
            end = size - 1;
          }
        }
        if (size == 0) {
          start = 0;
          end = -1;
        }
        if (start > end + 1 || start > size) {
          req.response.statusCode = 416;
          req.response.headers.set('Content-Range', 'bytes */$size');
          return await req.response.close();
        }
        final partial = m != null && size > 0;
        req.response.statusCode = partial ? 206 : 200;
        req.response.headers
          ..set('Content-Type', _mime(target))
          ..set('Accept-Ranges', 'bytes')
          ..set('Content-Length', '${end - start + 1}');
        if (partial) req.response.headers.set('Content-Range', 'bytes $start-$end/$size');
        if (end >= start) await req.response.addStream(file.openRead(start, end + 1));
        return await req.response.close();
      }

      // ----- Un equipo propio pide que este se actualice ahora -----
      if (req.method == 'POST' && path == '/api/update') {
        if (verifiedId == null) return await _json(req, 403, {'error': 'pairing'});
        if (!FarTrust.isOwn(verifiedId)) return await _json(req, 403, {'error': 'own'});
        await UpdateCheck.run(state);
        final latest = state.latestVersion;
        Trace.add('actualización', '${state.peers[verifiedId]?.name ?? verifiedId} pidió actualizar: ${latest == null ? 'ya estoy al día' : 'voy a $latest'}');
        if (latest == null) return await _json(req, 200, {'ok': true, 'current': appVersion, 'latest': appVersion});
        unawaited(Future<void>.delayed(const Duration(seconds: 1), () async {
          final e = await UpdateCheck.install();
          if (e != null) Trace.add('actualización', 'pedida a distancia, no se pudo: $e');
        }));
        return await _json(req, 200, {'ok': true, 'current': appVersion, 'latest': latest, 'admin': Platform.isWindows && !UpdateCheck.windowsNoAdmin});
      }

      // ----- Control de la PC desde el celular (WebSocket cifrado, solo emparejados) -----
      if (path == '/api/remote') {
        if (!secure || verifiedId == null) return await _json(req, 403, {'error': 'pairing'});
        if ((!state.allowRemote && !FarTrust.isOwn(verifiedId)) || !WinInput.available) return await _json(req, 403, {'error': 'disabled'});
        if (!WebSocketTransformer.isUpgradeRequest(req)) return await _json(req, 400, {'error': 'ws'});
        final ws = await WebSocketTransformer.upgrade(req);
        ws.pingInterval = const Duration(seconds: 5);
        final who = state.peers[verifiedId]?.name ?? 'Un celular';
        Notifier.showAlways('🖱️ $who está controlando esta PC', 'Se puede desactivar en Configuración');
        final held = <String>{}; // botones apretados (para soltarlos si se corta)
        var capturing = false;
        ws.listen((data) {
          if (data is! String) return;
          try {
            final m = jsonDecode(data) as Map<String, dynamic>;
            switch (m['t']) {
              case 'm':
                WinInput.move((m['x'] as num).round(), (m['y'] as num).round());
              case 'c':
                final b = '${m['b']}';
                final d = m['d'] as bool?;
                if (d == true) held.add(b);
                if (d == false) held.remove(b);
                WinInput.click(b, down: d);
              case 'w':
                WinInput.scroll((m['y'] as num? ?? 0).round(), dx: (m['x'] as num? ?? 0).round());
              case 'txt':
                WinInput.type('${m['s']}');
              case 'k':
                WinInput.key('${m['k']}');
              case 'scr':
                // El celular pide la próxima imagen de la pantalla (pide otra al recibirla)
                if (capturing) break;
                capturing = true;
                WinScreen.frame(
                        width: ((m['w'] as num?) ?? 1024).toInt().clamp(320, 1920),
                        quality: ((m['q'] as num?) ?? 60).toInt().clamp(30, 90))
                    .then((jpg) {
                  if (jpg != null && ws.readyState == WebSocket.open) ws.add(jpg);
                }).whenComplete(() {
                  capturing = false;
                });
              case 'at':
                // Toque sobre la imagen: llevar el puntero ahí y (opcional) hacer clic
                WinScreen.pointAt((m['x'] as num).toDouble(), (m['y'] as num).toDouble());
                if (m['b'] != null) WinInput.click('${m['b']}');
            }
          } catch (_) {}
        }, onDone: () {
          for (final b in held) {
            WinInput.click(b, down: false);
          }
        });
        return;
      }

      // ----- Notificaciones del celular y hacer sonar (solo emparejados) -----
      // ----- Limpieza de este equipo pedida por otro emparejado -----
      if (path == '/api/power') {
        // energía de la PC: sólo emparejados y si esta PC lo permite
        if (verifiedId == null) return await _json(req, 403, {'error': 'pairing'});
        final body = jsonDecode(await utf8.decoder.bind(req).join()) as Map<String, dynamic>;
        final action = '${body['action']}';
        if (!state.allowPower) {
          return await _json(req, 403, {'error': 'off', 'msg': 'Esta PC no permite apagarla ni bloquearla a distancia (Ajustes → Equipos unidos)'});
        }
        final from = state.peers[verifiedId]?.name ?? '';
        final err = await Power.run(action, minutes: (body['min'] as num?)?.toInt() ?? 0, from: from);
        if (err != null) return await _json(req, 400, {'error': err, ...Power.status()});
        return await _json(req, 200, {'ok': true, ...Power.status()});
      }

      if (path == '/api/clean/scan' || path == '/api/clean/run') {
        if (verifiedId == null) return await _json(req, 403, {'error': 'pairing'});
        if (!state.allowRemoteClean) return await _json(req, 403, {'error': 'Este equipo no permite limpieza a distancia (Ajustes)'});
        _cleanScans.removeWhere((_, v) => DateTime.now().difference(v.$2).inMinutes > 15);
        if (path == '/api/clean/scan') {
          final scan = await scanThisDevice();
          final token = _randomId();
          _cleanScans[token] = (scan, DateTime.now());
          return await _json(req, 200, scanToJson(scan, token));
        }
        final body = jsonDecode(await utf8.decoder.bind(req).join()) as Map<String, dynamic>;
        final entry = _cleanScans.remove('${body['token']}');
        if (entry == null) return await _json(req, 410, {'error': 'La búsqueda venció: buscá de nuevo'});
        final ids = {for (final x in (body['ids'] as List? ?? const [])) '$x'};
        // a distancia solo lo seguro: nunca lo que hay que revisar (instaladores, archivos grandes)
        for (final c in entry.$1.cats) {
          c.selected = ids.contains(c.id) && !c.review;
        }
        final r = await entry.$1.cleaner.clean(entry.$1.cats);
        final who = state.peers[verifiedId]?.name ?? 'Otro equipo';
        Notifier.showAlways('🧹 $who limpió este equipo', 'Se liberaron ${fmtSize(r.freed)}');
        return await _json(req, 200, {'freed': r.freed, 'deleted': r.deleted, 'busy': r.busy});
      }

      // ----- Abrir en la PC un link o archivo mandado desde el celular (solo emparejados) -----
      if (req.method == 'POST' && (path == '/api/open/url' || path == '/api/open/file')) {
        if (verifiedId == null) return await _json(req, 403, {'error': 'pairing'});
        final from = state.peers[verifiedId];
        if (from == null) return await _json(req, 403, {'error': 'pairing'});
        if (path == '/api/open/url') {
          final body = jsonDecode(await utf8.decoder.bind(req).join()) as Map<String, dynamic>;
          final uri = Uri.tryParse('${body['url']}'.trim());
          // solo páginas web: nunca file:, ms-settings:, etc.
          if (uri == null || !(uri.scheme == 'http' || uri.scheme == 'https') || uri.host.isEmpty) {
            return await _json(req, 400, {'error': 'Solo se pueden abrir links que empiecen con http:// o https://'});
          }
          final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
          Notifier.showAlways('🔗 ${from.name} abrió un link', uri.host);
          return await _json(req, ok ? 200 : 500, ok ? {'ok': true} : {'error': 'No se pudo abrir el navegador'});
        }
        final name = _sanitize(req.uri.queryParameters['name'] ?? 'archivo');
        await state.saveDir.create(recursive: true);
        final file = await _uniqueFile(state.saveDir, name);
        await req.cast<List<int>>().pipe(file.openWrite());
        final len = await file.length();
        state.addInbox(InboxItem.file(from, file.path, file.path.split(RegExp(r'[\\/]')).last, len));
        // Por seguridad no se ejecutan programas ni scripts: solo se guardan
        final risky = RegExp(r'\.(exe|msi|bat|cmd|com|scr|ps1|psm1|vbs|vbe|js|jse|wsf|wsh|hta|lnk|reg|jar|cpl|msc|pif|appx|msix)$',
                caseSensitive: false)
            .hasMatch(name);
        if (risky) {
          Notifier.showAlways('📥 ${from.name} mandó $name', 'Se guardó en Recibidos (los programas no se abren solos)');
          return await _json(req, 200, {'ok': true, 'opened': false});
        }
        final r = await OpenFilex.open(file.path);
        Notifier.showAlways('📂 ${from.name} abrió $name', 'También quedó en Recibidos');
        return await _json(req, 200, {'ok': true, 'opened': r.type == ResultType.done});
      }

      // ----- Espejo: la pantalla de un celular emparejado en esta PC -----
      if (path == '/api/mirror') {
        if (!secure || verifiedId == null) return await _json(req, 403, {'error': 'pairing'});
        if (!(Platform.isWindows || Platform.isLinux || Platform.isMacOS)) return await _json(req, 400, {'error': 'Solo en computadoras'});
        if (!WebSocketTransformer.isUpgradeRequest(req)) return await _json(req, 400, {'error': 'ws'});
        final from = state.peers[verifiedId];
        if (from == null) return await _json(req, 403, {'error': 'pairing'});
        final ws = await WebSocketTransformer.upgrade(req);
        ws.pingInterval = const Duration(seconds: 5);
        Mirror.begin(from.name, () => ws.close());
        ws.listen((data) {
          if (data is List<int>) {
            Mirror.frame.value = data is Uint8List ? data : Uint8List.fromList(data);
            try {
              ws.add('k'); // recibido: puede mandar el siguiente
            } catch (_) {}
          }
        }, onDone: Mirror.end);
        return;
      }

      // ----- Presentación de fotos en esta PC (WebSocket cifrado, solo emparejados) -----
      if (path == '/api/show') {
        if (!secure || verifiedId == null) return await _json(req, 403, {'error': 'pairing'});
        if (!(Platform.isWindows || Platform.isLinux || Platform.isMacOS)) return await _json(req, 400, {"error": "Solo en computadoras"});
        if (!WebSocketTransformer.isUpgradeRequest(req)) return await _json(req, 400, {'error': 'ws'});
        final from = state.peers[verifiedId];
        if (from == null) return await _json(req, 403, {'error': 'pairing'});
        final ws = await WebSocketTransformer.upgrade(req);
        ws.pingInterval = const Duration(seconds: 5);
        SlideShow.begin(from.name);
        ws.listen((data) {
          if (data is List<int>) {
            SlideShow.frame.value = data is Uint8List ? data : Uint8List.fromList(data);
            try {
              ws.add('{"t":"ok"}'); // listo para la siguiente
            } catch (_) {}
          } else if (data is String && data.contains('"end"')) {
            ws.close();
          }
        }, onDone: SlideShow.end);
        return;
      }

      // ----- Walkie-talkie: voz en vivo (WebSocket cifrado, solo emparejados) -----
      if (path == '/api/talk') {
        if (!secure || verifiedId == null) return await _json(req, 403, {'error': 'pairing'});
        if (!WebSocketTransformer.isUpgradeRequest(req)) return await _json(req, 400, {'error': 'ws'});
        final from = state.peers[verifiedId];
        if (from == null) return await _json(req, 403, {'error': 'pairing'});
        final ws = await WebSocketTransformer.upgrade(req);
        ws.pingInterval = const Duration(seconds: 5);
        PcmJitter? jitter;
        Future<void> endTalk() async {
          final j = jitter;
          jitter = null;
          if (j != null) {
            state.emitTalk(from, false);
            await j.end();
          }
        }

        ws.listen((data) {
          if (data is String) {
            try {
              final m = jsonDecode(data) as Map<String, dynamic>;
              if (m['t'] == 'start') {
                endTalk();
                jitter = PcmJitter(PcmOut(), ((m['rate'] as num?) ?? 16000).toInt().clamp(8000, 48000));
                state.emitTalk(from, true);
              } else if (m['t'] == 'stop') {
                endTalk();
              }
            } catch (_) {}
          } else if (data is List<int>) {
            jitter?.add(data is Uint8List ? data : Uint8List.fromList(data));
          }
        }, onDone: endTalk);
        return;
      }

      // ----- Imprimir en esta PC (solo emparejados) -----
      if (path == '/api/printers' || path == '/api/print') {
        if (verifiedId == null) return await _json(req, 403, {'error': 'pairing'});
        if (!Platform.isWindows) return await _json(req, 400, {'error': 'Este equipo no imprime'});
        if (path == '/api/printers') {
          final (list, def) = await WinPrint.printers();
          return await _json(req, 200, {'printers': list, 'default': def});
        }
        final q = req.uri.queryParameters;
        final job = (q['job'] ?? '').replaceAll(RegExp(r'[^A-Za-z0-9]'), '');
        final i = int.tryParse(q['i'] ?? '') ?? -1;
        final n = int.tryParse(q['n'] ?? '') ?? 0;
        if (job.isEmpty || i < 0 || n <= 0 || i >= n || n > 500) return await _json(req, 400, {'error': 'pedido'});
        final dir = Directory('${Directory.systemTemp.path}${Platform.pathSeparator}wifidrop_imprimir${Platform.pathSeparator}$job');
        await dir.create(recursive: true);
        final page = File('${dir.path}${Platform.pathSeparator}${i.toString().padLeft(4, '0')}.jpg');
        await req.cast<List<int>>().pipe(page.openWrite());
        if (i < n - 1) return await _json(req, 200, {'ok': true});
        final pages = [for (var k = 0; k < n; k++) '${dir.path}${Platform.pathSeparator}${k.toString().padLeft(4, '0')}.jpg'];
        if (!pages.every((f) => File(f).existsSync())) return await _json(req, 400, {'error': 'Faltan páginas'});
        final who = state.peers[verifiedId]?.name ?? 'Un celular';
        Notifier.showAlways('🖨️ Imprimiendo $n ${n == 1 ? 'página' : 'páginas'}', 'Enviado por $who');
        final err = await WinPrint.printImages(pages,
            printer: (q['printer'] ?? '').isEmpty ? null : q['printer'],
            copies: (int.tryParse(q['copies'] ?? '') ?? 1).clamp(1, 99),
            title: q['name'] ?? 'WiFiDrop');
        dir.delete(recursive: true).catchError((_) => dir);
        return err == null ? await _json(req, 200, {'ok': true}) : await _json(req, 500, {'error': err});
      }

      if (req.method == 'POST' && path == '/api/status') {
        final body = jsonDecode(await utf8.decoder.bind(req).join()) as Map<String, dynamic>;
        final from = _peerFrom(body['from'], req);
        if (verifiedId == null || verifiedId != from.id) return await _json(req, 403, {'error': 'pairing'});
        DeviceStatus.received(from, Map<String, dynamic>.from(body['status'] as Map));
        return await _json(req, 200, {'ok': true});
      }

      if (req.method == 'POST' && (path == '/api/notif' || path == '/api/ring')) {
        final body = jsonDecode(await utf8.decoder.bind(req).join()) as Map<String, dynamic>;
        final from = _peerFrom(body['from'], req);
        if (verifiedId == null || verifiedId != from.id) return await _json(req, 403, {'error': 'pairing'});
        if (path == '/api/notif') {
          PhoneLink.showPhoneNotification(from, '${body['app']}', '${body['title']}', '${body['text']}');
        } else {
          state.emitRing(from, body['on'] == true);
        }
        return await _json(req, 200, {'ok': true});
      }

      // ----- Modificar carpetas compartidas (solo emparejados y si la carpeta lo permite) -----
      if (req.method == 'POST' && path.startsWith('/api/fs/')) {
        if (verifiedId == null) return await _json(req, 403, {'error': 'pairing'});
        final q = req.uri.queryParameters;
        final shareId = q['share'];
        if (!state.shareWritable(shareId)) {
          await req.drain<void>();
          return await _json(req, 403, {'error': 'Esta carpeta es de solo lectura'});
        }
        final sep = Platform.pathSeparator;
        final rel = q['path'] ?? '';
        final target = _resolveShared(shareId, rel);
        if (target == null) {
          await req.drain<void>();
          return await _json(req, 404, {'error': 'ruta'});
        }
        final from = state.peers[verifiedId];
        try {
          if (path == '/api/fs/upload') {
            // Subir un archivo a la carpeta [path]; overwrite=1 lo reemplaza (sincronizar)
            final name = _sanitize(q['name'] ?? 'archivo');
            final size = int.tryParse(q['size'] ?? '') ?? -1;
            await Directory(target).create(recursive: true);
            final overwrite = q['overwrite'] == '1';
            final dest = overwrite ? File('$target$sep$name') : await _uniqueFile(Directory(target), name);
            final tmp = File('${dest.path}.wifidrop-tmp');
            final t = from == null
                ? null
                : state.startTransfer(from,
                    id: 'up-${DateTime.now().microsecondsSinceEpoch}', sending: false, total: size > 0 ? size : 1, label: name);
            var got = 0;
            final sink = tmp.openWrite();
            try {
              await for (final c in req.timeout(const Duration(seconds: 30))) {
                sink.add(c);
                got += c.length;
                if (t != null) state.updateTransfer(t, got);
              }
            } finally {
              await sink.close();
              if (t != null) state.endTransfer(t);
            }
            if (size >= 0 && got != size) {
              await tmp.delete();
              return await _json(req, 500, {'error': 'incompleto'});
            }
            if (overwrite && await dest.exists()) await dest.delete();
            await tmp.rename(dest.path);
            final mtime = int.tryParse(q['mtime'] ?? '');
            if (mtime != null) await dest.setLastModified(DateTime.fromMillisecondsSinceEpoch(mtime));
            return await _json(req, 200, {'name': dest.path.split(RegExp(r'[\\/]')).last});
          }
          final body = jsonDecode(await utf8.decoder.bind(req).join()) as Map<String, dynamic>;
          if (path == '/api/fs/mkdir') {
            final d = Directory('$target$sep${_sanitize('${body['name']}')}');
            await d.create(recursive: true);
            return await _json(req, 200, {'ok': true});
          }
          if (rel.isEmpty) return await _json(req, 403, {'error': 'No se puede modificar la carpeta compartida en sí'});
          final type = await FileSystemEntity.type(target);
          if (type == FileSystemEntityType.notFound) return await _json(req, 404, {'error': 'No existe'});
          if (path == '/api/fs/rename') {
            final newName = _sanitize('${body['name']}');
            final parent = target.substring(0, target.lastIndexOf(sep));
            final dest = '$parent$sep$newName';
            if (await FileSystemEntity.type(dest) != FileSystemEntityType.notFound) {
              return await _json(req, 409, {'error': 'Ya existe "$newName"'});
            }
            type == FileSystemEntityType.directory
                ? await Directory(target).rename(dest)
                : await File(target).rename(dest);
            return await _json(req, 200, {'ok': true});
          }
          if (path == '/api/fs/delete') {
            type == FileSystemEntityType.directory
                ? await Directory(target).delete(recursive: true)
                : await File(target).delete();
            return await _json(req, 200, {'ok': true});
          }
        } on FileSystemException catch (e) {
          return await _json(req, 500, {
            'error': Platform.isAndroid
                ? 'Android no permite esta operación en esa carpeta (${e.osError?.message ?? e.message})'
                : 'No se pudo: ${e.osError?.message ?? e.message}',
          });
        }
        return await _json(req, 404, {'error': 'no encontrado'});
      }

      // ----- Emparejamiento (solo por el canal cifrado) -----
      if (req.method == 'POST' && path.startsWith('/api/pair/')) {
        if (!secure) return await _json(req, 403, {'error': 'tls'});
        final body = jsonDecode(await utf8.decoder.bind(req).join()) as Map<String, dynamic>;
        final from = _peerFrom(body['from'], req);
        if (from.web) return await _json(req, 403, {'error': 'web'});
        if (path == '/api/pair/commit') {
          final nR = Security.randomHex(16);
          _pairing[from.id] = _PairState('${body['commit']}', '${body['fp']}', nR);
          return await _json(req, 200, {'n': nR});
        }
        if (path == '/api/pair/reveal') {
          final ps = _pairing.remove(from.id);
          final nI = '${body['n']}';
          if (ps == null || Security.sha256Hex(nI) != ps.commit) return await _json(req, 403, {'error': 'commit'});
          final code = Security.pairingCode(Security.fingerprint, ps.fpI, ps.nR, nI);
          final ip = IncomingPairing(from, code);
          _pairDialogs[from.id] = ip;
          final ok = await state.askPairing(ip).timeout(const Duration(seconds: 90), onTimeout: () {
            ip.decide(false);
            return false;
          });
          _pairDialogs.remove(from.id);
          if (ok) {
            await state.setPaired(from.id, ps.fpI, Security.pairingKey(Security.fingerprint, ps.fpI, ps.nR, nI), from.name);
          }
          return await _json(req, 200, {'accepted': ok});
        }
        if (path == '/api/pair/abort') {
          _pairing.remove(from.id);
          _pairDialogs.remove(from.id)?.decide(false);
          // Deshacer un emparejamiento ya guardado: solo si lo pide el propio dispositivo (firmado)
          if (body['undo'] == true && verifiedId == from.id) await state.removeTrusted(from.id);
          return await _json(req, 200, {'ok': true});
        }
        return await _json(req, 404, {'error': 'no encontrado'});
      }

      if (req.method == 'POST' && path == '/api/game') {
        final body = jsonDecode(await utf8.decoder.bind(req).join()) as Map<String, dynamic>;
        final from = _peerFrom(body['from'], req);
        if (state.onlyPaired && (verifiedId == null || verifiedId != from.id)) return await _json(req, 403, {'error': 'pairing'});
        if (body['game'] is! Map) return await _json(req, 400, {'error': 'game'});
        state.receiveGame(from, '${body['mid']}', Map<String, dynamic>.from(body['game'] as Map));
        return await _json(req, 200, {'ok': true});
      }

      if (req.method == 'POST' && path == '/api/tetris') {
        // Tetris de a dos: estado en vivo (tablero, puntos, basura mandada). No se guarda.
        final body = jsonDecode(await utf8.decoder.bind(req).join()) as Map<String, dynamic>;
        final from = _peerFrom(body['from'], req);
        if (state.onlyPaired && (verifiedId == null || verifiedId != from.id)) return await _json(req, 403, {'error': 'pairing'});
        state.receiveTetris(from.id, body);
        return await _json(req, 200, {'ok': true});
      }

      if (req.method == 'POST' && path == '/api/react') {
        final body = jsonDecode(await utf8.decoder.bind(req).join()) as Map<String, dynamic>;
        final from = _peerFrom(body['from'], req);
        if (state.onlyPaired && (verifiedId == null || verifiedId != from.id)) return await _json(req, 403, {'error': 'pairing'});
        final g = body['group'];
        state.receiveReaction(from, '${body['mid']}', '${body['emoji'] ?? ''}', g is Map ? '${g['id']}' : null);
        return await _json(req, 200, {'ok': true});
      }

      if (req.method == 'POST' && path == '/api/msgop') {
        // confirmación de lectura, borrar para todos, editar
        final body = jsonDecode(await utf8.decoder.bind(req).join()) as Map<String, dynamic>;
        final from = _peerFrom(body['from'], req);
        if (state.onlyPaired && (verifiedId == null || verifiedId != from.id)) return await _json(req, 403, {'error': 'pairing'});
        state.receiveMsgOp(from, body);
        return await _json(req, 200, {'ok': true});
      }

      if (req.method == 'POST' && path == '/api/text') {
        final body = jsonDecode(await utf8.decoder.bind(req).join()) as Map<String, dynamic>;
        final text = '${body['text'] ?? ''}';
        if (text.isEmpty) return await _json(req, 400, {'error': 'text'});
        final g = body['group'];
        final mid = body['mid'] as String?;
        final reply = body['reply'] is Map ? Map<String, dynamic>.from(body['reply'] as Map) : null;
        if (g is Map) {
          state.receiveGroupText(_peerFrom(body['from'], req), text, g, mid: mid, reply: reply);
        } else {
          state.receiveText(_peerFrom(body['from'], req), text, mid: mid, reply: reply);
        }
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
              (verifiedId != null && verifiedId == from.id) || // emparejado y verificado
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
        final session = _Session(from, files, t)
          ..voiceMs = isVoice ? voiceMs : null
          ..group = body['group'] is Map ? body['group'] as Map : null
          ..chat = body['chat'] == true;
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
          s.group != null
              ? state.receiveGroupVoice(s.from, file.path, s.voiceMs!, s.group!)
              : state.receiveVoice(s.from, file.path, s.voiceMs!);
        } else if (meta.dirs.isEmpty) {
          final name = file.path.split(RegExp(r'[\\/]')).last;
          state.addInbox(InboxItem.file(s.from, file.path, name, len));
          if (s.group != null) {
            state.receiveGroupFileNote(s.from, name, s.group!, path: file.path, size: len);
          } else if (s.chat) {
            state.receiveChatFile(s.from, file.path, name, len);
          }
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
        final hp = Peer.fromJson(Map<String, dynamic>.from(body['from'] as Map), ip: ip);
        final cur = state.peers[hp.id];
        if (cur != null && cur.ip == '127.0.0.1' && RemoteSessions.of(hp.id) != null && ip != '127.0.0.1') {
          // Lo tengo conectado de lejos y me saluda por la red local: antes de pasarme a ese camino,
          // compruebo que yo también llego hasta él (si no, las respuestas se perderían).
          state.autoHosts[hp.id] = '$ip:${hp.port == 0 ? AppState.httpPort : hp.port}';
        } else {
          state.upsertPeer(hp);
          if (ip != '127.0.0.1') state.peers[hp.id]?.lanAt = DateTime.now();
        }
        return await _json(req, 200, state.me.toJson());
      }

      // ----- Llamadas de voz y video: señales entre emparejados -----
      if (req.method == 'POST' && path == '/api/call') {
        if (verifiedId == null) {
          final h = req.headers.value('x-wd-auth');
          final who = h == null ? null : h.split('.').first;
          Trace.add('llamada', '← señal RECHAZADA (${viaTunnel ? 'de lejos' : 'red local ${req.connectionInfo?.remoteAddress.address}'}, ${secure ? 'cifrada' : 'sin cifrar'}): '
              '${h == null ? 'vino sin firma' : state.pairedKey(who!).isEmpty ? 'no tengo clave para ${state.peers[who]?.name ?? who}' : 'la firma de ${state.peers[who]?.name ?? who} no coincide (claves distintas o relojes desfasados)'}');
          return await _json(req, 403, {'error': 'pairing'});
        }
        final from = state.peers[verifiedId];
        if (from == null) {
          Trace.add('llamada', '← señal RECHAZADA: firmada bien, pero ese equipo no está en mi lista ($verifiedId)');
          return await _json(req, 403, {'error': 'pairing'});
        }
        final body = jsonDecode(await utf8.decoder.bind(req).join()) as Map<String, dynamic>;
        Trace.add('llamada', '← ${body['t']} de ${from.name} (${viaTunnel ? 'de lejos' : 'red local'})');
        unawaited(Calls.onSignal(from, body));
        return await _json(req, 200, {'ok': true});
      }

      // ----- Ubicación: solo emparejados, y la persona acepta cada vez -----
      if (req.method == 'POST' && path == '/api/locate') {
        if (verifiedId == null) return await _json(req, 403, {'error': 'pairing'});
        final from = state.peers[verifiedId];
        if (from == null) return await _json(req, 403, {'error': 'pairing'});
        await utf8.decoder.bind(req).join();
        return await _json(req, 200, await Locate.onRequest(from));
      }

      // ----- Notas compartidas: se juntan y se devuelven las de este equipo -----
      if (req.method == 'POST' && path == '/api/notes') {
        final body = jsonDecode(await utf8.decoder.bind(req).join()) as Map<String, dynamic>;
        Notes.merge(body['notes'] as List? ?? const []);
        return await _json(req, 200, {'notes': Notes.all});
      }

      // ----- Medir la conexión: bajar o subir datos de relleno -----
      if (path == '/api/speed') {
        if (req.method == 'GET') {
          // «bytes» (Medir la conexión) o «mb» (la prueba de velocidad de Diagnóstico, más vieja)
          final q = req.uri.queryParameters;
          final n = (int.tryParse(q['bytes'] ?? '') ?? (int.tryParse(q['mb'] ?? '') ?? 0) * (1 << 20)).clamp(0, 64 << 20);
          req.response.headers
            ..set('Content-Type', 'application/octet-stream')
            ..set('Content-Length', '$n')
            ..set('Cache-Control', 'no-store');
          final chunk = Uint8List(64 << 10);
          var left = n;
          while (left > 0) {
            final k = min(left, chunk.length);
            req.response.add(k == chunk.length ? chunk : Uint8List.sublistView(chunk, 0, k));
            left -= k;
            if (left % (1 << 20) == 0) await req.response.flush();
          }
          return await req.response.close();
        }
        if (req.method == 'POST') {
          var got = 0;
          await for (final b in req) {
            got += b.length;
            if (got > (80 << 20)) break;
          }
          return await _json(req, 200, {'got': got});
        }
      }

      if (req.method == 'POST' && path == '/api/clip') {
        final body = jsonDecode(await utf8.decoder.bind(req).join()) as Map<String, dynamic>;
        final text = '${body['text'] ?? ''}';
        if (text.isEmpty) return await _json(req, 400, {'error': 'text'});
        final from = _peerFrom(body['from'], req);
        if (body['auto'] == true) {
          // Portapapeles automático: solo de emparejados verificados, sin avisos ni chat
          if (verifiedId == null || verifiedId != from.id) return await _json(req, 403, {'error': 'pairing'});
          await PhoneLink.applyRemoteClip(text, from: from.name);
          return await _json(req, 200, {'ok': true});
        }
        state.receiveClipboard(from, text);
        return await _json(req, 200, {'ok': true});
      }

      // la página del reproductor de «ver juntos» (la abre la ventanita de esta misma app)
      if (req.method == 'GET' && path == '/api/watchpage') {
        // el segundo de arranque puede venir aparte (t) o pegado al id con «~»
        final raw = (req.uri.queryParameters['v'] ?? '').split('~');
        final v = raw.first;
        if (req.connectionInfo?.remoteAddress.isLoopback != true || !Watch.validId(v)) return await _json(req, 403, {'error': 'local'});
        req.response.headers.contentType = ContentType.html;
        req.response.write(Watch.page(v, int.tryParse(raw.length > 1 ? raw[1] : (req.uri.queryParameters['t'] ?? '')) ?? 0));
        return await req.response.close();
      }
      // alguien emparejado comparte un video para ver acá
      if (req.method == 'POST' && path == '/api/watch') {
        if (verifiedId == null) return await _json(req, 403, {'error': 'pairing'});
        final from = state.peers[verifiedId];
        final m = jsonDecode(await utf8.decoder.bind(req).join());
        if (from != null && m is Map) Watch.onSignal(from, Map<String, dynamic>.from(m));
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

      // escuchar lo que suena en este equipo (solo con la clave de la transmisión, que se le manda a quien se eligió)
      if (req.method == 'GET' && path == '/api/listen') {
        if (await SoundCast.serve(req)) return;
        return await _json(req, 404, {'error': 'off'});
      }
      // el otro avisa que comparte (o dejó de compartir) lo que suena
      if (req.method == 'POST' && path == '/api/cast') {
        if (verifiedId == null) return await _json(req, 403, {'error': 'pairing'});
        final from = state.peers[verifiedId];
        final m = jsonDecode(await utf8.decoder.bind(req).join());
        if (from != null && m is Map) SoundCast.onSignal(from, Map<String, dynamic>.from(m));
        return await _json(req, 200, {'ok': true});
      }

      // foto de perfil de este equipo (la ven los demás, como el nombre)
      if (req.method == 'GET' && path == '/api/avatar') {
        final f = Profiles.myPath == null ? null : File(Profiles.myPath!);
        if (f == null || !f.existsSync()) return await _json(req, 404, {'error': 'none'});
        req.response.headers.contentType = ContentType('image', 'jpeg');
        req.response.add(await f.readAsBytes());
        return await req.response.close();
      }
      if (path == '/api/ping') return await _json(req, 200, state.me.toJson());
      if (path == '/api/speed') {
        // prueba de velocidad: manda N MB de relleno (máx. 50)
        final mb = (int.tryParse(req.uri.queryParameters['mb'] ?? '') ?? 10).clamp(1, 50);
        req.response.headers.contentType = ContentType.binary;
        req.response.contentLength = mb * 1024 * 1024;
        final chunk = Uint8List(64 * 1024);
        for (var i = 0; i < mb * 16; i++) {
          req.response.add(chunk);
          if (i % 8 == 7) await req.response.flush();
        }
        await req.response.close();
        return;
      }
      return await _json(req, 404, {'error': 'no encontrado'});
    } catch (e) {
      try {
        await _json(req, 500, {'error': '$e'});
      } catch (_) {}
    }
  }
}

/// Cliente que envía textos y archivos a otro dispositivo.
/// Resultado de iniciar un emparejamiento.
class PairStart {
  final String code; // los 6 dígitos que deben coincidir en los dos equipos
  final String fp; // huella del certificado del otro
  final String key; // clave compartida
  final Future<bool> remote; // true si el otro aceptó
  PairStart(this.code, this.fp, this.key, this.remote);
}

class TransferClient {
  final AppState state;
  final HttpClient _http = HttpClient()..connectionTimeout = const Duration(seconds: 6);
  late final HttpClient _https = HttpClient(context: SecurityContext(withTrustedRoots: false))
    ..connectionTimeout = const Duration(seconds: 6)
    ..badCertificateCallback = _checkCert;
  final Map<String, String> _seenFp = {}; // "ip:puerto" → huella vista

  TransferClient(this.state);

  /// Los certificados son propios (no de una autoridad): se acepta el de un dispositivo nuevo,
  /// pero el de uno emparejado tiene que coincidir con la huella guardada.
  bool _checkCert(X509Certificate cert, String host, int port) {
    final fp = Security.fpOfDer(cert.der);
    _seenFp['$host:$port'] = fp;
    final peer = state.peers.values.where((p) => p.ip == host && p.tlsPort == port).firstOrNull;
    final pinned = peer == null ? null : state.pairedFp(peer.id);
    return pinned == null || pinned.isEmpty || pinned == fp;
  }

  Uri _uri(Peer p, String path, [Map<String, String>? q]) => p.secure
      ? Uri(scheme: 'https', host: p.ip, port: p.tlsPort, path: path, queryParameters: q)
      : Uri(scheme: 'http', host: p.ip, port: p.port == 0 ? AppState.httpPort : p.port, path: path, queryParameters: q);

  /// Abre un pedido (cifrado si el otro lo admite) y lo firma si estamos emparejados.
  /// Lo que hace la persona a propósito (ver archivos, mandar cosas, jugar…): si la conexión de lejos con
  /// ese equipo es «solo para llamadas», antes se pide la conexión completa (un equipo propio la da solo).
  static const _needsFull = {'/api/shares', '/api/browse', '/api/find', '/api/file', '/api/thumb', '/api/ask', '/api/text', '/api/game', '/api/update', '/api/power', '/api/clean', '/api/fs', '/api/print', '/api/open'};
  final Map<String, int> _fullAsked = {};

  Future<void> _ensureFull(Peer p) async {
    if (p.ip != '127.0.0.1') return;
    final s = RemoteSessions.of(p.id);
    if (s == null || !s.limited) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now - (_fullAsked[p.id] ?? 0) < 60000) return; // ya se pidió recién (y dijo que no, o no contestó)
    _fullAsked[p.id] = now;
    Trace.add('lejos', 'la conexión con ${p.name} es solo para llamadas: pido la completa');
    final bad = await FarTrust.ensureFull([p.id]);
    Trace.add('lejos', 'conexión completa con ${p.name}: ${bad.isEmpty ? 'sí' : 'no la dio'}');
    if (bad.isEmpty) _fullAsked.remove(p.id);
  }

  Future<HttpClientRequest> _open(Peer p, String method, String path, [Map<String, String>? q, String? key]) async {
    if (_needsFull.contains(path)) await _ensureFull(p);
    final req = await (p.secure ? _https : _http).openUrl(method, _uri(p, path, q));
    // por el túnel de lejos se firma con la clave de esa conexión (y siempre: va cifrado aunque el otro no tenga canal cifrado)
    final sk = p.ip == '127.0.0.1' ? RemoteSessions.sessionKeyOf(p.id) : '';
    final k = key ?? (sk.isNotEmpty ? sk : state.pairedKey(p.id));
    if ((p.secure || p.ip == '127.0.0.1') && k.isNotEmpty) req.headers.set('x-wd-auth', Security.authHeader(state.me.id, k, method, path));
    return req;
  }

  // ---------- Explorar carpetas del otro ----------
  Future<Map<String, dynamic>?> _getJson(Peer p, String path, [Map<String, String>? q]) async {
    try {
      final req = await _open(p, 'GET', path, q);
      final res = await req.close().timeout(const Duration(seconds: 15));
      final body = await utf8.decoder.bind(res).join();
      if (res.statusCode != 200) return {'_error': res.statusCode, 'body': body};
      return jsonDecode(body) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  /// Carpetas que comparte [p]: lista de {id, name}, o null si no se pudo.
  Future<List<Map<String, dynamic>>?> listShares(Peer p) async {
    final j = await _getJson(p, '/api/shares');
    if (j == null || j['_error'] != null) return null;
    return [for (final x in j['shares'] as List) Map<String, dynamic>.from(x as Map)];
  }

  /// Busca por nombre en lo que [p] deja leer. Devuelve (resultados, ¿deja buscar en lo personal?, ¿es Windows?).
  Future<(List<Map<String, dynamic>>, bool, bool)?> findRemote(Peer p, String q) async {
    final j = await _getJson(p, '/api/find', {'q': q});
    if (j == null || j['_error'] != null) return null;
    return ([for (final x in j['results'] as List) Map<String, dynamic>.from(x as Map)], j['personal'] == true, j['windows'] == true);
  }

  Future<List<Map<String, dynamic>>?> browse(Peer p, String share, String path) async {
    final j = await _getJson(p, '/api/browse', {'share': share, 'path': path});
    if (j == null || j['_error'] != null) return null;
    return [for (final x in j['entries'] as List) Map<String, dynamic>.from(x as Map)];
  }

  // ---------- Miniaturas remotas: cola con prioridad ----------
  // Las que están en pantalla van primero; el resto se precarga detrás, pocas a la vez.
  final Map<String, Uint8List> _thumbCache = {};
  final Set<String> _thumbFailed = {};
  final Map<String, Completer<Uint8List?>> _thumbPending = {};
  final List<(String key, Peer p, String share, String path)> _thumbQueue = [];
  int _thumbWorkers = 0;
  int _thumbBytes = 0;

  /// Cambia cada vez que llega (o falla) una miniatura: las pantallas lo escuchan para redibujar.
  final ValueNotifier<int> thumbsVersion = ValueNotifier(0);

  String _thumbKey(Peer p, String share, String path) => '${p.id}|$share|$path';
  bool hasThumb(Peer p, String share, String path) => _thumbCache.containsKey(_thumbKey(p, share, path));
  bool thumbFailed(Peer p, String share, String path) => _thumbFailed.contains(_thumbKey(p, share, path));
  Uint8List? cachedThumb(Peer p, String share, String path) => _thumbCache[_thumbKey(p, share, path)];

  /// Olvida las que fallaron (para el botón actualizar).
  void retryFailedThumbs() => _thumbFailed.clear();

  /// Pide una miniatura. [visible]: está en pantalla, pasa adelante en la cola.
  Future<Uint8List?> remoteThumb(Peer p, String share, String path, {bool visible = true}) {
    final k = _thumbKey(p, share, path);
    final hit = _thumbCache[k];
    if (hit != null) return Future.value(hit);
    if (_thumbFailed.contains(k)) return Future.value(null);
    final pending = _thumbPending[k];
    if (pending != null) {
      if (visible) {
        final i = _thumbQueue.indexWhere((j) => j.$1 == k);
        if (i > 0) _thumbQueue.insert(0, _thumbQueue.removeAt(i));
      }
      return pending.future;
    }
    final c = Completer<Uint8List?>();
    _thumbPending[k] = c;
    final job = (k, p, share, path);
    visible ? _thumbQueue.insert(0, job) : _thumbQueue.add(job);
    while (_thumbWorkers < 4 && _thumbQueue.isNotEmpty) {
      _thumbWorkers++;
      _thumbWorker();
    }
    return c.future;
  }

  /// Saca de la cola lo que se precargaba de otra carpeta (al cambiar de carpeta).
  void dropQueuedThumbs(bool Function(String path) keep) {
    _thumbQueue.removeWhere((j) {
      if (keep(j.$4)) return false;
      _thumbPending.remove(j.$1)?.complete(null);
      return true;
    });
  }

  Future<void> _thumbWorker() async {
    try {
      while (_thumbQueue.isNotEmpty) {
        final (k, p, share, path) = _thumbQueue.removeAt(0);
        Uint8List? bytes;
        for (var attempt = 0; attempt < 2 && bytes == null; attempt++) {
          final (b, status) =
              await _loadThumb(p, share, path, k).timeout(const Duration(seconds: 40), onTimeout: () => (null, 0));
          bytes = b;
          if (bytes == null && status == 404) break; // no tiene miniatura: no insistir
        }
        if (bytes == null) _thumbFailed.add(k);
        _thumbPending.remove(k)?.complete(bytes);
        thumbsVersion.value++;
      }
    } finally {
      _thumbWorkers--;
    }
  }

  // Las miniaturas también se guardan en el equipo: al volver (aunque se haya cerrado la app) no se bajan de nuevo.
  Directory? _thumbDir;
  File _thumbFile(String k) {
    final d = _thumbDir ??= Directory('${Directory.systemTemp.path}${Platform.pathSeparator}wifidrop_miniaturas')..createSync(recursive: true);
    return File('${d.path}${Platform.pathSeparator}${sha1.convert(utf8.encode(k))}.jpg');
  }

  void _keepThumb(String k, Uint8List bytes) {
    // hasta ~80 MB de miniaturas en memoria (unas 5000 fotos)
    while (_thumbBytes > 80 * 1024 * 1024 && _thumbCache.isNotEmpty) {
      _thumbBytes -= _thumbCache.remove(_thumbCache.keys.first)!.length;
    }
    _thumbCache[k] = bytes;
    _thumbBytes += bytes.length;
  }

  /// Cuánto ocupan las miniaturas guardadas en este equipo (bytes).
  Future<int> savedThumbsSize() async {
    var n = 0;
    try {
      await for (final e in _thumbFile('x').parent.list()) {
        if (e is File) n += await e.length();
      }
    } catch (_) {}
    return n;
  }

  /// Borra todas las miniaturas guardadas (y las listas de la galería). Devuelve cuánto se liberó.
  Future<int> clearSavedThumbs() async {
    var n = 0;
    try {
      await for (final e in _thumbFile('x').parent.list()) {
        if (e is File) {
          n += await e.length();
          await e.delete();
        }
      }
    } catch (_) {}
    _thumbCache.clear();
    _thumbBytes = 0;
    _thumbFailed.clear();
    thumbsVersion.value++;
    return n;
  }

  /// Borra miniaturas guardadas de hace más de 60 días (se llama de vez en cuando).
  Future<void> pruneThumbs() async {
    try {
      final d = _thumbFile('x').parent;
      final old = DateTime.now().subtract(const Duration(days: 60));
      await for (final e in d.list()) {
        if (e is File && (await e.lastModified()).isBefore(old)) await e.delete();
      }
    } catch (_) {}
  }

  Future<(Uint8List?, int)> _loadThumb(Peer p, String share, String path, String k) async {
    // primero, la guardada en este equipo
    try {
      final f = _thumbFile(k);
      if (await f.exists()) {
        final bytes = await f.readAsBytes();
        if (bytes.isNotEmpty) {
          _keepThumb(k, bytes);
          return (bytes, 200);
        }
      }
    } catch (_) {}
    try {
      final req = await _open(p, 'GET', '/api/thumb', {'share': share, 'path': path});
      final res = await req.close().timeout(const Duration(seconds: 35));
      if (res.statusCode != 200) {
        await res.drain<void>();
        return (null, res.statusCode);
      }
      final b = BytesBuilder(copy: false);
      await for (final c in res) {
        b.add(c);
      }
      final bytes = b.takeBytes();
      _keepThumb(k, bytes);
      unawaited(_thumbFile(k).writeAsBytes(bytes).then((_) {}, onError: (_) {}));
      return (bytes, 200);
    } catch (_) {
      return (null, 0);
    }
  }

  /// Baja un archivo remoto a [file] (reanuda si se corta). [onBytes] recibe cuánto llegó.
  Future<int> _fetchTo(Peer p, String share, String path, File file, int size, Transfer t,
      void Function(int got) onBytes, bool Function() stopped, void Function(HttpClientRequest r) setCurrent) async {
    var got = 0;
    var attempts = 0;
    while (true) {
      try {
        final req = await _open(p, 'GET', '/api/fetch', {'share': share, 'path': path});
        setCurrent(req);
        if (got > 0) req.headers.set('range', 'bytes=$got-');
        final res = await req.close();
        if (res.statusCode != 200 && res.statusCode != 206) {
          await res.drain<void>();
          throw HttpException('HTTP ${res.statusCode}');
        }
        final sink = file.openWrite(mode: got > 0 && res.statusCode == 206 ? FileMode.append : FileMode.write);
        if (res.statusCode == 200) got = 0;
        try {
          await for (final c in res.timeout(const Duration(seconds: 20))) {
            if (stopped()) throw const _Cancelled();
            sink.add(c);
            got += c.length;
            onBytes(got);
          }
        } finally {
          await sink.close();
        }
        if (got >= size) return got;
        throw const SocketException('incompleto');
      } catch (e) {
        if (stopped() || e is _Cancelled || ++attempts > 8) rethrow;
        state.setTransferWaiting(t, true, 'Reconectando… (intento $attempts de 8)');
        await Future<void>.delayed(Duration(seconds: min(2 * attempts, 8)));
        state.setTransferWaiting(t, false);
      }
    }
  }

  /// Baja un archivo remoto a [file] actualizando [t] desde [base] bytes (sincronizar).
  Future<int> fetchToFile(Peer p, String share, String path, File file, int size, Transfer t, int base) {
    HttpClientRequest? current;
    t.onCancel = (_) => current?.abort(const _Cancelled());
    return _fetchTo(p, share, path, file, size, t, (g) => state.updateTransfer(t, base + g), () => t.cancelled,
        (r) => current = r);
  }

  /// Descarga un archivo de una carpeta compartida a la carpeta de recepción.
  Future<bool> fetchRemote(Peer p, String share, String path, String name, int size) async {
    final t = state.startTransfer(p, id: 'get-${DateTime.now().microsecondsSinceEpoch}', sending: false, total: size, label: name);
    HttpClientRequest? current;
    var stop = false;
    t.onCancel = (_) {
      stop = true;
      current?.abort(const _Cancelled());
    };
    final file = await _uniqueFile(state.saveDir, _sanitize(name));
    try {
      final got = await _fetchTo(p, share, path, file, size, t, (g) => state.updateTransfer(t, g), () => stop,
          (r) => current = r);
      state.addInbox(InboxItem.file(p, file.path, file.path.split(RegExp(r'[\\/]')).last, got));
      return true;
    } catch (_) {
      try {
        await file.delete();
      } catch (_) {}
      return false;
    } finally {
      state.endTransfer(t);
    }
  }

  /// Abre la descarga de un archivo remoto, opcionalmente un tramo ("Range"). Lo usa el reproductor.
  Future<HttpClientResponse> openRemote(Peer p, String share, String path, {String? range}) async {
    final req = await _open(p, 'GET', '/api/fetch', {'share': share, 'path': path});
    if (range != null) req.headers.set('range', range);
    return req.close();
  }

  final Map<String, Uint8List> _fullCache = {};

  /// Baja un archivo entero a memoria (para el visor de fotos). Guarda los últimos 6.
  Future<Uint8List?> fetchBytes(Peer p, String share, String path) async {
    final k = '${p.id}|$share|$path';
    final hit = _fullCache[k];
    if (hit != null) return hit;
    try {
      final res = await openRemote(p, share, path).timeout(const Duration(seconds: 20));
      if (res.statusCode != 200) {
        await res.drain<void>();
        return null;
      }
      final b = BytesBuilder(copy: false);
      await for (final c in res.timeout(const Duration(seconds: 20))) {
        b.add(c);
      }
      final bytes = b.takeBytes();
      if (_fullCache.length >= 6) _fullCache.remove(_fullCache.keys.first);
      _fullCache[k] = bytes;
      return bytes;
    } catch (_) {
      return null;
    }
  }

  /// Operación sobre una carpeta remota (mkdir/rename/delete). Devuelve null si salió bien, o el motivo.
  Future<String?> remoteOp(Peer p, String op, String share, String path, [Map<String, dynamic>? body]) async {
    try {
      final req = await _open(p, 'POST', '/api/fs/$op', {'share': share, 'path': path});
      req.headers.contentType = ContentType.json;
      req.add(utf8.encode(jsonEncode(body ?? {})));
      final res = await req.close().timeout(const Duration(seconds: 20));
      final b = await utf8.decoder.bind(res).join();
      if (res.statusCode == 200) return null;
      try {
        return '${(jsonDecode(b) as Map)['error']}';
      } catch (_) {
        return 'Error ${res.statusCode}';
      }
    } catch (e) {
      return 'No se pudo conectar';
    }
  }

  /// Sube un archivo a una carpeta remota. Devuelve null si salió bien, o el motivo.
  Future<String?> remoteUpload(Peer p, String share, String folder, OutFile f,
      {bool overwrite = false, int? mtime, Transfer? t, int base = 0}) async {
    HttpClientRequest? req;
    try {
      req = await _open(p, 'POST', '/api/fs/upload', {
        'share': share,
        'path': folder,
        'name': f.name,
        'size': '${f.size}',
        if (overwrite) 'overwrite': '1',
        if (mtime != null) 'mtime': '$mtime',
      });
      final r = req;
      if (t != null) t.onCancel = (_) => r.abort(const _Cancelled());
      req.headers.contentType = ContentType.binary;
      req.contentLength = f.size;
      var sent = 0;
      await req.addStream(File(f.path).openRead().map((c) {
        sent += c.length;
        if (t != null) state.updateTransfer(t, base + sent);
        return c;
      }));
      final res = await req.close();
      final b = await utf8.decoder.bind(res).join();
      if (res.statusCode == 200) return null;
      try {
        return '${(jsonDecode(b) as Map)['error']}';
      } catch (_) {
        return 'Error ${res.statusCode}';
      }
    } catch (e) {
      return t?.cancelled == true ? 'Cancelado' : 'No se pudo subir';
    }
  }

  /// Lista recursiva de una carpeta remota: (ruta relativa a [folder], tamaño).
  Future<List<(String, int, int)>?> listRemoteTree(Peer p, String share, String folder,
      {void Function(int found)? onFound}) async {
    final out = <(String, int, int)>[]; // (ruta relativa, tamaño, fecha de modificación)
    Future<bool> walk(String rel) async {
      final base = folder.isEmpty ? rel : (rel.isEmpty ? folder : '$folder/$rel');
      final entries = await browse(p, share, base);
      if (entries == null) return false;
      for (final e in entries) {
        final name = '${e['name']}';
        final sub = rel.isEmpty ? name : '$rel/$name';
        if (e['dir'] == true) {
          if (!await walk(sub)) return false;
        } else {
          out.add((sub, (e['size'] as num).toInt(), (e['mtime'] as num?)?.toInt() ?? 0));
          onFound?.call(out.length);
        }
      }
      return true;
    }

    return await walk('') ? out : null;
  }

  /// Descarga una carpeta remota completa (con subcarpetas) en una sola transferencia.
  Future<bool> fetchRemoteFolder(Peer p, String share, String folder, String name) async {
    final t = state.startTransfer(p,
        id: 'getdir-${DateTime.now().microsecondsSinceEpoch}', sending: false, total: 1, label: '📁 $name', waiting: true);
    state.setWaitingText(t, 'Buscando archivos…');
    HttpClientRequest? current;
    var stop = false;
    t.onCancel = (_) {
      stop = true;
      current?.abort(const _Cancelled());
    };
    final sep = Platform.pathSeparator;
    Directory? root;
    try {
      final tree = await listRemoteTree(p, share, folder,
          onFound: (n) => state.setWaitingText(t, 'Buscando archivos… $n'));
      if (tree == null || stop) return false;
      final total = tree.fold<int>(0, (a, e) => a + e.$2);
      // carpeta destino sin pisar una existente
      var dirName = _sanitize(name);
      var i = 1;
      while (await Directory('${state.saveDir.path}$sep$dirName').exists()) {
        dirName = '${_sanitize(name)} (${i++})';
      }
      root = Directory('${state.saveDir.path}$sep$dirName');
      await root.create(recursive: true);
      final real = Transfer(t.id, p, sending: false, total: total, label: '📁 $name · ${tree.length} archivos');
      // reemplazar la tarjeta de "buscando" por la de progreso real
      state.endTransfer(t);
      state.transfers.add(real);
      real.onCancel = t.onCancel;
      var before = 0;
      for (final (rel, size, _) in tree) {
        if (stop || real.cancelled) return false;
        final parts = rel.split('/').map(_sanitize).toList();
        final out = File([root.path, ...parts].join(sep));
        await out.parent.create(recursive: true);
        await _fetchTo(p, share, folder.isEmpty ? rel : '$folder/$rel', out, size, real,
            (g) => state.updateTransfer(real, before + g),
            () => stop || real.cancelled, (r) => current = r);
        before += size;
      }
      state.endTransfer(real);
      state.addInbox(InboxItem.file(p, root.path, dirName, total, folder: true));
      return true;
    } catch (_) {
      // quedó a medias: se borra lo descargado de esta carpeta
      try {
        await root?.delete(recursive: true);
      } catch (_) {}
      return false;
    } finally {
      state.endTransfer(t);
      state.transfers.removeWhere((x) => x.id == t.id);
      state.setTransferWaiting(t, false); // fuerza a refrescar la pantalla
    }
  }

  /// Empieza a emparejar con [p]. Devuelve el código para mostrar y la respuesta del otro.
  Future<PairStart?> pairStart(Peer p) async {
    if (!p.secure || !p.has('pair')) return null;
    try {
      final nI = Security.randomHex(16);
      final req = await _open(p, 'POST', '/api/pair/commit', null, '');
      req.headers.contentType = ContentType.json;
      req.add(utf8.encode(jsonEncode(
          {'from': state.me.toJson(), 'commit': Security.sha256Hex(nI), 'fp': Security.fingerprint})));
      final res = await req.close().timeout(const Duration(seconds: 8));
      final body = await utf8.decoder.bind(res).join();
      if (res.statusCode != 200) return null;
      final nR = '${(jsonDecode(body) as Map)['n']}';
      final fpR = _seenFp['${p.ip}:${p.tlsPort}'];
      if (fpR == null) return null;
      Future<bool> reveal() async {
        try {
          final r2 = await _open(p, 'POST', '/api/pair/reveal', null, '');
          r2.headers.contentType = ContentType.json;
          r2.add(utf8.encode(jsonEncode({'from': state.me.toJson(), 'n': nI})));
          final res2 = await r2.close().timeout(const Duration(seconds: 100));
          final b2 = await utf8.decoder.bind(res2).join();
          return res2.statusCode == 200 && (jsonDecode(b2) as Map)['accepted'] == true;
        } catch (_) {
          return false;
        }
      }

      return PairStart(Security.pairingCode(fpR, Security.fingerprint, nR, nI),
          fpR, Security.pairingKey(fpR, Security.fingerprint, nR, nI), reveal());
    } catch (_) {
      return null;
    }
  }

  /// Cancela un emparejamiento en curso (o lo deshace si [undoKey] no es null).
  Future<void> pairAbort(Peer p, {String? undoKey}) async {
    try {
      final req = await _open(p, 'POST', '/api/pair/abort', null, undoKey ?? '');
      req.headers.contentType = ContentType.json;
      req.add(utf8.encode(jsonEncode({'from': state.me.toJson(), 'undo': undoKey != null})));
      final res = await req.close().timeout(const Duration(seconds: 6));
      await res.drain<void>();
    } catch (_) {}
  }

  Future<bool> sendText(Peer p, String text,
      {Map<String, dynamic>? group, String? mid, Map<String, dynamic>? reply}) async {
    if (p.web) {
      state.offerWebText(p, text);
      return true;
    }
    try {
      final req = await _open(p, 'POST', '/api/text');
      req.headers.contentType = ContentType.json;
      req.add(utf8.encode(jsonEncode({
        'from': state.me.toJson(),
        'text': text,
        if (group != null) 'group': group,
        if (mid != null) 'mid': mid,
        if (reply != null) 'reply': reply,
      })));
      final res = await req.close().timeout(const Duration(seconds: 15));
      await res.drain<void>();
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  /// Manda el texto del portapapeles para que el otro lo tenga listo para pegar.
  Future<bool> _postJson(Peer p, String path, Map<String, dynamic> body) async {
    try {
      final req = await _open(p, 'POST', path);
      req.headers.contentType = ContentType.json;
      req.add(utf8.encode(jsonEncode({'from': state.me.toJson(), ...body})));
      final res = await req.close().timeout(const Duration(seconds: 8));
      await res.drain<void>();
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  /// Ver juntos: le manda un video de YouTube para que lo abra en una ventanita.
  Future<bool> sendWatch(Peer p, String videoId, int start) async {
    try {
      final req = await _open(p, 'POST', '/api/watch');
      req.headers.contentType = ContentType.json;
      req.add(utf8.encode(jsonEncode({'v': videoId, 't': start})));
      final res = await req.close().timeout(const Duration(seconds: 8));
      await res.drain<void>();
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  /// Compartir sonido: avisa que empezó / cambió / terminó.
  Future<bool> sendCast(Peer p, Map<String, dynamic> m) async {
    try {
      final req = await _open(p, 'POST', '/api/cast');
      req.headers.contentType = ContentType.json;
      req.add(utf8.encode(jsonEncode(m)));
      final res = await req.close().timeout(const Duration(seconds: 8));
      await res.drain<void>();
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  /// Baja la foto de perfil de un equipo (null si no tiene o no se pudo).
  Future<List<int>?> avatarBytes(String peerId) async {
    final p = state.peers[peerId];
    if (p == null || p.web) return null;
    try {
      final req = await _open(p, 'GET', '/api/avatar');
      final res = await req.close().timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) {
        await res.drain<void>();
        return null;
      }
      final out = <int>[];
      await for (final c in res.timeout(const Duration(seconds: 10))) {
        out.addAll(c);
        if (out.length > 400000) return null;
      }
      return out;
    } catch (_) {
      return null;
    }
  }

  /// Pide la ubicación del otro (espera a que acepte). null = no respondió.
  Future<Map<String, dynamic>?> locate(Peer p) async {
    try {
      final req = await _open(p, 'POST', '/api/locate');
      req.headers.contentType = ContentType.json;
      req.add(utf8.encode('{}'));
      final res = await req.close().timeout(const Duration(seconds: 100));
      final body = await utf8.decoder.bind(res).join();
      if (res.statusCode != 200) return null;
      return Map<String, dynamic>.from(jsonDecode(body) as Map);
    } catch (_) {
      return null;
    }
  }

  /// Llamadas: manda una señal (sonar, atender, oferta, respuesta, cortar…).
  /// Si no llega por el camino habitual, prueba el otro (red local ↔ conexión de lejos) y reintenta una vez.
  Future<bool> sendCall(Peer p, Map<String, dynamic> m) async {
    final tried = <String>[];
    Future<bool> go(Peer to, String via) async {
      try {
        final req = await _open(to, 'POST', '/api/call');
        req.headers.contentType = ContentType.json;
        req.add(utf8.encode(jsonEncode(m)));
        final res = await req.close().timeout(const Duration(seconds: 10));
        final body = await utf8.decoder.bind(res).join();
        if (res.statusCode == 200) {
          Trace.add('llamada', '→ ${m['t']} a ${to.name} por $via: ok');
          return true;
        }
        var why = '${res.statusCode}';
        try {
          why += ' ${(jsonDecode(body) as Map)['error'] ?? ''}'.trimRight();
        } catch (_) {}
        tried.add('$via${to.secure ? '' : ' sin cifrar'}${state.pairedKey(to.id).isEmpty ? ' sin clave' : ''}: $why');
        return false;
      } catch (e) {
        tried.add('$via: ${e is TimeoutException ? 'no respondió' : 'sin conexión'}');
        Trace.add('llamada', '→ ${m['t']} a ${to.name} por $via (${to.ip}:${to.secure ? to.tlsPort : to.port}): $e');
        return false;
      }
    }

    final direct = p.ip == '127.0.0.1' ? 'de lejos' : 'red local';
    if (await go(p, direct)) return true;
    // el otro camino: si hay una conexión de lejos abierta con ese equipo, por ahí
    final t = p.ip == '127.0.0.1' ? null : RemoteSessions.tunnelPeer(p.id);
    if (t != null && await go(t, 'de lejos')) return true;
    await Future<void>.delayed(const Duration(milliseconds: 600));
    final again = state.peers[p.id] ?? p;
    if (await go(again, again.ip == '127.0.0.1' ? 'de lejos' : 'red local')) return true;
    lastCallError = tried.join(' · ');
    Trace.add('llamada', '→ ${m['t']} a ${p.name} NO LLEGÓ: $lastCallError');
    return false;
  }

  /// Por qué falló la última señal de llamada (para mostrarlo y poder revisarlo).
  String lastCallError = '';

  /// Notas compartidas: manda las mías y devuelve las del otro (o null si no se pudo).
  Future<List<dynamic>?> syncNotes(Peer p, List<Map<String, dynamic>> notes) async {
    // por una conexión de lejos «solo para llamadas» no se sincroniza nada (el otro lo rechazaría)
    if (p.ip == '127.0.0.1' && RemoteSessions.of(p.id)?.limited == true) return null;
    try {
      final req = await _open(p, 'POST', '/api/notes');
      req.headers.contentType = ContentType.json;
      req.add(utf8.encode(jsonEncode({'from': state.me.toJson(), 'notes': notes})));
      final res = await req.close().timeout(const Duration(seconds: 8));
      final body = await utf8.decoder.bind(res).join();
      if (res.statusCode != 200) return null;
      return (jsonDecode(body) as Map<String, dynamic>)['notes'] as List?;
    } catch (_) {
      return null;
    }
  }

  /// Tiempo de ida y vuelta (ms) de un pedido mínimo, o null.
  Future<int?> speedPing(Peer p) async {
    try {
      final w = Stopwatch()..start();
      final req = await _open(p, 'GET', '/api/speed', {'bytes': '0'});
      final res = await req.close().timeout(const Duration(seconds: 5));
      await res.drain<void>();
      return res.statusCode == 200 ? w.elapsedMilliseconds : null;
    } catch (_) {
      return null;
    }
  }

  /// Baja [bytes] del otro y devuelve megabits por segundo (o null).
  Future<double?> speedDown(Peer p, int bytes) async {
    try {
      final req = await _open(p, 'GET', '/api/speed', {'bytes': '$bytes'});
      final w = Stopwatch()..start();
      final res = await req.close().timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) return null;
      var got = 0;
      await for (final b in res.timeout(const Duration(seconds: 30))) {
        got += b.length;
      }
      final s = w.elapsedMicroseconds / 1e6;
      return got == 0 || s <= 0 ? null : got * 8 / s / 1e6;
    } catch (_) {
      return null;
    }
  }

  /// Sube [bytes] al otro y devuelve megabits por segundo (o null).
  Future<double?> speedUp(Peer p, int bytes) async {
    try {
      final req = await _open(p, 'POST', '/api/speed');
      req.contentLength = bytes;
      final chunk = Uint8List(64 << 10);
      final w = Stopwatch()..start();
      var left = bytes;
      while (left > 0) {
        final k = min(left, chunk.length);
        req.add(k == chunk.length ? chunk : Uint8List.sublistView(chunk, 0, k));
        left -= k;
        if (left % (1 << 20) == 0) await req.flush();
      }
      final res = await req.close().timeout(const Duration(seconds: 30));
      await res.drain<void>();
      final s = w.elapsedMicroseconds / 1e6;
      return res.statusCode == 200 && s > 0 ? bytes * 8 / s / 1e6 : null;
    } catch (_) {
      return null;
    }
  }

  /// Limpieza a distancia: qué se puede limpiar en ese equipo.
  Future<Map<String, dynamic>?> remoteCleanScan(Peer p) async {
    try {
      final req = await _open(p, 'GET', '/api/clean/scan');
      final res = await req.close().timeout(const Duration(seconds: 120)); // buscar puede tardar
      final j = jsonDecode(await utf8.decoder.bind(res).join()) as Map<String, dynamic>;
      return res.statusCode == 200 ? j : {'_error': j['error'] ?? 'Error ${res.statusCode}'};
    } catch (_) {
      return {'_error': 'No se pudo hablar con ${p.name}'};
    }
  }

  /// Limpieza a distancia: borrar lo elegido. Devuelve {freed, deleted, busy} o {_error}.
  /// Energía de otra PC. Devuelve {'ok', 'at'} o {'_error', 'off'}.
  Future<Map<String, dynamic>> power(Peer p, String action, {int minutes = 0}) async {
    try {
      final req = await _open(p, 'POST', '/api/power');
      req.headers.contentType = ContentType.json;
      req.add(utf8.encode(jsonEncode({'from': state.me.toJson(), 'action': action, 'min': minutes})));
      final res = await req.close().timeout(const Duration(seconds: 20));
      final j = jsonDecode(await utf8.decoder.bind(res).join()) as Map<String, dynamic>;
      if (res.statusCode == 200) return j;
      if (j['error'] == 'off') return {...j, '_error': j['msg'], 'off': true};
      return {...j, '_error': j['error'] == 'pairing' ? 'Primero hay que emparejar los equipos' : (j['error'] ?? 'Error ${res.statusCode}')};
    } catch (_) {
      return {'_error': 'Se cortó la conexión con ${p.name}'};
    }
  }

  Future<Map<String, dynamic>> remoteCleanRun(Peer p, String token, List<String> ids) async {
    try {
      final req = await _open(p, 'POST', '/api/clean/run');
      req.headers.contentType = ContentType.json;
      req.add(utf8.encode(jsonEncode({'from': state.me.toJson(), 'token': token, 'ids': ids})));
      final res = await req.close().timeout(const Duration(minutes: 5));
      final j = jsonDecode(await utf8.decoder.bind(res).join()) as Map<String, dynamic>;
      return res.statusCode == 200 ? j : {'_error': j['error'] ?? 'Error ${res.statusCode}'};
    } catch (_) {
      return {'_error': 'Se cortó la conexión con ${p.name}'};
    }
  }

  /// Tiempo de respuesta (ms) o null si no contesta.
  Future<int?> pingMs(Peer p) async {
    final sw = Stopwatch()..start();
    try {
      final req = await _open(p, 'GET', '/api/ping');
      final res = await req.close().timeout(const Duration(seconds: 5));
      await res.drain<void>();
      return res.statusCode == 200 ? sw.elapsedMilliseconds : null;
    } catch (_) {
      return null;
    }
  }

  /// Velocidad de bajada desde ese equipo, en Mbit/s (o null si falló).
  Future<double?> speedTest(Peer p, {int mb = 20}) async {
    try {
      final req = await _open(p, 'GET', '/api/speed', {'mb': '$mb'});
      final sw = Stopwatch()..start();
      final res = await req.close().timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) {
        await res.drain<void>();
        return null;
      }
      var got = 0;
      await for (final c in res.timeout(const Duration(seconds: 20))) {
        got += c.length;
      }
      final secs = sw.elapsedMicroseconds / 1e6;
      return secs <= 0 ? null : got * 8 / secs / 1e6;
    } catch (_) {
      return null;
    }
  }

  /// Abrir un link en la PC. Devuelve null si salió bien, o el error.
  Future<String?> openUrlOn(Peer p, String url) async {
    try {
      final req = await _open(p, 'POST', '/api/open/url');
      req.headers.contentType = ContentType.json;
      req.add(utf8.encode(jsonEncode({'from': state.me.toJson(), 'url': url})));
      final res = await req.close().timeout(const Duration(seconds: 15));
      final body = await utf8.decoder.bind(res).join();
      if (res.statusCode == 200) return null;
      return '${(jsonDecode(body) as Map)['error'] ?? 'Error ${res.statusCode}'}';
    } catch (_) {
      return 'No se pudo hablar con ${p.name}';
    }
  }

  /// Manda un archivo y la PC lo abre con su programa. Devuelve null si salió bien, o el error.
  Future<String?> openFileOn(Peer p, String path, String name, {void Function(double)? onProgress}) async {
    try {
      final len = await File(path).length();
      final req = await _open(p, 'POST', '/api/open/file', {'name': name});
      req.contentLength = len;
      var sent = 0;
      await req.addStream(File(path).openRead().map((c) {
        sent += c.length;
        onProgress?.call(len == 0 ? 1 : sent / len);
        return c;
      }));
      final res = await req.close().timeout(const Duration(seconds: 60));
      final body = await utf8.decoder.bind(res).join();
      if (res.statusCode != 200) return '${(jsonDecode(body) as Map)['error'] ?? 'Error ${res.statusCode}'}';
      final j = jsonDecode(body) as Map;
      return j['opened'] == false ? 'Se guardó en Recibidos de la PC, pero no se abrió (los programas no se abren solos)' : null;
    } catch (_) {
      return 'Se cortó la conexión con ${p.name}';
    }
  }

  /// Conexión de walkie-talkie con un emparejado.
  Future<WebSocket?> talk(Peer p) => _wsConnect(p, '/api/talk');

  /// Conexión para mandar la pantalla del celular a una PC emparejada.
  Future<WebSocket?> mirror(Peer p) => _wsConnect(p, '/api/mirror');

  /// Conexión para mostrar fotos en pantalla completa en una PC emparejada.
  Future<WebSocket?> slideshow(Peer p) => _wsConnect(p, '/api/show');

  Future<WebSocket?> _wsConnect(Peer p, String path) async {
    final key = state.pairedKey(p.id);
    if (!p.secure || key.isEmpty) return null;
    try {
      final ws = await WebSocket.connect(
        'wss://${p.ip}:${p.tlsPort}$path',
        headers: {'x-wd-auth': Security.authHeader(state.me.id, key, 'GET', path)},
        customClient: _https,
      ).timeout(const Duration(seconds: 8));
      ws.pingInterval = const Duration(seconds: 5);
      return ws;
    } catch (_) {
      return null;
    }
  }

  /// Le pide a un equipo propio que se actualice. Devuelve el mensaje para mostrar.
  Future<String> askUpdate(Peer p) async {
    try {
      final req = await _open(p, 'POST', '/api/update');
      final res = await req.close().timeout(const Duration(seconds: 25));
      final body = await utf8.decoder.bind(res).join();
      Map j = const {};
      try {
        j = jsonDecode(body) as Map;
      } catch (_) {}
      if (res.statusCode == 403) {
        return j['error'] == 'own'
            ? '${p.name} no te tiene como equipo propio. En ese equipo: Contactos → Invitar / más → tu menú → «Dejar entrar sin preguntar».'
            : '${p.name} no aceptó el pedido (no están emparejados).';
      }
      if (res.statusCode != 200) return '${p.name} respondió con error ${res.statusCode}.';
      if ('${j['latest']}' == '${j['current']}') return '${p.name} ya está al día (${j['current']}).';
      return j['admin'] == true
          ? '${p.name} empezó a actualizarse a ${j['latest']}, pero Windows va a pedir permiso en esa pantalla (hace falta actualizarla una vez a mano).'
          : '${p.name} se está actualizando a ${j['latest']}. Se va a desconectar y vuelve sola en un minuto.';
    } catch (_) {
      return 'No se pudo avisar a ${p.name}.';
    }
  }

  /// Conexión para controlar la PC. Devuelve null y un motivo si no se pudo.
  Future<(WebSocket?, String?)> remoteControl(Peer p) async {
    if (!p.secure) return (null, 'Hace falta que los dos equipos estén cifrados y emparejados');
    await _ensureFull(p); // si estaba conectado «solo para llamar», primero la conexión completa
    if (p.ip == '127.0.0.1' && RemoteSessions.of(p.id)?.limited == true) {
      return (null, '${p.name} está conectado solo para llamadas y no dio la conexión completa. En esa PC: Contactos → Invitar / más → tu menú → «Dejar entrar sin preguntar».');
    }
    // por la conexión de lejos se firma con la clave de esa conexión
    final sk = p.ip == '127.0.0.1' ? RemoteSessions.sessionKeyOf(p.id) : '';
    final key = sk.isNotEmpty ? sk : state.pairedKey(p.id);
    if (key.isEmpty) return (null, 'Primero emparejá este celular con la PC');
    try {
      final ws = await WebSocket.connect(
        'wss://${p.ip}:${p.tlsPort}/api/remote',
        headers: {'x-wd-auth': Security.authHeader(state.me.id, key, 'GET', '/api/remote')},
        customClient: _https,
      ).timeout(const Duration(seconds: 8));
      ws.pingInterval = const Duration(seconds: 5);
      return (ws, null);
    } catch (e) {
      Trace.add('control', 'no se pudo abrir el control de ${p.name} (${p.ip == '127.0.0.1' ? 'de lejos' : 'red local'}): $e');
      return (null, 'La PC no lo permite: en esa PC abrí Configuración y activá "Permitir control a distancia" (o marcá este equipo como propio)');
    }
  }

  Future<bool> sendNotification(Peer p, String app, String title, String text) =>
      _postJson(p, '/api/notif', {'app': app, 'title': title, 'text': text});

  /// Impresoras de la PC: (lista, predeterminada) o null si no se pudo.
  Future<(List<String>, String?)?> printers(Peer p) async {
    final j = await _getJson(p, '/api/printers');
    if (j == null || j['_error'] != null) return null;
    return ([for (final x in j['printers'] as List) '$x'], j['default'] as String?);
  }

  /// Manda las páginas (JPEG) a imprimir. Devuelve null si salió bien o el error.
  Future<String?> printPages(Peer p, List<String> pages,
      {String? printer, int copies = 1, String name = 'WiFiDrop', void Function(int done)? onPage}) async {
    final job = _randomId().replaceAll(RegExp(r'[^A-Za-z0-9]'), '');
    for (var i = 0; i < pages.length; i++) {
      try {
        final req = await _open(p, 'POST', '/api/print', {
          'job': job,
          'i': '$i',
          'n': '${pages.length}',
          'printer': printer ?? '',
          'copies': '$copies',
          'name': name,
        });
        req.headers.contentType = ContentType('image', 'jpeg');
        await req.addStream(File(pages[i]).openRead());
        // la última espera a que la PC termine de mandar a la impresora
        final res = await req.close().timeout(Duration(seconds: i == pages.length - 1 ? 180 : 60));
        final body = await utf8.decoder.bind(res).join();
        if (res.statusCode != 200) {
          try {
            return '${(jsonDecode(body) as Map)['error']}';
          } catch (_) {
            return 'Error ${res.statusCode}';
          }
        }
        onPage?.call(i + 1);
      } catch (e) {
        return 'Se cortó la conexión con ${p.name}';
      }
    }
    return null;
  }

  /// Partida o jugada de un juego del chat.
  Future<bool> sendGame(Peer p, String mid, Map<String, dynamic> game) =>
      _postJson(p, '/api/game', {'mid': mid, 'game': Game.wire(game)});

  /// Tetris de a dos: estado en vivo.
  Future<bool> sendTetris(Peer p, Map<String, dynamic> live) => _postJson(p, '/api/tetris', live);

  /// Aviso sobre mensajes: {op: read, mids} · {op: del, mid} · {op: edit, mid, text} (con group si es de un grupo).
  Future<bool> sendMsgOp(Peer p, Map<String, dynamic> op) async => p.web || !p.has('msgop') ? false : await _postJson(p, '/api/msgop', op);

  /// Reacción a un mensaje (vacío = quitarla).
  Future<bool> sendReaction(Peer p, String mid, String emoji, {Map<String, dynamic>? group}) =>
      _postJson(p, '/api/react', {'mid': mid, 'emoji': emoji, if (group != null) 'group': group});

  Future<bool> sendStatus(Peer p, Map<String, dynamic> st) => _postJson(p, '/api/status', {'status': st});

  Future<bool> ring(Peer p, bool on) => _postJson(p, '/api/ring', {'on': on});

  Future<bool> sendClipboard(Peer p, String text, {bool auto = false}) async {
    if (auto) return _postJson(p, '/api/clip', {'text': text, 'auto': true});
    if (p.web) {
      state.offerWebText(p, text);
      return true;
    }
    // Versión vieja sin portapapeles: llega como mensaje común (no se copia solo)
    if (!p.has('clip')) return sendText(p, '📋 $text');
    try {
      final req = await _open(p, 'POST', '/api/clip');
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
  /// Por qué no se pudo la última conexión directa (para mostrarlo).
  String lastHostError = '';

  Future<bool> connectHost(String host, {String? id}) async {
    final parts = host.split(':');
    final p = Peer(
      id: 'tmp',
      name: host,
      type: DeviceType.desktop,
      ip: parts[0],
      port: parts.length > 1 ? int.tryParse(parts[1]) ?? AppState.httpPort : AppState.httpPort,
    );
    lastHostError = '';
    try {
      final req = await _open(p, 'POST', '/api/hello');
      req.headers.contentType = ContentType.json;
      req.add(utf8.encode(jsonEncode({'from': state.me.toJson()})));
      final res = await req.close().timeout(const Duration(seconds: 6));
      var body = await utf8.decoder.bind(res).join();
      if (res.statusCode == 404) {
        // Versión vieja sin /api/hello: al menos lo vemos nosotros (vía /api/ping)
        final ping = await _open(p, 'GET', '/api/ping');
        final pr = await ping.close().timeout(const Duration(seconds: 6));
        body = await utf8.decoder.bind(pr).join();
        if (pr.statusCode != 200) {
          lastHostError = 'respondió, pero con error ${pr.statusCode}';
          return false;
        }
      } else if (res.statusCode == 403 && id != null && state.pairedKey(id).isNotEmpty && parts.length > 2 && (int.tryParse(parts[2]) ?? 0) > 0) {
        // solo acepta emparejados, y estoy emparejado con él: me presento de nuevo, firmado y por el canal cifrado
        final sp = Peer(id: id, name: host, type: DeviceType.desktop, ip: parts[0], port: p.port, tlsPort: int.parse(parts[2]), caps: const ['tls']);
        final r2 = await _open(sp, 'POST', '/api/hello');
        r2.headers.contentType = ContentType.json;
        r2.add(utf8.encode(jsonEncode({'from': state.me.toJson()})));
        final res2 = await r2.close().timeout(const Duration(seconds: 6));
        body = await utf8.decoder.bind(res2).join();
        if (res2.statusCode != 200) {
          lastHostError = 'respondió, pero no aceptó mi firma (error ${res2.statusCode})';
          return false;
        }
      } else if (res.statusCode != 200) {
        // llegó hasta el otro equipo, pero no lo dejó pasar (no es el router)
        lastHostError = res.statusCode == 403 ? 'respondió, pero solo acepta equipos emparejados' : 'respondió, pero con error ${res.statusCode}';
        return false;
      }
      final info = jsonDecode(body) as Map<String, dynamic>;
      state.upsertPeer(Peer.fromJson(info, ip: p.ip)..port = p.port);
      // respondió por la red local: cuenta como visto en esta red (para que no vuelva solo al camino de lejos)
      if (p.ip != '127.0.0.1') state.peers['${info['id']}']?.lanAt = DateTime.now();
      return true;
    } catch (e) {
      lastHostError = e is TimeoutException ? 'no contestó a tiempo' : 'no se llega ($e)';
      return false;
    }
  }

  /// Manda archivos. Todo envío pasa por acá: también se registra en las estadísticas.
  Future<SendResult> sendFiles(Peer p, List<OutFile> files,
      {Map<int, String>? thumbs, int? voiceMs, Map<String, dynamic>? group, bool chat = false}) async {
    final r = await _sendFiles(p, files, thumbs: thumbs, voiceMs: voiceMs, group: group, chat: chat);
    if (r == SendResult.ok) UsageStats.recordSent(p, files.fold(0, (a, f) => a + f.size), files.length);
    return r;
  }

  Future<SendResult> _sendFiles(Peer p, List<OutFile> files,
      {Map<int, String>? thumbs, int? voiceMs, Map<String, dynamic>? group, bool chat = false}) async {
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
      final ask = await _open(p, 'POST', '/api/ask');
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
        if (group != null) 'group': group,
        if (chat) 'chat': true,
        if (thumbs != null && thumbs.isNotEmpty && p.has('preview'))
          'thumbs': {for (final e in thumbs.entries) '${e.key}': e.value},
      })));
      final res = await ask.close();
      final body = await utf8.decoder.bind(res).join();
      if (res.statusCode == 403) return body.contains('pairing') ? SendResult.needsPairing : SendResult.rejected;
      if (res.statusCode != 200) return SendResult.failed;
      final sid = '${(jsonDecode(body) as Map<String, dynamic>)['session']}';
      state.transferAccepted(t);

      // 2) Enviar los archivos: hasta 3 a la vez (mucho más rápido con muchos archivos chicos).
      //    Si se corta el WiFi, cada uno reintenta desde donde quedó.
      final progress = List<int>.filled(files.length, 0);
      void report() => state.updateTransfer(t, progress.fold(0, (a, b) => a + b));
      final active = <HttpClientRequest>{};
      t.onCancel = (notifyPeer) {
        for (final r in active.toList()) {
          r.abort(const _Cancelled());
        }
        if (notifyPeer) notifyCancel(p, tid);
      };

      Future<SendResult?> sendOne(int i) async {
        final f = files[i];
        var offset = 0;
        var attempts = 0;
        while (true) {
          if (t.cancelled) return SendResult.cancelled;
          HttpClientRequest? up;
          try {
            up = await _open(p, 'POST', '/api/upload', {'session': sid, 'index': '$i', 'offset': '$offset'});
            active.add(up);
            up.headers.contentType = ContentType.binary;
            up.contentLength = f.size - offset;
            var here = offset;
            // Vigilante: si en 15 s no avanza nada (WiFi caído), cortar para reintentar
            var last = DateTime.now();
            final req = up;
            final watchdog = Timer.periodic(const Duration(seconds: 3), (_) {
              if (DateTime.now().difference(last).inSeconds > 15) req.abort(const SocketException('sin progreso'));
            });
            HttpClientResponse r;
            String rb;
            try {
              await up.addStream(File(f.path).openRead(offset).map((chunk) {
                here += chunk.length;
                last = DateTime.now();
                progress[i] = here;
                report();
                return chunk;
              }));
              last = DateTime.now();
              r = await up.close();
              rb = await utf8.decoder.bind(r).join();
            } finally {
              watchdog.cancel();
              active.remove(up);
            }
            if (r.statusCode == 200) {
              progress[i] = f.size;
              report();
              return null; // listo
            }
            if (r.statusCode == 409) {
              offset = ((jsonDecode(rb) as Map)['have'] as num).toInt();
              continue;
            }
            if (r.statusCode == 403) return t.cancelled ? SendResult.cancelled : SendResult.failed;
            throw HttpException('HTTP ${r.statusCode}');
          } catch (_) {
            if (up != null) active.remove(up);
            if (t.cancelled) return SendResult.cancelled;
            if (!p.has('resume') || ++attempts > 12) return SendResult.failed;
            state.setTransferWaiting(t, true, 'Reconectando… (intento $attempts de 12)');
            await Future<void>.delayed(Duration(seconds: min(2 * attempts, 10)));
            if (t.cancelled) return SendResult.cancelled;
            // Preguntar cuánto llegó para seguir desde ahí
            try {
              final g = await _open(p, 'GET', '/api/upload', {'session': sid, 'index': '$i'});
              final gr = await g.close().timeout(const Duration(seconds: 6));
              final gb = await utf8.decoder.bind(gr).join();
              if (gr.statusCode == 200) offset = ((jsonDecode(gb) as Map)['have'] as num).toInt();
              if (gr.statusCode == 403) return SendResult.failed; // el receptor descartó la sesión
            } catch (_) {}
            state.setTransferWaiting(t, false);
          }
        }
      }

      var next = 0;
      SendResult? failure;
      Future<void> worker() async {
        while (failure == null && !t.cancelled) {
          final i = next++;
          if (i >= files.length) return;
          final r = await sendOne(i);
          if (r != null) failure ??= r;
        }
      }

      // Versiones viejas (sin reanudar) reciben de a uno, como antes
      final workers = p.has('resume') ? min(3, files.length) : 1;
      await Future.wait(List.generate(workers, (_) => worker()));
      if (t.cancelled) return SendResult.cancelled;
      if (failure != null) return failure!;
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
