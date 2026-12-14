import 'dart:async';

import 'package:flutter/material.dart';

import 'game_page.dart';
import 'games.dart';
import 'live_room.dart';
import 'main.dart';
import 'widgets.dart';

/// Cuando alguien te invita a jugar, aparece arriba de todo (en cualquier pantalla)
/// para entrar directo, sin tener que buscar el chat.
class GameInviteBanner extends StatefulWidget {
  const GameInviteBanner({super.key});
  @override
  State<GameInviteBanner> createState() => _GameInviteBannerState();
}

class _GameInviteBannerState extends State<GameInviteBanner> {
  final List<(String, String, DateTime)> _queue = [];
  StreamSubscription? _sub;
  Timer? _expire;

  @override
  void initState() {
    super.initState();
    _sub = appState.gameInvites.listen((e) {
      final (from, mid) = e;
      if (_queue.any((x) => x.$2 == mid)) return;
      setState(() => _queue.add((from, mid, DateTime.now())));
    });
    // una invitación vieja (más de 2 minutos) se saca sola; sigue estando en el chat
    _expire = Timer.periodic(const Duration(seconds: 10), (_) {
      final before = _queue.length;
      _queue.removeWhere((x) => DateTime.now().difference(x.$3).inMinutes >= 2);
      if (_queue.length != before && mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    _expire?.cancel();
    super.dispose();
  }

  void _pop() => setState(() => _queue.removeAt(0));

  Future<void> _play(String from, String mid) async {
    _pop();
    final c = LiveAlerts.navKey.currentContext;
    if (c == null) return;
    appState.markChatRead(from);
    await openGame(c, from, mid);
  }

  Future<void> _no(String from) async {
    _pop();
    final p = appState.peers[from];
    if (p == null) return;
    final m = appState.addOutgoing(from, '🙅 Ahora no puedo jugar');
    unawaited(client.sendText(p, m.text, mid: m.id));
  }

  @override
  Widget build(BuildContext context) {
    if (_queue.isEmpty) return const SizedBox.shrink();
    final (from, mid, _) = _queue.first;
    final type = appState.chats[from]?.where((x) => x.id == mid).firstOrNull?.game?['type'];
    final what = Game.names[type] ?? 'un juego';
    final who = appState.chatName(from);
    return Positioned(
      left: 12,
      right: 12,
      top: MediaQuery.of(context).padding.top + 8,
      child: Material(
        color: Colors.transparent,
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 8, 6),
          decoration: BoxDecoration(
            color: const Color(0xF21E1B4B),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: const Color(0xFF818CF8), width: 1.5),
            boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 16)],
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            Row(children: [
              Avatar(id: from, type: appState.chatType(from), size: 40),
              const SizedBox(width: 10),
              Expanded(
                child: Text('🎮 $who te invita a jugar $what${_queue.length > 1 ? '  (+${_queue.length - 1})' : ''}',
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15)),
              ),
            ]),
            Row(mainAxisAlignment: MainAxisAlignment.end, children: [
              TextButton(onPressed: () => _no(from), child: const Text('Ahora no', style: TextStyle(color: Colors.white70))),
              TextButton(onPressed: _pop, child: const Text('Después', style: TextStyle(color: Colors.white54))),
              const SizedBox(width: 4),
              FilledButton.icon(
                onPressed: () => _play(from, mid),
                icon: const Icon(Icons.sports_esports_rounded),
                label: const Text('Jugar', style: TextStyle(fontWeight: FontWeight.w900)),
              ),
            ]),
          ]),
        ),
      ),
    );
  }
}
