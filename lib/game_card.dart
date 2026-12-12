import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'games.dart';
import 'main.dart';
import 'state.dart';
import 'widgets.dart';

/// Elegir juego y empezar una partida con [peerId].
Future<void> startGame(BuildContext context, String peerId) async {
  final type = await showDialog<String>(
    context: context,
    builder: (ctx) => SimpleDialog(
      backgroundColor: kCard,
      title: const Text('¿A qué jugamos?'),
      children: [
        for (final (t, icon, desc) in [
          ('ttt', '❌⭕', 'Tres en línea en una grilla de 3×3'),
          ('c4', '🔴🟡', 'Las fichas caen: cuatro seguidas gana'),
          ('ppt', '✊✋✌️', 'Eligen a la vez; se ve al final'),
        ])
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, t),
            child: ListTile(
              leading: Text(icon, style: const TextStyle(fontSize: 26)),
              title: Text(Game.names[t]!),
              subtitle: Text(desc, style: TextStyle(color: kMuted)),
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
    bName: appState.chatName(peerId),
  );
  final m = appState.addOutgoingGame(peerId, g.toJson());
  final p = appState.peers[peerId];
  if (p == null || !await client.sendGame(p, m.id, g.toJson())) {
    appState.setMsgStatus(m, MsgStatus.failed);
  }
}

/// Tarjeta del juego dentro del chat: tablero interactivo.
class GameCard extends StatelessWidget {
  final ChatMessage m;
  final String peerId;
  const GameCard({super.key, required this.m, required this.peerId});

  Future<void> _move(BuildContext context, Game g, int cell) async {
    final me = appState.me.id;
    if (!g.play(me, cell)) return;
    HapticFeedback.selectionClick();
    appState.updateGame(m, g.toJson());
    final p = appState.peers[peerId];
    final ok = p != null && await client.sendGame(p, m.id, g.toJson());
    if (!ok && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Text('No se pudo mandar la jugada: ${appState.chatName(peerId)} no está conectado',
            style: TextStyle(color: kText)),
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    final g = Game.fromJson(m.game!);
    final me = appState.me.id;
    final mine = me == g.a ? 0 : 1;
    final String status;
    if (g.winner == 'empate') {
      status = '🤝 Empate';
    } else if (g.winner != null) {
      status = g.winner == me ? '🏆 ¡Ganaste!' : '😅 Ganó ${g.nameOf(g.winner!)}';
    } else if (g.type == 'ppt') {
      status = g.board[mine].isEmpty ? 'Elegí tu jugada' : 'Esperando a ${g.nameOf(mine == 0 ? g.b : g.a)}…';
    } else {
      status = g.turn == me ? '👉 Te toca' : 'Turno de ${g.nameOf(g.turn)}';
    }
    return Container(
      width: g.type == 'c4' ? 290 : 240,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: kCard.withValues(alpha: .92),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: kGlassBorder),
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text('🎮 ${g.title}', style: const TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        Text(status, style: TextStyle(color: g.over ? kAccent : kMuted, fontWeight: FontWeight.w600)),
        const SizedBox(height: 10),
        // el tablero se achica solo si la burbuja es angosta
        FittedBox(
          fit: BoxFit.scaleDown,
          child: switch (g.type) {
            'ttt' => _ttt(context, g, me),
            'c4' => _c4(context, g, me),
            _ => SizedBox(width: 216, child: _ppt(context, g, me, mine)),
          },
        ),
        if (g.over) ...[
          const SizedBox(height: 10),
          FilledButton.tonalIcon(
            onPressed: () async {
              final r = g.rematch();
              final nm = appState.addOutgoingGame(peerId, r.toJson());
              final p = appState.peers[peerId];
              if (p == null || !await client.sendGame(p, nm.id, r.toJson())) appState.setMsgStatus(nm, MsgStatus.failed);
            },
            icon: const Icon(Icons.replay_rounded),
            label: const Text('Revancha'),
          ),
        ],
      ]),
    );
  }

  Widget _ttt(BuildContext context, Game g, String me) => SizedBox(
        width: 210,
        height: 210,
        child: GridView.count(
          crossAxisCount: 3,
          mainAxisSpacing: 6,
          crossAxisSpacing: 6,
          physics: const NeverScrollableScrollPhysics(),
          children: [
            for (var i = 0; i < 9; i++)
              Material(
                color: g.line.contains(i) ? kAccent.withValues(alpha: .35) : kCard2.withValues(alpha: .8),
                borderRadius: BorderRadius.circular(12),
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: !g.over && g.turn == me && g.board[i].isEmpty ? () => _move(context, g, i) : null,
                  child: Center(
                    child: Text(
                      g.board[i] == 'X' ? '❌' : (g.board[i] == 'O' ? '⭕' : ''),
                      style: const TextStyle(fontSize: 38),
                    ),
                  ),
                ),
              ),
          ],
        ),
      );

  Widget _c4(BuildContext context, Game g, String me) => Column(mainAxisSize: MainAxisSize.min, children: [
        // tocar una columna suelta la ficha
        for (var r = 0; r < 6; r++)
          Row(mainAxisSize: MainAxisSize.min, children: [
            for (var c = 0; c < 7; c++)
              GestureDetector(
                onTap: !g.over && g.turn == me ? () => _move(context, g, c) : null,
                child: Container(
                  width: 36,
                  height: 36,
                  margin: const EdgeInsets.all(1.5),
                  decoration: BoxDecoration(
                    color: const Color(0xFF1D4ED8).withValues(alpha: .8),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Center(
                    child: Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: switch (g.board[r * 7 + c]) {
                          'R' => const Color(0xFFEF4444),
                          'A' => const Color(0xFFFACC15),
                          _ => kBg,
                        },
                        border: g.line.contains(r * 7 + c) ? Border.all(color: Colors.white, width: 3) : null,
                      ),
                    ),
                  ),
                ),
              ),
          ]),
        const SizedBox(height: 6),
        Text(g.mark(me) == 'R' ? 'Tus fichas: 🔴' : 'Tus fichas: 🟡', style: TextStyle(color: kMuted, fontSize: 12)),
      ]);

  Widget _ppt(BuildContext context, Game g, String me, int mine) {
    const icons = {'piedra': '✊', 'papel': '✋', 'tijera': '✌️'};
    if (g.over) {
      return Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
        for (final i in [0, 1])
          Column(children: [
            Text(icons[g.board[i]] ?? '?', style: const TextStyle(fontSize: 44)),
            Text(i == mine ? 'Vos' : g.nameOf(i == 0 ? g.a : g.b), style: TextStyle(color: kMuted, fontSize: 12)),
          ]),
      ]);
    }
    if (g.board[mine].isNotEmpty) {
      return Text('Elegiste ${icons[g.board[mine]]}', style: const TextStyle(fontSize: 20));
    }
    return Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
      for (final (i, e) in [(0, '✊'), (1, '✋'), (2, '✌️')])
        InkWell(
          borderRadius: BorderRadius.circular(30),
          onTap: () => _move(context, g, i),
          child: Padding(padding: const EdgeInsets.all(6), child: Text(e, style: const TextStyle(fontSize: 40))),
        ),
    ]);
  }
}
