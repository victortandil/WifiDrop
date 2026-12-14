import 'dart:async';
import 'personas.dart';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'doble.dart';
import 'game_fx.dart';
import 'game_page.dart';
import 'games.dart';
import 'live_room.dart';
import 'main.dart';
import 'swipe_card.dart';
import 'neon_button.dart';

const _cpu = 'cpu';
const _lightCols = [Color(0xFF1565C0), Color(0xFFD32F2F), Color(0xFF43A047), Color(0xFFFBC02D)];
const _darkCols = [Color(0xFFEC4899), Color(0xFF22D3EE), Color(0xFFF97316), Color(0xFF8B5CF6)];

String dobleAsset(int face, bool dark) {
  final p = dark ? 'd' : 'l';
  if (face == Doble.wild) return 'assets/doble/${p}w_0.webp';
  if (face == Doble.wildDraw) return 'assets/doble/${p}w_1.webp';
  return 'assets/doble/$p${face ~/ 13}_${face % 13}.webp';
}

void precacheDoble(BuildContext context) {
  for (final dark in [false, true]) {
    for (var f = 0; f < 54; f++) {
      precacheImage(AssetImage(dobleAsset(f, dark)), context);
    }
  }
  precacheImage(const AssetImage('assets/doble/tapete_claro.webp'), context);
  precacheImage(const AssetImage('assets/doble/tapete_oscuro.webp'), context);
}

/// Una carta de Doble Cara mostrando una de sus caras.
class DobleCard extends StatelessWidget {
  final int face;
  final bool dark, glow, dim;
  final double w;
  const DobleCard({super.key, required this.face, required this.dark, required this.w, this.glow = false, this.dim = false});

  @override
  Widget build(BuildContext context) => AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        width: w,
        height: w * 1.5,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(w * .1),
          boxShadow: [
            if (glow) BoxShadow(color: (dark ? const Color(0xFFF0ABFC) : const Color(0xFFFDE68A)).withValues(alpha: .9), blurRadius: 12, spreadRadius: 1),
            const BoxShadow(color: Color(0x77000000), blurRadius: 4, offset: Offset(0, 2)),
          ],
        ),
        child: Stack(fit: StackFit.expand, children: [
          Image.asset(dobleAsset(face, dark), fit: BoxFit.fill, filterQuality: FilterQuality.medium, gaplessPlayback: true),
          if (dim) DecoratedBox(decoration: BoxDecoration(color: const Color(0x77000000), borderRadius: BorderRadius.circular(w * .1))),
        ]),
      );
}

/// Doble Cara, de 2 a 4, con la compu en los lugares libres.
class DoblePage extends StatefulWidget {
  final String peerId, mid;
  final bool solo;
  const DoblePage({super.key, required this.peerId, required this.mid, this.solo = false});

  /// Pruebas: '' (elegir), '2', '4', 'o' (lado oscuro).
  static String demo = '';

  @override
  State<DoblePage> createState() => _DoblePageState();
}

class _DoblePageState extends State<DoblePage> {
  final _audio = GameAudio.instance;
  final _rnd = Random();
  LiveRoom? _room;
  StreamSubscription? _sub;
  Timer? _timer;
  int _tick = 0;

  int _players = 4, _level = 1, _target = 0, _clockSec = 0;
  List<String> _seats = [];
  Doble? _g;
  bool _thinking = false, _endShown = false, _cached = false;
  int _confetti = 0;
  int _flashAt = -100;
  String _flash = '';
  Color _flashCol = Colors.white;
  int _bubbleSeat = -1, _bubbleAt = -100;
  String _bubble = '';
  Map<String, dynamic>? _saved;
  // cartas que viajan del mazo a una mano: (id, carta, asiento, desde, hasta)
  final List<(int, int, int, Offset, Offset)> _flying = [];
  final Set<int> _hidden = {}; // ya están en la mano pero todavía vuelan
  List<int>? _sizes;
  int _flyId = 0;
  final _stackKey = GlobalKey(), _deckKey = GlobalKey(), _handKey = GlobalKey();
  final Map<int, GlobalKey> _seatKeys = {};
  DateTime _turnStart = DateTime.now();
  double get _left => max(0, _clockSec - DateTime.now().difference(_turnStart).inMilliseconds / 1000);

  String get _me => appState.me.id;
  bool get _host => widget.solo || DoblePage.demo.isNotEmpty || (_room?.isHost ?? true);
  List<String> get _humans => widget.solo || _room == null ? [_me] : _room!.players;
  int get _mySeat => _seats.indexOf(_me);
  /// El personaje de la compu en ese asiento (cada uno con su forma de jugar).
  Persona _persona(int s) => Persona.forSeat(_g?.seed ?? 0, s, [for (final x in _seats) x == _cpu]);

  String _name(int s) {
    final id = _seats[s];
    if (id == _cpu) return _g == null ? 'Compu' : '${_persona(s).emoji} ${_persona(s).name}';
    return id == _me ? 'Vos' : (_room?.name(id) ?? 'Jugador');
  }

  List<Color> get _cols => (_g?.darkSide ?? false) ? _darkCols : _lightCols;

  Game? get _game {
    final m = appState.chats[widget.peerId]?.where((x) => x.id == widget.mid).firstOrNull;
    return m?.game == null ? null : Game.fromJson(m!.game!);
  }

  @override
  void initState() {
    super.initState();
    _audio.load().then((_) {
      if (mounted) setState(() {});
    });
    _audio.startMusic();
    final demo = DoblePage.demo;
    if (demo.isNotEmpty) {
      _players = demo == '2' ? 2 : 4;
      _seats = [_me, for (var k = 1; k < _players; k++) _cpu];
      final g = Doble(_players, 17);
      final r = Random(5);
      for (var k = 0; k < 200 && !g.roundOver; k++) {
        if (demo == 'o' ? (g.darkSide && g.turn == 0 && k > 6) : (k > 3 && g.turn == 0 && !g.darkSide)) break;
        g.apply(g.turn, g.cpu(g.turn, r));
      }
      _g = g;
      return;
    }
    if (!widget.solo) {
      final g = _game;
      if (g != null) {
        _room = LiveRoom.of(g, widget.mid, _me)..start();
        _sub = _room!.stream.listen(_onLive);
        _players = max(2, min(4, _room!.players.length));
      }
    } else {
      _loadSave();
    }
    _timer = Timer.periodic(const Duration(milliseconds: 250), (_) => _loop());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_cached) {
      _cached = true;
      precacheDoble(context);
    }
  }

  @override
  void dispose() {
    _save();
    _timer?.cancel();
    _sub?.cancel();
    _room?.dispose();
    _audio.stopMusic();
    super.dispose();
  }

  Doble _replay(Map j) => Doble.replay((j['n'] as num).toInt(), (j['seed'] as num).toInt(), (j['t'] as num).toInt(), j['moves'] as List);
  Map<String, dynamic> _state(Doble g) => {'n': g.players, 'seed': g.seed, 't': g.target, 'seats': _seats, 'moves': g.history, 'clockS': _clockSec};

  // ---------------- guardar (solo) ----------------
  Future<void> _loadSave() async {
    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.getString('doble_solo');
      if (raw == null) return;
      final j = jsonDecode(raw) as Map<String, dynamic>;
      if (_replay(j).over) return;
      if (mounted && _g == null) setState(() => _saved = j);
    } catch (_) {}
  }

  void _resume() {
    final j = _saved!;
    setState(() {
      _level = (j['lv'] as num?)?.toInt() ?? 1;
      _clockSec = (j['clockS'] as num?)?.toInt() ?? 0;
      _seats = [for (final x in j['seats'] as List) '$x'];
      _g = _replay(j);
      _saved = null;
      _endShown = false;
      _turnStart = DateTime.now();
    });
    _audio.play('start');
  }

  Future<void> _save() async {
    final g = _g;
    if (!widget.solo || g == null || DoblePage.demo.isNotEmpty) return;
    try {
      final p = await SharedPreferences.getInstance();
      if (g.over) {
        await p.remove('doble_solo');
        return;
      }
      await p.setString('doble_solo', jsonEncode({..._state(g), 'lv': _level}));
    } catch (_) {}
  }

  // ---------------- partida ----------------
  void _start() {
    final humans = _humans;
    final n = max(_players, humans.length).clamp(2, 4);
    final seats = List.filled(n, _cpu);
    for (var k = 0; k < humans.length && k < n; k++) {
      seats[k] = humans[k];
    }
    setState(() {
      _seats = seats;
      _g = Doble(n, _rnd.nextInt(1 << 30), target: _target);
      _sizes = List.filled(n, 0);
      _hidden.clear();
      _flying.clear();
      _endShown = false;
      _saved = null;
      _turnStart = DateTime.now();
    });
    _audio.play('start');
    _drawFlights();
    _send();
  }

  void _loop() {
    if (!mounted) return;
    _tick++;
    final g = _g;
    if (g == null) return;
    if (_host && !g.over && !g.roundOver && _clockSec > 0 && _seats[g.turn] != _cpu && _left <= 0) {
      final s = g.turn;
      if (_seats[s] == _me) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(const SnackBar(behavior: SnackBarBehavior.floating, content: Text('⏱ Se te terminó el tiempo: la compu jugó por vos')));
      }
      _doMove(s, g.cpu(s, _rnd, level: 1));
      return;
    }
    if (_host && !g.over && !g.roundOver && !_thinking && _seats[g.turn] == _cpu && _hidden.isEmpty) {
      _thinking = true;
      final n = g.history.length;
      final who = g.turn;
      Future.delayed(Duration(milliseconds: 750 + _rnd.nextInt(700)), () {
        if (!mounted || _g != g || g.history.length != n || g.over || g.roundOver || g.turn != who) {
          _thinking = false;
          return;
        }
        _doMove(who, g.cpu(who, _rnd, level: _level, persona: _persona(who)));
        _thinking = false;
      });
    }
    if (_room != null && _host && _tick % 8 == 0) _send();
    setState(() {});
  }

  void _doMove(int seat, List<int> m) {
    final g = _g!;
    final flipsBefore = g.flips;
    if (!g.apply(seat, m)) return;
    _turnStart = DateTime.now();
    _after(seat, m, flipsBefore);
    _send();
    _save();
  }

  void _showFlash(String t, Color c) {
    _flash = t;
    _flashCol = c;
    _flashAt = _tick;
  }

  Offset? _centerOf(GlobalKey k) {
    final box = k.currentContext?.findRenderObject() as RenderBox?;
    final root = _stackKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || root == null || !box.attached) return null;
    return box.localToGlobal(box.size.center(Offset.zero), ancestor: root);
  }

  /// Lo que cada uno robó desde la última jugada vuela del mazo a su mano, de a una.
  void _drawFlights() {
    final g = _g!;
    final old = _sizes;
    _sizes = [for (final h in g.hands) h.length];
    if (old == null || old.length != g.players || g.roundOver) return;
    final news = <(int, List<int>)>[];
    for (var s = 0; s < g.players; s++) {
      final d = g.hands[s].length - old[s] + (g.movers.isNotEmpty && g.movers.last == s && g.lastPlayed >= 0 && old.any((x) => x > 0) ? 1 : 0);
      if (d <= 0) continue;
      final cards = g.hands[s].sublist(max(0, g.hands[s].length - d));
      _hidden.addAll(cards);
      news.add((s, cards));
    }
    if (news.isEmpty) return;
    final dealing = old.every((x) => x == 0);
    // las posiciones se toman cuando la pantalla ya está armada (al pasar de mano tarda un cuadro)
    var tries = 0;
    void attempt(Duration _) {
      if (!mounted) return;
      if (_centerOf(_deckKey) == null && tries++ < 12) {
        setState(() {});
        WidgetsBinding.instance.addPostFrameCallback(attempt);
        return;
      }
      final from = _centerOf(_deckKey);
      for (final (s, cards) in news) {
        final to = s == _mySeat ? _centerOf(_handKey) : _centerOf(_seatKeys[s] ??= GlobalKey());
        for (var i = 0; i < cards.length; i++) {
          final c = cards[i];
          if (from == null || to == null) {
            _hidden.remove(c);
            continue;
          }
          // al repartir, de a una y en ronda; al robar, una atrás de otra
          final delay = dealing ? 100 + (i * g.players + s) * 90 : 120 + i * 170;
          Future.delayed(Duration(milliseconds: delay), () {
            if (!mounted) return;
            setState(() => _flying.add((_flyId++, c, s, from, to)));
            _audio.play('tap', volume: .35);
          });
        }
      }
      setState(() {});
    }

    setState(() {});
    WidgetsBinding.instance.addPostFrameCallback(attempt);
  }


  Widget _flight((int, int, int, Offset, Offset) f) {
    final g = _g!;
    final (id, card, seat, from, to) = f;
    final toMe = seat == _mySeat;
    const w = 60.0;
    return TweenAnimationBuilder<double>(
      key: ValueKey('fly$id'),
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 650),
      curve: Curves.easeInOutCubic,
      onEnd: () => setState(() {
        _flying.removeWhere((x) => x.$1 == id);
        _hidden.remove(card);
      }),
      builder: (_, v, __) {
        final p = Offset.lerp(from, to, v)! - Offset(0, sin(v * pi) * 50);
        final sc = toMe ? 1 + .15 * sin(v * pi) : 1 - .55 * v;
        return Positioned(
          left: p.dx - w / 2,
          top: p.dy - w * .75,
          child: IgnorePointer(
            child: Transform.rotate(
              angle: v * pi * 2 * (toMe ? 1 : -1) * .5,
              child: Transform.scale(
                scale: sc,
                // a mí me llega mostrando su cara; a los demás, el otro lado
                child: DobleCard(face: toMe && v > .55 ? g.face(card) : g.backFace(card), dark: toMe && v > .55 ? g.darkSide : !g.darkSide, w: w),
              ),
            ),
          ),
        );
      },
    );
  }

  void _after(int seat, List<int> m, int flipsBefore) {
    final g = _g!;
    if (m[0] == -1) {
      _sizes = List.filled(g.players, 0); // reparto nuevo: todo vuela
      _hidden.clear();
      _flying.clear();
    }
    _drawFlights();
    switch (m[0]) {
      case -1:
        _audio.play('shake', volume: .6);
      case 1:
        _audio.play('tap', volume: .5);
      case 3:
        _audio.play('tap', volume: .3);
      case 0:
        final f = g.face(m[1]);
        // la cara que se jugó: si volteó, ya está del otro lado
        final played = g.flips != flipsBefore ? g.backFace(m[1]) : f;
        final wasDark = g.flips != flipsBefore ? !g.darkSide : g.darkSide;
        _audio.play('place', volume: .7);
        if (g.flips != flipsBefore) {
          _showFlash(g.darkSide ? '¡VOLTEÓ AL LADO OSCURO!' : '¡VOLTEÓ AL LADO CLARO!', g.darkSide ? const Color(0xFFF0ABFC) : const Color(0xFFFDE68A));
          _audio.play('boom', volume: .8);
          HapticFeedback.heavyImpact();
        } else if (played == Doble.wildDraw && wasDark) {
          _showFlash('¡ROBÁ ${Doble.darkNames[g.color].toUpperCase()}!', _darkCols[g.color]);
          _audio.play('bad', volume: .7);
        } else if (Doble.isWild(played)) {
          _showFlash(played == Doble.wildDraw ? '+2 · ${Doble.lightNames[g.color].toUpperCase()}' : 'COLOR: ${(wasDark ? Doble.darkNames : Doble.lightNames)[g.color].toUpperCase()}',
              _cols[g.color]);
          _audio.play('shake', volume: .6);
        } else {
          final k = Doble.kindOf(played);
          if (k == 9) _showFlash(wasDark ? '+5' : '+1', _cols[g.color]);
          if (k == 10) _showFlash('⇄ REVERSA', _cols[g.color]);
          if (k == 11) _showFlash(wasDark ? '⊘ ¡SALTEA A TODOS!' : '⊘ SALTEA', _cols[g.color]);
          if (k >= 9) _audio.play('whoosh', volume: .6);
        }
        if (g.lastVictim >= 0 && g.lastDrawCount > 0) {
          _bubbleSeat = g.lastVictim;
          _bubble = '+${g.lastDrawCount}';
          _bubbleAt = _tick;
          if (g.lastVictim == _mySeat) HapticFeedback.mediumImpact();
        } else if (!g.roundOver && g.hands[seat].length == 1) {
          _bubbleSeat = seat;
          _bubble = '¡ÚLTIMA!';
          _bubbleAt = _tick;
          _audio.play('crown', volume: .5);
        }
    }
    if (g.roundOver && m[0] == 0) {
      final mine = g.roundWinner == _mySeat;
      Future.delayed(const Duration(milliseconds: 400), () => _audio.play(mine ? 'good' : 'bad', volume: .8));
    }
    if (g.over) _finish();
  }

  void _finish() {
    if (_endShown) return;
    _endShown = true;
    final g = _g!;
    final won = g.winner != null && _seats[g.winner!] == _me;
    Future.delayed(const Duration(milliseconds: 800), () => _audio.play(won ? 'win' : 'lose'));
    if (won) _confetti++;
    if (_room != null && _host) {
      final w = g.winner == null ? 'empate' : _seats[g.winner!];
      _room!.record(w == _cpu ? 'empate' : w, {for (var s = 0; s < _seats.length; s++) if (_seats[s] != _cpu) _seats[s]: g.scores[s]});
    }
  }

  void _act(List<int> m) {
    final g = _g;
    if (g == null || _mySeat < 0 || !g.canMove(_mySeat, m)) return;
    HapticFeedback.selectionClick();
    if (_host) {
      _doMove(_mySeat, m);
      return;
    }
    final fb = g.flips;
    g.apply(_mySeat, m);
    _turnStart = DateTime.now();
    _after(_mySeat, m, fb);
    final n = g.history.length - 1;
    for (final ms in const [0, 600, 1800]) {
      Future.delayed(Duration(milliseconds: ms), () {
        if (_g == g) _room?.sendHost({'ev': 'mv', 'n': n, 'm': m});
      });
    }
    setState(() {});
  }

  Future<void> _tapCard(int c) async {
    final g = _g!;
    if (!g.canPlay(_mySeat, c) || g.turn != _mySeat) {
      HapticFeedback.lightImpact();
      return;
    }
    if (Doble.isWild(g.face(c))) {
      final col = await _pickColor();
      if (col == null) return;
      _act([0, c, col]);
    } else {
      _act([0, c, 0]);
    }
  }

  Future<int?> _pickColor() {
    final dark = _g!.darkSide;
    final names = dark ? Doble.darkNames : Doble.lightNames;
    return showModalBottomSheet<int>(
      context: context,
      backgroundColor: dark ? const Color(0xFF0F0A1A) : const Color(0xFFF8FAFC),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 26),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('Elegí el color', style: TextStyle(color: dark ? Colors.white : Colors.black87, fontSize: 20, fontWeight: FontWeight.w900)),
          const SizedBox(height: 14),
          Row(children: [
            for (var c = 0; c < 4; c++)
              Expanded(
                child: GestureDetector(
                  onTap: () => Navigator.pop(ctx, c),
                  child: Container(
                    margin: const EdgeInsets.symmetric(horizontal: 5),
                    height: 86,
                    decoration: BoxDecoration(
                      color: _cols[c],
                      borderRadius: BorderRadius.circular(18),
                      boxShadow: [BoxShadow(color: _cols[c].withValues(alpha: .6), blurRadius: 12)],
                    ),
                    alignment: Alignment.center,
                    child: Text(names[c], style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, shadows: [Shadow(blurRadius: 3)])),
                  ),
                ),
              ),
          ]),
        ]),
      ),
    );
  }

  // ---------------- red ----------------
  Future<void> _send() async {
    final room = _room, g = _g;
    if (room == null || !room.isHost || g == null) return;
    await room.send({'ev': 'st', ..._state(g), 'el': DateTime.now().difference(_turnStart).inMilliseconds});
  }

  void _onLive((String, Map<String, dynamic>) e) {
    final (src, d) = e;
    if (!mounted) return;
    if (_host) {
      if (d['ev'] == 'mv' && _g != null) {
        final g = _g!;
        final n = (d['n'] as num?)?.toInt() ?? -1;
        final m = [for (final x in d['m'] as List) (x as num).toInt()];
        final s = _seats.indexOf(src);
        final fb = g.flips;
        if (n == g.history.length && s >= 0 && g.apply(m[0] == -1 ? 0 : s, m)) {
          _turnStart = DateTime.now();
          _after(s, m, fb);
        }
        _send();
      }
      return;
    }
    if (d['ev'] != 'st' || src != _room!.host) return;
    final moves = d['moves'] as List? ?? const [];
    final seed = (d['seed'] as num).toInt();
    _clockSec = (d['clockS'] as num?)?.toInt() ?? 0;
    _turnStart = DateTime.now().subtract(Duration(milliseconds: (d['el'] as num?)?.toInt() ?? 0));
    final g = _g;
    if (g == null || g.seed != seed || moves.length != g.history.length) {
      final grew = g != null && g.seed == seed && moves.length == g.history.length + 1;
      final fb = g?.flips ?? 0;
      _seats = [for (final x in d['seats'] as List) '$x'];
      _g = _replay(d);
      if (g == null || g.seed != seed) {
        _endShown = false;
        _audio.play('start');
        _sizes = moves.isEmpty ? List.filled(_g!.players, 0) : null;
      }
      if (!grew) _drawFlights();
      if (grew) {
        _after(_g!.movers.last, [for (final x in moves.last as List) (x as num).toInt()], fb);
      } else if (_g!.over) {
        _finish();
      }
      setState(() {});
    }
  }

  Future<void> _again() async {
    if (widget.solo || _room == null) {
      _start();
      return;
    }
    final res = await createRoom('doble', _room!.others, rematchOf: widget.mid);
    if (res != null && mounted) openGame(context, res.$2, res.$1, replace: true);
  }

  // ---------------- pantalla ----------------
  @override
  Widget build(BuildContext context) {
    final g = _g;
    final dark = g?.darkSide ?? true;
    return Scaffold(
      extendBodyBehindAppBar: true,
      backgroundColor: dark ? const Color(0xFF0B0B14) : const Color(0xFFE5E7EB),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        foregroundColor: dark ? Colors.white : Colors.black87,
        elevation: 0,
        title: const Text('DOBLE CARA', style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: 4)),
        actions: [
          IconButton(
            iconSize: 28,
            onPressed: () async {
              await _audio.setMusic(!_audio.music);
              if (mounted) setState(() {});
            },
            icon: Icon(_audio.music ? Icons.music_note_rounded : Icons.music_off_rounded),
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: Stack(key: _stackKey, children: [
        // el tapete cambia con un fundido cuando se voltea
        Positioned.fill(
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 700),
            child: Image.asset(dark ? 'assets/doble/tapete_oscuro.webp' : 'assets/doble/tapete_claro.webp',
                key: ValueKey(dark), fit: BoxFit.cover, width: double.infinity, height: double.infinity),
          ),
        ),
        SafeArea(child: g == null ? (_host ? _setup() : _waiting()) : _playing(g)),
        if (g != null && _tick - _flashAt < 9) Positioned.fill(child: IgnorePointer(child: _flashBanner())),
        for (final f in List.of(_flying)) _flight(f),
        Positioned.fill(child: Confetti(shot: _confetti)),
      ]),
    );
  }

  Widget _flashBanner() => Center(
        child: TweenAnimationBuilder<double>(
          key: ValueKey('fl$_flashAt'),
          tween: Tween(begin: 0, end: 1),
          duration: const Duration(milliseconds: 650),
          curve: Curves.elasticOut,
          builder: (_, v, c) => Transform.scale(scale: .4 + .6 * v, child: c),
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 20),
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
            decoration: BoxDecoration(
              color: const Color(0xEE0B0B14),
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: _flashCol, width: 3),
              boxShadow: [BoxShadow(color: _flashCol.withValues(alpha: .7), blurRadius: 30, spreadRadius: 3)],
            ),
            child: Text(_flash, textAlign: TextAlign.center, style: TextStyle(color: _flashCol, fontSize: 30, fontWeight: FontWeight.w900, letterSpacing: 1.5)),
          ),
        ),
      );

  Widget _waiting() => Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const SizedBox(width: 44, height: 44, child: CircularProgressIndicator(color: Color(0xFFF0ABFC), strokeWidth: 4)),
          const SizedBox(height: 14),
          Text('${_room?.name(_room!.host) ?? ''} está mezclando', style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800)),
        ]),
      );

  Widget _chips(List<(int, String)> opts, int value, void Function(int) set) => Wrap(spacing: 8, runSpacing: 6, children: [
        for (final (v, label) in opts)
          ChoiceChip(label: Text(label, style: const TextStyle(fontWeight: FontWeight.w800)), selected: value == v, onSelected: (_) => setState(() => set(v))),
      ]);

  Widget _lbl(String t) => Padding(
        padding: const EdgeInsets.only(bottom: 6, left: 4, top: 14),
        child: Text(t, style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w900, letterSpacing: 2, fontSize: 12)),
      );

  Widget _setup() {
    final humans = _humans.length;
    return ListView(padding: const EdgeInsets.fromLTRB(24, 30, 24, 24), children: [
      SizedBox(
        height: 130,
        child: Stack(alignment: Alignment.center, children: [
          for (var k = 0; k < 4; k++)
            Transform.translate(
              offset: Offset((k - 1.5) * 36, 0),
              child: Transform.rotate(angle: (k - 1.5) * .14, child: DobleCard(face: k * 13 + [6, 9, 11, 12][k], dark: k.isOdd, w: 66)),
            ),
        ]),
      ),
      const SizedBox(height: 10),
      const Text('Cada carta tiene un lado claro y uno oscuro. Tirá del mismo color o número; con VOLTEAR se da vuelta todo y los castigos se ponen bravos.',
          textAlign: TextAlign.center, style: TextStyle(color: Colors.white)),
      _lbl('JUGADORES'),
      _chips([for (var n = max(2, humans); n <= 4; n++) (n, '$n')], max(_players, humans), (v) => _players = v),
      if (max(_players, humans) > humans) ...[
        _lbl('COMPU'),
        _chips(const [(0, '🙂 Fácil'), (1, '😐 Normal'), (2, '😈 Difícil')], _level, (v) => _level = v),
      ],
      _lbl('PARTIDA'),
      _chips(const [(0, 'Una mano'), (250, 'A 250 puntos'), (500, 'A 500 puntos')], _target, (v) => _target = v),
      _lbl('TIEMPO POR JUGADA'),
      _chips(const [(0, 'Sin límite'), (10, '⏱ 10 s'), (20, '⏱ 20 s'), (30, '⏱ 30 s')], _clockSec, (v) => _clockSec = v),
      const SizedBox(height: 22),
      if (_saved != null) ...[
        NeonButton(label: 'Seguir la partida guardada', icon: Icons.restore_rounded, color: const Color(0xFF38BDF8), onTap: _resume, height: 56),
        const SizedBox(height: 10),
      ],
      NeonButton(label: '¡A JUGAR!', icon: Icons.play_arrow_rounded, color: const Color(0xFFEC4899), onTap: _start, height: 62, loud: true),
    ]);
  }

  Widget _playing(Doble g) {
    final me = _mySeat;
    final others = [for (var k = 1; k < g.players; k++) (max(0, me) + k) % g.players];
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(6, 4, 6, 0),
        child: Row(children: [for (final s in others) Expanded(child: _rival(g, s))]),
      ),
      Expanded(child: g.roundOver ? _roundEnd(g) : _center(g)),
      if (me >= 0) _myHand(g, me),
      _bottomBar(g, me),
    ]);
  }

  Widget _rival(Doble g, int s) {
    final turn = !g.roundOver && g.turn == s;
    final hl = g.darkSide ? const Color(0xFFF0ABFC) : const Color(0xFF1D4ED8);
    final vis = [for (final c in g.hands[s]) if (!_hidden.contains(c)) c];
    final n = vis.length;
    final show = min(n, 8);
    return Stack(key: _seatKeys[s] ??= GlobalKey(), clipBehavior: Clip.none, children: [
      AnimatedContainer(
        duration: const Duration(milliseconds: 250),
        margin: const EdgeInsets.symmetric(horizontal: 3),
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          color: (g.darkSide ? Colors.black : Colors.white).withValues(alpha: .55),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: turn ? hl : Colors.white24, width: turn ? 2.5 : 1),
          boxShadow: turn ? [BoxShadow(color: hl.withValues(alpha: .5), blurRadius: 12)] : null,
        ),
        child: Column(children: [
          Text(_name(s), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: g.darkSide ? Colors.white : Colors.black87, fontWeight: FontWeight.w900)),
          const SizedBox(height: 3),
          // de los demás se ve el otro lado de sus cartas
          SizedBox(
            height: 40,
            child: Stack(alignment: Alignment.center, children: [
              for (var k = 0; k < show; k++)
                Transform.translate(
                  offset: Offset((k - (show - 1) / 2) * 8, 0),
                  child: Transform.rotate(angle: (k - (show - 1) / 2) * .07, child: DobleCard(face: g.backFace(vis[k]), dark: !g.darkSide, w: 24)),
                ),
            ]),
          ),
          Text('$n carta${n == 1 ? '' : 's'}${g.target > 0 ? ' · ${g.scores[s]}' : ''}',
              style: TextStyle(color: g.darkSide ? Colors.white70 : Colors.black54, fontWeight: FontWeight.w800, fontSize: 12)),
        ]),
      ),
      if (_bubbleSeat == s && _tick - _bubbleAt < 10) Positioned(right: 0, bottom: -12, child: _bubbleWidget()),
    ]);
  }

  Widget _bubbleWidget() => TweenAnimationBuilder<double>(
        key: ValueKey('bb$_bubbleAt'),
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 550),
        curve: Curves.elasticOut,
        builder: (_, v, c) => Transform.scale(scale: .3 + .7 * v, child: c),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(color: const Color(0xFFEF4444), borderRadius: BorderRadius.circular(14), border: Border.all(color: Colors.white, width: 2)),
          child: Text(_bubble, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 16)),
        ),
      );

  Widget _center(Doble g) {
    final me = _mySeat;
    final myTurn = me >= 0 && g.turn == me;
    final canDraw = myTurn && g.drawnCard < 0;
    const cw = 84.0;
    final col = _cols[g.color];
    return Center(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        // sentido de la ronda
        TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: g.dir.toDouble()),
          duration: const Duration(milliseconds: 500),
          builder: (_, v, __) => Transform.rotate(
            angle: _tick * .05 * g.dir,
            child: Icon(g.dir > 0 ? Icons.rotate_right_rounded : Icons.rotate_left_rounded, size: 34, color: col.withValues(alpha: .9)),
          ),
        ),
        const SizedBox(height: 6),
        // al voltear, el centro gira
        TweenAnimationBuilder<double>(
          key: ValueKey('flip${g.flips}'),
          tween: Tween(begin: g.flips == 0 ? 1 : 0, end: 1),
          duration: const Duration(milliseconds: 700),
          curve: Curves.easeInOutCubic,
          builder: (_, v, c) => Transform(
            alignment: Alignment.center,
            transform: Matrix4.identity()
              ..setEntry(3, 2, .0015)
              ..rotateY((1 - v) * pi),
            child: c,
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            // mazo: se ve el otro lado de la carta de arriba
            GestureDetector(
              key: _deckKey,
              onTap: canDraw ? () => _act([1]) : null,
              child: Column(children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 300),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(10),
                    boxShadow: canDraw ? [BoxShadow(color: col.withValues(alpha: .4 + .3 * sin(_tick * .7).abs()), blurRadius: 16, spreadRadius: 2)] : null,
                  ),
                  child: SizedBox(
                    width: cw + 6,
                    height: cw * 1.5 + 6,
                    child: Stack(children: [
                      if (g.deckTop >= 0)
                        for (var k = 0; k < 3; k++)
                          Positioned(left: k * 2.0, top: k * 2.0, child: DobleCard(face: g.backFace(g.deckTop), dark: !g.darkSide, w: cw)),
                    ]),
                  ),
                ),
                const SizedBox(height: 4),
                Text('Robar · ${g.deckLeft}', style: TextStyle(color: g.darkSide ? Colors.white70 : Colors.black54, fontWeight: FontWeight.w800, fontSize: 12)),
              ]),
            ),
            const SizedBox(width: 26),
            // pozo
            Column(children: [
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: col, width: 3),
                  boxShadow: [BoxShadow(color: col.withValues(alpha: .7), blurRadius: 18, spreadRadius: 1)],
                ),
                child: SizedBox(
                  width: cw,
                  height: cw * 1.5,
                  child: Stack(clipBehavior: Clip.none, children: [
                    if (g.pile.length > 1) Transform.rotate(angle: -.1, child: DobleCard(face: g.face(g.pile[g.pile.length - 2]), dark: g.darkSide, w: cw)),
                    TweenAnimationBuilder<double>(
                      key: ValueKey('top${g.history.length}_${g.top}'),
                      tween: Tween(begin: g.lastPlayed == g.top ? 0 : 1, end: 1),
                      duration: const Duration(milliseconds: 780),
                      curve: Curves.easeOutCubic,
                      builder: (_, v, c) => Transform.translate(
                        offset: Offset(0, (g.lastActor == _mySeat ? 240 : -220) * (1 - v) - sin(v * pi) * 26),
                        child: Transform.rotate(angle: (1 - v) * 1.4 + .04, child: Transform.scale(scale: 1 + .25 * (1 - v), child: c)),
                      ),
                      child: DobleCard(face: g.topFace, dark: g.darkSide, w: cw),
                    ),
                  ]),
                ),
              ),
              const SizedBox(height: 4),
              Text('Color: ${(g.darkSide ? Doble.darkNames : Doble.lightNames)[g.color]}', style: TextStyle(color: col, fontWeight: FontWeight.w900, fontSize: 13)),
            ]),
          ]),
        ),
        const SizedBox(height: 12),
        Text(
          myTurn
              ? (g.drawnCard >= 0 ? '👉 Podés tirar la que robaste o pasar' : (g.playable(me).isEmpty ? '👉 No tenés: robá una' : '👉 Te toca'))
              : 'Juega ${_name(g.turn)}…',
          style: TextStyle(color: myTurn ? col : (g.darkSide ? Colors.white70 : Colors.black54), fontWeight: FontWeight.w900, fontSize: 16, shadows: const [Shadow(blurRadius: 4)]),
        ),
        if (_clockSec > 0) Text('⏱ ${_left.ceil()} s', style: TextStyle(color: _left < 5 ? const Color(0xFFF87171) : (g.darkSide ? Colors.white : Colors.black87), fontWeight: FontWeight.w900)),
        if (me >= 0 && _bubbleSeat == me && _tick - _bubbleAt < 10) Padding(padding: const EdgeInsets.only(top: 6), child: _bubbleWidget()),
      ]),
    );
  }

  Widget _myHand(Doble g, int me) {
    final hand = [for (final c in g.hands[me]) if (!_hidden.contains(c)) c]
      ..sort((a, b) {
        final fa = g.face(a), fb = g.face(b);
        return fa - fb;
      });
    final myTurn = g.turn == me && !g.roundOver;
    return LayoutBuilder(key: _handKey, builder: (context, box) {
      final n = hand.length;
      final w = min(72.0, max(44.0, (box.maxWidth - 16) / max(1, n * .62 + .4)));
      final step = n <= 1 ? 0.0 : min(w * .82, (box.maxWidth - 16 - w) / (n - 1));
      final total = step * (n - 1) + w;
      // en abanico: las de los costados un poco más abajo e inclinadas
      final half = max(1.0, (n - 1) / 2);
      final turn = n <= 1 ? 0.0 : min(.07, .5 / (n - 1));
      return SizedBox(
        height: w * 1.5 + 40,
        child: Stack(clipBehavior: Clip.none, children: [
          for (var k = 0; k < n; k++)
            AnimatedPositioned(
              key: ValueKey('h${hand[k]}'),
              duration: const Duration(milliseconds: 300),
              curve: Curves.easeOutCubic,
              left: (box.maxWidth - total) / 2 + k * step,
              top: (myTurn && g.canPlay(me, hand[k]) ? 2 : 22) + (pow((k - (n - 1) / 2) / half, 2) * 14).toDouble(),
              child: Transform.rotate(
                angle: (k - (n - 1) / 2) * turn,
                origin: Offset(0, w * 1.3),
                child: SwipeCard(
                enabled: myTurn && g.canPlay(me, hand[k]),
                onPlay: () => _tapCard(hand[k]),
                onTap: () => _tapCard(hand[k]),
                child: TweenAnimationBuilder<double>(
                  key: ValueKey('in${hand[k]}_${g.round}_${g.flips}'),
                  tween: Tween(begin: 0, end: 1),
                  duration: const Duration(milliseconds: 500),
                  curve: Curves.easeOutBack,
                  builder: (_, v, c) => Transform(
                    alignment: Alignment.center,
                    transform: Matrix4.identity()
                      ..setEntry(3, 2, .0015)
                      ..rotateY((1 - v) * pi * (g.flips > 0 ? 1 : 0))
                      ..translateByDouble(0.0, g.flips > 0 ? 0.0 : -160 * (1 - v), 0.0, 1.0),
                    child: c,
                  ),
                  child: DobleCard(face: g.face(hand[k]), dark: g.darkSide, w: w, glow: myTurn && g.canPlay(me, hand[k]), dim: myTurn && !g.canPlay(me, hand[k])),
                ),
              ),
              ),
            ),
        ]),
      );
    });
  }

  Widget _roundEnd(Doble g) {
    final w = g.roundWinner ?? 0;
    final fg = g.darkSide ? Colors.white : Colors.black87;
    return Center(
      child: Container(
        margin: const EdgeInsets.all(20),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: (g.darkSide ? Colors.black : Colors.white).withValues(alpha: .8),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: _cols[g.color], width: 2),
        ),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(
            g.over ? (_seats[g.winner!] == _me ? '🏆 ¡Ganaste!' : '🏆 Ganó ${_name(g.winner!)}') : '${_name(w)} se quedó sin cartas',
            textAlign: TextAlign.center,
            style: TextStyle(color: fg, fontWeight: FontWeight.w900, fontSize: 24),
          ),
          const SizedBox(height: 6),
          Text('+${g.roundPoints} puntos con lo que les quedó a los demás', style: TextStyle(color: fg.withValues(alpha: .8))),
          if (g.target > 0) ...[
            const SizedBox(height: 10),
            for (var s = 0; s < g.players; s++)
              Text('${_name(s)}: ${g.scores[s]} / ${g.target}', style: TextStyle(color: fg, fontWeight: s == w ? FontWeight.w900 : FontWeight.w600)),
          ],
        ]),
      ),
    );
  }

  Widget _bottomBar(Doble g, int me) {
    Widget btn(String label, IconData icon, Color color, VoidCallback? onTap, {Color fg = Colors.white}) => Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: NeonButton(label: label, icon: icon, color: color, onTap: onTap, loud: color == const Color(0xFFEC4899), height: 56),
          ),
        );
    if (g.over) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(10, 4, 10, 14),
        child: Row(children: [
          if (_host) btn(widget.solo || _room == null ? 'Otra' : 'Revancha', Icons.replay_rounded, const Color(0xFFEC4899), _again),
          btn('Salir', Icons.logout_rounded, const Color(0xFF374151), () => Navigator.pop(context)),
        ]),
      );
    }
    if (g.roundOver) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(10, 4, 10, 14),
        child: Row(children: [btn('Siguiente mano', Icons.skip_next_rounded, const Color(0xFFEC4899), () => _act([-1]))]),
      );
    }
    final myTurn = me >= 0 && g.turn == me;
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 0, 10, 14),
      child: Row(children: [
        btn('Robar', Icons.add_card_rounded, const Color(0xFF1D4ED8), myTurn && g.drawnCard < 0 ? () => _act([1]) : null),
        btn('Pasar', Icons.redo_rounded, const Color(0xFF374151), myTurn && g.drawnCard >= 0 ? () => _act([3]) : null),
      ]),
    );
  }
}
