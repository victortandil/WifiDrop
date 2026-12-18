import 'package:flutter/material.dart';

import 'recent_games.dart';
import 'game_board.dart';
import 'game_fx.dart';
import 'game_page.dart';
import 'games.dart';
import 'far_trust.dart';
import 'main.dart';
import 'state.dart';
import 'widgets.dart';

/// Elegir juego y empezar una partida con [peerId].
Future<void> startGame(BuildContext context, String peerId, {String? type}) async {
  type ??= await showDialog<String>(
    context: context,
    builder: (ctx) => SimpleDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      backgroundColor: kCard,
      title: const Text('¿A qué jugamos?'),
      children: [
        for (final (t, desc) in RecentGames.sort([
          ('ttt', 'Tres en línea en una grilla de 3×3'),
          ('ppt', 'Eligen a la vez; se ve al final'),
          ('bn', 'Barcos escondidos en un mar de 8×8'),
          ('ahg', 'Vos elegís la palabra, el otro adivina'),
          if (appState.peers[peerId]?.has('tetris') ?? false) ('tet', 'En vivo: las líneas que hacés le llegan al otro'),
          if (appState.peers[peerId]?.has('pacman') ?? false) ('pac', 'En vivo: gana el que hace más puntos'),
          if (appState.peers[peerId]?.has('chess') ?? false) ('chess', 'Ajedrez clásico o en cruz de 4'),
          if (appState.peers[peerId]?.has('board4') ?? false) ...[
            ('dam4', 'En vivo: damas de a 2 o de a 4'),
            ('lin4', 'En vivo: cuatro en línea de a 2 o de a 4'),
          ],
          if (appState.peers[peerId]?.has('poker') ?? false) ('poker', "En vivo: póker (Hold'em o tradicional)"),
          if (appState.peers[peerId]?.has('espanola') ?? false) ('escoba', 'En vivo: escoba de 15'),
          if (appState.peers[peerId]?.has('truco') ?? false) ('truco', 'En vivo: truco'),
          if (appState.peers[peerId]?.has('conga') ?? false) ('conga', 'En vivo: la conga'),
          if (appState.peers[peerId]?.has('doble') ?? false) ('doble', 'En vivo: Doble Cara'),
          if (appState.peers[peerId]?.has('generala') ?? false) ('generala', 'En vivo: generala'),
          if (appState.peers[peerId]?.has('tactica') ?? false) ('tactica', 'En vivo: Táctica Global'),
          if (appState.peers[peerId]?.has('minesoli') ?? false) ...[
            ('mines', 'En vivo: buscaminas por turnos'),
            ('soli', 'En vivo: carrera de solitario'),
          ],
          if (appState.peers[peerId]?.has('sort') ?? false) ('sort', 'En vivo: La Góndola, ordená de a tres'),
          if (appState.peers[peerId]?.has('gems') ?? false) ('gems', 'En vivo: Diamantes, alineá tres gemas'),
          if (appState.peers[peerId]?.has('quiz') ?? false) ('quiz', 'Preguntas de 38 categorías: ¿quién sabe más?'),
          if (appState.peers[peerId]?.has('tutti') ?? false) ('tut', 'Letra al azar; el primero que completa canta ¡basta!'),
          if (appState.peers[peerId]?.has('arcade') ?? false) ...[
            ('tank', 'Defiendan el núcleo de los tanques'),
            ('bomb', 'El último que queda en pie gana'),
            ('ship', 'Juntos contra los bichos espaciales'),
            ('race', 'Carrera de autos con tránsito'),
            ('climb', 'A ver quién llega arriba primero'),
          ],
        ], (g) => g.$1))
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(18),
                onTap: () => Navigator.pop(ctx, t),
                child: Ink(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(18),
                    gradient: LinearGradient(colors: [gameThemes[t]![1], gameThemes[t]![2]]),
                  ),
                  child: Row(children: [
                    SizedBox(width: 64, child: Text(gameIcons[t]!, style: const TextStyle(fontSize: 24))),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(Game.names[t]!, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 16)),
                        Text(desc, style: const TextStyle(color: Colors.white70, fontSize: 12.5)),
                      ]),
                    ),
                    const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 30),
                  ]),
                ),
              ),
            ),
          ),
      ],
    ),
  );
  if (type == null) return;
  final g = Game(
    type: type,
    a: appState.me.id,
    b: peerId,
    aName: appState.me.name,
    bName: appState.realChatName(peerId),
  );
  if (type == 'ahg') {
    if (!context.mounted) return;
    final w = await askWord(context);
    if (w == null) return;
    g.setWord(w);
  }
  final m = appState.addOutgoingGame(peerId, g.toJson());
  if (context.mounted) openGame(context, peerId, m.id);
  final notReady = await FarTrust.ensureFull([peerId]);
  final p = appState.peers[peerId];
  if (notReady.isNotEmpty || p == null || !await client.sendGame(p, m.id, g.toJson())) {
    appState.setMsgStatus(m, MsgStatus.failed);
    FarTrust.toast('⚠️ No le llegó la invitación a ${appState.chatName(peerId)}. ¿Sigue conectado y con WiFiDrop abierto?');
  }
}

/// Pide la palabra secreta del ahorcado (o una al azar).
Future<String?> askWord(BuildContext context) {
  final ctrl = TextEditingController();
  String? err;
  return showDialog<String>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) {
        void done() {
          final w = Game.normalizeWord(ctrl.text);
          if (w == null) {
            set(() => err = 'Sólo letras (2 a 30), sin números ni signos');
            return;
          }
          Navigator.pop(ctx, w);
        }

        return AlertDialog(
          backgroundColor: kCard,
          title: const Text('Palabra secreta'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            Text('El otro la tiene que adivinar letra por letra. No se la mandamos: queda en este equipo.',
                style: TextStyle(color: kMuted, fontSize: 13)),
            const SizedBox(height: 12),
            TextField(
              controller: ctrl,
              autofocus: true,
              obscureText: true,
              textCapitalization: TextCapitalization.characters,
              decoration: InputDecoration(hintText: 'Ej: carpincho', errorText: err),
              onSubmitted: (_) => done(),
            ),
          ]),
          actions: [
            IconButton.filledTonal(
              tooltip: 'Una al azar',
              iconSize: 28,
              onPressed: () => Navigator.pop(ctx, Game.randomWords[DateTime.now().microsecond % Game.randomWords.length]),
              icon: const Icon(Icons.casino_rounded),
            ),
            IconButton.filledTonal(iconSize: 28, onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.close_rounded)),
            IconButton.filled(iconSize: 28, onPressed: done, icon: const Icon(Icons.check_rounded)),
          ],
        );
      },
    ),
  );
}

/// Partida dentro del chat: vista previa con colores del juego. Tocándola se abre en grande.
class GameCard extends StatelessWidget {
  final ChatMessage m;
  final String peerId;
  const GameCard({super.key, required this.m, required this.peerId});

  @override
  Widget build(BuildContext context) {
    final g = Game.fromJson(m.game!);
    final me = appState.me.id;
    final colors = gameThemes[g.type] ?? gameThemes['ttt']!;
    final myTurn = gameActive(g, me);
    return GestureDetector(
      onTap: () => openGame(context, peerId, m.id),
      child: Container(
        width: 260,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: colors),
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: Colors.white.withValues(alpha: myTurn ? .8 : .2), width: myTurn ? 2 : 1),
          boxShadow: [BoxShadow(color: colors[1].withValues(alpha: .4), blurRadius: 16, offset: const Offset(0, 6))],
        ),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Row(children: [
            Text(gameIcons[g.type] ?? '🎮', style: const TextStyle(fontSize: 18)),
            const SizedBox(width: 8),
            Expanded(
              child: Text(g.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 16)),
            ),
          ]),
          const SizedBox(height: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 170),
            child: IgnorePointer(
              child: FittedBox(fit: BoxFit.contain, child: GameBoard(game: g, me: me, preview: true)),
            ),
          ),
          const SizedBox(height: 8),
          Text(gameStatus(g, me),
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          Beat(
            on: myTurn,
            scale: 1.05,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
              decoration: BoxDecoration(
                gradient: const LinearGradient(colors: [Color(0xFFFDE047), Color(0xFFF59E0B)]),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(g.over ? Icons.visibility_rounded : Icons.sports_esports_rounded, color: const Color(0xFF422006)),
                const SizedBox(width: 6),
                Text(g.over ? 'Ver' : (myTurn ? '¡Jugar!' : 'Abrir'),
                    style: const TextStyle(color: Color(0xFF422006), fontWeight: FontWeight.w900, fontSize: 16)),
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}
