import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'game_fx.dart';
import 'game_page.dart';
import 'games.dart';
import 'main.dart';
import 'pacman.dart';
import 'state.dart';

const _cyan = Color(0xFF22D3EE), _pink = Color(0xFFF472B6), _yellow = Color(0xFFFDE047);
const ghostColors = {
  'blinky': Color(0xFFFF3B5C),
  'pinky': Color(0xFFFF8BD8),
  'inky': Color(0xFF22E5FF),
  'clyde': Color(0xFFFFB347),
};

/// Pac-Man solo (con récord) o de a dos en vivo: los dos juegan el mismo laberinto,
/// gana el que hace más puntos. Comerse un fantasma acelera los fantasmas del otro.
class PacmanPage extends StatefulWidget {
  final String peerId, mid;
  final bool solo;
  const PacmanPage({super.key, required this.peerId, required this.mid, this.solo = false});

  /// Pruebas: arranca jugando, sin red.
  static bool demo = false;

  @override
  State<PacmanPage> createState() => _PacmanPageState();
}

class _PacmanPageState extends State<PacmanPage> with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  final _audio = GameAudio.instance;
  Pacman p = Pacman();
  late final Ticker _ticker;
  Duration _prev = Duration.zero;
  final _focus = FocusNode();

  String _phase = 'wait'; // wait · play · done (yo terminé, falta el otro) · end
  Timer? _net;
  StreamSubscription? _sub;
  double _lastPellet = 0;
  Offset _drag = Offset.zero;

  // el otro
  Map<String, dynamic>? _rival;
  int _rivalScore = 0, _rivalLives = 3, _rivalGe = 0;
  bool _rivalDone = false;
  DateTime _heard = DateTime(2000), _doneAt = DateTime(2000);

  // efectos
  final List<(double, double, int, double)> _popups = []; // x, y, puntos, cuándo
  String _banner = '';
  int _bannerN = 0, _confetti = 0;
  bool _won = false;
  int _best = 0;
  bool _newBest = false;

  ChatMessage? get _m => appState.chats[widget.peerId]?.where((x) => x.id == widget.mid).firstOrNull;
  String get _me => appState.me.id;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _ticker = createTicker(_tick)..start();
    _audio.load().then((_) {
      if (mounted) setState(() {});
    });
    _audio.startMusic();
    if (PacmanPage.demo) {
      _phase = 'play';
      p = Pacman(seed: 2);
      for (var i = 0; i < 60; i++) {
        p.update(1 / 30);
      }
      p.readyT = 0;
      return;
    }
    final g = _m?.game == null ? null : Game.fromJson(_m!.game!);
    if (widget.solo) {
      _loadBest();
      _start();
    } else if (g != null && g.over) {
      _phase = 'end';
      _won = g.winner == _me;
    } else {
      _sub = appState.tetrisLive.listen(_onLive);
      _send('ready');
      _net = Timer.periodic(const Duration(milliseconds: 900), (_) => _send(_phase == 'wait' ? 'ready' : 'play'));
    }
  }

  @override
  void dispose() {
    if (!widget.solo && _phase == 'play') {
      // irse es terminar con lo que hiciste
      p.over = true;
      _send('done');
    }
    _ticker.dispose();
    _net?.cancel();
    _sub?.cancel();
    _focus.dispose();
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

  Future<void> _loadBest() async {
    try {
      final sp = await SharedPreferences.getInstance();
      _best = sp.getInt('pacman_best') ?? 0;
    } catch (_) {}
  }

  void _start() {
    p = Pacman(seed: widget.solo ? null : widget.mid.hashCode);
    _phase = 'play';
    _audio.play('start');
    _focus.requestFocus();
    if (!widget.solo) {
      _net?.cancel();
      _net = Timer.periodic(const Duration(milliseconds: 220), (_) => _send(p.over ? 'done' : 'play'));
    }
  }

  // ---------------- red ----------------
  Future<void> _send(String ev) async {
    if (widget.solo || PacmanPage.demo) return;
    final peer = appState.peers[widget.peerId];
    if (peer == null) return;
    await client.sendTetris(peer, {
      'mid': widget.mid,
      'ev': ev,
      'pac': p.snapshot(),
      'sc': p.score,
      'li': p.lives,
      'ge': p.ghostsEaten,
      'done': p.over,
    });
  }

  void _onLive((String, Map<String, dynamic>) e) {
    final (peer, d) = e;
    if (peer != widget.peerId || d['mid'] != widget.mid || !mounted) return;
    _heard = DateTime.now();
    if (d['pac'] is Map) _rival = Map<String, dynamic>.from(d['pac'] as Map);
    _rivalScore = (d['sc'] as num?)?.toInt() ?? _rivalScore;
    _rivalLives = (d['li'] as num?)?.toInt() ?? _rivalLives;
    final ge = (d['ge'] as num?)?.toInt() ?? 0;
    if (_phase == 'wait' && (d['ev'] == 'ready' || d['ev'] == 'play')) {
      _send('ready');
      _start();
    }
    if (_phase == 'play' && ge > _rivalGe) {
      p.attack();
      _say('⚡ ¡Te aceleraron los fantasmas!');
      _audio.play('bad', volume: .8);
      HapticFeedback.mediumImpact();
    }
    _rivalGe = max(_rivalGe, ge);
    if (d['done'] == true && !_rivalDone) {
      _rivalDone = true;
      if (_phase == 'play') _say('${appState.chatName(widget.peerId)} terminó: $_rivalScore');
    }
    _maybeDecide();
  }

  void _maybeDecide() {
    if (_phase != 'done') return;
    final silent = DateTime.now().difference(_heard).inSeconds > 12 && DateTime.now().difference(_doneAt).inSeconds > 12;
    if (!_rivalDone && !silent) return;
    _phase = 'end';
    _net?.cancel();
    final rival = widget.peerId;
    final win = p.score > _rivalScore ? _me : (p.score < _rivalScore ? rival : 'empate');
    _won = win == _me;
    final m = _m;
    if (m?.game != null) {
      final g = Game.fromJson(m!.game!)..finishLive(win, {_me: p.score, rival: _rivalScore});
      appState.updateGame(m, g.toJson());
    }
    _audio.play(_won ? 'win' : (win == 'empate' ? 'draw' : 'lose'));
    if (_won) {
      _confetti++;
      HapticFeedback.heavyImpact();
    }
    Future.delayed(const Duration(milliseconds: 500), () => _send('done'));
  }

  // ---------------- juego ----------------
  void _say(String s) {
    _banner = s;
    _bannerN++;
  }

  void _tick(Duration now) {
    final dt = ((now - _prev).inMicroseconds / 1e6).clamp(0.0, .05);
    _prev = now;
    if (_phase == 'play' || PacmanPage.demo) {
      final wasOver = p.over;
      p.update(dt);
      for (final e in p.events) {
        switch (e) {
          case 'pellet':
            if (p.time - _lastPellet > .11) {
              _lastPellet = p.time;
              _audio.play('tap', volume: .14);
            }
          case 'power':
            _audio.play('crown', volume: .7);
            HapticFeedback.lightImpact();
          case 'ghost':
            _audio.play('capture');
            HapticFeedback.mediumImpact();
            _send('play'); // el ataque sale ya
          case 'fruit':
            _audio.play('good');
          case 'die':
            _audio.play('sunk', volume: .8);
            HapticFeedback.heavyImpact();
          case 'level':
            _audio.play('win', volume: .7);
            _say('✨ NIVEL ${p.level}');
        }
      }
      for (final (x, y, pts) in p.popups) {
        _popups.add((x, y, pts, p.time));
      }
      p.popups.clear();
      _popups.removeWhere((e) => p.time - e.$4 > 1.1);
      if (!wasOver && p.over && !PacmanPage.demo) _finishMine();
    } else if (_phase == 'done') {
      _maybeDecide();
    }
    if (mounted) setState(() {});
  }

  Future<void> _finishMine() async {
    if (widget.solo) {
      _phase = 'end';
      if (p.score > _best) {
        _best = p.score;
        _newBest = true;
        try {
          final sp = await SharedPreferences.getInstance();
          await sp.setInt('pacman_best', _best);
        } catch (_) {}
      }
      _audio.play(_newBest ? 'win' : 'lose');
      if (_newBest) _confetti++;
      return;
    }
    _phase = 'done';
    _doneAt = DateTime.now();
    _send('done');
    _maybeDecide();
  }

  void _steer((int, int) d) {
    if (_phase != 'play') return;
    p.steer(d);
  }

  KeyEventResult _key(FocusNode n, KeyEvent e) {
    if (e is KeyUpEvent) return KeyEventResult.handled;
    final k = e.logicalKey;
    final d = {
      LogicalKeyboardKey.arrowUp: (0, -1),
      LogicalKeyboardKey.keyW: (0, -1),
      LogicalKeyboardKey.arrowDown: (0, 1),
      LogicalKeyboardKey.keyS: (0, 1),
      LogicalKeyboardKey.arrowLeft: (-1, 0),
      LogicalKeyboardKey.keyA: (-1, 0),
      LogicalKeyboardKey.arrowRight: (1, 0),
      LogicalKeyboardKey.keyD: (1, 0),
    }[k];
    if (d == null) return KeyEventResult.ignored;
    _steer(d);
    return KeyEventResult.handled;
  }

  Future<void> _again() async {
    if (widget.solo) {
      setState(() {
        _newBest = false;
        _popups.clear();
        _start();
      });
      return;
    }
    final m = _m;
    if (m?.game == null) return;
    final r = Game.fromJson(m!.game!).rematch();
    final nm = appState.addOutgoingGame(widget.peerId, r.toJson());
    final peer = appState.peers[widget.peerId];
    if (peer == null || !await client.sendGame(peer, nm.id, r.toJson())) appState.setMsgStatus(nm, MsgStatus.failed);
    if (mounted) openGame(context, widget.peerId, nm.id, replace: true);
  }

  // ---------------- pantalla ----------------
  @override
  Widget build(BuildContext context) {
    final rivalName = appState.chatName(widget.peerId);
    final touch = !(Platform.isWindows || Platform.isLinux || Platform.isMacOS);
    return Scaffold(
      backgroundColor: const Color(0xFF03040F),
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        foregroundColor: Colors.white,
        elevation: 0,
        title: ShaderMask(
          shaderCallback: (r) => const LinearGradient(colors: [_yellow, _pink]).createShader(r),
          child: const Text('PAC-MAN', style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: 5, color: Colors.white)),
        ),
        actions: [
          IconButton(
            iconSize: 28,
            tooltip: _audio.music ? 'Apagar música' : 'Prender música',
            onPressed: () async {
              await _audio.setMusic(!_audio.music);
              setState(() {});
            },
            icon: Icon(_audio.music ? Icons.music_note_rounded : Icons.music_off_rounded),
          ),
          IconButton(
            iconSize: 28,
            tooltip: _audio.sounds ? 'Apagar sonidos' : 'Prender sonidos',
            onPressed: () async {
              await _audio.setSounds(!_audio.sounds);
              setState(() {});
            },
            icon: Icon(_audio.sounds ? Icons.volume_up_rounded : Icons.volume_off_rounded),
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: Focus(
        focusNode: _focus,
        autofocus: true,
        onKeyEvent: _key,
        child: GameBackdrop(
          colors: const [Color(0xFF03040F), Color(0xFF1A1050), Color(0xFF062A3D)],
          child: Stack(children: [
            SafeArea(
              child: LayoutBuilder(builder: (context, box) {
                final controlsH = touch ? 150.0 : 30.0;
                final portrait = box.maxWidth < box.maxHeight * .9;
                final hudH = portrait ? 96.0 : 0.0;
                final sideW = portrait ? 0.0 : min(150.0, box.maxWidth * .2);
                final cell = max(8.0, min((box.maxWidth - sideW * 2 - 40) / Pacman.w, (box.maxHeight - controlsH - hudH - 30) / Pacman.h).floorToDouble());
                final board = GestureDetector(
                  onPanStart: (_) => _drag = Offset.zero,
                  onPanUpdate: (d) {
                    _drag += d.delta;
                    if (_drag.distance > 14) {
                      _steer(_drag.dx.abs() > _drag.dy.abs() ? (_drag.dx > 0 ? 1 : -1, 0) : (0, _drag.dy > 0 ? 1 : -1));
                      _drag = Offset.zero;
                    }
                  },
                  child: _boardPanel(cell),
                );
                final hud = [
                  _glass(title: 'PUNTOS', child: _neon('${p.score}', 20, _yellow)),
                  _glass(
                    title: 'VIDAS',
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      for (var k = 0; k < 3; k++)
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 2),
                          child: Opacity(
                            opacity: k < p.lives ? 1 : .2,
                            child: CustomPaint(size: const Size(18, 18), painter: _PacIcon()),
                          ),
                        ),
                    ]),
                  ),
                  _glass(title: 'NIVEL', child: _neon('${p.level}', 20, _cyan)),
                  if (widget.solo)
                    _glass(title: 'RÉCORD', glow: _pink, child: _neon('${max(_best, p.score)}', 18, _pink))
                  else
                    _glass(
                      title: rivalName.toUpperCase().split(' ').first,
                      glow: _pink,
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        SizedBox(
                          width: portrait ? 46 : 95,
                          height: (portrait ? 46 : 95) * Pacman.h / Pacman.w,
                          child: CustomPaint(painter: _MazePainter.remote(_rival, p.time)),
                        ),
                        const SizedBox(width: 6),
                        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          _neon('$_rivalScore', 15, _pink),
                          Text(_rivalDone ? 'terminó' : '♥ $_rivalLives', style: TextStyle(color: Colors.white.withValues(alpha: .7), fontSize: 11)),
                        ]),
                      ]),
                    ),
                ];
                return Column(children: [
                  if (portrait)
                    SizedBox(
                      height: hudH,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          for (final h in hud) Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: h),
                        ]),
                      ),
                    ),
                  Expanded(
                    child: portrait
                        ? Center(child: board)
                        : Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                            SizedBox(
                              width: sideW,
                              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                                for (final h in hud.take(3)) Padding(padding: const EdgeInsets.all(5), child: SizedBox(width: sideW, child: h)),
                              ]),
                            ),
                            const SizedBox(width: 14),
                            board,
                            const SizedBox(width: 14),
                            SizedBox(width: sideW, child: Center(child: hud.last)),
                          ]),
                  ),
                  SizedBox(height: controlsH, child: touch ? _dpad() : _hints()),
                ]);
              }),
            ),
            if (_banner.isNotEmpty)
              IgnorePointer(
                child: Align(
                  alignment: const Alignment(0, -.55),
                  child: TweenAnimationBuilder<double>(
                    key: ValueKey(_bannerN),
                    tween: Tween(begin: 0, end: 1),
                    duration: const Duration(milliseconds: 1800),
                    builder: (context, v, child) => Opacity(
                      opacity: v < .1 ? v / .1 : (v > .75 ? (1 - v) / .25 : 1),
                      child: Transform.scale(scale: .8 + .2 * Curves.elasticOut.transform(min(1, v * 3)), child: child),
                    ),
                    child: _glass(glow: _pink, child: Text(_banner, style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w900))),
                  ),
                ),
              ),
            if (_phase != 'play' && !PacmanPage.demo) _overlay(rivalName),
            Positioned.fill(child: Confetti(shot: _confetti)),
          ]),
        ),
      ),
    );
  }

  Widget _boardPanel(double cell) {
    final danger = p.attackT > 0;
    final glow = danger ? Color.lerp(_pink, const Color(0xFFEF4444), (sin(p.time * 10) + 1) / 2)! : _cyan;
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(color: glow.withValues(alpha: .4), blurRadius: 26),
          BoxShadow(color: _pink.withValues(alpha: .2), blurRadius: 50, offset: const Offset(0, 14)),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
          child: Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [const Color(0xFF0B1030).withValues(alpha: .75), const Color(0xFF05061A).withValues(alpha: .85)],
              ),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: glow.withValues(alpha: .7), width: 1.5),
            ),
            child: SizedBox(
              width: cell * Pacman.w,
              height: cell * Pacman.h,
              child: Stack(clipBehavior: Clip.none, children: [
                Positioned.fill(child: CustomPaint(painter: _MazePainter.local(p))),
                // puntos flotantes al comer fantasmas o frutas
                for (final (x, y, pts, t0) in _popups)
                  Positioned(
                    left: (x + .5) * cell - 30,
                    top: (y + .5) * cell - 10 - (p.time - t0) * cell * 1.2,
                    width: 60,
                    child: Opacity(
                      opacity: (1 - (p.time - t0) / 1.1).clamp(0, 1),
                      child: Text('$pts', textAlign: TextAlign.center, style: const TextStyle(color: _cyan, fontWeight: FontWeight.w900, fontSize: 14, shadows: [Shadow(color: _cyan, blurRadius: 8)])),
                    ),
                  ),
                if (p.readyT > 0 && _phase == 'play')
                  Positioned(
                    left: 0,
                    right: 0,
                    top: 11 * cell - 4,
                    child: Center(child: Beat(child: _neon('¡LISTO!', cell * 1.1, _yellow))),
                  ),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  Widget _overlay(String rivalName) {
    Widget content;
    if (_phase == 'wait') {
      content = Column(mainAxisSize: MainAxisSize.min, children: [
        const SizedBox(width: 44, height: 44, child: CircularProgressIndicator(color: _yellow, strokeWidth: 4)),
        const SizedBox(height: 16),
        Text('Esperando a $rivalName', style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800)),
        const SizedBox(height: 6),
        Text('Tiene que abrir la partida en el chat.', style: TextStyle(color: Colors.white.withValues(alpha: .7))),
      ]);
    } else if (_phase == 'done') {
      content = Column(mainAxisSize: MainAxisSize.min, children: [
        _neon('Hiciste ${p.score}', 28, _yellow),
        const SizedBox(height: 10),
        Text('$rivalName sigue jugando: va $_rivalScore', style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700)),
        const SizedBox(height: 12),
        const SizedBox(width: 36, height: 36, child: CircularProgressIndicator(color: _pink, strokeWidth: 3)),
      ]);
    } else {
      final solo = widget.solo;
      content = Column(mainAxisSize: MainAxisSize.min, children: [
        Text(solo ? (_newBest ? '🏆' : '👻') : (_won ? '🏆' : '👻'), style: const TextStyle(fontSize: 60)),
        _neon(solo ? (_newBest ? '¡NUEVO RÉCORD!' : 'FIN DEL JUEGO') : (_won ? '¡GANASTE!' : (p.score == _rivalScore ? 'EMPATE' : 'PERDISTE')), 34, _yellow),
        const SizedBox(height: 12),
        Row(mainAxisSize: MainAxisSize.min, children: [
          _result(solo ? 'Puntos' : 'Vos', '${p.score}'),
          const SizedBox(width: 26),
          if (solo) _result('Récord', '$_best') else _result(rivalName, '$_rivalScore'),
          const SizedBox(width: 26),
          _result('Nivel', '${p.level}'),
        ]),
        const SizedBox(height: 16),
        Row(mainAxisSize: MainAxisSize.min, children: [
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: _yellow, foregroundColor: const Color(0xFF231A00), padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14)),
            onPressed: _again,
            icon: const Icon(Icons.replay_rounded, size: 26),
            label: Text(solo ? 'Otra vez' : 'Revancha', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
          ),
          const SizedBox(width: 12),
          FilledButton.tonalIcon(
            style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14)),
            onPressed: () => Navigator.pop(context),
            icon: Icon(solo ? Icons.grid_view_rounded : Icons.chat_bubble_rounded),
            label: Text(solo ? 'Salir' : 'Al chat'),
          ),
        ]),
      ]);
    }
    return Positioned.fill(
      child: Container(
        color: Colors.black.withValues(alpha: .4),
        alignment: Alignment.center,
        padding: const EdgeInsets.all(20),
        child: FittedBox(fit: BoxFit.scaleDown, child: _glass(child: Padding(padding: const EdgeInsets.all(14), child: content))),
      ),
    );
  }

  Widget _result(String label, String v) => Column(children: [
        Text(label, style: TextStyle(color: Colors.white.withValues(alpha: .75), fontWeight: FontWeight.w700)),
        _neon(v, 24, _cyan),
      ]);

  Widget _dpad() {
    Widget b(IconData icon, (int, int) d) => GestureDetector(
          onTapDown: (_) => _steer(d),
          child: _glass(pad: 10, child: Icon(icon, color: Colors.white, size: 36)),
        );
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        b(Icons.keyboard_arrow_up_rounded, (0, -1)),
        const SizedBox(height: 6),
        Row(mainAxisSize: MainAxisSize.min, children: [
          b(Icons.keyboard_arrow_left_rounded, (-1, 0)),
          const SizedBox(width: 70),
          b(Icons.keyboard_arrow_right_rounded, (1, 0)),
        ]),
        const SizedBox(height: 6),
        b(Icons.keyboard_arrow_down_rounded, (0, 1)),
      ]),
    );
  }

  Widget _hints() => FittedBox(
        fit: BoxFit.scaleDown,
        child: Text('Flechas o W A S D para moverte · comé las pastillas grandes para cazar fantasmas',
            style: TextStyle(color: Colors.white.withValues(alpha: .6), fontWeight: FontWeight.w600)),
      );

  Widget _glass({String? title, required Widget child, Color glow = _cyan, double pad = 10}) => Container(
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), boxShadow: [BoxShadow(color: glow.withValues(alpha: .22), blurRadius: 16)]),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
            child: Container(
              padding: EdgeInsets.all(pad),
              decoration: BoxDecoration(
                gradient: LinearGradient(colors: [Colors.white.withValues(alpha: .15), Colors.white.withValues(alpha: .04)]),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: glow.withValues(alpha: .55), width: 1.2),
              ),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                if (title != null) ...[
                  Text(title, style: TextStyle(color: glow, fontSize: 11, fontWeight: FontWeight.w900, letterSpacing: 2, shadows: [Shadow(color: glow, blurRadius: 8)])),
                  const SizedBox(height: 5),
                ],
                child,
              ]),
            ),
          ),
        ),
      );

  Widget _neon(String s, double size, Color c) => Text(s,
      style: TextStyle(
        color: Color.lerp(c, Colors.white, .35),
        fontSize: size,
        fontWeight: FontWeight.w900,
        letterSpacing: 1.5,
        shadows: [Shadow(color: c, blurRadius: size / 3), Shadow(color: c.withValues(alpha: .6), blurRadius: size)],
      ));
}

/// Vista para dibujar: la partida propia o lo que manda el otro.
class _MazePainter extends CustomPainter {
  final List<int> food;
  final (double, double)? pac;
  final (int, int) pacDir;
  final bool pacMoving;
  final double dying; // 0 vivo, 0..1 animación de muerte
  final List<(double, double, String, int, (int, int), double)> ghosts; // x, y, nombre, 0 normal/1 asustado/2 ojos, dir, bob
  final double time, fright;
  final (int, int)? fruit;
  final bool mini;

  _MazePainter._(this.food, this.pac, this.pacDir, this.pacMoving, this.dying, this.ghosts, this.time, this.fright, this.fruit, this.mini);

  factory _MazePainter.local(Pacman p) => _MazePainter._(
        p.food,
        p.pac.pos,
        p.pac.dir,
        p.pac.moving && p.readyT <= 0,
        p.dying ? 1 - p.deathT / 1.5 : 0,
        [
          for (final g in p.ghosts)
            (
              g.state == 'house' ? g.x.toDouble() : g.pos.$1,
              g.state == 'house' ? g.y + sin(g.bob * 6) * .18 : g.pos.$2,
              g.name,
              g.state == 'eaten' ? 2 : (g.scared ? 1 : 0),
              g.dir,
              0.0,
            )
        ],
        p.time,
        p.frightT,
        p.fruit,
        false,
      );

  factory _MazePainter.remote(Map<String, dynamic>? r, double time) {
    final f = '${r?['f'] ?? ''}';
    final food = f.length == Pacman.w * Pacman.h ? [for (final c in f.split('')) int.tryParse(c) ?? 0] : List.filled(Pacman.w * Pacman.h, 0);
    final pp = r?['p'] as List?;
    final gs = (r?['g'] as List?) ?? const [];
    const names = ['blinky', 'pinky', 'inky', 'clyde'];
    return _MazePainter._(
      food,
      pp == null ? null : ((pp[0] as num).toDouble(), (pp[1] as num).toDouble()),
      (-1, 0),
      true,
      0,
      [
        for (var k = 0; k < gs.length && k < 4; k++)
          (((gs[k] as List)[0] as num).toDouble(), ((gs[k] as List)[1] as num).toDouble(), names[k], ((gs[k] as List)[2] as num).toInt(), (0, 1), 0.0)
      ],
      time,
      0,
      null,
      true,
    );
  }

  static final _wallCache = <double, Path>{};

  static Path _walls(double c) => _wallCache.putIfAbsent(c, () {
        final path = Path();
        bool open(int x, int y) {
          if (y < 0 || y >= Pacman.h || x < 0 || x >= Pacman.w) return false;
          final ch = Pacman.maze[y][x];
          return ch != '#' && ch != '_';
        }

        final i = c * .32;
        for (var y = 0; y < Pacman.h; y++) {
          for (var x = 0; x < Pacman.w; x++) {
            if (Pacman.maze[y][x] != '#') continue;
            final l = x * c, r = (x + 1) * c, t = y * c, b = (y + 1) * c;
            final oL = open(x - 1, y), oR = open(x + 1, y), oT = open(x, y - 1), oB = open(x, y + 1);
            final ll = oL ? l + i : l, rr = oR ? r - i : r, tt = oT ? t + i : t, bb = oB ? b - i : b;
            if (oT) path.addPolygon([Offset(ll, tt), Offset(rr, tt)], false);
            if (oB) path.addPolygon([Offset(ll, bb), Offset(rr, bb)], false);
            if (oL) path.addPolygon([Offset(ll, tt), Offset(ll, bb)], false);
            if (oR) path.addPolygon([Offset(rr, tt), Offset(rr, bb)], false);
          }
        }
        return path;
      });

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.width / Pacman.w;
    if (mini) canvas.drawRRect(RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(4)), Paint()..color = Colors.black.withValues(alpha: .3));
    // paredes de neón
    final walls = _walls(c);
    if (!mini) {
      canvas.drawPath(
          walls,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = c * .32
            ..strokeCap = StrokeCap.round
            ..color = const Color(0xFF2563EB).withValues(alpha: .5)
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, c * .35));
    }
    canvas.drawPath(
        walls,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = max(1, c * .1)
          ..strokeCap = StrokeCap.round
          ..color = const Color(0xFF60A5FA));
    // puerta de la casa
    canvas.drawLine(Offset(Pacman.door.$1 * c, (Pacman.door.$2 + .5) * c), Offset((Pacman.door.$1 + 1) * c, (Pacman.door.$2 + .5) * c),
        Paint()
          ..color = _pink
          ..strokeWidth = max(1, c * .15));
    // comida
    final pulse = (sin(time * 7) + 1) / 2;
    for (var k = 0; k < food.length; k++) {
      if (food[k] == 0) continue;
      final o = Offset((k % Pacman.w + .5) * c, (k ~/ Pacman.w + .5) * c);
      if (food[k] == 1) {
        canvas.drawCircle(o, max(.8, c * .1), Paint()..color = const Color(0xFFFFE4C4));
      } else {
        final r = c * (.24 + .08 * pulse);
        if (!mini) {
          canvas.drawCircle(o, r * 1.8, Paint()
            ..color = const Color(0xFFFFE4C4).withValues(alpha: .35)
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, c * .3));
        }
        canvas.drawCircle(o, r, Paint()..color = const Color(0xFFFFF1D6));
      }
    }
    // frutita (cereza)
    if (fruit != null) {
      final o = Offset((fruit!.$1 + .5) * c, (fruit!.$2 + .55) * c);
      final bob = sin(time * 5) * c * .06;
      canvas.drawLine(o + Offset(-c * .15, bob), o + Offset(c * .1, -c * .4 + bob), Paint()
        ..color = const Color(0xFF4ADE80)
        ..strokeWidth = c * .08);
      canvas.drawLine(o + Offset(c * .17, bob), o + Offset(c * .1, -c * .4 + bob), Paint()
        ..color = const Color(0xFF4ADE80)
        ..strokeWidth = c * .08);
      for (final dx in [-.17, .17]) {
        canvas.drawCircle(o + Offset(c * dx, c * .08 + bob), c * .2, Paint()..color = const Color(0xFFEF4444));
        canvas.drawCircle(o + Offset(c * dx - c * .06, c * .02 + bob), c * .06, Paint()..color = Colors.white70);
      }
    }
    // fantasmas
    for (final (gx, gy, name, st, dir, _) in ghosts) {
      _ghost(canvas, Offset((gx + .5) * c, (gy + .5) * c), c, name, st, dir);
    }
    // pac
    if (pac != null) _pac(canvas, Offset((pac!.$1 + .5) * c, (pac!.$2 + .5) * c), c);
  }

  void _pac(Canvas canvas, Offset o, double c) {
    final r = c * .46;
    final ang = switch (pacDir) { (1, 0) => 0.0, (0, 1) => pi / 2, (-1, 0) => pi, _ => -pi / 2 };
    var mouth = pacMoving ? (sin(time * 16).abs() * .75 + .04) : .35;
    if (dying > 0) mouth = min(pi, .2 + dying * pi * 1.15);
    if (dying >= .98) return;
    final rect = Rect.fromCircle(center: o, radius: r);
    if (!mini) {
      canvas.drawCircle(o, r * 1.3, Paint()
        ..color = _yellow.withValues(alpha: .35)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, c * .4));
    }
    canvas.drawArc(
        rect,
        ang + mouth,
        2 * pi - 2 * mouth,
        true,
        Paint()
          ..shader = const RadialGradient(center: Alignment(-.3, -.4), colors: [Color(0xFFFFF7B0), _yellow, Color(0xFFEAB308)]).createShader(rect));
    if (!mini && dying == 0) {
      // ojito
      final eye = o + Offset.fromDirection(ang - pi / 2, r * .5) + Offset.fromDirection(ang, r * .1);
      canvas.drawCircle(eye, r * .11, Paint()..color = const Color(0xFF1F1300));
    }
  }

  void _ghost(Canvas canvas, Offset o, double c, String name, int st, (int, int) dir) {
    final r = c * .44;
    final flashing = st == 1 && fright < 2 && (time * 6).floor().isEven;
    final color = st == 1 ? (flashing ? Colors.white : const Color(0xFF3B4BFF)) : (ghostColors[name] ?? Colors.red);
    if (st != 2) {
      final body = Path()..moveTo(o.dx - r, o.dy + r);
      body.lineTo(o.dx - r, o.dy - r * .1);
      body.arcTo(Rect.fromCircle(center: o + Offset(0, -r * .1), radius: r), pi, pi, false);
      body.lineTo(o.dx + r, o.dy + r);
      // falda ondulada que se mueve
      const bumps = 3;
      final phase = (time * 8).floor().isEven ? 0.0 : .5;
      for (var k = bumps * 2; k > 0; k--) {
        final x = o.dx - r + (k - 1 + phase) * (2 * r / (bumps * 2));
        final y = o.dy + r - (k.isEven ? r * .28 : 0);
        body.lineTo(x.clamp(o.dx - r, o.dx + r), y);
      }
      body.close();
      if (!mini) {
        canvas.drawPath(body, Paint()
          ..color = color.withValues(alpha: .45)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, c * .35));
      }
      canvas.drawPath(
          body,
          Paint()
            ..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color.lerp(color, Colors.white, .35)!, color])
                .createShader(Rect.fromCircle(center: o, radius: r)));
    }
    if (mini) return;
    if (st == 1) {
      // asustado: ojitos y boca en zigzag
      final ec = flashing ? const Color(0xFFEF4444) : const Color(0xFFFFE4C4);
      canvas.drawCircle(o + Offset(-r * .32, -r * .2), r * .12, Paint()..color = ec);
      canvas.drawCircle(o + Offset(r * .32, -r * .2), r * .12, Paint()..color = ec);
      final m = Path()..moveTo(o.dx - r * .55, o.dy + r * .35);
      for (var k = 1; k <= 6; k++) {
        m.lineTo(o.dx - r * .55 + k * r * .18, o.dy + r * (k.isOdd ? .2 : .35));
      }
      canvas.drawPath(m, Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = r * .1
        ..color = ec);
      return;
    }
    // ojos que miran para donde va
    for (final s in [-1, 1]) {
      final e = o + Offset(s * r * .36, -r * .2);
      canvas.drawOval(Rect.fromCenter(center: e, width: r * .5, height: r * .62), Paint()..color = Colors.white);
      canvas.drawCircle(e + Offset(dir.$1 * r * .13, dir.$2 * r * .16), r * .14, Paint()..color = const Color(0xFF1E3A8A));
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => true;
}

class _PacIcon extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final r = Rect.fromLTWH(0, 0, size.width, size.height);
    canvas.drawArc(r, .6, 2 * pi - 1.2, true, Paint()..color = _yellow);
  }

  @override
  bool shouldRepaint(_PacIcon old) => false;
}
