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
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      backgroundColor: kCard,
      title: const Text('¿A qué jugamos?'),
      children: [
        for (final (t, icon, desc) in [
          ('ttt', '❌⭕', 'Tres en línea en una grilla de 3×3'),
          ('c4', '🔴🟡', 'Las fichas caen: cuatro seguidas gana'),
          ('ppt', '✊✋✌️', 'Eligen a la vez; se ve al final'),
          ('dam', '⚪⚫', 'Comer es obligatorio; la dama vuela'),
          ('bn', '🚢💥', 'Barcos escondidos en un mar de 8×8'),
          ('ahg', '🔤🪢', 'Vos elegís la palabra, el otro adivina'),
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
  if (type == 'ahg') {
    if (!context.mounted) return;
    final w = await askWord(context);
    if (w == null) return;
    g.setWord(w);
  }
  final m = appState.addOutgoingGame(peerId, g.toJson());
  final p = appState.peers[peerId];
  if (p == null || !await client.sendGame(p, m.id, g.toJson())) {
    appState.setMsgStatus(m, MsgStatus.failed);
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

/// Tarjeta del juego dentro del chat: tablero interactivo.
class GameCard extends StatefulWidget {
  final ChatMessage m;
  final String peerId;
  const GameCard({super.key, required this.m, required this.peerId});

  @override
  State<GameCard> createState() => _GameCardState();
}

class _GameCardState extends State<GameCard> {
  ChatMessage get m => widget.m;
  String get peerId => widget.peerId;
  int _sel = -1; // damas: pieza elegida

  Future<void> _send(Game g) async {
    appState.updateGame(m, g.toJson());
    final p = appState.peers[peerId];
    final ok = p != null && await client.sendGame(p, m.id, g.toJson());
    appState.setMsgStatus(m, ok ? MsgStatus.sent : MsgStatus.failed);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Text('No se pudo mandar la jugada: ${appState.chatName(peerId)} no está conectado',
            style: TextStyle(color: kText)),
      ));
    }
  }

  Future<void> _move(BuildContext context, Game g, int cell) async {
    final me = appState.me.id;
    if (!g.play(me, cell)) return;
    HapticFeedback.selectionClick();
    await _send(g);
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
    } else if (g.type == 'bn' && g.board.contains('?')) {
      status = g.turn == me ? '💣 Te tiraron…' : 'Esperando el resultado…';
    } else if (g.type == 'ahg' && g.board.isEmpty) {
      status = me == g.a ? 'Elegí la palabra' : 'Esperando que ${g.nameOf(g.a)} elija la palabra';
    } else if (g.type == 'ahg') {
      status = me == g.b
          ? ('${g.x['pend'] ?? ''}'.isNotEmpty ? 'Esperando…' : '👉 Elegí una letra')
          : 'Adivina ${g.nameOf(g.b)}';
    } else {
      status = g.turn == me ? '👉 Te toca' : 'Turno de ${g.nameOf(g.turn)}';
    }
    return Container(
      width: switch (g.type) { 'c4' => 290, 'dam' || 'bn' => 300, 'ahg' => 280, _ => 240 },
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
            'dam' => _dam(context, g, me),
            'bn' => _bn(context, g, me),
            'ahg' => _ahg(context, g, me),
            _ => SizedBox(width: 216, child: _ppt(context, g, me, mine)),
          },
        ),
        if (g.over) ...[
          const SizedBox(height: 10),
          FilledButton.tonalIcon(
            onPressed: () async {
              final r = g.rematch();
              if (r.type == 'ahg' && r.a == appState.me.id) {
                final w = await askWord(context);
                if (w == null) return;
                r.setWord(w);
              }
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

  // ---------- damas ----------
  Widget _dam(BuildContext context, Game g, String me) {
    final flip = me == g.b; // mis piezas siempre abajo
    final myTurn = !g.over && g.turn == me;
    final moves = myTurn ? g.damMoves(me) : const <(int, int, int)>[];
    final lock = (g.x['lock'] as num?)?.toInt() ?? -1;
    final sel = lock >= 0 ? lock : _sel;
    final targets = {for (final mv in moves) if (mv.$1 == sel) mv.$2};
    final movable = {for (final mv in moves) mv.$1};
    final mySide = me == g.a ? 'a' : 'b';
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Container(
        decoration: BoxDecoration(border: Border.all(color: const Color(0xFF7C5A3A), width: 3), borderRadius: BorderRadius.circular(6)),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          for (var vr = 0; vr < 8; vr++)
            Row(mainAxisSize: MainAxisSize.min, children: [
              for (var vc = 0; vc < 8; vc++)
                Builder(builder: (_) {
                  final i = flip ? (7 - vr) * 8 + (7 - vc) : vr * 8 + vc;
                  final dark = ((i ~/ 8) + (i % 8)).isOdd;
                  final v = g.board[i];
                  final king = v.isNotEmpty && v == v.toUpperCase();
                  final isTarget = targets.contains(i);
                  return GestureDetector(
                    onTap: !myTurn
                        ? null
                        : () {
                            if (isTarget) {
                              final from = sel;
                              setState(() => _sel = -1);
                              _move(context, g, from * 64 + i);
                            } else if (lock < 0 && movable.contains(i)) {
                              HapticFeedback.selectionClick();
                              setState(() => _sel = i);
                            }
                          },
                    child: Container(
                      width: 34,
                      height: 34,
                      color: !dark
                          ? const Color(0xFFE8D3B0)
                          : (i == sel
                              ? kAccent.withValues(alpha: .55)
                              : (g.line.contains(i) ? const Color(0xFF8A6A3F) : const Color(0xFF6B4A2B))),
                      child: Center(
                        child: v.isNotEmpty
                            ? Container(
                                width: 27,
                                height: 27,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: v.toLowerCase() == 'a' ? const Color(0xFFF5F5F4) : const Color(0xFF1C1917),
                                  border: Border.all(
                                    color: movable.contains(i) && lock < 0 && v.toLowerCase() == mySide ? kAccent : Colors.black45,
                                    width: movable.contains(i) && v.toLowerCase() == mySide ? 2.5 : 1.5,
                                  ),
                                ),
                                child: king
                                    ? Icon(Icons.star_rounded, size: 18, color: v == 'A' ? const Color(0xFFCA8A04) : const Color(0xFFFACC15))
                                    : null,
                              )
                            : (isTarget
                                ? Container(width: 12, height: 12, decoration: BoxDecoration(shape: BoxShape.circle, color: kAccent))
                                : null),
                      ),
                    ),
                  );
                }),
            ]),
        ]),
      ),
      const SizedBox(height: 6),
      Text(
        '${mySide == 'a' ? 'Tus fichas: ⚪' : 'Tus fichas: ⚫'}${lock >= 0 && myTurn ? ' · ¡Seguí comiendo!' : (myTurn && moves.isNotEmpty && moves.first.$3 >= 0 ? ' · Tenés que comer' : '')}',
        style: TextStyle(color: kMuted, fontSize: 12),
      ),
    ]);
  }

  // ---------- batalla naval ----------
  Widget _sea(Game g, String owner, {required bool showShips, required double cell, void Function(int)? onTap}) {
    final base = g.seaBase(owner);
    final ships = <int>{
      if (showShips) for (final s in g.fleet) ...s,
      for (final s in (g.x['fleet_${owner == g.a ? 'a' : 'b'}'] as List? ?? const []))
        for (final c in s as List) (c as num).toInt(),
    };
    return Column(mainAxisSize: MainAxisSize.min, children: [
      for (var r = 0; r < 8; r++)
        Row(mainAxisSize: MainAxisSize.min, children: [
          for (var c = 0; c < 8; c++)
            Builder(builder: (_) {
              final k = r * 8 + c;
              final v = g.board[base + k];
              return GestureDetector(
                onTap: onTap != null && v.isEmpty ? () => onTap(k) : null,
                child: Container(
                  width: cell,
                  height: cell,
                  margin: const EdgeInsets.all(1),
                  decoration: BoxDecoration(
                    color: switch (v) {
                      's' => const Color(0xFF7F1D1D),
                      'x' => const Color(0xFFDC2626),
                      _ => ships.contains(k) ? const Color(0xFF64748B) : const Color(0xFF0E4A7A).withValues(alpha: .85),
                    },
                    borderRadius: BorderRadius.circular(3),
                  ),
                  child: Center(
                    child: switch (v) {
                      'o' => Container(width: cell / 3, height: cell / 3, decoration: const BoxDecoration(shape: BoxShape.circle, color: Colors.white70)),
                      'x' || 's' => Icon(Icons.close_rounded, size: cell * .8, color: Colors.white),
                      '?' => Icon(Icons.more_horiz_rounded, size: cell * .8, color: Colors.white),
                      _ => null,
                    },
                  ),
                ),
              );
            }),
        ]),
    ]);
  }

  Widget _bn(BuildContext context, Game g, String me) {
    final rival = g.other(me);
    final myTurn = !g.over && g.turn == me && !g.board.contains('?');
    int hits(String owner) {
      final base = g.seaBase(owner);
      return g.board.sublist(base, base + 64).where((c) => c == 's' || c == 'x').length;
    }

    final total = Game.fleetSizes.fold<int>(0, (a, b) => a + b);
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Text('Mar de ${g.nameOf(rival)} · tocá para disparar', style: TextStyle(color: kMuted, fontSize: 12)),
      const SizedBox(height: 4),
      _sea(g, rival, showShips: false, cell: 30, onTap: myTurn ? (k) => _move(context, g, k) : null),
      const SizedBox(height: 10),
      Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.center, children: [
        _sea(g, me, showShips: true, cell: 13),
        const SizedBox(width: 12),
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Tu flota', style: const TextStyle(fontWeight: FontWeight.w700)),
          Text('Le pegaste: ${hits(rival)} de $total', style: TextStyle(color: kMuted, fontSize: 12)),
          Text('Te pegaron: ${hits(me)} de $total', style: TextStyle(color: kMuted, fontSize: 12)),
          if (g.canShuffle(me))
            TextButton.icon(
              onPressed: () {
                g.sec = Game.randomFleet();
                appState.updateGame(m, g.toJson());
              },
              icon: const Icon(Icons.shuffle_rounded, size: 18),
              label: const Text('Mover barcos'),
            ),
        ]),
      ]),
    ]);
  }

  // ---------- ahorcado ----------
  Widget _ahg(BuildContext context, Game g, String me) {
    if (g.board.isEmpty) {
      if (me != g.a) return const Padding(padding: EdgeInsets.all(12), child: Text('⏳', style: TextStyle(fontSize: 34)));
      return FilledButton.icon(
        onPressed: () async {
          final w = await askWord(context);
          if (w == null) return;
          g.setWord(w);
          await _send(g);
        },
        icon: const Icon(Icons.edit_rounded),
        label: const Text('Elegir palabra'),
      );
    }
    final used = '${g.x['used'] ?? ''}';
    final guessing = me == g.b && !g.over && '${g.x['pend'] ?? ''}'.isEmpty;
    final word = '${g.sec ?? ''}';
    return SizedBox(
      width: 256,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        CustomPaint(size: const Size(120, 110), painter: _Gallows(g.errors)),
        const SizedBox(height: 6),
        Wrap(alignment: WrapAlignment.center, spacing: 4, runSpacing: 6, children: [
          for (final ch in g.board)
            ch == ' '
                ? const SizedBox(width: 12)
                : Container(
                    width: 20,
                    padding: const EdgeInsets.only(bottom: 2),
                    decoration: BoxDecoration(border: Border(bottom: BorderSide(color: kText, width: 2))),
                    child: Text(ch, textAlign: TextAlign.center, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                  ),
        ]),
        const SizedBox(height: 6),
        Text('Errores: ${g.errors}/${Game.maxErrors}', style: TextStyle(color: kMuted, fontSize: 12)),
        if (me == g.a && word.isNotEmpty && !g.over)
          Text('Tu palabra: $word', style: TextStyle(color: kMuted, fontSize: 12)),
        if (me == g.b) ...[
          const SizedBox(height: 8),
          Wrap(alignment: WrapAlignment.center, spacing: 4, runSpacing: 4, children: [
            for (final l in Game.letters.split(''))
              SizedBox(
                width: 32,
                height: 36,
                child: Material(
                  color: used.contains(l)
                      ? (g.board.contains(l) ? kAccent.withValues(alpha: .35) : kDanger.withValues(alpha: .25))
                      : kCard2,
                  borderRadius: BorderRadius.circular(8),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: guessing && !used.contains(l) ? () => _move(context, g, l.codeUnitAt(0)) : null,
                    child: Center(
                      child: Text(l,
                          style: TextStyle(fontWeight: FontWeight.w700, color: used.contains(l) ? kMuted : kText)),
                    ),
                  ),
                ),
              ),
          ]),
        ],
      ]),
    );
  }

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

/// Dibujo del ahorcado según los errores (0 a 6).
class _Gallows extends CustomPainter {
  final int errors;
  _Gallows(this.errors);

  @override
  void paint(Canvas canvas, Size size) {
    final wood = Paint()
      ..color = const Color(0xFF9A7B5B)
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;
    final body = Paint()
      ..color = errors >= Game.maxErrors ? kDanger : kText
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    final w = size.width, h = size.height;
    canvas.drawLine(Offset(8, h - 4), Offset(w * .55, h - 4), wood);
    canvas.drawLine(Offset(w * .2, h - 4), Offset(w * .2, 6), wood);
    canvas.drawLine(Offset(w * .2, 6), Offset(w * .68, 6), wood);
    canvas.drawLine(Offset(w * .68, 6), Offset(w * .68, 18), wood);
    final cx = w * .68;
    if (errors >= 1) canvas.drawCircle(Offset(cx, 28), 10, body);
    if (errors >= 2) canvas.drawLine(Offset(cx, 38), Offset(cx, 70), body);
    if (errors >= 3) canvas.drawLine(Offset(cx, 46), Offset(cx - 14, 60), body);
    if (errors >= 4) canvas.drawLine(Offset(cx, 46), Offset(cx + 14, 60), body);
    if (errors >= 5) canvas.drawLine(Offset(cx, 70), Offset(cx - 12, 90), body);
    if (errors >= 6) canvas.drawLine(Offset(cx, 70), Offset(cx + 12, 90), body);
  }

  @override
  bool shouldRepaint(_Gallows old) => old.errors != errors;
}
