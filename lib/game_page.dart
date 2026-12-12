import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'game_board.dart';
import 'game_card.dart';
import 'game_fx.dart';
import 'games.dart';
import 'main.dart';
import 'state.dart';
import 'tetris_page.dart';
import 'widgets.dart';

/// Abre la partida [mid] con [peerId] a pantalla completa.
Future<void> openGame(BuildContext context, String peerId, String mid, {bool replace = false}) {
  final type = appState.chats[peerId]?.where((x) => x.id == mid).firstOrNull?.game?['type'];
  final route = PageRouteBuilder<void>(
    transitionDuration: const Duration(milliseconds: 380),
    pageBuilder: (_, a, b) => type == 'tet' ? TetrisPage(peerId: peerId, mid: mid) : GamePage(peerId: peerId, mid: mid),
    transitionsBuilder: (_, a, b, child) => FadeTransition(
      opacity: a,
      child: ScaleTransition(scale: Tween(begin: .94, end: 1.0).animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)), child: child),
    ),
  );
  return replace ? Navigator.of(context).pushReplacement(route) : Navigator.of(context).push(route);
}

/// Pantalla del juego: fondo animado, jugadores, tablero grande, sonidos y música.
class GamePage extends StatefulWidget {
  final String peerId, mid;
  const GamePage({super.key, required this.peerId, required this.mid});

  @override
  State<GamePage> createState() => _GamePageState();
}

class _GamePageState extends State<GamePage> with WidgetsBindingObserver {
  Map<String, dynamic>? _last;
  int _confetti = 0;
  final _audio = GameAudio.instance;

  ChatMessage? get _m => appState.chats[widget.peerId]?.where((x) => x.id == widget.mid).firstOrNull;
  String get _me => appState.me.id;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    appState.addListener(_changed);
    _last = _m?.game;
    _audio.load().then((_) {
      if (mounted) setState(() {});
    });
    _audio.startMusic();
    _audio.play('start', volume: .6);
    final g = _last == null ? null : Game.fromJson(_last!);
    if (g != null && g.over && g.winner == _me) _confetti = 1;
  }

  @override
  void dispose() {
    appState.removeListener(_changed);
    WidgetsBinding.instance.removeObserver(this);
    _audio.stopMusic();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) {
      _audio.resumeMusic();
    } else if (s == AppLifecycleState.paused || s == AppLifecycleState.hidden) {
      _audio.pauseMusic();
    }
  }

  void _changed() {
    final now = _m?.game;
    if (now != null && _last != null && now['seq'] != _last!['seq']) {
      _fx(Game.fromJson(_last!), Game.fromJson(now));
    }
    _last = now;
    if (mounted) setState(() {});
  }

  /// Sonido (y confeti) según lo que cambió entre [a] y [b].
  void _fx(Game a, Game b) {
    int count(Game g, bool Function(String) f) => g.board.where(f).length;
    String move;
    switch (b.type) {
      case 'ttt':
        move = 'place';
      case 'c4':
        move = 'drop';
      case 'ppt':
        move = b.over ? 'shake' : 'tap';
      case 'dam':
        final eaten = count(a, (v) => v.isNotEmpty) > count(b, (v) => v.isNotEmpty);
        final crowned = count(b, (v) => v == 'A' || v == 'B') > count(a, (v) => v == 'A' || v == 'B');
        move = crowned ? 'crown' : (eaten ? 'capture' : 'place');
      case 'bn':
        if (count(b, (v) => v == 's') > count(a, (v) => v == 's')) {
          move = 'sunk';
        } else if (count(b, (v) => v == 'x') > count(a, (v) => v == 'x')) {
          move = 'boom';
        } else if (count(b, (v) => v == 'o') > count(a, (v) => v == 'o')) {
          move = 'splash';
        } else {
          move = 'tap';
        }
      case 'ahg':
        if (a.board.isEmpty && b.board.isNotEmpty) {
          move = 'start';
        } else if (b.errors > a.errors) {
          move = 'bad';
        } else if (count(b, (v) => v.isNotEmpty) > count(a, (v) => v.isNotEmpty)) {
          move = 'good';
        } else {
          move = 'tap';
        }
      default:
        move = 'tap';
    }
    _audio.play(move);
    if (!a.over && b.over) {
      final result = b.winner == 'empate' ? 'draw' : (b.winner == _me ? 'win' : 'lose');
      Future.delayed(Duration(milliseconds: b.type == 'ppt' ? 900 : 550), () {
        if (!mounted) return;
        _audio.play(result);
        if (result == 'win') {
          HapticFeedback.heavyImpact();
          setState(() => _confetti++);
        }
      });
    }
  }

  Future<void> _send(Game g) async {
    final m = _m;
    if (m == null) return;
    _last = g.toJson();
    appState.updateGame(m, g.toJson());
    final p = appState.peers[widget.peerId];
    final ok = p != null && await client.sendGame(p, m.id, g.toJson());
    appState.setMsgStatus(m, ok ? MsgStatus.sent : MsgStatus.failed);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Text('No se pudo mandar la jugada: ${appState.chatName(widget.peerId)} no está conectado. '
            'Mantené presionada la partida en el chat para reintentar.'),
      ));
    }
  }

  void _move(int code) {
    final m = _m;
    if (m?.game == null) return;
    final before = Game.fromJson(m!.game!);
    final g = Game.fromJson(m.game!);
    if (!g.play(_me, code)) return;
    HapticFeedback.selectionClick();
    _fx(before, g);
    _send(g);
  }

  Future<void> _rematch(Game g) async {
    final r = g.rematch();
    if (r.type == 'ahg' && r.a == _me) {
      final w = await askWord(context);
      if (w == null) return;
      r.setWord(w);
    }
    final nm = appState.addOutgoingGame(widget.peerId, r.toJson());
    final p = appState.peers[widget.peerId];
    if (p == null || !await client.sendGame(p, nm.id, r.toJson())) appState.setMsgStatus(nm, MsgStatus.failed);
    if (mounted) openGame(context, widget.peerId, nm.id, replace: true);
  }

  @override
  Widget build(BuildContext context) {
    final m = _m;
    if (m?.game == null) {
      return Scaffold(appBar: AppBar(), body: const Center(child: Text('La partida ya no está')));
    }
    final g = Game.fromJson(m!.game!);
    final rival = g.other(_me);
    final colors = gameThemes[g.type] ?? gameThemes['ttt']!;
    return Theme(
      data: Theme.of(context).copyWith(
        colorScheme: Theme.of(context).colorScheme.copyWith(primary: Colors.white, onPrimary: colors[0], secondaryContainer: Colors.white24, onSecondaryContainer: Colors.white),
      ),
      child: Scaffold(
        backgroundColor: colors[0],
        extendBodyBehindAppBar: true,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          foregroundColor: Colors.white,
          elevation: 0,
          title: Text('${gameIcons[g.type] ?? '🎮'}  ${g.title}', style: const TextStyle(fontWeight: FontWeight.w900, color: Colors.white)),
          actions: [
            IconButton(
              tooltip: _audio.music ? 'Apagar música' : 'Prender música',
              iconSize: 28,
              color: Colors.white,
              onPressed: () async {
                await _audio.setMusic(!_audio.music);
                setState(() {});
              },
              icon: Icon(_audio.music ? Icons.music_note_rounded : Icons.music_off_rounded),
            ),
            IconButton(
              tooltip: _audio.sounds ? 'Apagar sonidos' : 'Prender sonidos',
              iconSize: 28,
              color: Colors.white,
              onPressed: () async {
                await _audio.setSounds(!_audio.sounds);
                if (_audio.sounds) _audio.play('tap');
                setState(() {});
              },
              icon: Icon(_audio.sounds ? Icons.volume_up_rounded : Icons.volume_off_rounded),
            ),
            const SizedBox(width: 6),
          ],
        ),
        body: GameBackdrop(
          colors: colors,
          child: Stack(children: [
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
                child: Column(children: [
                  // jugadores
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      PlayerBadge(game: g, id: rival, me: false),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: Text('VS',
                            style: TextStyle(
                                color: Colors.white.withValues(alpha: .9),
                                fontWeight: FontWeight.w900,
                                fontSize: 20,
                                shadows: const [Shadow(color: Colors.black54, blurRadius: 8)])),
                      ),
                      PlayerBadge(game: g, id: _me, me: true),
                    ]),
                  ),
                  const SizedBox(height: 12),
                  // estado
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 300),
                    transitionBuilder: (child, a) => ScaleTransition(scale: a, child: FadeTransition(opacity: a, child: child)),
                    child: Container(
                      key: ValueKey(gameStatus(g, _me)),
                      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: .28),
                        borderRadius: BorderRadius.circular(30),
                        border: Border.all(color: Colors.white.withValues(alpha: .25)),
                      ),
                      child: Text(gameStatus(g, _me),
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 17)),
                    ),
                  ),
                  const SizedBox(height: 12),
                  // tablero
                  Expanded(
                    child: Center(
                      child: FittedBox(
                        fit: BoxFit.contain,
                        child: Padding(
                          padding: const EdgeInsets.all(8),
                          child: GameBoard(
                            game: g,
                            me: _me,
                            onMove: _move,
                            onShuffle: () {
                              g.sec = Game.randomFleet();
                              appState.updateGame(m, g.toJson());
                              _audio.play('splash', volume: .6);
                            },
                            onPickWord: () async {
                              final w = await askWord(context);
                              if (w == null) return;
                              final before = Game.fromJson(g.toJson());
                              g.setWord(w);
                              _fx(before, g);
                              await _send(g);
                            },
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (m.status == MsgStatus.failed)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(backgroundColor: kDanger, foregroundColor: Colors.white),
                        onPressed: () => _send(g),
                        icon: const Icon(Icons.refresh_rounded),
                        label: const Text('No se pudo mandar · Reintentar'),
                      ),
                    ),
                  if (g.over) ...[
                    const SizedBox(height: 10),
                    PopIn(
                      k: 'end${g.seq}',
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                        _bigButton(Icons.replay_rounded, 'Revancha', () => _rematch(g), primary: true),
                        const SizedBox(width: 12),
                        _bigButton(Icons.chat_bubble_rounded, 'Al chat', () => Navigator.pop(context)),
                      ]),
                      ),
                    ),
                  ],
                ]),
              ),
            ),
            Positioned.fill(child: Confetti(shot: _confetti)),
          ]),
        ),
      ),
    );
  }

  Widget _bigButton(IconData icon, String label, VoidCallback onTap, {bool primary = false}) => Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(22),
          onTap: onTap,
          child: Ink(
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
            decoration: BoxDecoration(
              gradient: primary
                  ? const LinearGradient(colors: [Color(0xFFFDE047), Color(0xFFF59E0B)])
                  : LinearGradient(colors: [Colors.white.withValues(alpha: .25), Colors.white.withValues(alpha: .12)]),
              borderRadius: BorderRadius.circular(22),
              boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: .3), blurRadius: 12, offset: const Offset(0, 5))],
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, size: 26, color: primary ? const Color(0xFF422006) : Colors.white),
              const SizedBox(width: 8),
              Text(label,
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: primary ? const Color(0xFF422006) : Colors.white)),
            ]),
          ),
        ),
      );
}
