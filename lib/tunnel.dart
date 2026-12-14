import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Un caño de mensajes entre dos equipos lejanos (por ejemplo, un canal de datos WebRTC).
/// Lo único que necesita el túnel: mandar bloques de bytes en orden y recibirlos.
abstract class TunnelLink {
  /// Manda un bloque; el Future termina cuando hay lugar para seguir mandando (para no llenar la memoria).
  Future<void> send(Uint8List data);
  Stream<Uint8List> get messages;
  Future<void> close();
}

/// Túnel TCP sobre un [TunnelLink]: hace que el equipo lejano parezca estar en la misma red.
///
/// Cada lado abre un puerto local (127.0.0.1:[localPort]); lo que se conecta ahí viaja por el
/// caño y del otro lado se conecta al servidor de WiFiDrop de ese equipo ([targetPort]).
/// Así todo lo que ya existe (enviar, chat, notas, control remoto, juegos) anda sin cambios.
class Tunnel {
  static const _open = 0, _data = 1, _close = 2, _control = 3, _ping = 4;
  static const chunk = 16 * 1024;

  final TunnelLink link;
  /// Puertos de los servidores propios a los que se conecta lo que llega (por ejemplo, el común y el cifrado).
  final List<int> targets;
  final bool initiator; // decide si los números de conexión son pares o impares (para no chocar)
  final List<ServerSocket> _servers = [];
  final Map<int, Socket> _socks = {};
  final Map<int, List<Uint8List>> _pending = {}; // datos que llegan antes de terminar de conectar
  int _nextId;
  StreamSubscription<Uint8List>? _sub;
  Timer? _pinger;

  /// Última vez que pasaron datos de verdad (no avisos internos): para el corte por inactividad.
  DateTime lastActivity = DateTime.now();

  /// Mensajes de control (JSON) que manda el otro lado: hora de corte, nombre, etc.
  final _controls = StreamController<Map<String, dynamic>>(); // guarda los que llegan antes de escuchar
  Stream<Map<String, dynamic>> get controls => _controls.stream;

  /// Se completa cuando el túnel se cierra (por el otro, por error o a mano).
  final Completer<void> closed = Completer<void>();

  Tunnel(this.link, {int? targetPort, List<int>? targets, int remoteTargets = 1, required this.initiator})
      : targets = targets ?? [targetPort ?? 0],
        _remoteTargets = remoteTargets,
        _nextId = initiator ? 1 : 2;

  /// Cuántos servidores tiene el otro lado (se abre un puerto local por cada uno).
  final int _remoteTargets;

  /// Puerto local para llegar al servidor número [i] del otro lado.
  int localPortFor(int i) => i < _servers.length ? _servers[i].port : 0;
  int get localPort => localPortFor(0);

  /// Abre los puertos locales y empieza a escuchar el caño. Devuelve el primer puerto local.
  Future<int> start() async {
    for (var i = 0; i < _remoteTargets; i++) {
      final srv = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      _servers.add(srv);
      srv.listen((sock) => _accept(sock, i), onError: (_) {});
    }
    _sub = link.messages.listen(_onMessage, onDone: close, onError: (_) => close());
    _pinger = Timer.periodic(const Duration(seconds: 15), (_) => _send(_ping, 0, Uint8List(0)));
    return localPort;
  }

  Future<void> sendControl(Map<String, dynamic> msg) => _send(_control, 0, Uint8List.fromList(utf8.encode(jsonEncode(msg))));

  Future<void> _send(int type, int id, Uint8List payload) async {
    if (closed.isCompleted) return;
    final b = Uint8List(5 + payload.length);
    b[0] = type;
    ByteData.sublistView(b).setUint32(1, id);
    b.setRange(5, b.length, payload);
    try {
      await link.send(b);
    } catch (_) {
      await close();
    }
  }

  void _accept(Socket s, int target) {
    final id = _nextId;
    _nextId += 2;
    _socks[id] = s;
    _send(_open, id, Uint8List.fromList([target]));
    _pipe(id, s);
  }

  /// Lo que llega del socket local se manda por el caño, en pedazos y respetando el ritmo del caño.
  void _pipe(int id, Socket s) {
    late StreamSubscription<Uint8List> sub;
    sub = s.listen((data) async {
      lastActivity = DateTime.now();
      sub.pause();
      for (var i = 0; i < data.length; i += chunk) {
        final end = i + chunk < data.length ? i + chunk : data.length;
        await _send(_data, id, Uint8List.sublistView(data, i, end));
      }
      sub.resume();
    }, onDone: () {
      if (_socks.remove(id) != null) _send(_close, id, Uint8List(0));
    }, onError: (_) {
      if (_socks.remove(id) != null) _send(_close, id, Uint8List(0));
    }, cancelOnError: true);
  }

  Future<void> _onMessage(Uint8List b) async {
    if (b.length < 5) return;
    final type = b[0];
    final id = ByteData.sublistView(b).getUint32(1);
    final payload = Uint8List.sublistView(b, 5);
    switch (type) {
      case _open:
        // el otro abrió una conexión: la conectamos a nuestro propio WiFiDrop
        _pending[id] = [];
        try {
          final t = payload.isEmpty ? 0 : payload[0];
          if (t >= targets.length || targets[t] <= 0) throw StateError('sin servidor');
          final s = await Socket.connect(InternetAddress.loopbackIPv4, targets[t], timeout: const Duration(seconds: 5));
          s.setOption(SocketOption.tcpNoDelay, true);
          final wait = _pending.remove(id);
          if (wait == null) {
            // la cerraron mientras conectábamos
            s.destroy();
            return;
          }
          _socks[id] = s;
          for (final w in wait) {
            s.add(w);
          }
          _pipe(id, s);
        } catch (_) {
          _pending.remove(id);
          _send(_close, id, Uint8List(0));
        }
      case _data:
        lastActivity = DateTime.now();
        final s = _socks[id];
        if (s != null) {
          s.add(payload);
        } else {
          _pending[id]?.add(Uint8List.fromList(payload));
        }
      case _close:
        _pending.remove(id);
        final s = _socks.remove(id);
        try {
          await s?.flush();
        } catch (_) {}
        s?.destroy();
      case _control:
        try {
          _controls.add(Map<String, dynamic>.from(jsonDecode(utf8.decode(payload)) as Map));
        } catch (_) {}
      case _ping:
        break;
    }
  }

  Future<void> close() async {
    if (closed.isCompleted) return;
    closed.complete();
    _pinger?.cancel();
    await _sub?.cancel();
    final open = _socks.values.toList();
    _socks.clear();
    for (final s in open) {
      s.destroy();
    }
    _pending.clear();
    for (final srv in _servers) {
      await srv.close();
    }
    unawaited(_controls.close()); // sin esperar: si nadie escucha, nunca termina
    try {
      await link.close();
    } catch (_) {}
  }
}

/// Dos caños unidos en memoria (para probar el túnel sin internet).
class MemoryLinkPair {
  late final MemoryLink a, b;
  MemoryLinkPair() {
    final ab = StreamController<Uint8List>(), ba = StreamController<Uint8List>();
    a = MemoryLink(ab, ba.stream);
    b = MemoryLink(ba, ab.stream);
  }
}

class MemoryLink implements TunnelLink {
  final StreamController<Uint8List> _out;
  @override
  final Stream<Uint8List> messages;
  MemoryLink(this._out, this.messages);
  @override
  Future<void> send(Uint8List data) async {
    if (!_out.isClosed) _out.add(Uint8List.fromList(data));
  }

  @override
  Future<void> close() async {
    if (!_out.isClosed) await _out.close();
  }
}
