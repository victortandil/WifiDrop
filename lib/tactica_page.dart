import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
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
const _symbols = ['🛡️', '⚓', '⭐', '🃏'];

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

class _TacticaPageState extends State<TacticaPage> {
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
  bool _endShown = false, _cpuBusy = false;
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
    Future.delayed(const Duration(milliseconds: 900), () => _audio.play(won ? 'win' : 'lose'));
    if (won) _confetti++;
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
    if (mounted && _g == g && g.phase == 3) _act([2, k ?? 1]);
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
        title: const Text('🎯 Tu objetivo secreto', style: TextStyle(color: Color(0xFFFDE68A), fontWeight: FontWeight.w900)),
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
                      Text(_symbols[Tactica.symbol(hand[i])], style: const TextStyle(fontSize: 26)),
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
        width: 330,
        child: ListView(padding: const EdgeInsets.fromLTRB(12, 12, 16, 16), children: [
          Row(children: [
            IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.arrow_back_rounded, color: Colors.white)),
            const Text('TÁCTICA GLOBAL', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, letterSpacing: 3, fontSize: 18)),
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
                child: CustomPaint(size: mapSize, painter: _MapPainter(g, _sel, _targets(g), _tick, _cols)),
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
              Text('${g.countOf(s)}🏳 ${g.armiesOf(s)}⚔ ${g.cards[s].length}🂠', style: const TextStyle(color: Colors.white70, fontSize: 11)),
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
            child: Text('${g.armies[c]} ⚔', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 24)),
          ),
        ]);
    return Container(
      color: Colors.black.withValues(alpha: .72),
      child: SafeArea(
        child: Row(children: [
          SizedBox(width: 150, child: Center(child: side(from, att, 'ATACA', const Color(0xFFF87171)))),
          Expanded(
            child: Column(children: [
              const SizedBox(height: 6),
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
              if (mine)
                Row(children: [
                  const SizedBox(width: 6),
                  if (!rolled)
                    Expanded(child: NeonButton(label: '¡Atacar!', icon: Icons.casino_rounded, color: const Color(0xFFE53935), loud: true, height: 48, onTap: () => _dice.toss())),
                  if (rolled && !g.lastConquest && g.canAttack(_mySeat, from, to))
                    Expanded(child: NeonButton(label: 'Otra vez', icon: Icons.replay_rounded, color: const Color(0xFFE53935), loud: true, height: 48, onTap: _againBattle)),
                  const SizedBox(width: 6),
                  Expanded(child: NeonButton(label: rolled ? 'Listo' : 'Cancelar', icon: Icons.close_rounded, color: const Color(0xFF64748B), height: 48, onTap: _closeBattle)),
                  const SizedBox(width: 6),
                ]),
              const SizedBox(height: 8),
            ]),
          ),
          SizedBox(width: 150, child: Center(child: side(to, def, 'DEFIENDE', const Color(0xFF60A5FA)))),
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
  _MapPainter(this.g, this.sel, this.targets, this.tick, this.cols);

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
      canvas.drawPath(
        cell,
        Paint()
          ..shader = ui.Gradient.radial(Offset(p.x, p.y), 80, [col.withValues(alpha: hi ? .75 : .55), col.withValues(alpha: hi ? .5 : .28)]),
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
        final a = Offset(TacticaMap.paises[i].x, TacticaMap.paises[i].y), b = Offset(TacticaMap.paises[j].x, TacticaMap.paises[j].y);
        final isSea = TacticaMap.sea.contains((i, j)) || TacticaMap.sea.contains((j, i));
        if (i == 0 && j == 34) {
          // Alaska y Siberia se tocan por el borde del mapa
          _dash(canvas, a, const Offset(0, 80), seaP);
          _dash(canvas, b, const Offset(1000, 70), seaP);
          continue;
        }
        isSea ? _dash(canvas, a, b, seaP) : canvas.drawLine(a, b, land);
      }
    }
    // países
    final pulse = .5 + .5 * sin(tick * .8);
    for (var i = 0; i < TacticaMap.paises.length; i++) {
      final p = TacticaMap.paises[i];
      final c = Offset(p.x, p.y);
      final col = g == null ? _contCols[p.cont] : cols[g!.owner[i]];
      const r = 14.0;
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
      if (g != null) {
        final tp = TextPainter(
          text: TextSpan(text: '${g!.armies[i]}', style: TextStyle(fontFamily: 'Roboto', color: col.computeLuminance() > .5 ? Colors.black : Colors.white, fontSize: 14, fontWeight: FontWeight.w900)),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, c - Offset(tp.width / 2, tp.height / 2));
      }
      final np = TextPainter(
        text: TextSpan(text: p.name, style: const TextStyle(fontFamily: 'Roboto', color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800, shadows: [Shadow(blurRadius: 4), Shadow(blurRadius: 2)])),
        textDirection: TextDirection.ltr,
      )..layout();
      np.paint(canvas, Offset(p.x - np.width / 2, p.y + r + 2));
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

/// Formas del mapa (en unidades del dibujo, 1000×560), calculadas una sola vez:
/// cada continente es una masa de tierra y cada país su parte (la zona más cercana a su centro).
class _Geo {
  static List<Path>? _cells, _conts, _shapes;

  /// La silueta final de cada continente: la unión de sus países (así no se pisan entre sí).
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
  // puntos extra que dan la silueta de cada continente (penínsulas, puntas)
  static const _anchors = [
    [(55.0, 140.0), (100.0, 230.0), (205.0, 300.0), (300.0, 150.0), (200.0, 40.0), (300.0, 225.0)],
    [(300.0, 455.0), (290.0, 545.0), (395.0, 410.0), (330.0, 345.0)],
    [(560.0, 60.0), (605.0, 55.0), (500.0, 235.0), (650.0, 160.0)],
    [(465.0, 305.0), (705.0, 315.0), (560.0, 440.0), (620.0, 420.0), (545.0, 300.0)],
    [(720.0, 110.0), (905.0, 105.0), (785.0, 345.0), (710.0, 315.0), (955.0, 95.0), (930.0, 260.0), (820.0, 190.0)],
    [(880.0, 470.0), (950.0, 455.0)],
  ];
  static const _r = 60.0;

  static List<Path> get conts {
    if (_conts != null) return _conts!;
    final out = <Path>[];
    for (var c = 0; c < TacticaMap.conts.length; c++) {
      var path = Path();
      final ids = TacticaMap.inCont(c);
      final pts = [for (final i in ids) Offset(TacticaMap.paises[i].x, TacticaMap.paises[i].y), for (final (x, y) in _anchors[c]) Offset(x, y)];
      for (final p in pts) {
        path = Path.combine(PathOperation.union, path, Path()..addOval(Rect.fromCircle(center: p, radius: _r)));
      }
      // puentes de tierra entre vecinos del mismo continente
      for (final i in ids) {
        for (final j in TacticaMap.adj[i]) {
          if (j <= i || TacticaMap.paises[j].cont != c || TacticaMap.sea.contains((i, j)) || TacticaMap.sea.contains((j, i))) continue;
          final a = Offset(TacticaMap.paises[i].x, TacticaMap.paises[i].y), b = Offset(TacticaMap.paises[j].x, TacticaMap.paises[j].y);
          final d = b - a;
          final n = Offset(-d.dy, d.dx) / d.distance * (_r * .8);
          path = Path.combine(PathOperation.union, path, Path()..addPolygon([a + n, b + n, b - n, a - n], true));
        }
      }
      out.add(path);
    }
    return _conts = out;
  }

  static List<Path> get cells {
    if (_cells != null) return _cells!;
    final ps = [for (final p in TacticaMap.paises) Offset(p.x, p.y)];
    final out = <Path>[];
    for (var i = 0; i < ps.length; i++) {
      var poly = const [Offset(-50, -50), Offset(1050, -50), Offset(1050, 610), Offset(-50, 610)];
      for (var j = 0; j < ps.length; j++) {
        if (j == i) continue;
        poly = _clip(poly, ps[i], ps[j]);
        if (poly.isEmpty) break;
      }
      final cell = Path()..addPolygon(poly, true);
      out.add(Path.combine(PathOperation.intersect, cell, conts[TacticaMap.paises[i].cont]));
    }
    return _cells = out;
  }

  /// Recorta el polígono a la mitad del plano más cerca de [a] que de [b].
  static List<Offset> _clip(List<Offset> poly, Offset a, Offset b) {
    final m = (a + b) / 2, n = b - a;
    double side(Offset p) => (p.dx - m.dx) * n.dx + (p.dy - m.dy) * n.dy; // <= 0: lado de a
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
