import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'board4.dart';
import 'game_fx.dart';
import 'game_page.dart';
import 'games.dart';
import 'live_room.dart';
import 'main.dart';

const _cpu = 'cpu';
// blancas, rojas, negras, azules (abajo, izquierda, arriba, derecha)
const _colors4 = [Color(0xFFF8FAFC), Color(0xFFD62839), Color(0xFF1F2937), Color(0xFF2563EB)];
const _colors2 = [Color(0xFFF8FAFC), Color(0xFF1F2937)];
const _colorNames4 = ['blancas', 'rojas', 'negras', 'azules'];

/// Damas ('dam4') o cuatro en línea ('lin4') para 2 o 4, con la compu en los lugares libres.
class Board4Page extends StatefulWidget {
  final String type, peerId, mid;
  final bool solo;
  const Board4Page({super.key, required this.type, required this.peerId, required this.mid, this.solo = false});

  /// Pruebas: '' (elegir), '2', '4', '2a', '4a' (a mitad de una animación).
  static String demo = '';

  @override
  State<Board4Page> createState() => _Board4PageState();
}

class _Board4PageState extends State<Board4Page> with SingleTickerProviderStateMixin {
  final _audio = GameAudio.instance;
  final _rnd = Random();
  LiveRoom? _room;
  StreamSubscription? _sub;
  Timer? _timer;
  int _tick = 0;

  int _mode = 2;
  int _level = 1;
  List<String> _seats = [];
  TurnGame? _g;
  int? _sel;
  bool _dragging = false;
  List<int> _targets = [];
  bool _thinking = false;
  int _confetti = 0;
  bool _endShown = false;
  _Fx? _fx;
  int _clockSec = 0; // tiempo por jugada (0 = sin límite)
  DateTime _turnStart = DateTime.now();
  bool _paused = false;
  double _frozen = 0;
  Map<String, dynamic>? _saved; // partida guardada para seguir
  bool _help = true; // modo ayuda (damas): avisa si una jugada deja fichas para que las coman
  List<int> _danger = [];
  int _dangerTo = -1;
  late final AnimationController _anim = AnimationController(vsync: this, duration: const Duration(milliseconds: 520))
    ..addListener(() {
      if (mounted) setState(() {});
    });

  bool get _dam => widget.type == 'dam4';
  String get _me => appState.me.id;
  bool get _host => widget.solo || Board4Page.demo.isNotEmpty || (_room?.isHost ?? true);
  List<String> get _humans => widget.solo || _room == null ? [_me] : _room!.players;
  int get _mySeat => _seats.indexOf(_me);
  String _name(String id) => id == _cpu ? 'Compu' : (id == _me ? 'Vos' : (_room?.name(id) ?? 'Jugador'));
  Color _col(int seat) => (_g?.players ?? _mode) == 4 ? _colors4[seat] : _colors2[seat];
  List<Color> get _bg => _dam ? const [Color(0xFF2A1A0E), Color(0xFF5B3A1A), Color(0xFF3A2614)] : const [Color(0xFF050816), Color(0xFF3B0764), Color(0xFF0F172A)];
  Color get _accent => _dam ? const Color(0xFFF5DEB3) : const Color(0xFF22D3EE);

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
    final demo = Board4Page.demo;
    if (demo.isNotEmpty) {
      _mode = int.parse(demo[0]);
      _seats = _mode == 4 ? [_me, _cpu, 'pc2', _cpu] : [_me, 'pc1'];
      final g = TurnGame.create(widget.type, _mode);
      final r = Random(4);
      for (var k = 0; k < (_mode == 4 ? 14 : 8) && !g.over; k++) {
        g.apply(g.turn, g.cpu(g.turn, r)!);
      }
      while (g.turn != 0 && !g.over) {
        g.apply(g.turn, g.cpu(g.turn, r)!);
      }
      _g = g;
      _clockSec = 30;
      _turnStart = DateTime.now().subtract(const Duration(seconds: 8));
      if (demo.endsWith('a') && !g.over) {
        final prev = _snapshot(g);
        final m = g.cpu(0, r)!;
        g.apply(0, m);
        _fx = _Fx.of(g, prev);
        _anim.value = .55;
      } else if (g is Damas4) {
        final mine = [for (final m in g.moves(0)) m.$1].toSet().toList()..sort();
        if (mine.isNotEmpty) {
          _sel = mine[mine.length ~/ 2];
          _targets = g.targets(_sel!);
        }
      }
      return;
    }
    if (!widget.solo) {
      final g = _game;
      if (g != null) {
        _room = LiveRoom.of(g, widget.mid, _me)..start();
        _sub = _room!.stream.listen(_onLive);
        if (_room!.players.length > 2) _mode = 4;
      }
    }
    SharedPreferences.getInstance().then((p) {
      if (mounted) setState(() => _help = p.getBool(_dam ? 'dam_help' : 'lin_help') ?? true);
    });
    _timer = Timer.periodic(const Duration(milliseconds: 250), (_) => _loop());
    if (_host) _loadSave();
  }

  @override
  void dispose() {
    _save();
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
    final seats = List.filled(_mode, _cpu);
    final order = _mode == 4 ? [0, 2, 1, 3] : [0, 1];
    for (var k = 0; k < humans.length && k < _mode; k++) {
      seats[order[k]] = humans[k];
    }
    setState(() {
      _seats = seats;
      _g = TurnGame.create(widget.type, _mode);
      _sel = null;
      _targets = [];
      _endShown = false;
      _fx = null;
      _saved = null;
      _turnStart = DateTime.now();
    });
    _audio.play('start');
    _send();
    _save();
  }

  // ---------------- guardar y seguir después ----------------
  String get _saveKey => widget.solo ? '${widget.type}_solo' : '${widget.type}_${widget.mid}';

  Future<void> _loadSave() async {
    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.getString(_saveKey);
      if (raw == null) return;
      final j = jsonDecode(raw) as Map<String, dynamic>;
      final g = TurnGame.replay(widget.type, (j['mode'] as num).toInt(), j['moves'] as List);
      if (g.over || g.history.isEmpty) return;
      if (mounted && _g == null) setState(() => _saved = j);
    } catch (_) {}
  }

  void _resume() {
    final j = _saved!;
    setState(() {
      _mode = (j['mode'] as num).toInt();
      _seats = [for (final x in j['seats'] as List) '$x'];
      _level = (j['level'] as num?)?.toInt() ?? 1;
      _clockSec = (j['clockS'] as num?)?.toInt() ?? 0;
      _g = TurnGame.replay(widget.type, _mode, j['moves'] as List);
      _turnStart = DateTime.now();
      _saved = null;
      _endShown = false;
    });
    _audio.play('start');
    _send();
  }

  Future<void> _save() async {
    final g = _g;
    if (!_host || g == null || Board4Page.demo.isNotEmpty) return;
    try {
      final p = await SharedPreferences.getInstance();
      if (g.over) {
        await p.remove(_saveKey);
        return;
      }
      await p.setString(_saveKey, jsonEncode({'mode': g.players, 'seats': _seats, 'moves': g.history, 'level': _level, 'clockS': _clockSec}));
    } catch (_) {}
  }

  // ---------------- tiempo por jugada ----------------
  double get _elapsed => _paused ? _frozen : DateTime.now().difference(_turnStart).inMilliseconds / 1000;

  double _remaining() => max(0, _clockSec - _elapsed);

  List<int> _snapshot(TurnGame g) => g is Damas4 ? List.of(g.board) : List.of((g as Linea4).board);

  void _loop() {
    if (!mounted) return;
    _tick++;
    final g = _g;
    if (g != null && _host && !g.over && !_thinking && _seats.isNotEmpty && _seats[g.turn] == _cpu) {
      _thinking = true;
      final n = g.history.length;
      final cont = g.movers.isNotEmpty && g.movers.last == g.turn; // damas: sigue comiendo
      Future.delayed(Duration(milliseconds: cont ? 520 : 450 + _rnd.nextInt(450)), () {
        if (!mounted || _g != g || g.history.length != n || g.over) {
          _thinking = false;
          return;
        }
        final m = g.cpu(g.turn, _rnd, level: _level);
        if (m != null) _doMove(g.turn, m);
        _thinking = false;
      });
    }
    if (g != null && _host && !g.over && _seats.isNotEmpty && ![for (var k = 0; k < g.players; k++) if (g.alive[k] && _seats[k] != _cpu) k].isNotEmpty) {
      g.endNow('no queda nadie más que la compu');
      _finish();
      _send();
      setState(() {});
    }
    // se terminó el tiempo de la jugada: la compu juega por esa persona
    if (g != null && _host && _clockSec > 0 && !g.over && !_paused && _seats.isNotEmpty && _seats[g.turn] != _cpu && _remaining() <= 0) {
      final s = g.turn;
      final m = g.cpu(s, _rnd, level: 0);
      if (m != null) {
        if (_seats[s] == _me) _hint('⏱ Se te terminó el tiempo: la compu movió por vos');
        _doMove(s, m);
        return;
      }
    }
    if (_targets.isNotEmpty || _danger.isNotEmpty || (g is Linea4 && (g.over || g.turn == _mySeat)) || (_clockSec > 0 && g != null && !g.over)) setState(() {});
    if (_room != null && _host && _tick % 8 == 0) _send();
  }

  void _doMove(int seat, List<int> m) {
    final g = _g!;
    final prev = _snapshot(g);
    final outBefore = g.out.length;
    if (!g.apply(seat, m)) return;
    _paused = false;
    _turnStart = DateTime.now();
    _afterMove(prev, outBefore);
    _send();
    _save();
  }

  void _afterMove(List<int> prev, int outBefore) {
    final g = _g!;
    _fx = _Fx.of(g, prev);
    _anim.forward(from: 0);
    _sel = null;
    _targets = [];
    // damas: si me toca seguir comiendo, queda elegida la ficha
    if (g is Damas4 && !g.over && g.lock >= 0 && g.turn == _mySeat) {
      _sel = g.lock;
      _targets = g.targets(g.lock);
    }
    if (g.over) {
      _finish();
    } else if (g.out.length > outBefore) {
      _audio.play('boom');
      HapticFeedback.heavyImpact();
    } else if (_fx!.gone.isNotEmpty) {
      Future.delayed(const Duration(milliseconds: 220), () => _audio.play('capture', volume: .8));
    } else {
      Future.delayed(Duration(milliseconds: g is Linea4 ? 260 : 120), () => _audio.play('place', volume: .8));
    }
    setState(() {});
  }

  void _finish() {
    if (_endShown) return;
    _endShown = true;
    final g = _g!;
    final won = g.winner != null && g.winner! >= 0 && _seats[g.winner!] == _me;
    Future.delayed(const Duration(milliseconds: 400), () => _audio.play(won ? 'win' : (g.winner == -1 ? 'draw' : 'lose')));
    if (won) _confetti++;
    if (_room != null && _host) {
      final w = g.winner == null || g.winner! < 0 ? 'empate' : _seats[g.winner!];
      final scores = <String, int>{};
      for (var s = 0; s < _seats.length; s++) {
        if (_seats[s] == _cpu) continue;
        scores[_seats[s]] = g.winner == s ? g.players : (g.alive[s] ? g.players - 1 : g.out.indexOf(s) + 1);
      }
      _room!.record(w == _cpu ? 'empate' : w, scores);
    }
  }

  // ---------------- deshacer (solo contra la compu) ----------------
  bool get _canUndo => _room == null && _g != null && _g!.lastTurnStart(_mySeat) >= 0;

  void _undo() {
    final g = _g;
    if (g == null || !_canUndo) return;
    final k = g.lastTurnStart(_mySeat);
    final prev = _snapshot(g);
    final ng = TurnGame.replay(widget.type, g.players, g.history.sublist(0, k));
    setState(() {
      _g = ng;
      _sel = null;
      _targets = [];
      _endShown = false;
      _fx = _Fx.of(ng, prev, undo: true);
    });
    _anim.forward(from: 0);
    _turnStart = DateTime.now();
    HapticFeedback.selectionClick();
    _audio.play('tap', volume: .6);
    _save();
  }

  // ---------------- tocar ----------------
  void _tapCell(int sq) {
    final g = _g;
    if (g == null || g.over || _mySeat < 0) return;
    if (g is Linea4) {
      _drop(sq % g.cols);
      return;
    }
    final d = g as Damas4;
    final mine = Damas4.ownerOf(d.board[sq]) == _mySeat;
    if (d.turn != _mySeat) {
      // fuera de turno igual se ven los movimientos de las fichas propias
      if (mine) {
        final keep = d.turn, lk = d.lock;
        d.turn = _mySeat;
        d.lock = -1;
        final t = d.targets(sq);
        d.turn = keep;
        d.lock = lk;
        setState(() {
          _sel = sq;
          _targets = t;
        });
      }
      return;
    }
    if (_sel != null && _targets.contains(sq)) {
      final from = _sel!;
      final risky = _help ? d.newlyHanging(from, sq) : const <int>[];
      if (risky.isNotEmpty) {
        setState(() {
          _danger = [for (final i in risky) i == sq ? from : i];
          _dangerTo = sq;
        });
        _frozen = _elapsed;
        _paused = true;
        _askRisky('Si movés ahí, te pueden comer ${risky.length == 1 ? 'una ficha' : '${risky.length} fichas'} en la próxima jugada. ${risky.length == 1 ? 'Está marcada' : 'Están marcadas'} en rojo.').then((ok) {
          if (_paused) {
            _paused = false;
            _turnStart = DateTime.now().subtract(Duration(milliseconds: (_frozen * 1000).round()));
          }
          if (!mounted) return;
          setState(() {
            _danger = [];
            _dangerTo = -1;
          });
          if (ok == true && _g == d && d.turn == _mySeat) _play([from, sq]);
        });
        return;
      }
      _play([from, sq]);
      return;
    }
    if (mine && (d.lock < 0 || d.lock == sq)) {
      final t = d.targets(sq);
      HapticFeedback.selectionClick();
      _audio.play('tap', volume: .4);
      setState(() {
        _sel = sq;
        _targets = t;
      });
      if (t.isEmpty && d.moves(_mySeat).any((m) => m.$3 >= 0)) _hint('¡Comer es obligatorio! Las fichas que pueden comer están marcadas.');
    } else {
      setState(() {
        _sel = d.lock >= 0 ? d.lock : null;
        _targets = d.lock >= 0 ? d.targets(d.lock) : [];
      });
    }
  }

  Future<bool?> _askRisky(String msg) {
    HapticFeedback.mediumImpact();
    _audio.play('shake', volume: .5);
    return showDialog<bool>(
      context: context,
      barrierColor: Colors.black26,
      builder: (ctx) => AlertDialog(
        alignment: Alignment.topCenter,
        insetPadding: const EdgeInsets.fromLTRB(16, 70, 16, 24),
        icon: const Icon(Icons.warning_amber_rounded, color: Color(0xFFDC2626), size: 40),
        title: const Text('¡Cuidado!', style: TextStyle(fontWeight: FontWeight.w900)),
        content: Text(
            '$msg\n\n¿Querés mover igual?',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 16)),
        actionsAlignment: MainAxisAlignment.spaceEvenly,
        actions: [
          OutlinedButton.icon(onPressed: () => Navigator.pop(ctx, false), icon: const Icon(Icons.close_rounded), label: const Text('Cancelar', style: TextStyle(fontWeight: FontWeight.w800))),
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFDC2626)),
            onPressed: () => Navigator.pop(ctx, true),
            icon: const Icon(Icons.check_rounded),
            label: const Text('Mover igual', style: TextStyle(fontWeight: FontWeight.w800)),
          ),
        ],
      ),
    );
  }

  void _drop(int col) {
    final g = _g as Linea4;
    if (g.turn != _mySeat || g.dropRow(col) == null || _danger.isNotEmpty) return;
    final risky = _help ? g.dangerAfter(_mySeat, col) : const <(int, int)>[];
    if (risky.isNotEmpty) {
      final who = {for (final (_, o) in risky) _name(_seats[o])}.toList();
      final names = who.length == 1 ? who.first : '${who.sublist(0, who.length - 1).join(', ')} y ${who.last}';
      setState(() {
        _danger = [for (final (c, _) in risky) c];
        _dangerTo = g.dropRow(col)! * g.cols + col;
      });
      _frozen = _elapsed;
      _paused = true;
      _askRisky('Si tirás ahí, $names ${who.length == 1 ? 'puede' : 'pueden'} hacer cuatro en línea en la próxima jugada. Está marcado en rojo.').then((ok) {
        if (_paused) {
          _paused = false;
          _turnStart = DateTime.now().subtract(Duration(milliseconds: (_frozen * 1000).round()));
        }
        if (!mounted) return;
        setState(() {
          _danger = [];
          _dangerTo = -1;
        });
        if (ok == true && _g == g && g.turn == _mySeat) _play([col]);
      });
      return;
    }
    _play([col]);
  }

  void _play(List<int> m) {
    final g = _g!;
    if (_host) {
      _doMove(_mySeat, m);
      return;
    }
    final prev = _snapshot(g);
    final outBefore = g.out.length;
    if (!g.apply(_mySeat, m)) return;
    _turnStart = DateTime.now();
    _afterMove(prev, outBefore);
    final n = g.history.length - 1;
    for (final ms in const [0, 600, 1800]) {
      Future.delayed(Duration(milliseconds: ms), () {
        if (_g == g) _room?.sendHost({'ev': 'mv', 'n': n, 'm': m});
      });
    }
  }

  void _hint(String t) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(behavior: SnackBarBehavior.floating, duration: const Duration(seconds: 2), content: Text(t)));

  // ---------------- red ----------------
  Future<void> _send() async {
    final room = _room, g = _g;
    if (room == null || !room.isHost || g == null) return;
    await room.send({'ev': 'st', 'mode': g.players, 'seats': _seats, 'moves': g.history, 'clockS': _clockSec, 'el': (_elapsed * 1000).round()});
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
    final mode = (d['mode'] as num).toInt();
    _clockSec = (d['clockS'] as num?)?.toInt() ?? 0;
    _turnStart = DateTime.now().subtract(Duration(milliseconds: (d['el'] as num?)?.toInt() ?? 0));
    final g = _g;
    if (g == null || g.players != mode || moves.length != g.history.length || !_same(moves, g)) {
      final before = g?.history.length ?? 0;
      final outBefore = g?.out.length ?? 0;
      final prev = g == null || g.players != mode ? null : _snapshot(g);
      _seats = [for (final x in d['seats'] as List) '$x'];
      _mode = mode;
      _g = TurnGame.replay(widget.type, mode, moves);
      if (g == null) _audio.play('start');
      if (prev != null && _g!.history.length == before + 1) {
        _afterMove(prev, outBefore);
      } else {
        _sel = null;
        _targets = [];
        setState(() {});
        if (_g!.over) _finish();
      }
    }
  }

  bool _same(List moves, TurnGame g) {
    for (var k = 0; k < moves.length; k++) {
      final a = [for (final x in moves[k] as List) (x as num).toInt()], b = g.history[k];
      if (a.length != b.length) return false;
      for (var j = 0; j < a.length; j++) {
        if (a[j] != b[j]) return false;
      }
    }
    return true;
  }

  Future<void> _again() async {
    if (widget.solo || _room == null) {
      _start();
      return;
    }
    final res = await createRoom(widget.type, _room!.others, rematchOf: widget.mid);
    if (res != null && mounted) openGame(context, res.$2, res.$1, replace: true);
  }

  // ---------------- pantalla ----------------
  @override
  Widget build(BuildContext context) {
    final g = _g;
    return Scaffold(
      extendBodyBehindAppBar: true,
      backgroundColor: _bg.first,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        foregroundColor: Colors.white,
        elevation: 0,
        title: Text(_dam ? 'DAMAS' : 'CUATRO EN LÍNEA', style: const TextStyle(fontWeight: FontWeight.w900, letterSpacing: 3)),
        actions: [
          if (g != null)
            IconButton(
              iconSize: 30,
              tooltip: _help ? 'Modo ayuda activado: te aviso si dejás fichas para que te las coman' : 'Modo ayuda desactivado',
              onPressed: () async {
                setState(() => _help = !_help);
                _hint(_help ? _dam ? '🛟 Modo ayuda activado: te aviso si una jugada deja fichas en peligro' : '🛟 Modo ayuda activado: te aviso si tu ficha le deja la ganadora a otro' : 'Modo ayuda desactivado');
                try {
                  (await SharedPreferences.getInstance()).setBool(_dam ? 'dam_help' : 'lin_help', _help);
                } catch (_) {}
              },
              icon: Icon(_help ? Icons.health_and_safety_rounded : Icons.health_and_safety_outlined, color: _help ? const Color(0xFF4ADE80) : Colors.white54),
            ),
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
        colors: _bg,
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

  Widget _setup() {
    final humans = _humans.length;
    final can2 = humans <= 2;
    if (!can2) _mode = 4;
    Widget card(int mode, String title, String sub) {
      final on = _mode == mode;
      final enabled = mode == 4 || can2;
      return Expanded(
        child: Opacity(
          opacity: enabled ? 1 : .35,
          child: GestureDetector(
            onTap: enabled ? () => setState(() => _mode = mode) : null,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              margin: const EdgeInsets.all(6),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(20),
                color: on ? _accent : Colors.white.withValues(alpha: .08),
                border: Border.all(color: on ? Colors.white : Colors.white24, width: on ? 3 : 1),
                boxShadow: on ? [BoxShadow(color: _accent.withValues(alpha: .5), blurRadius: 18)] : null,
              ),
              child: Column(children: [
                SizedBox(
                  height: 96,
                  child: AspectRatio(
                    aspectRatio: _dam ? 1 : (mode == 4 ? 9 / 8 : 7 / 6),
                    child: CustomPaint(painter: _dam ? _DamPainter(Damas4(mode), mode, 0, null, const [], 0, null, 0) : _LinPainter(Linea4(mode), 0, null, 0, -1)),
                  ),
                ),
                const SizedBox(height: 8),
                Text(title, style: TextStyle(color: on ? Colors.black : Colors.white, fontWeight: FontWeight.w900, fontSize: 17)),
                Text(sub, textAlign: TextAlign.center, style: TextStyle(color: on ? Colors.black87 : Colors.white70, fontSize: 12)),
              ]),
            ),
          ),
        ),
      );
    }

    final cpus = _mode - min(humans, _mode);
    return ListView(padding: const EdgeInsets.all(16), children: [
      const SizedBox(height: 8),
      Center(child: Text(_dam ? '⚪⚫' : '🔴🔵', style: const TextStyle(fontSize: 52))),
      const SizedBox(height: 10),
      Row(children: [
        card(2, 'De a 2', _dam ? 'Tablero clásico de 8×8' : 'Tablero de 7×6'),
        card(4, 'De a 4', _dam ? 'Tablero en cruz, 12 fichas cada uno' : 'Tablero grande de 9×8'),
      ]),
      const SizedBox(height: 12),
      Center(
        child: Text(
          '${humans == 1 ? 'Vos' : '$humans personas'}${cpus > 0 ? ' + $cpus de la compu' : ''}',
          style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w800),
        ),
      ),
      const SizedBox(height: 6),
      Text(
        _dam
            ? (_mode == 4
                ? 'Blancas, rojas, negras y azules, de a uno por turno. Las fichas avanzan hacia el lado de enfrente y coronan al llegar al borde. Comer es obligatorio; quien se queda sin fichas o sin jugadas sale. Gana el último en pie.'
                : 'Las fichas avanzan en diagonal y comen hacia adelante. Comer es obligatorio y se sigue comiendo; la dama vuela.')
            : (_mode == 4
                ? 'Blancas, rojas, negras y azules tiran de a uno. El primero que junta cuatro seguidas (de costado, de arriba abajo o en diagonal) gana.'
                : 'Las fichas caen hasta abajo. Cuatro seguidas gana.'),
        textAlign: TextAlign.center,
        style: const TextStyle(color: Colors.white70),
      ),
      const SizedBox(height: 16),
      if (cpus > 0) ...[
        const Padding(
          padding: EdgeInsets.only(bottom: 6, left: 4),
          child: Text('COMPU', style: TextStyle(color: Colors.white70, fontWeight: FontWeight.w900, letterSpacing: 2, fontSize: 12)),
        ),
        Wrap(spacing: 8, children: [
          for (final (v, label) in const [(0, '🙂 Fácil'), (1, '😐 Normal'), (2, '😈 Difícil')])
            ChoiceChip(label: Text(label, style: const TextStyle(fontWeight: FontWeight.w800)), selected: _level == v, onSelected: (_) => setState(() => _level = v)),
        ]),
        const SizedBox(height: 12),
      ],
      const Padding(
        padding: EdgeInsets.only(bottom: 6, left: 4),
        child: Text('TIEMPO POR JUGADA', style: TextStyle(color: Colors.white70, fontWeight: FontWeight.w900, letterSpacing: 2, fontSize: 12)),
      ),
      Wrap(spacing: 8, runSpacing: 6, children: [
        for (final (v, label) in const [(0, 'Sin límite'), (15, '⏱ 15 s'), (30, '⏱ 30 s'), (60, '⏱ 1 min'), (120, '⏱ 2 min')])
          ChoiceChip(label: Text(label, style: const TextStyle(fontWeight: FontWeight.w800)), selected: _clockSec == v, onSelected: (_) => setState(() => _clockSec = v)),
      ]),
      if (_clockSec > 0)
        const Padding(
          padding: EdgeInsets.only(top: 6, left: 4),
          child: Text('El tiempo vuelve a empezar en cada jugada. Si se te acaba, la compu mueve por vos.', style: TextStyle(color: Colors.white60, fontSize: 12)),
        ),
      const SizedBox(height: 22),
      if (_saved != null) ...[
        SizedBox(
          height: 56,
          child: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(foregroundColor: Colors.white, side: BorderSide(color: _accent, width: 2), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22))),
            onPressed: _resume,
            icon: const Icon(Icons.restore_rounded),
            label: Text('Seguir la partida guardada (${(_saved!['moves'] as List).length} jugadas)', style: const TextStyle(fontWeight: FontWeight.w900)),
          ),
        ),
        const SizedBox(height: 10),
      ],
      SizedBox(
        height: 62,
        child: FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: _accent, foregroundColor: Colors.black, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22))),
          onPressed: _start,
          icon: const Icon(Icons.play_arrow_rounded, size: 32),
          label: const Text('¡JUGAR!', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900, letterSpacing: 2)),
        ),
      ),
    ]);
  }

  int get _quarter {
    final s = max(0, _mySeat);
    if ((_g?.players ?? 2) == 2) return s == 1 ? 2 : 0;
    return const [0, 3, 2, 1][s];
  }

  Widget _playing(TurnGame g) {
    final mySeat = _mySeat;
    final myTurn = !g.over && g.turn == mySeat;
    final locked = g is Damas4 && g.lock >= 0;
    final status = g.over
        ? (g.winner == null || g.winner! < 0
            ? '🤝 Empate · ${g.endReason}'
            : (_seats[g.winner!] == _me ? '🏆 ¡Ganaste!' : '${mySeat >= 0 && !g.alive[mySeat] ? '😵 Quedaste afuera · ' : '🏆 '}Ganó ${_name(_seats[g.winner!])}'))
        : (myTurn ? (locked ? '⚡ ¡Seguí comiendo!' : '👉 Te toca') : 'Juega ${_name(_seats[g.turn])}${_seats[g.turn] == _cpu ? '…' : ''}');
    final animOn = _anim.isAnimating || (_anim.value > 0 && _anim.value < 1);
    final Widget board;
    if (g is Damas4) {
      board = AspectRatio(
        aspectRatio: 1,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: InteractiveViewer(
            maxScale: g.players == 4 ? 4 : 2,
            panEnabled: !_dragging, // mientras se arrastra una ficha, el tablero no se corre
            child: LayoutBuilder(builder: (context, box) {
              final side = box.maxWidth;
              final mustEat = myTurn ? {for (final m in g.moves(mySeat)) if (m.$3 >= 0) m.$1} : <int>{};
              int sqOf(int dr, int dc) {
                final (r, c) = _fromDisplay(dr, dc, g.size);
                return g.valid(r, c) ? r * g.size + c : -1;
              }

              // también se mueve arrastrando la ficha hasta la casilla
              return BoardDrag(
                cols: g.size,
                rows: g.size,
                color: _accent,
                canStart: (dr, dc) {
                  final sq = sqOf(dr, dc);
                  return sq >= 0 && !g.over && _mySeat >= 0 && Damas4.ownerOf(g.board[sq]) == _mySeat;
                },
                onStart: (dr, dc) {
                  final sq = sqOf(dr, dc);
                  if (sq >= 0 && _sel != sq) _tapCell(sq);
                },
                isTarget: (dr, dc) => g.turn == _mySeat && _targets.contains(sqOf(dr, dc)),
                onDrop: (dr, dc) {
                  final sq = sqOf(dr, dc);
                  if (sq >= 0) _tapCell(sq);
                },
                onDragging: (v) => setState(() => _dragging = v),
                child: GestureDetector(
                onTapUp: (d) {
                  final cell = side / g.size;
                  final (r, c) = _fromDisplay((d.localPosition.dy / cell).floor(), (d.localPosition.dx / cell).floor(), g.size);
                  if (g.valid(r, c)) _tapCell(r * g.size + c);
                },
                child: CustomPaint(size: Size(side, side), painter: _DamPainter(g, g.players, _quarter, _sel, _targets, _tick, animOn ? _fx : null, _anim.value, mustEat: mustEat, danger: _danger, dangerTo: _dangerTo)),
              ),
              );
            }),
          ),
        ),
      );
    } else {
      final l = g as Linea4;
      board = AspectRatio(
        aspectRatio: l.cols / (l.rows + 1),
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: LayoutBuilder(builder: (context, box) {
            // también se juega arrastrando la ficha por arriba y soltándola en la columna
            return BoardDrag(
              cols: l.cols,
              rows: l.rows + 1,
              columnsOnly: true,
              color: mySeat >= 0 ? _col(mySeat) : Colors.white,
              canStart: (dr, dc) => myTurn && !l.over,
              onStart: (dr, dc) {},
              isTarget: (dr, dc) => l.dropRow(dc) != null,
              onDrop: (dr, dc) => _drop(dc),
              child: GestureDetector(
                onTapUp: (d) => _drop((d.localPosition.dx / (box.maxWidth / l.cols)).floor().clamp(0, l.cols - 1)),
                child: CustomPaint(
                  size: Size(box.maxWidth, box.maxHeight),
                  painter: _LinPainter(l, _tick, animOn ? _fx : null, _anim.value, myTurn ? mySeat : -1, colorOf: _col, danger: _danger, dangerTo: _dangerTo),
                ),
              ),
            );
          }),
        ),
      );
    }
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(10, 4, 10, 6),
        child: Wrap(alignment: WrapAlignment.center, spacing: 6, runSpacing: 6, children: [
          for (var s = 0; s < g.players; s++) _playerChip(g, s),
        ]),
      ),
      AnimatedContainer(
        duration: const Duration(milliseconds: 250),
        margin: const EdgeInsets.symmetric(horizontal: 14),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(color: myTurn ? _accent : Colors.white.withValues(alpha: .1), borderRadius: BorderRadius.circular(16)),
        child: Text(status, textAlign: TextAlign.center, style: TextStyle(color: myTurn ? Colors.black : Colors.white, fontWeight: FontWeight.w900, fontSize: 16)),
      ),
      const SizedBox(height: 8),
      Expanded(child: Center(child: board)),
      if (!g.over && (_canUndo || (g is Damas4 && g.players == 4)))
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
          child: Row(children: [
            Expanded(child: g is Damas4 && g.players == 4 ? const Text('Pellizcá para acercar el tablero', style: TextStyle(color: Colors.white54, fontSize: 12)) : const SizedBox()),
            if (_canUndo) _undoBtn(),
          ]),
        ),
      if (g.over)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
          child: Row(children: [
            if (_canUndo) ...[_undoBtn(), const SizedBox(width: 10)],
            if (_host)
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(minimumSize: const Size(0, 56), backgroundColor: _accent, foregroundColor: Colors.black),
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
          ]),
        ),
    ]);
  }

  Widget _undoBtn() => Tooltip(
        message: 'Deshacer mi última jugada',
        child: IconButton.filled(
          iconSize: 30,
          style: IconButton.styleFrom(minimumSize: const Size(56, 56), backgroundColor: Colors.white.withValues(alpha: .16), foregroundColor: Colors.white),
          onPressed: _undo,
          icon: const Icon(Icons.undo_rounded),
        ),
      );

  (int, int) _fromDisplay(int r, int c, int n) {
    var rr = r, cc = c;
    for (var k = 0; k < (4 - _quarter) % 4; k++) {
      final t = rr;
      rr = cc;
      cc = n - 1 - t;
    }
    return (rr, cc);
  }

  Widget _playerChip(TurnGame g, int s) {
    final turn = !g.over && g.turn == s;
    final dead = !g.alive[s];
    final label = _name(_seats.length > s ? _seats[s] : _cpu);
    final left = g is Damas4 ? ' · ${g.count(s)}' : '';
    return AnimatedContainer(
      duration: const Duration(milliseconds: 250),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: turn ? Colors.white : Colors.white.withValues(alpha: .1),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: turn ? _accent : Colors.white24, width: turn ? 3 : 1),
        boxShadow: turn ? [BoxShadow(color: _accent.withValues(alpha: .6), blurRadius: 14)] : null,
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        SizedBox(width: 20, height: 20, child: CustomPaint(painter: _DiscPainter(_col(s)))),
        const SizedBox(width: 6),
        Text('$label${dead ? '' : left}',
            style: TextStyle(color: turn ? Colors.black : Colors.white, fontWeight: FontWeight.w800, decoration: dead ? TextDecoration.lineThrough : null)),
        if (dead) const Text(' ✖', style: TextStyle(color: Color(0xFFF87171), fontWeight: FontWeight.w900)),
        if (_clockSec > 0 && turn) ...[
          const SizedBox(width: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(color: _remaining() < 10 ? const Color(0xFFDC2626) : Colors.black.withValues(alpha: .35), borderRadius: BorderRadius.circular(8)),
            child: Text('${_remaining().ceil() ~/ 60}:${(_remaining().ceil() % 60).toString().padLeft(2, '0')}',
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontFeatures: [FontFeature.tabularFigures()])),
          ),
        ],
      ]),
    );
  }
}

/// Qué cambió con la jugada: fichas que viajan, que se van y que aparecen.
class _Fx {
  final List<(int, int, int)> moves; // desde, hasta, ficha
  final List<(int, int)> gone; // casilla, ficha
  final Set<int> come;
  final int drop; // cuatro en línea: casilla donde cayó la ficha (-1 si no)
  _Fx(this.moves, this.gone, this.come, {this.drop = -1});

  factory _Fx.of(TurnGame g, List<int> prev, {bool undo = false}) {
    if (g is Linea4) {
      final now = g.board;
      final added = [for (var i = 0; i < now.length; i++) if (now[i] >= 0 && prev[i] < 0) i];
      final removed = [for (var i = 0; i < now.length; i++) if (prev[i] >= 0 && now[i] < 0) (i, prev[i])];
      return _Fx(const [], removed, {}, drop: !undo && added.length == 1 ? added.first : -1);
    }
    final now = (g as Damas4).board;
    final v = <int>{}, a = <int>{};
    for (var i = 0; i < now.length; i++) {
      if (prev[i] > 0 && prev[i] != now[i]) v.add(i);
      if (now[i] > 0 && now[i] != prev[i]) a.add(i);
    }
    final moves = <(int, int, int)>[];
    final from = g.lastFrom, to = g.lastTo;
    if (!undo && v.contains(from) && a.contains(to)) {
      moves.add((from, to, prev[from]));
      v.remove(from);
      a.remove(to);
    }
    final n = g.size;
    for (final dest in a.toList()) {
      int? best;
      var bd = 1 << 30;
      for (final src in v) {
        // la misma ficha (o la que coronó al deshacer)
        if (Damas4.ownerOf(prev[src]) != Damas4.ownerOf(now[dest])) continue;
        if (prev[src] != now[dest] && !undo) continue;
        final d = (src ~/ n - dest ~/ n).abs() + (src % n - dest % n).abs();
        if (d < bd) {
          bd = d;
          best = src;
        }
      }
      if (best != null) {
        moves.add((best, dest, prev[best]));
        v.remove(best);
        a.remove(dest);
      }
    }
    return _Fx(moves, [for (final i in v) (i, prev[i])], a);
  }
}

/// Ficha de damas o de cuatro en línea: disco con volumen, borde y (dama) corona dorada.
/// Ficha de mármol pulido: canto biselado, cara con vetas, brillo de laca y (dama) corona dorada.
/// [seed] cambia el dibujo de las vetas para que no todas las fichas sean iguales.
void _drawDisc(Canvas canvas, Offset c, double r, Color color, {bool king = false, double alpha = 1, bool flat = false, int seed = 0}) {
  if (alpha <= 0) return;
  if (alpha < 1) canvas.saveLayer(Rect.fromCircle(center: c, radius: r * 1.6), Paint()..color = Colors.white.withValues(alpha: alpha.clamp(0, 1)));
  final lum = color.computeLuminance();
  final dark = lum < .05, light = lum > .8;
  final rim = dark ? const Color(0xFF0B0F17) : Color.lerp(color, Colors.black, light ? .3 : .45)!;
  if (!flat) canvas.drawCircle(c + Offset(r * .1, r * .18), r * 1.02, Paint()..color = Colors.black.withValues(alpha: .4)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2));
  // canto biselado
  canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color.lerp(rim, Colors.white, .35)!, rim])
            .createShader(Rect.fromCircle(center: c, radius: r)));
  final face = c - Offset(0, r * .05);
  final fr = r * .86;
  // cara de mármol
  canvas.drawCircle(
      face,
      fr,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-.3, -.4),
          radius: 1.15,
          colors: [Color.lerp(color, Colors.white, dark ? .22 : .4)!, color, Color.lerp(color, Colors.black, dark ? .2 : .16)!],
          stops: const [0, .6, 1],
        ).createShader(Rect.fromCircle(center: face, radius: fr)));
  // vetas
  canvas.save();
  canvas.clipPath(Path()..addOval(Rect.fromCircle(center: face, radius: fr)));
  final rnd = Random(seed * 7919 + color.toARGB32());
  final vein = dark || !light ? Colors.white : const Color(0xFF94A3B8);
  for (var k = 0; k < 3; k++) {
    final y0 = face.dy + (rnd.nextDouble() - .5) * fr * 1.6;
    final p = Path()
      ..moveTo(face.dx - fr * 1.1, y0)
      ..cubicTo(face.dx - fr * .4, y0 + (rnd.nextDouble() - .5) * fr * 1.2, face.dx + fr * .3, y0 + (rnd.nextDouble() - .5) * fr * 1.2, face.dx + fr * 1.1, y0 + (rnd.nextDouble() - .5) * fr * .8);
    canvas.drawPath(p, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = r * (.04 + rnd.nextDouble() * .05)
      ..color = vein.withValues(alpha: dark ? .18 : (light ? .35 : .22)));
  }
  canvas.restore();
  // anillo tallado y brillo de laca
  canvas.drawCircle(face, fr * .7, Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = r * .07
    ..color = Colors.black.withValues(alpha: dark ? .35 : .14));
  canvas.drawCircle(face, fr * .7 + r * .05, Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = r * .03
    ..color = Colors.white.withValues(alpha: dark ? .2 : .35));
  canvas.drawOval(Rect.fromCenter(center: face + Offset(-fr * .25, -fr * .42), width: fr * .9, height: fr * .38), Paint()
    ..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.white.withValues(alpha: dark ? .35 : .6), Colors.white.withValues(alpha: 0)])
        .createShader(Rect.fromCenter(center: face + Offset(-fr * .25, -fr * .42), width: fr * .9, height: fr * .38)));
  if (king) {
    final s = r * .5;
    final o = face;
    final crown = Path()
      ..moveTo(o.dx - s, o.dy + s * .55)
      ..lineTo(o.dx - s, o.dy - s * .35)
      ..lineTo(o.dx - s * .5, o.dy + s * .05)
      ..lineTo(o.dx, o.dy - s * .6)
      ..lineTo(o.dx + s * .5, o.dy + s * .05)
      ..lineTo(o.dx + s, o.dy - s * .35)
      ..lineTo(o.dx + s, o.dy + s * .55)
      ..close();
    canvas.drawPath(crown, Paint()..color = Colors.black.withValues(alpha: .35)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2));
    canvas.drawPath(
        crown,
        Paint()
          ..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFFFF3B0), Color(0xFFFACC15), Color(0xFFB45309)])
              .createShader(Rect.fromCenter(center: o, width: s * 2, height: s * 1.2)));
    canvas.drawPath(crown, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = r * .06
      ..strokeJoin = StrokeJoin.round
      ..color = const Color(0xFF78350F));
  }
  if (alpha < 1) canvas.restore();
}

void _burst(Canvas canvas, Offset c, double cell, double k, Color color) {
  canvas.drawCircle(c, cell * (.3 + .5 * k), Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = cell * .08 * (1 - k)
    ..color = Colors.white.withValues(alpha: 1 - k));
  for (var j = 0; j < 10; j++) {
    final a = j * pi / 5 + .3, d = cell * (.25 + .6 * k);
    canvas.drawCircle(c + Offset(cos(a) * d, sin(a) * d), cell * .07 * (1 - k) + .5, Paint()..color = (j.isEven ? color : const Color(0xFFFFE08A)).withValues(alpha: 1 - k));
  }
}

class _DamPainter extends CustomPainter {
  final Damas4 g;
  final int players, quarter, tick;
  final int? sel;
  final List<int> targets;
  final _Fx? fx;
  final double t;
  final Set<int> mustEat;
  final List<int> danger;
  final int dangerTo;
  _DamPainter(this.g, this.players, this.quarter, this.sel, this.targets, this.tick, this.fx, this.t, {this.mustEat = const {}, this.danger = const [], this.dangerTo = -1});

  Color col(int s) => players == 4 ? _colors4[s] : _colors2[s];

  @override
  void paint(Canvas canvas, Size size) {
    final fx = this.fx;
    final n = g.size;
    final cell = size.width / n;
    Rect rectOf(int sq) {
      var r = sq ~/ n, c = sq % n;
      for (var k = 0; k < quarter; k++) {
        final tt = r;
        r = c;
        c = n - 1 - tt;
      }
      return Rect.fromLTWH(c * cell, r * cell, cell, cell);
    }

    const light = Color(0xFFEBCB97), dark = Color(0xFF6B3A1C);
    // marco de madera oscura alrededor de cada casilla válida (da el borde del tablero)
    for (var i = 0; i < n * n; i++) {
      if (!g.valid(i ~/ n, i % n)) continue;
      final rr = rectOf(i);
      canvas.drawRect(rr.inflate(cell * .22).shift(Offset(cell * .08, cell * .14)), Paint()..color = const Color(0x55000000)..maskFilter = MaskFilter.blur(BlurStyle.normal, cell * .15));
    }
    for (var i = 0; i < n * n; i++) {
      if (!g.valid(i ~/ n, i % n)) continue;
      final rr = rectOf(i).inflate(cell * .2);
      canvas.drawRect(
          rr,
          Paint()
            ..shader = const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF5A2E12), Color(0xFF3B1D0B)])
                .createShader(Offset.zero & size));
    }
    for (var i = 0; i < n * n; i++) {
      final r = i ~/ n, c = i % n;
      if (!g.valid(r, c)) continue;
      var color = (r + c).isOdd ? dark : light;
      if (fx == null && (i == g.lastFrom || i == g.lastTo)) color = Color.lerp(color, const Color(0xFFF6F669), .45)!;
      if (i == sel) color = Color.lerp(color, const Color(0xFF7FC97F), .7)!;
      if (danger.contains(i)) color = Color.lerp(color, const Color(0xFFEF4444), .75)!;
      final sq = rectOf(i);
      final odd = (r + c).isOdd;
      canvas.drawRect(
          sq,
          Paint()
            ..shader = LinearGradient(
              begin: odd ? Alignment.topLeft : Alignment.topCenter,
              end: odd ? Alignment.bottomRight : Alignment.bottomCenter,
              colors: [Color.lerp(color, Colors.white, .12)!, color, Color.lerp(color, Colors.black, .12)!],
            ).createShader(sq));
      // vetas de la madera
      final grain = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = cell * .025
        ..color = (odd ? Colors.black : const Color(0xFF8B5A2B)).withValues(alpha: odd ? .18 : .16);
      for (var k = 0; k < 3; k++) {
        final y = sq.top + sq.height * (.22 + k * .28) + sin((i * 3 + k) * 1.7) * cell * .05;
        canvas.drawPath(
            Path()
              ..moveTo(sq.left, y)
              ..quadraticBezierTo(sq.center.dx, y + sin(i + k * 2.0) * cell * .08, sq.right, y + cos(i * .7 + k) * cell * .04),
            grain);
      }
    }
    // laca: un brillo suave sobre el tablero (solo donde hay casillas)
    final area = Path();
    for (var i = 0; i < n * n; i++) {
      if (g.valid(i ~/ n, i % n)) area.addRect(rectOf(i));
    }
    canvas.save();
    canvas.clipPath(area);
    canvas.drawRect(
        Offset.zero & size,
        Paint()
          ..blendMode = BlendMode.softLight
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Colors.white.withValues(alpha: .35), Colors.white.withValues(alpha: 0), Colors.black.withValues(alpha: .25)],
          ).createShader(Offset.zero & size));
    canvas.restore();
    // franja de color en el borde de salida de cada jugador (de 4)
    if (players == 4) {
      for (var st = 0; st < 4; st++) {
        final ends = switch (st) { 0 => (13 * n + 3, 13 * n + 10), 1 => (3 * n, 10 * n), 2 => (3, 10), _ => (3 * n + 13, 10 * n + 13) };
        final rr = rectOf(ends.$1).expandToInclude(rectOf(ends.$2));
        final w = cell * .14;
        final Rect band;
        if (rr.bottom >= size.height - 1) {
          band = Rect.fromLTWH(rr.left, rr.bottom - w, rr.width, w);
        } else if (rr.top <= 1) {
          band = Rect.fromLTWH(rr.left, rr.top, rr.width, w);
        } else if (rr.left <= 1) {
          band = Rect.fromLTWH(rr.left, rr.top, w, rr.height);
        } else {
          band = Rect.fromLTWH(rr.right - w, rr.top, w, rr.height);
        }
        canvas.drawRect(band, Paint()..color = col(st));
        canvas.drawRect(band, Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = Colors.black.withValues(alpha: .4));
      }
    }
    final hidden = <int>{if (fx != null) ...[for (final m in fx.moves) m.$2, ...fx.come]};
    final rad = cell * .38;
    final pulse = .5 + .5 * sin(tick * .8);
    for (var i = 0; i < n * n; i++) {
      final p = g.board[i];
      if (p <= 0 || hidden.contains(i)) continue;
      final c = rectOf(i).center;
      if (mustEat.contains(i)) {
        canvas.drawCircle(c, rad * (1.12 + .1 * pulse), Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = cell * .07
          ..color = const Color(0xFFFFD54F));
      }
      _drawDisc(canvas, c, rad, col(Damas4.ownerOf(p)), king: Damas4.typeOf(p) == Damas4.king, seed: i);
    }
    if (fx != null) {
      final p = Curves.easeInOutCubic.transform(min(1, t / .75));
      for (final (sq, piece) in fx.gone) {
        final c = rectOf(sq).center;
        final color = col(Damas4.ownerOf(piece));
        if (fx.moves.isEmpty || t < .4) {
          _drawDisc(canvas, c, rad, color, king: Damas4.typeOf(piece) == Damas4.king, alpha: fx.moves.isEmpty ? 1 - t : 1);
        } else {
          final k = ((t - .4) / .6).clamp(0.0, 1.0);
          _drawDisc(canvas, c, rad * (1 + .4 * k), color, king: Damas4.typeOf(piece) == Damas4.king, alpha: 1 - k);
          _burst(canvas, c, cell, k, color);
        }
      }
      for (final sq in fx.come) {
        final piece = g.board[sq];
        if (piece > 0) _drawDisc(canvas, rectOf(sq).center, rad, col(Damas4.ownerOf(piece)), king: Damas4.typeOf(piece) == Damas4.king, alpha: t);
      }
      for (final (from, to, piece) in fx.moves) {
        final a = rectOf(from).center, b = rectOf(to).center;
        final lift = sin(pi * p);
        final c = Offset.lerp(a, b, p)! - Offset(0, cell * .22 * lift);
        final shown = t >= .75 && g.board[to] > 0 ? g.board[to] : piece;
        _drawDisc(canvas, c, rad * (1 + .14 * lift), col(Damas4.ownerOf(shown)), king: Damas4.typeOf(shown) == Damas4.king);
      }
    }
    for (final d in danger) {
      canvas.drawRect(rectOf(d).deflate(cell * .04), Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = cell * (.07 + .04 * pulse)
        ..color = const Color(0xFFDC2626));
    }
    if (dangerTo >= 0) {
      final c = rectOf(dangerTo).center;
      canvas.drawCircle(c, cell * .3, Paint()..color = const Color(0x55DC2626));
      canvas.drawCircle(c, cell * .3, Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = cell * .06
        ..color = const Color(0xFFDC2626));
    }
    for (final tq in targets) {
      canvas.drawCircle(rectOf(tq).center, cell * .16 * (.85 + .15 * pulse), Paint()..color = const Color(0xAA166534));
    }
  }

  @override
  bool shouldRepaint(_DamPainter old) => true;
}

/// Cuatro en línea: panel de vidrio oscuro con bordes de neón y fichas que brillan.
class _LinPainter extends CustomPainter {
  final Linea4 g;
  final int tick, ghostSeat;
  final _Fx? fx;
  final double t;
  final Color Function(int)? colorOf;
  final List<int> danger;
  final int dangerTo;
  _LinPainter(this.g, this.tick, this.fx, this.t, this.ghostSeat, {this.colorOf, this.danger = const [], this.dangerTo = -1});

  Color col(int s) => colorOf?.call(s) ?? (g.players == 4 ? _colors4[s] : _colors2[s]);

  static Paint _glow(Color c, double sigma, {double alpha = 1}) => Paint()
    ..color = c.withValues(alpha: alpha)
    ..maskFilter = MaskFilter.blur(BlurStyle.normal, sigma);

  /// Ficha de neón: halo de su color (las negras, plateado), cuerpo con volumen y reflejo.
  static void neonDisc(Canvas canvas, Offset c, double r, Color color, {double alpha = 1}) {
    if (alpha <= 0) return;
    final dark = color.computeLuminance() < .05;
    final halo = dark ? const Color(0xFF94A3B8) : color;
    canvas.drawCircle(c, r * 1.12, _glow(halo, r * .35, alpha: .75 * alpha));
    canvas.drawCircle(
        c,
        r,
        Paint()
          ..shader = RadialGradient(
            center: const Alignment(-.3, -.4),
            radius: 1,
            colors: [
              Color.lerp(color, Colors.white, dark ? .35 : .5)!.withValues(alpha: alpha),
              color.withValues(alpha: alpha),
              Color.lerp(color, Colors.black, dark ? .4 : .35)!.withValues(alpha: alpha),
            ],
            stops: const [0, .6, 1],
          ).createShader(Rect.fromCircle(center: c, radius: r)));
    canvas.drawCircle(c, r * .66, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = r * .1
      ..color = (dark ? Colors.white24 : Colors.black.withValues(alpha: .16)).withValues(alpha: (dark ? .24 : .16) * alpha));
    canvas.drawCircle(c, r, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = r * .08
      ..color = halo.withValues(alpha: .9 * alpha));
    canvas.drawArc(Rect.fromCircle(center: c, radius: r * .78), pi * 1.1, pi * .4, false, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = r * .1
      ..strokeCap = StrokeCap.round
      ..color = Colors.white.withValues(alpha: .55 * alpha));
  }

  @override
  void paint(Canvas canvas, Size size) {
    final cw = size.width / g.cols;
    final top = size.height - cw * g.rows; // espacio arriba para la ficha que cae
    final rad = cw * .38;
    Offset center(int cell) => Offset((cell % g.cols + .5) * cw, top + (cell ~/ g.cols + .5) * cw);
    final drop = fx?.drop ?? -1;
    final win = g.line.toSet();
    final pulse = .5 + .5 * sin(tick * .7);
    const edge = Color(0xFFA855F7), edge2 = Color(0xFF22D3EE);
    final panelRect = Rect.fromLTWH(0, top, size.width, cw * g.rows);
    final panel = RRect.fromRectAndRadius(panelRect, Radius.circular(cw * .35));
    // panel de vidrio con borde de neón (violeta a celeste)
    canvas.drawRRect(panel.inflate(2), _glow(edge, 16, alpha: .55));
    canvas.drawRRect(panel, Paint()..color = const Color(0xD90B1026));
    canvas.drawRRect(
        panel,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2
          ..shader = const LinearGradient(colors: [edge, edge2]).createShader(panelRect));
    // huecos
    for (var i = 0; i < g.board.length; i++) {
      final c = center(i);
      canvas.drawCircle(c, rad * 1.08, Paint()..color = const Color(0xFF020617));
      canvas.drawCircle(c, rad * 1.08, Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = edge2.withValues(alpha: .22));
    }
    // fichas
    for (var i = 0; i < g.board.length; i++) {
      final s = g.board[i];
      if (s < 0 || i == drop) continue;
      neonDisc(canvas, center(i), rad, col(s));
    }
    if (fx != null) {
      for (final (sq, s) in fx!.gone) {
        neonDisc(canvas, center(sq) + Offset(0, cw * 2 * t), rad, col(s), alpha: 1 - t);
      }
    }
    // la que cae (rebota al llegar)
    if (drop >= 0 && fx != null) {
      final to = center(drop);
      final from = Offset(to.dx, top - cw * .5);
      final p = Curves.bounceOut.transform(min(1, t / .85));
      neonDisc(canvas, Offset.lerp(from, to, p)!, rad, col(g.board[drop]));
    }
    // reflejo del vidrio por encima de todo
    canvas.save();
    canvas.clipRRect(panel);
    canvas.drawRect(
        Rect.fromLTWH(0, top, size.width, cw * g.rows * .5),
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Colors.white.withValues(alpha: .09), Colors.white.withValues(alpha: 0)],
          ).createShader(Rect.fromLTWH(0, top, size.width, cw * g.rows * .5)));
    canvas.restore();
    // ganadoras: anillo dorado que late
    for (final i in win) {
      canvas.drawCircle(center(i), rad * (1.15 + .1 * pulse), _glow(const Color(0xFFFDE047), 6, alpha: .9));
      canvas.drawCircle(center(i), rad * (1.12 + .08 * pulse), Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = cw * .07
        ..color = const Color(0xFFFDE047));
    }
    // última ficha
    if (g.lastCell >= 0 && fx == null && win.isEmpty) {
      canvas.drawCircle(center(g.lastCell), rad * .3, _glow(Colors.white, 4, alpha: .8));
      canvas.drawCircle(center(g.lastCell), rad * .16, Paint()..color = Colors.white);
    }
    // modo ayuda: dónde caería mi ficha y dónde podría ganar otro (en rojo)
    if (dangerTo >= 0 && ghostSeat >= 0) neonDisc(canvas, center(dangerTo), rad, col(ghostSeat), alpha: .5);
    for (final d in danger) {
      canvas.drawCircle(center(d), rad * 1.1, _glow(const Color(0xFFEF4444), 8, alpha: .5 + .4 * pulse));
      canvas.drawCircle(center(d), rad * (1.05 + .08 * pulse), Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = cw * .08
        ..color = const Color(0xFFEF4444));
    }
    // fichas listas para tirar (cuando me toca)
    if (ghostSeat >= 0 && !g.over && top > cw * .5) {
      for (final c in g.freeCols) {
        neonDisc(canvas, Offset((c + .5) * cw, top - cw * .5), rad * .32, col(ghostSeat), alpha: .45 + .35 * pulse);
      }
    }
  }

  @override
  bool shouldRepaint(_LinPainter old) => true;
}

class _DiscPainter extends CustomPainter {
  final Color color;
  _DiscPainter(this.color);
  @override
  void paint(Canvas canvas, Size size) => _drawDisc(canvas, size.center(Offset.zero), size.width * .45, color, flat: true);
  @override
  bool shouldRepaint(_DiscPainter old) => old.color != color;
}

/// Nombre del color de cada asiento (para textos).
String board4ColorName(int players, int seat) => players == 4 ? _colorNames4[seat] : (seat == 0 ? 'blancas' : 'negras');
