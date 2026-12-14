import 'dart:async';
import 'personas.dart';
import 'player_memory.dart';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'escoba.dart';
import 'card_flights.dart';
import 'game_fx.dart';
import 'game_page.dart';
import 'games.dart';
import 'live_room.dart';
import 'main.dart';
import 'neon_button.dart';
import 'palitos.dart';
import 'playing_cards.dart';
import 'spanish_cards.dart';
import 'swipe_card.dart';

const _cpu = 'cpu';
const _gold = Color(0xFFD4AF37);
const _seatCols = [Color(0xFF38BDF8), Color(0xFFF472B6), Color(0xFFA3E635), Color(0xFFFBBF24)];

/// Escoba de 15, de 2 a 4, con la compu en los lugares libres.
class EscobaPage extends StatefulWidget {
  final String peerId, mid;
  final bool solo;
  const EscobaPage({super.key, required this.peerId, required this.mid, this.solo = false});

  /// Pruebas: '' (elegir), '2', '4', 'r' (fin de mano).
  static String demo = '';

  @override
  State<EscobaPage> createState() => _EscobaPageState();
}

class _EscobaPageState extends State<EscobaPage> with CardFlights {
  final _deckKey = GlobalKey(), _handKey = GlobalKey();
  final Map<int, GlobalKey> _seatKeys = {};

  /// Cada vez que se reparten tres, vuelan del mazo a cada uno.
  void _dealAnim({int startMs = 0}) {
    final g = _g;
    if (g == null) return;
    flyNewCards(g.hands, from: _deckKey, startMs: startMs, to: (s) => s == _mySeat ? _handKey : (_seatKeys[s] ??= GlobalKey()), firstSeat: (g.dealer + 1) % g.players, onEach: () => _audio.play('tap', volume: .3));
  }

  final _audio = GameAudio.instance;
  final _rnd = Random();
  LiveRoom? _room;
  StreamSubscription? _sub;
  Timer? _timer;
  int _tick = 0;

  int _players = 2, _level = 1, _target = 15;
  List<String> _seats = [];
  Escoba? _g;
  int? _sel; // carta de mi mano elegida
  Set<int> _pick = {}; // índices de la mesa elegidos
  bool _thinking = false, _endShown = false, _waitingNext = false, _cached = false;
  int _confetti = 0;
  int _escobaFlash = -100; // momento del último «¡Escoba!»
  // la última jugada que levantó cartas, para mostrarla: (quién, carta, levantadas, escoba, cuándo)
  (int, int, List<int>, bool, int)? _show;
  static const _showTicks = 10; // 2,5 s
  bool get _showing => _show != null && (_tick - _show!.$5 < _showTicks || EscobaPage.demo == 'k');
  Map<String, dynamic>? _saved;
  int _clockSec = 0; // tiempo por jugada
  DateTime _turnStart = DateTime.now();
  double get _left => max(0, _clockSec - DateTime.now().difference(_turnStart).inMilliseconds / 1000);

  String get _me => appState.me.id;
  bool get _host => widget.solo || EscobaPage.demo.isNotEmpty || (_room?.isHost ?? true);
  List<String> get _humans => widget.solo || _room == null ? [_me] : _room!.players;
  int get _mySeat => _seats.indexOf(_me);
  final _mem = PlayerMemory('escoba_perfil', 2);
  void _bindMem({bool resumed = false}) {
    final g = _g;
    final me = _mySeat;
    if (g == null || me < 0 || EscobaPage.demo.isNotEmpty) return;
    _mem.bind(g, g.profileOf(me), (b) => g.prior[me] = b, resumed: resumed);
  }

  /// El personaje de la compu en ese asiento (cada uno con su forma de jugar).
  Persona _persona(int s) => Persona.forSeat(_g?.seed ?? 0, s, [for (final x in _seats) x == _cpu]);

  String _name(int s) {
    final id = _seats[s];
    if (id == _cpu) return _g == null ? 'Compu' : '${_persona(s).emoji} ${_persona(s).name}';
    return id == _me ? 'Vos' : (_room?.name(id) ?? 'Jugador');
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
    final demo = EscobaPage.demo;
    if (demo.isNotEmpty) {
      _players = demo == '4' ? 4 : 2;
      _seats = [_me, for (var k = 1; k < _players; k++) _cpu];
      final g = Escoba(_players, 33);
      final r = Random(2);
      for (var k = 0; k < (demo == 'r' ? 400 : 5) && !g.over; k++) {
        if (g.roundOver) break;
        g.apply(g.turn, g.cpu(g.turn, r));
      }
      while (demo != 'r' && g.turn != 0 && !g.roundOver) {
        g.apply(g.turn, g.cpu(g.turn, r));
      }
      _g = g;
      if (demo != 'r' && g.hands[0].isNotEmpty) {
        for (final c in g.hands[0]) {
          final caps = g.captures(c);
          if (caps.isNotEmpty) {
            _sel = c;
            _pick = {for (var k = 0; k < g.table.length; k++) if (caps.first & (1 << k) != 0) k};
            break;
          }
        }
        _sel ??= g.hands[0].first;
      }
      // demo 'k': la jugada que levanta, congelada a mitad (para ver el abanico)
      if (demo == 'k') _show = (1, 2 * 12 + 4, [0, 15, 26], false, 0);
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
      precacheSpanish(context);
      precachePalitos(context);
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
      final raw = p.getString('escoba_solo');
      if (raw == null) return;
      final j = jsonDecode(raw) as Map<String, dynamic>;
      final g = Escoba.replay((j['n'] as num).toInt(), (j['seed'] as num).toInt(), (j['t'] as num).toInt(), j['moves'] as List);
      if (g.over) return;
      if (mounted && _g == null) setState(() => _saved = j);
    } catch (_) {}
  }

  void _resume() {
    final j = _saved!;
    setState(() {
      _target = (j['t'] as num).toInt();
      _level = (j['lv'] as num?)?.toInt() ?? 1;
      _seats = [for (final x in j['seats'] as List) '$x'];
      _g = Escoba.replay((j['n'] as num).toInt(), (j['seed'] as num).toInt(), _target, j['moves'] as List);
      syncHands(_g!.hands);
      _bindMem(resumed: true);
      _saved = null;
      _endShown = false;
    });
    _audio.play('start');
  }

  Future<void> _save() async {
    final g = _g;
    if (!widget.solo || g == null || EscobaPage.demo.isNotEmpty) return;
    try {
      final p = await SharedPreferences.getInstance();
      if (g.over) {
        await p.remove('escoba_solo');
        return;
      }
      await p.setString('escoba_solo', jsonEncode({'n': g.players, 'seed': g.seed, 't': g.target, 'seats': _seats, 'moves': g.history, 'lv': _level}));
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
      _g = Escoba(n, _rnd.nextInt(1 << 30), target: _target);
      _bindMem();
      _sel = null;
      _pick = {};
      _endShown = false;
      _saved = null;
    });
    _audio.play('start');
    dealFromScratch(n);
    _dealAnim();
    _send();
  }

  void _loop() {
    if (!mounted) return;
    _tick++;
    final g = _g;
    if (g == null) return;
    // se terminó el tiempo: la compu juega por esa persona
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
    if (_host && !g.over && !_thinking) {
      if (g.roundOver) {
        if (!_waitingNext) {
          _waitingNext = true;
          final n = g.history.length;
          Future.delayed(const Duration(seconds: 8), () {
            _waitingNext = false;
            if (mounted && _g == g && g.history.length == n && g.roundOver && !g.over) _doMove(0, [-1]);
          });
        }
      } else if (_seats[g.turn] == _cpu && !_showing && inFlight.isEmpty) {
        _thinking = true;
        final n = g.history.length;
        Future.delayed(Duration(milliseconds: 900 + _rnd.nextInt(800)), () {
          if (!mounted || _g != g || g.history.length != n || g.over || g.roundOver) {
            _thinking = false;
            return;
          }
          _doMove(g.turn, g.cpu(g.turn, _rnd, level: _level, persona: _persona(g.turn)));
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
    if (_mySeat >= 0) _mem.save(g, g.profileOf(_mySeat));
    _after(m);
    _send();
    _save();
  }

  void _after(List<int> m) {
    final g = _g!;
    _sel = null;
    _pick = {};
    if (m[0] == -1) {
      _audio.play('shake', volume: .6);
    } else if (m.length > 1 && m[1] != 0) {
      // primero se ve la carta que tiró y lo que levanta; después se lo lleva
      _show = (g.movers.last, g.lastCard, List.of(g.lastTaken), g.lastEscoba, _tick);
      _audio.play('place', volume: .6);
      Future.delayed(const Duration(milliseconds: 1500), () => _audio.play('capture', volume: .8));
      if (g.lastEscoba) {
        _escobaFlash = _tick + 5;
        Future.delayed(const Duration(milliseconds: 1250), () {
          _audio.play('crown');
          HapticFeedback.heavyImpact();
        });
      }
    } else {
      _audio.play('place', volume: .6);
    }
    if (g.roundOver && m[0] != -1) Future.delayed(const Duration(milliseconds: 300), () => _audio.play('good', volume: .7));
    // las cartas nuevas salen cuando termina de verse la jugada
    _dealAnim(startMs: _showing ? 2400 : 0);
    if (g.over) _finish();
  }

  void _finish() {
    if (_endShown) return;
    _endShown = true;
    final g = _g!;
    final won = g.winner != null && _seats[g.winner!] == _me;
    Future.delayed(const Duration(milliseconds: 600), () => _audio.play(won ? 'win' : 'lose'));
    if (won) _confetti++;
    if (_room != null && _host) {
      final w = g.winner == null ? 'empate' : _seats[g.winner!];
      _room!.record(w == _cpu ? 'empate' : w, {for (var s = 0; s < _seats.length; s++) if (_seats[s] != _cpu) _seats[s]: g.scores[s]});
    }
  }

  void _act(List<int> m) {
    final g = _g;
    if (g == null || g.roundOver || g.turn != _mySeat) return;
    HapticFeedback.selectionClick();
    if (_host) {
      _doMove(_mySeat, m);
      return;
    }
    if (!g.apply(_mySeat, m)) return;
    _turnStart = DateTime.now();
    _after(m);
    final n = g.history.length - 1;
    for (final ms in const [0, 600, 1800]) {
      Future.delayed(Duration(milliseconds: ms), () {
        if (_g == g) _room?.sendHost({'ev': 'mv', 'n': n, 'm': m});
      });
    }
    setState(() {});
  }

  // elegir carta de la mano: si hay una sola forma de levantar, ya la marco
  void _tapHand(int card) {
    final g = _g!;
    if (g.turn != _mySeat || g.roundOver) return;
    HapticFeedback.selectionClick();
    setState(() {
      if (_sel == card) {
        _sel = null;
        _pick = {};
        return;
      }
      _sel = card;
      final caps = g.captures(card);
      _pick = caps.length == 1 ? {for (var k = 0; k < g.table.length; k++) if (caps.first & (1 << k) != 0) k} : {};
    });
  }

  /// Deslizar una carta a la mesa: si levanta de una sola forma (o ya elegí qué levantar), levanta;
  /// si no levanta nada, la deja; si hay varias opciones, la marca para que elija.
  void _swipePlay(int card) {
    final g = _g!;
    if (g.turn != _mySeat || g.roundOver) return;
    final caps = g.captures(card);
    if (_sel == card && _pick.isNotEmpty) {
      final mask = _pick.fold<int>(0, (a, k) => a | (1 << k));
      if (caps.contains(mask)) {
        _act([card, mask]);
        return;
      }
    }
    if (caps.isEmpty) {
      _act([card, 0]);
    } else if (caps.length == 1) {
      _act([card, caps.first]);
    } else {
      setState(() {
        _sel = card;
        _pick = {};
      });
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(behavior: SnackBarBehavior.floating, content: Text('Con esa carta podés levantar de varias formas: tocá en la mesa cuáles y después Llevar')));
    }
  }

  void _tapTable(int k) {
    if (_sel == null) return;
    HapticFeedback.selectionClick();
    setState(() => _pick.contains(k) ? _pick.remove(k) : _pick.add(k));
  }

  // ---------------- red ----------------
  Future<void> _send() async {
    final room = _room, g = _g;
    if (room == null || !room.isHost || g == null) return;
    await room.send({'ev': 'st', 'n': g.players, 'seed': g.seed, 't': g.target, 'seats': _seats, 'moves': g.history, 'clockS': _clockSec, 'el': DateTime.now().difference(_turnStart).inMilliseconds});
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
      _g = Escoba.replay((d['n'] as num).toInt(), seed, (d['t'] as num).toInt(), moves);
      if (g == null || g.seed != seed) {
        _endShown = false;
        _audio.play('start');
        if (moves.isEmpty) dealFromScratch(_g!.players);
      }
      if (!grew) _dealAnim();
      if (grew) {
        _after([for (final x in moves.last as List) (x as num).toInt()]);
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
    final res = await createRoom('escoba', _room!.others, rematchOf: widget.mid);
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
        title: const Text('ESCOBA DE 15', style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: 3)),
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
      body: Stack(key: flightRootKey, children: [
        const Positioned.fill(child: FeltMat()),
        SafeArea(child: g == null ? (_host ? _setup() : _waiting()) : _playing(g)),
        ...flightLayer((c, s, v) => s == _mySeat && v > .55 ? SpanishCard(id: c, up: true, w: 70) : SpanishCard(id: 0, up: false, w: s == _mySeat ? 70 : 36)),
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
    if (_players < humans) _players = min(4, max(2, humans));
    return ListView(padding: const EdgeInsets.fromLTRB(24, 30, 24, 24), children: [
      SizedBox(
        height: 110,
        child: Stack(alignment: Alignment.center, children: [
          for (var k = 0; k < 4; k++)
            Transform.translate(
              offset: Offset((k - 1.5) * 34, 0),
              child: Transform.rotate(angle: (k - 1.5) * .14, child: SpanishCard(id: const [30, 6, 18, 42][k], up: true, w: 62)),
            ),
        ]),
      ),
      const SizedBox(height: 12),
      const Text(
        'Tirá una carta y llevate las de la mesa que con ella sumen 15. Si dejás la mesa vacía, es ¡escoba! Al final de cada mano suman 1 punto: cada escoba, más cartas, más oros, el siete de oros y más sietes.',
        textAlign: TextAlign.center,
        style: TextStyle(color: Colors.white),
      ),
      const SizedBox(height: 4),
      const Text('Sota = 8, caballo = 9, rey = 10.', textAlign: TextAlign.center, style: TextStyle(color: Color(0xFFFDE68A), fontWeight: FontWeight.w800)),
      _lbl('JUGADORES'),
      _chips([for (var n = max(2, humans); n <= 4; n++) (n, '$n jugadores')], _players, (v) => _players = v),
      if (_players > humans) ...[
        _lbl('COMPU (${_players - humans})'),
        _chips(const [(0, '🙂 Fácil'), (1, '😐 Normal'), (2, '😈 Difícil')], _level, (v) => _level = v),
      ],
      _lbl('TIEMPO POR JUGADA'),
      _chips(const [(0, 'Sin límite'), (15, '⏱ 15 s'), (30, '⏱ 30 s'), (60, '⏱ 1 min')], _clockSec, (v) => _clockSec = v),
      _lbl('SE JUEGA A'),
      _chips(const [(15, '15 puntos'), (21, '21 puntos'), (30, '30 puntos')], _target, (v) => _target = v),
      const SizedBox(height: 22),
      if (_saved != null) ...[
        NeonButton(label: 'Seguir la partida guardada', icon: Icons.restore_rounded, color: const Color(0xFF38BDF8), onTap: _resume, height: 56),
        const SizedBox(height: 10),
      ],
      NeonButton(label: '¡A JUGAR!', icon: Icons.play_arrow_rounded, color: _gold, onTap: _start, height: 62, loud: true),
    ]);
  }

  Widget _playing(Escoba g) {
    final me = max(0, _mySeat);
    final others = [for (var k = 1; k < g.players; k++) (me + k) % g.players];
    final myTurn = !g.roundOver && !g.over && g.turn == _mySeat;
    final sw = MediaQuery.of(context).size.width;
    final tw = min(64.0, (sw - 40) / max(4, g.table.length.clamp(4, 6)) - 8);
    final selSum = _sel == null ? 0 : Escoba.value(_sel!) + _pick.fold<int>(0, (a, k) => a + (k < g.table.length ? Escoba.value(g.table[k]) : 0));
    final valid = _sel != null && _pick.isNotEmpty && g.captures(_sel!).contains(_pick.fold<int>(0, (a, k) => a | (1 << k)));
    final flash = _tick >= _escobaFlash && (_tick - _escobaFlash) < 10;
    return Column(children: [
      // rivales
      Padding(
        padding: const EdgeInsets.fromLTRB(10, 6, 10, 0),
        child: Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 8, children: [for (final s in others) _rival(g, s)]),
      ),
      const SizedBox(height: 6),
      Text(key: _deckKey, 'Mazo: ${g.deckLeft} · Mano ${g.round + 1} · a ${g.target}', style: const TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w700)),
      if (_mySeat >= 0)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            const Text('Vos  ', style: TextStyle(color: Color(0xFFFDE68A), fontWeight: FontWeight.w900, fontSize: 12)),
            Palitos(points: g.scores[_mySeat], target: g.target, size: 20),
          ]),
        ),
      // mesa
      Expanded(
        child: SizedBox(
          width: double.infinity,
          child: Stack(alignment: Alignment.center, children: [
          if (g.roundOver && !_showing)
            _roundSummary(g)
          else
            Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 10, children: [
              for (var k = 0; k < g.table.length; k++)
                GestureDetector(
                  key: ValueKey('tb${g.table[k]}'),
                  onTap: myTurn ? () => _tapTable(k) : null,
                  child: AnimatedSlide(
                    offset: _pick.contains(k) ? const Offset(0, -.08) : Offset.zero,
                    duration: const Duration(milliseconds: 150),
                    child: TweenAnimationBuilder<double>(
                      key: ValueKey('t${g.table[k]}'),
                      tween: Tween(begin: 0, end: 1),
                      duration: Duration(milliseconds: g.table[k] == g.lastCard ? 750 : 320),
                      curve: g.table[k] == g.lastCard ? Curves.easeOutCubic : Curves.easeOutBack,
                      builder: (_, v, c) {
                        if (g.table[k] != g.lastCard || g.movers.isEmpty) return Transform.scale(scale: .6 + .4 * v, child: Opacity(opacity: v.clamp(0, 1), child: c));
                        // la carta recién tirada viaja desde quien la tiró
                        final fromMe = g.movers.last == _mySeat;
                        return Transform.translate(
                          offset: Offset(0, (fromMe ? 260 : -240) * (1 - v) - sin(v * pi) * 20),
                          child: Transform.rotate(angle: (1 - v) * 1.3, child: Transform.scale(scale: 1 + .3 * (1 - v), child: c)),
                        );
                      },
                      child: SpanishCard(id: g.table[k], up: true, w: tw, selected: _pick.contains(k)),
                    ),
                  ),
                ),
              if (g.table.isEmpty) const Text('La mesa está vacía', style: TextStyle(color: Colors.white54, fontWeight: FontWeight.w700)),
            ]),
          if (_showing) Positioned.fill(child: IgnorePointer(child: _captureShow(g, tw))),
          if (flash)
            TweenAnimationBuilder<double>(
              key: ValueKey(_escobaFlash),
              tween: Tween(begin: 0, end: 1),
              duration: const Duration(milliseconds: 900),
              curve: Curves.elasticOut,
              builder: (_, v, __) => Transform.scale(
                scale: .4 + .6 * v,
                child: Text('¡ESCOBA!',
                    style: TextStyle(color: const Color(0xFFFDE68A), fontSize: 54, fontWeight: FontWeight.w900, letterSpacing: 3, shadows: [Shadow(color: _gold.withValues(alpha: .9), blurRadius: 24)])),
              ),
            ),
        ]),
        ),
      ),
      // estado
      if (!g.roundOver && !g.over)
        Container(
          margin: const EdgeInsets.symmetric(horizontal: 16),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          decoration: BoxDecoration(color: Colors.black.withValues(alpha: .35), borderRadius: BorderRadius.circular(14), border: Border.all(color: myTurn ? _gold : Colors.white24)),
          child: Text(
            '${myTurn ? (_sel == null ? '👉 Elegí una carta de tu mano' : 'Suma: $selSum de 15${valid ? ' ✓' : ''}') : 'Juega ${_name(g.turn)}…'}${_clockSec > 0 ? '  ⏱ ${_left.ceil()}' : ''}',
            style: TextStyle(color: myTurn ? const Color(0xFFFDE68A) : Colors.white, fontWeight: FontWeight.w900, fontSize: 15),
          ),
        ),
      const SizedBox(height: 6),
      // mi mano
      if (_mySeat >= 0)
        SizedBox(
          key: _handKey,
          height: 150,
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            // en abanico, como se tienen en la mano
            for (final (k, c, n) in _fan(g.hands[_mySeat].where((c) => !inFlight.contains(c)).toList()))
              Transform.translate(
            key: ValueKey('fan$c'),
              offset: Offset(-(k - (n - 1) / 2) * 14, ((k - (n - 1) / 2).abs()) * 7),
              child: Transform.rotate(
                angle: (k - (n - 1) / 2) * .1,
                origin: const Offset(0, 170),
                child: SwipeCard(
                key: ValueKey('sw$c'),
                enabled: myTurn,
                onPlay: () => _swipePlay(c),
                onTap: myTurn ? () => _tapHand(c) : null,
                child: AnimatedPadding(
                  duration: const Duration(milliseconds: 150),
                  padding: EdgeInsets.only(left: 5, right: 5, bottom: _sel == c ? 18 : 0, top: _sel == c ? 0 : 18),
                  child: SpanishCard(id: c, up: true, w: 84, selected: _sel == c, dim: !myTurn),
                ),
              ),
              ),
              ),
          ]),
        ),
      _bottomBar(g, myTurn, valid),
    ]);
  }

  /// (índice, carta, cuántas) para dibujar la mano en abanico.
  List<(int, int, int)> _fan(List<int> cards) => [for (var k = 0; k < cards.length; k++) (k, cards[k], cards.length)];

  /// La jugada que levantó: la carta tirada llega, se marcan las que se lleva y vuelan al jugador.
  Widget _captureShow(Escoba g, double tw) {
    final (who, card, taken, escoba, _) = _show!;
    final fromMe = who == _mySeat;
    final w = tw * 1.15;
    return TweenAnimationBuilder<double>(
      key: ValueKey('show${_show!.$5}_$card'),
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 2400),
      builder: (_, v0, __) {
        final v = EscobaPage.demo == 'k' ? .5 : v0;
        final arrive = Curves.easeOutCubic.transform((v / .3).clamp(0, 1));
        final leave = Curves.easeInCubic.transform(((v - .72) / .28).clamp(0, 1));
        final dir = fromMe ? 1.0 : -1.0;
        final glow = .5 + .5 * sin(v * pi * 6);
        return Container(
          color: Colors.black.withValues(alpha: .45 * (1 - leave)),
          alignment: Alignment.center,
          child: Transform.translate(
            offset: Offset(0, dir * 320 * leave),
            child: Opacity(
              opacity: (1 - leave * .9).clamp(0, 1),
              // en pantallas chicas se achica todo junto para que entre
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text('${_name(who)} levanta', style: TextStyle(color: _seatCols[who % 4], fontWeight: FontWeight.w900, fontSize: 18, shadows: const [Shadow(blurRadius: 6)])),
                const SizedBox(height: 8),
                // en abanico: la carta tirada adelante y las que levanta abiertas como en la mano
                Builder(builder: (_) {
                  final all = [card, ...taken];
                  final n = all.length;
                  final h = w * 1.55;
                  final step = n <= 1 ? 0.0 : min(.24, 1.2 / (n - 1));
                  final gap = n <= 1 ? 0.0 : min(w * .5, w * 2.6 / (n - 1));
                  return SizedBox(
                      width: w + gap * (n - 1) + w * .9,
                      height: h * 1.3,
                      child: Stack(clipBehavior: Clip.none, alignment: Alignment.bottomCenter, children: [
                        for (var k = n - 1; k >= 0; k--)
                          Builder(builder: (_) {
                            final mid = k - (n - 1) / 2;
                            final played = k == 0;
                            // la tirada llega volando; las levantadas se abren cuando llega
                            final dx = mid * gap * arrive;
                            final dy = played ? dir * 260 * (1 - arrive) : 0.0;
                            final ang = mid * step * arrive + (played ? (1 - arrive) * 1.2 : 0);
                            return Transform.translate(
                              offset: Offset(dx, dy - h * .08),
                              child: Transform.rotate(
                                angle: ang,
                                origin: Offset(0, h * .9),
                                child: Container(
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(8),
                                    boxShadow: [
                                      BoxShadow(
                                          color: (played ? Colors.white : const Color(0xFFFDE68A)).withValues(alpha: arrive * (.35 + .4 * glow)),
                                          blurRadius: 14,
                                          spreadRadius: 1),
                                    ],
                                  ),
                                  child: SpanishCard(id: all[k], up: true, w: w, selected: played),
                                ),
                              ),
                            );
                          }),
                      ]),
                  );
                }),
                const SizedBox(height: 8),
                Opacity(
                  opacity: arrive,
                  child: Text('= 15${escoba ? '  ·  ¡limpió la mesa!' : ''}', style: const TextStyle(color: Color(0xFFFDE68A), fontWeight: FontWeight.w900, fontSize: 20)),
                ),
              ]),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _rival(Escoba g, int s) {
    final turn = !g.roundOver && g.turn == s;
    final col = _seatCols[s % 4];
    final vis = g.hands[s].where((c) => !inFlight.contains(c)).length;
    return Container(
      key: _seatKeys[s] ??= GlobalKey(),
      padding: const EdgeInsets.fromLTRB(8, 6, 10, 6),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: .45),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: turn ? col : Colors.white24, width: turn ? 2.5 : 1),
        boxShadow: turn ? [BoxShadow(color: col.withValues(alpha: .6), blurRadius: 14)] : null,
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        SizedBox(
          width: 22 + max(0, vis - 1) * 10,
          height: 34,
          child: Stack(children: [
            for (var k = 0; k < vis; k++) Positioned(left: k * 10, child: SpanishCard(id: 0, up: false, w: 22)),
          ]),
        ),
        const SizedBox(width: 8),
        Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Text(_name(s), style: TextStyle(color: col, fontWeight: FontWeight.w900, fontSize: 13)),
          Text('${g.scores[s]} pts${g.escobas[s] > 0 ? ' · 🧹${g.escobas[s]}' : ''}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12)),
          const SizedBox(height: 2),
          Palitos(points: g.scores[s], target: g.target, size: 15),
        ]),
      ]),
    );
  }

  Widget _roundSummary(Escoba g) => Container(
        margin: const EdgeInsets.all(18),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: Colors.black.withValues(alpha: .55), borderRadius: BorderRadius.circular(18), border: Border.all(color: _gold)),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(g.over ? '🏆 ${_seats[g.winner!] == _me ? '¡Ganaste la partida!' : 'Ganó ${_name(g.winner!)}'}' : 'Fin de la mano ${g.round + 1}',
              style: const TextStyle(color: Color(0xFFFDE68A), fontWeight: FontWeight.w900, fontSize: 18)),
          const SizedBox(height: 8),
          for (var s = 0; s < g.players; s++)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(children: [
                SizedBox(width: 80, child: Text(_name(s), style: TextStyle(color: _seatCols[s % 4], fontWeight: FontWeight.w900))),
                Expanded(
                  child: Text(g.breakdown[s].isEmpty ? '—' : g.breakdown[s].join(', '), style: const TextStyle(color: Colors.white, fontSize: 12)),
                ),
                Text('+${g.roundPts[s]}  ', style: const TextStyle(color: Color(0xFF86EFAC), fontWeight: FontWeight.w900)),
                Text('${g.scores[s]}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 16)),
              ]),
            ),
          const SizedBox(height: 4),
          Text('Cartas: ${[for (var s = 0; s < g.players; s++) g.taken[s].length].join(' · ')}', style: const TextStyle(color: Colors.white54, fontSize: 11)),
        ]),
      );

  Widget _bottomBar(Escoba g, bool myTurn, bool valid) {
    Widget big(String label, IconData icon, Color color, VoidCallback? onTap) => Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: NeonButton(label: label, icon: icon, color: color, onTap: onTap, loud: color == _gold, height: 56),
          ),
        );
    final me = _mySeat;
    if (g.over || g.roundOver) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 14),
        child: Row(children: [
          if (g.over) ...[
            if (_host) big(widget.solo || _room == null ? 'Otra' : 'Revancha', Icons.replay_rounded, _gold, _again),
            big('Salir', Icons.close_rounded, const Color(0xFF374151), () => Navigator.pop(context)),
          ] else if (_host)
            big('Siguiente mano', Icons.skip_next_rounded, _gold, () => _doMove(0, [-1]))
          else
            const Expanded(child: Text('Preparando la próxima mano…', textAlign: TextAlign.center, style: TextStyle(color: Colors.white70))),
        ]),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 14),
      child: Row(children: [
        big('Tirar', Icons.south_rounded, const Color(0xFF1D4ED8), myTurn && _sel != null ? () => _act([_sel!, 0]) : null),
        big('Llevar', Icons.cleaning_services_rounded, _gold, myTurn && valid ? () => _act([_sel!, _pick.fold<int>(0, (a, k) => a | (1 << k))]) : null),
        if (me >= 0)
          Padding(
            padding: const EdgeInsets.only(left: 6),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text('${g.scores[me]}', style: const TextStyle(color: Color(0xFFFDE68A), fontSize: 22, fontWeight: FontWeight.w900)),
              Text(g.escobas[me] > 0 ? '🧹${g.escobas[me]}' : 'pts', style: const TextStyle(color: Colors.white70, fontSize: 11)),
            ]),
          ),
      ]),
    );
  }
}
