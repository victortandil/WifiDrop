import 'package:flutter/material.dart';

import 'game_board.dart';
import 'game_card.dart';
import 'game_fx.dart';
import 'game_page.dart';
import 'games.dart';
import 'main.dart';
import 'pacman_page.dart';
import 'tetris_page.dart';
import 'tutti_page.dart';

/// Todos los juegos: solo (contra la compu o por récord) o con alguien conectado.
class GamesPage extends StatelessWidget {
  const GamesPage({super.key});

  static const _info = [
    ('pac', 'Comé todo y escapá de los fantasmas'),
    ('tet', 'Las líneas que hacés le llegan al otro'),
    ('tut', 'Letra al azar y categorías que cambian'),
    ('ttt', 'Tres en línea, rapidito'),
    ('c4', 'Las fichas caen: cuatro seguidas'),
    ('dam', 'Comer es obligatorio; la dama vuela'),
    ('bn', 'Hundí la flota escondida'),
    ('ahg', 'Adiviná la palabra letra por letra'),
    ('ppt', 'Piedra, papel o tijera'),
  ];

  static String _cap(String type) => switch (type) { 'tet' => 'tetris', 'pac' => 'pacman', 'tut' => 'tutti', _ => 'games' };

  void _solo(BuildContext context, String type) {
    switch (type) {
      case 'tet':
        Navigator.push(context, MaterialPageRoute(builder: (_) => const TetrisPage(peerId: 'cpu', mid: '', solo: true)));
      case 'pac':
        Navigator.push(context, MaterialPageRoute(builder: (_) => const PacmanPage(peerId: 'cpu', mid: '', solo: true)));
      case 'tut':
        Navigator.push(context, MaterialPageRoute(builder: (_) => const TuttiPage(peerId: 'cpu', mid: '', solo: true)));
      default:
        openSolo(context, type);
    }
  }

  Future<void> _withSomeone(BuildContext context, String type) async {
    final peers = appState.peerList.where((p) => p.has(_cap(type))).toList();
    if (peers.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Text('No hay ningún equipo conectado con este juego. Abrí WiFiDrop (actualizado) en el otro equipo.'),
      ));
      return;
    }
    final id = peers.length == 1
        ? peers.first.id
        : await showModalBottomSheet<String>(
            context: context,
            showDragHandle: true,
            builder: (ctx) => SafeArea(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Padding(padding: EdgeInsets.only(bottom: 8), child: Text('¿Con quién?', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800))),
                for (final p in peers)
                  ListTile(
                    leading: const Icon(Icons.devices_rounded, size: 30),
                    title: Text(p.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                    trailing: const Icon(Icons.play_arrow_rounded, size: 30),
                    onTap: () => Navigator.pop(ctx, p.id),
                  ),
                const SizedBox(height: 8),
              ]),
            ),
          );
    if (id == null || !context.mounted) return;
    await startGame(context, id, type: type);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        foregroundColor: Colors.white,
        title: const Text('🎮  Juegos', style: TextStyle(fontWeight: FontWeight.w900, color: Colors.white)),
      ),
      body: GameBackdrop(
        colors: const [Color(0xFF0B0A2A), Color(0xFF3B0764), Color(0xFF0E4A6E)],
        child: SafeArea(
          child: LayoutBuilder(builder: (context, box) {
            final cols = (box.maxWidth / 260).floor().clamp(1, 4);
            return GridView(
              padding: const EdgeInsets.fromLTRB(14, 6, 14, 20),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: cols,
                mainAxisSpacing: 14,
                crossAxisSpacing: 14,
                mainAxisExtent: 172,
              ),
              children: [
                for (var i = 0; i < _info.length; i++)
                  _GameTile(
                    type: _info[i].$1,
                    desc: _info[i].$2,
                    delay: i * 70,
                    onSolo: () => _solo(context, _info[i].$1),
                    onDuo: () => _withSomeone(context, _info[i].$1),
                  ),
              ],
            );
          }),
        ),
      ),
    );
  }
}

class _GameTile extends StatelessWidget {
  final String type, desc;
  final int delay;
  final VoidCallback onSolo, onDuo;
  const _GameTile({required this.type, required this.desc, required this.delay, required this.onSolo, required this.onDuo});

  @override
  Widget build(BuildContext context) {
    final colors = gameThemes[type]!;
    // entra deslizándose, uno atrás del otro
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 450 + delay),
      curve: Curves.easeOutBack,
      builder: (context, v, child) => Opacity(
        opacity: v.clamp(0, 1),
        child: Transform.translate(offset: Offset(0, 30 * (1 - v)), child: child),
      ),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [colors[1], colors[2]]),
          border: Border.all(color: Colors.white.withValues(alpha: .25)),
          boxShadow: [BoxShadow(color: colors[2].withValues(alpha: .45), blurRadius: 18, offset: const Offset(0, 8))],
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Beat(scale: 1.12, period: Duration(milliseconds: 1100 + delay * 3), child: Text(gameIcons[type]!, style: const TextStyle(fontSize: 28))),
            const SizedBox(width: 10),
            Expanded(
              child: Text(Game.names[type]!,
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w900)),
            ),
          ]),
          const SizedBox(height: 4),
          Text(desc, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: Colors.white.withValues(alpha: .85), fontSize: 13)),
          const Spacer(),
          Row(children: [
            Expanded(child: _btn(Icons.person_rounded, 'Solo', onSolo, primary: true)),
            const SizedBox(width: 8),
            Expanded(child: _btn(Icons.people_alt_rounded, 'Con alguien', onDuo)),
          ]),
        ]),
      ),
    );
  }

  Widget _btn(IconData icon, String label, VoidCallback onTap, {bool primary = false}) => Material(
        color: primary ? Colors.white : Colors.white.withValues(alpha: .18),
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(icon, size: 22, color: primary ? gameThemes[type]![1] : Colors.white),
                const SizedBox(width: 6),
                Text(label, style: TextStyle(fontWeight: FontWeight.w900, fontSize: 15, color: primary ? gameThemes[type]![1] : Colors.white)),
              ]),
            ),
          ),
        ),
      );
}
