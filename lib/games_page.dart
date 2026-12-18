import 'package:flutter/material.dart';

import 'arcade_page.dart';
import 'game_board.dart';
import 'game_card.dart';
import 'game_fx.dart';
import 'game_page.dart';
import 'games.dart';
import 'live_room.dart';
import 'looks.dart';
import 'main.dart';
import 'pacman_page.dart';
import 'tetris_page.dart';
import 'board4_page.dart';
import 'chess_page.dart';
import 'diamantes_page.dart';
import 'gondola_page.dart';
import 'mines_page.dart';
import 'poker_page.dart';
import 'escoba_page.dart';
import 'truco_page.dart';
import 'conga_page.dart';
import 'doble_page.dart';
import 'generala_page.dart';
import 'tactica_page.dart';
import 'solitaire_page.dart';
import 'trivia_page.dart';
import 'tutti_page.dart';
import 'recent_games.dart';
import 'widgets.dart';

/// Todos los juegos: solo (contra la compu o por récord) o con alguien conectado.
class GamesPage extends StatelessWidget {
  /// Si se entra desde el menú de un equipo: «Con otro» juega directo con ese.
  final String? rival;
  const GamesPage({super.key, this.rival});

  static const _info = [
    ('chess', 'Hasta 4 · clásico o cuatro tableros en cruz'),
    ('quiz', 'Hasta 8 · miles de preguntas, 38 categorías'),
    ('pac', 'Hasta 4 en el mismo laberinto'),
    ('bomb', 'Hasta 4 · el último en pie gana'),
    ('tank', 'Hasta 4 · defiendan el núcleo'),
    ('ship', 'Hasta 4 · contra los bichos espaciales'),
    ('race', 'Hasta 4 · autos con tránsito'),
    ('climb', 'Hasta 4 · ¿quién llega arriba?'),
    ('tet', 'Hasta 4: tus líneas le caen a otro'),
    ('tut', 'Hasta 8 · letra al azar, 49 categorías'),
    ('ttt', 'Tres en línea, rapidito'),
    ('lin4', 'Hasta 4 · las fichas caen: cuatro seguidas'),
    ('dam4', 'Hasta 4 · clásicas o en cruz; comer es obligatorio'),
    ('mines', 'Hasta 4 por turnos, o el clásico solo'),
    ('gems', 'Solo o hasta 4 · alineá tres gemas iguales'),
    ('sort', 'Solo o hasta 4 · ordená la góndola de a tres'),
    ('soli', 'Solo o carrera de hasta 4 con las mismas cartas'),
    ('poker', "Hasta 4 · Texas Hold'em o tradicional"),
    ('escoba', 'Hasta 4 · con cartas españolas: sumá 15'),
    ('truco', 'Uno contra uno o en parejas · envido, truco y flor'),
    ('conga', 'Hasta 4 · juntá escaleras y tríos, cortá y hacé -10'),
    ('doble', 'Hasta 4 · cartas de colores con lado claro y oscuro'),
    ('generala', 'Hasta 4 · dados 3D: sacudí el teléfono para tirar'),
    ('tactica', 'Hasta 6 · conquistá el mundo con tu objetivo secreto'),
    ('bn', 'Hundí la flota escondida'),
    ('ahg', 'Adiviná la palabra letra por letra'),
    ('ppt', 'Piedra, papel o tijera'),
  ];

  static String _cap(String type) => switch (type) {
        'tet' => 'tetris',
        'pac' => 'pacman',
        'tut' => 'tutti',
        'quiz' => 'quiz',
        'chess' => 'chess',
        'dam4' || 'lin4' => 'board4',
        'mines' || 'soli' => 'minesoli',
        'sort' => 'sort',
        'gems' => 'gems',
        'poker' => 'poker',
        'escoba' => 'espanola',
        'truco' => 'truco',
        'conga' => 'conga',
        'doble' => 'doble',
        'generala' => 'generala',
        'tactica' => 'tactica',
        'tank' || 'bomb' || 'ship' || 'race' || 'climb' || 'circus' || 'moto' => 'arcade',
        _ => 'games'
      };

  void _solo(BuildContext context, String type) {
    switch (type) {
      case 'tet':
        Navigator.push(context, MaterialPageRoute(builder: (_) => ExitGuard(child: const TetrisPage(peerId: 'cpu', mid: '', solo: true))));
      case 'pac':
        Navigator.push(context, MaterialPageRoute(builder: (_) => ExitGuard(child: const PacmanPage(peerId: 'cpu', mid: '', solo: true))));
      case 'tut':
        Navigator.push(context, MaterialPageRoute(builder: (_) => ExitGuard(child: const TuttiPage(peerId: 'cpu', mid: '', solo: true))));
      case 'chess':
        Navigator.push(context, MaterialPageRoute(builder: (_) => ExitGuard(child: const ChessPage(peerId: 'cpu', mid: '', solo: true))));
      case 'tactica':
        Navigator.push(context, MaterialPageRoute(builder: (_) => ExitGuard(child: const TacticaPage(peerId: 'cpu', mid: '', solo: true))));
      case 'generala':
        Navigator.push(context, MaterialPageRoute(builder: (_) => ExitGuard(child: const GeneralaPage(peerId: 'cpu', mid: '', solo: true))));
      case 'doble':
        Navigator.push(context, MaterialPageRoute(builder: (_) => ExitGuard(child: const DoblePage(peerId: 'cpu', mid: '', solo: true))));
      case 'conga':
        Navigator.push(context, MaterialPageRoute(builder: (_) => ExitGuard(child: const CongaPage(peerId: 'cpu', mid: '', solo: true))));
      case 'truco':
        Navigator.push(context, MaterialPageRoute(builder: (_) => ExitGuard(child: const TrucoPage(peerId: 'cpu', mid: '', solo: true))));
      case 'escoba':
        Navigator.push(context, MaterialPageRoute(builder: (_) => ExitGuard(child: const EscobaPage(peerId: 'cpu', mid: '', solo: true))));
      case 'poker':
        Navigator.push(context, MaterialPageRoute(builder: (_) => ExitGuard(child: const PokerPage(peerId: 'cpu', mid: '', solo: true))));
      case 'mines':
        Navigator.push(context, MaterialPageRoute(builder: (_) => ExitGuard(child: const MinesPage(peerId: 'cpu', mid: '', solo: true))));
      case 'gems':
        Navigator.push(context, MaterialPageRoute(builder: (_) => ExitGuard(child: const DiamantesPage(peerId: 'cpu', mid: '', solo: true))));
      case 'sort':
        Navigator.push(context, MaterialPageRoute(builder: (_) => ExitGuard(child: const GondolaPage(peerId: 'cpu', mid: '', solo: true))));
      case 'soli':
        Navigator.push(context, MaterialPageRoute(builder: (_) => ExitGuard(child: const SolitairePage(peerId: 'cpu', mid: '', solo: true))));
      case 'dam4' || 'lin4':
        Navigator.push(context, MaterialPageRoute(builder: (_) => ExitGuard(child: Board4Page(type: type, peerId: 'cpu', mid: '', solo: true))));
      case 'quiz':
        Navigator.push(context, MaterialPageRoute(builder: (_) => ExitGuard(child: const TriviaPage(peerId: 'cpu', mid: '', solo: true))));
      case 'tank' || 'bomb' || 'ship' || 'race' || 'climb' || 'circus' || 'moto':
        Navigator.push(context, MaterialPageRoute(builder: (_) => ExitGuard(child: ArcadePage(type: type, peerId: 'cpu', mid: '', solo: true))));
      default:
        openSolo(context, type);
    }
  }

  /// Cuántos rivales se pueden sumar (los juegos por turnos son de a dos).
  static int _maxOthers(String type) => switch (type) {
        'tut' || 'quiz' => 7,
        'tactica' => 5,
        'chess' || 'dam4' || 'lin4' || 'mines' || 'soli' || 'sort' || 'gems' || 'poker' || 'escoba' || 'truco' || 'conga' || 'doble' || 'generala' => 3,
        'tet' || 'pac' || 'tank' || 'bomb' || 'ship' || 'race' || 'climb' || 'circus' || 'moto' => 3,
        _ => 1
      };

  Future<void> _withSomeone(BuildContext context, String type) async {
    final peers = appState.peerList.where((p) => p.has(_cap(type))).toList();
    if (peers.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Text('No hay ningún equipo conectado con este juego. Abrí WiFiDrop (actualizado) en el otro equipo.'),
      ));
      return;
    }
    final maxOthers = _maxOthers(type);
    List<String>? ids;
    if (rival != null) {
      if (!peers.any((p) => p.id == rival)) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text(appState.peers.containsKey(rival) ? '${appState.chatName(rival!)} tiene una versión de WiFiDrop sin este juego.' : '${appState.chatName(rival!)} ya no está conectado.'),
        ));
        return;
      }
      ids = [rival!];
    } else if (peers.length == 1) {
      ids = [peers.first.id];
    } else {
      final chosen = <String>{};
      ids = await showModalBottomSheet<List<String>>(
        context: context,
        showDragHandle: true,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, set) => SafeArea(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(maxOthers == 1 ? '¿Con quién?' : '¿Con quiénes? (hasta $maxOthers)',
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
              const SizedBox(height: 6),
              for (final p in peers)
                maxOthers == 1
                    ? ListTile(
                        leading: const Icon(Icons.devices_rounded, size: 30),
                        title: Text(p.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                        trailing: const Icon(Icons.play_arrow_rounded, size: 30),
                        onTap: () => Navigator.pop(ctx, [p.id]),
                      )
                    : CheckboxListTile(
                        value: chosen.contains(p.id),
                        secondary: const Icon(Icons.devices_rounded, size: 30),
                        title: Text(p.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                        onChanged: (v) => set(() {
                          if (v == true && chosen.length < maxOthers) {
                            chosen.add(p.id);
                          } else {
                            chosen.remove(p.id);
                          }
                        }),
                      ),
              if (maxOthers > 1)
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(54)),
                    onPressed: chosen.isEmpty ? null : () => Navigator.pop(ctx, chosen.toList()),
                    icon: const Icon(Icons.play_arrow_rounded, size: 28),
                    label: Text(chosen.isEmpty ? 'Elegí al menos uno' : 'Jugar (${chosen.length + 1} jugadores)', style: const TextStyle(fontSize: 17)),
                  ),
                ),
              const SizedBox(height: 8),
            ]),
          ),
        ),
      );
    }
    if (ids == null || ids.isEmpty || !context.mounted) return;
    if (maxOthers == 1) {
      await startGame(context, ids.first, type: type);
      return;
    }
    final res = await createRoom(type, ids);
    if (res != null && context.mounted) openGame(context, res.$2, res.$1);
  }

  @override
  Widget build(BuildContext context) {
    RecentGames.load();
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        foregroundColor: curBg == 'auto' ? Colors.white : kText,
        title: Text('🎮  Juegos', style: TextStyle(fontWeight: FontWeight.w900, color: curBg == 'auto' ? Colors.white : kText)),
      ),
      // contra quién se va a jugar (si se eligió un equipo)
      bottomNavigationBar: rival == null
          ? null
          : Container(
              color: const Color(0xFF1E1B4B),
              padding: EdgeInsets.fromLTRB(16, 10, 16, 10 + MediaQuery.of(context).padding.bottom),
              child: Row(children: [
                Avatar(id: rival!, type: appState.chatType(rival!), size: 34),
                const SizedBox(width: 10),
                Expanded(
                  child: Text('Vas a jugar contra ${appState.chatName(rival!)}',
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15.5)),
                ),
                const Text('Elegí el juego 👆', style: TextStyle(color: Colors.white60, fontSize: 12.5)),
              ]),
            ),
      // con un tema elegido, el fondo es el del tema (si no, el de siempre de los juegos)
      body: _Backdrop(
        child: SafeArea(
          child: ValueListenableBuilder<List<String>>(
            valueListenable: RecentGames.order,
            builder: (context, _, __) => LayoutBuilder(builder: (context, box) {
            // mosaico: dos por fila en el celular, más en pantallas anchas
            final cols = (box.maxWidth / 175).floor().clamp(2, 7);
            // los últimos jugados, primero
            final info = RecentGames.sort(_info, (g) => g.$1);
            return GridView(
              padding: const EdgeInsets.fromLTRB(14, 6, 14, 20),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: cols,
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                childAspectRatio: .78,
              ),
              children: [
                for (var i = 0; i < info.length; i++)
                  _GameTile(
                    key: ValueKey(info[i].$1),
                    type: info[i].$1,
                    desc: info[i].$2,
                    delay: (i * 45).clamp(0, 600),
                    onSolo: () {
                      RecentGames.mark(info[i].$1);
                      _solo(context, info[i].$1);
                    },
                    onDuo: () => _withSomeone(context, info[i].$1),
                    duoLabel: rival == null ? 'Con otro' : 'Con ${appState.chatName(rival!)}',
                  ),
              ],
            );
          }),
          ),
        ),
      ),
    );
  }
}

class _GameTile extends StatelessWidget {
  final String type, desc;
  final int delay;
  final VoidCallback onSolo, onDuo;
  final String duoLabel;
  const _GameTile({super.key, required this.type, required this.desc, required this.delay, required this.onSolo, required this.onDuo, this.duoLabel = 'Con otro'});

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
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          // la forma de las tarjetas sigue a los paneles del tema
          borderRadius: BorderRadius.circular(panelLook.maxRadius < 22 ? panelLook.maxRadius : 22),
          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [colors[1], colors[2]]),
          border: Border.all(
              color: panelLook.ink ? const Color(0xFF0B0B12) : (panelLook.accentBorder ? kAccent : Colors.white.withValues(alpha: .28)),
              width: panelLook.border > 1.5 ? panelLook.border : 1.5),
          boxShadow: [BoxShadow(color: colors[2].withValues(alpha: .45), blurRadius: 14, offset: const Offset(0, 6))],
        ),
        child: Stack(fit: StackFit.expand, children: [
          // el fondo es una captura del juego de verdad
          Image.asset('assets/previews/$type.jpg', fit: BoxFit.cover, alignment: Alignment.topCenter, errorBuilder: (c, e, st) => const SizedBox()),
          // sombra abajo para que se lean el nombre y los botones
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x00000000), Color(0x22000000), Color(0xE6000000)], stops: [0, .42, .8]),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Align(
                alignment: Alignment.topRight,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                  decoration: BoxDecoration(color: const Color(0x99000000), borderRadius: BorderRadius.circular(14)),
                  child: Beat(scale: 1.1, period: Duration(milliseconds: 1100 + delay * 3), child: Text(gameIcons[type]!, style: const TextStyle(fontSize: 17))),
                ),
              ),
              const Spacer(),
              Text(Game.names[type]!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w900, shadows: [Shadow(color: Colors.black, blurRadius: 6)])),
              Text(desc, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: Colors.white.withValues(alpha: .88), fontSize: 11.5, height: 1.15)),
              const SizedBox(height: 7),
              Row(children: [
                Expanded(child: _btn(Icons.person_rounded, 'Solo', onSolo, primary: true)),
                const SizedBox(width: 6),
                Expanded(child: _btn(Icons.people_alt_rounded, duoLabel, onDuo)),
              ]),
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _btn(IconData icon, String label, VoidCallback onTap, {bool primary = false}) => Material(
        color: primary ? Colors.white : Colors.white.withValues(alpha: .26),
        borderRadius: BorderRadius.circular(buttonLook.radius < 16 ? buttonLook.radius : 16),
        child: InkWell(
          borderRadius: BorderRadius.circular(buttonLook.radius < 16 ? buttonLook.radius : 16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 5),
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

class _Backdrop extends StatelessWidget {
  final Widget child;
  const _Backdrop({required this.child});
  @override
  Widget build(BuildContext context) =>
      curBg == 'auto' ? GameBackdrop(colors: const [Color(0xFF0B0A2A), Color(0xFF3B0764), Color(0xFF0E4A6E)], child: child) : child;
}
