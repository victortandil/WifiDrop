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
import 'mines.dart';

const _cpu = 'cpu';
// neón: cian, rosa, lima, ámbar
const _cols = [Color(0xFF22D3EE), Color(0xFFF472B6), Color(0xFFA3E635), Color(0xFFFBBF24)];
const _neon = Color(0xFF22D3EE);
const _numCols = [
  Colors.transparent,
  Color(0xFF22D3EE),
  Color(0xFF4ADE80),
  Color(0xFFF472B6),
  Color(0xFFA78BFA),
  Color(0xFFFB923C),
  Color(0xFF2DD4BF),
  Color(0xFFFDE047),
  Color(0xFFF8FAFC),
];

/// Buscaminas: por turnos de 2 a 4 (con la compu en los lugares libres) o clásico solo.
class MinesPage extends StatefulWidget {
  final String peerId, mid;
  final bool solo;
  const MinesPage({super.key, required this.peerId, required this.mid, this.solo = false});

  /// Pruebas: '' (elegir), '2', '4', 'c' (clásico), 'x' (clásico perdido).
  static String demo = '';

  @override
  State<MinesPage> createState() => _MinesPageState();
}

class _MinesPageState extends State<MinesPage> with TickerProviderStateMixin {
  final _audio = GameAudio.instance;
  final _rnd = Random();
  LiveRoom? _room;
  StreamSubscription? _sub;
  Timer? _timer;
  int _tick = 0;

  bool _classic = false;
  int _players = 2;
  int _level = 1; // compu (por turnos) o tamaño (clásico)
  int _seed = 0;
  List<String> _seats = [];
  Mines? _g;
  final Set<int> _flags = {};
  bool _flagMode = false;
  bool _thinking = false, _endShown = false;
  int _confetti = 0;
  DateTime? _startAt;
  int? _best;
  int _clockSec = 0; // tiempo por jugada (por turnos)
  DateTime _turnStart = DateTime.now();
  Map<String, dynamic>? _saved;
  // animación: casillas que se acaban de abrir (aparecen en onda desde donde se tocó)
  Set<int> _fresh = {};
  int _from = -1;
  late final AnimationController _shine = AnimationController(vsync: this, duration: const Duration(seconds: 5))..repeat();
  late final AnimationController _anim = AnimationController(vsync: this, duration: const Duration(milliseconds: 520))
    ..addListener(() {
      if (mounted) setState(() {});
    });

  String get _me => appState.me.id;
  bool get _host => widget.solo || MinesPage.demo.isNotEmpty || (_room?.isHost ?? true);
  List<String> get _humans => widget.solo || _room == null ? [_me] : _room!.players;
  int get _mySeat => _seats.indexOf(_me);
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
    final demo = MinesPage.demo;
    if (demo.isNotEmpty) {
      _classic = demo == 'c' || demo == 'x';
      _players = _classic ? 1 : int.parse(demo);
      _seats = _classic ? [_me] : [_me, for (var k = 1; k < _players; k++) _cpu];
      final g = Mines.create(_players, 7, level: 1);
      final r = Random(3);
      for (var k = 0; k < (_classic ? 6 : 10) && !g.over; k++) {
        final m = g.cpu(g.turn, r, level: 2)!;
        g.apply(g.turn, m);
      }
      if (demo == 'x') {
        final mine = [for (var i = 0; i < g.mine.length; i++) if (g.mine[i] && g.opened[i] < 0) i].first;
        g.apply(0, [mine]);
      }
      _g = g;
      if (!_classic) {
        _clockSec = 20;
        _turnStart = DateTime.now().subtract(const Duration(seconds: 6));
      }
      _startAt = DateTime.now().subtract(const Duration(seconds: 42));
      for (var i = 0; i < g.mine.length && _flags.length < 3; i++) {
        if (g.mine[i] && g.opened[i] < 0 && g.around(i).any((j) => g.opened[j] >= 0)) _flags.add(i);
      }
      return;
    }
    if (!widget.solo) {
      final g = _game;
      if (g != null) {
        _room = LiveRoom.of(g, widget.mid, _me)..start();
        _sub = _room!.stream.listen(_onLive);
        _players = max(2, _room!.players.length);
      }
    }
    _timer = Timer.periodic(const Duration(milliseconds: 250), (_) => _loop());
    if (widget.solo) _loadSave();
  }

  // ---------------- guardar y seguir después (solo) ----------------
  Future<void> _loadSave() async {
    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.getString('mines_solo');
      if (raw == null) return;
      final j = jsonDecode(raw) as Map<String, dynamic>;
      final g = Mines.replay((j['n'] as num).toInt(), (j['seed'] as num).toInt(), (j['lv'] as num).toInt(), j['moves'] as List);
      if (g.over || g.history.isEmpty) return;
      if (mounted && _g == null) setState(() => _saved = j);
    } catch (_) {}
  }

  void _resume() {
    final j = _saved!;
    final n = (j['n'] as num).toInt();
    setState(() {
      _classic = n == 1;
      _level = (j['lv'] as num).toInt();
      _clockSec = (j['clockS'] as num?)?.toInt() ?? 0;
      _seats = [for (final x in j['seats'] as List) '$x'];
      _g = Mines.replay(n, (j['seed'] as num).toInt(), _classic ? _level : 1, j['moves'] as List);
      _flags
        ..clear()
        ..addAll([for (final x in j['flags'] as List? ?? const []) (x as num).toInt()]);
      _startAt = DateTime.now().subtract(Duration(seconds: (j['secs'] as num?)?.toInt() ?? 0));
      _turnStart = DateTime.now();
      _saved = null;
      _endShown = false;
    });
    if (_classic) _loadBest();
    _audio.play('start');
  }

  Future<void> _save() async {
    final g = _g;
    if (!widget.solo || g == null || MinesPage.demo.isNotEmpty) return;
    try {
      final p = await SharedPreferences.getInstance();
      if (g.over || g.history.isEmpty) {
        await p.remove('mines_solo');
        return;
      }
      await p.setString(
          'mines_solo',
          jsonEncode({
            'n': g.players,
            'seed': g.seed,
            'lv': _level,
            'seats': _seats,
            'moves': g.history,
            'flags': _flags.toList(),
            'clockS': _clockSec,
            'secs': _startAt == null ? 0 : DateTime.now().difference(_startAt!).inSeconds,
          }));
    } catch (_) {}
  }

  double get _left => max(0, _clockSec - DateTime.now().difference(_turnStart).inMilliseconds / 1000);

  @override
  void dispose() {
    _save();
    _shine.dispose();
    _anim.dispose();
    _timer?.cancel();
    _sub?.cancel();
    _room?.dispose();
    _audio.stopMusic();
    super.dispose();
  }

  // ---------------- partida ----------------
  void _start() {
    final humans = _humans;
    final n = _classic ? 1 : max(_players, humans.length);
    final seats = List.filled(n, _cpu);
    for (var k = 0; k < humans.length && k < n; k++) {
      seats[k] = humans[k];
    }
    _seed = _rnd.nextInt(1 << 30);
    setState(() {
      _seats = seats;
      _g = Mines.create(n, _seed, level: _classic ? _level : 1);
      _flags.clear();
      _fresh = {};
      _endShown = false;
      _startAt = null;
      _flagMode = false;
      _saved = null;
      _turnStart = DateTime.now();
      if (_classic) _clockSec = 0;
    });
    if (_classic) _loadBest();
    _audio.play('start');
    _send();
  }

  Future<void> _loadBest() async {
    try {
      final p = await SharedPreferences.getInstance();
      if (mounted) setState(() => _best = p.getInt('mines_best_$_level'));
    } catch (_) {}
  }

  void _loop() {
    if (!mounted) return;
    _tick++;
    final g = _g;
    if (g != null && _host && !g.over && !_thinking && _seats.isNotEmpty && _seats[g.turn] == _cpu) {
      _thinking = true;
      final n = g.history.length;
      Future.delayed(Duration(milliseconds: 650 + _rnd.nextInt(550)), () {
        if (!mounted || _g != g || g.history.length != n || g.over) {
          _thinking = false;
          return;
        }
        final m = g.cpu(g.turn, _rnd, level: _level);
        if (m != null) _doMove(g.turn, m);
        _thinking = false;
      });
    }
    // se terminó el tiempo de la jugada: la compu destapa por esa persona
    if (g != null && _host && !g.classic && _clockSec > 0 && !g.over && _seats[g.turn] != _cpu && _left <= 0) {
      final s = g.turn;
      final m = g.cpu(s, _rnd, level: 1);
      if (m != null) {
        if (_seats[s] == _me) {
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(const SnackBar(behavior: SnackBarBehavior.floating, content: Text('⏱ Se te terminó el tiempo: la compu destapó por vos')));
        }
        _doMove(s, m);
        return;
      }
    }
    if (g != null && ((_classic && !g.over && _startAt != null) || (_clockSec > 0 && !g.over))) setState(() {});
    if (_room != null && _host && _tick % 8 == 0) _send();
  }

  void _doMove(int seat, List<int> m) {
    final g = _g!;
    final before = List.of(g.opened);
    if (!g.apply(seat, m)) return;
    _turnStart = DateTime.now();
    _afterMove(before, m[0]);
    _send();
    _save();
  }

  void _afterMove(List<int> before, int cell) {
    final g = _g!;
    _startAt ??= DateTime.now();
    _fresh = {for (var i = 0; i < g.opened.length; i++) if (before[i] < 0 && g.opened[i] >= 0) i};
    _flags.removeAll(_fresh);
    _from = cell;
    _anim.forward(from: 0);
    if (g.booms.isNotEmpty && g.booms.last == cell) {
      _audio.play('boom');
      HapticFeedback.heavyImpact();
    } else {
      _audio.play(_fresh.length > 6 ? 'splash' : 'tap', volume: .8);
    }
    if (g.over) _finish();
    setState(() {});
  }

  void _finish() {
    if (_endShown) return;
    _endShown = true;
    final g = _g!;
    final won = g.winner != null && g.winner! >= 0 && _seats[g.winner!] == _me;
    Future.delayed(const Duration(milliseconds: 500), () => _audio.play(won ? 'win' : (g.winner == -1 && !g.classic ? 'draw' : 'lose')));
    if (won) _confetti++;
    if (g.classic && won && _startAt != null) {
      final secs = DateTime.now().difference(_startAt!).inSeconds;
      SharedPreferences.getInstance().then((p) {
        final old = p.getInt('mines_best_$_level');
        if (old == null || secs < old) {
          p.setInt('mines_best_$_level', secs);
          if (mounted) setState(() => _best = secs);
        }
      });
    }
    if (_room != null && _host) {
      final w = g.winner == null || g.winner! < 0 ? 'empate' : _seats[g.winner!];
      final scores = <String, int>{};
      for (var s = 0; s < _seats.length; s++) {
        if (_seats[s] != _cpu) scores[_seats[s]] = g.score[s];
      }
      _room!.record(w == _cpu ? 'empate' : w, scores);
    }
  }

  // ---------------- deshacer (solo) ----------------
  bool get _canUndo => _room == null && _g != null && _g!.lastTurnStart(max(0, _mySeat)) >= 0;

  void _undo() {
    final g = _g;
    if (g == null || !_canUndo) return;
    final k = g.lastTurnStart(_mySeat);
    setState(() {
      _g = Mines.replay(g.players, g.seed, _classic ? _level : 1, g.history.sublist(0, k));
      _fresh = {};
      _endShown = false;
      _turnStart = DateTime.now();
    });
    _save();
    HapticFeedback.selectionClick();
    _audio.play('tap', volume: .6);
  }

  // ---------------- tocar ----------------
  void _tapCell(int cell, {bool long = false}) {
    final g = _g;
    if (g == null || g.over || _mySeat < 0) return;
    if (g.opened[cell] >= 0) {
      // en el clásico, tocar un número con todas sus banderas puestas abre los vecinos
      if (g.classic && !long && g.adj[cell] > 0) {
        final around = g.around(cell).toList();
        if (around.where(_flags.contains).length == g.adj[cell]) {
          for (final j in around) {
            if (g.opened[j] < 0 && !_flags.contains(j) && !g.over) _doMove(0, [j]);
          }
        }
      }
      return;
    }
    if (long || _flagMode) {
      HapticFeedback.selectionClick();
      _audio.play('tap', volume: .4);
      setState(() => _flags.contains(cell) ? _flags.remove(cell) : _flags.add(cell));
      _save();
      return;
    }
    if (_flags.contains(cell) || g.turn != _mySeat) return;
    if (_host) {
      _doMove(_mySeat, [cell]);
      return;
    }
    final before = List.of(g.opened);
    if (!g.apply(_mySeat, [cell])) return;
    _turnStart = DateTime.now();
    _afterMove(before, cell);
    final n = g.history.length - 1;
    for (final ms in const [0, 600, 1800]) {
      Future.delayed(Duration(milliseconds: ms), () {
        if (_g == g) _room?.sendHost({'ev': 'mv', 'n': n, 'm': [cell]});
      });
    }
  }

  // ---------------- red ----------------
  Future<void> _send() async {
    final room = _room, g = _g;
    if (room == null || !room.isHost || g == null) return;
    await room.send({
      'ev': 'st',
      'n': g.players,
      'seed': g.seed,
      'seats': _seats,
      'moves': g.history,
      'clockS': _clockSec,
      'el': DateTime.now().difference(_turnStart).inMilliseconds,
    });
  }

  void _onLive((String, Map<String, dynamic>) e) {
    final (src, d) = e;
    if (!mounted) return;
    if (_host) {
      if (d['ev'] == 'mv' && _g != null) {
        final g = _g!;
        final n = (d['n'] as num?)?.toInt() ?? -1;
        final m = [for (final x in d['m'] as List) (x as num).toInt()];
        if (n == g.history.length && _seats.indexOf(src) == g.turn) {
          _doMove(g.turn, m);
        } else {
          _send();
        }
      }
      return;
    }
    if (d['ev'] != 'st' || src != _room!.host) return;
    final moves = d['moves'] as List? ?? const [];
    final n = (d['n'] as num).toInt(), seed = (d['seed'] as num).toInt();
    _clockSec = (d['clockS'] as num?)?.toInt() ?? 0;
    _turnStart = DateTime.now().subtract(Duration(milliseconds: (d['el'] as num?)?.toInt() ?? 0));
    final g = _g;
    if (g == null || g.seed != seed || moves.length != g.history.length) {
      final before = g != null && g.seed == seed ? List.of(g.opened) : null;
      final grew = g != null && g.seed == seed && moves.length == g.history.length + 1;
      _seats = [for (final x in d['seats'] as List) '$x'];
      _g = Mines.replay(n, seed, 1, moves);
      if (g == null || g.seed != seed) {
        _flags.clear();
        _endShown = false;
        _audio.play('start');
      }
      if (grew && before != null) {
        _afterMove(before, _g!.lastCell);
      } else {
        setState(() {});
        if (_g!.over) _finish();
      }
    }
  }

  Future<void> _again() async {
    if (widget.solo || _room == null) {
      _start();
      return;
    }
    final res = await createRoom('mines', _room!.others, rematchOf: widget.mid);
    if (res != null && mounted) openGame(context, res.$2, res.$1, replace: true);
  }

  // ---------------- pantalla ----------------
  @override
  Widget build(BuildContext context) {
    final g = _g;
    return Scaffold(
      extendBodyBehindAppBar: true,
      backgroundColor: const Color(0xFF050816),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        foregroundColor: Colors.white,
        elevation: 0,
        title: const Text('BUSCAMINAS', style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: 3)),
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
      body: GameBackdrop(
        colors: const [Color(0xFF050816), Color(0xFF312E81), Color(0xFF0F172A)],
        child: Stack(children: [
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
          Text('${_room?.name(_room!.host) ?? ''} está armando la partida', style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800)),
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
    final canClassic = humans == 1;
    if (!canClassic) _classic = false;
    if (_players < humans) _players = min(4, max(2, humans));
    Widget card(bool classic, String emoji, String title, String sub) {
      final on = _classic == classic;
      final enabled = !classic || canClassic;
      return Expanded(
        child: Opacity(
          opacity: enabled ? 1 : .35,
          child: GestureDetector(
            onTap: enabled
                ? () => setState(() {
                      _classic = classic;
                      _level = 1;
                    })
                : null,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              margin: const EdgeInsets.all(6),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(20),
                color: on ? _neon.withValues(alpha: .16) : Colors.white.withValues(alpha: .06),
                border: Border.all(color: on ? _neon : Colors.white24, width: on ? 2.5 : 1),
                boxShadow: on ? const [BoxShadow(color: Color(0x8822D3EE), blurRadius: 20)] : null,
              ),
              child: Column(children: [
                Text(emoji, style: const TextStyle(fontSize: 40)),
                const SizedBox(height: 6),
                Text(title, style: TextStyle(color: on ? _neon : Colors.white, fontWeight: FontWeight.w900, fontSize: 17)),
                Text(sub, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70, fontSize: 12)),
              ]),
            ),
          ),
        ),
      );
    }

    return ListView(padding: const EdgeInsets.all(16), children: [
      Row(children: [
        card(false, '👥💣', 'Por turnos', 'De 2 a 4 en el mismo campo'),
        card(true, '💣⏱', 'Clásico', 'Vos solo, contra el reloj'),
      ]),
      const SizedBox(height: 8),
      Text(
        _classic
            ? 'Destapá todas las casillas sin minas. Cada número dice cuántas minas tiene alrededor. Mantené apretado (o usá la bandera) para marcar una mina.'
            : 'De a uno por turno, cada uno destapa una casilla. Cada casilla segura que se abre te suma 1 punto; si pisás una mina perdés ${Mines.penalty}. Cuando no quedan casillas seguras, gana quien tiene más puntos.',
        textAlign: TextAlign.center,
        style: const TextStyle(color: Colors.white70),
      ),
      if (!_classic) ...[
        _lbl('JUGADORES'),
        _chips([for (var n = max(2, humans); n <= 4; n++) (n, '$n jugadores')], _players, (v) => _players = v),
        if (_players > humans) ...[
          _lbl('COMPU (${_players - humans})'),
          _chips(const [(0, '🙂 Fácil'), (1, '😐 Normal'), (2, '😈 Difícil')], _level, (v) => _level = v),
        ],
        _lbl('TIEMPO POR JUGADA'),
        _chips(const [(0, 'Sin límite'), (10, '⏱ 10 s'), (20, '⏱ 20 s'), (30, '⏱ 30 s'), (60, '⏱ 1 min')], _clockSec, (v) => _clockSec = v),
        if (_clockSec > 0)
          const Padding(
            padding: EdgeInsets.only(top: 6, left: 4),
            child: Text('El tiempo vuelve a empezar en cada jugada. Si se te acaba, la compu destapa por vos.', style: TextStyle(color: Colors.white60, fontSize: 12)),
          ),
      ] else ...[
        _lbl('TAMAÑO'),
        _chips(const [(0, 'Fácil 9×9'), (1, 'Medio 16×16'), (2, 'Difícil 16×30')], _level, (v) => _level = v),
      ],
      const SizedBox(height: 22),
      if (_saved != null) ...[
        SizedBox(
          height: 56,
          child: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(foregroundColor: Colors.white, side: const BorderSide(color: _neon, width: 2), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22))),
            onPressed: _resume,
            icon: const Icon(Icons.restore_rounded),
            label: Text('Seguir la partida guardada (${(_saved!['n'] as num) == 1 ? 'clásico' : 'por turnos'})', style: const TextStyle(fontWeight: FontWeight.w900)),
          ),
        ),
        const SizedBox(height: 10),
      ],
      SizedBox(
        height: 62,
        child: FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: _neon, foregroundColor: Colors.black, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22))),
          onPressed: _start,
          icon: const Icon(Icons.play_arrow_rounded, size: 32),
          label: const Text('¡JUGAR!', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900, letterSpacing: 2)),
        ),
      ),
    ]);
  }

  Widget _playing(Mines g) {
    final myTurn = !g.over && g.turn == _mySeat;
    final secs = _startAt == null ? 0 : DateTime.now().difference(_startAt!).inSeconds;
    final String status;
    if (g.classic) {
      status = g.over ? (g.winner == 0 ? '🏆 ¡Ganaste en ${_fmt(secs)}!' : '💥 ${g.endReason}') : '💣 ${g.mines - _flags.length} · ⏱ ${_fmt(secs)}${_best != null ? ' · récord ${_fmt(_best!)}' : ''}';
    } else if (g.over) {
      status = g.winner == null || g.winner! < 0 ? '🤝 Empate' : (_seats[g.winner!] == _me ? '🏆 ¡Ganaste!' : '🏆 Ganó ${_name(_seats[g.winner!])}');
    } else {
      status = myTurn ? '👉 Te toca: destapá una casilla' : 'Juega ${_name(_seats[g.turn])}${_seats[g.turn] == _cpu ? '…' : ''}';
    }
    final animOn = _anim.isAnimating;
    return Column(children: [
      if (!g.classic)
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 4, 10, 6),
          child: Wrap(alignment: WrapAlignment.center, spacing: 6, runSpacing: 6, children: [
            for (var s = 0; s < g.players; s++) _chip(g, s),
          ]),
        ),
      Container(
        margin: const EdgeInsets.symmetric(horizontal: 14),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: .07),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: (myTurn && !g.classic ? _neon : Colors.white).withValues(alpha: myTurn && !g.classic ? .9 : .18), width: 1.5),
          boxShadow: myTurn && !g.classic ? const [BoxShadow(color: Color(0x9922D3EE), blurRadius: 18)] : null,
        ),
        child: Text(status, textAlign: TextAlign.center, style: TextStyle(color: myTurn && !g.classic ? _neon : Colors.white, fontWeight: FontWeight.w900, fontSize: 16)),
      ),
      const SizedBox(height: 8),
      Expanded(
        child: Center(
          child: AspectRatio(
            aspectRatio: g.cols / g.rows,
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: InteractiveViewer(
                maxScale: 4,
                child: LayoutBuilder(builder: (context, box) {
                  final cell = box.maxWidth / g.cols;
                  int at(Offset p) => (p.dy / cell).floor().clamp(0, g.rows - 1) * g.cols + (p.dx / cell).floor().clamp(0, g.cols - 1);
                  return GestureDetector(
                    onTapUp: (d) => _tapCell(at(d.localPosition)),
                    onLongPressStart: (d) => _tapCell(at(d.localPosition), long: true),
                    child: AnimatedBuilder(
                      animation: _shine,
                      builder: (_, __) => CustomPaint(
                        size: Size(box.maxWidth, box.maxHeight),
                        painter: _MinesPainter(g, _flags, animOn ? _fresh : const {}, _from, _anim.value, _tick, shineAt: _shine.value, showAll: g.over),
                      ),
                    ),
                  );
                }),
              ),
            ),
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
        child: Row(children: [
          if (!g.over)
            _roundBtn(_flagMode ? Icons.flag_rounded : Icons.flag_outlined, _flagMode ? 'Marcando minas: tocá para volver a destapar' : 'Poner banderas', () => setState(() => _flagMode = !_flagMode),
                on: _flagMode),
          const SizedBox(width: 10),
          if (!g.over)
            const Expanded(child: Text('Mantené apretado para poner una bandera', style: TextStyle(color: Colors.white54, fontSize: 12)))
          else ...[
            if (_host)
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(minimumSize: const Size(0, 56), backgroundColor: _neon, foregroundColor: Colors.black),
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
          ],
          if (_canUndo) ...[const SizedBox(width: 10), _roundBtn(Icons.undo_rounded, 'Deshacer mi última jugada', _undo)],
        ]),
      ),
    ]);
  }

  String _fmt(int s) => '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';

  Widget _roundBtn(IconData icon, String tip, VoidCallback onTap, {bool on = false}) => Tooltip(
        message: tip,
        child: IconButton.filled(
          iconSize: 30,
          style: IconButton.styleFrom(
            minimumSize: const Size(56, 56),
            backgroundColor: on ? const Color(0xFFEF4444) : Colors.white.withValues(alpha: .16),
            foregroundColor: Colors.white,
          ),
          onPressed: onTap,
          icon: Icon(icon),
        ),
      );

  Widget _chip(Mines g, int s) {
    final turn = !g.over && g.turn == s;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: turn ? _cols[s].withValues(alpha: .22) : Colors.white.withValues(alpha: .07),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _cols[s].withValues(alpha: turn ? 1 : .55), width: turn ? 2.5 : 1.5),
        boxShadow: turn ? [BoxShadow(color: _cols[s].withValues(alpha: .7), blurRadius: 16)] : null,
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 12, height: 12, decoration: BoxDecoration(color: _cols[s], shape: BoxShape.circle, boxShadow: [BoxShadow(color: _cols[s], blurRadius: 8)])),
        const SizedBox(width: 6),
        Text('${_name(_seats[s])} · ${g.score[s]}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
        if (_clockSec > 0 && turn) ...[
          const SizedBox(width: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(color: _left < 5 ? const Color(0xFFDC2626) : Colors.black.withValues(alpha: .55), borderRadius: BorderRadius.circular(8)),
            child: Text(_fmt(_left.ceil()),
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontFeatures: [FontFeature.tabularFigures()])),
          ),
        ],
      ]),
    );
  }
}

/// Tablero estilo vidrio con luces de neón.
class _MinesPainter extends CustomPainter {
  final Mines g;
  final Set<int> flags, fresh;
  final int from, tick;
  final double t;
  final bool showAll;
  final double shineAt;
  _MinesPainter(this.g, this.flags, this.fresh, this.from, this.t, this.tick, {this.showAll = false, this.shineAt = 0});

  static Paint _glow(Color c, double sigma, {double alpha = 1}) => Paint()
    ..color = c.withValues(alpha: alpha)
    ..maskFilter = MaskFilter.blur(BlurStyle.normal, sigma);

  @override
  void paint(Canvas canvas, Size size) {
    final cell = size.width / g.cols;
    final board = RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(cell * .5));
    // marco de neón y fondo de vidrio oscuro
    canvas.drawRRect(board.inflate(2), _glow(_neon, 14, alpha: .55));
    canvas.drawRRect(board, Paint()..color = const Color(0xCC0B1026));
    canvas.drawRRect(
        board,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = _neon.withValues(alpha: .9));

    final fr = from < 0 ? 0 : from ~/ g.cols, fc = from < 0 ? 0 : from % g.cols;
    final maxD = sqrt(g.rows * g.rows + g.cols * g.cols.toDouble());
    // una franja de luz que recorre el vidrio en diagonal
    final sweep = shineAt * (g.rows + g.cols + 12) - 6;
    for (var i = 0; i < g.rows * g.cols; i++) {
      final r = i ~/ g.cols, c = i % g.cols;
      final rect = Rect.fromLTWH(c * cell, r * cell, cell, cell).deflate(cell * .07);
      final open = g.opened[i] >= 0;
      var k = 1.0;
      if (open && fresh.contains(i)) {
        final d = sqrt(((r - fr) * (r - fr) + (c - fc) * (c - fc)).toDouble()) / maxD;
        k = ((t - d * 1.4) / .25).clamp(0.0, 1.0);
      }
      final shine = (1 - ((r + c) - sweep).abs() / 3).clamp(0.0, 1.0);
      if (!open || k < 1) _hidden(canvas, rect, cell, shine, 1 - (open ? k : 0));
      if (open && k > 0) {
        canvas.save();
        canvas.translate(rect.center.dx, rect.center.dy);
        canvas.scale(.6 + .4 * k);
        canvas.translate(-rect.center.dx, -rect.center.dy);
        _open(canvas, rect, cell, i, k);
        canvas.restore();
      }
      if (!open && flags.contains(i)) _flag(canvas, rect, cell);
      if (!open && showAll && g.mine[i] && !flags.contains(i)) _mine(canvas, rect.center, cell * .22, const Color(0xFFF472B6), dim: true);
      if (!open && showAll && !g.mine[i] && flags.contains(i)) {
        final p = Paint()
          ..color = const Color(0xFFF43F5E)
          ..strokeWidth = cell * .08
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(rect.topLeft + Offset(cell * .15, cell * .15), rect.bottomRight - Offset(cell * .15, cell * .15), p);
      }
    }
    // la última casilla tocada: borde de neón blanco
    if (g.lastCell >= 0 && !g.over) {
      final r = g.lastCell ~/ g.cols, c = g.lastCell % g.cols;
      final rr = RRect.fromRectAndRadius(Rect.fromLTWH(c * cell, r * cell, cell, cell).deflate(cell * .04), Radius.circular(cell * .2));
      final p = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2;
      canvas.drawRRect(rr, p..maskFilter = MaskFilter.blur(BlurStyle.normal, 4)..color = Colors.white.withValues(alpha: .8));
      canvas.drawRRect(rr, Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = Colors.white);
    }
    // explosión de neón
    if (g.booms.isNotEmpty && g.booms.last == from && t < 1) {
      final r = from ~/ g.cols, c = from % g.cols;
      final ctr = Offset((c + .5) * cell, (r + .5) * cell);
      canvas.drawCircle(ctr, cell * (.6 + 2.2 * t), _glow(const Color(0xFFF472B6), cell * .6, alpha: (1 - t) * .7));
      for (var j = 0; j < 14; j++) {
        final a = j * pi / 7, d = cell * (.3 + 2 * t);
        final col = j.isEven ? const Color(0xFFF472B6) : const Color(0xFF22D3EE);
        canvas.drawCircle(ctr + Offset(cos(a) * d, sin(a) * d), cell * .12 * (1 - t) + .6, _glow(col, 3, alpha: 1 - t));
        canvas.drawCircle(ctr + Offset(cos(a) * d, sin(a) * d), cell * .06 * (1 - t) + .4, Paint()..color = Colors.white.withValues(alpha: 1 - t));
      }
    }
  }

  /// Casilla tapada: ficha de vidrio violeta en relieve (bien distinta de las abiertas).
  void _hidden(Canvas canvas, Rect rect, double cell, double shine, double alpha) {
    final rr = RRect.fromRectAndRadius(rect, Radius.circular(cell * .18));
    // sombra debajo: se ve levantada
    canvas.drawRRect(rr.shift(Offset(0, cell * .06)), Paint()..color = Colors.black.withValues(alpha: .45 * alpha));
    canvas.drawRRect(
        rr,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Color.lerp(const Color(0xFF8B8FF8), Colors.white, .25 * shine)!.withValues(alpha: alpha),
              const Color(0xFF5B5FE0).withValues(alpha: alpha),
              const Color(0xFF3730A3).withValues(alpha: alpha),
            ],
            stops: const [0, .55, 1],
          ).createShader(rect));
    // biselado: luz arriba, sombra abajo
    canvas.drawRRect(
        rr.deflate(cell * .03),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = cell * .05
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Colors.white.withValues(alpha: (.55 + .35 * shine) * alpha), Colors.black.withValues(alpha: .25 * alpha)],
          ).createShader(rect));
    // reflejo de vidrio
    canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(rect.left + cell * .12, rect.top + cell * .1, rect.width - cell * .24, rect.height * .32), Radius.circular(cell * .12)),
        Paint()..color = Colors.white.withValues(alpha: (.16 + .2 * shine) * alpha));
  }

  /// Casilla abierta: hundida y oscura, apenas teñida; el número brilla en neón.
  void _open(Canvas canvas, Rect rect, double cell, int i, double k) {
    final mine = g.mine[i];
    final rr = RRect.fromRectAndRadius(rect.inflate(cell * .04), Radius.circular(cell * .14));
    final owner = g.classic ? _neon : _cols[g.opened[i]];
    if (mine) {
      canvas.drawRRect(rr.inflate(cell * .05), _glow(const Color(0xFFF43F5E), cell * .25, alpha: .8));
      canvas.drawRRect(rr, Paint()..color = const Color(0xFF4C0519));
      _mine(canvas, rect.center, cell * .24, const Color(0xFFF472B6));
      return;
    }
    canvas.drawRRect(rr, Paint()..color = const Color(0xFF070B1C));
    if (!g.classic) canvas.drawRRect(rr, Paint()..color = owner.withValues(alpha: .07));
    // sombra interior arriba: se ve hundida
    canvas.drawRRect(
        rr,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = cell * .04
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Colors.black.withValues(alpha: .6), owner.withValues(alpha: g.classic ? .06 : .16)],
          ).createShader(rect));
    final n = g.adj[i];
    if (n > 0) {
      final col = _numCols[n];
      final glow = TextPainter(
        text: TextSpan(
            text: '$n',
            style: TextStyle(
              fontFamily: 'Roboto',
              fontSize: cell * .62,
              fontWeight: FontWeight.w900,
              foreground: Paint()
                ..color = col
                ..maskFilter = MaskFilter.blur(BlurStyle.normal, cell * .09),
            )),
        textDirection: TextDirection.ltr,
      )..layout();
      final pos = rect.center - Offset(glow.width / 2, glow.height / 2);
      glow.paint(canvas, pos);
      final tp = TextPainter(
        text: TextSpan(text: '$n', style: TextStyle(fontFamily: 'Roboto', color: Color.lerp(col, Colors.white, .35), fontSize: cell * .62, fontWeight: FontWeight.w900)),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, pos);
    }
  }

  void _mine(Canvas canvas, Offset c, double r, Color color, {bool dim = false}) {
    final a = dim ? .55 : 1.0;
    canvas.drawCircle(c, r * 1.5, _glow(color, r * .8, alpha: .7 * a));
    final p = Paint()
      ..color = color.withValues(alpha: a)
      ..strokeWidth = r * .26
      ..strokeCap = StrokeCap.round;
    for (var j = 0; j < 4; j++) {
      final ang = j * pi / 4;
      canvas.drawLine(c + Offset(cos(ang), sin(ang)) * r * 1.4, c - Offset(cos(ang), sin(ang)) * r * 1.4, p);
    }
    canvas.drawCircle(c, r, Paint()..color = color.withValues(alpha: a));
    canvas.drawCircle(c, r * .55, Paint()..color = Colors.white.withValues(alpha: .85 * a));
  }

  void _flag(Canvas canvas, Rect rect, double cell) {
    const col = Color(0xFFFB923C);
    final x = rect.left + rect.width * .36;
    final top = rect.top + rect.height * .16, bottom = rect.bottom - rect.height * .16;
    final flag = Path()
      ..moveTo(x, top)
      ..lineTo(x + rect.width * .42, top + rect.height * .16)
      ..lineTo(x, top + rect.height * .32)
      ..close();
    canvas.drawPath(flag, _glow(col, cell * .12, alpha: .9));
    canvas.drawPath(flag, Paint()..color = col);
    final pole = Paint()
      ..color = Colors.white
      ..strokeWidth = cell * .06
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(x, top), Offset(x, bottom), pole);
    canvas.drawLine(Offset(x - rect.width * .14, bottom), Offset(x + rect.width * .2, bottom), pole);
  }

  @override
  bool shouldRepaint(_MinesPainter old) => true;
}
