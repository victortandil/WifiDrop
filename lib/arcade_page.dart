import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'arcade.dart';
import 'arcade_games.dart';
import 'game_fx.dart';
import 'game_page.dart';
import 'games.dart';
import 'joystick.dart';
import 'live_room.dart';
import 'main.dart';

/// Pantalla común de los juegos de acción (tanques, bombas, naves, carrera,
/// escaladores, circo y motos): solo o de 2 a 4, con pad, botones, sonidos y música.
class ArcadePage extends StatefulWidget {
  final String type, peerId, mid;
  final bool solo;
  const ArcadePage({super.key, required this.type, required this.peerId, required this.mid, this.solo = false});

  /// Pruebas: arranca jugando sin red, con [demoPlayers] jugadores.
  static bool demo = false;
  static int demoPlayers = 1;

  @override
  State<ArcadePage> createState() => _ArcadePageState();
}

class _ArcadePageState extends State<ArcadePage> with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  final _audio = GameAudio.instance;
  late final Arcade g = makeArcade(widget.type);
  LiveRoom? _room;
  late final Ticker _ticker;
  Duration _prev = Duration.zero;
  final _focus = FocusNode();
  final _rnd = Random();
  Timer? _net;

  String _phase = 'wait'; // wait · count · play · done · end
  int _count = 3, _snapN = -1, _lastSnap = -1, _confetti = 0, _best = 0, _bannerN = 0;
  double _sendAcc = 0, _countT = 0;
  bool _recorded = false, _newBest = false;
  String _banner = '';
  final List<Map<String, dynamic>> _pending = [];
  final Set<String> _done = {};
  final Set<String> _keys = {};

  String get _me => appState.me.id;
  bool get _host => _room == null || _room!.isHost;
  Pad get _pad => g.pad(_me);

  Game? get _game {
    final m = appState.chats[widget.peerId]?.where((x) => x.id == widget.mid).firstOrNull;
    return m?.game == null ? null : Game.fromJson(m!.game!);
  }

  String _name(String id) {
    if (id == _me) return 'Vos';
    if (id.startsWith('bot')) return 'Robot ${id.substring(3)}';
    if (ArcadePage.demo) return ['Victor', 'Ana', 'Leo'][max(0, g.players.indexOf(id) - 1) % 3];
    return _room?.name(id) ?? 'Jugador';
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _ticker = createTicker(_tick)..start();
    _audio.load().then((_) {
      if (mounted) setState(() {});
    });
    _audio.startMusic(g.music);
    g.local = _me;
    if (ArcadePage.demo) {
      g.start([_me, 'pc1', 'pc2', 'pc3'].take(ArcadePage.demoPlayers).toList(), 7);
      for (var i = 0; i < 90; i++) {
        g.update(1 / 30);
        g.fx.update(1 / 30);
      }
      _phase = 'play';
      return;
    }
    if (widget.solo) {
      _loadBest();
      g.start([_me], _rnd.nextInt(1 << 30));
      _startCount();
      return;
    }
    final gm = _game;
    if (gm == null) return;
    _room = LiveRoom.of(gm, widget.mid, _me)..start();
    _room!.stream.listen(_onLive);
    if (gm.over) {
      _phase = 'end';
      return;
    }
    _net = Timer.periodic(const Duration(milliseconds: 800), (_) {
      // los invitados avisan que siguen (y mandan la palanca) aunque no la muevan
      if (g.shared && !_host && (_phase == 'play' || _phase == 'count')) _sendPad();
      if (_phase == 'wait') {
        _room!.send({'ev': 'hello'});
        if (_host && _room!.others.every((o) => _room!.silence(o) < 3)) _hostGo();
      }
    });
    _room!.send({'ev': 'hello'});
  }

  @override
  void dispose() {
    if (_room != null && (_phase == 'play' || _phase == 'count')) {
      // irse en medio de la partida: avisar que terminé
      _room!.send({'ev': 'gh', 'done': true, 'sc': g.score[_me] ?? 0, 'g': g.ghostOf(_me)});
    }
    _ticker.dispose();
    _net?.cancel();
    _room?.dispose();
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
      _best = sp.getInt('arcade_best_${widget.type}') ?? 0;
    } catch (_) {}
  }

  // ---------------- arranque ----------------
  void _hostGo() {
    if (_phase != 'wait' || _room == null) return;
    final ids = [_me, ..._room!.others.where((o) => _room!.silence(o) < 3)];
    if (ids.length < 2) return;
    final seed = _rnd.nextInt(1 << 30);
    _room!.send({'ev': 'go', 'ids': ids, 'seed': seed});
    g.start(ids, seed);
    _startCount();
  }

  void _startCount() {
    _phase = 'count';
    _count = 3;
    _countT = 0;
    _audio.play('tap');
  }

  // ---------------- red ----------------
  void _onLive((String, Map<String, dynamic>) e) {
    final (src, d) = e;
    if (!mounted) return;
    switch (d['ev']) {
      case 'go':
        if (_phase == 'wait' && src == _room!.host) {
          g.start([for (final x in d['ids'] as List) '$x'], (d['seed'] as num).toInt());
          _startCount();
        }
      case 'pad':
        if (g.shared && _host && d['p'] is Map) g.pad(src).fromJson(d['p'] as Map);
      case 'st':
        if (!g.shared || _host || src != _room!.host) return;
        final n = (d['n'] as num?)?.toInt() ?? 0;
        if (n <= _lastSnap) return;
        _lastSnap = n;
        g.apply(d);
        for (final ev in (d['E'] as List? ?? const [])) {
          _event(Map<String, dynamic>.from(ev as Map), remote: true);
        }
        if (d['over'] == true) _end();
      case 'gh':
        if (d['g'] is Map) g.setGhost(src, Map<String, dynamic>.from(d['g'] as Map));
        g.score[src] = (d['sc'] as num?)?.toInt() ?? g.score[src] ?? 0;
        if (d['done'] == true) _done.add(src);
    }
  }

  void _sendPad() {
    if (_room == null || _host || !g.shared) return;
    _room!.sendHost({'ev': 'pad', 'p': _pad.toJson()});
  }

  // ---------------- juego ----------------
  void _event(Map<String, dynamic> e, {bool remote = false}) {
    final only = e['p'] as String?;
    if (only != null && only != _me) return;
    if (e['s'] != null) _audio.play('${e['s']}', volume: e['s'] == 'tap' ? .25 : .7);
    if (e['t'] != null) {
      _banner = '${e['t']}';
      _bannerN++;
    }
    if (remote && e['x'] != null) {
      g.fx.burst((e['x'] as num).toDouble(), (e['y'] as num).toDouble(), Color((e['c'] as num).toInt()), (e['n'] as num?)?.toInt() ?? 16,
          (e['v'] as num?)?.toDouble() ?? 4);
    }
  }

  void _tick(Duration now) {
    final dt = ((now - _prev).inMicroseconds / 1e6).clamp(0.0, .05);
    _prev = now;
    g.fx.update(dt);
    if (_phase == 'count') {
      _countT += dt;
      if (_countT >= 1) {
        _countT -= 1;
        _count--;
        if (_count > 0) {
          _audio.play('tap');
        } else {
          _phase = 'play';
          _audio.play('start');
          _focus.requestFocus();
          _net?.cancel();
          if (_room != null) {
            _net = Timer.periodic(const Duration(seconds: 1), (_) {
              _checkRaceEnd();
              if (g.shared && !_host) _sendPad(); // sigo acá
            });
          }
        }
      }
    }
    if (_room != null && g.shared && (_phase == 'play' || _phase == 'done')) {
      if (_host) {
        // invitado que se cortó: se le suelta la palanca
        for (final o in _room!.others) {
          if (_room!.silence(o) > 3) {
            final p = g.pad(o);
            p.x = p.y = 0;
            p.a = p.b = false;
          }
        }
      } else if (_room!.silence(_room!.host) > 6) {
        _banner = '📡 Se cortó ${_name(_room!.host)}';
        _bannerN++;
        _end();
      }
    }
    final simulate = ArcadePage.demo || (_phase == 'play' || _phase == 'done') && (!g.shared || _host);
    if (simulate) {
      final wasOver = g.over;
      g.update(dt);
      for (final e in g.events) {
        _event(e);
        if (_room != null && g.shared) _pending.add(e);
      }
      g.events.clear();
      if (_room != null) {
        _sendAcc += dt;
        if (_sendAcc >= (g.shared ? .06 : .1)) {
          _sendAcc = 0;
          if (g.shared) {
            _room!.send({'ev': 'st', 'n': ++_snapN, ...g.snapshot(), 'over': g.over, 'E': List.of(_pending)});
            _pending.clear();
          } else {
            _room!.send({'ev': 'gh', 'g': g.ghostOf(_me), 'sc': g.score[_me] ?? 0, 'done': g.finished(_me)});
          }
        }
      }
      if (!ArcadePage.demo) {
        if (g.shared && !wasOver && g.over) _end();
        if (!g.shared && g.finished(_me) && _phase == 'play') {
          if (_room == null) {
            _end(); // solo: no hay a quién esperar
          } else {
            _phase = 'done';
            _audio.play('good');
            _checkRaceEnd();
          }
        }
      }
    } else if (g.shared && _phase == 'play') {
      g.guestStep(dt);
    }
    if (mounted) setState(() {});
  }

  /// Carreras: termina cuando terminaron todos (o los que no dan señales).
  void _checkRaceEnd() {
    if (g.shared || _room == null || _phase != 'done') return;
    final waiting = _room!.others.where((o) => g.players.contains(o) && !_done.contains(o) && _room!.silence(o) < 10);
    if (waiting.isEmpty) _end();
  }

  Future<void> _end() async {
    if (_phase == 'end') return;
    _phase = 'end';
    final rank = g.ranking();
    if (widget.solo || _room == null) {
      final sc = g.score[_me] ?? 0;
      if (sc > _best) {
        _best = sc;
        _newBest = true;
        try {
          final sp = await SharedPreferences.getInstance();
          await sp.setInt('arcade_best_${widget.type}', _best);
        } catch (_) {}
      }
      final iWon = rank.isNotEmpty && rank.first.$1 == _me && g.players.length > 1;
      _audio.play(_newBest || iWon ? 'win' : 'lose');
      if (_newBest || iWon) _confetti++;
      return;
    }
    final tie = rank.length > 1 && rank[0].$2 == rank[1].$2 && !g.shared;
    final won = !tie && rank.first.$1 == _me;
    _audio.play(won ? 'win' : 'lose');
    if (won) _confetti++;
    if (!_recorded) {
      _recorded = true;
      _room!.record(tie ? 'empate' : rank.first.$1, {for (final (p, s) in rank) p: s});
    }
  }

  Future<void> _again() async {
    if (widget.solo) {
      setState(() {
        _newBest = false;
        g.start([_me], _rnd.nextInt(1 << 30));
        _startCount();
      });
      return;
    }
    if (_room == null) return;
    final res = await createRoom(widget.type, _room!.others, rematchOf: widget.mid);
    if (res != null && mounted) openGame(context, res.$2, res.$1, replace: true);
  }

  // ---------------- controles ----------------
  void _move(Offset v) {
    _pad.x = v.dx;
    _pad.y = v.dy;
    _sendPad();
  }

  void _button(bool a, bool down) {
    if (a) {
      if (down && !_pad.a) _pad.aHit = true;
      _pad.a = down;
    } else {
      if (down && !_pad.b) _pad.bHit = true;
      _pad.b = down;
    }
    _sendPad();
  }

  KeyEventResult _key(FocusNode n, KeyEvent e) {
    final k = e.logicalKey;
    const left = [LogicalKeyboardKey.arrowLeft, LogicalKeyboardKey.keyA];
    const right = [LogicalKeyboardKey.arrowRight, LogicalKeyboardKey.keyD];
    const up = [LogicalKeyboardKey.arrowUp, LogicalKeyboardKey.keyW];
    const down = [LogicalKeyboardKey.arrowDown, LogicalKeyboardKey.keyS];
    const btnA = [LogicalKeyboardKey.space, LogicalKeyboardKey.keyJ, LogicalKeyboardKey.enter];
    const btnB = [LogicalKeyboardKey.keyK, LogicalKeyboardKey.keyX, LogicalKeyboardKey.shiftLeft];
    final isDown = e is! KeyUpEvent;
    String? id;
    if (left.contains(k)) id = 'l';
    if (right.contains(k)) id = 'r';
    if (up.contains(k)) id = 'u';
    if (down.contains(k)) id = 'd';
    if (btnA.contains(k)) {
      if (e is! KeyRepeatEvent) _button(true, isDown);
      return KeyEventResult.handled;
    }
    if (btnB.contains(k)) {
      if (e is! KeyRepeatEvent) _button(false, isDown);
      return KeyEventResult.handled;
    }
    if (id == null) return KeyEventResult.ignored;
    isDown ? _keys.add(id) : _keys.remove(id);
    _move(Offset((_keys.contains('r') ? 1 : 0) - (_keys.contains('l') ? 1 : 0).toDouble(), (_keys.contains('d') ? 1 : 0) - (_keys.contains('u') ? 1 : 0).toDouble()));
    return KeyEventResult.handled;
  }

  // ---------------- pantalla ----------------
  @override
  Widget build(BuildContext context) {
    final touch = !(Platform.isWindows || Platform.isLinux || Platform.isMacOS) || ArcadePage.demo;
    final accent = g.colors.last;
    return Scaffold(
      backgroundColor: g.colors.first,
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        foregroundColor: Colors.white,
        elevation: 0,
        title: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(g.title.toUpperCase(),
              style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: 4, color: Colors.white, shadows: [Shadow(color: accent, blurRadius: 12)])),
        ),
        actions: [
          IconButton(
            iconSize: 28,
            onPressed: () async {
              await _audio.setMusic(!_audio.music);
              if (mounted) setState(() {});
            },
            icon: Icon(_audio.music ? Icons.music_note_rounded : Icons.music_off_rounded),
          ),
          IconButton(
            iconSize: 28,
            onPressed: () async {
              await _audio.setSounds(!_audio.sounds);
              if (mounted) setState(() {});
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
          colors: g.colors,
          child: Stack(children: [
            SafeArea(
              child: LayoutBuilder(builder: (context, box) {
                final controlsH = touch ? 180.0 : 30.0;
                const hudH = 62.0;
                final availW = box.maxWidth - 24, availH = box.maxHeight - controlsH - hudH - 24;
                var w = availW, h = w / g.aspect;
                if (h > availH) {
                  h = availH;
                  w = h * g.aspect;
                }
                return Column(children: [
                  SizedBox(height: hudH, child: _hud()),
                  Expanded(child: Center(child: _board(w, h, accent))),
                  SizedBox(height: controlsH, child: touch ? _controls(accent) : _hints()),
                ]);
              }),
            ),
            if (_banner.isNotEmpty)
              IgnorePointer(
                child: Align(
                  alignment: const Alignment(0, -.5),
                  child: TweenAnimationBuilder<double>(
                    key: ValueKey(_bannerN),
                    tween: Tween(begin: 0, end: 1),
                    duration: const Duration(milliseconds: 1700),
                    builder: (context, v, child) => Opacity(
                      opacity: v < .1 ? v / .1 : (v > .75 ? (1 - v) / .25 : 1),
                      child: Transform.scale(scale: .8 + .2 * Curves.elasticOut.transform(min(1, v * 3)), child: child),
                    ),
                    child: _glass(accent, Text(_banner, style: const TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.w900))),
                  ),
                ),
              ),
            if (_phase != 'play' && !ArcadePage.demo) _overlay(accent),
            Positioned.fill(child: Confetti(shot: _confetti)),
          ]),
        ),
      ),
    );
  }

  Widget _hud() {
    final st = g.status(_me);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          for (final p in g.players)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: _glass(
                g.colorOf(p),
                Row(mainAxisSize: MainAxisSize.min, children: [
                  Container(width: 12, height: 12, decoration: BoxDecoration(shape: BoxShape.circle, color: g.colorOf(p), boxShadow: [BoxShadow(color: g.colorOf(p), blurRadius: 6)])),
                  const SizedBox(width: 6),
                  Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                    Text(_name(p), style: TextStyle(color: Colors.white.withValues(alpha: .8), fontSize: 11, fontWeight: FontWeight.w700)),
                    Row(mainAxisSize: MainAxisSize.min, children: [
                      Text('${g.score[p] ?? 0}', style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w900)),
                      if (g.lives.containsKey(p)) ...[
                        const SizedBox(width: 6),
                        Text('♥' * max(0, g.lives[p]!), style: const TextStyle(color: Color(0xFFF87171), fontSize: 12)),
                      ],
                    ]),
                  ]),
                ]),
                pad: 8,
              ),
            ),
          if (st.isNotEmpty) Padding(padding: const EdgeInsets.only(left: 6), child: _glass(g.colors.last, Text(st, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900)), pad: 10)),
          if (widget.solo && g.players.where((p) => !p.startsWith('bot')).length == 1)
            Padding(
              padding: const EdgeInsets.only(left: 6),
              child: _glass(const Color(0xFFF472B6), Text('Récord ${max(_best, g.score[_me] ?? 0)}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900)), pad: 10),
            ),
        ]),
      ),
    );
  }

  Widget _board(double w, double h, Color accent) => Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          boxShadow: [BoxShadow(color: accent.withValues(alpha: .45), blurRadius: 26), BoxShadow(color: Colors.black.withValues(alpha: .5), blurRadius: 30, offset: const Offset(0, 14))],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: Container(
            width: w,
            height: h,
            decoration: BoxDecoration(border: Border.all(color: accent.withValues(alpha: .7), width: 1.5), borderRadius: BorderRadius.circular(16)),
            child: CustomPaint(painter: _GamePainter(g, _me, _name)),
          ),
        ),
      );

  Widget _controls(Color accent) {
    Widget btn(IconData icon, bool a, double size, Color c) => Listener(
          onPointerDown: (_) => _button(a, true),
          onPointerUp: (_) => _button(a, false),
          onPointerCancel: (_) => _button(a, false),
          child: Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(center: const Alignment(-.3, -.4), colors: [Color.lerp(c, Colors.white, .6)!, c, Color.lerp(c, Colors.black, .4)!]),
              boxShadow: [BoxShadow(color: c.withValues(alpha: .6), blurRadius: 22)],
              border: Border.all(color: Colors.white.withValues(alpha: .7), width: 2),
            ),
            child: Icon(icon, color: Colors.white, size: size * .5),
          ),
        );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: SizedBox(
          width: max(g.iconB != null ? 380 : 330, MediaQuery.sizeOf(context).width - 32),
          child: Row(children: [
            Joystick(size: 160, color: accent, onMove: _move),
            const Spacer(),
            if (g.iconB != null) ...[btn(g.iconB!, false, 70, const Color(0xFFF472B6)), const SizedBox(width: 14)],
            btn(g.iconA, true, 104, accent),
          ]),
        ),
      ),
    );
  }

  Widget _hints() => FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(g.hint, style: TextStyle(color: Colors.white.withValues(alpha: .65), fontWeight: FontWeight.w600)),
      );

  Widget _overlay(Color accent) {
    Widget content;
    switch (_phase) {
      case 'wait':
        final others = _room?.others ?? const <String>[];
        content = Column(mainAxisSize: MainAxisSize.min, children: [
          SizedBox(width: 44, height: 44, child: CircularProgressIndicator(color: accent, strokeWidth: 4)),
          const SizedBox(height: 14),
          Text(_host ? 'Esperando jugadores' : 'Esperando que arranque ${_name(_room?.host ?? '')}',
              style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          for (final o in others) Text('${(_room!.silence(o) < 3) ? '✅' : '⏳'} ${_name(o)}', style: const TextStyle(color: Colors.white, fontSize: 16)),
          const SizedBox(height: 6),
          Text('Cada uno tiene que abrir la partida en el chat.', style: TextStyle(color: Colors.white.withValues(alpha: .7))),
          if (_host && others.any((o) => _room!.silence(o) < 3)) ...[
            const SizedBox(height: 12),
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: accent, foregroundColor: Colors.black),
              onPressed: _hostGo,
              icon: const Icon(Icons.play_arrow_rounded),
              label: const Text('Empezar con los que están'),
            ),
          ],
        ]);
      case 'count':
        return Positioned.fill(
          child: IgnorePointer(
            child: Center(
              child: PopIn(
                k: _count,
                child: Text(_count > 0 ? '$_count' : '¡YA!',
                    style: TextStyle(fontSize: 110, fontWeight: FontWeight.w900, color: Colors.white, shadows: [Shadow(color: accent, blurRadius: 40), Shadow(color: accent, blurRadius: 80)])),
              ),
            ),
          ),
        );
      case 'done':
        final waiting = (_room?.others ?? const <String>[]).where((o) => !_done.contains(o)).map(_name).join(', ');
        content = Column(mainAxisSize: MainAxisSize.min, children: [
          Text('🏁 ${g.score[_me] ?? 0}', style: const TextStyle(color: Colors.white, fontSize: 34, fontWeight: FontWeight.w900)),
          const SizedBox(height: 8),
          Text('Esperando a $waiting…', style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700)),
          const SizedBox(height: 10),
          SizedBox(width: 34, height: 34, child: CircularProgressIndicator(color: accent, strokeWidth: 3)),
        ]);
        return Positioned(left: 0, right: 0, top: 110, child: Center(child: _glass(accent, Padding(padding: const EdgeInsets.all(8), child: content))));
      default:
        final rank = g.ranking();
        final soloRun = g.players.where((p) => !p.startsWith('bot')).length == 1;
        final won = soloRun ? (_newBest || (rank.isNotEmpty && rank.first.$1 == _me && g.players.length > 1)) : (rank.isNotEmpty && rank.first.$1 == _me);
        content = Column(mainAxisSize: MainAxisSize.min, children: [
          Text(won ? '🏆' : '💥', style: const TextStyle(fontSize: 60)),
          Text(
            soloRun && g.players.length == 1 ? (_newBest ? '¡NUEVO RÉCORD!' : 'FIN DEL JUEGO') : (won ? '¡GANASTE!' : 'GANÓ ${_name(rank.isEmpty ? '' : rank.first.$1).toUpperCase()}'),
            style: TextStyle(color: Colors.white, fontSize: 32, fontWeight: FontWeight.w900, shadows: [Shadow(color: accent, blurRadius: 16)]),
          ),
          const SizedBox(height: 12),
          for (var i = 0; i < rank.length; i++)
            Text('${['🥇', '🥈', '🥉'].elementAtOrNull(i) ?? '${i + 1}º'}  ${_name(rank[i].$1)}  ${rank[i].$2}',
                style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: rank[i].$1 == _me ? FontWeight.w900 : FontWeight.w600)),
          if (soloRun && g.players.length == 1) Text('Récord: $_best', style: TextStyle(color: Colors.white.withValues(alpha: .75))),
          const SizedBox(height: 16),
          Row(mainAxisSize: MainAxisSize.min, children: [
            if (_host)
              FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: accent, foregroundColor: Colors.black, padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14)),
                onPressed: _again,
                icon: const Icon(Icons.replay_rounded, size: 26),
                label: Text(widget.solo ? 'Otra vez' : 'Revancha', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
              ),
            const SizedBox(width: 12),
            FilledButton.tonalIcon(
              style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14)),
              onPressed: () => Navigator.pop(context),
              icon: Icon(widget.solo ? Icons.grid_view_rounded : Icons.chat_bubble_rounded),
              label: Text(widget.solo ? 'Salir' : 'Al chat'),
            ),
          ]),
        ]);
    }
    return Positioned.fill(
      child: Container(
        color: Colors.black.withValues(alpha: .4),
        alignment: Alignment.center,
        padding: const EdgeInsets.all(20),
        child: FittedBox(fit: BoxFit.scaleDown, child: _glass(accent, Padding(padding: const EdgeInsets.all(14), child: content))),
      ),
    );
  }

  Widget _glass(Color glow, Widget child, {double pad = 12}) => Container(
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), boxShadow: [BoxShadow(color: glow.withValues(alpha: .22), blurRadius: 16)]),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
            child: Container(
              padding: EdgeInsets.all(pad),
              decoration: BoxDecoration(
                gradient: LinearGradient(colors: [Colors.white.withValues(alpha: .16), Colors.white.withValues(alpha: .05)]),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: glow.withValues(alpha: .55), width: 1.2),
              ),
              child: child,
            ),
          ),
        ),
      );
}

class _GamePainter extends CustomPainter {
  final Arcade g;
  final String me;
  final String Function(String) name;
  _GamePainter(this.g, this.me, this.name);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    g.paint(canvas, size, me, name);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => true;
}
