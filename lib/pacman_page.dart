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
import 'joystick.dart';
import 'live_room.dart';
import 'main.dart';
import 'pacman.dart';

const _cyan = Color(0xFF22D3EE), _pink = Color(0xFFF472B6), _yellow = Color(0xFFFDE047);
const ghostColors = {
  'rojo': Color(0xFFFF3B5C),
  'rosa': Color(0xFFFF8BD8),
  'celeste': Color(0xFF22E5FF),
  'naranja': Color(0xFFFFB347),
};

/// Color de cada jugador (1º amarillo, después verde, violeta y blanco).
const pacColors = [_yellow, Color(0xFFA3E635), Color(0xFFC084FC), Color(0xFFF8FAFC)];

/// Mordisco solo (con récord) o de 2 a 4 en el mismo laberinto.
/// El anfitrión hace andar el juego y manda cómo está; los demás mandan sus movimientos.
class PacmanPage extends StatefulWidget {
  final String peerId, mid;
  final bool solo;
  const PacmanPage({super.key, required this.peerId, required this.mid, this.solo = false});

  /// Pruebas: arranca jugando, sin red ('' no, '1' solo, '3' tres jugadores).
  static String demo = '';

  @override
  State<PacmanPage> createState() => _PacmanPageState();
}

class _PacmanPageState extends State<PacmanPage> with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  final _audio = GameAudio.instance;
  Pacman? _eng; // solo o anfitrión
  LiveRoom? _room;
  late final Ticker _ticker;
  Duration _prev = Duration.zero;
  final _focus = FocusNode();
  final _rnd = Random();

  String _phase = 'wait'; // wait · play · end
  Timer? _net;
  double _time = 0, _lastPellet = 0, _sendAcc = 0;
  Offset _drag = Offset.zero;

  // lo que manda el anfitrión (invitado)
  Map<String, dynamic>? _snap;
  int _snapN = -1;
  final Map<String, Offset> _shown = {}; // posiciones suavizadas
  final List<List<dynamic>> _pendingEv = [], _pendingPop = [];

  final List<(double, double, int, double)> _popups = [];
  String _banner = '';
  int _bannerN = 0, _confetti = 0, _best = 0;
  bool _newBest = false, _recorded = false;

  String get _me => appState.me.id;
  bool get _host => _room == null || _room!.isHost;
  Game? get _game {
    final m = appState.chats[widget.peerId]?.where((x) => x.id == widget.mid).firstOrNull;
    return m?.game == null ? null : Game.fromJson(m!.game!);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _ticker = createTicker(_tick)..start();
    _audio.load().then((_) {
      if (mounted) setState(() {});
    });
    _audio.startMusic();
    if (PacmanPage.demo.isNotEmpty) {
      final n = int.tryParse(PacmanPage.demo) ?? 1;
      _eng = Pacman(seed: 2, ids: [_me, 'pc1', 'pc2', 'pc3'].take(n).toList(), maze: n == 1 ? 0 : 3);
      for (var i = 0; i < 70; i++) {
        _eng!.update(1 / 30);
      }
      _eng!.readyT = 0;
      if (n > 1) _eng!.players[1].powerT = 3;
      _phase = 'play';
      return;
    }
    if (widget.solo) {
      _loadBest();
      _startEngine([_me]);
      return;
    }
    final g = _game;
    if (g == null) return;
    _room = LiveRoom.of(g, widget.mid, _me)..start();
    _room!.stream.listen(_onLive);
    if (g.over) {
      _phase = 'end';
    } else {
      _net = Timer.periodic(const Duration(milliseconds: 800), (_) {
        if (_phase == 'wait') _room?.send({'ev': 'hello'});
        if (_phase == 'play' && !_host) _room?.sendHost({'ev': 'hello'}); // sigo acá
        if (_phase == 'wait' && _host && _room!.others.every((o) => _room!.silence(o) < 3)) _hostStart();
      });
      _room!.send({'ev': 'hello'});
    }
  }

  @override
  void dispose() {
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
      _best = sp.getInt('pacman_best') ?? 0;
    } catch (_) {}
  }

  void _startEngine(List<String> ids) {
    _eng = Pacman(seed: _rnd.nextInt(1 << 30), ids: ids, maze: _rnd.nextInt(Pacman.mazeNames.length));
    _phase = 'play';
    _audio.play('start');
    _focus.requestFocus();
  }

  /// El anfitrión arranca con los que están (los que no contestan quedan afuera).
  void _hostStart() {
    if (_phase != 'wait' || _room == null) return;
    final ids = [_me, ..._room!.others.where((o) => _room!.silence(o) < 3)];
    if (ids.length < 2) return;
    _startEngine(ids);
  }

  // ---------------- red ----------------
  void _onLive((String, Map<String, dynamic>) e) {
    final (src, d) = e;
    if (!mounted) return;
    if (_host) {
      if (d['ev'] == 'in' && _eng != null && d['d'] is List) {
        final v = d['d'] as List;
        _eng!.steer(((v[0] as num).toInt(), (v[1] as num).toInt()), src);
      }
      return;
    }
    // invitado: estado del anfitrión
    if (src != _room!.host || d['ev'] != 'st') return;
    final n = (d['n'] as num?)?.toInt() ?? 0;
    if (n <= _snapN) return; // llegó uno viejo
    _snapN = n;
    _snap = d;
    if (_phase == 'wait') {
      _phase = 'play';
      _audio.play('start');
      _focus.requestFocus();
    }
    for (final ev in (d['E'] as List? ?? const [])) {
      _sound('${(ev as List)[0]}', '${ev[1]}');
    }
    for (final pp in (d['pp'] as List? ?? const [])) {
      final l = pp as List;
      _popups.add(((l[0] as num).toDouble(), (l[1] as num).toDouble(), (l[2] as num).toInt(), _time));
    }
    if (d['over'] == true && _phase != 'end') _end();
  }

  void _broadcast() {
    if (_room == null || _eng == null) return;
    _room!.send({
      'ev': 'st',
      'n': ++_snapN,
      ..._eng!.snapshot(),
      'E': List.of(_pendingEv),
      'pp': List.of(_pendingPop),
    });
    _pendingEv.clear();
    _pendingPop.clear();
  }

  // ---------------- juego ----------------
  void _sound(String ev, String id) {
    final mine = id == _me || id.isEmpty;
    switch (ev) {
      case 'pellet':
        if (mine && _time - _lastPellet > .11) {
          _lastPellet = _time;
          _audio.play('tap', volume: .14);
        }
      case 'power':
        _audio.play('crown', volume: mine ? .7 : .35);
        if (!mine) _say('⚠️ ¡${_room?.name(id) ?? ''} tiene la pastilla!');
      case 'ghost':
        if (mine) _audio.play('capture');
      case 'fruit':
        if (mine) _audio.play('good');
      case 'die':
        if (mine) {
          _audio.play('sunk', volume: .8);
          HapticFeedback.heavyImpact();
        }
      case 'eatplayer':
        _audio.play('boom', volume: .7);
        _say(mine ? '😋 ¡Te comiste a un rival! +500' : '😱 ¡${_room?.name(id) ?? ''} se comió a alguien!');
      case 'bump':
        if (mine) {
          _audio.play('place', volume: .5);
          HapticFeedback.lightImpact();
        }
      case 'level':
        _audio.play('win', volume: .7);
        _say('✨ NIVEL NUEVO · otro laberinto');
      case 'out':
        if (mine) _say('Te quedaste sin vidas');
    }
  }

  void _say(String s) {
    _banner = s;
    _bannerN++;
  }

  void _tick(Duration now) {
    final dt = ((now - _prev).inMicroseconds / 1e6).clamp(0.0, .05);
    _prev = now;
    _time += dt;
    final e = _eng;
    if (e != null && (_phase == 'play' || PacmanPage.demo.isNotEmpty)) {
      final wasOver = e.over;
      e.update(dt);
      for (final (ev, id) in e.events) {
        _sound(ev, id);
        if (_room != null) _pendingEv.add([ev, id]);
      }
      for (final (x, y, pts) in e.popups) {
        _popups.add((x, y, pts, _time));
        if (_room != null) _pendingPop.add([x, y, pts]);
      }
      e.popups.clear();
      if (_room != null) {
        _sendAcc += dt;
        if (_sendAcc >= .07 || (!wasOver && e.over)) {
          _sendAcc = 0;
          _broadcast();
        }
      }
      if (!wasOver && e.over && PacmanPage.demo.isEmpty) _end();
    }
    _popups.removeWhere((p) => _time - p.$4 > 1.1);
    if (_room != null && _phase == 'play') {
      if (_host && _eng != null) {
        // invitado que se cortó: queda quieto
        for (final o in _room!.others) {
          if (_room!.silence(o) > 3) _eng!.byId(o)?.wanted = null;
        }
      } else if (!_host && _room!.silence(_room!.host) > 6) {
        _say('📡 Se cortó ${_room!.name(_room!.host)}');
        _end();
      }
    }
    if (mounted) setState(() {});
  }

  /// Fin: récord (solo) o tabla de posiciones (de a varios).
  Future<void> _end() async {
    if (_phase == 'end') return;
    _phase = 'end';
    final ranking = _ranking();
    if (widget.solo) {
      final sc = ranking.first.$2;
      if (sc > _best) {
        _best = sc;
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
    final top = ranking.first;
    final tie = ranking.length > 1 && ranking[1].$2 == top.$2;
    final won = !tie && top.$1 == _me;
    _audio.play(won ? 'win' : (tie ? 'draw' : 'lose'));
    if (won) _confetti++;
    if (!_recorded) {
      _recorded = true;
      _room?.record(tie ? 'empate' : top.$1, {for (final (id, sc) in ranking) id: sc});
    }
  }

  /// (id, puntos) de mayor a menor.
  List<(String, int)> _ranking() {
    final list = <(String, int)>[];
    if (_eng != null) {
      for (final p in _eng!.players) {
        list.add((p.id, p.score));
      }
    } else if (_snap != null) {
      for (final p in (_snap!['P'] as List)) {
        list.add(('${(p as List)[0]}', (p[6] as num).toInt()));
      }
    }
    list.sort((a, b) => b.$2.compareTo(a.$2));
    return list;
  }

  void _steer((int, int) d) {
    if (_phase != 'play') return;
    if (_eng != null) {
      _eng!.steer(d, _me);
    } else {
      _room?.sendHost({'ev': 'in', 'd': [d.$1, d.$2]});
    }
  }

  KeyEventResult _key(FocusNode n, KeyEvent e) {
    if (e is KeyUpEvent) return KeyEventResult.handled;
    final d = {
      LogicalKeyboardKey.arrowUp: (0, -1),
      LogicalKeyboardKey.keyW: (0, -1),
      LogicalKeyboardKey.arrowDown: (0, 1),
      LogicalKeyboardKey.keyS: (0, 1),
      LogicalKeyboardKey.arrowLeft: (-1, 0),
      LogicalKeyboardKey.keyA: (-1, 0),
      LogicalKeyboardKey.arrowRight: (1, 0),
      LogicalKeyboardKey.keyD: (1, 0),
    }[e.logicalKey];
    if (d == null) return KeyEventResult.ignored;
    _steer(d);
    return KeyEventResult.handled;
  }

  Future<void> _again() async {
    if (widget.solo) {
      setState(() {
        _newBest = false;
        _popups.clear();
        _startEngine([_me]);
      });
      return;
    }
    final g = _game;
    if (g == null || _room == null) return;
    final res = await createRoom('pac', _room!.others, rematchOf: widget.mid);
    if (res != null && mounted) openGame(context, res.$2, res.$1, replace: true);
  }

  // ---------------- vista ----------------
  /// Lo que hay que dibujar ahora (del motor propio o del último estado recibido).
  _View? _view(double dt) {
    final e = _eng;
    if (e != null) {
      return _View(
        maze: e.maze,
        food: e.food,
        fright: e.frightT,
        ready: e.readyT,
        fruit: e.fruit,
        level: e.level,
        pacs: [
          for (final p in e.players)
            _PacV(p.id, p.slot, p.a.pos.$1, p.a.pos.$2, p.a.dir, p.a.moving && e.readyT <= 0, p.deadT > 0 ? 1 - p.deadT / 1.5 : 0, p.powerT, p.shieldT > 0,
                p.out, p.score, p.lives)
        ],
        ghosts: [
          for (final g in e.ghosts)
            _GhostV(g.name, g.state == 'house' ? g.x.toDouble() : g.pos.$1, g.state == 'house' ? g.y + sin(g.bob * 6) * .18 : g.pos.$2,
                g.state == 'eaten' ? 2 : (g.scared ? 1 : 0), g.dir)
        ],
      );
    }
    final s = _snap;
    if (s == null) return null;
    final f = '${s['f']}';
    // suavizado: se acerca a la posición recibida sin saltos
    Offset smooth(String key, double x, double y) {
      final target = Offset(x, y);
      final cur = _shown[key];
      if (cur == null || (cur - target).distance > 2.5) return _shown[key] = target;
      final k = 1 - exp(-dt * 16);
      return _shown[key] = Offset.lerp(cur, target, k)!;
    }

    var slot = 0;
    return _View(
      maze: Pacman.mazes[Pacman.mazeNames[((s['mi'] as num?)?.toInt() ?? 0) % Pacman.mazeNames.length]]!,
      food: [for (final c in f.split('')) int.tryParse(c) ?? 0],
      fright: (s['fr'] as num?)?.toDouble() ?? 0,
      ready: (s['rd'] as num?)?.toDouble() ?? 0,
      fruit: s['fu'] is List ? (((s['fu'] as List)[0] as num).toInt(), ((s['fu'] as List)[1] as num).toInt()) : null,
      level: (s['lv'] as num?)?.toInt() ?? 1,
      pacs: [
        for (final p in (s['P'] as List))
          () {
            final l = p as List;
            final o = smooth('p${l[0]}', (l[1] as num).toDouble(), (l[2] as num).toDouble());
            return _PacV('${l[0]}', slot++, o.dx, o.dy, ((l[3] as num).toInt(), (l[4] as num).toInt()), l[5] == 1, (l[9] as num).toDouble(),
                (l[8] as num).toDouble(), l[11] == 1, l[10] == 1, (l[6] as num).toInt(), (l[7] as num).toInt());
          }()
      ],
      ghosts: [
        for (final g in (s['G'] as List))
          () {
            final l = g as List;
            final o = smooth('g${l[0]}', (l[1] as num).toDouble(), (l[2] as num).toDouble());
            return _GhostV('${l[0]}', o.dx, o.dy, (l[3] as num).toInt(), ((l[4] as num).toInt(), (l[5] as num).toInt()));
          }()
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final touch = !(Platform.isWindows || Platform.isLinux || Platform.isMacOS) || PacmanPage.demo == '3';
    final view = _view(1 / 60);
    final mine = view?.pacs.where((p) => p.id == _me).firstOrNull;
    return Scaffold(
      backgroundColor: const Color(0xFF03040F),
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        foregroundColor: Colors.white,
        elevation: 0,
        title: ShaderMask(
          shaderCallback: (r) => const LinearGradient(colors: [_yellow, _pink]).createShader(r),
          child: const Text('MORDISCO', style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: 5, color: Colors.white)),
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
          colors: const [Color(0xFF03040F), Color(0xFF1A1050), Color(0xFF062A3D)],
          child: Stack(children: [
            SafeArea(
              child: LayoutBuilder(builder: (context, box) {
                final controlsH = touch ? 190.0 : 30.0;
                final portrait = box.maxWidth < box.maxHeight * .9;
                final hudH = portrait ? 96.0 : 0.0;
                final sideW = portrait ? 0.0 : min(160.0, box.maxWidth * .2);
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
                  child: _boardPanel(view, cell),
                );
                final hud = [
                  _glass(title: 'PUNTOS', child: _neon('${mine?.score ?? 0}', 20, pacColors[mine?.slot ?? 0])),
                  _glass(
                    title: 'VIDAS',
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      for (var k = 0; k < 3; k++)
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 2),
                          child: Opacity(
                            opacity: k < (mine?.lives ?? 3) ? 1 : .2,
                            child: CustomPaint(size: const Size(18, 18), painter: _PacIcon(pacColors[mine?.slot ?? 0])),
                          ),
                        ),
                    ]),
                  ),
                  _glass(title: 'NIVEL', child: _neon('${view?.level ?? 1}', 20, _cyan)),
                  if (widget.solo || (view?.pacs.length ?? 1) < 2)
                    _glass(title: 'RÉCORD', glow: _pink, child: _neon('${max(_best, mine?.score ?? 0)}', 18, _pink))
                  else
                    _glass(
                      title: 'TABLA',
                      glow: _pink,
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                        for (final p in [...view!.pacs]..sort((a, b) => b.score.compareTo(a.score)))
                          Row(mainAxisSize: MainAxisSize.min, children: [
                            CustomPaint(size: const Size(12, 12), painter: _PacIcon(pacColors[p.slot % 4])),
                            const SizedBox(width: 4),
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 74),
                              child: Text(_room?.name(p.id) ?? (p.id == _me ? 'Vos' : 'Jugador'),
                                  maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: Colors.white.withValues(alpha: p.out ? .4 : .9), fontSize: 11)),
                            ),
                            const SizedBox(width: 4),
                            Text('${p.score}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 12)),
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
                  SizedBox(
                    height: controlsH,
                    child: touch
                        ? Center(child: Joystick(size: 170, color: pacColors[mine?.slot ?? 0], onDir: _steer))
                        : _hints(),
                  ),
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
            if (_phase != 'play' && PacmanPage.demo.isEmpty) _overlay(),
            Positioned.fill(child: Confetti(shot: _confetti)),
          ]),
        ),
      ),
    );
  }

  Widget _boardPanel(_View? view, double cell) {
    final mine = view?.pacs.where((p) => p.id == _me).firstOrNull;
    final powered = (mine?.power ?? 0) > 0;
    final glow = powered ? Color.lerp(Colors.white, _cyan, (sin(_time * 10) + 1) / 2)! : _cyan;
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
              child: view == null
                  ? null
                  : Stack(clipBehavior: Clip.none, children: [
                      Positioned.fill(child: CustomPaint(painter: _MazePainter(view, _time, _me))),
                      // nombre arriba de cada rival
                      if (view.pacs.length > 1)
                        for (final p in view.pacs.where((p) => p.id != _me && !p.out))
                          Positioned(
                            left: (p.x + .5) * cell - 40,
                            top: p.y * cell - cell * .95,
                            width: 80,
                            child: Text(_room?.name(p.id) ?? '',
                                textAlign: TextAlign.center,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(color: pacColors[p.slot % 4], fontSize: max(9, cell * .45), fontWeight: FontWeight.w800, shadows: const [Shadow(blurRadius: 4)])),
                          ),
                      for (final (x, y, pts, t0) in _popups)
                        Positioned(
                          left: (x + .5) * cell - 30,
                          top: (y + .5) * cell - 10 - (_time - t0) * cell * 1.2,
                          width: 60,
                          child: Opacity(
                            opacity: (1 - (_time - t0) / 1.1).clamp(0, 1),
                            child: Text('$pts',
                                textAlign: TextAlign.center,
                                style: const TextStyle(color: _cyan, fontWeight: FontWeight.w900, fontSize: 14, shadows: [Shadow(color: _cyan, blurRadius: 8)])),
                          ),
                        ),
                      if (view.ready > 0 && _phase == 'play')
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

  Widget _overlay() {
    Widget content;
    if (_phase == 'wait') {
      final others = _room?.others ?? const [];
      content = Column(mainAxisSize: MainAxisSize.min, children: [
        const SizedBox(width: 44, height: 44, child: CircularProgressIndicator(color: _yellow, strokeWidth: 4)),
        const SizedBox(height: 16),
        Text(_host ? 'Esperando jugadores' : 'Esperando que arranque ${_room?.name(_room!.host) ?? ''}',
            style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        for (final o in others)
          Text('${(_room!.silence(o) < 3) ? '✅' : '⏳'} ${_room!.name(o)}', style: const TextStyle(color: Colors.white, fontSize: 16)),
        const SizedBox(height: 6),
        Text('Cada uno tiene que abrir la partida en el chat.', style: TextStyle(color: Colors.white.withValues(alpha: .7))),
        if (_host && others.any((o) => _room!.silence(o) < 3)) ...[
          const SizedBox(height: 12),
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: _yellow, foregroundColor: const Color(0xFF231A00)),
            onPressed: _hostStart,
            icon: const Icon(Icons.play_arrow_rounded),
            label: const Text('Empezar con los que están'),
          ),
        ],
      ]);
    } else {
      final ranking = _ranking();
      final solo = widget.solo || ranking.length < 2;
      final top = ranking.isEmpty ? ('', 0) : ranking.first;
      final tie = ranking.length > 1 && ranking[1].$2 == top.$2;
      final won = solo ? _newBest : (!tie && top.$1 == _me);
      content = Column(mainAxisSize: MainAxisSize.min, children: [
        Text(won ? '🏆' : '👻', style: const TextStyle(fontSize: 60)),
        _neon(solo ? (_newBest ? '¡NUEVO RÉCORD!' : 'FIN DEL JUEGO') : (won ? '¡GANASTE!' : (tie ? 'EMPATE' : 'GANÓ ${(_room?.name(top.$1) ?? '').toUpperCase()}')), 32, _yellow),
        const SizedBox(height: 12),
        if (solo)
          Row(mainAxisSize: MainAxisSize.min, children: [
            _result('Puntos', '${top.$2}'),
            const SizedBox(width: 26),
            _result('Récord', '$_best'),
          ])
        else
          for (var i = 0; i < ranking.length; i++)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Text('${['🥇', '🥈', '🥉', '4º'][min(i, 3)]}  ${_room?.name(ranking[i].$1) ?? ''}  ${ranking[i].$2}',
                  style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: ranking[i].$1 == _me ? FontWeight.w900 : FontWeight.w600)),
            ),
        const SizedBox(height: 16),
        Row(mainAxisSize: MainAxisSize.min, children: [
          if (_host)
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
        child: FittedBox(fit: BoxFit.scaleDown, child: _glass(child: Padding(padding: const EdgeInsets.all(14), child: content))),
      ),
    );
  }

  Widget _result(String label, String v) => Column(children: [
        Text(label, style: TextStyle(color: Colors.white.withValues(alpha: .75), fontWeight: FontWeight.w700)),
        _neon(v, 24, _cyan),
      ]);

  Widget _hints() => FittedBox(
        fit: BoxFit.scaleDown,
        child: Text('Flechas o W A S D para moverte · con la pastilla grande te podés comer fantasmas (y a los otros jugadores)',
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

class _PacV {
  final String id;
  final int slot;
  final double x, y, dying, power;
  final (int, int) dir;
  final bool moving, shield, out;
  final int score, lives;
  _PacV(this.id, this.slot, this.x, this.y, this.dir, this.moving, this.dying, this.power, this.shield, this.out, this.score, this.lives);
}

class _GhostV {
  final String name;
  final double x, y;
  final int st; // 0 normal, 1 asustado, 2 ojos
  final (int, int) dir;
  _GhostV(this.name, this.x, this.y, this.st, this.dir);
}

class _View {
  final List<String> maze;
  final List<int> food;
  final double fright, ready;
  final (int, int)? fruit;
  final int level;
  final List<_PacV> pacs;
  final List<_GhostV> ghosts;
  _View({required this.maze, required this.food, required this.fright, required this.ready, this.fruit, required this.level, required this.pacs, required this.ghosts});
}

class _MazePainter extends CustomPainter {
  final _View v;
  final double time;
  final String me;
  _MazePainter(this.v, this.time, this.me);

  static final _wallCache = <String, Path>{};

  static Path _walls(List<String> maze, double c) => _wallCache.putIfAbsent('${maze.join()}@$c', () {
        final path = Path();
        bool open(int x, int y) {
          if (y < 0 || y >= Pacman.h || x < 0 || x >= Pacman.w) return false;
          final ch = maze[y][x];
          return ch != '#' && ch != '_';
        }

        final i = c * .32;
        for (var y = 0; y < Pacman.h; y++) {
          for (var x = 0; x < Pacman.w; x++) {
            if (maze[y][x] != '#') continue;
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
    final walls = _walls(v.maze, c);
    canvas.drawPath(
        walls,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = c * .32
          ..strokeCap = StrokeCap.round
          ..color = const Color(0xFF2563EB).withValues(alpha: .5)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, c * .35));
    canvas.drawPath(
        walls,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = max(1, c * .1)
          ..strokeCap = StrokeCap.round
          ..color = const Color(0xFF60A5FA));
    canvas.drawLine(Offset(Pacman.door.$1 * c, (Pacman.door.$2 + .5) * c), Offset((Pacman.door.$1 + 1) * c, (Pacman.door.$2 + .5) * c),
        Paint()
          ..color = _pink
          ..strokeWidth = max(1, c * .15));
    final pulse = (sin(time * 7) + 1) / 2;
    for (var k = 0; k < v.food.length; k++) {
      if (v.food[k] == 0) continue;
      final o = Offset((k % Pacman.w + .5) * c, (k ~/ Pacman.w + .5) * c);
      if (v.food[k] == 1) {
        canvas.drawCircle(o, max(.8, c * .1), Paint()..color = const Color(0xFFFFE4C4));
      } else {
        final r = c * (.24 + .08 * pulse);
        canvas.drawCircle(
            o,
            r * 1.8,
            Paint()
              ..color = const Color(0xFFFFFFFF).withValues(alpha: .35)
              ..maskFilter = MaskFilter.blur(BlurStyle.normal, c * .3));
        canvas.drawCircle(o, r, Paint()..color = const Color(0xFFFFFFFF));
      }
    }
    if (v.fruit != null) {
      final o = Offset((v.fruit!.$1 + .5) * c, (v.fruit!.$2 + .55) * c);
      final bob = sin(time * 5) * c * .06;
      final stem = Paint()
        ..color = const Color(0xFF4ADE80)
        ..strokeWidth = c * .08;
      canvas.drawLine(o + Offset(-c * .15, bob), o + Offset(c * .1, -c * .4 + bob), stem);
      canvas.drawLine(o + Offset(c * .17, bob), o + Offset(c * .1, -c * .4 + bob), stem);
      for (final dx in [-.17, .17]) {
        canvas.drawCircle(o + Offset(c * dx, c * .08 + bob), c * .2, Paint()..color = const Color(0xFFEF4444));
        canvas.drawCircle(o + Offset(c * dx - c * .06, c * .02 + bob), c * .06, Paint()..color = Colors.white70);
      }
    }
    for (final g in v.ghosts) {
      _ghost(canvas, Offset((g.x + .5) * c, (g.y + .5) * c), c, g);
    }
    for (final p in v.pacs) {
      if (p.out) continue;
      _pac(canvas, Offset((p.x + .5) * c, (p.y + .5) * c), c, p);
    }
  }

  /// Mordisco: bolita con antenitas, ojos grandes y una boca ovalada con dientes
  /// que se abre y se cierra mientras come.
  void _pac(Canvas canvas, Offset o, double c, _PacV p) {
    if (p.shield && (time * 10).floor().isEven) return; // parpadea al reaparecer
    if (p.dying >= .98) return;
    final color = pacColors[p.slot % 4];
    final d = Offset(p.dir.$1.toDouble(), p.dir.$2.toDouble());
    // al morir se achica girando
    final r = c * .44 * (1 - p.dying * .8);
    final chew = p.moving ? (sin(time * 16) + 1) / 2 : .25;
    // al caminar se estira un poquito en la dirección en que va
    final squash = p.moving ? .06 * sin(time * 16).abs() : 0.0;
    if (p.power > 0) {
      canvas.drawCircle(
          o,
          r * (1.6 + .25 * sin(time * 12)),
          Paint()
            ..color = Colors.white.withValues(alpha: p.power < 2 && (time * 6).floor().isEven ? .15 : .45)
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, c * .5));
    }
    canvas.save();
    canvas.translate(o.dx, o.dy);
    if (p.dying > 0) canvas.rotate(p.dying * 8);
    // antenitas con bolita en la punta (se mueven al caminar)
    for (final s in [-1, 1]) {
      final wob = sin(time * 9 + s) * r * .12;
      final base = Offset(s * r * .35, -r * .8);
      final tip = Offset(s * r * .62 + wob, -r * 1.45);
      canvas.drawLine(base, tip, Paint()
        ..color = Color.lerp(color, Colors.black, .25)!
        ..strokeWidth = r * .14
        ..strokeCap = StrokeCap.round);
      canvas.drawCircle(tip, r * .16, Paint()..color = Colors.white);
    }
    // cuerpo
    final body = Rect.fromCenter(center: Offset.zero, width: r * 2 * (1 + squash * d.dx.abs()), height: r * 2 * (1 + squash * d.dy.abs()));
    canvas.drawOval(body.inflate(r * .3), Paint()
      ..color = color.withValues(alpha: .35)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, c * .4));
    canvas.drawOval(
        body,
        Paint()
          ..shader = RadialGradient(center: const Alignment(-.3, -.45), colors: [Color.lerp(color, Colors.white, .7)!, color, Color.lerp(color, Colors.black, .25)!])
              .createShader(body));
    // ojos grandes que miran para donde va
    final look = d * r * .1;
    for (final s in [-1, 1]) {
      final e = Offset(s * r * .36, -r * .3) + d * r * .12;
      canvas.drawOval(Rect.fromCenter(center: e, width: r * .5, height: r * .58), Paint()..color = Colors.white);
      canvas.drawCircle(e + look, r * .14, Paint()..color = const Color(0xFF1E1B4B));
      canvas.drawCircle(e + look - Offset(r * .05, r * .05), r * .05, Paint()..color = Colors.white);
    }
    // boca ovalada con dientes, corrida hacia adelante
    final mouthC = Offset(0, r * .35) + d * r * .22;
    final mw = r * (.75 + .1 * chew), mh = r * (.12 + .5 * chew);
    final mouth = Rect.fromCenter(center: mouthC, width: mw, height: mh);
    canvas.drawOval(mouth, Paint()..color = const Color(0xFF3B0A1E));
    if (mh > r * .25) {
      canvas.drawOval(Rect.fromCenter(center: mouthC + Offset(0, mh * .22), width: mw * .5, height: mh * .4), Paint()..color = const Color(0xFFF472B6));
      for (final s in [-1, 1]) {
        canvas.drawRect(Rect.fromLTWH(mouthC.dx + s * mw * .16 - mw * .07, mouth.top, mw * .14, mh * .22), Paint()..color = Colors.white);
      }
    }
    canvas.restore();
  }

  void _ghost(Canvas canvas, Offset o, double c, _GhostV g) {
    final r = c * .44;
    final flashing = g.st == 1 && v.fright < 2 && (time * 6).floor().isEven;
    final color = g.st == 1 ? (flashing ? Colors.white : const Color(0xFF3B4BFF)) : (ghostColors[g.name] ?? Colors.red);
    if (g.st != 2) {
      final body = Path()..moveTo(o.dx - r, o.dy + r);
      body.lineTo(o.dx - r, o.dy - r * .1);
      body.arcTo(Rect.fromCircle(center: o + Offset(0, -r * .1), radius: r), pi, pi, false);
      body.lineTo(o.dx + r, o.dy + r);
      final phase = (time * 8).floor().isEven ? 0.0 : .5;
      for (var k = 6; k > 0; k--) {
        final x = o.dx - r + (k - 1 + phase) * (2 * r / 6);
        final y = o.dy + r - (k.isEven ? r * .28 : 0);
        body.lineTo(x.clamp(o.dx - r, o.dx + r), y);
      }
      body.close();
      // cuernitos
      for (final sd in [-1, 1]) {
        canvas.drawPath(
            Path()
              ..moveTo(o.dx + sd * r * .25, o.dy - r * .95)
              ..lineTo(o.dx + sd * r * .62, o.dy - r * 1.35)
              ..lineTo(o.dx + sd * r * .55, o.dy - r * .78)
              ..close(),
            Paint()..color = Color.lerp(color, Colors.white, .3)!);
      }
      canvas.drawPath(body, Paint()
        ..color = color.withValues(alpha: .45)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, c * .35));
      canvas.drawPath(
          body,
          Paint()
            ..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color.lerp(color, Colors.white, .35)!, color])
                .createShader(Rect.fromCircle(center: o, radius: r)));
    }
    if (g.st == 1) {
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
    for (final s in [-1, 1]) {
      final e = o + Offset(s * r * .36, -r * .2);
      canvas.drawOval(Rect.fromCenter(center: e, width: r * .5, height: r * .62), Paint()..color = Colors.white);
      canvas.drawCircle(e + Offset(g.dir.$1 * r * .13, g.dir.$2 * r * .16), r * .14, Paint()..color = const Color(0xFF1E3A8A));
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => true;
}

class _PacIcon extends CustomPainter {
  final Color color;
  _PacIcon(this.color);
  @override
  void paint(Canvas canvas, Size size) {
    final r = size.width / 2;
    final o = Offset(r, r * 1.1);
    canvas.drawCircle(o, r * .85, Paint()..color = color);
    for (final s in [-1, 1]) {
      canvas.drawCircle(o + Offset(s * r * .3, -r * .2), r * .2, Paint()..color = Colors.white);
      canvas.drawCircle(o + Offset(s * r * .3, -r * .18), r * .09, Paint()..color = const Color(0xFF1E1B4B));
      canvas.drawLine(o + Offset(s * r * .3, -r * .75), o + Offset(s * r * .5, -r * 1.05), Paint()
        ..color = color
        ..strokeWidth = r * .14);
    }
    canvas.drawOval(Rect.fromCenter(center: o + Offset(0, r * .35), width: r * .6, height: r * .25), Paint()..color = const Color(0xFF3B0A1E));
  }

  @override
  bool shouldRepaint(_PacIcon old) => old.color != color;
}
