import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'card_flights.dart';
import 'game_fx.dart';
import 'game_page.dart';
import 'games.dart';
import 'live_room.dart';
import 'main.dart';
import 'neon_button.dart';
import 'casino_chips.dart';
import 'playing_cards.dart';
import 'poker.dart';

const _cpu = 'cpu';
const _gold = Color(0xFFD4AF37);
const _seatCols = [Color(0xFF38BDF8), Color(0xFFF472B6), Color(0xFFA3E635), Color(0xFFFBBF24)];

/// Póker de 2 a 4 (Texas Hold'em o tradicional), con la compu en los lugares libres.
class PokerPage extends StatefulWidget {
  final String peerId, mid;
  final bool solo;
  const PokerPage({super.key, required this.peerId, required this.mid, this.solo = false});

  /// Pruebas: '' (elegir), 'h' (hold'em en juego), 'hs' (hold'em, se muestran las cartas), 'd' (tradicional, cambio).
  static String demo = '';

  @override
  State<PokerPage> createState() => _PokerPageState();
}

class _PokerPageState extends State<PokerPage> with CardFlights {
  final _deckKey = GlobalKey(), _handKey = GlobalKey();
  final Map<int, GlobalKey> _seatKeys = {};

  /// Las cartas nuevas (al repartir o al cambiar) vuelan del centro de la mesa a cada jugador.
  void _dealAnim() {
    final g = _g;
    if (g == null) return;
    flyNewCards(g.hole, from: _deckKey, to: (s) => s == _mySeat ? _handKey : (_seatKeys[s] ??= GlobalKey()), firstSeat: (g.dealer + 1) % g.players, stepMs: 100, onEach: () => _audio.play('tap', volume: .3));
  }

  final _audio = GameAudio.instance;
  final _rnd = Random();
  LiveRoom? _room;
  StreamSubscription? _sub;
  Timer? _timer;
  int _tick = 0;
  // fichas en vuelo: (asiento, monto, hacia el pozo?, id)
  final List<(int, int, bool, int)> _flights = [];
  List<int>? _seenChips;
  int _flightId = 0;

  int _variant = Poker.holdem;
  int _players = 4;
  int _level = 1;
  List<String> _seats = [];
  Poker? _g;
  bool _thinking = false, _endShown = false, _waitingNext = false;
  int _confetti = 0;
  Set<int> _discard = {};
  Map<String, dynamic>? _saved;
  int _lastHand = -1;
  int _clockSec = 0; // tiempo por jugada
  DateTime _turnStart = DateTime.now();
  double get _left => max(0, _clockSec - DateTime.now().difference(_turnStart).inMilliseconds / 1000);

  String get _me => appState.me.id;
  bool get _host => widget.solo || PokerPage.demo.isNotEmpty || (_room?.isHost ?? true);
  List<String> get _humans => widget.solo || _room == null ? [_me] : _room!.players;
  int get _mySeat => _seats.indexOf(_me);
  String _name(String id) => id == _cpu ? 'Compu' : (id == _me ? 'Vos' : (_room?.name(id) ?? 'Jugador'));
  String _seatName(int s) => _seats[s] == _cpu ? 'Compu ${[for (var k = 0; k <= s; k++) if (_seats[k] == _cpu) k].length}' : _name(_seats[s]);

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
    final demo = PokerPage.demo;
    if (demo.isNotEmpty) {
      _variant = demo.startsWith('d') ? Poker.draw : Poker.holdem;
      _seats = [_me, _cpu, _cpu, _cpu];
      final g = Poker(_variant, 4, 21);
      final r = Random(5);
      // avanzar hasta que me toque (o hasta el final si es la de mostrar)
      for (var k = 0; k < 200 && !g.over; k++) {
        if (g.handOver) {
          if (demo == 'hs') break;
          g.apply(0, [8]);
          continue;
        }
        if (g.turn == 0 && demo != 'hs' && (demo != 'h' || g.street >= 1) && (demo != 'd' || g.drawPhase)) break;
        g.apply(g.turn, g.turn == 0 && demo == 'hs' ? [1] : g.cpu(g.turn, r));
      }
      _g = g;
      if (demo == 'd') _discard = {3, 4};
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

  bool _cached = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_cached) {
      _cached = true;
      precacheCards(context);
      precacheChips(context);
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
      final raw = p.getString('poker_solo');
      if (raw == null) return;
      final j = jsonDecode(raw) as Map<String, dynamic>;
      final g = Poker.replay((j['v'] as num).toInt(), (j['n'] as num).toInt(), (j['seed'] as num).toInt(), j['moves'] as List);
      if (g.over) return;
      if (mounted && _g == null) setState(() => _saved = j);
    } catch (_) {}
  }

  void _resume() {
    final j = _saved!;
    setState(() {
      _variant = (j['v'] as num).toInt();
      _level = (j['lv'] as num?)?.toInt() ?? 1;
      _seats = [for (final x in j['seats'] as List) '$x'];
      _g = Poker.replay(_variant, (j['n'] as num).toInt(), (j['seed'] as num).toInt(), j['moves'] as List);
      syncHands(_g!.hole);
      _seenChips = List.of(_g!.chips);
      _saved = null;
      _endShown = false;
    });
    _audio.play('start');
  }

  Future<void> _save() async {
    final g = _g;
    if (!widget.solo || g == null || PokerPage.demo.isNotEmpty) return;
    try {
      final p = await SharedPreferences.getInstance();
      if (g.over) {
        await p.remove('poker_solo');
        return;
      }
      await p.setString('poker_solo', jsonEncode({'v': g.variant, 'n': g.players, 'seed': g.seed, 'seats': _seats, 'moves': g.history, 'lv': _level}));
    } catch (_) {}
  }

  // ---------------- partida ----------------
  void _start() {
    final humans = _humans;
    final n = max(_players, humans.length);
    final seats = List.filled(n, _cpu);
    for (var k = 0; k < humans.length && k < n; k++) {
      seats[k] = humans[k];
    }
    setState(() {
      _seats = seats;
      _g = Poker(_variant, n, _rnd.nextInt(1 << 30));
      _seenChips = List.filled(n, _g!.startChips);
      _endShown = false;
      _discard = {};
      _saved = null;
    });
    _audio.play('start');
    _lastHand = _g!.handNo;
    dealFromScratch(n);
    _dealAnim();
    Future.delayed(const Duration(milliseconds: 400), _chipFlights); // las ciegas van a la mesa
    _send();
  }

  void _loop() {
    if (!mounted) return;
    _tick++;
    final g = _g;
    if (g == null) return;
    // se terminó el tiempo: paso si se puede; si no, me retiro (en el cambio, me quedo con todas)
    if (_host && !g.over && !g.handOver && _clockSec > 0 && _seats[g.turn] != _cpu && _left <= 0) {
      final s = g.turn;
      if (_seats[s] == _me) _toast('⏱ Se te terminó el tiempo');
      _doMove(s, g.drawPhase ? [3, 0] : (g.toCall == 0 ? [1] : [0]));
      return;
    }
    if (_host && !g.over && !_thinking) {
      if (g.handOver) {
        // la mano terminó: se ve el resultado un rato y sigue la próxima
        if (!_waitingNext) {
          _waitingNext = true;
          final n = g.history.length;
          Future.delayed(Duration(milliseconds: g.showdown ? 5200 : 2600), () {
            _waitingNext = false;
            if (mounted && _g == g && g.history.length == n && g.handOver && !g.over) _doMove(0, [8]);
          });
        }
      } else if (_seats[g.turn] == _cpu && inFlight.isEmpty) {
        _thinking = true;
        final n = g.history.length;
        Future.delayed(Duration(milliseconds: 800 + _rnd.nextInt(900)), () {
          if (!mounted || _g != g || g.history.length != n || g.over || g.handOver) {
            _thinking = false;
            return;
          }
          _doMove(g.turn, g.cpu(g.turn, _rnd, level: _level));
          _thinking = false;
        });
      }
    }
    if (_room != null && _host && _tick % 8 == 0) _send();
    setState(() {});
  }

  void _doMove(int seat, List<int> m) {
    final g = _g!;
    final before = g.history.length;
    if (!g.apply(seat, m)) return;
    _turnStart = DateTime.now();
    if (g.history.length > before) _after(seat, m);
    _send();
    _save();
  }

  void _toast(String t) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(behavior: SnackBarBehavior.floating, content: Text(t)));

  /// Mira cuánto cambió cada pila: lo que bajó vuela al pozo, lo que subió viene del pozo.
  void _chipFlights() {
    final g = _g;
    if (g == null) return;
    final seen = _seenChips;
    if (seen != null && seen.length == g.players) {
      for (var s = 0; s < g.players; s++) {
        final d = seen[s] - g.chips[s];
        if (d != 0) {
          final id = _flightId++;
          final toPot = d > 0;
          // los premios salen un poco después, cuando ya se vio quién ganó
          Future.delayed(Duration(milliseconds: toPot ? 0 : 700), () {
            if (!mounted) return;
            setState(() => _flights.add((s, d.abs(), toPot, id)));
            _audio.play(toPot ? 'place' : 'coin', volume: .55);
          });
        }
      }
    }
    _seenChips = List.of(g.chips);
  }

  void _after(int seat, List<int> m) {
    final g = _g!;
    _chipFlights();
    if (g.handNo != _lastHand) {
      _lastHand = g.handNo;
      dealFromScratch(g.players);
      _discard = {};
      _audio.play('shake', volume: .5); // mezcla
    }
    switch (m[0]) {
      case 0:
        _audio.play('tap', volume: .4);
      case 1:
        _audio.play(g.history.isNotEmpty ? 'place' : 'tap', volume: .6);
      case 2:
        _audio.play('drop', volume: .8);
      case 3:
        _audio.play('splash', volume: .6);
    }
    if (g.handOver) {
      final mine = _mySeat >= 0 && g.handWinners.contains(_mySeat);
      Future.delayed(const Duration(milliseconds: 300), () => _audio.play(mine ? 'good' : 'bad', volume: .8));
      if (mine && g.showdown) _confetti++;
    }
    _dealAnim();
    if (g.over) _finish();
  }

  void _finish() {
    if (_endShown) return;
    _endShown = true;
    final g = _g!;
    final won = g.winner != null && g.winner! >= 0 && _seats[g.winner!] == _me;
    Future.delayed(const Duration(milliseconds: 600), () => _audio.play(won ? 'win' : 'lose'));
    if (won) _confetti++;
    if (_room != null && _host) {
      final w = g.winner == null || g.winner! < 0 ? 'empate' : _seats[g.winner!];
      _room!.record(w == _cpu ? 'empate' : w, {for (var s = 0; s < _seats.length; s++) if (_seats[s] != _cpu) _seats[s]: g.chips[s]});
    }
  }

  void _act(List<int> m) {
    final g = _g;
    if (g == null || g.handOver || g.turn != _mySeat) return;
    HapticFeedback.selectionClick();
    if (_host) {
      _doMove(_mySeat, m);
      return;
    }
    final before = g.history.length;
    if (!g.apply(_mySeat, m)) return;
    _turnStart = DateTime.now();
    if (g.history.length > before) _after(_mySeat, m);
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
    await room.send({'ev': 'st', 'v': g.variant, 'n': g.players, 'seed': g.seed, 'seats': _seats, 'moves': g.history, 'clockS': _clockSec, 'el': DateTime.now().difference(_turnStart).inMilliseconds});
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
    final seed = (d['seed'] as num).toInt();
    _clockSec = (d['clockS'] as num?)?.toInt() ?? 0;
    _turnStart = DateTime.now().subtract(Duration(milliseconds: (d['el'] as num?)?.toInt() ?? 0));
    final g = _g;
    if (g == null || g.seed != seed || moves.length != g.history.length) {
      final grew = g != null && g.seed == seed && moves.length == g.history.length + 1;
      _seats = [for (final x in d['seats'] as List) '$x'];
      _g = Poker.replay((d['v'] as num).toInt(), (d['n'] as num).toInt(), seed, moves);
      if (g == null || g.seed != seed) {
        _endShown = false;
        _audio.play('start');
        if (moves.isEmpty) dealFromScratch(_g!.players);
      }
      if (!grew) _dealAnim();
      if (grew) {
        final last = [for (final x in moves.last as List) (x as num).toInt()];
        _after(_g!.movers.isEmpty ? 0 : _g!.movers.last, last);
      } else {
        _seenChips = List.of(_g!.chips);
        if (_g!.over) _finish();
      }
      setState(() {});
    }
  }

  Future<void> _again() async {
    if (widget.solo || _room == null) {
      _start();
      return;
    }
    final res = await createRoom('poker', _room!.others, rematchOf: widget.mid);
    if (res != null && mounted) openGame(context, res.$2, res.$1, replace: true);
  }

  // ---------------- pantalla ----------------
  @override
  Widget build(BuildContext context) {
    final g = _g;
    return Scaffold(
      extendBodyBehindAppBar: true,
      backgroundColor: const Color(0xFF0A0606),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        foregroundColor: Colors.white,
        elevation: 0,
        title: Text(g == null ? 'PÓKER' : (g.variant == Poker.holdem ? "TEXAS HOLD'EM" : 'PÓKER'), style: const TextStyle(fontWeight: FontWeight.w900, letterSpacing: 3)),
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
        colors: const [Color(0xFF0A0606), Color(0xFF3B0A0A), Color(0xFF140808)],
        child: Stack(key: flightRootKey, children: [
          SafeArea(child: g == null ? (_host ? _setup() : _waiting()) : _playing(g)),
          ...flightLayer((c, s, v) => SizedBox(
                width: s == _mySeat ? 60 : 36,
                height: (s == _mySeat ? 60 : 36) * 1.42,
                child: PlayingCard(id: c, up: s == _mySeat && v > .55, w: s == _mySeat ? 60 : 36),
              )),
          Positioned.fill(child: Confetti(shot: _confetti)),
        ]),
      ),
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
    if (_players < humans) _players = min(4, max(2, humans));
    Widget card(int v, String title, String sub, List<int> sample) {
      final on = _variant == v;
      return Expanded(
        child: GestureDetector(
          onTap: () => setState(() => _variant = v),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            margin: const EdgeInsets.all(6),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              gradient: on ? const LinearGradient(colors: [Color(0xFF14532D), Color(0xFF052E16)]) : null,
              color: on ? null : Colors.white.withValues(alpha: .06),
              border: Border.all(color: on ? _gold : Colors.white24, width: on ? 2.5 : 1),
              boxShadow: on ? const [BoxShadow(color: Color(0x66D4AF37), blurRadius: 18)] : null,
            ),
            child: Column(children: [
              SizedBox(
                height: 62,
                child: Stack(alignment: Alignment.center, children: [
                  for (var k = 0; k < sample.length; k++)
                    Transform.translate(
                      offset: Offset((k - (sample.length - 1) / 2) * 16, 0),
                      child: Transform.rotate(angle: (k - (sample.length - 1) / 2) * .12, child: SizedBox(width: 40, height: 57, child: PlayingCard(id: sample[k], up: true, w: 40))),
                    ),
                ]),
              ),
              const SizedBox(height: 8),
              Text(title, style: TextStyle(color: on ? _gold : Colors.white, fontWeight: FontWeight.w900, fontSize: 16)),
              Text(sub, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70, fontSize: 12)),
            ]),
          ),
        ),
      );
    }

    return ListView(padding: const EdgeInsets.all(16), children: [
      Row(children: [
        card(Poker.holdem, "Texas Hold'em", '2 cartas tuyas + 5 en la mesa', const [0, 13]),
        card(Poker.draw, 'Tradicional', '5 cartas y un cambio', const [12, 25, 38, 51, 0]),
      ]),
      const SizedBox(height: 6),
      Text(
        _variant == Poker.holdem
            ? 'Cada uno recibe 2 cartas y en la mesa aparecen 5 comunitarias (3, 1 y 1). Se apuesta antes y después de cada tanda. Gana la mejor mano de 5 entre tus 2 y las de la mesa.'
            : 'Cada uno recibe 5 cartas. Hay una ronda de apuestas, después cada uno cambia hasta 4 cartas, y otra ronda de apuestas. Gana la mejor mano.',
        textAlign: TextAlign.center,
        style: const TextStyle(color: Colors.white70),
      ),
      _lbl('JUGADORES'),
      _chips([for (var n = max(2, humans); n <= 4; n++) (n, '$n en la mesa')], _players, (v) => _players = v),
      if (_players > humans) ...[
        _lbl('COMPU (${_players - humans})'),
        _chips(const [(0, '🙂 Fácil'), (1, '😐 Normal'), (2, '😈 Difícil')], _level, (v) => _level = v),
      ],
      _lbl('TIEMPO POR JUGADA'),
      _chips(const [(0, 'Sin límite'), (15, '⏱ 15 s'), (30, '⏱ 30 s'), (60, '⏱ 1 min')], _clockSec, (v) => _clockSec = v),
      const Padding(
        padding: EdgeInsets.only(top: 12, left: 4),
        child: Text('Si se te acaba el tiempo, pasás (o te retirás si hay que igualar). Todos empiezan con 1000 fichas. Ciegas de 10/20 que se duplican cada 8 manos. Gana el último que queda con fichas.',
            style: TextStyle(color: Colors.white60, fontSize: 12)),
      ),
      const SizedBox(height: 20),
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
          label: const Text('¡A LA MESA!', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900, letterSpacing: 2)),
        ),
      ),
    ]);
  }

  // ---------------- la mesa ----------------
  Widget _playing(Poker g) {
    final me = _mySeat;
    return Column(children: [
      Expanded(child: LayoutBuilder(builder: (context, box) => _table(g, box.maxWidth, box.maxHeight))),
      if (me >= 0) _myArea(g, me),
      _actions(g, me),
    ]);
  }

  /// Asientos alrededor de la mesa, vistos desde mi lugar (yo abajo).
  List<Alignment> _spots(int others) => switch (others) {
        1 => const [Alignment(0, -1)],
        2 => const [Alignment(-.9, -.78), Alignment(.9, -.78)],
        _ => const [Alignment(-1, -.5), Alignment(0, -1), Alignment(1, -.5)],
      };

  Widget _table(Poker g, double w, double h) {
    final me = max(0, _mySeat);
    final others = [for (var k = 1; k < g.players; k++) (me + k) % g.players];
    final spots = _spots(others.length);
    final tw = w - 24, th = h - 40;
    final cw = min(46.0, tw / 7.2);
    final pulse = .5 + .5 * sin(_tick * .8);
    return Stack(clipBehavior: Clip.none, children: [
      // de acá salen las cartas al repartir
      Align(alignment: const Alignment(0, -.05), child: SizedBox(key: _deckKey, width: 2, height: 2)),
      // la mesa: madera, ribete dorado y paño
      Positioned(
        left: 12,
        top: 24,
        width: tw,
        height: th,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(th / 2),
            gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF6B3A1C), Color(0xFF3B1D0B), Color(0xFF2A1407)]),
            boxShadow: const [BoxShadow(color: Color(0xAA000000), blurRadius: 30, offset: Offset(0, 14))],
          ),
          padding: const EdgeInsets.all(12),
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(th / 2),
              border: Border.all(color: _gold, width: 2),
              gradient: const RadialGradient(radius: .9, colors: [Color(0xFF15803D), Color(0xFF0B5A2B), Color(0xFF063D1C)], stops: [0, .65, 1]),
            ),
            child: Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                // pozo
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 250),
                  transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
                  child: Container(
                    key: ValueKey(g.pot),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                    decoration: BoxDecoration(color: Colors.black.withValues(alpha: .35), borderRadius: BorderRadius.circular(20), border: Border.all(color: _gold.withValues(alpha: .7))),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      if (!g.handOver && g.pot > 0) ChipPile(amount: g.pot, size: 24, maxChips: 7) else const CasinoChip(value: 100, size: 22, label: false),
                      const SizedBox(width: 6),
                      Text(g.handOver ? 'Pozo repartido' : 'Pozo ${g.pot}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 15)),
                    ]),
                  ),
                ),
                if (g.variant == Poker.holdem) ...[
                  const SizedBox(height: 10),
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    for (var k = 0; k < 5; k++)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 2.5),
                        child: SizedBox(
                          width: cw,
                          height: cw * 1.42,
                          child: k < g.board.length
                              ? TweenAnimationBuilder<double>(
                                  key: ValueKey('b${g.handNo}_$k'),
                                  tween: Tween(begin: 0, end: 1),
                                  duration: Duration(milliseconds: 380 + (k < 3 ? k * 120 : 0)),
                                  curve: Curves.easeOutBack,
                                  builder: (_, v, child) => Transform(
                                    alignment: Alignment.center,
                                    transform: Matrix4.identity()
                                      ..setEntry(3, 2, .002)
                                      ..rotateY((1 - v) * pi / 2),
                                    child: Opacity(opacity: v.clamp(0, 1), child: child),
                                  ),
                                  child: PlayingCard(id: g.board[k], up: true, w: cw),
                                )
                              : DecoratedBox(
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(cw * .12),
                                    border: Border.all(color: Colors.white.withValues(alpha: .18)),
                                  ),
                                ),
                        ),
                      ),
                  ]),
                ],
                if (g.handOver) ...[
                  const SizedBox(height: 10),
                  _resultBanner(g),
                ] else if (g.drawPhase) ...[
                  const SizedBox(height: 10),
                  const Text('Ronda de cambio', style: TextStyle(color: Color(0xFFFDE68A), fontWeight: FontWeight.w900)),
                ],
                const SizedBox(height: 4),
                Text('Mano ${g.handNo + 1} · ciegas ${g.sb}/${g.bb}', style: const TextStyle(color: Colors.white54, fontSize: 11)),
              ]),
            ),
          ),
        ),
      ),
      for (var k = 0; k < others.length; k++)
        Align(alignment: spots[k], child: _seat(g, others[k], small: true, pulse: pulse)),
      for (final (fs, amt, toPot, id) in _flights)
        TweenAnimationBuilder<double>(
          key: ValueKey('f$id'),
          tween: Tween(begin: 0, end: 1),
          duration: const Duration(milliseconds: 620),
          curve: Curves.easeInOutCubic,
          onEnd: () => setState(() => _flights.removeWhere((f) => f.$4 == id)),
          builder: (_, v, c) {
            final seatA = fs == me ? const Alignment(0, 1.08) : spots[others.indexOf(fs).clamp(0, spots.length - 1)];
            const potA = Alignment(0, -.12);
            final t = toPot ? v : 1 - v;
            final a = Alignment.lerp(seatA, potA, t)!;
            // un pequeño arco hacia arriba y giro, como cuando se tiran las fichas
            return Align(
              alignment: a + Alignment(0, -.25 * sin(v * pi)),
              child: Opacity(opacity: (v < .9 ? 1.0 : (1 - v) * 10).clamp(0, 1), child: Transform.rotate(angle: v * pi * 1.5, child: c)),
            );
          },
          child: IgnorePointer(child: ChipPile(amount: amt, size: 22, maxChips: 4)),
        ),
    ]);
  }

  Widget _resultBanner(Poker g) {
    final ws = g.handWinners;
    if (ws.isEmpty) return const SizedBox();
    final names = ws.map(_seatName).join(' y ');
    final mine = ws.contains(_mySeat);
    final how = g.showdown ? ' con ${Poker.handName(Poker.score(g.cardsOf(ws.first)))}' : '';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: .45),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _gold),
        boxShadow: const [BoxShadow(color: Color(0x88D4AF37), blurRadius: 14)],
      ),
      child: Text('${mine ? '🏆 Ganaste' : '🏆 Ganó $names'}$how · +${ws.map((s) => g.won[s]).reduce(max)}',
          textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFFFDE68A), fontWeight: FontWeight.w900, fontSize: 13)),
    );
  }

  Widget _seat(Poker g, int s, {bool small = false, double pulse = 0}) {
    final turn = !g.handOver && !g.over && g.turn == s;
    final out = g.chips[s] <= 0 && g.put[s] == 0;
    final win = g.handOver && g.handWinners.contains(s);
    final reveal = g.handOver && g.showdown && !g.folded[s];
    final cw = small ? 30.0 : 40.0;
    final col = _seatCols[s % 4];
    return Opacity(
      key: _seatKeys[s] ??= GlobalKey(),
      opacity: out ? .35 : (g.folded[s] && !g.handOver ? .55 : 1),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        // cartas (boca abajo, o boca arriba al mostrar)
        if (!out && !(g.folded[s] && !g.handOver))
          SizedBox(
            height: cw * 1.42,
            width: cw + (g.hole[s].length - 1) * cw * (reveal ? .62 : .28),
            child: Stack(children: [
              for (var k = 0; k < g.hole[s].length; k++)
                Positioned(
                  left: k * cw * (reveal ? .62 : .28),
                  child: Transform.rotate(
                    angle: reveal ? 0 : (k - (g.hole[s].length - 1) / 2) * .08,
                    child: SizedBox(
                      width: cw,
                      height: cw * 1.42,
                      child: inFlight.contains(g.hole[s][k])
                          ? null
                          : TweenAnimationBuilder<double>(
                              // al mostrar, las cartas se dan vuelta de a una
                              key: ValueKey('rv${g.handNo}_${s}_${k}_$reveal'),
                              tween: Tween(begin: reveal ? 0 : 1, end: 1),
                              duration: Duration(milliseconds: 500 + k * 160),
                              curve: Curves.easeInOutCubic,
                              builder: (_, v, __) => Transform(
                                alignment: Alignment.center,
                                transform: Matrix4.identity()
                                  ..setEntry(3, 2, .002)
                                  ..rotateY((1 - v) * pi),
                                child: PlayingCard(id: g.hole[s][k], up: reveal && v > .5, w: cw),
                              ),
                            ),
                    ),
                  ),
                ),
            ]),
          ),
        const SizedBox(height: 4),
        AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: .65),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: win ? _gold : (turn ? col : Colors.white24), width: win || turn ? 2.5 : 1),
            boxShadow: win
                ? [BoxShadow(color: _gold.withValues(alpha: .5 + .4 * pulse), blurRadius: 18)]
                : (turn ? [BoxShadow(color: col.withValues(alpha: .6), blurRadius: 14)] : null),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            CircleAvatar(radius: 11, backgroundColor: col, child: Text(_seatName(s).characters.first, style: const TextStyle(color: Colors.black, fontWeight: FontWeight.w900, fontSize: 12))),
            const SizedBox(width: 6),
            Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text(_seatName(s), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12)),
              Text(out ? 'Afuera' : '${g.chips[s]}${turn && _clockSec > 0 ? '  ⏱${_left.ceil()}' : ''}', style: TextStyle(color: turn && _clockSec > 0 && _left < 6 ? const Color(0xFFF87171) : const Color(0xFFFDE68A), fontWeight: FontWeight.w900, fontSize: 12)),
            ]),
            if (g.dealer == s) ...[
              const SizedBox(width: 6),
              Container(
                width: 18,
                height: 18,
                alignment: Alignment.center,
                decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                child: const Text('D', style: TextStyle(color: Colors.black, fontWeight: FontWeight.w900, fontSize: 11)),
              ),
            ],
          ]),
        ),
        // lo que apostó en esta ronda
        if (g.bet[s] > 0 && !g.handOver)
          Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              ChipPile(amount: g.bet[s], size: 20, maxChips: 4),
              const SizedBox(width: 3),
              Text('${g.bet[s]}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 12)),
            ]),
          ),
        if (g.folded[s] && !g.handOver && !out) const Text('Se retiró', style: TextStyle(color: Colors.white60, fontSize: 11)),
        if (g.allIn[s] && !g.folded[s] && !g.handOver) const Text('¡Con todo!', style: TextStyle(color: Color(0xFFF87171), fontWeight: FontWeight.w900, fontSize: 11)),
        if (reveal) Text(Poker.handName(Poker.score(g.cardsOf(s))), style: TextStyle(color: win ? _gold : Colors.white70, fontWeight: FontWeight.w800, fontSize: 11)),
      ]),
    );
  }

  Widget _myArea(Poker g, int me) {
    final cards = g.hole[me];
    final w = min(70.0, (MediaQuery.of(context).size.width - 60) / max(2, cards.length) - 6);
    final canDraw = g.drawPhase && g.turn == me;
    final folded = g.folded[me];
    final name = cards.isEmpty || folded ? '' : Poker.handName(Poker.score(g.cardsOf(me)));
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Column(children: [
        Row(key: _handKey, mainAxisAlignment: MainAxisAlignment.center, children: [
          for (var k = 0; k < cards.length; k++)
            GestureDetector(
              onTap: canDraw
                  ? () => setState(() {
                        if (_discard.contains(k)) {
                          _discard.remove(k);
                        } else if (_discard.length < g.maxDiscard) {
                          _discard.add(k);
                        }
                        HapticFeedback.selectionClick();
                      })
                  : null,
              child: AnimatedContainer(
                key: ValueKey('m${g.handNo}_${cards[k]}'),
                duration: const Duration(milliseconds: 180),
                margin: EdgeInsets.only(left: 3, right: 3, top: _discard.contains(k) ? 0 : 14, bottom: _discard.contains(k) ? 14 : 0),
                width: w,
                height: w * 1.42,
                child: Opacity(
                  opacity: inFlight.contains(cards[k]) ? 0 : (folded ? .4 : 1),
                  child: Stack(children: [
                    PlayingCard(id: cards[k], up: true, w: w),
                    if (_discard.contains(k))
                      Positioned.fill(
                        child: DecoratedBox(
                          decoration: BoxDecoration(color: const Color(0x66DC2626), borderRadius: BorderRadius.circular(w * .12), border: Border.all(color: const Color(0xFFDC2626), width: 2)),
                          child: const Center(child: Icon(Icons.swap_vert_rounded, color: Colors.white, size: 28)),
                        ),
                      ),
                  ]),
                ),
              ),
            ),
        ]),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          _seatChipsLine(g, me),
          if (name.isNotEmpty) ...[
            const SizedBox(width: 10),
            Text('Tenés: $name', style: const TextStyle(color: Color(0xFFFDE68A), fontWeight: FontWeight.w900, fontSize: 13)),
          ],
        ]),
      ]),
    );
  }

  Widget _seatChipsLine(Poker g, int me) => Row(mainAxisSize: MainAxisSize.min, children: [
        const CasinoChip(value: 1000, size: 22, label: false),
        const SizedBox(width: 4),
        Text('${g.chips[me]}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900)),
        if (g.dealer == me) const Text('  · D', style: TextStyle(color: Colors.white70, fontWeight: FontWeight.w900)),
        if (g.bet[me] > 0 && !g.handOver) Text('  · apostaste ${g.bet[me]}', style: const TextStyle(color: Colors.white70, fontSize: 12)),
        if (_clockSec > 0 && !g.handOver && g.turn == me) Text('  ⏱ ${_left.ceil()} s', style: TextStyle(color: _left < 6 ? const Color(0xFFF87171) : Colors.white, fontWeight: FontWeight.w900)),
      ]);

  Widget _actions(Poker g, int me) {
    Widget big(String label, IconData icon, Color color, VoidCallback? onTap) => Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: NeonButton(label: label, icon: icon, color: color, onTap: onTap, loud: color == _gold, height: 56),
          ),
        );
    if (g.over) {
      final won = g.winner != null && g.winner! >= 0 && _seats[g.winner!] == _me;
      return Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
        child: Column(children: [
          Text(won ? '🏆 ¡Te quedaste con todas las fichas!' : '🏆 Ganó ${g.winner != null && g.winner! >= 0 ? _seatName(g.winner!) : 'nadie'}',
              style: const TextStyle(color: Color(0xFFFDE68A), fontWeight: FontWeight.w900, fontSize: 18)),
          const SizedBox(height: 8),
          Row(children: [
            if (_host) big(widget.solo || _room == null ? 'Otra' : 'Revancha', Icons.replay_rounded, _gold, _again),
            big('Salir', Icons.close_rounded, const Color(0xFF374151), () => Navigator.pop(context)),
          ]),
        ]),
      );
    }
    final myTurn = me >= 0 && !g.handOver && g.turn == me;
    if (g.handOver) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 14),
        child: Row(children: [
          if (_host) big('Siguiente mano', Icons.skip_next_rounded, _gold, () => _doMove(0, [8])) else const Expanded(child: Text('Preparando la próxima mano…', textAlign: TextAlign.center, style: TextStyle(color: Colors.white70))),
        ]),
      );
    }
    if (!myTurn) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 18),
        child: Text(me >= 0 && g.folded[me] ? 'Te retiraste de esta mano' : 'Juega ${_seatName(g.turn)}…',
            textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w800, fontSize: 16)),
      );
    }
    if (g.drawPhase) {
      final n = _discard.length;
      return Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 14),
        child: Column(children: [
          const Text('Tocá las cartas que querés cambiar (hasta 4)', style: TextStyle(color: Colors.white70, fontSize: 12)),
          const SizedBox(height: 6),
          Row(children: [
            big(n == 0 ? 'Me quedo así' : 'Cambiar $n', Icons.swap_vert_rounded, _gold, () {
              final mask = _discard.fold(0, (a, k) => a | (1 << k));
              setState(() => _discard = {});
              _act([3, mask]);
            }),
          ]),
        ]),
      );
    }
    final call = g.toCall;
    final stack = g.chips[me] + g.bet[me];
    final canRaise = stack > g.curBet;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 14),
      child: Row(children: [
        big('Me retiro', Icons.close_rounded, const Color(0xFF7F1D1D), call == 0 ? null : () => _act([0])),
        big(call == 0 ? 'Paso' : (call >= g.chips[me] ? 'Igualo (todo)' : 'Igualo $call'), call == 0 ? Icons.check_rounded : Icons.call_made_rounded, const Color(0xFF1D4ED8), () => _act([1])),
        big(g.curBet == 0 ? 'Apuesto' : 'Subo', Icons.trending_up_rounded, _gold, canRaise ? () => _raiseSheet(g, me) : null),
      ]),
    );
  }

  Future<void> _raiseSheet(Poker g, int me) async {
    final stack = g.chips[me] + g.bet[me];
    final minTo = min(stack, g.curBet + g.minRaise);
    var to = minTo.toDouble();
    final pot = g.pot;
    final picked = await showModalBottomSheet<int>(
      context: context,
      backgroundColor: const Color(0xFF1C1210),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) {
          Widget quick(String label, int v) => Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(foregroundColor: Colors.white, side: const BorderSide(color: _gold), minimumSize: const Size(0, 44)),
                    onPressed: () => set(() => to = v.clamp(minTo, stack).toDouble()),
                    child: Text(label, style: const TextStyle(fontWeight: FontWeight.w800)),
                  ),
                ),
              );
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(to >= stack ? '¡Con todo! ($stack)' : 'Subir a ${to.round()}', style: const TextStyle(color: Color(0xFFFDE68A), fontSize: 24, fontWeight: FontWeight.w900)),
              if (minTo < stack)
                Slider(
                  value: to,
                  min: minTo.toDouble(),
                  max: stack.toDouble(),
                  divisions: max(1, (stack - minTo) ~/ max(1, g.bb ~/ 2)),
                  activeColor: _gold,
                  onChanged: (v) => set(() => to = v),
                ),
              Row(children: [
                quick('Mínimo', minTo),
                quick('½ pozo', g.curBet + pot ~/ 2),
                quick('Pozo', g.curBet + pot),
                quick('Todo', stack),
              ]),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                height: 56,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: _gold, foregroundColor: Colors.black),
                  onPressed: () => Navigator.pop(ctx, to.round() >= stack ? stack : to.round()),
                  icon: const Icon(Icons.trending_up_rounded),
                  label: const Text('Confirmar', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 18)),
                ),
              ),
            ]),
          );
        },
      ),
    );
    if (picked != null) _act([2, picked]);
  }
}

/// Pilita de fichas de casino.
