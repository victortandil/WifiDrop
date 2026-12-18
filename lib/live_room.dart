import 'dart:async';

import 'package:flutter/material.dart';

import 'game_page.dart';
import 'games.dart';
import 'far_trust.dart';
import 'main.dart';
import 'state.dart';

/// Aviso arriba de todo cuando alguien sale de una partida en vivo o pierde la conexión.
class LiveAlert {
  final String mid, text;
  final bool bad; // true = salió o se cortó; false = volvió (se va solo)
  const LiveAlert(this.mid, this.text, {this.bad = true});
}

class LiveAlerts {
  static final ValueNotifier<LiveAlert?> current = ValueNotifier(null);
  static final navKey = GlobalKey<NavigatorState>();
  static void show(LiveAlert a) {
    current.value = a;
    if (!a.bad) {
      Future.delayed(const Duration(seconds: 4), () {
        if (current.value == a) current.value = null;
      });
    }
  }
}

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
  Timer? _hb, _watch;
  final Set<String> _left = {}, _lost = {};
  /// La partida terminó: salir ya no es «abandonar».
  bool over = false;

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

  // ---------- Mensajitos entre los jugadores, sin salir del juego ----------
  /// (quién, texto, cuándo). Solo los de esta partida; no quedan guardados.
  final List<(String, String, DateTime)> says = [];
  static final ValueNotifier<int> said = ValueNotifier(0);

  void say(String text) {
    text = text.trim();
    if (text.isEmpty) return;
    if (text.length > 200) text = text.substring(0, 200);
    _said(me, text);
    send({'ev': 'say', 't': text});
    for (final o in others) {
      appState.logGameSay(o, text, mine: true);
    }
  }

  void _said(String who, String text) {
    says.add((who, text, DateTime.now()));
    if (says.length > 30) says.removeAt(0);
    said.value++;
  }

  /// La partida en vivo abierta ahora (para ofrecer llamar a los demás jugadores).
  static final ValueNotifier<LiveRoom?> active = ValueNotifier(null);

  bool get isHost => me == host;
  List<String> get others => players.where((p) => p != me).toList();
  String name(String id) => id == me ? 'Vos' : (appState.peers[id]?.name ?? names[id] ?? 'Jugador');

  /// Lo que llega de los demás: (quién lo mandó de verdad, datos).
  Stream<(String, Map<String, dynamic>)> get stream => _out.stream;

  void start() {
    active.value = this;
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
      // presencia: «sigo acá» y «me fui» los maneja la sala, no el juego
      if (d['ev'] == 'hb') return _back(src);
      if (d['ev'] == 'say') {
        final t = '${d['t'] ?? ''}'.trim();
        if (t.isNotEmpty) {
          final cut = t.length > 200 ? t.substring(0, 200) : t;
          _said(src, cut);
          appState.logGameSay(src, cut, mine: false);
        }
        return _back(src);
      }
      if (d['ev'] == 'end') {
        over = true;
        return;
      }
      if (d['ev'] == 'bye') return _bye(src, d['over'] == true);
      _back(src);
      _out.add((src, d));
    });
    // «sigo acá» cada 2 segundos, y se vigila a los demás
    _hb = Timer.periodic(const Duration(seconds: 2), (_) => send({'ev': 'hb'}));
    send({'ev': 'hb'});
    _watch = Timer.periodic(const Duration(seconds: 1), (_) => _check());
  }

  /// Quién importa vigilar: el anfitrión a todos; un invitado, al anfitrión y a los demás (por el anfitrión).
  void _check() {
    if (over) return;
    for (final o in others) {
      if (_left.contains(o) || _lost.contains(o) || heard[o] == null) continue;
      if (silence(o) > 12) {
        _lost.add(o);
        LiveAlerts.show(LiveAlert(mid, o == host && !isHost
            ? '📶 Se perdió la conexión con ${name(o)} (el que armó la partida). Esperando que vuelva…'
            : '📶 ${name(o)} perdió la conexión. Esperando que vuelva…'));
      }
    }
  }

  void _back(String src) {
    if (_lost.remove(src) && !over) {
      LiveAlerts.show(LiveAlert(mid, '✓ ${name(src)} volvió', bad: false));
    }
  }

  void _bye(String src, bool gameOver) {
    if (_left.contains(src)) return;
    _left.add(src);
    _lost.remove(src);
    if (over || gameOver) return;
    LiveAlerts.show(LiveAlert(mid, src == host && !isHost
        ? '🚪 ${name(src)} salió de la partida. Como era quien la armó, la partida terminó.'
        : '🚪 ${name(src)} salió de la partida.'));
  }

  void dispose() {
    // aviso a los demás de que salí a propósito (si la partida sigue)
    send({'ev': 'bye', 'over': over});
    if (active.value == this) active.value = null;
    _hb?.cancel();
    _watch?.cancel();
    if (LiveAlerts.current.value?.mid == mid) LiveAlerts.current.value = null;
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
    if (!over) send({'ev': 'end'}); // los demás ya saben que terminó: irse no es abandonar
    over = true;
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
  // un contacto de lejos conectado «solo para llamadas» tiene que aceptar antes de poder jugar
  final notReady = await FarTrust.ensureFull(ids);
  if (notReady.isNotEmpty) {
    ids = [for (final i in ids) if (!notReady.contains(i)) i];
    if (ids.isEmpty) return null;
  }
  final me = appState.me;
  final g = Game(type: type, a: me.id, b: ids.first, aName: me.name, bName: appState.realChatName(ids.first));
  g.x['players'] = [me.id, ...ids];
  g.x['names'] = {me.id: me.name, for (final i in ids) i: appState.realChatName(i)};
  if (rematchOf != null) g.x['re'] = rematchOf;
  String? mid;
  final failed = <String>[];
  for (final id in ids) {
    final m = appState.addOutgoingGame(id, g.toJson(), mid: mid);
    mid ??= m.id;
    final p = appState.peers[id];
    if (p == null || !await client.sendGame(p, m.id, g.toJson())) {
      appState.setMsgStatus(m, MsgStatus.failed);
      failed.add(appState.chatName(id));
    }
  }
  // que no pase callado: si a alguien no le llegó, se avisa
  if (failed.isNotEmpty) FarTrust.toast('⚠️ No le llegó la invitación a ${failed.join(', ')}. ¿Sigue conectado y con WiFiDrop abierto?');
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


/// El cartel de arriba con el aviso de la partida en vivo.
class LiveAlertBanner extends StatelessWidget {
  const LiveAlertBanner({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<LiveAlert?>(
      valueListenable: LiveAlerts.current,
      builder: (context, a, _) {
        if (a == null) return const SizedBox.shrink();
        return Positioned(
          left: 12,
          right: 12,
          top: MediaQuery.of(context).padding.top + 8,
          child: Material(
            color: Colors.transparent,
            child: Container(
              padding: const EdgeInsets.fromLTRB(14, 10, 6, 8),
              decoration: BoxDecoration(
                color: a.bad ? const Color(0xF2451A03) : const Color(0xF2052E16),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: a.bad ? const Color(0xFFF59E0B) : const Color(0xFF22C55E), width: 1.5),
                boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 14)],
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
                Text(a.text, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 14.5)),
                if (a.bad)
                  Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                    TextButton(
                      onPressed: () => LiveAlerts.current.value = null,
                      child: const Text('Seguir', style: TextStyle(color: Colors.white70)),
                    ),
                    TextButton(
                      onPressed: () {
                        LiveAlerts.current.value = null;
                        LiveAlerts.navKey.currentState?.maybePop();
                      },
                      child: const Text('Salir del juego', style: TextStyle(color: Color(0xFFFBBF24), fontWeight: FontWeight.w800)),
                    ),
                  ]),
              ]),
            ),
          ),
        );
      },
    );
  }
}
