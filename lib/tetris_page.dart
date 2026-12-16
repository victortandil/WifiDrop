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
import 'state.dart';
import 'live_room.dart';
import 'tetris.dart';

/// Colores neón de cada pieza.
const tetColors = <String, Color>{
  'I': Color(0xFF22D3EE),
  'O': Color(0xFFFDE047),
  'T': Color(0xFFC084FC),
  'S': Color(0xFF4ADE80),
  'Z': Color(0xFFFB7185),
  'J': Color(0xFF60A5FA),
  'L': Color(0xFFFB923C),
  'G': Color(0xFF94A3B8),
};

const _neonA = Color(0xFF22D3EE), _neonB = Color(0xFFE879F9);

/// Tetris de a dos en vivo: cada uno juega su tablero y ve el del otro.
/// Hacer 2, 3 o 4 líneas le manda líneas de basura al otro. Pierde el que llega arriba.
class TetrisPage extends StatefulWidget {
  final String peerId, mid;
  const TetrisPage({super.key, required this.peerId, required this.mid, this.solo = false});

  /// Jugar solo: sin rival, se guarda el mejor puntaje.
  final bool solo;

  /// Pruebas: arranca jugando, sin red, con tableros de ejemplo.
  static bool demo = false;

  @override
  State<TetrisPage> createState() => _TetrisPageState();
}

class _TetrisPageState extends State<TetrisPage> with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  final _audio = GameAudio.instance;
  Tetris t = Tetris();
  late final Ticker _ticker;
  Duration _prevTick = Duration.zero;
  double _fallAcc = 0;

  String _phase = 'wait'; // wait · count · play · end
  int _count = 3;
  Timer? _net, _countT;
  StreamSubscription? _sub;

  // el otro
  LiveRoom? _room;
  final Map<String, _Rival> _rivals = {};
  final Map<String, int> _sentTo = {}; // basura mandada a cada uno (total)
  final List<String> _deaths = []; // orden en que fueron perdiendo
  bool _go = false, _dead = false;
  final _rnd = Random();

  // controles
  int _dasDir = 0;
  double _dasT = 0;
  bool _soft = false;
  final _focus = FocusNode();
  Offset _drag = Offset.zero;

  // efectos
  double _time = 0;
  final _clock = ValueNotifier<double>(0);
  double _flashT = 1, _shakeT = 1, _bumpT = 1;
  List<int> _flashRows = [];
  String _popup = '';
  int _popupN = 0, _confetti = 0;
  int _lastPieces = 0, _lastLevel = 1;
  bool _won = false;

  ChatMessage? get _m => appState.chats[widget.peerId]?.where((x) => x.id == widget.mid).firstOrNull;
  String get _me => appState.me.id;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _ticker = createTicker(_tick)..start();
    final g = _m?.game == null ? null : Game.fromJson(_m!.game!);
    if (!widget.solo && !TetrisPage.demo && g != null) {
      _room = LiveRoom.of(g, widget.mid, _me)..start();
      _sub = _room!.stream.listen(_onLive);
    }
    if (TetrisPage.demo) {
      _phase = 'play';
      t = Tetris(seed: 4);
      const rows = ['GGGGGGG.GG', 'GG.GGGGGGG', 'LLL.ZZ.OO.', 'L....ZZOO.'];
      for (var k = 0; k < rows.length; k++) {
        for (var x = 0; x < 10; x++) {
          if (rows[k][x] != '.') t.cells[(19 - k) * 10 + x] = rows[k][x];
        }
      }
      t.hold = 'I';
      t.score = 12840;
      t.lines = 23;
      _rivals['pc1'] = _Rival()
        ..board = '${'.' * 140}....T.....${'...TTT....'}SS..JJJ..IZSS.OOJ..IZZ.OOOJ.LIGGGGGGG.GG'
        ..score = 9720
        ..lines = 17;
      _rivals['pc2'] = _Rival()
        ..board = '${'.' * 160}..O.......IOO.....LLIJJ.ZZ..LIJ..ZZSSLIJJJGGGG.GGGG'
        ..score = 5410
        ..lines = 9;
    } else if (widget.solo) {
      _loadBest();
      _startCount();
    } else if (g != null && g.over) {
      _phase = 'end';
      _won = g.winner == _me;
    } else if (_room != null) {
      _ping();
      _net = Timer.periodic(const Duration(milliseconds: 900), (_) {
        _ping();
        // el anfitrión arranca cuando están todos
        if (_phase == 'wait' && _room!.isHost && _room!.others.every((o) => _room!.silence(o) < 3)) _hostGo();
      });
    }
    _audio.load().then((_) {
      if (mounted) setState(() {});
    });
    _audio.startMusic();
  }

  @override
  void dispose() {
    if (!widget.solo && (_phase == 'play' || _phase == 'count') && !_dead) {
      // irse en medio de la partida es perder
      _dead = true;
      _send('play');
    }
    _room?.dispose();
    _ticker.dispose();
    _net?.cancel();
    _countT?.cancel();
    _sub?.cancel();
    _focus.dispose();
    _clock.dispose();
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

  // ---------------- red ----------------
  void _ping() => _send(_phase == 'wait' ? 'ready' : (_phase == 'end' ? 'end' : 'play'));

  int _best = 0;
  bool _newBest = false;

  Future<void> _loadBest() async {
    try {
      final p = await SharedPreferences.getInstance();
      _best = p.getInt('tetris_best') ?? 0;
      if (mounted) setState(() {});
    } catch (_) {}
  }

  Future<void> _saveBest() async {
    if (t.score <= _best) return;
    _best = t.score;
    _newBest = true;
    try {
      final p = await SharedPreferences.getInstance();
      await p.setInt('tetris_best', _best);
    } catch (_) {}
  }

  Future<void> _send(String ev) async {
    if (widget.solo || TetrisPage.demo || _room == null) return;
    await _room!.send({
      'ev': ev,
      'b': t.snapshot(),
      'sc': t.score,
      'ln': t.lines,
      'gt': _sentTo,
      'dead': _dead,
      if (_go && _room!.isHost) 'go': true,
    });
  }

  /// El anfitrión da la largada (con los que estén).
  void _hostGo() {
    if (_phase != 'wait') return;
    _go = true;
    _send('play');
    _startCount();
  }

  void _onLive((String, Map<String, dynamic>) e) {
    final (src, d) = e;
    if (!mounted) return;
    final r = _rivals.putIfAbsent(src, () => _Rival());
    r.board = '${d['b'] ?? r.board}';
    r.score = (d['sc'] as num?)?.toInt() ?? r.score;
    r.lines = (d['ln'] as num?)?.toInt() ?? r.lines;
    if (_phase == 'wait' && d['go'] == true && src == _room!.host) _startCount();
    // basura que me mandó
    final gt = d['gt'];
    final got = gt is Map ? ((gt[_me] as num?)?.toInt() ?? 0) : 0;
    if (_phase == 'play' && got > r.recv) {
      final n = got - r.recv;
      t.pendingGarbage += n;
      _shakeT = 0;
      _audio.play('bad', volume: .8);
      HapticFeedback.mediumImpact();
      _showPopup('⚠️ +$n de ${_room!.name(src)}');
    }
    r.recv = max(r.recv, got);
    if (d['dead'] == true && !r.dead) {
      r.dead = true;
      _deaths.add(src);
      if (_phase == 'play' || _phase == 'out') _showPopup('💥 ${_room!.name(src)} quedó afuera');
    }
    _checkEnd();
    setState(() {});
  }

  /// Rivales que siguen jugando (los que no dan señales hace rato cuentan como afuera).
  List<String> get _aliveRivals => [
        for (final e in _rivals.entries)
          if (!e.value.dead && (_room == null || _room!.silence(e.key) < 10)) e.key
      ];

  void _checkEnd() {
    if (_phase != 'play' && _phase != 'out') return;
    final alive = [if (!_dead) _me, ..._aliveRivals];
    if (alive.length > 1) return;
    _finish(lost: alive.isEmpty ? _bestRival() > t.score : alive.first != _me);
  }

  int _bestRival() => _rivals.values.fold(0, (m, r) => max(m, r.score));

  void _startCount() {
    if (_phase != 'wait') return;
    _phase = 'count';
    _count = 3;
    _audio.play('tap');
    _countT = Timer.periodic(const Duration(seconds: 1), (tm) {
      if (!mounted) return tm.cancel();
      setState(() => _count--);
      if (_count > 0) {
        _audio.play('tap');
      } else {
        tm.cancel();
        _audio.play('start');
        setState(() => _phase = 'play');
        _focus.requestFocus();
        _net?.cancel();
        if (!widget.solo) {
          _net = Timer.periodic(const Duration(milliseconds: 250), (_) {
            _ping();
            _checkEnd();
          });
        }
      }
    });
    setState(() {});
  }

  /// Quedé afuera: sigo mirando hasta que quede uno solo.
  void _iLost() {
    if (widget.solo) return _finish(lost: true);
    _dead = true;
    _deaths.add(_me);
    _phase = 'out';
    _audio.play('lose');
    _send('play');
    _checkEnd();
  }

  void _finish({required bool lost, bool notify = true}) {
    if (_phase == 'end') return;
    _phase = 'end';
    _won = !lost;
    if (widget.solo) {
      _net?.cancel();
      _saveBest().then((_) {
        if (!mounted) return;
        _audio.play(_newBest ? 'win' : 'lose');
        if (_newBest) setState(() => _confetti++);
      });
      return;
    }
    // seguimos avisando un rato para que todos se enteren
    Future.delayed(const Duration(seconds: 3), () => _net?.cancel());
    final ranking = _ranking();
    _room?.record(ranking.first.$1, {for (final (id, sc) in ranking) id: sc});
    if (notify && mounted) {
      _audio.play(lost ? 'lose' : 'win');
      if (!lost) {
        _confetti++;
        HapticFeedback.heavyImpact();
      }
    }
  }

  /// Posiciones: el último que quedó en pie primero, después por orden inverso de caída.
  List<(String, int)> _ranking() {
    final ids = [_me, ..._rivals.keys];
    int score(String id) => id == _me ? t.score : (_rivals[id]?.score ?? 0);
    final alive = ids.where((i) => !_deaths.contains(i)).toList()..sort((a, b) => score(b).compareTo(score(a)));
    return [for (final i in [...alive, ..._deaths.reversed]) (i, score(i))];
  }

  // ---------------- juego ----------------
  void _tick(Duration now) {
    final dt = ((now - _prevTick).inMicroseconds / 1e6).clamp(0.0, .1);
    _prevTick = now;
    _time += dt;
    _clock.value = _time;
    var dirty = false;
    for (final fx in [_flashT, _shakeT, _bumpT]) {
      if (fx < 1) dirty = true;
    }
    _flashT = min(1, _flashT + dt / .35);
    _shakeT = min(1, _shakeT + dt / .4);
    _bumpT = min(1, _bumpT + dt / .15);
    if (_phase == 'play') {
      // mover sostenido (izquierda / derecha)
      if (_dasDir != 0) {
        _dasT += dt;
        while (_dasT > .17) {
          _dasT -= .05;
          if (t.move(_dasDir)) _audio.play('tap', volume: .15);
          dirty = true;
        }
      }
      final interval = (_soft ? min(40, t.gravityMs) : t.gravityMs) / 1000;
      _fallAcc += dt;
      while (_fallAcc >= interval && _phase == 'play') {
        _fallAcc -= interval;
        t.step(soft: _soft);
        dirty = true;
        _afterAction();
      }

    }
    if (dirty && mounted) setState(() {});
  }

  /// Después de cualquier jugada: efectos, sonidos, avisos al otro.
  void _afterAction({bool hard = false}) {
    if (t.pieces != _lastPieces) {
      _lastPieces = t.pieces;
      final n = t.lastCleared.length;
      if (n > 0) {
        _flashRows = List.of(t.lastCleared);
        _flashT = 0;
        _audio.play(n == 4 ? 'crown' : 'good');
        HapticFeedback.lightImpact();
        _showPopup(switch (n) {
          4 => '✨ ¡TETRIS!',
          3 => '¡Triple!',
          2 => '¡Doble!',
          _ => t.combo >= 1 ? 'Combo ×${t.combo + 1}' : '',
        });
        if (t.lastSent > 0 && _room != null) {
          // la basura va a un rival al azar de los que siguen
          final alive = _aliveRivals;
          if (alive.isNotEmpty) {
            final to = alive[_rnd.nextInt(alive.length)];
            _sentTo[to] = (_sentTo[to] ?? 0) + t.lastSent;
            _showPopup('🎯 ${t.lastSent} para ${_room!.name(to)}');
          }
          _send('play');
        }
      } else if (!hard) {
        _audio.play('place', volume: .45);
      }
      if (t.level != _lastLevel) {
        _lastLevel = t.level;
        _showPopup('⚡ NIVEL ${t.level}');
      }
    }
    if (t.over && _phase == 'play') _iLost();
  }

  void _showPopup(String s) {
    if (s.isEmpty) return;
    _popup = s;
    _popupN++;
  }

  void _act(void Function() f, {String sound = 'tap', double vol = .25}) {
    if (_phase != 'play') return;
    f();
    if (sound.isNotEmpty) _audio.play(sound, volume: vol);
    _afterAction();
    setState(() {});
  }

  void _left() => _act(() => t.move(-1));
  void _right() => _act(() => t.move(1));
  void _rot([int d = 1]) => _act(() => t.rotate(d));
  void _hold() => _act(() => t.holdPiece(), vol: .35);
  void _hard() {
    if (_phase != 'play') return;
    t.hardDrop();
    _bumpT = 0;
    _audio.play('drop', volume: .7);
    HapticFeedback.mediumImpact();
    _afterAction(hard: true);
    _fallAcc = 0;
    setState(() {});
  }

  /// Tamaño de cada cuadradito según el lugar disponible.
  double cellOf(BoxConstraints box, bool portrait, double controlsH, double sideW) {
    final c = portrait
        ? min((box.maxWidth - 24) / Tetris.w, (box.maxHeight - controlsH - 112 - 40) / Tetris.h)
        : min((box.maxWidth - sideW * 2 - 50) / Tetris.w, (box.maxHeight - controlsH - 30) / Tetris.h);
    return max(8, c.floorToDouble());
  }

  void _pan(Offset delta, double cell) {
    _drag += delta;
    while (_drag.dx > cell) {
      _drag -= Offset(cell, 0);
      _right();
    }
    while (_drag.dx < -cell) {
      _drag += Offset(cell, 0);
      _left();
    }
    while (_drag.dy > cell) {
      _drag -= Offset(0, cell);
      _act(() => t.step(soft: true), sound: '');
    }
  }

  void _startDas(int dir) {
    _dasDir = dir;
    _dasT = 0;
    dir < 0 ? _left() : _right();
  }

  KeyEventResult _key(FocusNode n, KeyEvent e) {
    final k = e.logicalKey;
    if (e is KeyUpEvent) {
      if ((k == LogicalKeyboardKey.arrowLeft && _dasDir < 0) || (k == LogicalKeyboardKey.arrowRight && _dasDir > 0)) _dasDir = 0;
      if (k == LogicalKeyboardKey.arrowDown) _soft = false;
      return KeyEventResult.handled;
    }
    if (e is KeyRepeatEvent) return KeyEventResult.handled; // la repetición la hacemos nosotros
    if (k == LogicalKeyboardKey.arrowLeft) {
      _startDas(-1);
    } else if (k == LogicalKeyboardKey.arrowRight) {
      _startDas(1);
    } else if (k == LogicalKeyboardKey.arrowDown) {
      _soft = true;
    } else if (k == LogicalKeyboardKey.arrowUp || k == LogicalKeyboardKey.keyX) {
      _rot(1);
    } else if (k == LogicalKeyboardKey.keyZ || k == LogicalKeyboardKey.controlLeft) {
      _rot(-1);
    } else if (k == LogicalKeyboardKey.space) {
      _hard();
    } else if (k == LogicalKeyboardKey.keyC || k == LogicalKeyboardKey.shiftLeft) {
      _hold();
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  Future<void> _rematch() async {
    if (widget.solo) {
      setState(() {
        t = Tetris();
        _lastPieces = 0;
        _lastLevel = 1;
        _newBest = false;
        _phase = 'wait';
      });
      _startCount();
      return;
    }
    if (_room == null) return;
    final res = await createRoom('tet', _room!.others, rematchOf: widget.mid);
    if (res != null && mounted) openGame(context, res.$2, res.$1, replace: true);
  }

  // ---------------- pantalla ----------------
  @override
  Widget build(BuildContext context) {
    final rivalName = _room == null ? appState.chatName(widget.peerId) : _room!.others.map(_room!.name).join(', ');
    final touch = !(Platform.isWindows || Platform.isLinux || Platform.isMacOS) || TetrisPage.demo;
    final danger = _phase == 'play' && t.stackHeight >= 15;
    return Scaffold(
      backgroundColor: const Color(0xFF050816),
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        foregroundColor: Colors.white,
        elevation: 0,
        title: ShaderMask(
          shaderCallback: (r) => const LinearGradient(colors: [_neonA, _neonB]).createShader(r),
          child: const Text('TETRIS', style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: 6, color: Colors.white)),
        ),
        actions: [
          IconButton(
            tooltip: _audio.music ? 'Apagar música' : 'Prender música',
            iconSize: 28,
            onPressed: () async {
              await _audio.setMusic(!_audio.music);
              if (mounted) setState(() {});
            },
            icon: Icon(_audio.music ? Icons.music_note_rounded : Icons.music_off_rounded),
          ),
          IconButton(
            tooltip: _audio.sounds ? 'Apagar sonidos' : 'Prender sonidos',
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
        child: Stack(children: [
          Positioned.fill(child: RepaintBoundary(child: CustomPaint(painter: _SynthBackground(_clock)))),
          SafeArea(
            child: LayoutBuilder(builder: (context, box) {
              final controlsH = touch ? 170.0 : 34.0;
              final sideW = min(110.0, box.maxWidth * .24);
              final shake = _shakeT < 1 ? sin(_shakeT * 40) * 7 * (1 - _shakeT) : 0.0;
              final bump = _bumpT < 1 ? sin(_bumpT * pi) * 5 : 0.0;
              final portrait = box.maxWidth < box.maxHeight * .8;
              final board = Transform.translate(
                offset: Offset(shake, bump),
                child: GestureDetector(
                  onTap: touch ? () => _rot(1) : null,
                  onPanStart: touch ? (_) => _drag = Offset.zero : null,
                  onPanUpdate: touch ? (d) => _pan(d.delta, cellOf(box, portrait, controlsH, sideW)) : null,
                  onPanEnd: touch
                      ? (d) {
                          if (d.velocity.pixelsPerSecond.dy > 1400 && d.velocity.pixelsPerSecond.dx.abs() < 600) _hard();
                        }
                      : null,
                  child: _boardPanel(cellOf(box, portrait, controlsH, sideW), danger),
                ),
              );
              if (portrait) {
                return Column(children: [
                  SizedBox(
                    height: 112,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        _glass(title: 'GUARDADA', child: _piecePreview(t.hold, 64), onTap: touch ? _hold : null),
                        const SizedBox(width: 8),
                        _glass(
                          title: 'PUNTOS',
                          glow: t.pendingGarbage > 0 ? const Color(0xFFEF4444) : _neonA,
                          child: SizedBox(
                            width: 84,
                            child: Column(children: [
                              _neonNumber('${t.score}', 20),
                              _stat('Nivel', '${t.level}'),
                              if (t.pendingGarbage > 0) _stat('Te llega', '+${t.pendingGarbage}') else _stat('Líneas', '${t.lines}'),
                            ]),
                          ),
                        ),
                        const SizedBox(width: 8),
                        _glass(title: 'PRÓXIMA', child: _piecePreview(t.next[0], 64)),
                        const SizedBox(width: 8),
                        if (widget.solo)
                          _glass(title: 'RÉCORD', glow: _neonB, child: SizedBox(width: 74, child: _neonNumber('${max(_best, t.score)}', 18)))
                        else
                          for (final id in _rivalIds())
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: _glass(
                                title: _shortName(id),
                                glow: _rivals[id]!.dead ? Colors.white24 : _neonB,
                                child: Row(children: [
                                  SizedBox(width: 34, height: 68, child: Opacity(opacity: _rivals[id]!.dead ? .35 : 1, child: CustomPaint(painter: _BoardPainter(_rivals[id]!.board, mini: true)))),
                                  const SizedBox(width: 6),
                                  Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                    _neonNumber('${_rivals[id]!.score}', 14),
                                    Text(_rivals[id]!.dead ? 'afuera' : '${_rivals[id]!.lines} lín.', style: TextStyle(color: Colors.white.withValues(alpha: .7), fontSize: 11)),
                                  ]),
                                ]),
                              ),
                            ),
                      ]),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Expanded(child: Center(child: board)),
                  const SizedBox(height: 8),
                  SizedBox(height: controlsH, child: touch ? _touchControls() : _keyHints()),
                ]);
              }
              return Column(children: [
                Expanded(
                  child: Row(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                    // izquierda: guardada y puntos
                    SizedBox(
                      width: sideW,
                      child: Column(children: [
                        _glass(title: 'GUARDADA', child: _piecePreview(t.hold, sideW - 26), onTap: touch ? _hold : null),
                        const SizedBox(height: 10),
                        _glass(
                          title: 'PUNTOS',
                          child: Column(children: [
                            _neonNumber('${t.score}', 20),
                            const SizedBox(height: 6),
                            _stat('Líneas', '${t.lines}'),
                            _stat('Nivel', '${t.level}'),
                          ]),
                        ),
                        if (t.pendingGarbage > 0) ...[
                          const SizedBox(height: 10),
                          Beat(
                            scale: 1.08,
                            child: _glass(
                              title: 'TE LLEGA',
                              glow: const Color(0xFFEF4444),
                              child: Text('+${t.pendingGarbage}',
                                  style: const TextStyle(color: Color(0xFFFCA5A5), fontSize: 22, fontWeight: FontWeight.w900)),
                            ),
                          ),
                        ],
                      ]),
                    ),
                    const SizedBox(width: 12),
                    // tablero
                    board,
                    const SizedBox(width: 12),
                    // derecha: próximas y el otro
                    SizedBox(
                      width: sideW,
                      child: Column(children: [
                        _glass(
                          title: 'PRÓXIMAS',
                          child: Column(children: [
                            for (var k = 0; k < 3; k++)
                              Padding(
                                padding: const EdgeInsets.symmetric(vertical: 3),
                                child: Opacity(opacity: k == 0 ? 1 : .6, child: _piecePreview(t.next[k], (sideW - 26) * (k == 0 ? 1 : .7))),
                              ),
                          ]),
                        ),
                        const SizedBox(height: 10),
                        if (widget.solo)
                          _glass(title: 'RÉCORD', glow: _neonB, child: _neonNumber('${max(_best, t.score)}', 18))
                        else
                          Wrap(spacing: 6, runSpacing: 6, children: [
                            for (final id in _rivalIds())
                              SizedBox(
                                width: _rivals.length > 1 ? (sideW - 6) / 2 : sideW,
                                child: _glass(
                                  title: _shortName(id),
                                  glow: _rivals[id]!.dead ? Colors.white24 : _neonB,
                                  pad: 6,
                                  child: Column(children: [
                                    AspectRatio(
                                      aspectRatio: Tetris.w / Tetris.h,
                                      child: Opacity(opacity: _rivals[id]!.dead ? .35 : 1, child: CustomPaint(painter: _BoardPainter(_rivals[id]!.board, mini: true))),
                                    ),
                                    const SizedBox(height: 4),
                                    _neonNumber('${_rivals[id]!.score}', 13),
                                  ]),
                                ),
                              ),
                          ]),
                      ]),
                    ),
                  ]),
                ),
                SizedBox(height: controlsH, child: touch ? _touchControls() : _keyHints()),
              ]);
            }),
          ),
          // aviso grande (TETRIS, nivel, basura)
          if (_popup.isNotEmpty)
            IgnorePointer(
              child: Center(
                child: TweenAnimationBuilder<double>(
                  key: ValueKey(_popupN),
                  tween: Tween(begin: 0, end: 1),
                  duration: const Duration(milliseconds: 1100),
                  builder: (context, p, child) => Opacity(
                    opacity: p < .15 ? p / .15 : (p > .7 ? (1 - p) / .3 : 1),
                    child: Transform.translate(
                      offset: Offset(0, -60 * p),
                      child: Transform.scale(scale: .7 + .5 * Curves.elasticOut.transform(min(1, p * 2)), child: child),
                    ),
                  ),
                  child: _neonText(_popup, 40),
                ),
              ),
            ),
          if (_phase != 'play' && _phase != 'out') _overlay(rivalName),
          if (_phase == 'out')
            Positioned(
              top: 100,
              left: 0,
              right: 0,
              child: Center(
                child: _glass(
                  glow: const Color(0xFFEF4444),
                  child: Text('💥 Quedaste afuera · mirando a los que siguen', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
                ),
              ),
            ),
          Positioned.fill(child: Confetti(shot: _confetti)),
        ]),
      ),
    );
  }

  Widget _boardPanel(double cell, bool danger) {
    final glow = danger ? Color.lerp(const Color(0xFFEF4444), _neonB, (sin(_time * 8) + 1) / 2)! : _neonA;
    final ghost = t.over ? <(int, int)>[] : t.cellsOf(t.piece, t.rot, t.px, t.ghostY);
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(color: glow.withValues(alpha: .45), blurRadius: 28, spreadRadius: 1),
          BoxShadow(color: _neonB.withValues(alpha: .25), blurRadius: 50, offset: const Offset(0, 16)),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
          child: Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              // vidrio ahumado: deja ver el fondo borroso pero las fichas resaltan
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  const Color(0xFF1B2150).withValues(alpha: .62),
                  const Color(0xFF0A0C24).withValues(alpha: .72),
                  const Color(0xFF2A0F45).withValues(alpha: .62),
                ],
              ),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: glow.withValues(alpha: .75), width: 1.6),
            ),
            child: SizedBox(
              width: cell * Tetris.w,
              height: cell * Tetris.h,
              child: CustomPaint(
                painter: _BoardPainter(
                  t.snapshot(),
                  ghost: ghost,
                  ghostColor: tetColors[t.piece]!,
                  flashRows: _flashT < 1 ? _flashRows : const [],
                  flash: _flashT,
                ),
              ),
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
        const SizedBox(width: 44, height: 44, child: CircularProgressIndicator(color: _neonA, strokeWidth: 4)),
        const SizedBox(height: 18),
        Text(_room?.isHost == false ? 'Esperando la largada' : 'Esperando jugadores',
            textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        for (final o in _room?.others ?? const <String>[])
          Text('${_room!.silence(o) < 3 ? '✅' : '⏳'} ${_room!.name(o)}', style: const TextStyle(color: Colors.white, fontSize: 16)),
        const SizedBox(height: 6),
        Text('Cada uno tiene que abrir la partida en el chat.\nArranca sola cuando están todos.',
            textAlign: TextAlign.center, style: TextStyle(color: Colors.white.withValues(alpha: .7))),
        if (_room?.isHost == true && _room!.others.any((o) => _room!.silence(o) < 3)) ...[
          const SizedBox(height: 12),
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: _neonA, foregroundColor: const Color(0xFF041014)),
            onPressed: _hostGo,
            icon: const Icon(Icons.play_arrow_rounded),
            label: const Text('Empezar con los que están'),
          ),
        ],
      ]);
    } else if (_phase == 'count') {
      content = PopIn(k: _count, child: _neonText(_count > 0 ? '$_count' : '¡YA!', 96));
    } else {
      if (widget.solo) {
        content = Column(mainAxisSize: MainAxisSize.min, children: [
          Text(_newBest ? '🏆' : '💥', style: const TextStyle(fontSize: 64)),
          _neonText(_newBest ? '¡NUEVO RÉCORD!' : 'FIN DEL JUEGO', 34),
          const SizedBox(height: 12),
          Row(mainAxisSize: MainAxisSize.min, children: [
            _resultCol('Puntos', '${t.score}'),
            const SizedBox(width: 28),
            _resultCol('Récord', '$_best'),
            const SizedBox(width: 28),
            _resultCol('Líneas', '${t.lines}'),
          ]),
          const SizedBox(height: 18),
          Row(mainAxisSize: MainAxisSize.min, children: [
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: _neonA, foregroundColor: const Color(0xFF041014), padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14)),
              onPressed: _rematch,
              icon: const Icon(Icons.replay_rounded, size: 26),
              label: const Text('Otra vez', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
            ),
            const SizedBox(width: 12),
            FilledButton.tonalIcon(
              style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14)),
              onPressed: () => Navigator.pop(context),
              icon: const Icon(Icons.grid_view_rounded),
              label: const Text('Salir'),
            ),
          ]),
        ]);
      } else {
      content = Column(mainAxisSize: MainAxisSize.min, children: [
        Text(_won ? '🏆' : '💥', style: const TextStyle(fontSize: 64)),
        _neonText(_won ? '¡GANASTE!' : 'PERDISTE', 40),
        const SizedBox(height: 6),
        for (final (i, (id, sc)) in _ranking().indexed)
          Text('${['🥇', '🥈', '🥉', '4º', '5º'][min(i, 4)]}  ${id == _me ? 'Vos' : (_room?.name(id) ?? '')}  $sc',
              style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: id == _me ? FontWeight.w900 : FontWeight.w600)),
        const SizedBox(height: 18),
        Row(mainAxisSize: MainAxisSize.min, children: [
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: _neonA,
              foregroundColor: const Color(0xFF041014),
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
            ),
            onPressed: _rematch,
            icon: const Icon(Icons.replay_rounded, size: 26),
            label: const Text('Revancha', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
          ),
          const SizedBox(width: 12),
          FilledButton.tonalIcon(
            style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14)),
            onPressed: () => Navigator.pop(context),
            icon: const Icon(Icons.chat_bubble_rounded),
            label: const Text('Al chat'),
          ),
        ]),
      ]);
      }
    }
    return Positioned.fill(
      child: Container(
        color: Colors.black.withValues(alpha: .35),
        alignment: Alignment.center,
        padding: const EdgeInsets.all(20),
        child: _phase == 'count' ? content : FittedBox(fit: BoxFit.scaleDown, child: _glass(child: Padding(padding: const EdgeInsets.all(14), child: content))),
      ),
    );
  }

  Widget _resultCol(String name, String pts) => Column(children: [
        Text(name, style: TextStyle(color: Colors.white.withValues(alpha: .75), fontWeight: FontWeight.w700)),
        _neonNumber(pts, 26),
      ]);

  /// Celular: pad a la izquierda (mover y bajar) y botones grandes a la derecha (girar, tirar, guardar).
  Widget _touchControls() {
    Widget b(IconData icon, VoidCallback tap, {Color? color, double size = 34, double pad = 12}) => GestureDetector(
          onTapDown: (_) => tap(),
          child: _glass(pad: pad, glow: color ?? _neonA, child: Icon(icon, color: Colors.white, size: size)),
        );
    return LayoutBuilder(
      builder: (context, box) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: FittedBox(
      fit: BoxFit.scaleDown,
      child: SizedBox(
      width: max(346, box.maxWidth - 28),
      child: Row(children: [
        // flechas (no palanca): con la palanca, al mover de costado se iba para abajo sin querer
        () {
          Widget arrow(IconData icon, VoidCallback down, VoidCallback up) => Listener(
                onPointerDown: (_) {
                  HapticFeedback.selectionClick();
                  down();
                },
                onPointerUp: (_) => up(),
                onPointerCancel: (_) => up(),
                child: _glass(pad: 0, glow: _neonA, child: SizedBox(width: 74, height: 62, child: Icon(icon, color: Colors.white, size: 40))),
              );
          return Column(mainAxisSize: MainAxisSize.min, children: [
            Row(mainAxisSize: MainAxisSize.min, children: [
              arrow(Icons.arrow_back_rounded, () => _startDas(-1), () {
                if (_dasDir < 0) _dasDir = 0;
              }),
              const SizedBox(width: 14),
              arrow(Icons.arrow_forward_rounded, () => _startDas(1), () {
                if (_dasDir > 0) _dasDir = 0;
              }),
            ]),
            const SizedBox(height: 10),
            // bajar despacio: mientras se mantiene apretada
            arrow(Icons.arrow_downward_rounded, () => _soft = true, () => _soft = false),
          ]);
        }(),
        const Spacer(),
        Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          b(Icons.swap_vert_rounded, _hold, color: _neonB, size: 26, pad: 10),
          const SizedBox(height: 10),
          b(Icons.vertical_align_bottom_rounded, _hard, color: const Color(0xFFF472B6), size: 30, pad: 10),
        ]),
        const SizedBox(width: 12),
        // girar: botón grande y redondo
        GestureDetector(
          onTapDown: (_) => _rot(1),
          child: Container(
            width: 104,
            height: 104,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: const RadialGradient(center: Alignment(-.3, -.4), colors: [Color(0xFFF5D0FE), _neonB, Color(0xFF86198F)]),
              boxShadow: [BoxShadow(color: _neonB.withValues(alpha: .6), blurRadius: 24)],
              border: Border.all(color: Colors.white.withValues(alpha: .7), width: 2),
            ),
            child: const Icon(Icons.rotate_right_rounded, color: Colors.white, size: 54),
          ),
        ),
      ]),
      ),
      ),
      ),
    );
  }

  List<String> _rivalIds() => _rivals.keys.take(3).toList();
  String _shortName(String id) => (_room?.name(id) ?? (id == 'pc1' ? 'Victor' : 'Ana')).toUpperCase().split(' ').first;

  Widget _keyHints() => FittedBox(
        fit: BoxFit.scaleDown,
        child: Text('← →  mover    ↑ / X  girar    Z  girar al revés    ↓  bajar    Espacio  tirar    C  guardar',
            style: TextStyle(color: Colors.white.withValues(alpha: .6), fontWeight: FontWeight.w600, letterSpacing: .5)),
      );

  Widget _glass({String? title, required Widget child, Color glow = _neonA, double pad = 10, VoidCallback? onTap}) {
    final box = ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
        child: Container(
          padding: EdgeInsets.all(pad),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Colors.white.withValues(alpha: .16), Colors.white.withValues(alpha: .04)],
            ),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: glow.withValues(alpha: .55), width: 1.2),
          ),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (title != null) ...[
              Text(title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: glow, fontSize: 11, fontWeight: FontWeight.w900, letterSpacing: 2, shadows: [Shadow(color: glow, blurRadius: 8)])),
              const SizedBox(height: 6),
            ],
            child,
          ]),
        ),
      ),
    );
    final decorated = Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        boxShadow: [BoxShadow(color: glow.withValues(alpha: .22), blurRadius: 18)],
      ),
      child: box,
    );
    return onTap == null ? decorated : GestureDetector(onTap: onTap, child: decorated);
  }

  Widget _piecePreview(String? k, double width) => SizedBox(
        width: width,
        height: width * .5,
        child: k == null ? null : CustomPaint(painter: _PiecePainter(k)),
      );

  Widget _stat(String label, String v) => Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        Text(label, style: TextStyle(color: Colors.white.withValues(alpha: .6), fontSize: 12)),
        Text(v, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 13)),
      ]);

  Widget _neonNumber(String s, double size) => FittedBox(fit: BoxFit.scaleDown, child: _neonText(s, size));

  Widget _neonText(String s, double size) => Stack(children: [
        Text(s,
            style: TextStyle(
              fontSize: size,
              fontWeight: FontWeight.w900,
              letterSpacing: 2,
              foreground: Paint()
                ..color = _neonA
                ..maskFilter = MaskFilter.blur(BlurStyle.normal, size / 6),
            )),
        ShaderMask(
          shaderCallback: (r) => const LinearGradient(colors: [Colors.white, Color(0xFFA5F3FC), _neonB]).createShader(r),
          child: Text(s, style: TextStyle(fontSize: size, fontWeight: FontWeight.w900, letterSpacing: 2, color: Colors.white)),
        ),
      ]);
}

/// Dibuja un bloque de vidrio neón.
void paintBlock(Canvas canvas, Rect r, Color c, {bool glow = true, double alpha = 1}) {
  final rr = RRect.fromRectAndRadius(r.deflate(r.width * .06), Radius.circular(r.width * .2));
  if (glow) {
    canvas.drawRRect(
        rr,
        Paint()
          ..color = c.withValues(alpha: .55 * alpha)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, r.width * .28));
  }
  canvas.drawRRect(
      rr,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.lerp(c, Colors.white, .55)!.withValues(alpha: .95 * alpha),
            c.withValues(alpha: .80 * alpha),
            Color.lerp(c, Colors.black, .35)!.withValues(alpha: .85 * alpha),
          ],
          stops: const [0, .45, 1],
        ).createShader(rr.outerRect));
  // brillo de vidrio arriba
  final shine = RRect.fromRectAndRadius(
      Rect.fromLTWH(rr.left + r.width * .12, rr.top + r.height * .1, rr.width * .76, rr.height * .28), Radius.circular(r.width * .12));
  canvas.drawRRect(shine, Paint()..color = Colors.white.withValues(alpha: .32 * alpha));
  canvas.drawRRect(
      rr,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = max(1, r.width * .05)
        ..color = Color.lerp(c, Colors.white, .6)!.withValues(alpha: .9 * alpha));
}

class _BoardPainter extends CustomPainter {
  final String board;
  final List<(int, int)> ghost;
  final Color ghostColor;
  final List<int> flashRows;
  final double flash;
  final bool mini;
  _BoardPainter(this.board, {this.ghost = const [], this.ghostColor = Colors.white, this.flashRows = const [], this.flash = 1, this.mini = false});

  @override
  void paint(Canvas canvas, Size size) {
    final cw = size.width / Tetris.w, ch = size.height / Tetris.h;
    // cuadrícula tenue
    final grid = Paint()
      ..color = Colors.white.withValues(alpha: mini ? .05 : .06)
      ..strokeWidth = 1;
    for (var x = 1; x < Tetris.w; x++) {
      canvas.drawLine(Offset(x * cw, 0), Offset(x * cw, size.height), grid);
    }
    for (var y = 1; y < Tetris.h; y++) {
      canvas.drawLine(Offset(0, y * ch), Offset(size.width, y * ch), grid);
    }
    if (mini) {
      canvas.drawRRect(RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(6)), Paint()..color = Colors.black.withValues(alpha: .25));
    }
    // sombra de dónde cae
    for (final (x, y) in ghost) {
      if (y < 0) continue;
      final r = Rect.fromLTWH(x * cw, y * ch, cw, ch).deflate(cw * .1);
      canvas.drawRRect(
          RRect.fromRectAndRadius(r, Radius.circular(cw * .2)),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5
            ..color = ghostColor.withValues(alpha: .55));
      canvas.drawRRect(RRect.fromRectAndRadius(r, Radius.circular(cw * .2)), Paint()..color = ghostColor.withValues(alpha: .08));
    }
    if (board.length == Tetris.w * Tetris.h) {
      for (var i = 0; i < board.length; i++) {
        final k = board[i];
        if (k == '.') continue;
        final c = tetColors[k] ?? Colors.white;
        paintBlock(canvas, Rect.fromLTWH((i % Tetris.w) * cw, (i ~/ Tetris.w) * ch, cw, ch), c, glow: !mini);
      }
    }
    // destello de las líneas borradas
    if (flash < 1) {
      for (final y in flashRows) {
        final grow = Curves.easeOut.transform(flash);
        final r = Rect.fromCenter(
          center: Offset(size.width / 2, (y + .5) * ch),
          width: size.width * (.3 + .9 * grow),
          height: ch * (1 + .6 * (1 - flash)),
        );
        canvas.drawRect(
            r,
            Paint()
              ..color = Colors.white.withValues(alpha: .9 * (1 - flash))
              ..maskFilter = MaskFilter.blur(BlurStyle.normal, ch * .6));
        canvas.drawRect(r.deflate(ch * .3), Paint()..color = _neonA.withValues(alpha: .8 * (1 - flash)));
      }
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => true;
}

class _PiecePainter extends CustomPainter {
  final String k;
  _PiecePainter(this.k);

  @override
  void paint(Canvas canvas, Size size) {
    final cells = Tetris.shapeOf(k);
    final xs = cells.map((c) => c.$1), ys = cells.map((c) => c.$2);
    final minX = xs.reduce(min), maxX = xs.reduce(max), minY = ys.reduce(min), maxY = ys.reduce(max);
    final cols = maxX - minX + 1, rows = maxY - minY + 1;
    final s = min(size.width / 4, size.height / 2);
    final ox = (size.width - cols * s) / 2, oy = (size.height - rows * s) / 2;
    for (final (x, y) in cells) {
      paintBlock(canvas, Rect.fromLTWH(ox + (x - minX) * s, oy + (y - minY) * s, s, s), tetColors[k]!);
    }
  }

  @override
  bool shouldRepaint(_PiecePainter old) => old.k != k;
}

/// Fondo futurista: degradé, sol neón y piso de grilla que avanza.
class _SynthBackground extends CustomPainter {
  final ValueNotifier<double> clock;
  _SynthBackground(this.clock) : super(repaint: clock);

  @override
  void paint(Canvas canvas, Size size) {
    final t = clock.value;
    final rect = Offset.zero & size;
    canvas.drawRect(
        rect,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF050816), Color(0xFF1E1250), Color(0xFF3B0D4F)],
            stops: [0, .55, 1],
          ).createShader(rect));
    final horizon = size.height * .62;
    // sol
    final sun = Offset(size.width / 2, horizon - size.height * .02);
    final sr = size.shortestSide * .32;
    canvas.drawCircle(
        sun,
        sr * 1.6,
        Paint()
          ..shader = RadialGradient(colors: [const Color(0xFFE879F9).withValues(alpha: .35), Colors.transparent])
              .createShader(Rect.fromCircle(center: sun, radius: sr * 1.6)));
    canvas.save();
    canvas.clipRect(Rect.fromLTRB(0, 0, size.width, horizon));
    canvas.drawCircle(
        sun,
        sr,
        Paint()
          ..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFFDE047), Color(0xFFF472B6), Color(0xFF7C3AED)])
              .createShader(Rect.fromCircle(center: sun, radius: sr)));
    // rayas del sol
    for (var k = 0; k < 6; k++) {
      final y = sun.dy - sr * .1 + k * sr * .16;
      canvas.drawRect(Rect.fromLTWH(sun.dx - sr, y, sr * 2, 2.0 + k * 1.6), Paint()..color = const Color(0xFF1E1250));
    }
    canvas.restore();
    // piso de grilla
    final line = Paint()
      ..color = const Color(0xFF22D3EE).withValues(alpha: .45)
      ..strokeWidth = 1.4;
    final glow = Paint()
      ..color = const Color(0xFF22D3EE).withValues(alpha: .25)
      ..strokeWidth = 4
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3);
    canvas.drawLine(Offset(0, horizon), Offset(size.width, horizon), glow);
    final depth = size.height - horizon;
    for (var k = 0; k < 14; k++) {
      final z = ((k + (t * .8) % 1) / 14);
      final y = horizon + depth * z * z;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), line..color = const Color(0xFF22D3EE).withValues(alpha: .15 + .4 * z));
    }
    for (var k = -10; k <= 10; k++) {
      final x0 = size.width / 2 + k * size.width * .06;
      final x1 = size.width / 2 + k * size.width * .45;
      canvas.drawLine(Offset(x0, horizon), Offset(x1, size.height), line..color = const Color(0xFF22D3EE).withValues(alpha: .3));
    }
    // estrellas
    final r = Random(3);
    for (var k = 0; k < 60; k++) {
      final p = Offset(r.nextDouble() * size.width, r.nextDouble() * horizon * .9);
      final tw = (sin(t * 2 + k) + 1) / 2;
      canvas.drawCircle(p, .6 + r.nextDouble() * 1.2, Paint()..color = Colors.white.withValues(alpha: .2 + .5 * tw));
    }
  }

  @override
  bool shouldRepaint(_SynthBackground old) => false;
}

class _Rival {
  String board = '';
  int score = 0, lines = 0, recv = 0;
  bool dead = false;
}
