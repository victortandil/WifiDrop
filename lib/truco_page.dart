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
import 'palitos.dart';
import 'playing_cards.dart';
import 'spanish_cards.dart';
import 'swipe_card.dart';
import 'truco.dart';
import 'truco_voz.dart';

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

class _TrucoPageState extends State<TrucoPage> with CardFlights {
  final _deckKey = GlobalKey(), _handKey = GlobalKey();
  final Map<int, GlobalKey> _seatKeys = {};

  /// Las cartas nuevas de cada mano vuelan desde el centro de la mesa.
  void _dealAnim() {
    final g = _g;
    if (g == null) return;
    flyNewCards(g.hands, from: _deckKey, to: (s) => s == _mySeat ? _handKey : (_seatKeys[s] ??= GlobalKey()), firstSeat: g.mano, onEach: () => _audio.play('tap', volume: .3));
  }

  final _audio = GameAudio.instance;
  final _rnd = Random();
  LiveRoom? _room;
  StreamSubscription? _sub;
  Timer? _timer;
  int _tick = 0;

  int _players = 2, _level = 1, _style = 1, _target = 30, _clockSec = 0;
  bool _flor = false;
  List<String> _seats = [];
  Truco? _g;
  bool _thinking = false, _endShown = false, _waitingNext = false, _cached = false;
  int _confetti = 0;
  String _bubble = '';
  int _bubbleSeat = -1, _bubbleAt = -100;
  int _envTick = -100; // cuándo se resolvió el último envido (para el cartel)
  // señas entre compañeros (de a 4): solo las ve la pareja
  (int, String)? _question; // (quién me pregunta, 'e' envido / 't' truco)
  final Map<String, bool> _answers = {}; // 'asiento:e' -> lo que le contestó su compañero
  final Set<String> _asked = {};
  final Set<String> _seenSig = {};
  int _sigId = 0, _waitAsk = -1, _sigHand = -1;
  DateTime _askAt = DateTime.now();
  String _teamBubble = '';
  int _teamBubbleSeat = -1, _teamBubbleAt = -100;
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
    TrucoVoz.instance.init().then((_) {
      if (mounted) setState(() {});
    });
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
      _loadProfile().then((v) {
        if (mounted) setState(() => _known = v);
      });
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
    TrucoVoz.instance.stop();
    super.dispose();
  }

  // ---------------- lo que la compu recuerda de mí entre partidas ----------------
  List<int> _profile = List.filled(6, 0); // lo que se sabía al empezar esta partida
  List<int> _liesNow = [];
  List<int>? _known; // para mostrar en el armado

  Future<List<int>> _loadProfile() async {
    try {
      final p = await SharedPreferences.getInstance();
      final v = [for (final x in p.getStringList('truco_perfil') ?? const <String>[]) int.tryParse(x) ?? 0];
      if (v.length != 6) return List.filled(6, 0);
      // lo más reciente pesa más: si ya hay mucho, se achica a la mitad
      return v[0] + v[2] > 40 || v[4] > 60 ? [for (final x in v) x ~/ 2] : v;
    } catch (_) {
      return List.filled(6, 0);
    }
  }

  void _applyProfile(List<int> base) {
    final g = _g;
    if (g == null || _mySeat < 0) return;
    _profile = base;
    g.prior[_mySeat] = List.of(base);
    _liesNow = [for (var s = 0; s < g.players; s++) ...[g.trucoLies[s], g.envLies[s]]];
  }

  Future<void> _saveProfile() async {
    final g = _g;
    if (g == null || _mySeat < 0 || TrucoPage.demo.isNotEmpty) return;
    final now = g.profileOf(_mySeat);
    try {
      final p = await SharedPreferences.getInstance();
      await p.setStringList('truco_perfil', [for (var k = 0; k < 6; k++) '${_profile[k] + now[k]}']);
    } catch (_) {}
  }

  /// Después de cada mano: si se descubrió que una persona mintió, una compu rival se lo dice.
  void _commentLies(Truco g) {
    if (_liesNow.length != g.players * 2) _liesNow = List.filled(g.players * 2, 0);
    for (var s = 0; s < g.players; s++) {
      final dt = g.trucoLies[s] - _liesNow[2 * s], de = g.envLies[s] - _liesNow[2 * s + 1];
      _liesNow[2 * s] = g.trucoLies[s];
      _liesNow[2 * s + 1] = g.envLies[s];
      if ((dt <= 0 && de <= 0) || _seats[s] == _cpu) continue;
      final rivals = [for (var c = 0; c < g.players; c++) if (_seats[c] == _cpu && c % 2 != s % 2) c];
      if (rivals.isEmpty) continue;
      final who = rivals.first;
      final t = dt > 0 ? TrucoDichos.pick('dt', TrucoDichos.descubiertoTruco) : TrucoDichos.pick('de', TrucoDichos.descubiertoEnvido);
      Future.delayed(const Duration(milliseconds: 1400), () {
        if (!mounted) return;
        setState(() => _say(who, t));
        TrucoVoz.instance.say(t);
      });
    }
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
      _style = (j['sty'] as num?)?.toInt() ?? 1;
      _clockSec = (j['clockS'] as num?)?.toInt() ?? 0;
      _seats = [for (final x in j['seats'] as List) '$x'];
      _g = Truco.replay((j['n'] as num).toInt(), (j['seed'] as num).toInt(), _target, _flor, j['moves'] as List);
      syncHands(_g!.hands);
      _applyProfile([for (final x in (j['pf'] as List?) ?? const [0, 0, 0, 0, 0, 0]) (x as num).toInt()]);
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
          jsonEncode({'n': g.players, 'seed': g.seed, 't': g.target, 'f': g.flor, 'seats': _seats, 'moves': g.history, 'lv': _level, 'sty': _style, 'clockS': _clockSec, 'pf': _profile}));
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
    final started = _g;
    _loadProfile().then((base) {
      if (mounted && _g == started) _applyProfile(base);
    });
    _audio.play('start');
    _announceFlor(_g!);
    dealFromScratch(n);
    _dealAnim();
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
          Future.delayed(Duration(milliseconds: g.envWinner >= 0 ? 7000 : 4200), () {
            _waitingNext = false;
            if (mounted && _g == g && g.history.length == n && g.handOver && !g.over) _doMove(0, [-1]);
          });
        }
      } else if (_seats[g.actor] == _cpu && _tick - _envTick >= 14 && inFlight.isEmpty) {
        final who = g.actor;
        if (_waitAsk >= 0) {
          if (DateTime.now().difference(_askAt).inSeconds < 12) {
            setState(() {});
            return;
          }
          _waitAsk = -1;
        }
        if (g.players == 4 && _seats[_partner(who)] != _cpu && g.pending == 0 && g.turn == who) {
          final ke = '${g.handNo}:$who:e', kt = '${g.handNo}:$who:t';
          String? ask;
          if (g.canEnvido(who) && g.envCalls.isEmpty && !_asked.contains(ke)) {
            ask = 'e';
          } else if (g.trucoOption(who) == Truco.truco && !_asked.contains(kt)) {
            ask = 't';
          }
          if (ask != null) {
            _asked.add(ask == 'e' ? ke : kt);
            _waitAsk = who;
            _askAt = DateTime.now();
            _signal({'k': ask == 'e' ? 'qe' : 'qt', 'from': who, 'to': _partner(who)});
            setState(() {});
            return;
          }
        }
        _thinking = true;
        final n = g.history.length;
        Future.delayed(Duration(milliseconds: 900 + _rnd.nextInt(900)), () {
          if (!mounted || _g != g || g.history.length != n || g.over || g.handOver || g.actor != who) {
            _thinking = false;
            return;
          }
          _doMove(who, g.cpu(who, _rnd, level: _level, style: _style, partnerEnv: _answers['$who:e'], partnerTruco: _answers['$who:t']));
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
    if (g.envAt == g.history.length) {
      // si se quiso, primero se cantan los tantos en orden; después el cartel
      final steps = g.envWinner >= 0 ? _envSequence(g) : 0;
      _envTick = _tick + steps * 5;
      Future.delayed(Duration(milliseconds: 700 + steps * 1250), () => _audio.play(g.envTeamWon == _myTeam ? 'good' : 'bad', volume: .7));
    }
    if (m[0] == -1) _question = null;
    switch (m[0]) {
      case 0:
        _audio.play('place', volume: .7);
        if (g.tricks.isNotEmpty && g.tricks.last.isEmpty && g.trickWinner.isNotEmpty && !g.handOver) _audio.play('tap', volume: .5);
      case 1:
        _sayCall(seat, m[1]);
        _audio.play(m[1] >= Truco.truco ? 'boom' : 'shake', volume: .8);
        HapticFeedback.mediumImpact();
      case 2:
        _sayAnswer(seat, true);
        _audio.play('good', volume: .7);
      case 3:
        _sayAnswer(seat, false);
        _audio.play('bad', volume: .6);
      case 4:
        final t = _seats[seat] == _cpu ? TrucoDichos.pick('mazo', TrucoDichos.mazo) : 'Me voy al mazo.';
        _say(seat, t);
        TrucoVoz.instance.say(t);
        _audio.play('splash', volume: .6);
      case 6:
        final cpu = _seats[seat] == _cpu;
        final (List<String> list, String key, int lv) = switch (m[1]) {
          Truco.florAchico => (TrucoDichos.achico, 'fa', 0),
          Truco.florContra => (TrucoDichos.contraflor, 'fc', 2),
          Truco.florResto => (TrucoDichos.contraflorResto, 'fr', 3),
          Truco.florQuiero => (TrucoDichos.quiero, 'q', 2),
          _ => (TrucoDichos.noQuiero, 'nq', 0),
        };
        final t = cpu ? TrucoDichos.pick(key, list) : '${Truco.florNames[m[1]]}.';
        _say(seat, t);
        TrucoVoz.instance.say(t, level: lv);
        _audio.play(m[1] == Truco.florContra || m[1] == Truco.florResto ? 'boom' : 'shake', volume: .8);
      case -1:
        _audio.play('shake', volume: .6);
        _announceFlor(g);
    }
    if (g.handOver && m[0] != -1) {
      _commentLies(g);
      _saveProfile();
      final mine = g.lastHandTeam == _myTeam;
      Future.delayed(const Duration(milliseconds: 500), () => _audio.play(mine ? 'crown' : 'bad', volume: .7));
    }
    _dealAnim();
    if (g.over) _finish();
  }

  /// La jugada anterior (para saber si un canto es respuesta: «quiero retruco», «envido envido»).
  List<int>? _prevMove(Truco g) => g.history.length >= 2 ? g.history[g.history.length - 2] : null;

  void _sayCall(int seat, int c) {
    final g = _g!;
    final prev = _prevMove(g);
    final answering = prev != null && prev[0] == 1;
    final cpu = _seats[seat] == _cpu;
    final (String plain, String key, List<String> list, int level) = switch (c) {
      Truco.envido when answering && prev?[1] == Truco.envido => ('Envido envido', 'ee', TrucoDichos.envidoEnvido, 1),
      Truco.envido => ('Envido', 'e', TrucoDichos.envido, 0),
      Truco.realEnvido => ('Real envido', 're', TrucoDichos.realEnvido, 2),
      Truco.faltaEnvido => ('Falta envido', 'fe', TrucoDichos.faltaEnvido, 3),
      Truco.truco => ('Truco', 't', TrucoDichos.truco, 1),
      Truco.retruco => (answering ? 'Quiero retruco' : 'Retruco', 'rt', TrucoDichos.retruco, 2),
      _ => (answering ? 'Quiero vale cuatro' : 'Vale cuatro', 'v4', TrucoDichos.valeCuatro, 3),
    };
    final text = cpu ? TrucoDichos.pick(key, list) : '¡$plain!';
    _say(seat, text);
    TrucoVoz.instance.say(text, level: level);
  }

  void _sayAnswer(int seat, bool yes) {
    final g = _g!;
    final prev = _prevMove(g);
    final c = prev != null && prev[0] == 1 ? prev[1] : Truco.truco;
    final level = const [0, 0, 2, 3, 1, 2, 3][c.clamp(0, 6)];
    final cpu = _seats[seat] == _cpu;
    // si al que cantó ya lo conoce, se lo dice
    final from = prev != null && prev[0] == 1 && g.movers.length >= 2 ? g.movers[g.movers.length - 2] : -1;
    final known = from >= 0 && _seats[from] != _cpu && g.judged(from, envido: c <= Truco.faltaEnvido) >= 2;
    final rate = from >= 0 ? g.lieRate(from, envido: c <= Truco.faltaEnvido) : .25;
    var list = yes ? TrucoDichos.quiero : TrucoDichos.noQuiero;
    var key = yes ? 'q' : 'nq';
    if (known && yes && rate > .4) {
      list = TrucoDichos.noTeCreo;
      key = 'ntc';
    } else if (known && !yes && rate < .2) {
      list = TrucoDichos.respeto;
      key = 'rsp';
    }
    final text = cpu ? TrucoDichos.pick(key, list) : (yes ? '¡Quiero!' : 'No quiero.');
    _say(seat, text);
    TrucoVoz.instance.say(text, level: yes ? level : 0);
  }

  /// Los tantos se cantan en orden desde la mano: el que tiene más dice su número
  /// («las mías son mejores»), el que no le gana dice «son buenas»; los compañeros del que va ganando no hablan.
  int _envSequence(Truco g) {
    final order = [for (var k = 0; k < g.players; k++) (g.mano + k) % g.players];
    final steps = <(int, String, String)>[];
    var best = -1, bestSeat = -1;
    for (final s in order) {
      final v = g.envValues[s];
      final cpu = _seats[s] == _cpu;
      if (bestSeat < 0) {
        final t = cpu ? TrucoDichos.pick('p1', TrucoDichos.primero) : '{n}.';
        steps.add((s, t.replaceAll('{n}', '$v'), t.replaceAll('{n}', TrucoVoz.numero(v))));
        best = v;
        bestSeat = s;
      } else if (s % 2 == bestSeat % 2) {
        continue;
      } else if (v > best) {
        final t = cpu ? TrucoDichos.pick('mj', TrucoDichos.mejores) : 'Las mías son mejores: {n}.';
        steps.add((s, t.replaceAll('{n}', '$v'), t.replaceAll('{n}', TrucoVoz.numero(v))));
        best = v;
        bestSeat = s;
      } else {
        final t = cpu ? TrucoDichos.pick('sb', TrucoDichos.sonBuenas) : 'Son buenas.';
        steps.add((s, t, t));
      }
    }
    for (var k = 0; k < steps.length; k++) {
      final (s, shown, spoken) = steps[k];
      Future.delayed(Duration(milliseconds: 500 + k * 1250), () {
        if (!mounted) return;
        setState(() => _say(s, shown));
        TrucoVoz.instance.say(spoken);
      });
    }
    return steps.length;
  }

  void _say(int seat, String text) {
    _bubble = text;
    _bubbleSeat = seat;
    _bubbleAt = _tick;
  }

  // ---------------- señas entre compañeros ----------------
  int _partner(int s) => (s + 2) % 4;
  bool _sameTeam(int a, int b) => a >= 0 && b >= 0 && a % 2 == b % 2;

  void _teamSay(int seat, String text) {
    _teamBubble = text;
    _teamBubbleSeat = seat;
    _teamBubbleAt = _tick;
  }

  void _signal(Map<String, dynamic> m) {
    final msg = {'ev': 'sig', 'id': '${_me}_${_sigId++}', ...m};
    _onSignal(msg);
    _room?.send(msg);
  }

  bool _cpuSays(Truco g, int s, String k) => k == 'qe' ? Truco.envidoOf(g.allCards(s)) >= 27 : g.strengthOf(s) >= .6;

  void _onSignal(Map d) {
    final g = _g;
    if (g == null || !_seenSig.add('${d['id']}')) return;
    if (_sigHand != g.handNo) {
      _sigHand = g.handNo;
      _answers.clear();
    }
    final k = '${d['k']}';
    final from = (d['from'] as num).toInt(), to = (d['to'] as num).toInt();
    final me = _mySeat;
    if (k == 'qe' || k == 'qt') {
      final kk = k == 'qe' ? 'e' : 't';
      _asked
        ..add('${g.handNo}:$from:$kk')
        ..add('${g.handNo}:$to:$kk');
      final txt = k == 'qe' ? '¿Tenés envido?' : '¿Tenés para el truco?';
      if (to == me) {
        _question = (from, k == 'qe' ? 'e' : 't');
        _audio.play('tap', volume: .6);
        HapticFeedback.mediumImpact();
      }
      if (_sameTeam(from, me) && from != me) _teamSay(from, '🤝 $txt');
      if (_host && to < _seats.length && _seats[to] == _cpu) {
        Future.delayed(const Duration(milliseconds: 1100), () {
          if (mounted && _g == g) _signal({'k': k == 'qe' ? 'ae' : 'at', 'from': to, 'to': from, 'y': _cpuSays(g, to, k)});
        });
      }
    } else {
      final yes = d['y'] == true;
      _answers['$to:${k == 'ae' ? 'e' : 't'}'] = yes;
      if (_sameTeam(from, me)) {
        _teamSay(from, yes ? (k == 'ae' ? '👍 Sí, tengo envido' : '👍 Sí, tengo para el truco') : '👎 No, no tengo');
        if (from != me) _audio.play(yes ? 'good' : 'bad', volume: .4);
      }
      if (_waitAsk == to) _waitAsk = -1;
    }
    if (mounted) setState(() {});
  }

  void _answer(bool yes) {
    final q = _question;
    if (q == null) return;
    _question = null;
    _signal({'k': q.$2 == 'e' ? 'ae' : 'at', 'from': _mySeat, 'to': q.$1, 'y': yes});
  }

  void _ask(String k) {
    final me = _mySeat;
    if (me < 0) return;
    _asked.add('${_g!.handNo}:$me:$k');
    _signal({'k': k == 'e' ? 'qe' : 'qt', 'from': me, 'to': _partner(me)});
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
    if (_host && d['ev'] == 'sig') {
      if (!_seenSig.contains('${d['id']}')) _room?.send(Map<String, dynamic>.from(d)); // reenviar a los demás
      _onSignal(d);
      return;
    }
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
    if (d['ev'] == 'sig') {
      _onSignal(d);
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
        if (moves.isEmpty) dealFromScratch(_g!.players);
      }
      if (!grew) _dealAnim();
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
          IconButton(
            iconSize: 28,
            tooltip: 'Voces',
            onPressed: () async {
              await TrucoVoz.instance.setEnabled(!TrucoVoz.instance.enabled);
              setState(() {});
            },
            icon: Icon(TrucoVoz.instance.enabled ? Icons.record_voice_over_rounded : Icons.voice_over_off_rounded),
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: Stack(key: flightRootKey, children: [
        const Positioned.fill(child: FeltMat()),
        SafeArea(child: g == null ? (_host ? _setup() : _waiting()) : _playing(g)),
        ...flightLayer((c, s, v) => s == _mySeat && v > .55 ? SpanishCard(id: c, up: true, w: 64) : SpanishCard(id: 0, up: false, w: s == _mySeat ? 64 : 40)),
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

  /// Lo que la compu recuerda de mí (en normal y difícil lo usa para decidir).
  Widget _knownPanel() {
    final v = _known ?? List.filled(6, 0);
    final empty = v.every((x) => x == 0);
    String pct(int lies, int seen) => '${((lies + 1) / (seen + 4) * 100).round()}%';
    Widget row(String icon, String text) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(icon, style: const TextStyle(fontSize: 16)),
            const SizedBox(width: 8),
            Expanded(child: Text(text, style: const TextStyle(color: Colors.white, fontSize: 13.5, height: 1.3))),
          ]),
        );
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: .35),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white24),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (empty)
          row('🤔', 'Todavía no te conoce. Jugá unas manos y va a aprender si mentís o si cantás solo cuando tenés.')
        else ...[
          row('🃏', 'Truco: mentiste en ${v[1]} de ${v[0]} cantos que se vieron. Cree que mentís el ${pct(v[1], v[0])} de las veces.'),
          row('🎯', 'Envido: mentiste en ${v[3]} de ${v[2]}. Cree que mentís el ${pct(v[3], v[2])} de las veces.'),
          row('🏳️', 'Dijiste «no quiero» ${v[5]} de ${v[4]} veces que te cantaron.'),
        ],
        if (!empty)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: _forget,
              icon: const Icon(Icons.delete_outline_rounded, color: Color(0xFFFCA5A5), size: 20),
              label: const Text('Que se olvide de mí', style: TextStyle(color: Color(0xFFFCA5A5), fontWeight: FontWeight.w800)),
            ),
          ),
      ]),
    );
  }

  Future<void> _forget() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('¿Borrar lo que sabe de vos?'),
        content: const Text('La compu va a olvidar si mentís o no y empieza a conocerte de cero.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Borrar')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      final p = await SharedPreferences.getInstance();
      await p.remove('truco_perfil');
    } catch (_) {}
    if (mounted) setState(() => _known = List.filled(6, 0));
  }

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
        _lbl('ESTILO DE LA COMPU'),
        _chips(const [(0, '😇 Prudente'), (1, '🃏 Normal'), (2, '🤥 Mentirosa')], _style, (v) => _style = v),
        _lbl('LO QUE LA COMPU SABE DE VOS'),
        _knownPanel(),
      ],
      _lbl('SE JUEGA A'),
      _chips(const [(15, '15 (sin buenas)'), (30, '30 (malas y buenas)')], _target, (v) => _target = v),
      _lbl('FLOR'),
      _chips(const [(0, 'Sin flor'), (1, 'Con flor')], _flor ? 1 : 0, (v) => _flor = v == 1),
      _lbl('TIEMPO POR JUGADA'),
      _chips(const [(0, 'Sin límite'), (15, '⏱ 15 s'), (30, '⏱ 30 s'), (60, '⏱ 1 min')], _clockSec, (v) => _clockSec = v),
      const SizedBox(height: 22),
      if (_saved != null) ...[
        NeonButton(label: 'Seguir la partida guardada', icon: Icons.restore_rounded, color: const Color(0xFF38BDF8), onTap: _resume, height: 56),
        const SizedBox(height: 10),
      ],
      NeonButton(label: '¡A JUGAR!', icon: Icons.play_arrow_rounded, color: _gold, onTap: _start, height: 62, loud: true),
    ]);
  }

  /// Posición de cada asiento visto desde el mío (yo abajo).
  Alignment _spot(Truco g, int s) {
    final rel = (s - max<int>(0, _mySeat) + g.players) % g.players;
    if (g.players == 2) return rel == 0 ? const Alignment(0, 1) : const Alignment(0, -1);
    return const [Alignment(0, 1), Alignment(1, 0), Alignment(0, -1), Alignment(-1, 0)][rel];
  }

  /// Quién tiene flor en esta mano (con flor, no hay envido).
  List<int> _florSeats(Truco g) => g.flor && g.firstTrick ? [for (var s = 0; s < g.players; s++) if (Truco.hasFlor(g.allCards(s))) s] : const [];

  /// Al repartir: el que tiene flor la canta (en voz alta y en un globo).
  void _announceFlor(Truco g) {
    final fs = _florSeats(g);
    for (var k = 0; k < fs.length; k++) {
      final s = fs[k];
      final t = _seats[s] == _cpu ? TrucoDichos.pick('flor', TrucoDichos.flor) : '¡Flor!';
      Future.delayed(Duration(milliseconds: 1500 + k * 1300), () {
        if (!mounted || _g != g) return;
        setState(() => _say(s, t));
        TrucoVoz.instance.say(t, level: 2);
      });
    }
  }

  /// Aviso cuando no se puede cantar envido porque hubo flor.
  Widget _florNote(Truco g) {
    final fs = _florSeats(g);
    if (fs.isEmpty) return const SizedBox.shrink();
    final names = fs.map(_name).join(' y ');
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Text('🌸 $names ${fs.length > 1 ? 'tienen' : 'tiene'} flor: en esta mano no hay envido',
          textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFFF9A8D4), fontWeight: FontWeight.w800, fontSize: 12.5)),
    );
  }

  /// Cómo te ve la compu: qué tan seguido cree que mentís (con lo de antes y lo de esta partida).
  Widget _readChip(Truco g, int me) {
    final t = (g.lieRate(me) * 100).round(), e = (g.lieRate(me, envido: true) * 100).round();
    final face = t >= 40 ? '🤥' : (t <= 15 ? '😇' : '🤔');
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(color: Colors.black.withValues(alpha: .5), borderRadius: BorderRadius.circular(12), border: Border.all(color: Colors.white24)),
      child: Text('$face La compu cree que mentís: truco $t% · envido $e%', style: const TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.w700)),
    );
  }

  Widget _playing(Truco g) {
    final me = _mySeat;
    return Column(children: [
      _scoreboard(g),
      Expanded(
        child: Stack(children: [
          Positioned.fill(child: LayoutBuilder(builder: (context, box) => _table(g, box.maxWidth, box.maxHeight))),
          if (me >= 0 && _level > 0 && _seats.contains(_cpu)) Positioned(left: 8, bottom: 2, child: IgnorePointer(child: _readChip(g, me))),
        ]),
      ),
      if (me >= 0) _myHand(g, me),
      _actions(g, me),
    ]);
  }

  Widget _scoreboard(Truco g) {
    Widget side(int t) => Expanded(
          child: Column(children: [
            Text(_teamName(t), style: TextStyle(color: _teamCols[t == _myTeam ? 0 : 1], fontWeight: FontWeight.w900)),
            const SizedBox(height: 2),
            FittedBox(child: Palitos(points: g.score[t], target: g.target, size: 38, twoRows: true)),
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
    final children = <Widget>[
      // de acá salen las cartas al repartir
      Align(alignment: Alignment.center, child: SizedBox(key: _deckKey, width: 2, height: 2)),
    ];
    for (var s = 0; s < g.players; s++) {
      final a = _spot(g, s);
      final me = s == _mySeat;
      final turn = !g.handOver && g.actor == s;
      // nombre y cartas en la mano (los demás, boca abajo)
      if (!me) {
        children.add(Align(
          key: ValueKey('rival$s'),
          alignment: a,
          child: Padding(
            key: _seatKeys[s] ??= GlobalKey(),
            padding: const EdgeInsets.all(4),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Row(mainAxisSize: MainAxisSize.min, children: [
                for (var k = 0; k < g.hands[s].where((c) => !inFlight.contains(c)).length; k++) Padding(padding: const EdgeInsets.symmetric(horizontal: 1), child: SpanishCard(id: 0, up: false, w: 22)),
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
      final cx = w / 2 + a.x * w * (g.players == 2 ? .0 : .17), cy = h / 2 + a.y * h * (g.players == 4 ? .13 : .2);
      for (var k = 0; k < played.length; k++) {
        final won = k < g.trickWinner.length && g.trickWinner[k] == s % 2 && g.tricks[k].map((e) => Truco.power(e.$2)).reduce(max<int>) == Truco.power(played[k]);
        final dx = (k - (played.length - 1) / 2) * cw * .62;
        final pos = Offset(cx + (a.y != 0 ? dx : 0) + toward.dx * 6, cy + (a.x != 0 ? dx * 1.2 : 0) + toward.dy * 6);
        children.add(Positioned(
          key: ValueKey('pc${g.handNo}_${s}_$k'),
          left: pos.dx - cw / 2,
          top: pos.dy - cw * .78,
          child: TweenAnimationBuilder<double>(
            key: ValueKey('p${g.handNo}_$s$k'),
            tween: Tween(begin: 0, end: 1),
            duration: const Duration(milliseconds: 820),
            curve: Curves.easeOutCubic,
            builder: (_, v, c) {
              // sale de la mano del jugador, sube un poco, gira y se apoya en la mesa
              final lift = sin(v * pi) * 26;
              return Transform.translate(
                offset: Offset(a.x * w * .42 * (1 - v), a.y * h * .5 * (1 - v) - lift),
                child: Transform.rotate(
                  angle: (1 - v) * (a.x == 0 ? .9 : 1.6) * (s.isEven ? 1 : -1) + (k - 1) * .05,
                  child: Transform.scale(scale: 1 + .35 * (1 - v) + .08 * sin(v * pi), child: c),
                ),
              );
            },
            child: SpanishCard(id: played[k], up: true, w: cw, selected: won),
          ),
        ));
      }
    }
    // globo de lo que se cantó
    if (_tick - _bubbleAt < 14 && _bubbleSeat >= 0 && _bubbleSeat < g.players) {
      final a = _spot(g, _bubbleSeat);
      children.add(Align(
        key: const ValueKey('bubble'),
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
            constraints: const BoxConstraints(maxWidth: 240),
            child: Text(_bubble, textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFF7F1D1D), fontWeight: FontWeight.w900, fontSize: 17)),
          ),
        ),
      ));
    }
    // señas de la pareja (solo las vemos nosotros)
    if (_tick - _teamBubbleAt < 14 && _teamBubbleSeat >= 0 && _teamBubbleSeat < g.players) {
      final a = _spot(g, _teamBubbleSeat);
      children.add(Align(
        key: const ValueKey('teamBubble'),
        alignment: Alignment(a.x * .6, a.y * .3 + (a.y > 0 ? .55 : .15)),
        child: TweenAnimationBuilder<double>(
          key: ValueKey('tb$_teamBubbleAt'),
          tween: Tween(begin: 0, end: 1),
          duration: const Duration(milliseconds: 500),
          curve: Curves.easeOutBack,
          builder: (_, v, c) => Opacity(opacity: v.clamp(0, 1), child: Transform.scale(scale: .6 + .4 * v, child: c)),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: BoxDecoration(
              color: const Color(0xE60B1730),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: _teamCols[0], width: 1.6),
              boxShadow: [BoxShadow(color: _teamCols[0].withValues(alpha: .5), blurRadius: 12)],
            ),
            child: Text(_teamBubble, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 14)),
          ),
        ),
      ));
    }
    // cómo salió el envido: los tantos de cada uno y quién se llevó los puntos
    if (_tick >= _envTick && _tick - _envTick < 18 && g.envAt >= 0) children.add(Align(key: const ValueKey('envPanel'), alignment: const Alignment(0, -.15), child: _envPanel(g)));
    // resultado de la mano
    if (g.handOver) {
      children.add(Align(
        key: const ValueKey('handResult'),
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
            for (final e in g.events.where((e) => e.contains('Flor')).take(2))
              Text(_fix(e), textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 12)),
            // el que ganó el envido muestra sus cartas
            if (g.envWinner >= 0) ...[
              const SizedBox(height: 8),
              Text('${_name(g.envWinner)} muestra su envido: ${g.envValues[g.envWinner]}',
                  style: TextStyle(color: _teamCols[g.envWinner % 2 == _myTeam ? 0 : 1], fontWeight: FontWeight.w900, fontSize: 14)),
              const SizedBox(height: 6),
              Row(mainAxisSize: MainAxisSize.min, children: [
                for (final (i, c) in Truco.envidoCards(g.allCards(g.envWinner)).indexed)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: TweenAnimationBuilder<double>(
                      key: ValueKey('ec${g.handNo}_$c'),
                      tween: Tween(begin: 0, end: 1),
                      duration: Duration(milliseconds: 700 + i * 250),
                      curve: Curves.easeOutBack,
                      builder: (_, v, ch) => Transform(
                        alignment: Alignment.center,
                        transform: Matrix4.identity()
                          ..setEntry(3, 2, .002)
                          ..rotateY((1 - v) * pi),
                        child: v < .5 ? const SpanishCard(id: 0, up: false, w: 54) : ch,
                      ),
                      child: SpanishCard(id: c, up: true, w: 54, selected: true),
                    ),
                  ),
              ]),
            ],
          ]),
        ),
      ));
    }
    return Stack(clipBehavior: Clip.none, children: children);
  }

  Widget _envPanel(Truco g) {
    final rejected = g.envWinner < 0;
    final mine = g.envTeamWon == _myTeam;
    final col = mine ? _teamCols[0] : _teamCols[1];
    // orden de la ronda, desde la mano
    final order = [for (var k = 0; k < g.players; k++) (g.mano + k) % g.players];
    return TweenAnimationBuilder<double>(
      key: ValueKey('env$_envTick'),
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 600),
      curve: Curves.easeOutBack,
      builder: (_, v, c) => Opacity(opacity: v.clamp(0, 1), child: Transform.scale(scale: .7 + .3 * v, child: c)),
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 18),
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
        decoration: BoxDecoration(
          color: const Color(0xF00B1020),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: col, width: 2),
          boxShadow: [BoxShadow(color: col.withValues(alpha: .55), blurRadius: 22)],
        ),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('ENVIDO', style: TextStyle(color: col, fontWeight: FontWeight.w900, letterSpacing: 4, fontSize: 13)),
          const SizedBox(height: 6),
          if (rejected)
            Text('No quisieron', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 16))
          else
            for (final s in order)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 1.5),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  SizedBox(
                    width: 120,
                    child: Text(_name(s), style: TextStyle(color: _teamCols[s % 2 == _myTeam ? 0 : 1], fontWeight: s == g.envWinner ? FontWeight.w900 : FontWeight.w600, fontSize: 15)),
                  ),
                  Text('${g.envValues[s]}', style: TextStyle(color: Colors.white, fontWeight: s == g.envWinner ? FontWeight.w900 : FontWeight.w500, fontSize: s == g.envWinner ? 22 : 16)),
                  SizedBox(width: 30, child: s == g.envWinner ? const Text(' 👑', style: TextStyle(fontSize: 18)) : null),
                ]),
              ),
          const SizedBox(height: 6),
          Text(
            rejected ? '+${g.envPts} para ${_teamName(g.envTeamWon)}' : 'Gana ${_name(g.envWinner)} con ${g.envValues[g.envWinner]} · +${g.envPts} para ${_teamName(g.envTeamWon)}',
            textAlign: TextAlign.center,
            style: const TextStyle(color: Color(0xFFFDE68A), fontWeight: FontWeight.w900, fontSize: 16),
          ),
        ]),
      ),
    );
  }

  /// (índice, carta, cuántas) para dibujar la mano en abanico.
  List<(int, int, int)> _fan(List<int> cards) => [for (var k = 0; k < cards.length; k++) (k, cards[k], cards.length)];

  Widget _myHand(Truco g, int me) {
    final canPlay = g.canPlay(me);
    return SizedBox(
      key: _handKey,
      height: 142,
      child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        // en abanico, como se tienen en la mano
        for (final (k, c, n) in _fan(g.hands[me].where((c) => !inFlight.contains(c)).toList()))
          Transform.translate(
            key: ValueKey('fan$c'),
          offset: Offset(-(k - (n - 1) / 2) * 14, ((k - (n - 1) / 2).abs()) * 7),
          child: Transform.rotate(
            angle: (k - (n - 1) / 2) * .1,
            origin: const Offset(0, 170),
            child: SwipeCard(
            key: ValueKey('sw$c'),
            enabled: canPlay,
            onPlay: () => _act([0, c]),
            onTap: canPlay ? () => _act([0, c]) : null,
            child: Padding(
              padding: EdgeInsets.only(left: 5, right: 5, top: canPlay ? 0 : 16),
              child: SpanishCard(id: c, up: true, w: 80, dim: !canPlay && !g.handOver),
            ),
          ),
          ),
          ),
      ]),
    );
  }

  Widget _actions(Truco g, int me) {
    Widget btn(String label, Color color, VoidCallback? onTap, {Color fg = Colors.white, IconData? icon}) => Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 3),
            child: NeonButton(label: label, color: color, onTap: onTap, icon: icon, loud: color == _gold, height: 54),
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
    // preguntarle al compañero (de a 4); también mientras nos cantan algo
    final canAskE = g.players == 4 && g.firstTrick && !g.envDone && !_asked.contains('${g.handNo}:$me:e');
    final canAskT = g.players == 4 && (g.trucoLevel < 4 || g.pending >= Truco.truco) && !_asked.contains('${g.handNo}:$me:t');
    final askRow = g.players == 4
        ? Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(children: [
              btn('¿Envido?', const Color(0xFF0EA5E9), canAskE ? () => _ask('e') : null, icon: Icons.handshake_rounded),
              btn('¿Truco?', const Color(0xFF0EA5E9), canAskT ? () => _ask('t') : null, icon: Icons.handshake_rounded),
            ]),
          )
        : const SizedBox.shrink();
    // mi compañero me pregunta (solo lo vemos nosotros)
    final q = _question;
    if (q != null && !responding) {
      final env = Truco.envidoOf(g.allCards(me));
      return Padding(
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 14),
        child: Container(
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
          decoration: BoxDecoration(
            color: const Color(0xE60B1730),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: _teamCols[0], width: 1.6),
            boxShadow: [BoxShadow(color: _teamCols[0].withValues(alpha: .4), blurRadius: 14)],
          ),
          child: Column(children: [
            Text('🤝 ${_name(q.$1)} te pregunta: ${q.$2 == 'e' ? '¿tenés envido?' : '¿tenés para el truco?'}',
                textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 15)),
            if (q.$2 == 'e') Text('(tenés $env)', style: const TextStyle(color: Colors.white60, fontSize: 12)),
            const SizedBox(height: 6),
            Row(children: [
              btn('Sí', const Color(0xFF16A34A), () => _answer(true), icon: Icons.thumb_up_rounded),
              btn('No', const Color(0xFFDC2626), () => _answer(false), icon: Icons.thumb_down_rounded),
            ]),
          ]),
        ),
      );
    }
    // duelo de flor: las dos parejas tienen flor
    if (g.florPending != 0) {
      final fo = g.florOptions(me);
      final title = switch (g.florPending) {
        1 => '🌸 ${_name(g.florFirst)} tiene flor y ${g.florResponder == me ? 'vos también' : '${_name(g.florResponder)} también'}',
        7 => '🌸 ${_name(g.florFrom)} cantó contraflor',
        _ => '🌸 ${_name(g.florFrom)} cantó contraflor al resto',
      };
      return Padding(
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 14),
        child: Column(children: [
          Text(title, textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFFF9A8D4), fontWeight: FontWeight.w900)),
          if (fo.isNotEmpty) Text('Tu flor: ${g.florValue(me)}', style: const TextStyle(color: Colors.white70, fontSize: 12)),
          const SizedBox(height: 4),
          if (fo.isEmpty)
            Text('Esperando a ${_name(g.florResponder)}…', style: const TextStyle(color: Colors.white70))
          else
            Row(children: [
              for (final o in fo)
                btn(
                  const ['Me achico', 'Contraflor', 'Al resto', 'Quiero', 'No quiero'][o],
                  switch (o) {
                    Truco.florQuiero => const Color(0xFF16A34A),
                    Truco.florNoQuiero || Truco.florAchico => const Color(0xFFDC2626),
                    Truco.florContra => const Color(0xFFDB2777),
                    _ => _gold,
                  },
                  () => _act([6, o]),
                  fg: o == Truco.florResto ? Colors.black : Colors.white,
                ),
            ]),
        ]),
      );
    }
    if (responding) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 14),
        child: Column(children: [
          Text('${_name(g.pendingFrom)} cantó ${Truco.callNames[g.pending]}', style: const TextStyle(color: Color(0xFFFDE68A), fontWeight: FontWeight.w900)),
          const SizedBox(height: 4),
          _florNote(g),
          askRow,
          Row(children: [
            btn('Quiero', const Color(0xFF16A34A), () => _act([2]), icon: Icons.check_rounded),
            btn('No quiero', const Color(0xFFDC2626), () => _act([3]), icon: Icons.close_rounded),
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
        _florNote(g),
        askRow,
        Row(children: [
          btn('Envido', const Color(0xFF3B82F6), envOpts.isNotEmpty ? () => _envidoSheet(envOpts) : null, icon: Icons.record_voice_over_rounded),
          btn(tr > 0 ? Truco.callNames[tr] : 'Truco', _gold, tr > 0 ? () => _act([1, tr]) : null, fg: Colors.black, icon: Icons.flash_on_rounded),
          btn('Al mazo', const Color(0xFF64748B), myTurn ? () => _act([4]) : null, icon: Icons.flag_rounded),
        ]),
      ]),
    );
  }

  Future<void> _envidoSheet(List<int> opts) async {
    final pick = await showModalBottomSheet<int>(
      context: context,
      backgroundColor: const Color(0xF00B1020),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 26),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('Tenés ${Truco.envidoOf(_g!.allCards(_mySeat))} de envido', style: const TextStyle(color: Color(0xFFFDE68A), fontSize: 20, fontWeight: FontWeight.w900)),
          const SizedBox(height: 12),
          for (final o in opts)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: NeonButton(label: Truco.callNames[o], icon: Icons.record_voice_over_rounded, color: const Color(0xFF3B82F6), onTap: () => Navigator.pop(ctx, o), height: 58),
            ),
        ]),
      ),
    );
    if (pick != null) _act([1, pick]);
  }
}
