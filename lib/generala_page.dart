import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'dice_table.dart';
import 'game_fx.dart';
import 'game_page.dart';
import 'games.dart';
import 'generala.dart';
import 'live_room.dart';
import 'main.dart';
import 'neon_button.dart';

const _cpu = 'cpu';
const _gold = Color(0xFFD4AF37);
const _seatCols = [Color(0xFF38BDF8), Color(0xFFF472B6), Color(0xFFA3E635), Color(0xFFFBBF24)];

/// Generala con dados 3D: se tira sacudiendo el teléfono.
class GeneralaPage extends StatefulWidget {
  final String peerId, mid;
  final bool solo;
  const GeneralaPage({super.key, required this.peerId, required this.mid, this.solo = false});

  /// Pruebas: '' (elegir), '1' (mi turno, segundo tiro con guardados), 't' (tabla).
  static String demo = '';

  @override
  State<GeneralaPage> createState() => _GeneralaPageState();
}

class _GeneralaPageState extends State<GeneralaPage> {
  final _audio = GameAudio.instance;
  final _rnd = Random();
  final _dice = DiceTableController();
  LiveRoom? _room;
  StreamSubscription? _sub;
  Timer? _timer;
  int _tick = 0;

  int _players = 2, _level = 1, _clockSec = 0, _diceStyle = 0, _felt = 0;
  bool _alAs = true;
  double _gain = 1.6;
  List<String> _seats = [];
  Generala? _g;
  List<bool> _held = List.filled(5, false);
  bool _cpuBusy = false, _endShown = false, _sheetOpen = false;
  int _confetti = 0;
  int _flashAt = -100;
  String _flash = '';
  DateTime _turnStart = DateTime.now();
  Map<String, dynamic>? _saved;

  String get _me => appState.me.id;
  bool get _host => widget.solo || GeneralaPage.demo.isNotEmpty || (_room?.isHost ?? true);
  List<String> get _humans => widget.solo || _room == null ? [_me] : _room!.players;
  int get _mySeat => _seats.indexOf(_me);
  bool get _myTurn => _g != null && !_g!.over && _g!.turn == _mySeat;
  double get _left => max(0, _clockSec - DateTime.now().difference(_turnStart).inMilliseconds / 1000);
  String _name(int s) {
    final id = _seats[s];
    if (id == _cpu) return _seats.length == 2 ? 'Compu' : 'Compu ${[for (var k = 0; k <= s; k++) if (_seats[k] == _cpu) k].length}';
    return id == _me ? 'Vos' : (_room?.name(id) ?? 'Jugador');
  }

  Game? get _game {
    final m = appState.chats[widget.peerId]?.where((x) => x.id == widget.mid).firstOrNull;
    return m?.game == null ? null : Game.fromJson(m!.game!);
  }

  @override
  void initState() {
    super.initState();
    SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    _audio.load();
    final demo = GeneralaPage.demo;
    if (demo.isEmpty) _loadStyle();
    if (demo.isNotEmpty) {
      // '2' cristal, '3' oro, '4' neón
      _diceStyle = const {'2': 4, '3': 8, '4': 11}[demo] ?? 0;
      _felt = const {'2': 3, '3': 1, '4': 4}[demo] ?? 0;
      _seats = [_me, _cpu];
      final g = Generala(2);
      g.apply(0, [0, 0, 5, 5, 2, 5, 3]);
      g.table[0][0] = 3;
      g.table[0][4] = 15;
      g.table[0][7] = 30;
      g.table[1][5] = 18;
      g.table[1][6] = 20;
      _g = g;
      _held = [true, true, false, true, false];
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
  void dispose() {
    _save();
    _timer?.cancel();
    _sub?.cancel();
    _room?.dispose();
    SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    super.dispose();
  }

  // ---------------- estilo y guardado ----------------
  Future<void> _loadStyle() async {
    try {
      final p = await SharedPreferences.getInstance();
      if (!mounted) return;
      setState(() {
        _diceStyle = p.getInt('dice_style') ?? 0;
        _felt = p.getInt('dice_felt') ?? 0;
        _gain = p.getDouble('dice_gain') ?? 1.6;
      });
    } catch (_) {}
  }

  Future<void> _saveStyle() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setInt('dice_style', _diceStyle);
      await p.setInt('dice_felt', _felt);
      await p.setDouble('dice_gain', _gain);
    } catch (_) {}
  }

  Future<void> _loadSave() async {
    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.getString('generala_solo');
      if (raw == null) return;
      final j = jsonDecode(raw) as Map<String, dynamic>;
      if (Generala.replay((j['n'] as num).toInt(), j['as'] != false, j['moves'] as List).over) return;
      if (mounted && _g == null) setState(() => _saved = j);
    } catch (_) {}
  }

  void _resume() {
    final j = _saved!;
    setState(() {
      _level = (j['lv'] as num?)?.toInt() ?? 1;
      _clockSec = (j['clockS'] as num?)?.toInt() ?? 0;
      _alAs = j['as'] != false;
      _seats = [for (final x in j['seats'] as List) '$x'];
      _g = Generala.replay((j['n'] as num).toInt(), _alAs, j['moves'] as List);
      _held = [for (var k = 0; k < 5; k++) _g!.throws > 0 && _g!.held & (1 << k) != 0];
      _saved = null;
      _endShown = false;
      _turnStart = DateTime.now();
    });
    _audio.play('start');
  }

  Map<String, dynamic> _state(Generala g) => {'n': g.players, 'as': g.alAs, 'seats': _seats, 'moves': g.history, 'clockS': _clockSec};

  Future<void> _save() async {
    final g = _g;
    if (!widget.solo || g == null || GeneralaPage.demo.isNotEmpty) return;
    try {
      final p = await SharedPreferences.getInstance();
      if (g.over) {
        await p.remove('generala_solo');
        return;
      }
      await p.setString('generala_solo', jsonEncode({..._state(g), 'lv': _level}));
    } catch (_) {}
  }

  // ---------------- partida ----------------
  void _start() {
    final humans = _humans;
    final n = max(_players, humans.length).clamp(1, 4);
    final seats = List.filled(n, _cpu);
    for (var k = 0; k < humans.length && k < n; k++) {
      seats[k] = humans[k];
    }
    setState(() {
      _seats = seats;
      _g = Generala(n, alAs: _alAs);
      _held = List.filled(5, false);
      _endShown = false;
      _saved = null;
      _turnStart = DateTime.now();
    });
    _audio.play('start');
    _saveStyle();
    _send();
  }

  void _loop() {
    if (!mounted) return;
    _tick++;
    final g = _g;
    if (g == null) return;
    // se terminó el tiempo: tira o anota lo mejor
    if (_host && !g.over && _clockSec > 0 && _seats[g.turn] != _cpu && _left <= 0 && !_dice.rolling) {
      final s = g.turn;
      if (_seats[s] == _me) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(const SnackBar(behavior: SnackBarBehavior.floating, content: Text('⏱ Se te terminó el tiempo')));
      }
      _turnStart = DateTime.now();
      if (g.throws == 0) {
        if (s == _mySeat) _dice.toss();
      } else {
        _doMove(s, [1, g.cpuCategory(s)]);
      }
    }
    // la compu
    if (_host && !g.over && _seats[g.turn] == _cpu && !_cpuBusy && !_dice.rolling) {
      _cpuBusy = true;
      final s = g.turn, n = g.history.length;
      final stop = g.throws > 0 && g.cpuStops(s, level: _level);
      if (stop) {
        Future.delayed(const Duration(milliseconds: 1100), () {
          _cpuBusy = false;
          if (mounted && _g == g && g.history.length == n) _doMove(s, [1, g.cpuCategory(s)]);
        });
      } else {
        final mask = g.throws == 0 ? 0 : g.cpuHold(s, _rnd, level: _level);
        Future.delayed(const Duration(milliseconds: 700), () {
          if (!mounted || _g != g || g.history.length != n) {
            _cpuBusy = false;
            return;
          }
          setState(() => _held = [for (var k = 0; k < 5; k++) mask & (1 << k) != 0]);
          Future.delayed(const Duration(milliseconds: 650), () {
            if (!mounted || _g != g) return;
            _dice.toss();
            // _cpuBusy se libera cuando los dados quedan quietos
          });
        });
      }
    }
    if (_room != null && _host && _tick % 8 == 0) _send();
    setState(() {});
  }

  /// Los dados quedaron quietos después de un tiro (mío o de la compu en este aparato).
  void _settled(List<int> faces) {
    final g = _g;
    if (g == null || g.over) return;
    final s = g.turn;
    final local = _seats[s] == _me || (_host && _seats[s] == _cpu);
    if (!local) return;
    final mask = g.throws == 0 ? 0 : [for (var k = 0; k < 5; k++) if (_held[k]) 1 << k].fold<int>(0, (a, b) => a | b);
    final vals = [for (var k = 0; k < 5; k++) mask & (1 << k) != 0 ? g.dice[k] : faces[k]];
    if (_seats[s] == _cpu) _cpuBusy = false;
    _act(s, [0, mask, ...vals]);
  }

  void _act(int seat, List<int> m) {
    final g = _g!;
    if (_host) {
      _doMove(seat, m);
      return;
    }
    if (!g.apply(seat, m)) return;
    _turnStart = DateTime.now();
    _after(seat, m);
    final n = g.history.length - 1;
    for (final ms in const [0, 600, 1800]) {
      Future.delayed(Duration(milliseconds: ms), () {
        if (_g == g) _room?.sendHost({'ev': 'mv', 'n': n, 'm': m});
      });
    }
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

  void _showFlash(String t) {
    _flash = t;
    _flashAt = _tick;
  }

  void _after(int seat, List<int> m) {
    final g = _g!;
    if (m[0] == 0) {
      // ¿salió algo lindo?
      final c = Generala.counts(g.dice);
      final mx = c.reduce(max);
      final serv = g.throws == 1;
      if (mx == 5) {
        _showFlash(serv ? '¡GENERALA SERVIDA!' : '¡GENERALA!');
        _audio.play('crown');
        HapticFeedback.heavyImpact();
      } else if (mx == 4 && serv) {
        _showFlash('¡Póker servido!');
        _audio.play('good', volume: .7);
      } else if (c.contains(3) && c.contains(2) && serv) {
        _showFlash('¡Full servido!');
        _audio.play('good', volume: .7);
      } else if (g.isEscalera(g.dice) && serv) {
        _showFlash('¡Escalera servida!');
        _audio.play('good', volume: .7);
      }
      // si fue el tercer tiro y es mío, a anotar
      if (g.throws >= 3 && seat == _mySeat) {
        Future.delayed(const Duration(milliseconds: 700), () {
          if (mounted && _myTurn && !_sheetOpen) _scoreSheet();
        });
      }
    } else if (m[0] == 1) {
      _showFlash('${_name(seat)}: ${Generala.names[g.lastCat]} ${g.lastPts > 0 ? '+${g.lastPts}' : '(tachada)'}');
      _audio.play(g.lastPts > 0 ? 'place' : 'bad', volume: .7);
      _held = List.filled(5, false);
    }
    if (g.over) _finish();
  }

  void _finish() {
    if (_endShown) return;
    _endShown = true;
    final g = _g!;
    final won = g.winner != null && _seats[g.winner!] == _me;
    Future.delayed(const Duration(milliseconds: 900), () => _audio.play(won ? 'win' : 'lose'));
    if (won) _confetti++;
    if (_room != null && _host) {
      final w = g.winner == null ? 'empate' : _seats[g.winner!];
      _room!.record(w == _cpu ? 'empate' : w, {for (var s = 0; s < _seats.length; s++) if (_seats[s] != _cpu) _seats[s]: g.total(s)});
    }
  }

  void _tapDie(int k) {
    final g = _g;
    if (g == null || !_myTurn || g.throws == 0 || g.throws >= 3) return;
    HapticFeedback.selectionClick();
    _audio.play('tap', volume: .4);
    setState(() => _held[k] = !_held[k]);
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
        if (n == g.history.length && s >= 0 && g.turn == s && g.apply(s, m)) {
          _turnStart = DateTime.now();
          _showOthers(s, m);
          _after(s, m);
        }
        _send();
      }
      return;
    }
    if (d['ev'] != 'st' || src != _room!.host) return;
    final moves = d['moves'] as List? ?? const [];
    _clockSec = (d['clockS'] as num?)?.toInt() ?? 0;
    _turnStart = DateTime.now().subtract(Duration(milliseconds: (d['el'] as num?)?.toInt() ?? 0));
    final g = _g;
    if (g == null || moves.length != g.history.length) {
      final grew = g != null && moves.length == g.history.length + 1;
      _seats = [for (final x in d['seats'] as List) '$x'];
      _g = Generala.replay((d['n'] as num).toInt(), d['as'] != false, moves);
      if (g == null) {
        _endShown = false;
        _audio.play('start');
      }
      if (grew) {
        final m = [for (final x in moves.last as List) (x as num).toInt()];
        final s = _g!.movers.last;
        _showOthers(s, m);
        _after(s, m);
      } else if (_g!.over) {
        _finish();
      }
      setState(() {});
    }
  }

  /// Un tiro de otro jugador: los dados caen mostrando lo que le salió.
  void _showOthers(int seat, List<int> m) {
    if (m[0] != 0 || seat == _mySeat) return;
    if (_host && _seats[seat] == _cpu) return; // la compu tiró acá mismo
    setState(() => _held = [for (var k = 0; k < 5; k++) m[1] & (1 << k) != 0]);
    _dice.show(m.sublist(2, 7));
  }

  Future<void> _again() async {
    if (widget.solo || _room == null) {
      _start();
      return;
    }
    final res = await createRoom('generala', _room!.others, rematchOf: widget.mid);
    if (res != null && mounted) openGame(context, res.$2, res.$1, replace: true);
  }

  // ---------------- pantalla ----------------
  @override
  Widget build(BuildContext context) {
    final g = _g;
    return Scaffold(
      backgroundColor: const Color(0xFF0A0704),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0A0704),
        foregroundColor: Colors.white,
        elevation: 0,
        title: const Text('GENERALA', style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: 4)),
        actions: [
          if (g != null)
            IconButton(iconSize: 28, tooltip: 'Tabla', onPressed: () => _scoreSheet(view: true), icon: const Icon(Icons.table_chart_rounded)),
          const SizedBox(width: 6),
        ],
      ),
      body: Stack(children: [
        SafeArea(top: false, child: g == null ? (_host ? _setup() : _waiting()) : _playing(g)),
        if (g != null && _tick - _flashAt < 10) Positioned.fill(child: IgnorePointer(child: _flashBanner())),
        Positioned.fill(child: Confetti(shot: _confetti)),
      ]),
    );
  }

  Widget _flashBanner() => Align(
        alignment: const Alignment(0, -.35),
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
              border: Border.all(color: _gold, width: 2.5),
              boxShadow: [BoxShadow(color: _gold.withValues(alpha: .6), blurRadius: 26, spreadRadius: 2)],
            ),
            child: Text(_flash, textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFFFDE68A), fontSize: 24, fontWeight: FontWeight.w900)),
          ),
        ),
      );

  Widget _waiting() => Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const SizedBox(width: 44, height: 44, child: CircularProgressIndicator(color: _gold, strokeWidth: 4)),
          const SizedBox(height: 14),
          Text('${_room?.name(_room!.host) ?? ''} está preparando la mesa', style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800)),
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
    final style = DiceStyle.dice[_diceStyle];
    return ListView(padding: const EdgeInsets.fromLTRB(24, 20, 24, 24), children: [
      FittedBox(child: Row(children: [for (final f in const [1, 2, 3, 4, 5]) StillDie(face: f, style: _diceStyle, size: 44)])),
      const SizedBox(height: 10),
      const Text('Sacudí el teléfono para tirar, guardá los dados que quieras y anotá. Tres tiros por turno; la generala servida gana.',
          textAlign: TextAlign.center, style: TextStyle(color: Colors.white)),
      _lbl('JUGADORES'),
      _chips([for (var n = max(1, humans); n <= 4; n++) (n, n == 1 ? 'Solo' : '$n')], max(_players, humans), (v) => _players = v),
      if (max(_players, humans) > humans) ...[
        _lbl('COMPU'),
        _chips(const [(0, '🙂 Fácil'), (1, '😐 Normal'), (2, '😈 Difícil')], _level, (v) => _level = v),
      ],
      _lbl('ESCALERA 3-4-5-6-1'),
      _chips(const [(1, 'Vale'), (0, 'No vale')], _alAs ? 1 : 0, (v) => _alAs = v == 1),
      _lbl('DADOS'),
      Wrap(spacing: 10, runSpacing: 8, children: [
        for (var k = 0; k < DiceStyle.dice.length; k++)
          GestureDetector(
            onTap: () => setState(() => _diceStyle = k),
            child: Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), border: Border.all(color: _diceStyle == k ? _gold : Colors.white12, width: 2)),
              child: Column(children: [
                StillDie(face: 5, style: k, size: 36),
                Text(DiceStyle.dice[k].name, style: const TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.w700)),
              ]),
            ),
          ),
      ]),
      _lbl('PAÑO'),
      Wrap(spacing: 10, runSpacing: 8, children: [
        for (var k = 0; k < DiceStyle.felts.length; k++)
          GestureDetector(
            onTap: () => setState(() => _felt = k),
            child: Container(
              width: 70,
              height: 46,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                gradient: RadialGradient(colors: DiceStyle.felts[k].$2),
                border: Border.all(color: _felt == k ? _gold : const Color(0xFF5B3415), width: _felt == k ? 3 : 4),
              ),
              child: Text(DiceStyle.felts[k].$1, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12)),
            ),
          ),
      ]),
      _lbl('SACUDIDA'),
      _chips(const [(10, 'Suave'), (16, 'Normal'), (24, 'Fuerte')], (_gain * 10).round(), (v) => _gain = v / 10),
      _lbl('TIEMPO POR JUGADA'),
      _chips(const [(0, 'Sin límite'), (20, '⏱ 20 s'), (30, '⏱ 30 s'), (60, '⏱ 1 min')], _clockSec, (v) => _clockSec = v),
      const SizedBox(height: 22),
      if (_saved != null) ...[
        NeonButton(label: 'Seguir la partida guardada', icon: Icons.restore_rounded, color: const Color(0xFF38BDF8), onTap: _resume, height: 56),
        const SizedBox(height: 10),
      ],
      NeonButton(label: '¡A JUGAR!', icon: Icons.casino_rounded, color: style.body == const Color(0xFFF5F1E6) ? _gold : style.body, onTap: _start, height: 62, loud: true),
    ]);
  }

  Widget _playing(Generala g) {
    final me = _mySeat;
    final myTurn = _myTurn;
    final armed = myTurn && g.throws < 3 && !_sheetOpen && GeneralaPage.demo.isEmpty;
    return Column(children: [
      // jugadores
      SizedBox(
        height: 58,
        child: Row(children: [
          for (var s = 0; s < g.players; s++)
            Expanded(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 250),
                margin: const EdgeInsets.fromLTRB(4, 2, 4, 6),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: .06),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: g.turn == s && !g.over ? _seatCols[s % 4] : Colors.white12, width: g.turn == s ? 2.5 : 1),
                  boxShadow: g.turn == s && !g.over ? [BoxShadow(color: _seatCols[s % 4].withValues(alpha: .45), blurRadius: 12)] : null,
                ),
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Text(_name(s), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: _seatCols[s % 4], fontWeight: FontWeight.w900, fontSize: 13)),
                  Text('${g.total(s)}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 18)),
                ]),
              ),
            ),
        ]),
      ),
      Expanded(
        child: DiceTable(
          controller: _dice,
          armed: armed,
          held: _held,
          diceStyle: _diceStyle,
          felt: _felt,
          gain: _gain,
          frozen: GeneralaPage.demo.isNotEmpty,
          initialFaces: g.throws > 0 ? g.dice : null,
          onTapDie: myTurn && g.throws > 0 && g.throws < 3 ? _tapDie : null,
          onRollStart: () => _audio.play('shake', volume: .4),
          onSettled: _settled,
        ),
      ),
      // estado y acciones
      Container(
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
        color: const Color(0xFF0A0704),
        child: Column(children: [
          Text(
            g.over
                ? (g.winner != null && _seats[g.winner!] == _me ? '🏆 ¡Ganaste${g.servidaWin ? ' con generala servida' : ''}!' : '🏆 Ganó ${_name(g.winner ?? 0)}${g.servidaWin ? ' con generala servida' : ''}')
                : myTurn
                    ? (g.throws == 0 ? '👉 Sacudí el teléfono o tocá Tirar' : (g.throws < 3 ? 'Tiro ${g.throws} de 3 · guardá dados y volvé a tirar, o anotá' : 'Elegí dónde anotar'))
                    : 'Juega ${_name(g.turn)}… (tiro ${g.throws} de 3)',
            textAlign: TextAlign.center,
            style: TextStyle(color: myTurn || g.over ? const Color(0xFFFDE68A) : Colors.white70, fontWeight: FontWeight.w900, fontSize: 15),
          ),
          if (_clockSec > 0 && !g.over) Text('⏱ ${_left.ceil()} s', style: TextStyle(color: _left < 6 ? const Color(0xFFF87171) : Colors.white70, fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          Row(children: [
            if (g.over) ...[
              if (_host) Expanded(child: NeonButton(label: widget.solo || _room == null ? 'Otra' : 'Revancha', icon: Icons.replay_rounded, color: _gold, loud: true, onTap: _again)),
              const SizedBox(width: 8),
              Expanded(child: NeonButton(label: 'Salir', icon: Icons.logout_rounded, color: const Color(0xFF64748B), onTap: () => Navigator.pop(context))),
            ] else ...[
              Expanded(
                child: NeonButton(
                  label: 'Tirar',
                  icon: Icons.casino_rounded,
                  color: _gold,
                  loud: true,
                  onTap: armed && !_dice.rolling && (g.throws == 0 || _held.contains(false)) ? () => _dice.toss() : null,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: NeonButton(
                  label: 'Anotar',
                  icon: Icons.edit_note_rounded,
                  color: const Color(0xFF38BDF8),
                  onTap: myTurn && g.throws > 0 && !_dice.rolling ? () => _scoreSheet() : null,
                ),
              ),
            ],
          ]),
          if (me < 0) const SizedBox.shrink(),
        ]),
      ),
    ]);
  }

  /// La tabla: con [view] solo para mirar; si no, para anotar en mi turno.
  Future<void> _scoreSheet({bool view = false}) async {
    final g = _g;
    if (g == null) return;
    final canPick = !view && _myTurn && g.throws > 0;
    _sheetOpen = true;
    final pick = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xF00B1020),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 14, 12, 12),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [for (final v in g.dice) StillDie(face: v, style: _diceStyle, size: 30)]),
            const SizedBox(height: 6),
            Text(canPick ? 'Tocá dónde anotar' : 'Tabla', style: const TextStyle(color: Color(0xFFFDE68A), fontWeight: FontWeight.w900, fontSize: 17)),
            const SizedBox(height: 6),
            Table(
              columnWidths: {0: const FlexColumnWidth(2.2), for (var s = 0; s < g.players; s++) s + 1: const FlexColumnWidth(1)},
              children: [
                TableRow(children: [
                  const SizedBox(),
                  for (var s = 0; s < g.players; s++)
                    Padding(
                      padding: const EdgeInsets.all(4),
                      child: Text(_name(s), textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: _seatCols[s % 4], fontWeight: FontWeight.w900, fontSize: 12)),
                    ),
                ]),
                for (var cat = 0; cat < Generala.cats; cat++)
                  TableRow(
                    decoration: BoxDecoration(border: Border(top: BorderSide(color: Colors.white.withValues(alpha: .08)))),
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 6),
                        child: Text(Generala.names[cat], style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
                      ),
                      for (var s = 0; s < g.players; s++) _cell(ctx, g, s, cat, canPick && s == _mySeat),
                    ],
                  ),
                TableRow(
                  decoration: BoxDecoration(border: Border(top: BorderSide(color: _gold.withValues(alpha: .6), width: 1.5))),
                  children: [
                    const Padding(padding: EdgeInsets.all(7), child: Text('TOTAL', style: TextStyle(color: Color(0xFFFDE68A), fontWeight: FontWeight.w900))),
                    for (var s = 0; s < g.players; s++)
                      Padding(padding: const EdgeInsets.all(7), child: Text('${g.total(s)}', textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 16))),
                  ],
                ),
              ],
            ),
          ]),
        ),
      ),
    );
    _sheetOpen = false;
    if (pick != null && _myTurn && g.canScore(_mySeat, pick)) _act(_mySeat, [1, pick]);
    if (mounted) setState(() {});
  }

  Widget _cell(BuildContext ctx, Generala g, int s, int cat, bool pickable) {
    final v = g.table[s][cat];
    if (v != null) {
      return Padding(
        padding: const EdgeInsets.all(7),
        child: Text(v == 0 ? '✕' : '$v', textAlign: TextAlign.center, style: TextStyle(color: v == 0 ? Colors.white30 : Colors.white, fontWeight: FontWeight.w800)),
      );
    }
    if (!pickable) return const Padding(padding: EdgeInsets.all(7), child: Text('·', textAlign: TextAlign.center, style: TextStyle(color: Colors.white24)));
    final pts = g.scoreFor(s, cat, g.dice);
    return GestureDetector(
      onTap: () => Navigator.pop(ctx, cat),
      child: Container(
        margin: const EdgeInsets.all(2),
        padding: const EdgeInsets.symmetric(vertical: 5),
        decoration: BoxDecoration(
          color: pts > 0 ? _gold.withValues(alpha: .25) : Colors.white.withValues(alpha: .05),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: pts > 0 ? _gold : Colors.white24),
        ),
        child: Text(pts > 0 ? '+$pts' : 'tachar', textAlign: TextAlign.center, style: TextStyle(color: pts > 0 ? const Color(0xFFFDE68A) : Colors.white54, fontWeight: FontWeight.w900, fontSize: pts > 0 ? 14 : 11)),
      ),
    );
  }
}
