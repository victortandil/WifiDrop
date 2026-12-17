import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'dice_table.dart';
import 'game_fx.dart';
import 'game_page.dart';
import 'games.dart';
import 'live_room.dart';
import 'main.dart';
import 'neon_button.dart';
import 'tactica.dart';

const _cpu = 'cpu';
const _cols = [Color(0xFFE53935), Color(0xFF1E88E5), Color(0xFF43A047), Color(0xFFFDD835), Color(0xFF8E24AA), Color(0xFFFB8C00)];
const _contCols = [Color(0xFF38BDF8), Color(0xFF4ADE80), Color(0xFFA78BFA), Color(0xFFFBBF24), Color(0xFFF472B6), Color(0xFF2DD4BF)];

/// Táctica Global: estrategia por turnos en un mapa del mundo propio, con ataques a dados 3D.
class TacticaPage extends StatefulWidget {
  final String peerId, mid;
  final bool solo;
  const TacticaPage({super.key, required this.peerId, required this.mid, this.solo = false});

  /// Pruebas: '' (elegir), '1' (mapa en juego), 'b' (batalla).
  static String demo = '';

  @override
  State<TacticaPage> createState() => _TacticaPageState();
}

class _TacticaPageState extends State<TacticaPage> with SingleTickerProviderStateMixin {
  // efectos sobre el mapa: bombas, explosiones y tropas que marchan
  final List<_Fx> _fx = [];
  late final Ticker _fxTicker = createTicker((_) {
    final now = DateTime.now().millisecondsSinceEpoch;
    _fx.removeWhere((f) => now > f.start + f.dur);
    if (_fx.isEmpty) _fxTicker.stop();
    if (mounted) setState(() {});
  });

  void _addFx(_Fx f) {
    _fx.add(f);
    if (!_fxTicker.isActive) _fxTicker.start();
  }

  /// Ataque: una bomba por dado del atacante, en arco; impactos en el defensor y, si cae, explosión grande.
  void _attackFx(Tactica g, int s) {
    final from = Offset(TacticaMap.bx(g.lastFrom), TacticaMap.by(g.lastFrom)), to = Offset(TacticaMap.bx(g.lastTo), TacticaMap.by(g.lastTo));
    final now = DateTime.now().millisecondsSinceEpoch;
    final n = g.lastAtk.length;
    for (var k = 0; k < n; k++) {
      final st = now + k * 140;
      // cada bomba cae un poco corrida
      final jitter = Offset((k - (n - 1) / 2) * 7, (k.isEven ? -1 : 1) * 4.0);
      _addFx(_Fx(0, from, to + jitter, _cols[s], st, 720));
      _addFx(_Fx(1, to + jitter, to + jitter, const Color(0xFFFFA726), st + 700, 420));
    }
    Future.delayed(const Duration(milliseconds: 650), () => _audio.play('shoot', volume: .5));
    // si el atacante perdió ejércitos, chispas en su país (el contraataque)
    if (g.lastAtkLoss > 0) _addFx(_Fx(1, from, from, const Color(0xFF60A5FA), now + 900, 380));
    if (g.lastConquest) {
      _addFx(_Fx(2, to, to, _cols[s], now + 140 * (n - 1) + 760, 1200));
      Future.delayed(Duration(milliseconds: 140 * (n - 1) + 760), () {
        _audio.play('boom', volume: .9);
        HapticFeedback.heavyImpact();
      });
    }
  }

  /// Tropas que marchan al país conquistado (o al reagrupar).
  void _marchFx(int from, int to, int k, Color col) {
    final a = Offset(TacticaMap.bx(from), TacticaMap.by(from)), b = Offset(TacticaMap.bx(to), TacticaMap.by(to));
    final now = DateTime.now().millisecondsSinceEpoch;
    for (var i = 0; i < min(k, 5); i++) {
      _addFx(_Fx(3, a, b, col, now + i * 170, 950));
    }
    _audio.play('place', volume: .5);
  }

  final _audio = GameAudio.instance;
  final _rnd = Random();
  final _dice = DiceTableController();
  LiveRoom? _room;
  StreamSubscription? _sub;
  Timer? _timer;
  int _tick = 0;

  int _players = 4, _level = 1;
  bool _cpu3d = false;
  List<String> _seats = [];
  Tactica? _g;
  bool _endShown = false, _cpuBusy = false, _victory = false;
  int _confetti = 0;
  Map<String, dynamic>? _saved;
  // selección en el mapa
  int _sel = -1;
  int _step = 1; // de a cuántos se ponen (0 = todos)
  // batalla en pantalla
  int _bFrom = -1, _bTo = -1;
  bool _battle = false, _bRolled = false;
  int _bAt = -100; // momento del último resultado (para el cartel rápido)
  String _flash = '';
  int _flashAt = -100;

  String get _me => appState.me.id;
  bool get _host => widget.solo || TacticaPage.demo.isNotEmpty || (_room?.isHost ?? true);
  List<String> get _humans => widget.solo || _room == null ? [_me] : _room!.players;
  int get _mySeat => _seats.indexOf(_me);
  bool get _myTurn => _g != null && !_g!.over && _g!.turn == _mySeat;
  String _name(int s) {
    final id = _seats[s];
    if (id == _cpu) return 'Compu ${[for (var k = 0; k <= s; k++) if (_seats[k] == _cpu) k].length}';
    return id == _me ? 'Vos' : (_room?.name(id) ?? 'Jugador');
  }

  Game? get _game {
    final m = appState.chats[widget.peerId]?.where((x) => x.id == widget.mid).firstOrNull;
    return m?.game == null ? null : Game.fromJson(m!.game!);
  }

  @override
  void initState() {
    super.initState();
    SystemChrome.setPreferredOrientations([DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
    _audio.load();
    _Sprites.load(() {
      if (mounted) setState(() {});
    });
    final demo = TacticaPage.demo;
    if (demo.isNotEmpty) {
      _seats = [_me, _cpu, _cpu, _cpu];
      final g = Tactica(4, 11);
      final r = Random(3);
      for (var k = 0; k < 400 && !(g.turn == 0 && g.phase == 2 && k > 60); k++) {
        var m = g.cpu(g.turn, r);
        if (m[0] == 1) m = [...m, for (var i = 0; i < g.atkDice(m[1]) + g.defDice(m[2]); i++) 1 + r.nextInt(6)];
        if (g.turn == 0 && g.phase == 2) break;
        g.apply(g.turn, m);
      }
      _g = g;
      if (demo == 'b') {
        for (var c = 0; c < 44 && _bFrom < 0; c++) {
          if (g.owner[c] == 0 && g.armies[c] >= 3) {
            for (final o in TacticaMap.adj[c]) {
              if (g.owner[o] != 0) {
                _bFrom = c;
                _bTo = o;
                _battle = true;
                break;
              }
            }
          }
        }
      }
      return;
    }
    if (!widget.solo) {
      final g = _game;
      if (g != null) {
        _room = LiveRoom.of(g, widget.mid, _me)..start();
        _sub = _room!.stream.listen(_onLive);
        _players = max(2, min(6, _room!.players.length));
      }
    } else {
      _loadSave();
    }
    _timer = Timer.periodic(const Duration(milliseconds: 250), (_) => _loop());
  }

  @override
  void dispose() {
    _fxTicker.dispose();
    _save();
    _timer?.cancel();
    _sub?.cancel();
    _room?.dispose();
    SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    super.dispose();
  }

  // ---------------- guardar (solo) ----------------
  Future<void> _loadSave() async {
    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.getString('tactica_solo');
      if (raw == null) return;
      final j = jsonDecode(raw) as Map<String, dynamic>;
      if (Tactica.replay((j['n'] as num).toInt(), (j['seed'] as num).toInt(), j['moves'] as List).over) return;
      if (mounted && _g == null) setState(() => _saved = j);
    } catch (_) {}
  }

  void _resume() {
    final j = _saved!;
    setState(() {
      _level = (j['lv'] as num?)?.toInt() ?? 1;
      _seats = [for (final x in j['seats'] as List) '$x'];
      _g = Tactica.replay((j['n'] as num).toInt(), (j['seed'] as num).toInt(), j['moves'] as List);
      _saved = null;
      _endShown = false;
    });
    _audio.play('start');
  }

  Map<String, dynamic> _state(Tactica g) => {'n': g.players, 'seed': g.seed, 'seats': _seats, 'moves': g.history};

  Future<void> _save() async {
    final g = _g;
    if (!widget.solo || g == null || TacticaPage.demo.isNotEmpty) return;
    try {
      final p = await SharedPreferences.getInstance();
      if (g.over) {
        await p.remove('tactica_solo');
        return;
      }
      await p.setString('tactica_solo', jsonEncode({..._state(g), 'lv': _level}));
    } catch (_) {}
  }

  // ---------------- partida ----------------
  void _start() {
    final humans = _humans;
    final n = max(_players, humans.length).clamp(2, 6);
    final seats = List.filled(n, _cpu);
    for (var k = 0; k < humans.length && k < n; k++) {
      seats[k] = humans[k];
    }
    setState(() {
      _seats = seats;
      _g = Tactica(n, _rnd.nextInt(1 << 30));
      _endShown = false;
      _victory = false;
      _saved = null;
      _sel = -1;
    });
    _audio.play('start');
    _send();
    Future.delayed(const Duration(milliseconds: 600), () {
      if (mounted && _mySeat >= 0) _showGoal();
    });
  }

  void _loop() {
    if (!mounted) return;
    _tick++;
    final g = _g;
    if (g == null) return;
    if (_host && !g.over && _seats[g.turn] == _cpu && !_cpuBusy && !_battle) {
      _cpuBusy = true;
      final s = g.turn, n = g.history.length;
      var m = g.cpu(s, _rnd, level: _level);
      final delay = switch (m[0]) { 0 => 380, 1 => 300, 6 => 700, _ => 500 };
      Future.delayed(Duration(milliseconds: delay), () {
        if (!mounted || _g != g || g.history.length != n) {
          _cpuBusy = false;
          return;
        }
        if (m[0] == 1) {
          if (_cpu3d) {
            // la batalla de la compu, con los dados 3D
            setState(() {
              _bFrom = m[1];
              _bTo = m[2];
              _battle = true;
              _bRolled = false;
            });
            Future.delayed(const Duration(milliseconds: 500), () => _dice.toss());
            _cpuBusy = false;
            return;
          }
          m = [...m, for (var i = 0; i < g.atkDice(m[1]) + g.defDice(m[2]); i++) 1 + _rnd.nextInt(6)];
        }
        _doMove(s, m);
        // después de una batalla rápida, un momento para verla
        Future.delayed(Duration(milliseconds: m[0] == 1 ? 1000 : 0), () => _cpuBusy = false);
      });
    }
    if (_room != null && _host && _tick % 8 == 0) _send();
    setState(() {});
  }

  void _act(List<int> m) {
    final g = _g;
    if (g == null || _mySeat < 0) return;
    final s = _mySeat;
    if (_host) {
      _doMove(s, m);
      return;
    }
    if (!g.apply(s, m)) return;
    _after(s, m);
    final n = g.history.length - 1;
    for (final ms in const [0, 600, 1800]) {
      Future.delayed(Duration(milliseconds: ms), () {
        if (_g == g) _room?.sendHost({'ev': 'mv', 'n': n, 'm': m});
      });
    }
    setState(() {});
  }

  void _doMove(int s, List<int> m) {
    final g = _g!;
    if (!g.apply(s, m)) return;
    _after(s, m);
    _send();
    _save();
  }

  void _showFlash(String t) {
    _flash = t;
    _flashAt = _tick;
  }

  void _after(int s, List<int> m) {
    final g = _g!;
    switch (m[0]) {
      case 0:
        _audio.play('tap', volume: .4);
      case 1:
        _bAt = _tick;
        _attackFx(g, s);
        _audio.play(g.lastDefLoss > g.lastAtkLoss ? 'boom' : 'hit', volume: .7);
        if (g.lastConquest) {
          _audio.play('crown', volume: .6);
          _showFlash('${_name(s)} conquistó ${TacticaMap.paises[g.lastTo].name}');
          if (g.eliminatedNow >= 0) _showFlash('¡${_name(g.eliminatedNow)} quedó afuera!');
          // si conquisté yo, a elegir cuántos paso
          if (s == _mySeat && !g.over) {
            Future.delayed(const Duration(milliseconds: 700), () {
              if (mounted) _askMove();
            });
          }
        }
      case 2:
        _marchFx(g.lastFrom, g.lastTo, m[1], _cols[s]);
      case 4:
        _marchFx(m[1], m[2], m[3], _cols[s]);
      case 6:
        _showFlash('${_name(s)} canjeó tarjetas');
        _audio.play('coin', volume: .7);
      case 5:
        _sel = -1;
        if (g.turn == _mySeat) {
          _audio.play('good', volume: .5);
          HapticFeedback.mediumImpact();
        }
    }
    if (g.over) _finish();
  }

  void _finish() {
    if (_endShown) return;
    _endShown = true;
    final g = _g!;
    final won = g.winner != null && _seats[g.winner!] == _me;
    // primero se ve la última explosión; después se cierra la batalla y aparece el festejo
    Future.delayed(const Duration(milliseconds: 1900), () {
      if (!mounted) return;
      setState(() {
        _battle = false;
        _victory = true;
      });
      _audio.play(won ? 'win' : 'lose');
      if (won) {
        HapticFeedback.heavyImpact();
        // fuegos artificiales sobre el mapa y varias tandas de papelitos
        final r = Random();
        for (var k = 0; k < 10; k++) {
          Future.delayed(Duration(milliseconds: k * 420), () {
            if (!mounted) return;
            final p = Offset(120 + r.nextDouble() * 760, 80 + r.nextDouble() * 380);
            _addFx(_Fx(2, p, p, _cols[k.isEven ? (g.winner ?? 0) : r.nextInt(6)], DateTime.now().millisecondsSinceEpoch, 1200));
            if (k.isEven) _audio.play('boom', volume: .35);
            if (k % 3 == 0) setState(() => _confetti++);
          });
        }
      }
    });
    if (_room != null && _host) {
      final w = g.winner == null ? 'empate' : _seats[g.winner!];
      _room!.record(w == _cpu ? 'empate' : w, {for (var s = 0; s < _seats.length; s++) if (_seats[s] != _cpu) _seats[s]: g.countOf(s)});
    }
  }

  // ---------------- tocar el mapa ----------------
  void _tapCountry(int c) {
    final g = _g;
    if (g == null || !_myTurn || _battle) return;
    final me = _mySeat;
    HapticFeedback.selectionClick();
    switch (g.phase) {
      case 0 || 1:
        if (g.owner[c] != me) return;
        if (g.phase == 1 && g.cards[me].length >= 5) {
          _cardsSheet();
          return;
        }
        final k = _step == 0 ? g.pending : min(_step, g.pending);
        _act([0, c, k]);
      case 2:
        if (g.owner[c] == me) {
          setState(() => _sel = g.armies[c] >= 2 ? c : -1);
        } else if (_sel >= 0 && g.canAttack(me, _sel, c)) {
          setState(() {
            _bFrom = _sel;
            _bTo = c;
            _battle = true;
            _bRolled = false;
          });
        }
      case 4:
        if (g.owner[c] != me) return;
        if (_sel >= 0 && _sel != c && TacticaMap.adj[_sel].contains(c) && g.movable(_sel) > 0) {
          _askRegroup(_sel, c);
        } else {
          setState(() => _sel = g.movable(c) > 0 ? c : -1);
        }
    }
  }

  Future<void> _askMove() async {
    final g = _g!;
    if (g.phase != 3) return;
    final mx = min(3, g.armies[g.lastFrom] - 1);
    if (mx <= 1) {
      _act([2, 1]);
      return;
    }
    final k = await _numberSheet('¿Cuántos ejércitos pasás a ${TacticaMap.paises[g.lastTo].name}?', 1, mx, mx);
    if (mounted && _g == g && g.phase == 3) {
      _act([2, k ?? 1]);
      _closeBattle();
    }
  }

  Future<void> _askRegroup(int from, int to) async {
    final g = _g!;
    final mx = g.movable(from);
    final k = await _numberSheet('Mover de ${TacticaMap.paises[from].name} a ${TacticaMap.paises[to].name}', 1, mx, mx);
    if (k != null && mounted) {
      _act([4, from, to, k]);
      setState(() => _sel = -1);
    }
  }

  Future<int?> _numberSheet(String title, int lo, int hi, int def) {
    var v = def.toDouble();
    return showModalBottomSheet<int>(
      context: context,
      backgroundColor: const Color(0xF00B1020),
      isDismissible: lo > 1 || title.startsWith('Mover'),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 18),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(title, textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFFFDE68A), fontWeight: FontWeight.w900, fontSize: 17)),
            Text('${v.round()}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 30)),
            if (hi > lo) Slider(value: v, min: lo.toDouble(), max: hi.toDouble(), divisions: hi - lo, onChanged: (x) => set(() => v = x)),
            NeonButton(label: 'Listo', icon: Icons.check_rounded, color: const Color(0xFF22C55E), loud: true, onTap: () => Navigator.pop(ctx, v.round())),
          ]),
        ),
      ),
    );
  }

  // ---------------- batalla ----------------
  void _battleSettled(List<int> faces) {
    final g = _g;
    if (g == null || !_battle) return;
    final a = g.atkDice(_bFrom), d = g.defDice(_bTo);
    if (faces.length < a + d) return;
    final s = g.turn;
    final m = [1, _bFrom, _bTo, ...faces.sublist(0, a), ...faces.sublist(a, a + d)];
    _bRolled = true;
    if (_seats[s] == _cpu) {
      _doMove(s, m);
      // la compu: un momento para ver el resultado y sigue sola
      Future.delayed(const Duration(milliseconds: 1500), () {
        if (mounted) setState(() => _battle = false);
      });
    } else {
      _act(m);
    }
    setState(() {});
  }

  void _closeBattle() {
    setState(() {
      _battle = false;
      _bRolled = false;
    });
  }

  void _againBattle() {
    final g = _g!;
    if (!g.canAttack(_mySeat, _bFrom, _bTo)) {
      _closeBattle();
      return;
    }
    setState(() => _bRolled = false);
  }

  // ---------------- red ----------------
  Future<void> _send() async {
    final room = _room, g = _g;
    if (room == null || !room.isHost || g == null) return;
    await room.send({'ev': 'st', ..._state(g)});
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
        if (n == g.history.length && s >= 0 && g.turn == s && g.apply(s, m)) _after(s, m);
        _send();
      }
      return;
    }
    if (d['ev'] != 'st' || src != _room!.host) return;
    final moves = d['moves'] as List? ?? const [];
    final seed = (d['seed'] as num).toInt();
    final g = _g;
    if (g == null || g.seed != seed || moves.length != g.history.length) {
      final grew = g != null && g.seed == seed && moves.length == g.history.length + 1;
      _seats = [for (final x in d['seats'] as List) '$x'];
      _g = Tactica.replay((d['n'] as num).toInt(), seed, moves);
      if (g == null || g.seed != seed) {
        _endShown = false;
        _audio.play('start');
        if (_mySeat >= 0) Future.delayed(const Duration(milliseconds: 600), _showGoal);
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
    final res = await createRoom('tactica', _room!.others, rematchOf: widget.mid);
    if (res != null && mounted) openGame(context, res.$2, res.$1, replace: true);
  }

  // ---------------- objetivo y tarjetas ----------------
  void _showGoal() {
    final g = _g;
    if (g == null || _mySeat < 0) return;
    final me = _mySeat;
    final (have, tot) = g.goalProgress(me);
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF0B1020),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22), side: BorderSide(color: _cols[me], width: 2)),
        title: Row(children: [
          Image.asset('assets/tactica/ui_target.webp', height: 40),
          const SizedBox(width: 10),
          const Expanded(child: Text('Tu objetivo secreto', style: TextStyle(color: Color(0xFFFDE68A), fontWeight: FontWeight.w900))),
        ]),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(g.goalText(me), style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w800)),
          const SizedBox(height: 10),
          LinearProgressIndicator(value: tot == 0 ? 0 : have / tot, color: _cols[me], backgroundColor: Colors.white12, minHeight: 8),
          const SizedBox(height: 6),
          Text('Avance: $have de $tot', style: const TextStyle(color: Colors.white70)),
          const SizedBox(height: 10),
          Text('También ganás ocupando ${Tactica.common} países (tenés ${g.countOf(me)}).', style: const TextStyle(color: Colors.white60, fontSize: 13)),
        ]),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Entendido'))],
      ),
    );
  }

  Future<void> _cardsSheet() async {
    final g = _g;
    if (g == null || _mySeat < 0) return;
    final me = _mySeat;
    final pick = <int>{};
    await showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xF00B1020),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => StatefulBuilder(builder: (ctx, set) {
        final hand = g.cards[me];
        final can = _myTurn && g.phase == 1 && pick.length == 3 && g.validExchange([for (final i in pick) hand[i]]);
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(hand.length >= 5 ? 'Tenés 5 tarjetas: canjeá 3 antes de poner' : 'Tus tarjetas · canje: +${g.exchangeValue(me)} ejércitos',
                style: const TextStyle(color: Color(0xFFFDE68A), fontWeight: FontWeight.w900, fontSize: 16)),
            const Text('Tres iguales o tres distintas (el comodín sirve para todo)', style: TextStyle(color: Colors.white54, fontSize: 12)),
            const SizedBox(height: 10),
            if (hand.isEmpty) const Text('Todavía no tenés tarjetas: conquistá un país en tu turno para recibir una.', style: TextStyle(color: Colors.white70)),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (var i = 0; i < hand.length; i++)
                GestureDetector(
                  onTap: () => set(() => pick.contains(i) ? pick.remove(i) : (pick.length < 3 ? pick.add(i) : null)),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 150),
                    width: 92,
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: pick.contains(i) ? const Color(0x55D4AF37) : Colors.white.withValues(alpha: .06),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: pick.contains(i) ? const Color(0xFFD4AF37) : Colors.white24, width: 2),
                    ),
                    child: Column(children: [
                      Image.asset('assets/tactica/${const ['card_shield', 'card_anchor', 'card_star', 'card_wild'][Tactica.symbol(hand[i])]}.webp', height: 38),
                      Text(hand[i] >= 44 ? 'Comodín' : TacticaMap.paises[hand[i]].name, textAlign: TextAlign.center, maxLines: 2, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
                    ]),
                  ),
                ),
            ]),
            const SizedBox(height: 12),
            if (_myTurn && g.phase == 1)
              NeonButton(
                label: 'Canjear',
                icon: Icons.swap_horiz_rounded,
                color: const Color(0xFFD4AF37),
                loud: true,
                onTap: can
                    ? () {
                        final idx = pick.toList()..sort();
                        Navigator.pop(ctx);
                        _act([6, ...idx]);
                      }
                    : null,
              ),
          ]),
        );
      }),
    );
  }

  // ---------------- pantalla ----------------
  @override
  Widget build(BuildContext context) {
    final g = _g;
    return Scaffold(
      backgroundColor: const Color(0xFF040814),
      body: Stack(children: [
        SafeArea(child: g == null ? (_host ? _setup() : _waiting()) : _playing(g)),
        if (g != null && _battle) Positioned.fill(child: _battleView(g)),
        if (g != null && g.over && _victory) Positioned.fill(child: _victoryView(g)),
        if (g != null && _tick - _flashAt < 10) Positioned.fill(child: IgnorePointer(child: _flashBanner())),
        Positioned.fill(child: Confetti(shot: _confetti)),
      ]),
    );
  }

  Widget _flashBanner() => Align(
        alignment: const Alignment(-.25, -.75),
        child: TweenAnimationBuilder<double>(
          key: ValueKey('fl$_flashAt'),
          tween: Tween(begin: 0, end: 1),
          duration: const Duration(milliseconds: 600),
          curve: Curves.elasticOut,
          builder: (_, v, c) => Transform.scale(scale: .5 + .5 * v, child: c),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
            decoration: BoxDecoration(
              color: const Color(0xEE0B1020),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFF38BDF8), width: 2),
              boxShadow: const [BoxShadow(color: Color(0x8838BDF8), blurRadius: 18)],
            ),
            child: Text(_flash, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 16)),
          ),
        ),
      );

  Widget _waiting() => Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const SizedBox(width: 44, height: 44, child: CircularProgressIndicator(color: Color(0xFF38BDF8), strokeWidth: 4)),
          const SizedBox(height: 14),
          Text('${_room?.name(_room!.host) ?? ''} está repartiendo el mundo', style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800)),
        ]),
      );

  Widget _chips(List<(int, String)> opts, int value, void Function(int) set) => Wrap(spacing: 8, runSpacing: 6, children: [
        for (final (v, label) in opts)
          ChoiceChip(label: Text(label, style: const TextStyle(fontWeight: FontWeight.w800)), selected: value == v, onSelected: (_) => setState(() => set(v))),
      ]);

  Widget _lbl(String t) => Padding(
        padding: const EdgeInsets.only(bottom: 6, left: 4, top: 12),
        child: Text(t, style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w900, letterSpacing: 2, fontSize: 12)),
      );

  Widget _setup() {
    final humans = _humans.length;
    return Row(children: [
      Expanded(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: CustomPaint(painter: _MapPainter(null, -1, const {}, 0, const []), child: const SizedBox.expand()),
          ),
        ),
      ),
      SizedBox(
        width: min(330.0, MediaQuery.of(context).size.width), // en pantallas muy chicas, el panel ocupa todo
        child: ListView(padding: const EdgeInsets.fromLTRB(12, 12, 16, 16), children: [
          Row(children: [
            IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.arrow_back_rounded, color: Colors.white)),
            Image.asset('assets/tactica/ui_globe.webp', height: 34),
            const SizedBox(width: 6),
            const Flexible(child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text('TÁCTICA GLOBAL', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, letterSpacing: 3, fontSize: 18)))),
          ]),
          const Text('Conquistá el mundo con tu objetivo secreto. Los ataques se tiran sacudiendo los dados.', style: TextStyle(color: Colors.white70)),
          _lbl('JUGADORES'),
          _chips([for (var n = max(2, humans); n <= 6; n++) (n, '$n')], max(_players, humans), (v) => _players = v),
          if (max(_players, humans) > humans) ...[
            _lbl('COMPU'),
            _chips(const [(0, '🙂 Fácil'), (1, '😐 Normal'), (2, '😈 Difícil')], _level, (v) => _level = v),
            _lbl('ATAQUES DE LA COMPU'),
            _chips(const [(0, 'Rápidos'), (1, 'Con dados 3D')], _cpu3d ? 1 : 0, (v) => _cpu3d = v == 1),
          ],
          const SizedBox(height: 16),
          if (_saved != null) ...[
            NeonButton(label: 'Seguir la partida guardada', icon: Icons.restore_rounded, color: const Color(0xFF38BDF8), onTap: _resume, height: 52),
            const SizedBox(height: 8),
          ],
          NeonButton(label: '¡A JUGAR!', icon: Icons.public_rounded, color: const Color(0xFFE53935), onTap: _start, height: 58, loud: true),
        ]),
      ),
    ]);
  }

  Set<int> _targets(Tactica g) {
    final me = _mySeat;
    if (!_myTurn || _sel < 0) return const {};
    if (g.phase == 2) return {for (final o in TacticaMap.adj[_sel]) if (g.owner[o] != me) o};
    if (g.phase == 4) return {for (final o in TacticaMap.adj[_sel]) if (g.owner[o] == me) o};
    return const {};
  }

  Widget _playing(Tactica g) {
    return Row(children: [
      Expanded(
        child: LayoutBuilder(builder: (context, box) {
          final k = min(box.maxWidth / 1000, box.maxHeight / 560);
          final mapSize = Size(1000 * k, 560 * k);
          return InteractiveViewer(
            minScale: 1,
            maxScale: 3.5,
            boundaryMargin: const EdgeInsets.all(40),
            child: Center(
              child: GestureDetector(
                onTapUp: (d) {
                  final p = d.localPosition / k;
                  final hit = _Geo.hit(p);
                  if (hit >= 0) {
                    _tapCountry(hit);
                    return;
                  }
                  var best = -1;
                  var bd = 34.0;
                  for (var i = 0; i < TacticaMap.paises.length; i++) {
                    final c = TacticaMap.paises[i];
                    final dd = (Offset(c.x, c.y) - p).distance;
                    if (dd < bd) {
                      bd = dd;
                      best = i;
                    }
                  }
                  if (best >= 0) _tapCountry(best);
                },
                child: CustomPaint(
                  size: mapSize,
                  painter: _MapPainter(g, _sel, _targets(g), _tick, _cols, me: _mySeat),
                  foregroundPainter: _FxPainter(_fx, DateTime.now().millisecondsSinceEpoch),
                ),
              ),
            ),
          );
        }),
      ),
      SizedBox(width: 236, child: _panel(g)),
    ]);
  }

  Widget _panel(Tactica g) {
    final me = _mySeat;
    final turnCol = _cols[g.turn];
    final phaseText = g.over
        ? (g.winner != null && _seats[g.winner!] == _me ? '🏆 ¡Ganaste!' : '🏆 Ganó ${_name(g.winner ?? 0)}')
        : switch (g.phase) {
            0 => 'Ubicación inicial',
            1 => 'Refuerzos',
            2 => 'Ataque',
            3 => 'Ocupar el país',
            _ => 'Reagrupar',
          };
    String hint() {
      if (g.over) {
        final w = g.winner!;
        return g.winByCommon ? 'Ocupó ${Tactica.common} países.' : 'Cumplió su objetivo: ${g.goalText(w)}.';
      }
      if (!_myTurn) return 'Juega ${_name(g.turn)}…';
      return switch (g.phase) {
        0 || 1 => 'Poné ${g.pending} ejército${g.pending == 1 ? '' : 's'}: tocá tus países.',
        2 => _sel < 0 ? 'Tocá un país tuyo (2+ ejércitos) para atacar desde ahí.' : 'Ahora tocá un vecino enemigo.',
        3 => 'Elegí cuántos pasás.',
        _ => _sel < 0 ? 'Podés mover ejércitos entre tus países vecinos, o terminar.' : 'Tocá el país vecino al que los mandás.',
      };
    }

    return Container(
      decoration: const BoxDecoration(color: Color(0xFF070C1C), border: Border(left: BorderSide(color: Color(0x3338BDF8)))),
      child: ListView(padding: const EdgeInsets.fromLTRB(10, 6, 10, 10), children: [
        Row(children: [
          IconButton(visualDensity: VisualDensity.compact, onPressed: () => Navigator.pop(context), icon: const Icon(Icons.arrow_back_rounded, color: Colors.white70)),
          Expanded(child: Text(phaseText, style: TextStyle(color: turnCol, fontWeight: FontWeight.w900, fontSize: 16))),
        ]),
        Text(hint(), style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        if (_myTurn && (g.phase == 0 || g.phase == 1))
          Wrap(spacing: 6, children: [
            for (final (v, l) in const [(1, 'De a 1'), (3, 'De a 3'), (0, 'Todos')])
              ChoiceChip(
                visualDensity: VisualDensity.compact,
                label: Text(l, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                selected: _step == v,
                onSelected: (_) => setState(() => _step = v),
              ),
          ]),
        if (_myTurn && g.phase == 2) ...[
          const SizedBox(height: 4),
          NeonButton(label: 'Terminar ataques', icon: Icons.flag_rounded, color: const Color(0xFF64748B), height: 46, onTap: () => _act([3])),
        ],
        if (_myTurn && (g.phase == 2 || g.phase == 4)) ...[
          const SizedBox(height: 6),
          NeonButton(label: 'Terminar turno', icon: Icons.skip_next_rounded, color: const Color(0xFF22C55E), height: 46, loud: true, onTap: () => _act([5])),
        ],
        const SizedBox(height: 8),
        Row(children: [
          if (me >= 0)
            Expanded(child: NeonButton(label: 'Objetivo', icon: Icons.my_location_rounded, color: _cols[me], height: 44, onTap: _showGoal)),
          if (me >= 0) const SizedBox(width: 6),
          if (me >= 0)
            Expanded(
              child: NeonButton(
                label: 'Tarjetas ${g.cards[me].length}',
                icon: Icons.style_rounded,
                color: const Color(0xFFD4AF37),
                height: 44,
                loud: _myTurn && g.phase == 1 && g.cards[me].length >= 3,
                onTap: _cardsSheet,
              ),
            ),
        ]),
        const SizedBox(height: 10),
        for (var s = 0; s < g.players; s++)
          Container(
            margin: const EdgeInsets.only(bottom: 4),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
            decoration: BoxDecoration(
              color: g.turn == s ? _cols[s].withValues(alpha: .18) : Colors.white.withValues(alpha: .04),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: g.turn == s ? _cols[s] : Colors.transparent),
            ),
            child: Row(children: [
              Container(width: 12, height: 12, decoration: BoxDecoration(color: _cols[s], shape: BoxShape.circle)),
              const SizedBox(width: 6),
              Expanded(
                child: Text(_name(s), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: g.alive[s] ? Colors.white : Colors.white30, fontWeight: FontWeight.w800, fontSize: 12, decoration: g.alive[s] ? null : TextDecoration.lineThrough)),
              ),
              Text('${g.countOf(s)}', style: const TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.w800)),
              Image.asset('assets/tactica/ui_flag.webp', height: 14),
              const SizedBox(width: 3),
              Text('${g.armiesOf(s)}', style: const TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.w800)),
              Image.asset('assets/tactica/soldier_$s.webp', height: 15),
              const SizedBox(width: 3),
              Text('${g.cards[s].length}', style: const TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.w800)),
              Image.asset('assets/tactica/card_back.webp', height: 13),
            ]),
          ),
        // resultado de la última batalla (rápido)
        if (_tick - _bAt < 8 && g.lastFrom >= 0 && !_battle) _quickResult(g),
        if (g.over) ...[
          const SizedBox(height: 8),
          if (_host) NeonButton(label: widget.solo || _room == null ? 'Otra' : 'Revancha', icon: Icons.replay_rounded, color: const Color(0xFFE53935), loud: true, onTap: _again),
        ],
      ]),
    );
  }

  Widget _quickResult(Tactica g) => Container(
        margin: const EdgeInsets.only(top: 6),
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(color: Colors.black.withValues(alpha: .5), borderRadius: BorderRadius.circular(12), border: Border.all(color: Colors.white24)),
        child: Column(children: [
          Text('${TacticaMap.paises[g.lastFrom].name} → ${TacticaMap.paises[g.lastTo].name}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12)),
          const SizedBox(height: 4),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [for (final v in g.lastAtk) StillDie(face: v, style: 1, size: 20)]),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [for (final v in g.lastDef) StillDie(face: v, style: 3, size: 20)]),
          Text('Ataque −${g.lastAtkLoss} · Defensa −${g.lastDefLoss}${g.lastConquest ? ' · ¡conquistado!' : ''}', style: const TextStyle(color: Color(0xFFFDE68A), fontSize: 11, fontWeight: FontWeight.w800)),
        ]),
      );

  /// Fin de la partida: festejo si ganaste (o quién ganó), y se revelan los objetivos de todos.
  Widget _victoryView(Tactica g) {
    final w = g.winner ?? 0;
    final won = _seats[w] == _me;
    final col = _cols[w];
    return Container(
      color: Colors.black.withValues(alpha: .55),
      child: SafeArea(
        child: Center(
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: const Duration(milliseconds: 900),
            curve: Curves.elasticOut,
            builder: (_, v, c) => Transform.scale(scale: .5 + .5 * v, child: c),
            child: Container(
              width: 560,
              padding: const EdgeInsets.fromLTRB(22, 14, 22, 14),
              decoration: BoxDecoration(
                gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color.lerp(const Color(0xFF0B1020), col, .35)!, const Color(0xF00B1020)]),
                borderRadius: BorderRadius.circular(28),
                border: Border.all(color: won ? const Color(0xFFFDE68A) : col, width: 3),
                boxShadow: [BoxShadow(color: (won ? const Color(0xFFFDE68A) : col).withValues(alpha: .55), blurRadius: 40, spreadRadius: 4)],
              ),
              child: SingleChildScrollView(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  // trofeo que late
                  TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: 1),
                    duration: const Duration(milliseconds: 1400),
                    curve: Curves.easeInOut,
                    builder: (_, v, c) => Transform.rotate(angle: sin(v * pi * 4) * .12 * (1 - v), child: Transform.scale(scale: 1 + .15 * sin(v * pi), child: c)),
                    child: Image.asset(won ? 'assets/tactica/ui_trophy.webp' : 'assets/tactica/ui_globe.webp', height: 92),
                  ),
                  ShaderMask(
                    shaderCallback: (r) => const LinearGradient(colors: [Color(0xFFFDE68A), Color(0xFFF59E0B), Color(0xFFFDE68A)]).createShader(r),
                    child: Text(won ? '¡FELICITACIONES!' : 'FIN DE LA PARTIDA',
                        style: const TextStyle(color: Colors.white, fontSize: 32, fontWeight: FontWeight.w900, letterSpacing: 3)),
                  ),
                  const SizedBox(height: 4),
                  Text(won ? '¡Conquistaste el mundo!' : 'Ganó ${_name(w)}',
                      style: TextStyle(color: won ? Colors.white : col, fontSize: 20, fontWeight: FontWeight.w900)),
                  const SizedBox(height: 6),
                  Text(g.winByCommon ? 'Ocupó ${Tactica.common} países.' : 'Objetivo cumplido: ${g.goalText(w)}',
                      textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70, fontSize: 14)),
                  const SizedBox(height: 10),
                  // los objetivos de todos, ya sin secreto
                  for (var s = 0; s < g.players; s++)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Row(children: [
                        Container(width: 12, height: 12, decoration: BoxDecoration(color: _cols[s], shape: BoxShape.circle)),
                        const SizedBox(width: 8),
                        SizedBox(width: 90, child: Text(_name(s), style: TextStyle(color: _cols[s], fontWeight: FontWeight.w900, fontSize: 13))),
                        Expanded(child: Text(g.goalText(s), style: const TextStyle(color: Colors.white70, fontSize: 12))),
                        Text('${g.countOf(s)} países', style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w800)),
                      ]),
                    ),
                  const SizedBox(height: 12),
                  Row(children: [
                    if (_host)
                      Expanded(child: NeonButton(label: widget.solo || _room == null ? 'Jugar otra' : 'Revancha', icon: Icons.replay_rounded, color: const Color(0xFFE53935), loud: true, height: 50, onTap: () {
                        setState(() => _victory = false);
                        _again();
                      })),
                    if (_host) const SizedBox(width: 8),
                    Expanded(child: NeonButton(label: 'Ver el mapa', icon: Icons.public_rounded, color: const Color(0xFF38BDF8), height: 50, onTap: () => setState(() => _victory = false))),
                    const SizedBox(width: 8),
                    Expanded(child: NeonButton(label: 'Salir', icon: Icons.logout_rounded, color: const Color(0xFF64748B), height: 50, onTap: () => Navigator.pop(context))),
                  ]),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// La batalla: dados rojos (ataque) contra azules (defensa) en la caja 3D.
  Widget _battleView(Tactica g) {
    final from = _bFrom, to = _bTo;
    if (from < 0 || to < 0) return const SizedBox();
    final rolled = _bRolled && g.lastFrom == from && g.lastTo == to;
    final a = rolled ? g.lastAtk.length : g.atkDice(from), d = rolled ? g.lastDef.length : g.defDice(to);
    final att = g.turn, def = g.owner[to] == att && rolled ? g.owner[to] : g.owner[to];
    final mine = _myTurn;
    Widget side(int c, int s, String role, Color col) => Column(mainAxisSize: MainAxisSize.min, children: [
          Text(role, style: TextStyle(color: col, fontWeight: FontWeight.w900, letterSpacing: 2, fontSize: 12)),
          Text(TacticaMap.paises[c].name, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 16)),
          Text(_name(s), style: TextStyle(color: _cols[s], fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          TweenAnimationBuilder<double>(
            key: ValueKey('arm$c${g.armies[c]}'),
            tween: Tween(begin: 1.6, end: 1),
            duration: const Duration(milliseconds: 500),
            curve: Curves.elasticOut,
            builder: (_, v, ch) => Transform.scale(scale: v, child: ch),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Image.asset('assets/tactica/soldier_$s.webp', height: 46),
              const SizedBox(width: 4),
              Text('${g.armies[c]}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 26)),
            ]),
          ),
        ]);
    // en pantallas angostas (celular parado) los costados se achican y los botones van uno abajo del otro
    final wide = MediaQuery.of(context).size.width;
    final sideW = min(150.0, wide * .24), narrow = wide < 560;
    return Container(
      color: Colors.black.withValues(alpha: .72),
      child: SafeArea(
        child: Row(children: [
          SizedBox(width: sideW, child: Center(child: FittedBox(fit: BoxFit.scaleDown, child: side(from, att, 'ATACA', const Color(0xFFF87171))))),
          Expanded(
            child: Column(children: [
              Image.asset('assets/tactica/ui_swords.webp', height: 30),
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: DiceTable(
                    key: ValueKey('battle$from-$to-${a + d}'),
                    controller: _dice,
                    count: a + d,
                    styles: [for (var k = 0; k < a + d; k++) k < a ? 1 : 3],
                    held: List.filled(a + d, false),
                    tray: false,
                    felt: 3,
                    armed: mine && !rolled && TacticaPage.demo.isEmpty,
                    frozen: TacticaPage.demo.isNotEmpty,
                    initialFaces: rolled ? [...g.lastAtk, ...g.lastDef] : null,
                    onRollStart: () => _audio.play('shake', volume: .4),
                    onSettled: rolled ? null : _battleSettled,
                  ),
                ),
              ),
              const SizedBox(height: 6),
              if (rolled)
                Text(
                  g.lastConquest
                      ? '¡${TacticaMap.paises[to].name} conquistado!'
                      : 'Ataque pierde ${g.lastAtkLoss} · Defensa pierde ${g.lastDefLoss}',
                  style: const TextStyle(color: Color(0xFFFDE68A), fontWeight: FontWeight.w900, fontSize: 16),
                )
              else
                Text(mine ? 'Sacudí el teléfono o tocá ¡Atacar! ($a contra $d dados)' : '${_name(att)} ataca con $a contra $d dados…',
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
              const SizedBox(height: 6),
              if (g.over)
                NeonButton(label: '¡Ver el final!', icon: Icons.emoji_events_rounded, color: const Color(0xFFD4AF37), loud: true, height: 48, onTap: () => setState(() {
                      _battle = false;
                      _victory = true;
                    })),
              if (mine)
                Builder(builder: (context) {
                  final btns = <Widget>[
                    if (!rolled) NeonButton(label: '¡Atacar!', icon: narrow ? null : Icons.casino_rounded, color: const Color(0xFFE53935), loud: true, height: narrow ? 42 : 48, onTap: () => _dice.toss()),
                    if (rolled && !g.lastConquest && g.canAttack(_mySeat, from, to))
                      NeonButton(label: 'Otra vez', icon: narrow ? null : Icons.replay_rounded, color: const Color(0xFFE53935), loud: true, height: narrow ? 42 : 48, onTap: _againBattle),
                    NeonButton(label: rolled ? 'Listo' : 'Cancelar', icon: narrow ? null : Icons.close_rounded, color: const Color(0xFF64748B), height: narrow ? 42 : 48, onTap: _closeBattle),
                  ];
                  return narrow
                      ? Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: Column(mainAxisSize: MainAxisSize.min, children: [for (final b in btns) Padding(padding: const EdgeInsets.only(bottom: 6), child: SizedBox(width: double.infinity, child: b))]),
                        )
                      : Row(children: [
                          for (final b in btns) ...[const SizedBox(width: 6), Expanded(child: b)],
                          const SizedBox(width: 6),
                        ]);
                }),
              const SizedBox(height: 8),
            ]),
          ),
          SizedBox(width: sideW, child: Center(child: FittedBox(fit: BoxFit.scaleDown, child: side(to, def, 'DEFIENDE', const Color(0xFF60A5FA))))),
        ]),
      ),
    );
  }
}

/// El mapa: océano con grilla, continentes que brillan, rutas entre países y los países como
/// fichas de neón del color de su dueño con la cantidad de ejércitos.
class _MapPainter extends CustomPainter {
  final Tactica? g;
  final int sel;
  final Set<int> targets;
  final int tick;
  final List<Color> cols;
  final int me; // mis países se ven más vivos que los de los rivales
  _MapPainter(this.g, this.sel, this.targets, this.tick, this.cols, {this.me = -1});

  @override
  void paint(Canvas canvas, Size size) {
    final k = size.width / 1000;
    canvas.save();
    canvas.scale(k, size.height / 560);
    const rect = Rect.fromLTWH(0, 0, 1000, 560);
    canvas.drawRect(rect, Paint()..shader = ui.Gradient.radial(const Offset(500, 280), 620, const [Color(0xFF0B1A3A), Color(0xFF050B1C)]));
    final grid = Paint()
      ..color = const Color(0x1438BDF8)
      ..strokeWidth = 1;
    for (var x = 0.0; x <= 1000; x += 50) {
      canvas.drawLine(Offset(x, 0), Offset(x, 560), grid);
    }
    for (var y = 0.0; y <= 560; y += 50) {
      canvas.drawLine(Offset(0, y), Offset(1000, y), grid);
    }
    // continentes: masas de tierra con costa de neón
    for (var c = 0; c < TacticaMap.conts.length; c++) {
      final m = _Geo.shapes[c];
      canvas.drawPath(
        m,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 10
          ..color = _contCols[c].withValues(alpha: .35)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
      );
      canvas.drawPath(m, Paint()..color = const Color(0xFF0E1A33));
    }
    // países: territorio del color de su dueño, con su borde
    for (var i = 0; i < TacticaMap.paises.length; i++) {
      final p = TacticaMap.paises[i];
      final col = g == null ? _contCols[p.cont] : cols[g!.owner[i]];
      final cell = _Geo.cells[i];
      final hi = i == sel || targets.contains(i);
      final mine = g == null || me < 0 || g!.owner[i] == me;
      final a0 = hi ? .78 : (mine ? .62 : .3), a1 = hi ? .5 : (mine ? .36 : .14);
      canvas.drawPath(
        cell,
        Paint()..shader = ui.Gradient.radial(Offset(p.x, p.y), 80, [col.withValues(alpha: a0), col.withValues(alpha: a1)]),
      );
      canvas.drawPath(
        cell,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = i == sel ? 3 : 1.1
          ..color = i == sel ? Colors.white : Colors.white.withValues(alpha: .38),
      );
    }
    for (var c = 0; c < TacticaMap.conts.length; c++) {
      canvas.drawPath(
        _Geo.shapes[c],
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2
          ..color = _contCols[c].withValues(alpha: .9),
      );
    }
    for (var c = 0; c < TacticaMap.conts.length; c++) {
      final (cx, cy) = TacticaMap.labels[c];
      final tp = TextPainter(
        text: TextSpan(text: '${TacticaMap.conts[c].toUpperCase()} +${TacticaMap.bonus[c]}', style: TextStyle(fontFamily: 'Roboto', color: _contCols[c].withValues(alpha: .7), fontSize: 13, fontWeight: FontWeight.w900, letterSpacing: 2)),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset((cx - tp.width / 2).clamp(2, 998 - tp.width), cy - tp.height / 2));
    }
    // rutas
    final land = Paint()
      ..color = const Color(0x2EA5F3FC)
      ..strokeWidth = 1.5;
    final seaP = Paint()
      ..color = const Color(0x55A5F3FC)
      ..strokeWidth = 1.6;
    for (var i = 0; i < TacticaMap.adj.length; i++) {
      for (final j in TacticaMap.adj[i]) {
        if (j < i) continue;
        final a = Offset(TacticaMap.bx(i), TacticaMap.by(i)), b = Offset(TacticaMap.bx(j), TacticaMap.by(j));
        final isSea = TacticaMap.sea.contains((i, j)) || TacticaMap.sea.contains((j, i));
        if (i == 0 && j == 34) {
          // Alaska y Siberia se tocan por el borde del mapa
          _dash(canvas, a, Offset(0, a.dy), seaP);
          _dash(canvas, b, Offset(1000, a.dy), seaP);
          continue;
        }
        isSea ? _dash(canvas, a, b, seaP) : canvas.drawLine(a, b, land);
      }
    }
    // países
    final pulse = .5 + .5 * sin(tick * .8);
    for (var i = 0; i < TacticaMap.paises.length; i++) {
      final p = TacticaMap.paises[i];
      final c = Offset(TacticaMap.bx(i), TacticaMap.by(i));
      final mine = g == null || me < 0 || g!.owner[i] == me;
      final base = g == null ? _contCols[p.cont] : cols[g!.owner[i]];
      // las fichas rivales, más apagadas
      final col = mine ? base : Color.lerp(base, const Color(0xFF0B1020), .45)!;
      final r = mine && g != null && me >= 0 ? 15.5 : 13.0;
      if (mine && g != null && me >= 0) {
        canvas.drawCircle(
          c,
          r + 3,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.2
            ..color = Colors.white.withValues(alpha: .9),
        );
      }
      if (targets.contains(i)) {
        canvas.drawCircle(
          c,
          r + 7 + 3 * pulse,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3
            ..color = Colors.white.withValues(alpha: .5 + .4 * pulse),
        );
      }
      final owner = g == null ? -1 : g!.owner[i];
      final hasBase = owner >= 0 && _Sprites.img['base_$owner'] != null;
      if (hasBase) {
        // base del jugador (las rivales, más apagadas); con muchas tropas, un tanque al lado
        if (mine && me >= 0) {
          canvas.drawCircle(c + const Offset(0, 2), 19, Paint()
            ..color = Colors.white.withValues(alpha: .55)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 9));
        }
        _Sprites.draw(canvas, 'base_$owner', c + const Offset(0, 2), mine ? 34 : 29, dim: mine ? 1 : .55, opacity: mine ? 1 : .9);
        if (g!.armies[i] >= 8) _Sprites.draw(canvas, 'tank_$owner', c + const Offset(20, -13), 19, dim: mine ? 1 : .6);
      } else {
      canvas.drawCircle(
        c,
        r + 5,
        Paint()
          ..color = col.withValues(alpha: .45)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
      );
      canvas.drawCircle(c, r, Paint()..shader = ui.Gradient.radial(c - const Offset(5, 6), r * 1.4, [Color.lerp(col, Colors.white, .35)!, col, Color.lerp(col, Colors.black, .45)!], const [0, .55, 1]));
      canvas.drawCircle(
        c,
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = i == sel ? 4 : 1.5
          ..color = i == sel ? Colors.white : Colors.white.withValues(alpha: .5),
      );
      }
      if (g != null) {
        final tp = TextPainter(
          text: TextSpan(
            text: '${g!.armies[i]}',
            style: TextStyle(
              fontFamily: 'Roboto',
              color: hasBase ? Colors.white : (col.computeLuminance() > .5 ? Colors.black : (mine ? Colors.white : Colors.white70)),
              fontSize: mine ? 15 : 13,
              fontWeight: FontWeight.w900,
              shadows: hasBase ? const [Shadow(blurRadius: 3), Shadow(blurRadius: 1), Shadow(color: Colors.black, offset: Offset(1, 1))] : null,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, c - Offset(tp.width / 2, tp.height / 2));
      }
      final np = TextPainter(
        text: TextSpan(text: p.name, style: const TextStyle(fontFamily: 'Roboto', color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800, shadows: [Shadow(blurRadius: 4), Shadow(blurRadius: 2)])),
        textDirection: TextDirection.ltr,
      )..layout();
      np.paint(canvas, Offset(c.dx - np.width / 2, c.dy + r + 2));
    }
    canvas.restore();
  }

  void _dash(Canvas c, Offset a, Offset b, Paint p) {
    final d = b - a;
    final len = d.distance;
    final u = d / len;
    for (var t = 0.0; t < len; t += 12) {
      c.drawLine(a + u * t, a + u * min(t + 6, len), p);
    }
  }

  @override
  bool shouldRepaint(_MapPainter old) => true;
}

/// Formas del mapa (en unidades del dibujo, 1000×560), calculadas una sola vez.
/// Las costas son contornos simplificados (longitud, latitud) de los continentes e islas;
/// cada país se queda con la parte de su tierra más cercana a su centro.
class _Geo {
  static List<Path>? _cells, _shapes;

  // ---- costas (longitud, latitud) ----
  static const _northAmerica = [
    (-168.0, 66.0), (-162.0, 70.0), (-156.0, 71.3), (-141.0, 70.0), (-128.0, 70.0), (-115.0, 68.5), (-95.0, 71.5), (-82.0, 69.0), (-80.0, 63.0),
    (-94.0, 59.0), (-92.0, 57.0), (-82.0, 55.0), (-79.0, 51.5), (-79.0, 57.0), (-77.0, 61.0), (-70.0, 61.0), (-64.0, 60.0), (-61.0, 56.0), (-56.0, 52.0),
    (-60.0, 47.0), (-64.0, 45.0), (-70.0, 43.5), (-70.0, 41.5), (-74.0, 40.5), (-76.0, 37.0), (-75.5, 35.2), (-80.5, 32.0), (-81.0, 30.0), (-80.0, 26.0),
    (-81.0, 25.2), (-82.7, 28.0), (-84.5, 30.0), (-89.0, 30.2), (-90.0, 29.0), (-94.0, 29.6), (-97.2, 27.5), (-97.5, 24.0), (-97.4, 21.5), (-96.0, 19.0),
    (-94.5, 18.2), (-91.0, 18.7), (-90.4, 21.0), (-87.0, 21.5), (-87.5, 18.0), (-88.3, 15.8), (-84.0, 15.8), (-83.2, 15.0), (-83.5, 11.0), (-81.5, 9.0),
    (-79.5, 9.5), (-77.5, 8.5), (-78.5, 7.2), (-80.0, 7.3), (-83.0, 8.2), (-85.7, 10.0), (-87.5, 13.0), (-91.0, 13.9), (-94.0, 16.0), (-96.5, 15.7),
    (-101.0, 17.2), (-105.5, 20.0), (-105.2, 21.8), (-107.0, 24.0), (-109.0, 26.0), (-111.0, 28.5), (-112.8, 31.5), (-114.8, 31.9), (-113.0, 29.0),
    (-111.5, 26.0), (-109.5, 23.0), (-112.0, 25.0), (-114.5, 28.0), (-116.7, 31.5), (-117.1, 32.6), (-118.5, 34.0), (-120.6, 34.6), (-122.5, 37.8),
    (-124.2, 40.5), (-124.0, 46.0), (-124.7, 48.4), (-123.0, 49.0), (-127.0, 50.5), (-130.0, 54.5), (-133.0, 57.0), (-136.0, 58.5), (-140.0, 59.8),
    (-146.0, 60.8), (-152.0, 59.0), (-154.0, 57.5), (-158.0, 56.5), (-162.0, 55.0), (-158.0, 58.5), (-162.0, 58.7), (-165.0, 60.5), (-165.0, 62.5),
    (-161.0, 64.0), (-166.0, 65.5),
  ];
  static const _greenland = [
    (-73.0, 78.0), (-60.0, 82.0), (-30.0, 83.0), (-18.0, 80.0), (-20.0, 75.0), (-22.0, 70.0), (-32.0, 68.0), (-40.0, 65.0), (-43.0, 60.0),
    (-48.0, 61.0), (-51.0, 64.0), (-53.0, 67.0), (-55.0, 71.0), (-60.0, 75.5), (-68.0, 77.0),
  ];
  static const _cuba = [(-85.0, 21.9), (-82.0, 23.1), (-79.5, 22.8), (-77.0, 21.6), (-74.2, 20.2), (-77.5, 19.9), (-80.0, 21.7), (-83.5, 21.8)];
  static const _southAmerica = [
    (-77.5, 8.5), (-75.5, 10.8), (-72.0, 12.2), (-71.5, 10.8), (-70.0, 12.0), (-66.0, 10.6), (-62.0, 10.7), (-60.5, 8.3), (-57.0, 6.0), (-52.0, 5.0),
    (-50.0, 1.8), (-49.0, 0.0), (-44.5, -2.5), (-40.0, -2.8), (-35.2, -5.5), (-34.8, -8.0), (-37.0, -11.0), (-39.0, -17.0), (-40.5, -21.0), (-42.0, -23.0),
    (-45.0, -23.8), (-48.5, -26.0), (-48.7, -28.5), (-52.0, -32.0), (-53.5, -34.0), (-56.0, -34.9), (-57.5, -36.0), (-57.0, -38.5), (-62.0, -39.0),
    (-62.3, -41.0), (-65.0, -41.5), (-63.5, -42.8), (-65.5, -45.0), (-67.5, -46.5), (-65.8, -48.0), (-69.0, -51.0), (-68.5, -52.4), (-68.0, -54.5),
    (-66.5, -55.0), (-70.0, -55.2), (-73.5, -53.0), (-75.5, -50.0), (-74.5, -46.0), (-73.5, -42.5), (-73.5, -38.0), (-71.7, -33.0), (-71.5, -28.0),
    (-70.5, -23.0), (-70.2, -18.4), (-72.0, -17.0), (-76.0, -14.0), (-78.0, -11.0), (-79.5, -7.5), (-81.2, -5.5), (-80.3, -3.4), (-80.0, -1.0),
    (-80.5, 0.8), (-78.8, 1.5), (-77.5, 3.8), (-77.3, 6.5),
  ];
  static const _africa = [
    (-6.0, 35.8), (-2.0, 35.1), (3.0, 36.8), (10.0, 37.2), (10.2, 33.8), (15.0, 32.3), (19.5, 30.4), (20.0, 32.0), (25.0, 32.0), (29.0, 31.0),
    (32.3, 31.2), (34.2, 27.8), (35.0, 24.0), (37.0, 21.0), (38.5, 18.0), (39.5, 15.5), (42.8, 12.4), (44.0, 10.4), (51.0, 11.8), (51.0, 10.4),
    (48.0, 4.8), (42.0, -1.0), (40.0, -3.0), (39.0, -6.5), (40.5, -10.5), (40.6, -15.0), (36.5, -18.9), (35.3, -22.0), (32.9, -26.0), (32.5, -29.0),
    (30.0, -31.4), (27.5, -33.6), (22.0, -34.0), (18.5, -34.0), (17.8, -31.5), (15.2, -27.0), (14.5, -22.5), (11.8, -17.2), (13.5, -11.5),
    (12.2, -6.0), (9.0, -1.0), (9.6, 4.0), (8.5, 4.5), (6.0, 4.3), (3.0, 6.4), (-1.0, 5.0), (-4.5, 5.1), (-7.5, 4.4), (-11.0, 6.9), (-13.2, 8.8),
    (-15.0, 11.0), (-17.0, 14.7), (-16.2, 19.5), (-17.0, 21.0), (-14.5, 26.0), (-13.0, 27.8), (-9.8, 30.0), (-9.7, 32.5), (-6.8, 34.0),
  ];
  static const _madagascar = [(49.3, -12.0), (50.4, -15.5), (49.5, -17.5), (48.0, -22.0), (47.0, -25.0), (45.0, -25.5), (43.3, -22.0), (44.3, -18.0), (44.0, -16.2), (46.5, -15.3), (48.0, -13.5)];
  static const _eurasia = [
    (-9.0, 43.0), (-9.5, 39.0), (-8.8, 37.0), (-6.0, 36.2), (-2.0, 36.7), (0.2, 38.8), (3.0, 41.9), (3.3, 43.3), (6.5, 43.1), (8.5, 44.3), (10.2, 43.9),
    (12.5, 41.8), (15.6, 40.0), (16.0, 38.0), (18.5, 40.1), (17.0, 40.5), (15.8, 41.9), (13.0, 43.8), (12.3, 45.3), (13.8, 45.6), (19.4, 41.8),
    (19.5, 40.0), (21.1, 38.3), (22.8, 36.5), (23.0, 38.2), (24.0, 40.0), (26.2, 40.1), (26.5, 38.5), (27.5, 37.0), (29.6, 36.2), (32.8, 36.0),
    (36.0, 36.5), (35.8, 34.5), (35.0, 33.0), (34.3, 31.3), (35.0, 28.0), (38.0, 24.0), (39.5, 21.0), (41.5, 17.0), (43.3, 12.7), (45.0, 13.0),
    (51.5, 15.2), (55.0, 17.0), (57.8, 19.0), (59.8, 22.5), (56.5, 24.5), (56.2, 26.2), (54.0, 24.2), (51.5, 24.5), (50.8, 26.2), (49.5, 27.0),
    (48.0, 29.5), (50.0, 30.0), (54.0, 27.0), (57.0, 25.7), (61.5, 25.2), (66.5, 25.4), (68.0, 23.7), (70.0, 22.8), (72.7, 21.0), (73.0, 17.0),
    (74.4, 14.5), (76.0, 10.0), (77.5, 8.0), (79.5, 10.3), (80.2, 13.5), (80.2, 15.9), (82.3, 17.0), (86.5, 20.0), (87.0, 21.6), (89.0, 22.0),
    (91.8, 22.2), (92.4, 20.7), (94.3, 16.0), (97.6, 16.5), (98.5, 13.0), (99.2, 10.0), (100.4, 7.0), (101.5, 3.0), (103.5, 1.3), (104.2, 1.5),
    (103.4, 4.5), (102.2, 6.2), (100.5, 13.5), (102.5, 12.2), (105.0, 8.6), (106.7, 10.4), (109.2, 11.8), (108.5, 15.5), (106.6, 17.8), (106.5, 20.3),
    (108.0, 21.5), (110.5, 21.2), (113.5, 22.2), (117.0, 23.5), (119.6, 25.9), (121.6, 28.5), (122.0, 30.8), (120.8, 32.5), (119.2, 35.0),
    (122.5, 37.3), (118.5, 38.0), (117.7, 39.1), (121.3, 40.9), (121.6, 39.0), (125.0, 39.6), (126.5, 34.5), (129.3, 35.3), (129.5, 36.8),
    (128.5, 38.5), (129.7, 40.9), (131.0, 42.6), (135.5, 43.9), (138.5, 47.0), (140.4, 50.0), (141.0, 52.5), (137.0, 54.0), (135.0, 54.7),
    (141.0, 59.0), (149.0, 59.4), (155.0, 59.4), (163.0, 62.0), (170.0, 60.0), (177.0, 62.5), (179.0, 64.5), (186.0, 65.5), (189.0, 66.5),
    (185.0, 67.5), (180.0, 69.0), (170.0, 70.0), (160.0, 69.8), (150.0, 71.5), (140.0, 72.5), (129.0, 72.0), (120.0, 73.0), (113.0, 73.7),
    (105.0, 77.5), (98.0, 76.0), (90.0, 75.5), (80.0, 73.5), (73.0, 69.0), (70.0, 73.0), (66.0, 69.5), (60.0, 68.5), (55.0, 68.2), (44.0, 68.5),
    (40.0, 66.3), (33.0, 69.4), (25.0, 71.0), (18.0, 69.8), (12.0, 66.0), (5.0, 62.0), (5.5, 58.5), (8.0, 58.0), (10.5, 59.3), (12.5, 56.0),
    (14.0, 55.4), (16.0, 56.5), (18.0, 59.5), (19.0, 63.5), (21.5, 65.5), (25.0, 65.0), (22.0, 63.0), (21.5, 61.0), (22.5, 60.0), (28.0, 59.5),
    (24.0, 59.4), (23.5, 58.0), (21.5, 57.2), (21.0, 55.0), (19.5, 54.4), (14.0, 54.0), (11.0, 54.0), (9.8, 55.0), (9.5, 57.2), (8.0, 56.5),
    (8.5, 55.0), (8.6, 53.8), (7.0, 53.4), (4.8, 52.9), (3.5, 51.4), (1.6, 50.9), (1.4, 50.1), (-1.5, 49.6), (-1.9, 48.6), (-4.7, 48.4),
    (-2.5, 47.4), (-1.2, 46.0), (-1.5, 43.5), (-4.0, 43.4),
  ];
  static const _britain = [
    (-5.7, 50.0), (1.4, 51.2), (1.7, 52.7), (0.0, 53.5), (-1.6, 55.6), (-2.0, 57.6), (-3.5, 58.6), (-5.0, 58.6), (-6.2, 56.5), (-5.6, 55.3),
    (-3.0, 54.9), (-3.2, 53.4), (-4.6, 52.8), (-5.2, 51.7), (-3.4, 51.4),
  ];
  static const _ireland = [(-10.0, 51.6), (-6.0, 52.2), (-6.0, 54.5), (-7.5, 55.3), (-10.0, 54.2)];
  static const _iceland = [(-24.0, 64.8), (-22.0, 66.4), (-16.0, 66.5), (-13.5, 65.2), (-15.0, 64.2), (-18.8, 63.4), (-22.5, 63.8)];
  static const _japan = [
    (130.2, 31.2), (130.8, 34.0), (133.0, 35.5), (136.0, 35.8), (137.3, 37.5), (139.5, 38.4), (140.0, 40.8), (140.3, 43.3), (141.7, 45.4),
    (145.6, 43.4), (143.2, 42.0), (141.5, 40.6), (142.0, 39.0), (140.9, 36.9), (140.8, 35.2), (139.0, 34.7), (136.8, 34.3), (135.2, 33.5),
    (132.5, 33.0), (131.6, 31.6),
  ];
  static const _sumatra = [(95.3, 5.6), (98.5, 3.8), (104.5, -2.0), (106.0, -5.8), (102.3, -4.0), (98.6, 0.0), (95.2, 3.0)];
  static const _java = [(105.2, -6.7), (112.0, -6.8), (114.5, -7.8), (111.0, -8.3), (106.0, -7.4)];
  static const _borneo = [(109.0, 1.5), (109.6, -1.0), (110.2, -3.0), (114.5, -4.0), (116.4, -3.5), (117.5, 0.5), (119.0, 5.0), (117.0, 7.0), (115.5, 4.8), (113.3, 3.3), (111.0, 1.7)];
  static const _newGuinea = [
    (131.0, -1.0), (134.0, -0.8), (137.5, -1.5), (141.0, -2.6), (145.5, -4.6), (147.5, -6.0), (150.5, -10.5), (147.0, -10.0), (144.0, -7.7),
    (141.5, -9.1), (138.5, -8.3), (137.6, -5.2), (135.0, -4.4), (132.5, -4.0), (132.0, -2.6),
  ];
  static const _australia = [
    (113.5, -22.0), (114.2, -26.0), (115.0, -34.0), (118.0, -35.0), (123.5, -33.9), (129.0, -31.6), (131.5, -31.5), (134.5, -33.0), (137.8, -35.6),
    (139.6, -37.4), (143.0, -38.8), (146.3, -39.1), (150.0, -37.5), (151.3, -33.6), (153.1, -30.3), (153.2, -25.5), (150.8, -22.5), (146.3, -19.0),
    (145.4, -15.0), (143.5, -14.0), (142.5, -10.7), (141.6, -12.8), (141.5, -17.0), (139.3, -17.4), (136.7, -15.9), (136.9, -12.3), (132.6, -11.5),
    (130.0, -13.0), (129.0, -15.0), (125.8, -14.4), (122.2, -17.8), (121.0, -19.5), (116.5, -20.7),
  ];
  static const _nzNorth = [(172.7, -34.5), (174.5, -36.2), (176.0, -37.7), (178.5, -37.7), (177.0, -39.6), (175.3, -41.6), (174.6, -41.2), (174.8, -39.8), (173.8, -39.2), (174.5, -37.2)];
  static const _nzSouth = [(172.7, -40.5), (174.2, -41.7), (173.3, -43.7), (171.2, -44.5), (170.6, -45.9), (168.4, -46.6), (166.5, -45.9), (168.2, -44.0), (170.5, -43.0), (172.0, -41.3)];

  static Path _poly(List<(double, double)> pts) => Path()..addPolygon([for (final (lon, lat) in pts) Offset(TacticaMap.px(lon), TacticaMap.py(lat))], true);
  static Path _union(List<Path> ps) => ps.reduce((a, b) => Path.combine(PathOperation.union, a, b));

  /// Tierras firmes que se reparten entre varios países (por cercanía) e islas de un solo país.
  static List<(Path, List<int>)> get _groups => [
        (_poly(_northAmerica), const [0, 1, 2, 4, 5, 6]),
        (_poly(_southAmerica), const [8, 9, 10, 11, 12, 13, 14]),
        (_poly(_africa), const [23, 24, 25, 26, 27, 28]),
        (_poly(_eurasia), const [17, 18, 19, 20, 21, 22, 30, 31, 32, 33, 34, 35, 36, 37, 39]),
        (_poly(_greenland), const [3]),
        (_poly(_cuba), const [7]),
        (_union([_poly(_britain), _poly(_ireland)]), const [16]),
        (_poly(_iceland), const [15]),
        (_poly(_madagascar), const [29]),
        (_poly(_japan), const [38]),
        (_union([_poly(_sumatra), _poly(_java), _poly(_borneo)]), const [40]),
        (_poly(_newGuinea), const [41]),
        (_poly(_australia), const [42]),
        (_union([_poly(_nzNorth), _poly(_nzSouth)]), const [43]),
      ];

  static List<Path> get cells {
    if (_cells != null) return _cells!;
    final out = List<Path>.generate(TacticaMap.paises.length, (_) => Path());
    for (final (land, ids) in _groups) {
      for (final i in ids) {
        if (ids.length == 1) {
          out[i] = land;
          continue;
        }
        final pi = Offset(TacticaMap.paises[i].x, TacticaMap.paises[i].y);
        var poly = const [Offset(-50, -50), Offset(1050, -50), Offset(1050, 610), Offset(-50, 610)];
        for (final j in ids) {
          if (j == i) continue;
          poly = _clip(poly, pi, Offset(TacticaMap.paises[j].x, TacticaMap.paises[j].y));
          if (poly.isEmpty) break;
        }
        out[i] = Path.combine(PathOperation.intersect, Path()..addPolygon(poly, true), land);
      }
    }
    return _cells = out;
  }

  /// La silueta de cada continente: la unión de sus países.
  static List<Path> get shapes {
    if (_shapes != null) return _shapes!;
    final out = <Path>[];
    for (var c = 0; c < TacticaMap.conts.length; c++) {
      var p = Path();
      for (final i in TacticaMap.inCont(c)) {
        p = Path.combine(PathOperation.union, p, cells[i]);
      }
      out.add(p);
    }
    return _shapes = out;
  }

  /// Recorta el polígono a la mitad del plano más cerca de [a] que de [b].
  static List<Offset> _clip(List<Offset> poly, Offset a, Offset b) {
    final m = (a + b) / 2, n = b - a;
    double side(Offset p) => (p.dx - m.dx) * n.dx + (p.dy - m.dy) * n.dy;
    final out = <Offset>[];
    for (var k = 0; k < poly.length; k++) {
      final p = poly[k], q = poly[(k + 1) % poly.length];
      final sp = side(p), sq = side(q);
      if (sp <= 0) out.add(p);
      if ((sp <= 0) != (sq <= 0)) {
        final t = sp / (sp - sq);
        out.add(p + (q - p) * t);
      }
    }
    return out;
  }

  /// Qué país hay en ese punto del dibujo (o -1).
  static int hit(Offset p) {
    final cs = cells;
    for (var i = 0; i < cs.length; i++) {
      if (cs[i].contains(p)) return i;
    }
    return -1;
  }
}

/// Un efecto del mapa: 0 bomba en arco, 1 impacto, 2 explosión de conquista, 3 tropa que marcha.
class _Fx {
  final int kind;
  final Offset from, to;
  final Color col;
  final int start, dur;
  _Fx(this.kind, this.from, this.to, this.col, this.start, this.dur);
}

class _FxPainter extends CustomPainter {
  final List<_Fx> fx;
  final int now;
  _FxPainter(this.fx, this.now);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 1000, size.height / 560);
    for (final f in fx) {
      final t = (now - f.start) / f.dur;
      if (t < 0 || t > 1) continue;
      switch (f.kind) {
        case 0:
          _bomb(canvas, f, t);
        case 1:
          if (_Sprites.img['fx_impact'] != null) {
            _Sprites.draw(canvas, 'fx_impact', f.to, 18 + 26 * Curves.easeOut.transform(t), opacity: 1 - t * t);
          } else {
            _impact(canvas, f.to, t, f.col, 22);
          }
        case 2:
          _blast(canvas, f, t);
        case 3:
          _trooper(canvas, f, t);
      }
    }
    canvas.restore();
  }

  Offset _arc(_Fx f, double t) {
    final d = (f.to - f.from).distance;
    final h = min(140.0, 30 + d * .35);
    return Offset.lerp(f.from, f.to, t)! - Offset(0, sin(t * pi) * h);
  }

  void _bomb(Canvas c, _Fx f, double t) {
    final e = Curves.easeIn.transform(t);
    if (_Sprites.img['fx_bomb'] != null) {
      for (var k = 1; k <= 6; k++) {
        final tt = max(0.0, e - k * .035);
        c.drawCircle(_arc(f, tt), 3.2 - k * .4, Paint()..color = Color.lerp(const Color(0xFFFFE082), const Color(0xFFFF5722), k / 6)!.withValues(alpha: .7 - k * .1));
      }
      _Sprites.draw(c, 'fx_bomb', _arc(f, e), 20, angle: t * 9);
      return;
    }
    // estela de chispas
    for (var k = 1; k <= 6; k++) {
      final tt = max(0.0, e - k * .035);
      c.drawCircle(_arc(f, tt), 3.2 - k * .4, Paint()..color = Color.lerp(const Color(0xFFFFE082), const Color(0xFFFF5722), k / 6)!.withValues(alpha: .7 - k * .1));
    }
    final p = _arc(f, e);
    c.drawCircle(p, 9, Paint()
      ..color = f.col.withValues(alpha: .6)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6));
    c.drawCircle(p, 5.5, Paint()..shader = ui.Gradient.radial(p - const Offset(1.5, 2), 7, const [Color(0xFF9CA3AF), Color(0xFF1F2937)]));
    // mecha encendida
    c.drawCircle(p + const Offset(3, -5), 2 + sin(t * 40).abs(), Paint()..color = const Color(0xFFFFEB3B));
  }

  void _impact(Canvas c, Offset p, double t, Color col, double size) {
    final r = size * Curves.easeOut.transform(t);
    c.drawCircle(p, r, Paint()
      ..color = col.withValues(alpha: (1 - t) * .8)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, 4 + 6 * t));
    c.drawCircle(p, r * .45, Paint()..color = const Color(0xFFFFF8E1).withValues(alpha: (1 - t) * .9));
  }

  void _blast(Canvas c, _Fx f, double t) {
    final p = f.to;
    if (_Sprites.img['fx_e3'] != null) {
      // onda expansiva + explosión en cinco cuadros + escombros
      _Sprites.draw(c, 'fx_ring', p, 20 + 110 * t, opacity: 1 - t);
      final fr = min(4, (t * 5).floor());
      _Sprites.draw(c, 'fx_e${fr + 1}', p - Offset(0, 6 * t), 70 + 40 * t, opacity: t > .85 ? (1 - t) / .15 : 1);
      for (var k = 0; k < 10; k++) {
        final a = k / 10 * pi * 2 + k * .37;
        final sp = 55 + (k * 23) % 40;
        final q = p + Offset(cos(a) * sp * t, sin(a) * sp * t + 60 * t * t);
        c.drawCircle(q, 2.4 * (1 - t) + .6, Paint()..color = Color.lerp(const Color(0xFFFFD54F), const Color(0xFF5D4037), t)!);
      }
      return;
    }
    // destello
    c.drawCircle(p, 60 * Curves.easeOut.transform(min(1, t * 2)), Paint()
      ..color = Colors.white.withValues(alpha: max(0, .9 - t * 1.6))
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 14));
    // bola de fuego
    _impact(c, p, min(1, t * 1.4), const Color(0xFFFF6D00), 46);
    // onda expansiva
    c.drawCircle(p, 18 + 70 * t, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4 * (1 - t)
      ..color = f.col.withValues(alpha: (1 - t) * .9));
    // escombros que vuelan y caen
    for (var k = 0; k < 14; k++) {
      final a = k / 14 * pi * 2 + k * .37;
      final sp = 55 + (k * 23) % 40;
      final q = p + Offset(cos(a) * sp * t, sin(a) * sp * t + 60 * t * t);
      c.drawCircle(q, 2.6 * (1 - t) + .6, Paint()..color = Color.lerp(const Color(0xFFFFD54F), const Color(0xFF5D4037), t)!);
    }
    // humo
    for (var k = 0; k < 5; k++) {
      final q = p + Offset((k - 2) * 9.0, -30 * t - k * 3);
      c.drawCircle(q, 10 + 14 * t, Paint()
        ..color = const Color(0xFF374151).withValues(alpha: max(0, .5 - t * .5))
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8));
    }
  }

  void _trooper(Canvas c, _Fx f, double t) {
    final e = Curves.easeInOut.transform(t);
    final p = Offset.lerp(f.from, f.to, e)! - Offset(0, sin(t * pi * 6).abs() * 3); // pasito
    final fade = t < .1 ? t * 10 : (t > .9 ? (1 - t) * 10 : 1.0);
    final ci = _cols.indexOf(f.col);
    if (ci >= 0 && _Sprites.img['soldier_$ci'] != null) {
      _Sprites.draw(c, 'fx_dust', p + const Offset(0, 12), 14, opacity: .5 * fade);
      _Sprites.draw(c, 'soldier_$ci', p, 30, opacity: fade, flip: f.to.dx < f.from.dx);
      return;
    }
    // polvo
    c.drawCircle(p + const Offset(0, 8), 6, Paint()
      ..color = const Color(0xFFD6D3D1).withValues(alpha: .25 * fade)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4));
    // soldadito: escudo del color del jugador con borde blanco
    final body = Path()
      ..moveTo(p.dx, p.dy - 9)
      ..lineTo(p.dx + 7, p.dy - 5)
      ..lineTo(p.dx + 6, p.dy + 3)
      ..lineTo(p.dx, p.dy + 8)
      ..lineTo(p.dx - 6, p.dy + 3)
      ..lineTo(p.dx - 7, p.dy - 5)
      ..close();
    c.drawPath(body, Paint()
      ..color = f.col.withValues(alpha: .6 * fade)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5));
    c.drawPath(body, Paint()..color = f.col.withValues(alpha: fade));
    c.drawPath(body, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..color = Colors.white.withValues(alpha: fade));
    c.drawCircle(p - const Offset(0, 1), 2.2, Paint()..color = Colors.white.withValues(alpha: fade));
  }

  @override
  bool shouldRepaint(_FxPainter old) => true;
}

/// Imágenes del juego (tropas, bases, explosiones...), cargadas una vez para dibujarlas en el mapa.
class _Sprites {
  static final Map<String, ui.Image> img = {};
  static bool _loading = false;
  static final names = [
    'fx_e1', 'fx_e2', 'fx_e3', 'fx_e4', 'fx_e5', 'fx_bomb', 'fx_impact', 'fx_ring', 'fx_dust',
    for (var k = 0; k < 6; k++) ...['soldier_$k', 'tank_$k', 'base_$k'],
  ];
  static Future<void> load(VoidCallback done) async {
    if (_loading) return;
    _loading = true;
    for (final n in names) {
      try {
        final data = await rootBundle.load('assets/tactica/$n.webp');
        final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
        img[n] = (await codec.getNextFrame()).image;
      } catch (_) {}
    }
    done();
  }

  /// Dibuja una imagen centrada en [c], con [h] de alto (en unidades del mapa).
  static void draw(Canvas canvas, String name, Offset c, double h, {double opacity = 1, double angle = 0, bool flip = false, double dim = 1}) {
    final im = img[name];
    if (im == null) return;
    final w = h * im.width / im.height;
    canvas.save();
    canvas.translate(c.dx, c.dy);
    if (angle != 0) canvas.rotate(angle);
    if (flip) canvas.scale(-1, 1);
    final paint = Paint()
      ..filterQuality = FilterQuality.medium
      ..color = Colors.white.withValues(alpha: opacity.clamp(0, 1));
    if (dim < 1) {
      paint.colorFilter = ColorFilter.matrix([dim, 0, 0, 0, 0, 0, dim, 0, 0, 0, 0, 0, dim, 0, 0, 0, 0, 0, 1, 0]);
    }
    canvas.drawImageRect(im, Rect.fromLTWH(0, 0, im.width.toDouble(), im.height.toDouble()), Rect.fromCenter(center: Offset.zero, width: w, height: h), paint);
    canvas.restore();
  }
}
