import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

import 'notifier.dart';
import 'state.dart';

/// Descubrimiento de dispositivos en la red local mediante UDP
/// (multicast + broadcast, para funcionar en la mayor cantidad de routers).
class Discovery {
  static const port = 53317;
  static final group = InternetAddress('224.0.0.170');

  final AppState state;
  RawDatagramSocket? _sock;

  /// Si está escuchando anuncios de otros equipos.
  bool get running => _sock != null;
  Timer? _timer;
  List<InternetAddress> _broadcasts = [InternetAddress('255.255.255.255')];
  int _tick = 0;

  /// Se usa para refrescar las conexiones agregadas a mano por IP.
  Future<bool> Function(String host)? manualConnect;

  Discovery(this.state);

  Future<void> start() async {
    if (Platform.isAndroid) {
      // Android descarta paquetes multicast si no se toma este "lock".
      try {
        await const MethodChannel('wifidrop/net').invokeMethod('acquireMulticastLock');
      } catch (_) {}
    }
    final s = await RawDatagramSocket.bind(InternetAddress.anyIPv4, port, reuseAddress: true);
    s.broadcastEnabled = true;
    try {
      s.joinMulticast(group);
    } catch (_) {}
    s.listen((ev) {
      if (ev != RawSocketEvent.read) return;
      final d = s.receive();
      if (d != null) _handle(d);
    });
    _sock = s;
    await _refreshBroadcasts();
    announce(ask: true);
    _timer = Timer.periodic(const Duration(seconds: 3), (_) async {
      _tick++;
      // Con la app en segundo plano y sin nada en curso se anuncia la mitad de veces (ahorra batería);
      // igual se contesta al instante cuando otro equipo pregunta quién está.
      final calm = Platform.isAndroid && !Notifier.inForeground && state.transfers.isEmpty;
      // (en modo ahorro, una de cada tres: cada 9 segundos)
      if (calm && (state.batterySaver ? _tick % 3 != 0 : _tick.isOdd)) {
        state.prunePeers(const Duration(seconds: 15));
        return;
      }
      if (_tick % 10 == 0) await _refreshBroadcasts();
      announce();
      if (_tick % (calm ? 4 : 2) == 0) {
        for (final h in [...state.manualHosts, ...state.autoHosts.values]) {
          manualConnect?.call(h);
        }
      }
      state.prunePeers(const Duration(seconds: 15));
    });
  }

  /// Direcciones de broadcast de cada red (asumiendo máscara /24, la más común en casas).
  Future<void> _refreshBroadcasts() async {
    final list = <InternetAddress>[InternetAddress('255.255.255.255')];
    try {
      for (final i in await NetworkInterface.list(type: InternetAddressType.IPv4)) {
        for (final a in i.addresses) {
          final parts = a.address.split('.');
          if (parts.length == 4 && !a.isLoopback) {
            list.add(InternetAddress('${parts[0]}.${parts[1]}.${parts[2]}.255'));
          }
        }
      }
    } catch (_) {}
    _broadcasts = list;
  }

  void announce({bool ask = false, bool bye = false, InternetAddress? to}) {
    final s = _sock;
    if (s == null) return;
    final msg = utf8.encode(jsonEncode({'app': 'wifidrop', 'v': 1, ...state.me.toJson(), 'ask': ask, 'bye': bye}));
    void send(InternetAddress a) {
      try {
        s.send(msg, a, port);
      } catch (_) {}
    }

    if (to != null) {
      send(to);
      return;
    }
    send(group);
    for (final b in _broadcasts) {
      send(b);
    }
  }

  void _handle(Datagram d) {
    try {
      final m = jsonDecode(utf8.decode(d.data));
      if (m is! Map<String, dynamic> || m['app'] != 'wifidrop' || m['id'] == state.me.id) return;
      if (m['bye'] == true) {
        state.removePeer('${m['id']}');
        return;
      }
      final isNew = state.upsertPeer(Peer.fromJson(m, ip: d.address.address));
      state.peers['${m['id']}']?.lanAt = DateTime.now();
      if (m['ask'] == true || isNew) announce(to: d.address);
      if (isNew) onNewPeer?.call(state.peers[m['id']]);
    } catch (_) {}
  }

  /// Avisa cuando aparece un equipo (para entregar envíos pendientes, informar batería, etc.).
  static void Function(Peer?)? onNewPeer;

  void stop() {
    announce(bye: true);
    _timer?.cancel();
    _sock?.close();
  }
}
