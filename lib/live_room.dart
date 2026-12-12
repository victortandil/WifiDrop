import 'dart:async';

import 'package:flutter/material.dart';

import 'game_page.dart';
import 'games.dart';
import 'main.dart';
import 'state.dart';

/// Sala de un juego en vivo con varios equipos.
/// Todo pasa por el anfitrión (el que creó la partida): los invitados le mandan a él
/// y él reenvía a los demás. Así los invitados no necesitan estar unidos entre sí.
class LiveRoom {
  final String mid, me, host;
  final List<String> players;
  final Map<String, String> names;
  final _out = StreamController<(String, Map<String, dynamic>)>.broadcast();
  StreamSubscription? _sub;
  final Map<String, DateTime> heard = {};

  LiveRoom._(this.mid, this.me, this.host, this.players, this.names);

  /// Arma la sala a partir de la partida guardada en el chat.
  factory LiveRoom.of(Game g, String mid, String me) {
    final ids = [for (final x in (g.x['players'] as List? ?? [g.a, g.b])) '$x'];
    final names = <String, String>{g.a: g.aName, g.b: g.bName};
    final n = g.x['names'];
    if (n is Map) {
      for (final e in n.entries) {
        names['${e.key}'] = '${e.value}';
      }
    }
    return LiveRoom._(mid, me, g.a, ids, names);
  }

  bool get isHost => me == host;
  List<String> get others => players.where((p) => p != me).toList();
  String name(String id) => id == me ? 'Vos' : (appState.peers[id]?.name ?? names[id] ?? 'Jugador');

  /// Lo que llega de los demás: (quién lo mandó de verdad, datos).
  Stream<(String, Map<String, dynamic>)> get stream => _out.stream;

  void start() {
    _sub = appState.tetrisLive.listen((e) {
      final (peer, d) = e;
      if (d['mid'] != mid || !players.contains(peer)) return;
      // el anfitrión reenvía; un invitado sólo acepta "src" si viene del anfitrión
      final src = peer == host && d['src'] is String ? d['src'] as String : peer;
      if (!players.contains(src) || src == me) return;
      heard[src] = DateTime.now();
      // lo que sólo le sirve al anfitrión (palanca, teclas) no se reenvía
      if (isHost && peer != host && d['ev'] != 'pad' && d['ev'] != 'in') {
        for (final o in others) {
          if (o != src) _post(o, {...d, 'src': src});
        }
      }
      _out.add((src, d));
    });
  }

  void dispose() {
    _sub?.cancel();
    _out.close();
  }

  /// Manda a todos (el invitado se lo manda al anfitrión, que reenvía).
  Future<void> send(Map<String, dynamic> data) async {
    final body = {...data, 'mid': mid};
    if (isHost) {
      await Future.wait([for (final o in others) _post(o, body)]);
    } else {
      await _post(host, body);
    }
  }

  /// Sólo al anfitrión (por ejemplo, las teclas en Mordisco).
  Future<void> sendHost(Map<String, dynamic> data) => _post(host, {...data, 'mid': mid});

  Future<void> _post(String id, Map<String, dynamic> body) async {
    final p = appState.peers[id];
    if (p == null) return;
    await client.sendTetris(p, body);
  }

  /// Hace cuánto no se sabe nada de [id] (segundos).
  double silence(String id) => heard[id] == null ? 1e9 : DateTime.now().difference(heard[id]!).inMilliseconds / 1000;

  /// Copias de la partida en los chats (el anfitrión la tiene en el chat de cada invitado).
  List<ChatMessage> messages() => [
        for (final o in others)
          ...?appState.chats[o]?.where((x) => x.id == mid),
      ];

  /// Guarda el resultado en todas las copias.
  void record(String winner, Map<String, int> scores) {
    for (final m in messages()) {
      if (m.game == null) continue;
      final g = Game.fromJson(m.game!)..finishLive(winner, scores);
      appState.updateGame(m, g.toJson());
    }
  }
}

/// Crea una partida en vivo con varios equipos y la manda a cada uno.
/// Devuelve el id de la partida y el chat donde quedó (el del primer invitado).
Future<(String, String)?> createRoom(String type, List<String> ids, {String? rematchOf}) async {
  if (ids.isEmpty) return null;
  final me = appState.me;
  final g = Game(type: type, a: me.id, b: ids.first, aName: me.name, bName: appState.chatName(ids.first));
  g.x['players'] = [me.id, ...ids];
  g.x['names'] = {me.id: me.name, for (final i in ids) i: appState.chatName(i)};
  if (rematchOf != null) g.x['re'] = rematchOf;
  String? mid;
  for (final id in ids) {
    final m = appState.addOutgoingGame(id, g.toJson(), mid: mid);
    mid ??= m.id;
    final p = appState.peers[id];
    if (p == null || !await client.sendGame(p, m.id, g.toJson())) appState.setMsgStatus(m, MsgStatus.failed);
  }
  return (mid!, ids.first);
}


/// Envuelve la pantalla de un juego: si quien jugó con vos propone la revancha
/// de esta partida, pregunta acá mismo si querés jugarla (sin volver al chat).
class RematchWatch extends StatefulWidget {
  final String mid;
  final Widget child;
  const RematchWatch({super.key, required this.mid, required this.child});

  @override
  State<RematchWatch> createState() => _RematchWatchState();
}

class _RematchWatchState extends State<RematchWatch> {
  StreamSubscription? _sub;
  bool _asking = false;

  @override
  void initState() {
    super.initState();
    _sub = appState.rematchIn.listen((e) async {
      final (peer, newMid, old) = e;
      if (old != widget.mid || _asking || !mounted || widget.mid.isEmpty) return;
      _asking = true;
      final name = appState.chatName(peer);
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          icon: const Text('🔁', style: TextStyle(fontSize: 40)),
          title: Text('$name quiere la revancha'),
          content: const Text('¿Jugás otra partida?'),
          actionsAlignment: MainAxisAlignment.center,
          actions: [
            OutlinedButton.icon(onPressed: () => Navigator.pop(c, false), icon: const Icon(Icons.close_rounded), label: const Text('Ahora no')),
            FilledButton.icon(onPressed: () => Navigator.pop(c, true), icon: const Icon(Icons.play_arrow_rounded), label: const Text('¡Dale!')),
          ],
        ),
      );
      _asking = false;
      if (ok == true && mounted) openGame(context, peer, newMid, replace: true);
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
