import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'game_fx.dart';
import 'game_page.dart';
import 'games.dart';
import 'live_room.dart';
import 'main.dart';
import 'solitaire.dart';

const _cpu = 'cpu';
const _ranks = ['A', '2', '3', '4', '5', '6', '7', '8', '9', '10', 'J', 'Q', 'K'];
const _cols = [Color(0xFF38BDF8), Color(0xFFEF4444), Color(0xFFFACC15), Color(0xFFA78BFA)];

/// Solitario: solo (clásico) o carrera de 2 a 4 con las mismas cartas para todos.
class SolitairePage extends StatefulWidget {
  final String peerId, mid;
  final bool solo;
  const SolitairePage({super.key, required this.peerId, required this.mid, this.solo = false});

  /// Pruebas: '' (elegir), '1' (solo a mitad), '4' (carrera a mitad).
  static String demo = '';

  @override
  State<SolitairePage> createState() => _SolitairePageState();
}

class _SolitairePageState extends State<SolitairePage> {
  final _audio = GameAudio.instance;
  final _rnd = Random();
  LiveRoom? _room;
  StreamSubscription? _sub;
  Timer? _timer;
  int _tick = 0;

  int _players = 1; // 1 = solo
  int _level = 1;
  int _limitMin = 10;
  List<String> _seats = [];
  Klondike? _g; // mi partida
  final Map<int, Klondike> _bots = {}; // partidas de la compu (las lleva quien arma)
  final Map<int, DateTime> _botNext = {};
  List<int> _prog = []; // cartas en las pilas de cada uno
  List<bool> _done = []; // terminó o se trabó
  DateTime? _startAt;
  bool _over = false, _endShown = false;
  int? _winner; // asiento; -1 = empate
  int _confetti = 0;
  int? _shake; // carta que no tiene lugar (tiembla)
  // arrastrar: de dónde sale, desde qué carta y cuánto se movió
  int _dragSrc = -1, _dragIdx = -1;
  Offset _dragDelta = Offset.zero, _dragAt = Offset.zero;
  final _tableKey = GlobalKey();
  List<int>? _hint; // jugada sugerida (se marca un rato)
  Timer? _hintTimer;
  int _hints = 0;
  ({double cw, double gap, double left0, double topY, double tabY})? _geo;
  Map<String, dynamic>? _saved;

  String get _me => appState.me.id;
  bool get _host => widget.solo || SolitairePage.demo.isNotEmpty || (_room?.isHost ?? true);
  List<String> get _humans => widget.solo || _room == null ? [_me] : _room!.players;
  int get _mySeat => _seats.indexOf(_me);
  bool get _race => _seats.length > 1;
  String _name(String id) => id == _cpu ? 'Compu' : (id == _me ? 'Vos' : (_room?.name(id) ?? 'Jugador'));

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
    final demo = SolitairePage.demo;
    if (demo.isNotEmpty) {
      _players = int.parse(demo);
      _seats = [_me, for (var k = 1; k < _players; k++) _cpu];
      final g = Klondike(11);
      final r = Random(2);
      for (var k = 0; k < 40; k++) {
        final m = g.cpu(r, level: 2);
        if (m == null) break;
        g.apply(m);
      }
      _g = g;
      _prog = [g.progress, for (var k = 1; k < _players; k++) 3 + 4 * k];
      _done = List.filled(_players, false);
      _startAt = DateTime.now().subtract(const Duration(seconds: 95));
      if (_players == 1) _hint = g.cpu(Random(1), level: 2) ?? [0];
      return;
    }
    if (!widget.solo) {
      final g = _game;
      if (g != null) {
        _room = LiveRoom.of(g, widget.mid, _me)..start();
        _sub = _room!.stream.listen(_onLive);
        _players = max(2, _room!.players.length);
      }
    } else {
      _loadSave();
    }
    _timer = Timer.periodic(const Duration(milliseconds: 250), (_) => _loop());
  }

  @override
  void dispose() {
    _save();
    _timer?.cancel();
    _hintTimer?.cancel();
    _sub?.cancel();
    _room?.dispose();
    _audio.stopMusic();
    super.dispose();
  }

  // ---------------- guardar (solo) ----------------
  Future<void> _loadSave() async {
    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.getString('soli_solo');
      if (raw == null) return;
      final j = jsonDecode(raw) as Map<String, dynamic>;
      final g = Klondike.replay((j['seed'] as num).toInt(), j['moves'] as List);
      if (g.won || g.history.isEmpty) return;
      if (mounted && _g == null) setState(() => _saved = j);
    } catch (_) {}
  }

  Future<void> _save() async {
    final g = _g;
    if (!widget.solo || _race || g == null || SolitairePage.demo.isNotEmpty) return;
    try {
      final p = await SharedPreferences.getInstance();
      if (g.won) {
        await p.remove('soli_solo');
      } else {
        await p.setString('soli_solo', jsonEncode({'seed': g.seed, 'moves': g.history, 'secs': _secs}));
      }
    } catch (_) {}
  }

  void _resume() {
    final j = _saved!;
    setState(() {
      _seats = [_me];
      _g = Klondike.replay((j['seed'] as num).toInt(), j['moves'] as List);
      _prog = [_g!.progress];
      _done = [false];
      _startAt = DateTime.now().subtract(Duration(seconds: (j['secs'] as num?)?.toInt() ?? 0));
      _saved = null;
      _over = _endShown = false;
    });
    _audio.play('start');
  }

  int get _secs => _startAt == null ? 0 : DateTime.now().difference(_startAt!).inSeconds;

  // ---------------- partida ----------------
  void _start() {
    final humans = _humans;
    final n = max(_players, humans.length);
    final seats = List.filled(n, _cpu);
    for (var k = 0; k < humans.length && k < n; k++) {
      seats[k] = humans[k];
    }
    final seed = _rnd.nextInt(1 << 30);
    setState(() {
      _seats = seats;
      _g = Klondike(seed);
      _bots.clear();
      for (var s = 0; s < n; s++) {
        if (seats[s] == _cpu) {
          _bots[s] = Klondike(seed);
          _botNext[s] = DateTime.now().add(Duration(milliseconds: 1500 + _rnd.nextInt(1500)));
        }
      }
      _prog = List.filled(n, 0);
      _done = List.filled(n, false);
      _startAt = DateTime.now();
      _over = _endShown = false;
      _winner = null;
      _saved = null;
      _hints = 0;
      _hint = null;
    });
    _audio.play('start');
    _send();
  }

  Duration get _botPace => Duration(milliseconds: const [2600, 1700, 1100][_level]);

  void _loop() {
    if (!mounted) return;
    _tick++;
    final g = _g;
    if (g == null) return;
    if (_host && _race && !_over) {
      // la compu juega su propia partida
      final now = DateTime.now();
      for (final e in _bots.entries) {
        final s = e.key, b = e.value;
        if (_done[s] || now.isBefore(_botNext[s]!)) continue;
        final m = b.cpu(_rnd, level: _level);
        if (m == null) {
          _done[s] = true;
        } else {
          b.apply(m);
          _prog[s] = b.progress;
          if (b.won) _done[s] = true;
        }
        _botNext[s] = now.add(_botPace + Duration(milliseconds: _rnd.nextInt(600)));
      }
      _checkEnd();
      if (_tick % 4 == 0) _send();
    }
    setState(() {});
  }

  void _checkEnd() {
    if (_over) return;
    final timeUp = _race && _secs >= _limitMin * 60;
    final winnerNow = _prog.indexWhere((p) => p >= 52);
    if (winnerNow >= 0 || timeUp || _done.every((d) => d)) {
      _over = true;
      if (winnerNow >= 0) {
        _winner = winnerNow;
      } else {
        final top = _prog.reduce(max);
        final who = [for (var s = 0; s < _prog.length; s++) if (_prog[s] == top) s];
        _winner = who.length == 1 ? who.first : -1;
      }
      _finish();
      _send();
    }
  }

  void _finish() {
    if (_endShown) return;
    _endShown = true;
    final won = _race ? (_winner != null && _winner! >= 0 && _seats[_winner!] == _me) : (_g?.won ?? false);
    Future.delayed(const Duration(milliseconds: 400), () => _audio.play(won ? 'win' : (_winner == -1 ? 'draw' : 'lose')));
    if (won) _confetti++;
    if (_room != null && _host) {
      final w = _winner == null || _winner! < 0 ? 'empate' : _seats[_winner!];
      _room!.record(w == _cpu ? 'empate' : w, {for (var s = 0; s < _seats.length; s++) if (_seats[s] != _cpu) _seats[s]: _prog[s]});
    }
    if (!_race) _save();
  }

  // ---------------- jugar ----------------
  /// Pista: marca una jugada posible (la carta que se mueve y adónde).
  void _showHint() {
    final g = _g;
    if (g == null || _race) return;
    var m = g.cpu(Random(), level: 2);
    if (m == null && (g.stock.isNotEmpty || g.discard.isNotEmpty)) m = [0];
    _hintTimer?.cancel();
    if (m == null) {
      setState(() => _hint = null);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(behavior: SnackBarBehavior.floating, content: Text('No encuentro más jugadas útiles. Probá deshacer unas cuantas.')));
      return;
    }
    HapticFeedback.selectionClick();
    _audio.play('tap', volume: .5);
    setState(() {
      _hint = m;
      _hints++;
    });
    _hintTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _hint = null);
    });
  }

  void _play(List<int> m) {
    _hint = null;
    final g = _g!;
    if (_over || (_mySeat >= 0 && _done[_mySeat])) return;
    final before = g.progress;
    if (!g.apply(m)) return;
    if (g.progress > before) {
      _audio.play('place', volume: .7);
    } else {
      _audio.play('tap', volume: .5);
    }
    _report();
    if (g.won) {
      if (!_race) {
        _over = true;
        _winner = 0;
        _finish();
      }
    }
    _save();
    setState(() {});
  }

  void _report() {
    final g = _g!;
    final s = _mySeat;
    if (s < 0) return;
    _prog[s] = g.progress;
    if (g.won) _done[s] = true;
    if (_host) {
      if (_race) _checkEnd();
      _send();
    } else {
      _room?.sendHost({'ev': 'pr', 'p': g.progress, 'd': _done[s]});
    }
  }

  void _tapCard(int src, int idx) {
    final g = _g!;
    final m = g.autoMove(src, idx);
    if (m == null) {
      HapticFeedback.lightImpact();
      setState(() => _shake = g.cardAt(src, idx));
      Future.delayed(const Duration(milliseconds: 350), () {
        if (mounted) setState(() => _shake = null);
      });
      return;
    }
    HapticFeedback.selectionClick();
    _play(m);
  }

  /// Soltar las cartas arrastradas: van a la columna o pila que quedó debajo del dedo.
  void _drop() {
    final g = _g, geo = _geo, src = _dragSrc, idx = _dragIdx;
    final box = _tableKey.currentContext?.findRenderObject() as RenderBox?;
    setState(() {
      _dragSrc = -1;
      _dragDelta = Offset.zero;
    });
    if (g == null || geo == null || box == null || src < 0) return;
    final p = box.globalToLocal(_dragAt);
    final step = geo.cw + geo.gap;
    final col = ((p.dx - geo.left0) / step).floor().clamp(0, 6);
    final int dst;
    if (p.dy < geo.tabY - geo.gap) {
      if (col < 3) return; // arriba a la izquierda están el mazo y el descarte
      dst = Klondike.found0 + col - 3;
    } else {
      dst = col;
    }
    // a la pila se sube la del palo que corresponde aunque se suelte en otra
    final card = g.cardAt(src, idx);
    final target = dst >= Klondike.found0 && card != null ? Klondike.found0 + Klondike.suit(card) : dst;
    final m = [1, src, idx, target];
    if (dst == src || !g.valid(m)) {
      if (dst != src) HapticFeedback.lightImpact();
      return;
    }
    HapticFeedback.selectionClick();
    _play(m);
  }

  Future<void> _autoUp() async {
    for (var k = 0; k < 60 && mounted; k++) {
      final m = _g?.nextToFoundation();
      if (m == null) break;
      _play(m);
      await Future.delayed(const Duration(milliseconds: 160));
    }
  }

  void _giveUp() {
    final s = _mySeat;
    if (s < 0) return;
    setState(() => _done[s] = true);
    _report();
  }

  void _undo() {
    final g = _g;
    if (g == null || g.history.isEmpty || _race || _over) return;
    setState(() => _g = Klondike.replay(g.seed, g.history.sublist(0, g.history.length - 1)));
    _audio.play('tap', volume: .5);
    _save();
  }

  // ---------------- red ----------------
  Future<void> _send() async {
    final room = _room, g = _g;
    if (room == null || !room.isHost || g == null) return;
    await room.send({
      'ev': 'st',
      'seed': g.seed,
      'seats': _seats,
      'prog': _prog,
      'done': _done,
      'lim': _limitMin,
      'el': _secs,
      'over': _over,
      'win': _winner,
    });
  }

  void _onLive((String, Map<String, dynamic>) e) {
    final (src, d) = e;
    if (!mounted) return;
    if (_host) {
      if (d['ev'] == 'pr' && _g != null) {
        final s = _seats.indexOf(src);
        if (s < 0 || _over) return;
        _prog[s] = (d['p'] as num).toInt();
        _done[s] = d['d'] == true || _prog[s] >= 52;
        _checkEnd();
        _send();
      }
      return;
    }
    if (d['ev'] != 'st' || src != _room!.host) return;
    final seed = (d['seed'] as num).toInt();
    if (_g == null || _g!.seed != seed) {
      _g = Klondike(seed);
      _endShown = false;
      _audio.play('start');
    }
    _seats = [for (final x in d['seats'] as List) '$x'];
    final mine = _mySeat;
    _prog = [for (final x in d['prog'] as List) (x as num).toInt()];
    _done = [for (final x in d['done'] as List) x == true];
    if (mine >= 0) {
      _prog[mine] = _g!.progress; // lo mío lo sé mejor yo
    }
    _limitMin = (d['lim'] as num?)?.toInt() ?? 10;
    _startAt = DateTime.now().subtract(Duration(seconds: (d['el'] as num?)?.toInt() ?? 0));
    final wasOver = _over;
    _over = d['over'] == true;
    _winner = (d['win'] as num?)?.toInt();
    if (_over && !wasOver) _finish();
    setState(() {});
  }

  Future<void> _again() async {
    if (widget.solo || _room == null) {
      _start();
      return;
    }
    final res = await createRoom('soli', _room!.others, rematchOf: widget.mid);
    if (res != null && mounted) openGame(context, res.$2, res.$1, replace: true);
  }

  // ---------------- pantalla ----------------
  @override
  Widget build(BuildContext context) {
    final g = _g;
    return Scaffold(
      extendBodyBehindAppBar: true,
      backgroundColor: const Color(0xFF06331F),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        foregroundColor: Colors.white,
        elevation: 0,
        title: const Text('SOLITARIO', style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: 3)),
        actions: [
          IconButton(
            iconSize: 28,
            onPressed: () async {
              await _audio.setMusic(!_audio.music);
              setState(() {});
            },
            icon: Icon(_audio.music ? Icons.music_note_rounded : Icons.music_off_rounded),
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: GameBackdrop(
        colors: const [Color(0xFF06331F), Color(0xFF0E7A4F), Color(0xFF0B5D3B)],
        child: Stack(children: [
          // paño de mesa: centro más claro y bordes en sombra
          const Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    radius: 1.05,
                    colors: [Color(0x2234D399), Color(0x00000000), Color(0x88000000)],
                    stops: [0, .55, 1],
                  ),
                ),
              ),
            ),
          ),
          SafeArea(child: g == null ? (_host ? _setup() : _waiting()) : _playing(g)),
          Positioned.fill(child: Confetti(shot: _confetti)),
        ]),
      ),
    );
  }

  Widget _waiting() => Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const SizedBox(width: 44, height: 44, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 4)),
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
    if (humans > 1 && _players < humans) _players = humans;
    return ListView(padding: const EdgeInsets.all(16), children: [
      const Center(child: Text('🂡 🂮 🃁', style: TextStyle(fontSize: 54, color: Colors.white))),
      const SizedBox(height: 8),
      Text(
        _players == 1
            ? 'El solitario de siempre: ordená las cartas en las cuatro pilas, del As al Rey. Tocá una carta y va sola adonde puede ir, o arrastrala adonde quieras.'
            : 'Carrera: todos reciben las mismas cartas. Gana quien sube más cartas a las pilas antes de que se termine el tiempo (o el primero que las sube todas).',
        textAlign: TextAlign.center,
        style: const TextStyle(color: Colors.white70),
      ),
      _lbl('JUGADORES'),
      _chips([if (humans == 1) (1, 'Solo'), for (var n = max(2, humans); n <= 4; n++) (n, '$n en carrera')], _players, (v) => _players = v),
      if (_players > 1) ...[
        _lbl('TIEMPO'),
        _chips(const [(5, '⏱ 5 min'), (10, '⏱ 10 min'), (15, '⏱ 15 min')], _limitMin, (v) => _limitMin = v),
        if (_players > humans) ...[
          _lbl('COMPU (${_players - humans})'),
          _chips(const [(0, '🙂 Fácil'), (1, '😐 Normal'), (2, '😈 Difícil')], _level, (v) => _level = v),
        ],
      ],
      const SizedBox(height: 22),
      if (_saved != null && _players == 1) ...[
        SizedBox(
          height: 56,
          child: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(foregroundColor: Colors.white, side: const BorderSide(color: Color(0xFFFDE68A), width: 2), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22))),
            onPressed: _resume,
            icon: const Icon(Icons.restore_rounded),
            label: const Text('Seguir la partida guardada', style: TextStyle(fontWeight: FontWeight.w900)),
          ),
        ),
        const SizedBox(height: 10),
      ],
      SizedBox(
        height: 62,
        child: FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: const Color(0xFFFDE68A), foregroundColor: Colors.black, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22))),
          onPressed: _start,
          icon: const Icon(Icons.play_arrow_rounded, size: 32),
          label: const Text('¡JUGAR!', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900, letterSpacing: 2)),
        ),
      ),
    ]);
  }

  String _fmt(int s) => '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';

  Widget _playing(Klondike g) {
    final me = _mySeat;
    final myDone = me >= 0 && _done.length > me && _done[me];
    final String status;
    if (_race) {
      final left = max(0, _limitMin * 60 - _secs);
      status = _over
          ? (_winner == null || _winner! < 0 ? '🤝 Empate' : (_seats[_winner!] == _me ? '🏆 ¡Ganaste!' : '🏆 Ganó ${_name(_seats[_winner!])}'))
          : (myDone ? 'Terminaste con ${g.progress} cartas · esperá a los demás' : '⏱ ${_fmt(left)} · ${g.progress} de 52');
    } else {
      status = g.won
          ? '🏆 ¡Lo terminaste en ${_fmt(_secs)}${_hints > 0 ? ' con $_hints pistas' : ''}!'
          : '⏱ ${_fmt(_secs)} · ${g.history.length} jugadas · ${g.progress} de 52';
    }
    return Column(children: [
      if (_race)
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 2, 12, 4),
          child: Column(children: [for (var s = 0; s < _seats.length; s++) _bar(s)]),
        ),
      Container(
        margin: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        decoration: BoxDecoration(color: Colors.white.withValues(alpha: .12), borderRadius: BorderRadius.circular(14)),
        child: Text(status, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 15)),
      ),
      Expanded(child: LayoutBuilder(builder: (context, box) => _table(g, box.maxWidth, box.maxHeight, locked: _over || myDone))),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 2, 16, 10),
        child: _over || g.won
            ? Row(children: [
                if (_host)
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(minimumSize: const Size(0, 56), backgroundColor: const Color(0xFFFDE68A), foregroundColor: Colors.black),
                      onPressed: _again,
                      icon: const Icon(Icons.replay_rounded),
                      label: Text(widget.solo || _room == null ? 'Otra' : 'Revancha', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 17)),
                    ),
                  ),
                if (_host) const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(minimumSize: const Size(0, 56), foregroundColor: Colors.white),
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded),
                    label: const Text('Salir', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 17)),
                  ),
                ),
              ])
            : Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                if (!_race) _roundBtn(Icons.lightbulb_rounded, 'Pista: te marco una jugada posible', _showHint),
                _roundBtn(Icons.keyboard_double_arrow_up_rounded, 'Subir a las pilas todo lo que se pueda', g.nextToFoundation() == null ? null : _autoUp),
                if (!_race) _roundBtn(Icons.undo_rounded, 'Deshacer', g.history.isEmpty ? null : _undo),
                if (_race && !myDone) _roundBtn(Icons.flag_rounded, 'Me trabé: terminar con lo que tengo', _giveUp),
              ]),
      ),
    ]);
  }

  Widget _roundBtn(IconData icon, String tip, VoidCallback? onTap) => Tooltip(
        message: tip,
        child: IconButton.filled(
          iconSize: 30,
          style: IconButton.styleFrom(
            minimumSize: const Size(60, 56),
            backgroundColor: Colors.white.withValues(alpha: .18),
            foregroundColor: Colors.white,
            disabledBackgroundColor: Colors.white.withValues(alpha: .06),
            disabledForegroundColor: Colors.white30,
          ),
          onPressed: onTap,
          icon: Icon(icon),
        ),
      );

  Widget _bar(int s) {
    final p = _prog.length > s ? _prog[s] : 0;
    final d = _done.length > s && _done[s];
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(children: [
        SizedBox(
          width: 74,
          child: Text(_name(_seats[s]), overflow: TextOverflow.ellipsis, style: TextStyle(color: _cols[s], fontWeight: FontWeight.w900, fontSize: 13)),
        ),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(value: p / 52, minHeight: 10, color: _cols[s], backgroundColor: Colors.white12),
          ),
        ),
        SizedBox(width: 52, child: Text(' $p${d ? ' ✓' : ''}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 13))),
      ]),
    );
  }

  /// La mesa: mazo, descarte, las 4 pilas y las 7 columnas. Cada carta tiene su lugar y se
  /// desliza cuando cambia (AnimatedPositioned con la carta como clave).
  Widget _table(Klondike g, double w, double h, {bool locked = false}) {
    const gap = 5.0;
    final cw = min((w - gap * 8) / 7, (h - gap * 3) / 5.2);
    final ch = cw * 1.42;
    final left0 = (w - (cw * 7 + gap * 6)) / 2;
    double x(int col) => left0 + col * (cw + gap);
    final topY = gap, tabY = gap * 2 + ch + 6;
    _geo = (cw: cw, gap: gap, left0: left0, topY: topY, tabY: tabY);
    final children = <Widget>[], dragged = <Widget>[];
    // lugares vacíos
    Widget slot(double l, double t, {int suit = -1, VoidCallback? onTap, IconData? icon}) => Positioned(
          left: l,
          top: t,
          width: cw,
          height: ch,
          child: GestureDetector(
            onTap: locked ? null : onTap,
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(cw * .12),
                border: Border.all(color: const Color(0x66FDE68A), width: 1.5),
                color: Colors.black.withValues(alpha: .18),
              ),
              alignment: Alignment.center,
              child: icon != null
                  ? Icon(icon, color: const Color(0x99FDE68A), size: cw * .5)
                  : suit >= 0
                      ? SizedBox(width: cw * .45, height: cw * .45, child: CustomPaint(painter: _SuitPainter(suit, const Color(0x66FDE68A))))
                      : null,
            ),
          ),
        );
    children.add(slot(x(0), topY, icon: Icons.refresh_rounded, onTap: () => _play([0])));
    children.add(slot(x(1), topY));
    for (var f = 0; f < 4; f++) {
      children.add(slot(x(3 + f), topY, suit: f));
    }
    for (var c = 0; c < 7; c++) {
      children.add(slot(x(c), tabY));
    }
    // cartas
    void card(int id, double l, double t, bool up, {VoidCallback? onTap, int src = -1, int idx = -1}) {
      final inDrag = _dragSrc >= 0 && src == _dragSrc && (src < 7 ? idx >= _dragIdx : idx == _dragIdx);
      final hn = _hint;
      final glow = hn != null && (hn[0] == 0 ? (!up && src < 0 && t == topY && l == x(0)) : (src == hn[1] && (src < 7 ? idx >= hn[2] : idx == hn[2])));
      final canDrag = !locked && up && src >= 0;
      (inDrag ? dragged : children).add(AnimatedPositioned(
        key: ValueKey('c$id'),
        duration: inDrag ? Duration.zero : const Duration(milliseconds: 230),
        curve: Curves.easeOutCubic,
        left: l + (_shake == id ? sin(_tick * 3.0) * 4 : 0) + (inDrag ? _dragDelta.dx : 0),
        top: t + (inDrag ? _dragDelta.dy : 0),
        width: cw,
        height: ch,
        child: GestureDetector(
          onTap: locked ? null : onTap,
          onPanStart: canDrag
              ? (d) => setState(() {
                    _dragSrc = src;
                    _dragIdx = idx;
                    _dragDelta = Offset.zero;
                    _dragAt = d.globalPosition;
                  })
              : null,
          onPanUpdate: canDrag
              ? (d) => setState(() {
                    _dragDelta += d.delta;
                    _dragAt = d.globalPosition;
                  })
              : null,
          onPanEnd: canDrag ? (_) => _drop() : null,
          onPanCancel: canDrag ? () => setState(() => _dragSrc = -1) : null,
          child: AnimatedScale(
            scale: inDrag ? 1.06 : (glow ? 1.04 + .02 * sin(_tick * .8) : 1),
            duration: const Duration(milliseconds: 120),
            child: glow
                ? DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(cw * .12),
                      boxShadow: const [BoxShadow(color: Color(0xCCFACC15), blurRadius: 14, spreadRadius: 3)],
                    ),
                    child: DecoratedBox(
                      position: DecorationPosition.foreground,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(cw * .12),
                        border: Border.all(color: const Color(0xFFFACC15), width: 3),
                      ),
                      child: _Card(id: id, up: up, w: cw),
                    ),
                  )
                : _Card(id: id, up: up, w: cw),
          ),
        ),
      ));
    }

    // el mazo (boca abajo) — se dibuja una sola carta de lomo
    if (g.stock.isNotEmpty) {
      card(g.stock.last, x(0), topY, false, onTap: () => _play([0]));
    }
    // descarte: las tres últimas un poco abiertas
    final wst = g.discard;
    for (var k = max(0, wst.length - 3); k < wst.length; k++) {
      final off = (k - max(0, wst.length - 3)) * cw * .22;
      card(wst[k], x(1) + off, topY, true, onTap: k == wst.length - 1 ? () => _tapCard(Klondike.waste, k) : null, src: k == wst.length - 1 ? Klondike.waste : -1, idx: k);
    }
    for (var f = 0; f < 4; f++) {
      final pile = g.found[f];
      for (var k = max(0, pile.length - 2); k < pile.length; k++) {
        card(pile[k], x(3 + f), topY, true, onTap: k == pile.length - 1 ? () => _tapCard(Klondike.found0 + f, k) : null, src: k == pile.length - 1 ? Klondike.found0 + f : -1, idx: k);
      }
    }
    final lastY = List.filled(7, tabY);
    for (var c = 0; c < 7; c++) {
      final col = g.tab[c];
      // espacio entre cartas: se aprieta si la columna es muy larga
      final down = g.down[c], upN = col.length - down;
      final avail = h - tabY - ch - gap;
      var dStep = ch * .14, uStep = ch * .3;
      final need = down * dStep + max(0, upN - 1) * uStep;
      if (need > avail && need > 0) {
        final k = avail / need;
        dStep *= k;
        uStep *= k;
      }
      var y = tabY;
      for (var i = 0; i < col.length; i++) {
        final up = i >= down;
        card(col[i], x(c), y, up, onTap: up ? () => _tapCard(c, i) : null, src: c, idx: i);
        lastY[c] = y;
        y += up ? uStep : dStep;
      }
    }
    // adónde va la carta de la pista (o el mazo, si conviene robar)
    final hm = _hint;
    if (hm != null) {
      final Offset at;
      if (hm[0] == 0) {
        at = Offset(x(0), topY);
      } else if (hm[3] >= Klondike.found0) {
        at = Offset(x(3 + hm[3] - Klondike.found0), topY);
      } else {
        final d = hm[3];
        at = Offset(x(d), g.tab[d].isEmpty ? tabY : lastY[d] + ch * .3);
      }
      final beat = .5 + .5 * sin(_tick * .8);
      dragged.add(Positioned(
        left: at.dx - 3,
        top: at.dy - 3,
        width: cw + 6,
        height: ch + 6,
        child: IgnorePointer(
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(cw * .14),
              border: Border.all(color: const Color(0xFFFACC15).withValues(alpha: .5 + .5 * beat), width: 3),
              color: const Color(0xFFFACC15).withValues(alpha: .12 + .1 * beat),
            ),
            alignment: Alignment.center,
            child: Icon(hm[0] == 0 ? Icons.touch_app_rounded : Icons.south_rounded, color: const Color(0xFFFACC15), size: cw * .5),
          ),
        ),
      ));
    }
    return Stack(key: _tableKey, clipBehavior: Clip.none, children: [...children, ...dragged]);
  }
}

class _Card extends StatelessWidget {
  final int id;
  final bool up;
  final double w;
  const _Card({required this.id, required this.up, required this.w});

  static const _gold = Color(0xFFD4AF37);

  @override
  Widget build(BuildContext context) {
    final r = BorderRadius.circular(w * .12);
    const shadow = [BoxShadow(color: Color(0x55000000), blurRadius: 4, offset: Offset(0, 2))];
    if (!up) {
      // dorso: bordó con marco dorado y trama
      return Container(
        decoration: BoxDecoration(
          borderRadius: r,
          gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF9F1239), Color(0xFF4C0519)]),
          border: Border.all(color: Colors.white, width: 1.2),
          boxShadow: shadow,
        ),
        child: ClipRRect(borderRadius: r, child: CustomPaint(painter: _BackPainter())),
      );
    }
    final red = Klondike.red(id);
    final color = red ? const Color(0xFFC81E1E) : const Color(0xFF0F172A);
    final n = Klondike.rank(id), suit = Klondike.suit(id);
    final rank = _ranks[n];
    Widget index() => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.center, children: [
          Text(rank, style: TextStyle(color: color, fontWeight: FontWeight.w900, fontSize: w * .27, height: 1, letterSpacing: -1)),
          SizedBox(width: w * .17, height: w * .17, child: CustomPaint(painter: _SuitPainter(suit, color))),
        ]);
    final Widget center;
    if (n >= 10) {
      // J, Q, K: un recuadro con marco dorado, la letra y una coronita
      center = Container(
        width: w * .56,
        height: w * .7,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(w * .08),
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: red ? const [Color(0xFFFEE2E2), Color(0xFFFCA5A5)] : const [Color(0xFFE0E7FF), Color(0xFFA5B4FC)],
          ),
          border: Border.all(color: _gold, width: 1.5),
        ),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          SizedBox(width: w * .26, height: w * .16, child: CustomPaint(painter: _CrownPainter(n == 12 ? _gold : (n == 11 ? const Color(0xFFE879F9) : const Color(0xFF38BDF8))))),
          Text(rank, style: TextStyle(color: color, fontWeight: FontWeight.w900, fontSize: w * .3, height: 1.05)),
        ]),
      );
    } else {
      final big = n == 0 ? .58 : .44;
      center = SizedBox(width: w * big, height: w * big, child: CustomPaint(painter: _SuitPainter(suit, color)));
    }
    return Container(
      decoration: BoxDecoration(
        borderRadius: r,
        gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFFFFFEFA), Color(0xFFF1EBDD)]),
        border: Border.all(color: const Color(0x33000000)),
        boxShadow: shadow,
      ),
      padding: EdgeInsets.all(w * .045),
      child: Stack(children: [
        Positioned(left: 0, top: 0, child: index()),
        Align(alignment: const Alignment(.15, .45), child: center),
        Positioned(right: 0, bottom: 0, child: RotatedBox(quarterTurns: 2, child: index())),
      ]),
    );
  }
}

/// Trama del dorso: rombos dorados y un medallón en el medio.
class _BackPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    const gold = Color(0xFFD4AF37);
    final inset = size.width * .09;
    final inner = Rect.fromLTRB(inset, inset, size.width - inset, size.height - inset);
    final line = Paint()
      ..color = gold.withValues(alpha: .35)
      ..strokeWidth = 1;
    canvas.save();
    canvas.clipRect(inner);
    final step = size.width * .16;
    for (var x = -size.height; x < size.width + size.height; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x + size.height, size.height), line);
      canvas.drawLine(Offset(x + size.height, 0), Offset(x, size.height), line);
    }
    canvas.restore();
    canvas.drawRRect(
        RRect.fromRectAndRadius(inner, Radius.circular(size.width * .06)),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = gold);
    final c = size.center(Offset.zero);
    canvas.drawCircle(c, size.width * .2, Paint()..color = const Color(0xFF7F1D1D));
    canvas.drawCircle(c, size.width * .2, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..color = gold);
    canvas.drawCircle(c, size.width * .07, Paint()..color = gold);
  }

  @override
  bool shouldRepaint(_BackPainter old) => false;
}

/// Coronita para las figuras.
class _CrownPainter extends CustomPainter {
  final Color color;
  _CrownPainter(this.color);
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final p = Path()
      ..moveTo(0, h)
      ..lineTo(0, h * .25)
      ..lineTo(w * .27, h * .6)
      ..lineTo(w * .5, 0)
      ..lineTo(w * .73, h * .6)
      ..lineTo(w, h * .25)
      ..lineTo(w, h)
      ..close();
    canvas.drawPath(p, Paint()..color = color);
    canvas.drawPath(p, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = const Color(0xFF78350F));
  }

  @override
  bool shouldRepaint(_CrownPainter old) => old.color != color;
}

/// Palo dibujado (no depende de que la letra tenga ♠♥♦♣).
class _SuitPainter extends CustomPainter {
  final int suit;
  final Color color;
  _SuitPainter(this.suit, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width, size.height);
    final p = Paint()..color = color;
    switch (suit) {
      case 1: // corazón
        canvas.drawPath(
            Path()
              ..moveTo(.5, .92)
              ..cubicTo(.2, .7, 0, .5, 0, .3)
              ..cubicTo(0, .12, .14, 0, .28, 0)
              ..cubicTo(.4, 0, .48, .08, .5, .18)
              ..cubicTo(.52, .08, .6, 0, .72, 0)
              ..cubicTo(.86, 0, 1, .12, 1, .3)
              ..cubicTo(1, .5, .8, .7, .5, .92)
              ..close(),
            p);
      case 2: // diamante
        canvas.drawPath(
            Path()
              ..moveTo(.5, 0)
              ..lineTo(.88, .5)
              ..lineTo(.5, 1)
              ..lineTo(.12, .5)
              ..close(),
            p);
      case 3: // trébol
        canvas.drawCircle(const Offset(.5, .27), .22, p);
        canvas.drawCircle(const Offset(.26, .58), .22, p);
        canvas.drawCircle(const Offset(.74, .58), .22, p);
        canvas.drawPath(
            Path()
              ..moveTo(.45, .5)
              ..lineTo(.36, 1)
              ..lineTo(.64, 1)
              ..lineTo(.55, .5)
              ..close(),
            p);
      default: // pica
        canvas.drawPath(
            Path()
              ..moveTo(.5, 0)
              ..cubicTo(.8, .25, 1, .42, 1, .6)
              ..cubicTo(1, .76, .88, .86, .74, .86)
              ..cubicTo(.64, .86, .56, .8, .53, .74)
              ..lineTo(.6, 1)
              ..lineTo(.4, 1)
              ..lineTo(.47, .74)
              ..cubicTo(.44, .8, .36, .86, .26, .86)
              ..cubicTo(.12, .86, 0, .76, 0, .6)
              ..cubicTo(0, .42, .2, .25, .5, 0)
              ..close(),
            p);
    }
  }

  @override
  bool shouldRepaint(_SuitPainter old) => old.suit != suit || old.color != color;
}
