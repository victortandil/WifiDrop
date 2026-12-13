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
import 'playing_cards.dart';
import 'spanish_cards.dart';
import 'truco.dart';

const _cpu = 'cpu';
const _gold = Color(0xFFD4AF37);
const _teamCols = [Color(0xFF38BDF8), Color(0xFFF472B6)];

/// Truco argentino de 2 o de 4 (en parejas), con la compu en los lugares libres.
class TrucoPage extends StatefulWidget {
  final String peerId, mid;
  final bool solo;
  const TrucoPage({super.key, required this.peerId, required this.mid, this.solo = false});

  /// Pruebas: '' (elegir), '2', '4', 'c' (me cantaron truco).
  static String demo = '';

  @override
  State<TrucoPage> createState() => _TrucoPageState();
}

class _TrucoPageState extends State<TrucoPage> {
  final _audio = GameAudio.instance;
  final _rnd = Random();
  LiveRoom? _room;
  StreamSubscription? _sub;
  Timer? _timer;
  int _tick = 0;

  int _players = 2, _level = 1, _target = 30, _clockSec = 0;
  bool _flor = false;
  List<String> _seats = [];
  Truco? _g;
  bool _thinking = false, _endShown = false, _waitingNext = false, _cached = false;
  int _confetti = 0;
  String _bubble = '';
  int _bubbleSeat = -1, _bubbleAt = -100;
  DateTime _turnStart = DateTime.now();
  Map<String, dynamic>? _saved;

  String get _me => appState.me.id;
  bool get _host => widget.solo || TrucoPage.demo.isNotEmpty || (_room?.isHost ?? true);
  List<String> get _humans => widget.solo || _room == null ? [_me] : _room!.players;
  int get _mySeat => _seats.indexOf(_me);
  int get _myTeam => max<int>(0, _mySeat) % 2;
  double get _left => max(0, _clockSec - DateTime.now().difference(_turnStart).inMilliseconds / 1000);
  String _name(int s) {
    final id = _seats[s];
    if (id == _cpu) return _seats.length == 2 ? 'Compu' : 'Compu ${[for (var k = 0; k <= s; k++) if (_seats[k] == _cpu) k].length}';
    return id == _me ? 'Vos' : (_room?.name(id) ?? 'Jugador');
  }

  String _teamName(int t) => t == _myTeam ? 'Nosotros' : 'Ellos';
  String _fix(String e) {
    var r = e.replaceAll('Nosotros', '\u0000').replaceAll('Ellos', _teamName(1)).replaceAll('\u0000', _teamName(0));
    for (var s = 0; s < _seats.length; s++) {
      r = r.replaceAll('J${s + 1}', _name(s));
    }
    return r;
  }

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
    final demo = TrucoPage.demo;
    if (demo.isNotEmpty) {
      _players = demo == '4' ? 4 : 2;
      _seats = [_me, for (var k = 1; k < _players; k++) _cpu];
      final g = Truco(_players, 12, target: 30);
      g.score = [7, 11];
      final r = Random(3);
      // jugar hasta que me toque con alguna carta ya tirada
      for (var k = 0; k < 30 && !g.handOver; k++) {
        if (g.actor == 0 && g.tricks.first.isNotEmpty) break;
        if (g.actor == 0) {
          g.apply(0, [0, g.hands[0].first]);
        } else {
          final m = g.cpu(g.actor, r);
          g.apply(g.actor, m[0] == 1 ? [0, g.hands[g.actor].first] : m);
        }
      }
      if (demo == 'c' && !g.handOver) {
        // la compu me canta truco
        if (g.actor != 0) g.apply(g.actor, [0, g.hands[g.actor].first]);
      }
      _g = g;
      if (demo == 'c' && g.trucoOption(g.turn) == Truco.truco && g.turn != 0) {
        g.apply(g.turn, [1, Truco.truco]);
        _bubble = '¡TRUCO!';
        _bubbleSeat = 1;
        _bubbleAt = 0;
      }
      return;
    }
    if (!widget.solo) {
      final g = _game;
      if (g != null) {
        _room = LiveRoom.of(g, widget.mid, _me)..start();
        _sub = _room!.stream.listen(_onLive);
        _players = _room!.players.length > 2 ? 4 : 2;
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
      precacheSpanish(context);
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

  // ---------------- guardar (solo) ----------------
  Future<void> _loadSave() async {
    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.getString('truco_solo');
      if (raw == null) return;
      final j = jsonDecode(raw) as Map<String, dynamic>;
      final g = Truco.replay((j['n'] as num).toInt(), (j['seed'] as num).toInt(), (j['t'] as num).toInt(), j['f'] == true, j['moves'] as List);
      if (g.over) return;
      if (mounted && _g == null) setState(() => _saved = j);
    } catch (_) {}
  }

  void _resume() {
    final j = _saved!;
    setState(() {
      _target = (j['t'] as num).toInt();
      _flor = j['f'] == true;
      _level = (j['lv'] as num?)?.toInt() ?? 1;
      _clockSec = (j['clockS'] as num?)?.toInt() ?? 0;
      _seats = [for (final x in j['seats'] as List) '$x'];
      _g = Truco.replay((j['n'] as num).toInt(), (j['seed'] as num).toInt(), _target, _flor, j['moves'] as List);
      _saved = null;
      _endShown = false;
      _turnStart = DateTime.now();
    });
    _audio.play('start');
  }

  Future<void> _save() async {
    final g = _g;
    if (!widget.solo || g == null || TrucoPage.demo.isNotEmpty) return;
    try {
      final p = await SharedPreferences.getInstance();
      if (g.over) {
        await p.remove('truco_solo');
        return;
      }
      await p.setString('truco_solo',
          jsonEncode({'n': g.players, 'seed': g.seed, 't': g.target, 'f': g.flor, 'seats': _seats, 'moves': g.history, 'lv': _level, 'clockS': _clockSec}));
    } catch (_) {}
  }

  // ---------------- partida ----------------
  void _start() {
    final humans = _humans;
    final n = humans.length > 2 ? 4 : _players;
    final seats = List.filled(n, _cpu);
    // de a 4: las personas se reparten en parejas contrarias primero (0, 1, 2, 3)
    final order = n == 4 ? [0, 1, 2, 3] : [0, 1];
    for (var k = 0; k < humans.length && k < n; k++) {
      seats[order[k]] = humans[k];
    }
    setState(() {
      _seats = seats;
      _g = Truco(n, _rnd.nextInt(1 << 30), target: _target, flor: _flor);
      _endShown = false;
      _saved = null;
      _turnStart = DateTime.now();
    });
    _audio.play('start');
    _send();
  }

  void _loop() {
    if (!mounted) return;
    _tick++;
    final g = _g;
    if (g == null) return;
    if (_host && !g.over && !g.handOver && _clockSec > 0 && _seats[g.actor] != _cpu && _left <= 0) {
      final s = g.actor;
      if (_seats[s] == _me) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(const SnackBar(behavior: SnackBarBehavior.floating, content: Text('⏱ Se te terminó el tiempo: la compu jugó por vos')));
      }
      _doMove(s, g.cpu(s, _rnd, level: 1));
      return;
    }
    if (_host && !g.over && !_thinking) {
      if (g.handOver) {
        if (!_waitingNext) {
          _waitingNext = true;
          final n = g.history.length;
          Future.delayed(const Duration(milliseconds: 4200), () {
            _waitingNext = false;
            if (mounted && _g == g && g.history.length == n && g.handOver && !g.over) _doMove(0, [-1]);
          });
        }
      } else if (_seats[g.actor] == _cpu) {
        _thinking = true;
        final n = g.history.length;
        final who = g.actor;
        Future.delayed(Duration(milliseconds: 900 + _rnd.nextInt(900)), () {
          if (!mounted || _g != g || g.history.length != n || g.over || g.handOver || g.actor != who) {
            _thinking = false;
            return;
          }
          _doMove(who, g.cpu(who, _rnd, level: _level));
          _thinking = false;
        });
      }
    }
    if (_room != null && _host && _tick % 8 == 0) _send();
    setState(() {});
  }

  void _doMove(int seat, List<int> m) {
    final g = _g!;
    if (!g.apply(seat, m)) return;
    _turnStart = DateTime.now();
    _after(seat, m);
    _send();
    _save();
  }

  void _after(int seat, List<int> m) {
    final g = _g!;
    switch (m[0]) {
      case 0:
        _audio.play('place', volume: .7);
        if (g.tricks.isNotEmpty && g.tricks.last.isEmpty && g.trickWinner.isNotEmpty && !g.handOver) _audio.play('tap', volume: .5);
      case 1:
        _say(seat, '¡${Truco.callNames[m[1]].toUpperCase()}!');
        _audio.play(m[1] >= Truco.truco ? 'boom' : 'shake', volume: .8);
        HapticFeedback.mediumImpact();
      case 2:
        _say(seat, '¡QUIERO!');
        _audio.play('good', volume: .7);
      case 3:
        _say(seat, 'NO QUIERO');
        _audio.play('bad', volume: .6);
      case 4:
        _say(seat, 'ME VOY AL MAZO');
        _audio.play('splash', volume: .6);
      case -1:
        _audio.play('shake', volume: .6);
    }
    if (g.handOver && m[0] != -1) {
      final mine = g.lastHandTeam == _myTeam;
      Future.delayed(const Duration(milliseconds: 500), () => _audio.play(mine ? 'crown' : 'bad', volume: .7));
    }
    if (g.over) _finish();
  }

  void _say(int seat, String text) {
    _bubble = text;
    _bubbleSeat = seat;
    _bubbleAt = _tick;
  }

  void _finish() {
    if (_endShown) return;
    _endShown = true;
    final g = _g!;
    final won = g.winner == _myTeam;
    Future.delayed(const Duration(milliseconds: 700), () => _audio.play(won ? 'win' : 'lose'));
    if (won) _confetti++;
    if (_room != null && _host) {
      final w = [for (var s = 0; s < _seats.length; s++) if (s % 2 == g.winner && _seats[s] != _cpu) _seats[s]];
      _room!.record(w.isEmpty ? 'empate' : w.first, {for (var s = 0; s < _seats.length; s++) if (_seats[s] != _cpu) _seats[s]: g.score[s % 2]});
    }
  }

  void _act(List<int> m) {
    final g = _g;
    if (g == null || g.handOver || _mySeat < 0) return;
    HapticFeedback.selectionClick();
    if (_host) {
      _doMove(_mySeat, m);
      return;
    }
    if (!g.apply(_mySeat, m)) return;
    _turnStart = DateTime.now();
    _after(_mySeat, m);
    final n = g.history.length - 1;
    for (final ms in const [0, 600, 1800]) {
      Future.delayed(Duration(milliseconds: ms), () {
        if (_g == g) _room?.sendHost({'ev': 'mv', 'n': n, 'm': m});
      });
    }
    setState(() {});
  }

  // ---------------- red ----------------
  Future<void> _send() async {
    final room = _room, g = _g;
    if (room == null || !room.isHost || g == null) return;
    await room.send({
      'ev': 'st',
      'n': g.players,
      'seed': g.seed,
      't': g.target,
      'f': g.flor,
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
        final s = _seats.indexOf(src);
        if (n == g.history.length && s >= 0 && g.apply(s, m)) {
          _turnStart = DateTime.now();
          _after(s, m);
          _send();
        } else {
          _send();
        }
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
      _seats = [for (final x in d['seats'] as List) '$x'];
      _g = Truco.replay((d['n'] as num).toInt(), seed, (d['t'] as num).toInt(), d['f'] == true, moves);
      if (g == null || g.seed != seed) {
        _endShown = false;
        _audio.play('start');
      }
      if (grew) {
        _after(_g!.movers.last, [for (final x in moves.last as List) (x as num).toInt()]);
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
    final res = await createRoom('truco', _room!.others, rematchOf: widget.mid);
    if (res != null && mounted) openGame(context, res.$2, res.$1, replace: true);
  }

  // ---------------- pantalla ----------------
  @override
  Widget build(BuildContext context) {
    final g = _g;
    return Scaffold(
      extendBodyBehindAppBar: true,
      backgroundColor: const Color(0xFF052E16),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        foregroundColor: Colors.white,
        elevation: 0,
        title: const Text('TRUCO', style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: 4)),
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
      body: Stack(children: [
        const Positioned.fill(child: FeltMat()),
        SafeArea(child: g == null ? (_host ? _setup() : _waiting()) : _playing(g)),
        Positioned.fill(child: Confetti(shot: _confetti)),
      ]),
    );
  }

  Widget _waiting() => Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const SizedBox(width: 44, height: 44, child: CircularProgressIndicator(color: _gold, strokeWidth: 4)),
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
    if (humans > 2) _players = 4;
    return ListView(padding: const EdgeInsets.fromLTRB(24, 30, 24, 24), children: [
      SizedBox(
        height: 112,
        child: Stack(alignment: Alignment.center, children: [
          for (var k = 0; k < 4; k++)
            Transform.translate(
              offset: Offset((k - 1.5) * 34, 0),
              child: Transform.rotate(angle: (k - 1.5) * .14, child: SpanishCard(id: const [0, 12, 6, 30][k], up: true, w: 62)),
            ),
        ]),
      ),
      const SizedBox(height: 10),
      const Text('El truco de siempre: envido, real envido, falta envido, truco, retruco y vale cuatro. Se juega con la baraja de 40.',
          textAlign: TextAlign.center, style: TextStyle(color: Colors.white)),
      _lbl('JUGADORES'),
      _chips([if (humans <= 2) (2, 'Uno contra uno'), (4, 'De a 4 (parejas)')], _players, (v) => _players = v),
      if ((_players == 2 ? 2 : 4) > humans) ...[
        _lbl('COMPU'),
        _chips(const [(0, '🙂 Fácil'), (1, '😐 Normal'), (2, '😈 Difícil')], _level, (v) => _level = v),
      ],
      _lbl('SE JUEGA A'),
      _chips(const [(15, '15 (sin buenas)'), (30, '30 (malas y buenas)')], _target, (v) => _target = v),
      _lbl('FLOR'),
      _chips(const [(0, 'Sin flor'), (1, 'Con flor')], _flor ? 1 : 0, (v) => _flor = v == 1),
      _lbl('TIEMPO POR JUGADA'),
      _chips(const [(0, 'Sin límite'), (15, '⏱ 15 s'), (30, '⏱ 30 s'), (60, '⏱ 1 min')], _clockSec, (v) => _clockSec = v),
      const SizedBox(height: 22),
      if (_saved != null) ...[
        SizedBox(
          height: 56,
          child: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(foregroundColor: Colors.white, side: const BorderSide(color: _gold, width: 2), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22))),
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
          style: FilledButton.styleFrom(backgroundColor: _gold, foregroundColor: Colors.black, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22))),
          onPressed: _start,
          icon: const Icon(Icons.play_arrow_rounded, size: 32),
          label: const Text('¡A JUGAR!', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900, letterSpacing: 2)),
        ),
      ),
    ]);
  }

  /// Posición de cada asiento visto desde el mío (yo abajo).
  Alignment _spot(Truco g, int s) {
    final rel = (s - max<int>(0, _mySeat) + g.players) % g.players;
    if (g.players == 2) return rel == 0 ? const Alignment(0, 1) : const Alignment(0, -1);
    return const [Alignment(0, 1), Alignment(1, 0), Alignment(0, -1), Alignment(-1, 0)][rel];
  }

  Widget _playing(Truco g) {
    final me = _mySeat;
    return Column(children: [
      _scoreboard(g),
      Expanded(child: LayoutBuilder(builder: (context, box) => _table(g, box.maxWidth, box.maxHeight))),
      if (me >= 0) _myHand(g, me),
      _actions(g, me),
    ]);
  }

  Widget _scoreboard(Truco g) {
    Widget side(int t) => Expanded(
          child: Column(children: [
            Text(_teamName(t), style: TextStyle(color: _teamCols[t == _myTeam ? 0 : 1], fontWeight: FontWeight.w900)),
            const SizedBox(height: 2),
            SizedBox(height: 34, child: CustomPaint(painter: _Fosforos(g.score[t], g.target), size: const Size(150, 34))),
            Text('${g.score[t]}${g.target == 30 ? (g.score[t] >= 15 ? ' (buenas)' : ' (malas)') : ''}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900)),
          ]),
        );
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 0),
      padding: const EdgeInsets.symmetric(vertical: 6),
      decoration: BoxDecoration(color: Colors.black.withValues(alpha: .45), borderRadius: BorderRadius.circular(16), border: Border.all(color: _gold.withValues(alpha: .6))),
      child: Row(children: [
        side(_myTeam),
        Column(children: [
          Text('a ${g.target}', style: const TextStyle(color: Colors.white54, fontSize: 11)),
          if (g.trucoLevel > 1) Text(['', '', 'Truco', 'Retruco', 'Vale 4'][g.trucoLevel], style: const TextStyle(color: Color(0xFFFDE68A), fontWeight: FontWeight.w900)),
          if (_clockSec > 0 && !g.handOver) Text('⏱ ${_left.ceil()}', style: TextStyle(color: _left < 6 ? const Color(0xFFF87171) : Colors.white, fontWeight: FontWeight.w900)),
        ]),
        side(1 - _myTeam),
      ]),
    );
  }

  Widget _table(Truco g, double w, double h) {
    final cw = min(52.0, w / 7.5);
    final children = <Widget>[];
    for (var s = 0; s < g.players; s++) {
      final a = _spot(g, s);
      final me = s == _mySeat;
      final turn = !g.handOver && g.actor == s;
      // nombre y cartas en la mano (los demás, boca abajo)
      if (!me) {
        children.add(Align(
          alignment: a,
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Row(mainAxisSize: MainAxisSize.min, children: [
                for (var k = 0; k < g.hands[s].length; k++) Padding(padding: const EdgeInsets.symmetric(horizontal: 1), child: SpanishCard(id: 0, up: false, w: 22)),
              ]),
              const SizedBox(height: 3),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: .55),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: turn ? _teamCols[s % 2 == _myTeam ? 0 : 1] : Colors.white24, width: turn ? 2 : 1),
                ),
                child: Text('${_name(s)}${s == g.mano ? ' · mano' : ''}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12)),
              ),
            ]),
          ),
        ));
      }
      // cartas tiradas: en fila hacia el centro, la ganadora de cada baza se marca
      final played = g.played[s];
      final toward = Offset(-a.x, -a.y);
      final cx = w / 2 + a.x * w * (g.players == 2 ? .0 : .17), cy = h / 2 + a.y * h * .2;
      for (var k = 0; k < played.length; k++) {
        final won = k < g.trickWinner.length && g.trickWinner[k] == s % 2 && g.tricks[k].map((e) => Truco.power(e.$2)).reduce(max<int>) == Truco.power(played[k]);
        final dx = (k - (played.length - 1) / 2) * cw * .62;
        final pos = Offset(cx + (a.y != 0 ? dx : 0) + toward.dx * 6, cy + (a.x != 0 ? dx * 1.2 : 0) + toward.dy * 6);
        children.add(Positioned(
          left: pos.dx - cw / 2,
          top: pos.dy - cw * .78,
          child: TweenAnimationBuilder<double>(
            key: ValueKey('p${g.handNo}_$s$k'),
            tween: Tween(begin: 0, end: 1),
            duration: const Duration(milliseconds: 380),
            curve: Curves.easeOutBack,
            builder: (_, v, c) => Transform.translate(
              offset: Offset(a.x * 120 * (1 - v), a.y * 160 * (1 - v)),
              child: Transform.rotate(angle: (1 - v) * .6 + (k - 1) * .05, child: c),
            ),
            child: SpanishCard(id: played[k], up: true, w: cw, selected: won),
          ),
        ));
      }
    }
    // globo de lo que se cantó
    if (_tick - _bubbleAt < 12 && _bubbleSeat >= 0 && _bubbleSeat < g.players) {
      final a = _spot(g, _bubbleSeat);
      children.add(Align(
        alignment: Alignment(a.x * .55, a.y * .55),
        child: TweenAnimationBuilder<double>(
          key: ValueKey('b$_bubbleAt$_bubble'),
          tween: Tween(begin: 0, end: 1),
          duration: const Duration(milliseconds: 600),
          curve: Curves.elasticOut,
          builder: (_, v, c) => Transform.scale(scale: .3 + .7 * v, child: c),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: const Color(0xFFFDF8EC),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: _gold, width: 2),
              boxShadow: const [BoxShadow(color: Color(0x88000000), blurRadius: 10)],
            ),
            child: Text(_bubble, style: const TextStyle(color: Color(0xFF7F1D1D), fontWeight: FontWeight.w900, fontSize: 20, letterSpacing: 1)),
          ),
        ),
      ));
    }
    // resultado de la mano
    if (g.handOver) {
      children.add(Align(
        alignment: Alignment.center,
        child: Container(
          margin: const EdgeInsets.all(20),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: Colors.black.withValues(alpha: .7), borderRadius: BorderRadius.circular(16), border: Border.all(color: _gold)),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(
              g.over ? (g.winner == _myTeam ? '🏆 ¡Ganamos la partida!' : '🏆 Ganaron ellos') : '${_teamName(g.lastHandTeam)} +${g.lastHandPts}',
              style: const TextStyle(color: Color(0xFFFDE68A), fontWeight: FontWeight.w900, fontSize: 20),
            ),
            for (final e in g.events.where((e) => e.startsWith('Envido') || e.contains('Flor')).take(3))
              Text(_fix(e), textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 12)),
          ]),
        ),
      ));
    }
    return Stack(clipBehavior: Clip.none, children: children);
  }

  Widget _myHand(Truco g, int me) {
    final canPlay = g.canPlay(me);
    return SizedBox(
      height: 142,
      child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        for (final c in g.hands[me])
          GestureDetector(
            onTap: canPlay ? () => _act([0, c]) : null,
            child: Padding(
              padding: EdgeInsets.only(left: 5, right: 5, top: canPlay ? 0 : 16),
              child: SpanishCard(id: c, up: true, w: 80, dim: !canPlay && !g.handOver),
            ),
          ),
      ]),
    );
  }

  Widget _actions(Truco g, int me) {
    Widget btn(String label, Color color, VoidCallback? onTap, {Color fg = Colors.white}) => Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 3),
            child: FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: color,
                foregroundColor: fg,
                disabledBackgroundColor: Colors.white10,
                minimumSize: const Size(0, 52),
                padding: const EdgeInsets.symmetric(horizontal: 4),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              onPressed: onTap,
              child: Text(label, textAlign: TextAlign.center, maxLines: 2, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13)),
            ),
          ),
        );
    if (g.over || g.handOver) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 14),
        child: Row(children: [
          if (g.over) ...[
            if (_host) btn(widget.solo || _room == null ? 'Otra' : 'Revancha', _gold, _again, fg: Colors.black),
            btn('Salir', const Color(0xFF374151), () => Navigator.pop(context)),
          ] else if (_host)
            btn('Siguiente mano', _gold, () => _doMove(0, [-1]), fg: Colors.black)
          else
            const Expanded(child: Text('Mezclando…', textAlign: TextAlign.center, style: TextStyle(color: Colors.white70))),
        ]),
      );
    }
    if (me < 0) return const SizedBox(height: 20);
    final responding = g.pending != 0 && g.responder == me;
    final envOpts = g.envidoOptions(me);
    final tr = g.trucoOption(me);
    if (responding) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 14),
        child: Column(children: [
          Text('Te cantaron ${Truco.callNames[g.pending]}', style: const TextStyle(color: Color(0xFFFDE68A), fontWeight: FontWeight.w900)),
          const SizedBox(height: 4),
          Row(children: [
            btn('Quiero', const Color(0xFF15803D), () => _act([2])),
            btn('No quiero', const Color(0xFF7F1D1D), () => _act([3])),
            if (envOpts.isNotEmpty) btn(Truco.callNames[envOpts.first], const Color(0xFF1D4ED8), () => _envidoSheet(envOpts)),
            if (tr > 0) btn(Truco.callNames[tr], _gold, () => _act([1, tr]), fg: Colors.black),
          ]),
        ]),
      );
    }
    final myTurn = g.turn == me && g.pending == 0;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 14),
      child: Column(children: [
        Text(myTurn ? '👉 Te toca: tirá una carta o cantá' : (g.pending != 0 ? 'Esperando respuesta…' : 'Juega ${_name(g.actor)}…'),
            style: TextStyle(color: myTurn ? const Color(0xFFFDE68A) : Colors.white70, fontWeight: FontWeight.w900)),
        const SizedBox(height: 4),
        Row(children: [
          btn('Envido', const Color(0xFF1D4ED8), envOpts.isNotEmpty ? () => _envidoSheet(envOpts) : null),
          btn(tr > 0 ? Truco.callNames[tr] : 'Truco', _gold, tr > 0 ? () => _act([1, tr]) : null, fg: Colors.black),
          btn('Al mazo', const Color(0xFF374151), myTurn ? () => _act([4]) : null),
        ]),
      ]),
    );
  }

  Future<void> _envidoSheet(List<int> opts) async {
    final pick = await showModalBottomSheet<int>(
      context: context,
      backgroundColor: const Color(0xFF14110E),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 26),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('Tenés ${Truco.envidoOf(_g!.allCards(_mySeat))} de envido', style: const TextStyle(color: Color(0xFFFDE68A), fontSize: 20, fontWeight: FontWeight.w900)),
          const SizedBox(height: 12),
          for (final o in opts)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: SizedBox(
                width: double.infinity,
                height: 52,
                child: FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: const Color(0xFF1D4ED8)),
                  onPressed: () => Navigator.pop(ctx, o),
                  child: Text(Truco.callNames[o], style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 17)),
                ),
              ),
            ),
        ]),
      ),
    );
    if (pick != null) _act([1, pick]);
  }
}

/// Tantos con fósforos: de a 5 (cuatro palitos y uno cruzado), como en la mesa.
class _Fosforos extends CustomPainter {
  final int points, target;
  _Fosforos(this.points, this.target);

  @override
  void paint(Canvas canvas, Size size) {
    final groups = (target / 5).ceil();
    final gw = size.width / groups;
    final stick = Paint()
      ..color = const Color(0xFFF5DEB3)
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round;
    final head = Paint()..color = const Color(0xFFDC2626);
    for (var g = 0; g < groups; g++) {
      final n = (points - g * 5).clamp(0, 5);
      final x0 = g * gw + gw * .12, w = gw * .7, y0 = 4.0, y1 = size.height - 4;
      // marco tenue del cuadrado
      if (n == 0) {
        canvas.drawRect(Rect.fromLTRB(x0, y0, x0 + w, y1), Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = Colors.white12);
        continue;
      }
      final lines = [
        (Offset(x0, y0), Offset(x0, y1)),
        (Offset(x0, y0), Offset(x0 + w, y0)),
        (Offset(x0 + w, y0), Offset(x0 + w, y1)),
        (Offset(x0, y1), Offset(x0 + w, y1)),
        (Offset(x0, y1), Offset(x0 + w, y0)),
      ];
      for (var k = 0; k < n; k++) {
        final (a, b) = lines[k];
        canvas.drawLine(a, b, stick);
        canvas.drawCircle(b, 2.6, head);
      }
    }
    // línea de malas/buenas
    if (target == 30) {
      canvas.drawLine(Offset(size.width / 2, 0), Offset(size.width / 2, size.height), Paint()
        ..color = const Color(0x88FDE68A)
        ..strokeWidth = 1);
    }
  }

  @override
  bool shouldRepaint(_Fosforos old) => old.points != points;
}
