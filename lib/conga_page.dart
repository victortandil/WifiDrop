import 'dart:async';
import 'personas.dart';
import 'player_memory.dart';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'conga.dart';
import 'game_fx.dart';
import 'game_page.dart';
import 'games.dart';
import 'live_room.dart';
import 'main.dart';
import 'neon_button.dart';
import 'playing_cards.dart';
import 'spanish_cards.dart';

const _cpu = 'cpu';
const _gold = Color(0xFFD4AF37);
const _seatCols = [Color(0xFF38BDF8), Color(0xFFF472B6), Color(0xFFA3E635), Color(0xFFFBBF24)];
const _meldCols = [Color(0xFF22D3EE), Color(0xFFA78BFA), Color(0xFF4ADE80), Color(0xFFFB923C)];

/// La Conga (chinchón), de 2 a 4, con la compu en los lugares libres.
class CongaPage extends StatefulWidget {
  final String peerId, mid;
  final bool solo;
  const CongaPage({super.key, required this.peerId, required this.mid, this.solo = false});

  /// Pruebas: '' (elegir), '2', '4', 'r' (fin de mano).
  static String demo = '';

  @override
  State<CongaPage> createState() => _CongaPageState();
}

class _CongaPageState extends State<CongaPage> {
  final _audio = GameAudio.instance;
  final _rnd = Random();
  LiveRoom? _room;
  StreamSubscription? _sub;
  Timer? _timer;
  int _tick = 0;

  int _players = 2, _level = 1, _target = 100, _cutLimit = 5, _clockSec = 0;
  bool _deck40 = false;
  List<String> _seats = [];
  Conga? _g;
  int? _sel;
  bool _thinking = false, _endShown = false, _waitingNext = false, _cached = false;
  int _confetti = 0;
  int _flashAt = -100;
  String _flash = '';
  Map<String, dynamic>? _saved;
  // carta que viaja del mazo o del pozo a una mano: (id, carta, asiento, boca arriba, desde, hasta)
  final List<(int, int, int, bool, Offset, Offset)> _flying = [];
  final Set<int> _hidden = {};
  int _flyId = 0;
  final _stackKey = GlobalKey(), _deckKey = GlobalKey(), _pileKey = GlobalKey(), _handKey = GlobalKey();
  final Map<int, GlobalKey> _seatKeys = {};
  DateTime _turnStart = DateTime.now();
  double get _left => max(0, _clockSec - DateTime.now().difference(_turnStart).inMilliseconds / 1000);

  String get _me => appState.me.id;
  bool get _host => widget.solo || CongaPage.demo.isNotEmpty || (_room?.isHost ?? true);
  List<String> get _humans => widget.solo || _room == null ? [_me] : _room!.players;
  int get _mySeat => _seats.indexOf(_me);
  final _mem = PlayerMemory('conga_perfil', 2);
  void _bindMem({bool resumed = false}) {
    final g = _g;
    final me = _mySeat;
    if (g == null || me < 0 || CongaPage.demo.isNotEmpty) return;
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
    final demo = CongaPage.demo;
    if (demo.isNotEmpty) {
      _players = demo == '4' ? 4 : 2;
      _seats = [_me, for (var k = 1; k < _players; k++) _cpu];
      final g = Conga(_players, 21);
      final r = Random(4);
      List<int> noCut(List<int> m) => demo != 'r' && m[0] == 3 ? [2, m[1]] : m;
      for (var k = 0; k < (demo == 'r' ? 600 : 9) && !g.over; k++) {
        if (g.roundOver) break;
        g.apply(g.turn, noCut(g.cpu(g.turn, r)));
      }
      while (demo != 'r' && (g.turn != 0 || g.drew) && !g.roundOver) {
        g.apply(g.turn, noCut(g.cpu(g.turn, r)));
      }
      if (demo != 'r' && !g.roundOver) g.apply(0, [0]); // ya tomé, me toca tirar
      _g = g;
      if (demo == 'r') {
        _flash = g.conga ? '¡CONGA!' : '¡CORTÓ ${_name(g.cutter).toUpperCase()}!';
        _flashAt = 0;
      }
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

  Conga _replay(Map j) => Conga.replay((j['n'] as num).toInt(), (j['seed'] as num).toInt(), (j['t'] as num).toInt(), j['d40'] == true, (j['cut'] as num?)?.toInt() ?? 5, j['moves'] as List);

  // ---------------- guardar (solo) ----------------
  Future<void> _loadSave() async {
    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.getString('conga_solo');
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
      _bindMem(resumed: true);
      _saved = null;
      _endShown = false;
      _turnStart = DateTime.now();
    });
    _audio.play('start');
  }

  Map<String, dynamic> _state(Conga g) =>
      {'n': g.players, 'seed': g.seed, 't': g.target, 'd40': g.deck40, 'cut': g.cutLimit, 'seats': _seats, 'moves': g.history, 'clockS': _clockSec};

  Future<void> _save() async {
    final g = _g;
    if (!widget.solo || g == null || CongaPage.demo.isNotEmpty) return;
    try {
      final p = await SharedPreferences.getInstance();
      if (g.over) {
        await p.remove('conga_solo');
        return;
      }
      await p.setString('conga_solo', jsonEncode({..._state(g), 'lv': _level}));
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
      _g = Conga(n, _rnd.nextInt(1 << 30), target: _target, deck40: _deck40, cutLimit: _cutLimit);
      _bindMem();
      _sel = null;
      _endShown = false;
      _saved = null;
      _turnStart = DateTime.now();
    });
    _audio.play('start');
    _dealAll();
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
    if (_host && !g.over && !_thinking) {
      if (g.roundOver) {
        if (!_waitingNext && _seats.where((x) => x != _cpu).isEmpty) {
          // solo compus: que siga sola
          _waitingNext = true;
          Future.delayed(const Duration(seconds: 6), () {
            _waitingNext = false;
            if (mounted && _g == g && g.roundOver && !g.over) _doMove(0, [-1]);
          });
        }
      } else if (_seats[g.turn] == _cpu && _hidden.isEmpty) {
        _thinking = true;
        final n = g.history.length;
        final who = g.turn;
        Future.delayed(Duration(milliseconds: (g.drew ? 700 : 600) + _rnd.nextInt(600)), () {
          if (!mounted || _g != g || g.history.length != n || g.over || g.roundOver || g.turn != who) {
            _thinking = false;
            return;
          }
          _doMove(who, g.cpu(who, _rnd, level: _level, persona: _persona(who)));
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
    _after(seat, m);
    _send();
    _save();
  }

  Offset? _centerOf(GlobalKey k) {
    final box = k.currentContext?.findRenderObject() as RenderBox?;
    final root = _stackKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || root == null || !box.attached) return null;
    return box.localToGlobal(box.size.center(Offset.zero), ancestor: root);
  }

  Widget _flight((int, int, int, bool, Offset, Offset) f) {
    final (id, card, seat, faceUp, from, to) = f;
    final toMe = seat == _mySeat;
    const w = 62.0;
    return TweenAnimationBuilder<double>(
      key: ValueKey('fly$id'),
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 700),
      curve: Curves.easeInOutCubic,
      onEnd: () => setState(() {
        _flying.removeWhere((x) => x.$1 == id);
        _hidden.remove(card);
      }),
      builder: (_, v, __) {
        final p = Offset.lerp(from, to, v)! - Offset(0, sin(v * pi) * 46);
        return Positioned(
          left: p.dx - w / 2,
          top: p.dy - w * .78,
          child: IgnorePointer(
            child: Transform.rotate(
              angle: sin(v * pi) * .5 * (toMe ? 1 : -1),
              child: Transform.scale(
                scale: toMe ? 1 + .12 * sin(v * pi) : 1 - .6 * v,
                child: SpanishCard(id: card, up: faceUp || (toMe && v > .5), w: w),
              ),
            ),
          ),
        );
      },
    );
  }

  /// Reparto: las siete de cada uno salen del mazo de a una y en ronda.
  void _dealAll() {
    final g = _g!;
    _hidden.clear();
    _flying.clear();
    for (final h in g.hands) {
      _hidden.addAll(h);
    }
    var tries = 0;
    void attempt(Duration _) {
      if (!mounted) return;
      // al pasar de mano el resumen tarda un cuadro en irse: esperar a que aparezca el mazo
      if ((_centerOf(_deckKey) == null || _centerOf(_handKey) == null) && tries++ < 12) {
        setState(() {});
        WidgetsBinding.instance.addPostFrameCallback(attempt);
        return;
      }
      final from = _centerOf(_deckKey);
      var order = 0;
      for (var k = 0; k < 7; k++) {
        for (var j = 1; j <= g.players; j++) {
          final s = (g.dealer + j) % g.players;
          if (k >= g.hands[s].length) continue;
          final c = g.hands[s][k];
          final to = s == _mySeat ? _centerOf(_handKey) : _centerOf(_seatKeys[s] ??= GlobalKey());
          if (from == null || to == null) {
            _hidden.remove(c);
            continue;
          }
          Future.delayed(Duration(milliseconds: 100 + order++ * 85), () {
            if (!mounted) return;
            setState(() => _flying.add((_flyId++, c, s, false, from, to)));
            _audio.play('tap', volume: .3);
          });
        }
      }
      setState(() {});
    }

    setState(() {});
    WidgetsBinding.instance.addPostFrameCallback(attempt);
  }

  void _after(int seat, List<int> m) {
    final g = _g!;
    if (m[0] == -1) _dealAll();
    if ((m[0] == 0 || m[0] == 1) && g.hands[seat].isNotEmpty) {
      // la carta que tomó viaja hasta su mano
      final c = g.hands[seat].last;
      final from = _centerOf(m[0] == 0 ? _deckKey : _pileKey);
      final to = seat == _mySeat ? _centerOf(_handKey) : _centerOf(_seatKeys[seat] ??= GlobalKey());
      if (from != null && to != null) {
        _hidden.add(c);
        _flying.add((_flyId++, c, seat, m[0] == 1, from, to));
      }
    }
    if (seat == _mySeat || m[0] == -1) _sel = null;
    switch (m[0]) {
      case -1:
        _audio.play('shake', volume: .6);
      case 0:
        _audio.play('tap', volume: .5);
      case 1:
        _audio.play('capture', volume: .6);
      case 2:
        _audio.play('place', volume: .6);
      case 3:
        _flash = g.conga ? '¡CONGA!' : (g.roundPts[seat] == -10 ? '¡MENOS DIEZ!' : '¡CORTO!');
        _flashAt = _tick;
        _audio.play(g.conga ? 'crown' : 'boom', volume: .8);
        HapticFeedback.heavyImpact();
        Future.delayed(const Duration(milliseconds: 600), () {
          final mine = _mySeat >= 0 && (g.roundPts[_mySeat] <= 0 || g.cutter == _mySeat);
          _audio.play(mine ? 'good' : 'bad', volume: .7);
        });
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
      _room!.record(w == _cpu ? 'empate' : w, {for (var s = 0; s < _seats.length; s++) if (_seats[s] != _cpu) _seats[s]: g.scores[s]});
    }
  }

  void _act(List<int> m) {
    final g = _g;
    if (g == null || _mySeat < 0) return;
    if (m[0] != -1 && (g.roundOver || g.turn != _mySeat)) return;
    if (!g.canMove(_mySeat, m)) return;
    HapticFeedback.selectionClick();
    if (_host) {
      _doMove(_mySeat, m);
      return;
    }
    g.apply(_mySeat, m);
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
        if (n == g.history.length && s >= 0 && (m[0] == -1 || g.turn == s) && g.apply(m[0] == -1 ? 0 : s, m)) {
          _turnStart = DateTime.now();
          _after(s, m);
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
      _seats = [for (final x in d['seats'] as List) '$x'];
      _g = _replay(d);
      if (g == null || g.seed != seed) {
        _endShown = false;
        _audio.play('start');
        if (moves.isEmpty) _dealAll();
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
    final res = await createRoom('conga', _room!.others, rematchOf: widget.mid);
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
        title: const Text('LA CONGA', style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: 4)),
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
        const Positioned.fill(child: FeltMat()),
        SafeArea(child: g == null ? (_host ? _setup() : _waiting()) : _playing(g)),
        if (g != null && _tick - _flashAt < 10) Positioned.fill(child: IgnorePointer(child: _flashBanner())),
        for (final f in List.of(_flying)) _flight(f),
        Positioned.fill(child: Confetti(shot: _confetti)),
      ]),
    );
  }

  Widget _flashBanner() => Center(
        child: TweenAnimationBuilder<double>(
          key: ValueKey('fl$_flashAt'),
          tween: Tween(begin: 0, end: 1),
          duration: const Duration(milliseconds: 700),
          curve: Curves.elasticOut,
          builder: (_, v, c) => Transform.scale(scale: .4 + .6 * v, child: Transform.rotate(angle: (1 - v) * -.3, child: c)),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 12),
            decoration: BoxDecoration(
              gradient: const LinearGradient(colors: [Color(0xFFFDE68A), Color(0xFFD4AF37)]),
              borderRadius: BorderRadius.circular(22),
              boxShadow: const [BoxShadow(color: Color(0xAAFDE68A), blurRadius: 30, spreadRadius: 4)],
            ),
            child: Text(_flash, style: const TextStyle(color: Color(0xFF3B2A00), fontSize: 36, fontWeight: FontWeight.w900, letterSpacing: 2)),
          ),
        ),
      );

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
    return ListView(padding: const EdgeInsets.fromLTRB(24, 30, 24, 24), children: [
      SizedBox(
        height: 112,
        child: Stack(alignment: Alignment.center, children: [
          for (var k = 0; k < 5; k++)
            Transform.translate(
              offset: Offset((k - 2) * 30, 0),
              child: Transform.rotate(angle: (k - 2) * .12, child: SpanishCard(id: k == 4 ? 48 : 26 + k, up: true, w: 60)),
            ),
        ]),
      ),
      const SizedBox(height: 10),
      const Text('Juntá tríos del mismo número y escaleras del mismo palo. Cortá cuando te quede casi nada suelto. El que pasa del límite queda afuera.',
          textAlign: TextAlign.center, style: TextStyle(color: Colors.white)),
      _lbl('JUGADORES'),
      _chips([for (var n = max(2, humans); n <= 4; n++) (n, '$n')], max(_players, humans), (v) => _players = v),
      if (max(_players, humans) > humans) ...[
        _lbl('COMPU'),
        _chips(const [(0, '🙂 Fácil'), (1, '😐 Normal'), (2, '😈 Difícil')], _level, (v) => _level = v),
      ],
      _lbl('BARAJA'),
      _chips(const [(0, '50 cartas (con comodines)'), (1, '40 cartas (como en Uruguay)')], _deck40 ? 1 : 0, (v) => _deck40 = v == 1),
      _lbl('SE CORTA CON UNA SUELTA DE HASTA'),
      _chips(const [(3, '3'), (4, '4'), (5, '5')], _cutLimit, (v) => _cutLimit = v),
      _lbl('QUEDA AFUERA EL QUE PASA DE'),
      _chips(const [(50, '50'), (75, '75'), (100, '100')], _target, (v) => _target = v),
      _lbl('TIEMPO POR JUGADA'),
      _chips(const [(0, 'Sin límite'), (20, '⏱ 20 s'), (30, '⏱ 30 s'), (60, '⏱ 1 min')], _clockSec, (v) => _clockSec = v),
      const SizedBox(height: 22),
      if (_saved != null) ...[
        NeonButton(label: 'Seguir la partida guardada', icon: Icons.restore_rounded, color: const Color(0xFF38BDF8), onTap: _resume, height: 56),
        const SizedBox(height: 10),
      ],
      NeonButton(label: '¡A JUGAR!', icon: Icons.play_arrow_rounded, color: _gold, onTap: _start, height: 62, loud: true),
    ]);
  }

  Widget _playing(Conga g) {
    final me = _mySeat;
    final others = [for (var k = 1; k < g.players; k++) (max(0, me) + k) % g.players];
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
        child: Row(children: [for (final s in others) Expanded(child: _rival(g, s))]),
      ),
      Expanded(child: g.roundOver ? _roundSummary(g) : _center(g)),
      if (me >= 0) _myHand(g, me),
      _bottomBar(g, me),
    ]);
  }

  Widget _rival(Conga g, int s) {
    final turn = !g.roundOver && g.turn == s;
    final col = _seatCols[s % 4];
    final n = g.hands[s].where((c) => !_hidden.contains(c)).length;
    return AnimatedContainer(
      key: _seatKeys[s] ??= GlobalKey(),
      duration: const Duration(milliseconds: 250),
      margin: const EdgeInsets.symmetric(horizontal: 3),
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: g.out[s] ? .25 : .45),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: turn ? col : Colors.white24, width: turn ? 2.5 : 1),
        boxShadow: turn ? [BoxShadow(color: col.withValues(alpha: .5), blurRadius: 12)] : null,
      ),
      child: Column(children: [
        Text(_name(s), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: col, fontWeight: FontWeight.w900)),
        const SizedBox(height: 3),
        if (g.out[s])
          const Text('AFUERA', style: TextStyle(color: Color(0xFFF87171), fontWeight: FontWeight.w900))
        else
          SizedBox(
            height: 30,
            child: Stack(alignment: Alignment.center, children: [
              for (var k = 0; k < n; k++)
                Transform.translate(offset: Offset((k - (n - 1) / 2) * 7, 0), child: Transform.rotate(angle: (k - (n - 1) / 2) * .08, child: const SpanishCard(id: 0, up: false, w: 19))),
            ]),
          ),
        Text('${g.scores[s]} pts', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12)),
      ]),
    );
  }

  Widget _center(Conga g) {
    final myTurn = g.turn == _mySeat && !g.roundOver;
    final canDraw = myTurn && !g.drew;
    const cw = 78.0;
    Widget glow(Widget c, bool on) => AnimatedContainer(
          duration: const Duration(milliseconds: 300),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), boxShadow: on ? [BoxShadow(color: const Color(0xAAFDE68A), blurRadius: 10 + 6 * sin(_tick * .7).abs())] : null),
          child: c,
        );
    return Center(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
          // mazo
          GestureDetector(
            key: _deckKey,
            onTap: canDraw ? () => _act([0]) : null,
            child: Column(children: [
              glow(
                SizedBox(
                  width: cw + 6,
                  height: cw * 1.55 + 6,
                  child: Stack(children: [
                    for (var k = 0; k < min(4, g.deckLeft); k++) Positioned(left: k * 1.5, top: k * 1.5, child: const SpanishCard(id: 0, up: false, w: cw)),
                  ]),
                ),
                canDraw,
              ),
              const SizedBox(height: 4),
              Text('Mazo · ${g.deckLeft}', style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w800, fontSize: 12)),
            ]),
          ),
          const SizedBox(width: 28),
          // pozo
          GestureDetector(
            key: _pileKey,
            onTap: canDraw && g.pile.isNotEmpty ? () => _act([1]) : null,
            onDoubleTap: null,
            child: DragTarget<int>(
              onWillAcceptWithDetails: (d) => myTurn && g.drew && g.canMove(_mySeat, [2, d.data]),
              onAcceptWithDetails: (d) => _act([2, d.data]),
              builder: (_, cand, __) => Column(children: [
                glow(
                  SizedBox(
                    width: cw + 10,
                    height: cw * 1.55 + 6,
                    child: Stack(clipBehavior: Clip.none, children: [
                      if (g.pile.length > 1) Transform.rotate(angle: -.08, child: SpanishCard(id: g.pile[g.pile.length - 2], up: true, w: cw)),
                      if (g.pile.isNotEmpty)
                        TweenAnimationBuilder<double>(
                          key: ValueKey('pile${g.history.length}_${g.pile.last}'),
                          tween: Tween(begin: g.lastDiscard == g.pile.last ? 0 : 1, end: 1),
                          duration: const Duration(milliseconds: 780),
                          curve: Curves.easeOutCubic,
                          builder: (_, v, c) {
                            // la carta tirada viene desde quien la tiró
                            final fromMe = g.lastActor == _mySeat;
                            return Transform.translate(
                              offset: Offset(0, (fromMe ? 220 : -200) * (1 - v) - sin(v * pi) * 26),
                              child: Transform.rotate(angle: (1 - v) * 1.2 + .05, child: c),
                            );
                          },
                          child: SpanishCard(id: g.pile.last, up: true, w: cw, selected: cand.isNotEmpty),
                        ),
                    ]),
                  ),
                  canDraw && g.pile.isNotEmpty,
                ),
                const SizedBox(height: 4),
                const Text('Pozo', style: TextStyle(color: Colors.white70, fontWeight: FontWeight.w800, fontSize: 12)),
              ]),
            ),
          ),
        ]),
        const SizedBox(height: 14),
        Text(
          myTurn ? (g.drew ? '👉 Tirá una carta (o cortá)' : '👉 Tomá del mazo o del pozo') : 'Juega ${_name(g.turn)}…',
          style: TextStyle(color: myTurn ? const Color(0xFFFDE68A) : Colors.white70, fontWeight: FontWeight.w900, fontSize: 16),
        ),
        if (_clockSec > 0)
          Text('⏱ ${_left.ceil()} s', style: TextStyle(color: _left < 6 ? const Color(0xFFF87171) : Colors.white, fontWeight: FontWeight.w900)),
      ]),
    );
  }

  /// Mi mano ordenada: primero las combinaciones (cada una con su color) y después lo suelto.
  Widget _myHand(Conga g, int me) {
    final split = g.best([for (final c in g.hands[me]) if (!_hidden.contains(c)) c]);
    final order = <(int, int)>[]; // (carta, combinación o -1)
    for (var k = 0; k < split.melds.length; k++) {
      for (final c in split.melds[k].cards) {
        order.add((c, k));
      }
    }
    for (final c in split.loose..sort((a, b) => Conga.value(a) - Conga.value(b))) {
      order.add((c, -1));
    }
    final myTurn = g.turn == me && g.drew && !g.roundOver;
    return LayoutBuilder(key: _handKey, builder: (context, box) {
      final n = order.length;
      final w = min(74.0, (box.maxWidth - 48) / (n * .78 + .3));
      final step = w * .78;
      final total = step * (n - 1) + w;
      // en abanico: las de los costados un poco más abajo e inclinadas
      final half = max(1.0, (n - 1) / 2);
      final turn = n <= 1 ? 0.0 : min(.07, .5 / (n - 1));
      return SizedBox(
        height: w * 1.55 + 44,
        child: Stack(clipBehavior: Clip.none, children: [
          for (var k = 0; k < n; k++)
            AnimatedPositioned(
              key: ValueKey('h${order[k].$1}'),
              duration: const Duration(milliseconds: 320),
              curve: Curves.easeOutCubic,
              left: (box.maxWidth - total) / 2 + k * step,
              top: (_sel == order[k].$1 ? 0 : 16) + (pow((k - (n - 1) / 2) / half, 2) * 14).toDouble(),
              child: Transform.rotate(
                angle: (k - (n - 1) / 2) * turn,
                origin: Offset(0, w * 1.3),
                child: _handCard(g, order[k].$1, order[k].$2, w, myTurn),
              ),
            ),
        ]),
      );
    });
  }

  Widget _handCard(Conga g, int c, int meld, double w, bool myTurn) {
    const fresh = false;
    final card = Column(mainAxisSize: MainAxisSize.min, children: [
      SpanishCard(id: c, up: true, w: w, selected: _sel == c, dim: c == g.tookFromPile && myTurn),
      Container(
        margin: const EdgeInsets.only(top: 3),
        width: w * .8,
        height: 5,
        decoration: BoxDecoration(color: meld >= 0 ? _meldCols[meld % 4] : Colors.transparent, borderRadius: BorderRadius.circular(3)),
      ),
    ]);
    final anim = TweenAnimationBuilder<double>(
      key: ValueKey('in$c${g.history.length ~/ 3}'),
      tween: Tween(begin: fresh ? 0 : 1, end: 1),
      duration: const Duration(milliseconds: 450),
      curve: Curves.easeOutBack,
      builder: (_, v, ch) => Transform.translate(offset: Offset(0, -180 * (1 - v)), child: Opacity(opacity: v.clamp(0, 1), child: ch)),
      child: card,
    );
    if (!myTurn) return anim;
    return Draggable<int>(
      data: c,
      feedback: Material(color: Colors.transparent, child: Transform.rotate(angle: .08, child: SpanishCard(id: c, up: true, w: w * 1.1))),
      childWhenDragging: Opacity(opacity: .25, child: card),
      child: GestureDetector(
        onTap: () {
          HapticFeedback.selectionClick();
          setState(() => _sel = _sel == c ? null : c);
        },
        child: anim,
      ),
    );
  }

  Widget _roundSummary(Conga g) {
    return ListView(padding: const EdgeInsets.fromLTRB(12, 8, 12, 8), children: [
      Center(
        child: Text(
          g.over
              ? (g.winner != null && _seats[g.winner!] == _me ? '🏆 ¡Ganaste la partida!' : '🏆 Ganó ${_name(g.winner ?? 0)}')
              : (g.conga ? '¡CONGA de ${_name(g.cutter)}!' : 'Cortó ${_name(g.cutter)}'),
          style: const TextStyle(color: Color(0xFFFDE68A), fontWeight: FontWeight.w900, fontSize: 22),
        ),
      ),
      const SizedBox(height: 8),
      for (var s = 0; s < g.players; s++)
        if (g.reveal[s] != null)
          TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: Duration(milliseconds: 350 + 150 * s),
            curve: Curves.easeOutCubic,
            builder: (_, v, c) => Opacity(opacity: v, child: Transform.translate(offset: Offset(40 * (1 - v), 0), child: c)),
            child: Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: .5),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: s == g.cutter ? _gold : Colors.white24, width: s == g.cutter ? 2 : 1),
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Text(_name(s), style: TextStyle(color: _seatCols[s % 4], fontWeight: FontWeight.w900)),
                  if (s == g.cutter) const Text('  ✂️ cortó', style: TextStyle(color: Color(0xFFFDE68A), fontWeight: FontWeight.w800)),
                  const Spacer(),
                  Text(g.roundPts[s] > 0 ? '+${g.roundPts[s]}' : '${g.roundPts[s]}',
                      style: TextStyle(color: g.roundPts[s] <= 0 ? const Color(0xFF4ADE80) : const Color(0xFFF87171), fontWeight: FontWeight.w900, fontSize: 18)),
                  Text('  = ${g.scores[s]}${g.out[s] ? ' · afuera' : ''}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
                ]),
                const SizedBox(height: 4),
                Wrap(spacing: 8, runSpacing: 4, children: [
                  for (var k = 0; k < g.reveal[s]!.melds.length; k++)
                    Container(
                      padding: const EdgeInsets.all(2),
                      decoration: BoxDecoration(border: Border.all(color: _meldCols[k % 4], width: 2), borderRadius: BorderRadius.circular(6)),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [for (final c in g.reveal[s]!.melds[k].cards) Padding(padding: const EdgeInsets.all(1), child: SpanishCard(id: c, up: true, w: 30))]),
                    ),
                  if (g.reveal[s]!.loose.isNotEmpty)
                    Row(mainAxisSize: MainAxisSize.min, children: [
                      for (final c in g.reveal[s]!.loose) Padding(padding: const EdgeInsets.all(1), child: Opacity(opacity: .75, child: SpanishCard(id: c, up: true, w: 30))),
                    ]),
                  // las que acomodó en los juegos del que cortó: no suman puntos
                  if (g.laidOff[s] > 0)
                    Row(mainAxisSize: MainAxisSize.min, children: [
                      Text('acomodó en ${g.cutter >= 0 ? _name(g.cutter) : 'el que cortó'}:', style: const TextStyle(color: Colors.white60, fontSize: 11)),
                      const SizedBox(width: 4),
                      for (final c in (s < g.laidCards.length ? g.laidCards[s] : const <int>[]))
                        Container(
                          margin: const EdgeInsets.all(1),
                          decoration: BoxDecoration(border: Border.all(color: _gold, width: 1.5), borderRadius: BorderRadius.circular(5)),
                          child: SpanishCard(id: c, up: true, w: 26),
                        ),
                      const Text(' (no suma)', style: TextStyle(color: Colors.white54, fontSize: 11)),
                    ]),
                ]),
              ]),
            ),
          ),
    ]);
  }

  Widget _bottomBar(Conga g, int me) {
    Widget btn(String label, IconData icon, Color color, VoidCallback? onTap, {Color fg = Colors.white}) => Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: NeonButton(label: label, icon: icon, color: color, onTap: onTap, loud: color == _gold, height: 56),
          ),
        );
    if (g.over) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(10, 4, 10, 14),
        child: Row(children: [
          if (_host) btn(widget.solo || _room == null ? 'Otra' : 'Revancha', Icons.replay_rounded, _gold, _again, fg: Colors.black),
          btn('Salir', Icons.logout_rounded, const Color(0xFF374151), () => Navigator.pop(context)),
        ]),
      );
    }
    if (g.roundOver) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(10, 4, 10, 14),
        child: Row(children: [
          if (_host || me >= 0) btn('Siguiente mano', Icons.skip_next_rounded, _gold, () => _act([-1]), fg: Colors.black),
        ]),
      );
    }
    final sel = _sel;
    final myTurn = me >= 0 && g.turn == me && g.drew;
    final canThrow = myTurn && sel != null && g.canMove(me, [2, sel]);
    final canCut = myTurn && sel != null && g.canMove(me, [3, sel]);
    // ayuda: si hay alguna carta con la que se puede cortar, que se note
    final anyCut = myTurn && g.hands[me].any((c) => g.canMove(me, [3, c]));
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 2, 10, 14),
      child: Row(children: [
        btn('Tirar', Icons.south_rounded, const Color(0xFF1D4ED8), canThrow ? () => _act([2, sel]) : null),
        btn(anyCut && !canCut ? '¡Podés cortar!' : 'Cortar', Icons.content_cut_rounded, anyCut ? _gold : const Color(0xFF7F1D1D), canCut ? () => _act([3, sel]) : null,
            fg: Colors.black),
      ]),
    );
  }
}
