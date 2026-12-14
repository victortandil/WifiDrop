import 'dart:async';
import 'dart:math';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'game_fx.dart';
import 'game_page.dart';
import 'games.dart';
import 'live_room.dart';
import 'main.dart';
import 'trivia_bank.dart';

extension on TCat {
  Color get col => Color(color);
}

const _bg = [Color(0xFF12052E), Color(0xFF4C1D95), Color(0xFF0E7490)];
const _optColors = [Color(0xFFEF4444), Color(0xFF3B82F6), Color(0xFFF59E0B), Color(0xFF22C55E)];
// un color bien distinto por jugador (hasta 8)
const _playerColors = [
  Color(0xFFFDE047), Color(0xFF4ADE80), Color(0xFFF472B6), Color(0xFF67E8F9),
  Color(0xFFFB923C), Color(0xFFC4B5FD), Color(0xFFF8FAFC), Color(0xFFA3E635),
];
const _optIcons = [Icons.change_history_rounded, Icons.diamond_rounded, Icons.circle, Icons.square_rounded];

/// Sabelotodo: preguntas y respuestas de 38 categorías, solo o de 2 a 8 en vivo.
/// Puntos según la dificultad, cuántos acertaron (menos aciertos, más puntos) y la rapidez.
class TriviaPage extends StatefulWidget {
  final String peerId, mid;
  final bool solo;
  const TriviaPage({super.key, required this.peerId, required this.mid, this.solo = false});

  /// Pruebas: '', 'setup', 'question', 'reveal', 'end'.
  static String demo = '';

  @override
  State<TriviaPage> createState() => _TriviaPageState();
}

class _TriviaPageState extends State<TriviaPage> with WidgetsBindingObserver {
  final _audio = GameAudio.instance;
  final _rnd = Random();
  LiveRoom? _room;
  StreamSubscription? _sub;
  Timer? _timer;
  int _tick = 0;

  // ajustes (anfitrión o solo)
  final Set<String> _chosen = {};
  int _rounds = 10;
  String _mode = 'normal'; // normal · rayo (10 s) · supervivencia (si fallás, quedás afuera)
  double _secs = 20;
  bool get _sudden => _mode == 'supervivencia';
  final Set<String> _out = {}; // eliminados (supervivencia)
  final Map<String, int> _outAt = {};
  int _best = 0; // mejor racha en supervivencia solo
  bool _newBest = false;
  int _run = 0; // aciertos seguidos míos (racha)
  int _runShow = 0; // para animar el cartel de racha
  int _level = 0; // 0 mezclado · 1 media y difícil · 2 solo difícil
  // comodines: cada uno una vez por partida
  final Set<String> _myLL = {}; // los que ya usé: 5050 · time · x2
  final Set<int> _hidden = {}; // opciones escondidas por mi 50/50
  bool _myX2 = false;
  double _extra = 0; // segundos agregados a esta pregunta (comodín de tiempo)
  final Set<String> _x2 = {}; // quiénes juegan doble en esta pregunta
  final Map<String, Set<String>> _llBy = {}; // anfitrión: comodines usados por jugador
  double get _qSecs => _secs + _extra;

  // estado del juego (el anfitrión lo arma; los invitados lo reciben)
  String _phase = 'setup'; // setup · wait · spin · question · reveal · end
  List<TQ> _qs = []; // sólo el anfitrión sabe las respuestas
  int _i = 0, _n = 10;
  TQ? _q; // la pregunta actual (para el invitado, sin la respuesta)
  int _correct = -1;
  double _left = 20;
  DateTime _phaseAt = DateTime.now();
  final Map<String, (int, double)> _answers = {}; // jugador → (opción, segundos que tardó)
  final Map<String, int> _total = {}, _last = {};
  final Set<String> _answered = {};
  int? _myPick;
  double _myTime = 0;
  int _confetti = 0;

  String get _me => appState.me.id;
  bool get _host => widget.solo || TriviaPage.demo.isNotEmpty || (_room?.isHost ?? true);
  List<String> get _players => TriviaPage.demo.isNotEmpty && TriviaPage.demo != 'setup' ? [_me, 'pc1', 'pc2'] : (widget.solo || _room == null ? [_me] : _room!.players);
  String _name(String id) => id == _me ? 'Vos' : (TriviaPage.demo.isNotEmpty ? (id == 'pc1' ? 'Victor' : 'Ana') : (_room?.name(id) ?? 'Jugador'));
  Color _color(String id) => _playerColors[max(0, _players.indexOf(id)) % _playerColors.length];

  Game? get _game {
    final m = appState.chats[widget.peerId]?.where((x) => x.id == widget.mid).firstOrNull;
    return m?.game == null ? null : Game.fromJson(m!.game!);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _audio.load().then((_) {
      if (mounted) setState(() {});
    });
    _audio.startMusic();
    _loadSeen();
    if (TriviaPage.demo.isNotEmpty) {
      _demo();
      return;
    }
    if (!widget.solo) {
      final g = _game;
      if (g != null) {
        _room = LiveRoom.of(g, widget.mid, _me)..start();
        _sub = _room!.stream.listen(_onLive);
        if (!_room!.isHost) _phase = 'wait';
        if (g.over) _phase = 'end';
      }
    }
    _timer = Timer.periodic(const Duration(milliseconds: 100), (_) => _loop());
  }

  void _demo() {
    _room = null;
    final q = TQ('capitales', '¿Cuál es la capital de Australia?', ['Sídney', 'Canberra', 'Melbourne', 'Perth'], 1, 2);
    _q = q;
    _n = 10;
    _i = 3;
    _left = 12;
    for (final p in ['pc1', 'pc2']) {
      _total[p] = 0;
    }
    _total[_me] = 1240;
    _total['pc1'] = 980;
    _total['pc2'] = 1460;
    switch (TriviaPage.demo) {
      case 'question':
        _phase = 'question';
        _myPick = 1;
        _answered.addAll([_me, 'pc2']);
      case 'reveal':
        _phase = 'reveal';
        _correct = 1;
        _myPick = 1;
        _answers.addAll({_me: (1, 4.2), 'pc1': (0, 9.0), 'pc2': (2, 6.5)});
        _last.addAll({_me: 470, 'pc1': 0, 'pc2': 0});
        _run = 4;
      case 'end':
        _phase = 'end';
      case 'spin':
        _phase = 'spin';
        _phaseAt = DateTime.now().subtract(const Duration(seconds: 3));
      case 'sudden':
        _phase = 'question';
        _mode = 'supervivencia';
        _secs = 20;
        _out.add('pc1');
        _outAt['pc1'] = 1;
        _answered.add('pc2');
      default:
        _phase = 'setup';
    }
  }

  List<String> get _demoPlayers => _players;

  @override
  void dispose() {
    _timer?.cancel();
    _sub?.cancel();
    _room?.dispose();
    WidgetsBinding.instance.removeObserver(this);
    _audio.stopMusic();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) {
      _audio.resumeMusic();
    } else if (s == AppLifecycleState.paused || s == AppLifecycleState.hidden) {
      _audio.pauseMusic();
    }
  }

  double get _since => DateTime.now().difference(_phaseAt).inMilliseconds / 1000;

  void _go(String phase) {
    if (phase == 'spin') _lastSeg = -1;
    _phase = phase;
    _phaseAt = DateTime.now();
  }

  // ---------------- anfitrión ----------------
  void _start() {
    _secs = _mode == 'rayo' ? 10 : 20;
    _qs = TriviaBank.pick(_chosen, _sudden ? 500 : _rounds, _rnd, minD: _level + 1);
    _saveSeen();
    _llBy.clear();
    _myLL.clear();
    _run = 0;
    if (_qs.isEmpty) return;
    _out.clear();
    _outAt.clear();
    _newBest = false;
    _n = _qs.length;
    _i = -1;
    _total
      ..clear()
      ..addAll({for (final p in _players) p: 0});
    _nextQuestion();
  }

  void _nextQuestion() {
    _i++;
    if (_i >= _n) {
      _finish();
      return;
    }
    _q = _qs[_i];
    _extra = 0;
    _x2.clear();
    _hidden.clear();
    _myX2 = false;
    _correct = -1;
    _answers.clear();
    _answered.clear();
    _last.clear();
    _myPick = null;
    _go('spin');
    _send();
  }

  /// Jugadores que cuentan (los que no dan señales hace rato, no se esperan).
  List<String> get _active => [for (final p in _players) if (!_out.contains(p) && (p == _me || (_room?.silence(p) ?? 0) < 15)) p];

  List<String> get _alive => [for (final p in _players) if (!_out.contains(p)) p];

  void _reveal() {
    final q = _qs[_i];
    _correct = q.c;
    final active = _active;
    final right = [for (final e in _answers.entries) if (e.value.$1 == q.c) e.key];
    for (final p in _players) {
      final a = _answers[p];
      if (a == null || a.$1 != q.c) {
        _last[p] = 0;
        continue;
      }
      // dificultad × (menos aciertos, más puntos) × rapidez
      final base = q.d * 100;
      final rarity = active.length > 1 ? 1 + (active.length - right.length) / active.length : 1.0;
      final speed = 1 + .2 * max(0, (_qSecs - a.$2) / _qSecs);
      final pts = (base * rarity * speed * (_x2.contains(p) ? 2 : 1) / 10).round() * 10;
      _last[p] = pts;
      _total[p] = (_total[p] ?? 0) + pts;
    }
    if (_sudden) {
      // los que fallan quedan afuera; si fallan todos los que quedan (y son varios), nadie sale
      final alive = _alive;
      final failed = [for (final p in alive) if (_answers[p]?.$1 != q.c) p];
      if (!(failed.length == alive.length && alive.length > 1)) {
        for (final p in failed) {
          _out.add(p);
          _outAt[p] = _i;
        }
      }
    }
    _go('reveal');
    _revealFx();
    _send();
  }

  void _finish() {
    if (_sudden && _players.length == 1) _saveBest(_streak);
    _go('end');
    _endFx();
    _send();
    if (_room != null) {
      final rank = _ranking();
      final tie = rank.length > 1 &&
          (_sudden ? (_outAt[rank[0].$1] ?? -1) == (_outAt[rank[1].$1] ?? -1) && rank[0].$2 == rank[1].$2 : rank[0].$2 == rank[1].$2);
      _room!.record(tie ? 'empate' : rank.first.$1, {for (final (p, s) in rank) p: s});
    }
  }

  static bool _seenLoaded = false;

  /// Preguntas ya vistas en este aparato, para no repetir entre partidas.
  Future<void> _loadSeen() async {
    if (_seenLoaded) return;
    try {
      final p = await SharedPreferences.getInstance();
      TriviaBank.seen.addAll(p.getStringList('quiz_seen') ?? const []);
      _seenLoaded = true;
    } catch (_) {}
  }

  Future<void> _saveSeen() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setStringList('quiz_seen', TriviaBank.seen.toList());
    } catch (_) {}
  }

  /// Supervivencia solo: guarda la mejor racha.
  Future<void> _saveBest(int streak) async {
    try {
      final p = await SharedPreferences.getInstance();
      _best = p.getInt('quiz_best') ?? 0;
      if (streak > _best) {
        _best = streak;
        _newBest = true;
        await p.setInt('quiz_best', streak);
      }
      if (mounted) setState(() {});
    } catch (_) {}
  }

  /// Aciertos seguidos antes de quedar afuera (supervivencia).
  int get _streak => _out.contains(_me) ? (_outAt[_me] ?? 0) : max(0, _i);

  // ---------------- todos ----------------
  void _loop() {
    if (!mounted) return;
    _tick++;
    if (_phase == 'spin') {
      final seg = (_wheelAngle(_since) / (2 * pi / 8)).floor();
      if (seg != _lastSeg && _since < _spinTime) {
        _lastSeg = seg;
        _audio.play('tap', volume: .22);
      }
      if (_since >= _spinTime && _lastSeg != -99) {
        _lastSeg = -99;
        _audio.play('coin', volume: .5);
      }
      if (_since > _spinTime + .9 && _host) {
        _go('question');
        _audio.play('start', volume: .6);
        _send();
      }
    }
    if (_phase == 'question') {
      _left = max(0, _qSecs - _since);
      if (_host) {
        if (_myPick != null) _answers[_me] = (_myPick!, _myTime);
        _answered
          ..clear()
          ..addAll(_answers.keys);
        if (_left <= 0 || _active.every((p) => _answers.containsKey(p))) _reveal();
      } else if (_myPick != null && !_answered.contains(_me) && _tick % 6 == 0) {
        _room?.sendHost({'ev': 'qa', 'i': _i, 'o': _myPick, 't': _myTime});
      }
      if (_left <= 5 && _left > 0 && _tick % 10 == 0) _audio.play('tap', volume: .3);
    }
    if (_phase == 'reveal' && _host && _since > (_mode == 'rayo' ? 4.0 : 5.5)) {
      final alive = _alive.length;
      if (_sudden && (alive == 0 || (alive == 1 && _players.length > 1))) {
        _finish();
      } else {
        _nextQuestion();
      }
    }
    if (_room != null && _host && _tick % 7 == 0) _send();
    if (_room != null && !_host && _tick % 10 == 0) _room!.sendHost({'ev': 'hi'});
    // el anfitrión se fue: cerrar con lo que hay
    if (_room != null && !_host && _phase != 'end' && _phase != 'wait' && _room!.silence(_room!.host) > 20) {
      _go('end');
      _endFx();
    }
    setState(() {});
  }

  void _pick(int o) {
    if (_phase != 'question' || _myPick != null || _out.contains(_me) || _hidden.contains(o)) return;
    HapticFeedback.mediumImpact();
    _audio.play('place', volume: .6);
    setState(() {
      _myPick = o;
      _myTime = _qSecs - _left;
    });
    if (!_host) _room?.sendHost({'ev': 'qa', 'i': _i, 'o': o, 't': _myTime});
  }

  /// Anfitrión: registra el comodín de un jugador (una vez por partida cada uno).
  void _applyLL(String who, String k) {
    final used = _llBy.putIfAbsent(who, () => {});
    if (!used.add(k)) return;
    if (k == 'time') _extra += 10;
    if (k == 'x2') _x2.add(who);
    _send();
  }

  void _useLL(String k) {
    if (_phase != 'question' || _myPick != null || _myLL.contains(k) || _out.contains(_me) || _q == null) return;
    HapticFeedback.mediumImpact();
    _audio.play('powerup', volume: .7);
    setState(() {
      _myLL.add(k);
      if (k == '5050') {
        final h = _q!.h.isNotEmpty ? _q!.h : ([0, 1, 2, 3]..remove(_correct >= 0 ? _correct : 0)).take(2).toList();
        _hidden.addAll(h);
      }
      if (k == 'x2') _myX2 = true;
    });
    if (_host) {
      _applyLL(_me, k);
    } else {
      // se reenvía un par de veces por si se pierde
      for (final ms in const [0, 400, 1200]) {
        Future.delayed(Duration(milliseconds: ms), () => _room?.sendHost({'ev': 'll', 'k': k, 'i': _i}));
      }
    }
  }

  void _revealFx() {
    if (_myPick != _correct) _run = 0;
    if (_myPick == null) {
      _audio.play('bad', volume: .6);
    } else if (_myPick == _correct) {
      _run++;
      if (_run >= 3) {
        // racha: sonido especial que sube con la racha
        _audio.play(_run >= 5 ? 'win' : 'crown');
        Future.delayed(const Duration(milliseconds: 450), () => _audio.play('powerup', volume: .8));
        _runShow++;
        HapticFeedback.heavyImpact();
      } else {
        _audio.play('good');
        Future.delayed(const Duration(milliseconds: 500), () => _audio.play('coin'));
      }
      _confetti++;
      return;
    } else {
      _audio.play('bad');
      HapticFeedback.heavyImpact();
    }
  }

  void _endFx() {
    final rank = _ranking();
    final won = rank.isNotEmpty && rank.first.$1 == _me;
    _audio.play(won ? 'win' : 'draw');
    if (won || _players.length == 1) _confetti++;
  }

  Future<void> _send() async {
    final room = _room;
    if (room == null || !room.isHost) return;
    await room.send({
      'ev': 'qz',
      'ph': _phase,
      'i': _i,
      'n': _n,
      if (_q != null && _phase != 'end') 'q': _q!.toPublic(),
      if (_phase == 'reveal') 'c': _correct,
      if (_phase == 'question') 'left': double.parse(_left.toStringAsFixed(1)),
      if (_phase == 'reveal') 'ans': {for (final e in _answers.entries) e.key: [e.value.$1, e.value.$2]},
      'done': _answered.toList(),
      'pts': _last,
      'tot': _total,
      'mode': _mode,
      'xs': _extra,
      'x2': _x2.toList(),
      'secs': _secs,
      'out': _outAt,
    });
  }

  void _onLive((String, Map<String, dynamic>) e) {
    final (src, d) = e;
    if (!mounted) return;
    if (_host) {
      if (d['ev'] == 'll' && _phase == 'question' && d['i'] == _i) {
        _applyLL(src, '${d['k']}');
        return;
      }
      if (d['ev'] == 'qa' && _phase == 'question' && d['i'] == _i && !_answers.containsKey(src)) {
        _answers[src] = ((d['o'] as num).toInt(), (d['t'] as num).toDouble());
        _send();
      }
      return;
    }
    if (d['ev'] != 'qz' || src != _room!.host) return;
    final ph = '${d['ph']}';
    final i = (d['i'] as num).toInt();
    final newQ = i != _i;
    _i = i;
    _n = (d['n'] as num).toInt();
    _mode = '${d['mode'] ?? 'normal'}';
    _extra = (d['xs'] as num?)?.toDouble() ?? 0;
    _x2
      ..clear()
      ..addAll([for (final x in (d['x2'] as List? ?? const [])) '$x']);
    _secs = (d['secs'] as num?)?.toDouble() ?? 20;
    final out = d['out'] as Map? ?? const {};
    _out
      ..clear()
      ..addAll([for (final k in out.keys) '$k']);
    _outAt
      ..clear()
      ..addAll({for (final e in out.entries) '${e.key}': (e.value as num).toInt()});
    if (d['q'] is Map) _q = TQ.fromJson(d['q'] as Map);
    if (newQ) {
      _hidden.clear();
      _myX2 = false;
      if (i == 0) {
        _myLL.clear();
        _run = 0;
      }
      _myPick = null;
      _answers.clear();
      _correct = -1;
    }
    _answered
      ..clear()
      ..addAll([for (final x in (d['done'] as List? ?? const [])) '$x']);
    (d['tot'] as Map? ?? const {}).forEach((k, v) => _total['$k'] = (v as num).toInt());
    _last
      ..clear()
      ..addAll({for (final x in (d['pts'] as Map? ?? const {}).entries) '${x.key}': (x.value as num).toInt()});
    if (ph == 'question' && _phase != 'question') {
      _go('question');
      _audio.play('start', volume: .6);
    }
    if (ph == 'question') {
      // alinear el reloj con el del anfitrión
      final left = (d['left'] as num?)?.toDouble() ?? _qSecs;
      _phaseAt = DateTime.now().subtract(Duration(milliseconds: ((_qSecs - left) * 1000).round()));
    }
    if (ph == 'spin' && _phase != 'spin') _go('spin');
    if (ph == 'reveal' && _phase != 'reveal') {
      _correct = (d['c'] as num).toInt();
      final ans = d['ans'] as Map? ?? const {};
      _answers
        ..clear()
        ..addAll({for (final x in ans.entries) '${x.key}': (((x.value as List)[0] as num).toInt(), ((x.value as List)[1] as num).toDouble())});
      _go('reveal');
      _revealFx();
    }
    if (ph == 'end' && _phase != 'end') {
      _go('end');
      _endFx();
    }
    setState(() {});
  }

  List<(String, int)> _ranking() {
    final ids = _total.isNotEmpty ? _total.keys.toList() : _demoPlayers;
    if (_phase == 'end' && _total.isEmpty) {
      final pts = (_game?.x['pts'] as Map?) ?? const {};
      return [for (final e in pts.entries) ('${e.key}', (e.value as num).toInt())]..sort((a, b) => b.$2.compareTo(a.$2));
    }
    final r = [for (final p in ids) (p, _total[p] ?? 0)];
    if (_sudden) {
      int life(String p) => _out.contains(p) ? (_outAt[p] ?? 0) : 1 << 20;
      return r..sort((a, b) => life(b.$1) != life(a.$1) ? life(b.$1).compareTo(life(a.$1)) : b.$2.compareTo(a.$2));
    }
    return r..sort((a, b) => b.$2.compareTo(a.$2));
  }

  Future<void> _again() async {
    if (widget.solo || _room == null) {
      setState(() => _go('setup'));
      return;
    }
    final res = await createRoom('quiz', _room!.others, rematchOf: widget.mid);
    if (res != null && mounted) openGame(context, res.$2, res.$1, replace: true);
  }

  // ---------------- pantalla ----------------
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBodyBehindAppBar: true,
      backgroundColor: _bg.first,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        foregroundColor: Colors.white,
        elevation: 0,
        title: FittedBox(
          fit: BoxFit.scaleDown,
          child: ShaderMask(
            shaderCallback: (r) => const LinearGradient(colors: [Color(0xFFFDE047), Color(0xFFF472B6), Color(0xFF67E8F9)]).createShader(r),
            child: const Text('SABELOTODO', style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: 3, color: Colors.white)),
          ),
        ),
        actions: [
          IconButton(
            iconSize: 28,
            onPressed: () async {
              await _audio.setMusic(!_audio.music);
              if (mounted) setState(() {});
            },
            icon: Icon(_audio.music ? Icons.music_note_rounded : Icons.music_off_rounded),
          ),
          IconButton(
            iconSize: 28,
            onPressed: () async {
              await _audio.setSounds(!_audio.sounds);
              if (mounted) setState(() {});
            },
            icon: Icon(_audio.sounds ? Icons.volume_up_rounded : Icons.volume_off_rounded),
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: GameBackdrop(
        colors: _q == null || _phase == 'setup' || _phase == 'end' ? _bg : [_bg.first, Color.lerp(TriviaBank.cat(_q!.cat).col, Colors.black, .45)!, _bg.last],
        child: Stack(children: [
          SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 350),
                  transitionBuilder: (c, a) => FadeTransition(opacity: a, child: ScaleTransition(scale: Tween(begin: .96, end: 1.0).animate(a), child: c)),
                  child: KeyedSubtree(
                    key: ValueKey(_phase == 'reveal' ? 'question$_i' : '$_phase$_i'),
                    child: switch (_phase) {
                      'setup' => _setup(),
                      'wait' => _waiting(),
                      'spin' => _spin(),
                      'end' => _end(),
                      _ => _questionView(),
                    },
                  ),
                ),
              ),
            ),
          ),
          Positioned.fill(child: Confetti(shot: _confetti)),
          // cartel de racha
          if (_phase == 'reveal' && _run >= 3 && _myPick != null && _myPick == _correct)
            Positioned(
              top: 110,
              left: 0,
              right: 0,
              child: IgnorePointer(
                child: Center(
                  child: TweenAnimationBuilder<double>(
                    key: ValueKey('run$_runShow'),
                    tween: Tween(begin: 0, end: 1),
                    duration: const Duration(milliseconds: 2200),
                    builder: (context, v, child) {
                      final inn = Curves.elasticOut.transform((v / .35).clamp(0, 1));
                      final out = v < .75 ? 1.0 : 1 - (v - .75) / .25;
                      return Opacity(opacity: out.clamp(0, 1), child: Transform.scale(scale: .3 + .7 * inn, child: Transform.rotate(angle: -.08, child: child)));
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 10),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(colors: [Color(0xFFF59E0B), Color(0xFFDC2626)]),
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(color: Colors.white, width: 3),
                        boxShadow: const [BoxShadow(color: Color(0xAAF97316), blurRadius: 30)],
                      ),
                      child: Text(_run >= 5 ? '🔥 ¡IMPARABLE! ×$_run' : '🔥 ¡RACHA DE $_run!',
                          style: const TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.w900, letterSpacing: 1)),
                    ),
                  ),
                ),
              ),
            ),
        ]),
      ),
    );
  }

  // ---------- armado de la partida ----------
  Widget _setup() {
    final counts = TriviaBank.counts();
    final total = _chosen.isEmpty ? TriviaBank.all().length : _chosen.fold<int>(0, (s, c) => s + (counts[c] ?? 0));
    final others = _room?.others ?? const <String>[];
    return Column(children: [
      Expanded(
        child: ListView(padding: const EdgeInsets.fromLTRB(14, 4, 14, 12), children: [
          Center(child: PopIn(k: 'logo', child: Text('🧠', style: const TextStyle(fontSize: 64)))),
          Center(
            child: Text('${TriviaBank.fmt(total)} preguntas · ${TriviaBank.cats.length} categorías',
                style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w700)),
          ),
          if (others.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 6, children: [
              for (final o in others)
                _chip('${_room!.silence(o) < 3 ? '✅' : '⏳'} ${_name(o)}', _color(o)),
            ]),
          ],
          const SizedBox(height: 14),
          _label('MODO'),
          Row(children: [
            for (final (id, emoji, name, hint) in const [
              ('normal', '🧠', 'Clásico', '20 segundos'),
              ('rayo', '⚡', 'Relámpago', '10 segundos'),
              ('supervivencia', '💀', 'Supervivencia', 'Si fallás, afuera'),
            ])
              Expanded(child: _modeCard(id, emoji, name, hint)),
          ]),
          const SizedBox(height: 14),
          _label('DIFICULTAD'),
          Wrap(spacing: 8, runSpacing: 6, children: [
            for (final (k, name) in const [(0, '🎲 Mezclada'), (1, '🔥🔥 Media y difícil'), (2, '🔥🔥🔥 Solo difícil')])
              ChoiceChip(
                label: Text(name, style: const TextStyle(fontWeight: FontWeight.w800)),
                selected: _level == k,
                onSelected: (_) => setState(() => _level = k),
              ),
          ]),
          const SizedBox(height: 14),
          if (!_sudden) _label('PREGUNTAS'),
          if (!_sudden)
            Wrap(spacing: 8, children: [
            for (final n in const [10, 15, 20, 30])
              ChoiceChip(
                label: Text('$n', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
                selected: _rounds == n,
                onSelected: (_) => setState(() => _rounds = n),
              ),
          ]),
          const SizedBox(height: 14),
          Row(children: [
            Expanded(child: _label('CATEGORÍAS')),
            TextButton(
              onPressed: () => setState(() => _chosen.clear()),
              child: Text(_chosen.isEmpty ? '✔ Todas' : 'Todas', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
            ),
          ]),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (var i = 0; i < TriviaBank.cats.length; i++)
              _catChip(TriviaBank.cats[i], counts[TriviaBank.cats[i].id] ?? 0, i),
          ]),
          const SizedBox(height: 16),
          Text('Incluye preguntas traducidas y adaptadas de OpenTriviaQA (CC BY-SA 4.0).',
              textAlign: TextAlign.center, style: TextStyle(color: Colors.white.withValues(alpha: .45), fontSize: 11)),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
        child: _bigButton('¡JUGAR!', Icons.play_arrow_rounded, () {
          _audio.play('start');
          _start();
        }, const [Color(0xFFF472B6), Color(0xFF8B5CF6)]),
      ),
    ]);
  }

  Widget _modeCard(String id, String emoji, String name, String hint) {
    final on = _mode == id;
    const cols = {'normal': Color(0xFF8B5CF6), 'rayo': Color(0xFFF59E0B), 'supervivencia': Color(0xFFEF4444)};
    final c = cols[id]!;
    return GestureDetector(
      onTap: () => setState(() => _mode = id),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        margin: const EdgeInsets.symmetric(horizontal: 4),
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          gradient: on ? LinearGradient(colors: [c, Color.lerp(c, Colors.black, .35)!]) : null,
          color: on ? null : Colors.white.withValues(alpha: .08),
          border: Border.all(color: on ? Colors.white : c.withValues(alpha: .6), width: on ? 2 : 1.2),
          boxShadow: on ? [BoxShadow(color: c.withValues(alpha: .6), blurRadius: 16)] : null,
        ),
        child: Column(children: [
          AnimatedScale(scale: on ? 1.2 : 1, duration: const Duration(milliseconds: 220), child: Text(emoji, style: const TextStyle(fontSize: 26))),
          const SizedBox(height: 4),
          FittedBox(fit: BoxFit.scaleDown, child: Text(name, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 15))),
          FittedBox(fit: BoxFit.scaleDown, child: Text(hint, style: TextStyle(color: Colors.white.withValues(alpha: .75), fontSize: 11.5, fontWeight: FontWeight.w600))),
        ]),
      ),
    );
  }

  Widget _catChip(TCat c, int count, int i) {
    final on = _chosen.contains(c.id);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 300 + i * 25),
      curve: Curves.easeOutBack,
      builder: (context, v, child) => Transform.scale(scale: v.clamp(0, 1.2), child: child),
      child: GestureDetector(
        onTap: () => setState(() => on ? _chosen.remove(c.id) : _chosen.add(c.id)),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            color: on ? c.col : Colors.white.withValues(alpha: .1),
            border: Border.all(color: on ? Colors.white : c.col.withValues(alpha: .7), width: on ? 2 : 1.2),
            boxShadow: on ? [BoxShadow(color: c.col.withValues(alpha: .6), blurRadius: 14)] : null,
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Text(c.emoji, style: const TextStyle(fontSize: 18)),
            const SizedBox(width: 6),
            Text(c.name, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
            const SizedBox(width: 6),
            Text('$count', style: TextStyle(color: Colors.white.withValues(alpha: .6), fontSize: 11)),
          ]),
        ),
      ),
    );
  }

  Widget _waiting() => Center(
        child: _glass(Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('🧠', style: TextStyle(fontSize: 54)),
          const SizedBox(height: 10),
          const SizedBox(width: 40, height: 40, child: CircularProgressIndicator(color: Color(0xFFF472B6), strokeWidth: 4)),
          const SizedBox(height: 12),
          Text('${_name(_room?.host ?? '')} está armando la partida', textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.w800)),
        ])),
      );

  // ---------- ruleta de categoría ----------
  // ---------- ruleta de categorías ----------
  static const _spinTime = 2.4; // segundos girando; luego queda quieta un momento

  /// Las 8 categorías de la ruleta de esta pregunta (la que toca está en [_wheelTarget]).
  List<TCat> get _wheelCats {
    final target = _q == null ? TriviaBank.cats.first : TriviaBank.cat(_q!.cat);
    final r = Random(_i * 7919 + target.id.codeUnits.fold<int>(0, (a, b) => a * 31 + b) % 100000);
    final others = [...TriviaBank.cats.where((c) => c.id != target.id)]..shuffle(r);
    final list = others.take(7).toList()..insert(r.nextInt(8), target);
    return list;
  }

  int get _wheelTarget {
    final t = _q == null ? '' : _q!.cat;
    return max(0, _wheelCats.indexWhere((c) => c.id == t));
  }

  /// Ángulo de la ruleta según el tiempo: arranca rápido y frena (5 vueltas).
  double _wheelAngle(double t) {
    final seg = 2 * pi / 8;
    final end = 5 * 2 * pi - (_wheelTarget + .5) * seg;
    final p = (t / _spinTime).clamp(0.0, 1.0);
    final e = 1 - pow(1 - p, 3).toDouble(); // easeOutCubic
    return end * e;
  }

  int _lastSeg = -1;

  Widget _spin() {
    final c = _q == null ? null : TriviaBank.cat(_q!.cat);
    final landed = _since >= _spinTime;
    final cats = _wheelCats;
    final angle = _wheelAngle(_since);
    return Center(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(_sudden ? 'Pregunta ${_i + 1} · quedan ${_alive.length}' : 'Pregunta ${_i + 1} de $_n', style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w800, fontSize: 16)),
        const SizedBox(height: 14),
        SizedBox(
          width: 250,
          height: 262,
          child: Stack(alignment: Alignment.topCenter, children: [
            Positioned(
              top: 12,
              child: Container(
                width: 250,
                height: 250,
                decoration: BoxDecoration(shape: BoxShape.circle, boxShadow: [BoxShadow(color: (landed ? c?.col : Colors.white)?.withValues(alpha: .55) ?? Colors.white24, blurRadius: landed ? 50 : 24)]),
                child: Transform.rotate(angle: angle, child: CustomPaint(painter: _WheelPainter(cats))),
              ),
            ),
            // centro con la categoría elegida
            Positioned(
              top: 12 + 125 - 38,
              child: Container(
                width: 76,
                height: 76,
                decoration: BoxDecoration(shape: BoxShape.circle, color: _bg.first, border: Border.all(color: Colors.white, width: 4), boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 10)]),
                alignment: Alignment.center,
                child: landed && c != null ? PopIn(k: 'cat$_i', child: Text(c.emoji, style: const TextStyle(fontSize: 38))) : const Text('?', style: TextStyle(color: Colors.white, fontSize: 34, fontWeight: FontWeight.w900)),
              ),
            ),
            // flecha
            const Positioned(top: 0, child: CustomPaint(size: Size(30, 34), painter: _PointerPainter())),
          ]),
        ),
        const SizedBox(height: 14),
        SizedBox(height: 40, child: landed && c != null ? PopIn(k: 'cn$_i', child: _neon(c.name.toUpperCase(), 28, c.col)) : null),
      ]),
    );
  }

  // ---------- pregunta y resultado ----------
  Widget _questionView() {
    final q = _q;
    if (q == null) return const SizedBox();
    final c = TriviaBank.cat(q.cat);
    final reveal = _phase == 'reveal';
    final urgent = !reveal && _left <= 5;
    final players = _demoPlayers;
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 8),
        child: Row(children: [
          Flexible(child: _chip('${c.emoji} ${c.name}', c.col)),
          if (_run >= 2) ...[
            const SizedBox(width: 6),
            Beat(scale: 1.12, period: const Duration(milliseconds: 600), child: _chip('🔥×$_run', const Color(0xFFEA580C))),
          ],
          const Spacer(),
          _difficulty(q.d),
        ]),
      ),
      // reloj
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: Row(children: [
          Text(_sudden ? '💀 ${_i + 1}' : '${_i + 1}/$_n', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900)),
          const SizedBox(width: 10),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Stack(children: [
                Container(height: 14, color: Colors.white.withValues(alpha: .15)),
                FractionallySizedBox(
                  widthFactor: reveal ? 0 : (_left / _qSecs).clamp(0, 1),
                  child: Container(
                    height: 14,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(colors: urgent ? const [Color(0xFFEF4444), Color(0xFFF97316)] : const [Color(0xFF22D3EE), Color(0xFFA78BFA)]),
                      boxShadow: [BoxShadow(color: (urgent ? Colors.red : const Color(0xFF22D3EE)).withValues(alpha: .7), blurRadius: 10)],
                    ),
                  ),
                ),
              ]),
            ),
          ),
          const SizedBox(width: 10),
          Beat(
            on: urgent,
            scale: 1.3,
            period: const Duration(milliseconds: 400),
            child: Text(reveal ? '⏱' : '${_left.ceil()}', style: TextStyle(color: urgent ? const Color(0xFFFCA5A5) : Colors.white, fontWeight: FontWeight.w900, fontSize: 18)),
          ),
        ]),
      ),
      const SizedBox(height: 12),
      // pregunta
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: TweenAnimationBuilder<double>(
          key: ValueKey('q$_i'),
          tween: Tween(begin: 0, end: 1),
          duration: const Duration(milliseconds: 600),
          curve: Curves.easeOutBack,
          builder: (context, v, child) => Transform(
            alignment: Alignment.center,
            transform: Matrix4.identity()
              ..setEntry(3, 2, .001)
              ..rotateX((1 - v) * 1.2),
            child: Opacity(opacity: v.clamp(0, 1), child: child),
          ),
          child: _glass(
            Text(q.q, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w900, height: 1.25)),
            glow: c.col,
            pad: 20,
          ),
        ),
      ),
      const SizedBox(height: 12),
      if (!reveal && !_out.contains(_me)) _lifelines(),
      // opciones
      Expanded(
        child: LayoutBuilder(builder: (context, box) {
          final wide = box.maxWidth > 560;
          final tiles = [for (var o = 0; o < q.o.length; o++) _option(q, o, reveal, players)];
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: wide
                ? GridView.count(crossAxisCount: 2, childAspectRatio: 3.2, mainAxisSpacing: 10, crossAxisSpacing: 10, physics: const NeverScrollableScrollPhysics(), children: tiles)
                : Column(children: [for (final t in tiles) Expanded(child: Padding(padding: const EdgeInsets.only(bottom: 8), child: t))]),
          );
        }),
      ),
      // abajo: quién respondió / puntos
      Padding(padding: const EdgeInsets.fromLTRB(14, 0, 14, 12), child: reveal ? _scoreStrip(players) : _answeredStrip(players)),
    ]);
  }

  Widget _option(TQ q, int o, bool reveal, List<String> players) {
    final col = _optColors[o];
    final mine = _myPick == o;
    final hidden = _hidden.contains(o) && !reveal;
    final isRight = reveal && o == _correct;
    final pickers = reveal ? [for (final p in players) if (_answers[p]?.$1 == o) p] : <String>[];
    final isWrongPicked = reveal && !isRight && pickers.isNotEmpty;
    final dim = (reveal && !isRight && pickers.isEmpty) || hidden;
    final List<Color> grad = isRight
        ? const [Color(0xFF4ADE80), Color(0xFF15803D)]
        : isWrongPicked
            ? const [Color(0xFFF87171), Color(0xFF991B1B)]
            : [Color.lerp(col, Colors.white, .15)!.withValues(alpha: dim ? .22 : 1), Color.lerp(col, Colors.black, .25)!.withValues(alpha: dim ? .22 : 1)];
    Widget tile = AnimatedContainer(
      duration: const Duration(milliseconds: 250),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: grad),
        border: Border.all(color: (mine && !reveal) || isRight ? Colors.white : Colors.white.withValues(alpha: .25), width: (mine && !reveal) || isRight ? 3 : 1),
        boxShadow: [
          if (!dim) BoxShadow(color: grad.first.withValues(alpha: mine || isRight ? .7 : .35), blurRadius: mine || isRight ? 22 : 10, offset: const Offset(0, 4)),
        ],
      ),
      child: Row(children: [
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withValues(alpha: .22)),
          child: Icon(isRight ? Icons.check_rounded : (isWrongPicked ? Icons.close_rounded : _optIcons[o]), color: Colors.white, size: 22),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: LayoutBuilder(builder: (context, box) {
            final text = Text(q.o[o],
                maxLines: pickers.isEmpty ? 2 : 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: Colors.white.withValues(alpha: dim ? .5 : 1),
                  fontWeight: FontWeight.w900,
                  fontSize: pickers.isEmpty || box.maxHeight >= 64 ? 18 : 16,
                  decoration: hidden ? TextDecoration.lineThrough : null,
                  decorationThickness: 2,
                ));
            // quién eligió esta opción, con nombre completo y su color
            final tags = SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(children: [for (final p in pickers) Padding(padding: const EdgeInsets.only(right: 4), child: _nameTag(p, isRight))]),
            );
            if (pickers.isEmpty) return Align(alignment: Alignment.centerLeft, child: text);
            if (box.maxHeight >= 64) {
              return Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                text,
                const SizedBox(height: 4),
                tags,
              ]);
            }
            // poco alto: nombre al lado de la respuesta
            return Row(children: [
              Flexible(child: text),
              const SizedBox(width: 6),
              ConstrainedBox(constraints: BoxConstraints(maxWidth: box.maxWidth * .55), child: tags),
            ]);
          }),
        ),
        if (isRight) PopIn(k: 'okb$_i', child: _badge('✓ CORRECTA', const Color(0xFF14532D))),
      ]),
    );
    // la equivocada que alguien eligió tiembla
    if (isWrongPicked) {
      tile = TweenAnimationBuilder<double>(
        key: ValueKey('sh$_i$o'),
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 600),
        builder: (context, v, child) => Transform.translate(offset: Offset(sin(v * 30) * 9 * (1 - v), 0), child: child),
        child: tile,
      );
    }
    // la correcta salta
    if (isRight) {
      tile = TweenAnimationBuilder<double>(
        key: ValueKey('ok$_i'),
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 700),
        curve: Curves.elasticOut,
        builder: (context, v, child) => Transform.scale(scale: .92 + .08 * v, child: child),
        child: tile,
      );
    }
    // entrada escalonada
    return TweenAnimationBuilder<double>(
      key: ValueKey('in$_i$o'),
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 380 + o * 120),
      curve: Curves.easeOutBack,
      builder: (context, v, child) => Opacity(opacity: v.clamp(0, 1), child: Transform.translate(offset: Offset((o.isEven ? -1 : 1) * 60 * (1 - v), 0), child: child)),
      child: Stack(clipBehavior: Clip.none, children: [
        Positioned.fill(
          child: GestureDetector(
            onTap: _phase == 'question' && _myPick == null && !hidden ? () => _pick(o) : null,
            child: AnimatedScale(scale: mine && !reveal ? 1.03 : (hidden ? .94 : 1), duration: const Duration(milliseconds: 150), child: tile),
          ),
        ),
        // puntos que vuelan
        if (reveal && mine && (_last[_me] ?? 0) > 0)
          Positioned(
            right: 20,
            top: -12,
            child: TweenAnimationBuilder<double>(
              key: ValueKey('pts$_i'),
              tween: Tween(begin: 0, end: 1),
              duration: const Duration(milliseconds: 1400),
              builder: (context, v, child) => Opacity(opacity: (1 - max(0, v - .6) / .4).clamp(0, 1), child: Transform.translate(offset: Offset(0, -40 * v), child: child)),
              child: _neon('+${_last[_me]}', 30, const Color(0xFFFDE047)),
            ),
          ),
      ]),
    );
  }

  /// Ficha con el nombre de un jugador en su color, con ✓ o ✗.
  Widget _nameTag(String p, bool right) => PopIn(
        k: 'tag$_i$p',
        child: Container(
          padding: const EdgeInsets.fromLTRB(4, 2, 8, 2),
          decoration: BoxDecoration(
            color: _color(p),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: Colors.black.withValues(alpha: .35)),
            boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 4, offset: Offset(0, 2))],
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(right ? Icons.check_circle_rounded : Icons.cancel_rounded, size: 15, color: right ? const Color(0xFF166534) : const Color(0xFF991B1B)),
            const SizedBox(width: 3),
            Text(_name(p), style: const TextStyle(color: Colors.black, fontWeight: FontWeight.w900, fontSize: 12.5)),
            if (_x2.contains(p)) const Text(' ×2', style: TextStyle(color: Colors.black, fontWeight: FontWeight.w900, fontSize: 12)),
          ]),
        ),
      );

  Widget _badge(String s, Color c) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(10), border: Border.all(color: Colors.white, width: 1.5)),
        child: Text(s, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 12, letterSpacing: .5)),
      );

  /// Comodines: 50/50, +10 segundos y puntos dobles (uno de cada uno por partida).
  Widget _lifelines() {
    Widget b(String k, String label, String hint) {
      final used = _myLL.contains(k);
      final can = !used && _myPick == null && _phase == 'question' && !_out.contains(_me);
      final active = (k == 'x2' && _myX2) || (k == '5050' && _hidden.isNotEmpty);
      return Expanded(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Opacity(
            opacity: can || active ? 1 : .35,
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: can ? () => _useLL(k) : null,
                child: Ink(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    gradient: active ? const LinearGradient(colors: [Color(0xFFFDE047), Color(0xFFF59E0B)]) : null,
                    color: active ? null : Colors.white.withValues(alpha: .12),
                    border: Border.all(color: Colors.white.withValues(alpha: .5)),
                  ),
                  child: Column(children: [
                    Text(label, style: TextStyle(color: active ? Colors.black : Colors.white, fontWeight: FontWeight.w900, fontSize: 17)),
                    Text(hint, style: TextStyle(color: active ? Colors.black87 : Colors.white70, fontSize: 10.5, fontWeight: FontWeight.w700)),
                  ]),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
      child: Row(children: [b('5050', '½', '50/50'), b('time', '+10″', 'más tiempo'), b('x2', '×2', 'puntos dobles')]),
    );
  }

  Widget _difficulty(int d) {
    const names = ['', 'Fácil', 'Media', 'Difícil'];
    const cols = [Colors.white, Color(0xFF4ADE80), Color(0xFFFBBF24), Color(0xFFF87171)];
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: .25),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: cols[d].withValues(alpha: .7)),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        for (var k = 1; k <= 3; k++)
          Padding(
            padding: const EdgeInsets.only(right: 2),
            child: Icon(Icons.local_fire_department_rounded, size: 18, color: k <= d ? cols[d] : Colors.white24),
          ),
        const SizedBox(width: 4),
        Text('${names[d]} · ${d * 100}', style: TextStyle(color: cols[d], fontWeight: FontWeight.w900, fontSize: 13)),
      ]),
    );
  }

  Widget _answeredStrip(List<String> players) {
    if (_out.contains(_me) && players.length > 1) {
      return _chip('💀 Quedaste afuera · mirando cómo sigue', const Color(0xFF7F1D1D));
    }
    if (players.length <= 1) {
      return Text(_myPick == null ? (_sudden ? '💀 Racha: ${_streak} · un error y se termina' : 'Tocá una respuesta') : '¡Respondiste! Esperando el resultado…',
          style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w700));
    }
    return Wrap(alignment: WrapAlignment.center, spacing: 6, runSpacing: 6, children: [
      for (final p in players)
        AnimatedContainer(
          duration: const Duration(milliseconds: 250),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            color: _answered.contains(p) ? _color(p).withValues(alpha: .85) : Colors.white.withValues(alpha: .1),
          ),
          child: Text('${_out.contains(p) ? '💀 ' : (_answered.contains(p) ? '✔ ' : '… ')}${_name(p)}',
              style: TextStyle(color: _answered.contains(p) ? Colors.black : Colors.white, fontWeight: FontWeight.w800, fontSize: 12.5)),
        ),
    ]);
  }

  Widget _scoreStrip(List<String> players) {
    final right = [for (final p in players) if (_answers[p]?.$1 == _correct) p].length;
    final rank = [for (final p in players) (p, _total[p] ?? 0)]..sort((a, b) => b.$2.compareTo(a.$2));
    final q = _q!;
    final title = players.length > 1
        ? 'Acertaron $right de ${players.length}${right == 1 ? ' · ¡puntaje alto!' : ''}'
        : (_myPick == _correct ? '¡Correcto!' : 'Era: ${q.o[_correct]}');
    return _glass(
      Column(mainAxisSize: MainAxisSize.min, children: [
        Text(title, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 15)),
        const SizedBox(height: 6),
        LayoutBuilder(builder: (context, box) {
          final two = rank.length > 3;
          final w = two ? (box.maxWidth - 6) / 2 : box.maxWidth;
          return Wrap(spacing: 6, runSpacing: 4, children: [
            for (var k = 0; k < rank.length; k++) SizedBox(width: w, child: _resultRow(k + 1, rank[k].$1, rank[k].$2, q)),
          ]);
        }),
      ]),
      pad: 10,
    );
  }

  /// Una fila por jugador: puesto, nombre, qué eligió (✓/✗) y puntos.
  Widget _resultRow(int pos, String p, int total, TQ q) {
    final a = _answers[p];
    final ok = a != null && a.$1 == _correct;
    final pick = a == null ? 'no respondió' : q.o[a.$1];
    final gained = _last[p] ?? 0;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(
        color: (ok ? const Color(0xFF14532D) : const Color(0xFF450A0A)).withValues(alpha: .55),
        borderRadius: BorderRadius.circular(10),
        border: Border(left: BorderSide(color: _color(p), width: 5)),
      ),
      child: Row(children: [
        Text('$posº', style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w900, fontSize: 12)),
        const SizedBox(width: 5),
        Flexible(
          flex: 3,
          child: Text('${_out.contains(p) ? '💀' : ''}${_name(p)}${_x2.contains(p) ? ' ×2' : ''}',
              overflow: TextOverflow.ellipsis, style: TextStyle(color: _color(p), fontWeight: FontWeight.w900, fontSize: 13)),
        ),
        const SizedBox(width: 4),
        Icon(ok ? Icons.check_rounded : Icons.close_rounded, size: 15, color: ok ? const Color(0xFF4ADE80) : const Color(0xFFF87171)),
        Flexible(
          flex: 4,
          child: Text(pick, overflow: TextOverflow.ellipsis, style: TextStyle(color: Colors.white.withValues(alpha: .85), fontSize: 12, fontStyle: a == null ? FontStyle.italic : null)),
        ),
        const SizedBox(width: 4),
        Text(gained > 0 ? '+$gained ' : '', style: const TextStyle(color: Color(0xFFFDE047), fontWeight: FontWeight.w900, fontSize: 12)),
        Text('$total', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 13)),
      ]),
    );
  }

  // ---------- final ----------
  Widget _end() {
    final rank = _ranking();
    final solo = rank.length <= 1;
    return Column(children: [
      Expanded(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              PopIn(k: 'trofeo', child: Text(solo || rank.first.$1 == _me ? '🏆' : '🎉', style: const TextStyle(fontSize: 70))),
              if (solo && _sudden) ...[
                _neon('RACHA: $_streak', 36, const Color(0xFFF87171)),
                const SizedBox(height: 6),
                Text(_newBest ? '🎉 ¡Nuevo récord!' : 'Récord: $_best', style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800)),
                const SizedBox(height: 10),
              ],
              _neon(solo ? '${rank.isEmpty ? 0 : rank.first.$2} PUNTOS' : (rank.first.$1 == _me ? '¡GANASTE!' : 'GANÓ ${_name(rank.first.$1).toUpperCase()}'), 32, const Color(0xFFFDE047)),
              const SizedBox(height: 20),
              if (!solo) FittedBox(fit: BoxFit.scaleDown, child: _podium(rank)),
              if (!solo)
                for (var i = 3; i < rank.length; i++)
                  Text('${i + 1}º  ${_name(rank[i].$1)}  ${rank[i].$2}', style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700)),
            ]),
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
        child: Row(children: [
          if (_host) Expanded(child: _bigButton(widget.solo || _room == null ? 'OTRA' : 'REVANCHA', Icons.replay_rounded, _again, const [Color(0xFFF472B6), Color(0xFF8B5CF6)])),
          if (_host) const SizedBox(width: 10),
          Expanded(child: _bigButton('SALIR', Icons.close_rounded, () => Navigator.pop(context), [Colors.white24, Colors.white12])),
        ]),
      ),
    ]);
  }

  Widget _podium(List<(String, int)> rank) {
    const heights = [120.0, 88.0, 62.0];
    const medals = ['🥇', '🥈', '🥉'];
    final order = [1, 0, 2].where((i) => i < rank.length).toList();
    return Row(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
      for (final i in order)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (i == 0) const Text('👑', style: TextStyle(fontSize: 28)),
            _avatar(rank[i].$1, i == 0 ? 64 : 52),
            const SizedBox(height: 4),
            Text('${medals[i]} ${_name(rank[i].$1)}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900)),
            Text('${rank[i].$2}', style: TextStyle(color: Colors.white.withValues(alpha: .8), fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: heights[i]),
              duration: Duration(milliseconds: 700 + i * 250),
              curve: Curves.easeOutBack,
              builder: (context, h, child) => Container(
                width: 86,
                height: max(0, h),
                decoration: BoxDecoration(
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(14)),
                  gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [_color(rank[i].$1), Color.lerp(_color(rank[i].$1), Colors.black, .5)!]),
                  boxShadow: [BoxShadow(color: _color(rank[i].$1).withValues(alpha: .6), blurRadius: 18)],
                ),
                alignment: Alignment.topCenter,
                padding: const EdgeInsets.only(top: 8),
                child: Text('${i + 1}', style: const TextStyle(color: Colors.white, fontSize: 30, fontWeight: FontWeight.w900)),
              ),
            ),
          ]),
        ),
    ]);
  }

  /// Avatar redondo del jugador: inicial grande en su color, con brillo.
  Widget _avatar(String p, double size) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 900),
        curve: Curves.elasticOut,
        builder: (context, v, child) => Transform.scale(scale: v, child: child),
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(colors: [Color.lerp(_color(p), Colors.white, .45)!, _color(p)]),
            border: Border.all(color: Colors.white, width: 3),
            boxShadow: [BoxShadow(color: _color(p).withValues(alpha: .8), blurRadius: 18)],
          ),
          alignment: Alignment.center,
          child: Text(_name(p).characters.first.toUpperCase(), style: TextStyle(color: Colors.black, fontSize: size * .5, fontWeight: FontWeight.w900)),
        ),
      );

  // ---------- piezas ----------
  Widget _label(String s) => Padding(
        padding: const EdgeInsets.only(bottom: 8, left: 2),
        child: Text(s, style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w900, letterSpacing: 2, fontSize: 12)),
      );

  Widget _chip(String s, Color c) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: c.withValues(alpha: .85),
          borderRadius: BorderRadius.circular(14),
          boxShadow: [BoxShadow(color: c.withValues(alpha: .5), blurRadius: 10)],
        ),
        child: Text(s, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, shadows: [Shadow(blurRadius: 3)])),
      );

  Widget _bigButton(String label, IconData icon, VoidCallback onTap, List<Color> colors) => Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(24),
          onTap: onTap,
          child: Ink(
            height: 62,
            width: double.infinity,
            decoration: BoxDecoration(
              gradient: LinearGradient(colors: colors),
              borderRadius: BorderRadius.circular(24),
              boxShadow: [BoxShadow(color: colors.first.withValues(alpha: .5), blurRadius: 20, offset: const Offset(0, 6))],
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(icon, color: Colors.white, size: 30),
                const SizedBox(width: 10),
                Text(label, style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w900, letterSpacing: 2)),
              ]),
            ),
          ),
        ),
      );

  Widget _glass(Widget child, {Color glow = Colors.white, double pad = 16}) => Container(
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(22), boxShadow: [BoxShadow(color: glow.withValues(alpha: .25), blurRadius: 20)]),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(22),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
            child: Container(
              width: double.infinity,
              padding: EdgeInsets.all(pad),
              decoration: BoxDecoration(
                gradient: LinearGradient(colors: [Colors.white.withValues(alpha: .18), Colors.white.withValues(alpha: .06)]),
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: glow.withValues(alpha: .5), width: 1.4),
              ),
              child: child,
            ),
          ),
        ),
      );

  Widget _neon(String s, double size, Color c) => Text(s,
      textAlign: TextAlign.center,
      style: TextStyle(
        color: Color.lerp(c, Colors.white, .3),
        fontSize: size,
        fontWeight: FontWeight.w900,
        shadows: [Shadow(color: c, blurRadius: size / 3), Shadow(color: c.withValues(alpha: .6), blurRadius: size)],
      ));
}


/// Ruleta de 8 porciones con el emoji de cada categoría.
class _WheelPainter extends CustomPainter {
  final List<TCat> cats;
  _WheelPainter(this.cats);

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width / 2;
    final seg = 2 * pi / cats.length;
    for (var k = 0; k < cats.length; k++) {
      final start = -pi / 2 + k * seg;
      final col = Color(cats[k].color);
      canvas.drawArc(Rect.fromCircle(center: c, radius: r), start, seg, true,
          Paint()..shader = RadialGradient(colors: [Color.lerp(col, Colors.white, .25)!, Color.lerp(col, Colors.black, .2)!]).createShader(Rect.fromCircle(center: c, radius: r)));
      canvas.drawArc(Rect.fromCircle(center: c, radius: r), start, seg, true, Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = Colors.white.withValues(alpha: .8));
      // emoji en el medio de la porción, mirando hacia afuera
      final mid = start + seg / 2;
      canvas.save();
      canvas.translate(c.dx + cos(mid) * r * .68, c.dy + sin(mid) * r * .68);
      canvas.rotate(mid + pi / 2);
      final tp = TextPainter(text: TextSpan(text: cats[k].emoji, style: const TextStyle(fontSize: 26)), textDirection: TextDirection.ltr)..layout();
      tp.paint(canvas, Offset(-tp.width / 2, -tp.height / 2));
      canvas.restore();
    }
    // aro exterior con lucecitas
    canvas.drawCircle(c, r - 2, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6
      ..color = Colors.white);
    for (var k = 0; k < 24; k++) {
      final a = k * 2 * pi / 24;
      canvas.drawCircle(c + Offset(cos(a), sin(a)) * (r - 2), 2.6, Paint()..color = k.isEven ? const Color(0xFFFDE047) : const Color(0xFFF472B6));
    }
  }

  @override
  bool shouldRepaint(_WheelPainter old) => old.cats != cats;
}

/// Flecha que marca la porción ganadora.
class _PointerPainter extends CustomPainter {
  const _PointerPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width, 0)
      ..lineTo(size.width / 2, size.height)
      ..close();
    canvas.drawShadow(path, Colors.black, 4, false);
    canvas.drawPath(path, Paint()..color = const Color(0xFFFDE047));
    canvas.drawPath(path, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..color = Colors.white);
  }

  @override
  bool shouldRepaint(_PointerPainter old) => false;
}
