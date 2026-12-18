import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'game_page.dart';
import 'game_art.dart';
import 'game_fx.dart';
import 'games.dart';
import 'gondola.dart';
import 'live_room.dart';
import 'main.dart';

String _img(String n) => 'assets/gondola/$n.png';

/// La Góndola: ordenar productos de a tres. Solo (niveles con reloj) o carrera de hasta 4
/// con los mismos tableros: por tiempo, a un puntaje, o con movimientos contados.
class GondolaPage extends StatefulWidget {
  final String peerId, mid;
  final bool solo;
  const GondolaPage({super.key, required this.peerId, required this.mid, this.solo = false});

  /// Para las capturas automáticas: arranca directo en ese nivel ('' = pantalla de armado).
  static String demo = '';

  @override
  State<GondolaPage> createState() => _GondolaPageState();
}

class _Pop {
  final int shelf;
  final List<int> kinds;
  final int pts, combo;
  final DateTime at = DateTime.now();
  _Pop(this.shelf, this.kinds, this.pts, this.combo);
}

class _GondolaPageState extends State<GondolaPage> {
  final _audio = GameAudio.instance;
  final _rnd = Random();
  LiveRoom? _room;
  StreamSubscription? _sub;
  Timer? _timer;
  int _tick = 0;

  // armado
  String _mode = 'time'; // time · points · moves
  int _goal = 3; // minutos, puntos o movimientos
  static const _goals = {
    'time': [2, 3, 5],
    'points': [300, 600, 1000],
    'moves': [30, 50, 80],
  };

  // partida
  Gondola? _g;
  int _seed = 0, _level = 1;
  int _base = 0, _movesBase = 0; // lo juntado en tableros anteriores
  int _shuffles = 2;
  DateTime? _startAt;
  bool _over = false, _endShown = false, _won = false;
  String? _winner; // id o 'empate'
  List<String> _seats = [];
  Map<String, int> _score = {}, _moves = {};
  Map<String, bool> _done = {};
  /// Cuánto lleva vaciado cada uno de su góndola actual (0 a 100).
  Map<String, int> _prog = {};
  int get _myProg => _g == null || _g!.total == 0 ? 0 : 100 - _g!.left * 100 ~/ _g!.total;
  int _confetti = 0;
  int _bestLevel = 1;

  // manejo
  (int, int)? _sel; // estante, lugar
  (int, int)? _drag;
  Offset _dragAt = Offset.zero, _dragStart = Offset.zero;
  bool _dragMoved = false;
  final List<_Pop> _pops = [];
  final List<(int, DateTime)> _opens = [];
  // animaciones: cuándo cayó cada producto, cuándo pasó adelante una fila, cuándo se cerró una puerta
  final Map<(int, int), DateTime> _landAt = {};
  final Map<int, DateTime> _revealAt = {}, _closeAt = {};
  (int, int)? _shakeAt;
  DateTime _shakeT = DateTime(2000);

  /// Entrada: los productos de cada casillero rebotan en cascada (al empezar un tablero o al mezclar).
  void _dropIn() {
    final g = _g;
    if (g == null) return;
    final now = DateTime.now();
    for (var i = 0; i < g.shelves; i++) {
      _revealAt[i] = now.add(Duration(milliseconds: 60 * (g.cell[i].$1 + g.cell[i].$2 * 2)));
    }
  }

  /// Rebote de gelatina: (ancho, alto) según los milisegundos desde que cayó.
  (double, double) _jelly(DateTime? at, DateTime now, {double amp = .3}) {
    if (at == null) return (1, 1);
    final t = now.difference(at).inMilliseconds / 1000;
    if (t < 0 || t > .7) return (1, 1);
    final w = sin(t * 26) * exp(-t * 6.5) * amp;
    return (1 + w, 1 - w);
  }
  int _magnets = 1;
  DateTime? _pausedAt;
  /// Pista: los tres iguales que se resaltan.
  Set<(int, int)> _hint = {};
  DateTime? _levelUpAt;
  // geometría del tablero (la calcula el armado de la pantalla)
  Rect _area = Rect.zero;
  double _cw = 0, _ch = 0;

  String get _me => appState.me.id;
  bool get _host => widget.solo || (_room?.isHost ?? true);
  bool get _online => !widget.solo && _room != null;
  /// Partida con gente de verdad: se juega por tiempo, puntos o movidas (todos con los mismos tableros).
  /// Sin gente (solo o contra la compu) se juega por niveles: se guarda por dónde vas.
  bool get _race => _online;
  int _botCount = 0, _botSkill = 1;
  final Map<String, _Bot> _bots = {};
  String _name(String id) => id == _me ? 'Vos' : (id.startsWith('cpu') ? const ['Compu Ana', 'Compu Beto', 'Compu Cata'][int.parse(id.substring(3)) % 3] : (_room?.name(id) ?? 'Jugador'));
  int get _myScore => _base + (_g?.score ?? 0);
  int get _myMoves => _movesBase + (_g?.moves ?? 0);
  int get _secs => _startAt == null ? 0 : (_pausedAt ?? DateTime.now()).difference(_startAt!).inSeconds;

  /// Segundos que tiene cada nivel jugando solo.
  /// El tiempo base se achica de a poco con el nivel; cada trío que se va suma 3 segundos.
  int get _soloLimit => max(120, 300 - (_level - 1) * 10) + 3 * (_g?.cleared ?? 0); // 5 minutos al principio; 10 segundos menos por nivel

  /// Ayudas por tablero: en los niveles altos hay menos.
  int get _shufflesMax => _level >= 8 ? 1 : 2;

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
    loadArt([for (final c in artPills.values) 'u_pill_$c', 'u_panel_cream'], () {
      if (mounted) setState(() {});
    });
    _audio.startMusic('music2');
    if (!widget.solo) {
      final g = _game;
      if (g != null) {
        _room = LiveRoom.of(g, widget.mid, _me)..start();
        _sub = _room!.stream.listen(_onLive);
      }
    }
    SharedPreferences.getInstance().then((p) {
      if (mounted) setState(() => _bestLevel = p.getInt('gondolaLevel') ?? 1);
    });
    _timer = Timer.periodic(const Duration(milliseconds: 60), (_) => _loop());
    if (GondolaPage.demo.isNotEmpty) WidgetsBinding.instance.addPostFrameCallback((_) => _start(level: int.tryParse(GondolaPage.demo) ?? 1));
  }

  @override
  void dispose() {
    _timer?.cancel();
    _sub?.cancel();
    _room?.dispose();
    _audio.stopMusic();
    super.dispose();
  }

  // ---------------- partida ----------------
  void _start({int? level}) {
    _seed = _rnd.nextInt(1 << 30);
    _level = level ?? 1;
    _base = 0;
    _movesBase = 0;
    _shuffles = _shufflesMax;
    _magnets = 1;
    _pausedAt = null;
    _over = false;
    _endShown = false;
    _won = false;
    _winner = null;
    _sel = null;
    _drag = null;
    _pops.clear();
    _landAt.clear();
    _revealAt.clear();
    _closeAt.clear();
    _seats = [...(_online ? _room!.players : [_me])];
    final free = 4 - _seats.length;
    _bots.clear();
    for (var i = 0; i < min(_botCount, free); i++) {
      _seats.add('cpu$i');
      _bots['cpu$i'] = _Bot(_seed, _botSkill, _rnd, level: _level, ladder: !_online);
    }
    _score = {for (final s in _seats) s: 0};
    _moves = {for (final s in _seats) s: 0};
    _done = {for (final s in _seats) s: false};
    _prog = {};
    _beltT = 0;
    _levelUpAt = null;
    _g = Gondola(_seed, _level);
    _dropIn();
    _startAt = DateTime.now();
    _audio.play('start');
    _send();
    setState(() {});
  }

  void _loop() {
    _tick++;
    if (!mounted) return;
    final g = _g;
    if (g == null) return;
    _pops.removeWhere((p) => DateTime.now().difference(p.at).inMilliseconds > 700);
    _opens.removeWhere((p) => DateTime.now().difference(p.$2).inMilliseconds > 500);
    if (_pausedAt != null) return;
    _beltT += .06;
    if (!_over) {
      if (!_race) {
        // las compus juegan el mismo nivel: si una vacía su góndola antes que vos, perdés el nivel
        for (final e in _bots.entries) {
          if (_levelUpAt != null) break;
          e.value.play();
          _prog[e.key] = 100 - e.value.g.left * 100 ~/ max(1, e.value.g.total);
          if (e.value.g.done && !_over) {
            _over = true;
            _won = false;
            _winner = e.key;
            _finish();
          }
        }
        if (!_over && _secs >= _soloLimit && _levelUpAt == null) {
          _over = true;
          _won = false;
          _winner = null;
          _finish();
        }
      } else if (_host) {
        _score[_me] = _myScore;
        _moves[_me] = _myMoves;
        // los rivales de la compu juegan su propia góndola (la misma que la tuya)
        for (final e in _bots.entries) {
          if (_mode != 'moves' || e.value.moves < _goal) e.value.play();
          _score[e.key] = e.value.score;
          _moves[e.key] = e.value.moves;
          _prog[e.key] = 100 - e.value.g.left * 100 ~/ max(1, e.value.g.total);
        }
        _checkEnd();
        if (_tick % 16 == 0) _send();
      } else if (_tick % 32 == 0) {
        _report();
      }
      // pasar al tablero siguiente (después del festejo)
      final up = _levelUpAt;
      if (up != null && DateTime.now().difference(up).inMilliseconds > 1300) {
        _levelUpAt = null;
        _base += g.score + 50;
        _movesBase += g.moves;
        _level++;
        _g = Gondola(_seed, _level);
        _landAt.clear();
        _revealAt.clear();
        _closeAt.clear();
        _dropIn();
        _sel = null;
        _drag = null;
        _shuffles = _shufflesMax;
            _magnets = 1;
        if (!_race) {
          // nivel nuevo: reloj a cero y las compus arrancan de nuevo, con el mismo tablero que vos
          _startAt = DateTime.now();
          for (final k in _bots.keys.toList()) {
            _bots[k] = _Bot(_seed, _botSkill, _rnd, level: _level, ladder: true);
            _prog[k] = 0;
          }
        }
      }
    }
    setState(() {});
  }

  bool get _myMovesOut => _race && _mode == 'moves' && _myMoves >= _goal;

  void _checkEnd() {
    if (!_host || _over || !_race) return;
    String? end;
    if (_mode == 'time' && _secs >= _goal * 60) end = 'time';
    if (_mode == 'points' && _score.values.any((v) => v >= _goal)) end = 'points';
    if (_mode == 'moves') {
      for (final s in _seats) {
        if ((_moves[s] ?? 0) >= _goal) _done[s] = true;
      }
      // el que se fue no frena a los demás; y hay un tope de 10 minutos
      final active = _seats.where((s) => s == _me || s.startsWith('cpu') || (_room?.silence(s) ?? 0) < 20);
      if (active.every((s) => _done[s] == true) || _secs >= 600) end = 'moves';
    }
    if (end == null) return;
    _over = true;
    final best = _score.values.fold(0, max);
    final tops = [for (final s in _seats) if (_score[s] == best) s];
    _winner = tops.length == 1 ? tops.first : 'empate';
    _send();
    _finish();
  }

  void _finish() {
    if (_endShown) return;
    _endShown = true;
    _sel = null;
    _drag = null;
    final won = _race ? _winner == _me : _won;
    Future.delayed(const Duration(milliseconds: 300), () => _audio.play(won ? 'win' : (_winner == 'empate' ? 'draw' : 'lose')));
    if (won) _confetti++;
    if (_online && _host) _room!.record(_winner == null || _winner!.startsWith('cpu') ? 'empate' : _winner!, {for (final s in _seats) if (!s.startsWith('cpu')) s: _score[s] ?? 0});
  }

  Future<void> _saveLevel() async {
    if (_level + 1 > _bestLevel) {
      _bestLevel = _level + 1;
      (await SharedPreferences.getInstance()).setInt('gondolaLevel', _bestLevel);
    }
  }

  void _afterMove(int hit, List<int> kinds) {
    final g = _g!;
    _hint = {};
    for (final o in g.justOpened) {
      _opens.add((o, DateTime.now()));
    }
    if (g.justBlasted.isNotEmpty) {
      for (final (sh, _) in g.justBlasted) {
        _opens.add((sh, DateTime.now()));
      }
      _audio.play('boom');
      HapticFeedback.heavyImpact();
      _confetti++;
    }
    if (g.justOpened.isNotEmpty) _audio.play('boom', volume: .5);
    if (g.justClosed.isNotEmpty) _audio.play('drop', volume: .5);
    if (g.stuck) {
      // no quedó ninguna movida: se mezcla sola, sin gastar la ayuda
      g.shuffle(_rnd);
      _audio.play('shake');
    }
    if (hit >= 0) {
      _pops.add(_Pop(hit, kinds, 10 * g.combo, g.combo));
      _audio.play(g.combo > 1 ? 'coin' : 'good', volume: .8);
      if (g.combo >= 3) _confetti++; // racha larga: papelitos
      HapticFeedback.lightImpact();
    } else {
      _audio.play('place', volume: .5);
    }
    if (g.done && _levelUpAt == null) {
      _levelUpAt = DateTime.now();
      _confetti++;
      _audio.play('powerup');
      if (!_race) _saveLevel();
    }
    if (_race) {
      _score[_me] = _myScore + (g.done ? 50 : 0);
      _moves[_me] = _myMoves;
      _host ? _checkEnd() : _report();
      if (_host) _send();
    }
    setState(() {});
  }

  bool get _locked => _over || _levelUpAt != null || _myMovesOut || _g == null || _pausedAt != null;

  void _move(int fs, int fc, int ts, int tc) {
    final g = _g!;
    if (_locked || !g.canMove(fs, fc, ts, tc)) return;
    final k = _kindAt((fs, fc));
    final d0 = [for (var i = 0; i < g.shelves; i++) g.depth(i)];
    final hit = g.move(fs, fc, ts, tc, nowMs: DateTime.now().millisecondsSinceEpoch);
    final now = DateTime.now();
    if (hit < 0) _landAt[(ts, tc)] = now;
    for (var i = 0; i < g.shelves; i++) {
      if (g.depth(i) != d0[i]) _revealAt[i] = now; // pasó adelante la fila de atrás
    }
    for (final c in g.justClosed) {
      _closeAt[c] = now;
    }
    _sel = null;
    _afterMove(hit, [k, k, k]);
  }

  void _shuffle() {
    final g = _g;
    if (g == null || _locked || _shuffles <= 0) return;
    _shuffles--;
    g.shuffle(_rnd);
    _dropIn();
    _sel = null;
    _audio.play('shake');
    _afterMove(-1, const []);
  }

  /// Imán: se lleva tres iguales que estén a la vista.
  void _magnet() {
    final g = _g;
    if (g == null || _locked || _magnets <= 0) return;
    final k = g.magnet();
    if (k < 0) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(duration: Duration(seconds: 2), content: Text('No hay tres iguales a la vista para el imán')));
      return;
    }
    _magnets--;
    _sel = null;
    _pops.add(_Pop(g.shelves ~/ 2, [k, k, k], 10, 1));
    _audio.play('powerup');
    _afterMove(-1, const []);
  }

  /// Pausa (solo cuando se juega sin rivales): frena el reloj y tapa la góndola.
  void _pause() {
    if (_race || _over || _g == null) return;
    setState(() {
      final p = _pausedAt;
      if (p == null) {
        _pausedAt = DateTime.now();
      } else {
        _startAt = _startAt?.add(DateTime.now().difference(p));
        _pausedAt = null;
      }
    });
  }

  void _showHint() {
    final g = _g;
    if (g == null || _locked) return;
    final h = g.visibleTriple();
    if (h == null) {
      // no hay tres iguales a la vista: no se gasta la pista
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(duration: Duration(seconds: 3), content: Text('Todavía no hay tres iguales a la vista: vaciá algún casillero para que aparezcan más')));
      return;
    }
    _hint = h.toSet();
    _audio.play('tap', volume: .4);
    setState(() {});
    Future.delayed(const Duration(seconds: 4), () {
      if (mounted) setState(() => _hint = {});
    });
  }

  // ---------------- dedo ----------------
  /// Qué producto hay en un lugar (estante -1 = la cinta). -1 si no hay o no se puede agarrar.
  int _kindAt((int, int) at) {
    final g = _g!;
    if (at.$1 == -1) return at.$2 >= 0 && at.$2 < g.belt.length ? g.belt[at.$2] : -1;
    return g.usable(at.$1) ? g.front(at.$1)[at.$2] : -1;
  }

  /// ¿Tiene candadito? (no se puede mover)
  bool _pinnedAt((int, int) at) => at.$1 >= 0 && _g!.front(at.$1)[at.$2] >= 0 && _g!.pinned(at.$1, at.$2);

  void _pinnedTap((int, int) at) {
    _audio.play('bad', volume: .3);
    _shakeAt = at;
    _shakeT = DateTime.now();
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(duration: Duration(seconds: 2), content: Text('🔒 Ese no se mueve: traele los otros dos iguales a su casillero')));
    setState(() => _sel = null);
  }

  // la cinta: se mueve sola hacia la izquierda y da la vuelta
  double _beltT = 0, _bSpacing = 0, _bLoop = 1, _bItem = 0, _bSpeed = 50;
  Rect _beltRect = Rect.zero;
  double _beltX(int i) => ((i * _bSpacing - _beltT * _bSpeed) % _bLoop + _bLoop) % _bLoop - _bSpacing;
  (int, int)? _slotAt(Offset p) {
    final g = _g;
    if (g != null && _beltRect.contains(p)) {
      for (var i = 0; i < g.belt.length; i++) {
        if (g.belt[i] >= 0 && (p.dx - (_beltX(i) + _bItem / 2)).abs() < _bSpacing / 2) return (-1, i);
      }
      return null;
    }
    if (g == null || !_area.contains(p) || _cw <= 0) return null;
    final col = ((p.dx - _area.left) / _cw).floor(), row = ((p.dy - _area.top) / _ch).floor();
    final s = g.cell.indexOf((col, row));
    if (s < 0) return null;
    final inner = _cw * .91, left = _area.left + col * _cw + _cw * .045;
    final c = ((p.dx - left) / (inner / 3)).floor().clamp(0, 2);
    return (s, c);
  }

  /// Dónde dejar algo en el estante [s]: el lugar tocado si está libre, o el libre más cercano.
  int _freeNear(int s, int c) {
    final f = _g!.front(s);
    if (f[c] < 0) return c;
    for (final d in [1, 2]) {
      for (final x in [c - d, c + d]) {
        if (x >= 0 && x < 3 && f[x] < 0) return x;
      }
    }
    return -1;
  }

  void _down(Offset p) {
    if (_locked) return;
    final at = _slotAt(p);
    _dragStart = p;
    _dragAt = p;
    _dragMoved = false;
    _drag = at != null && _kindAt(at) >= 0 && !_pinnedAt(at) ? at : null;
  }

  void _moveFinger(Offset p) {
    if (_drag == null) return;
    _dragAt = p;
    if ((p - _dragStart).distance > 10) _dragMoved = true;
    setState(() {});
  }

  void _up(Offset p) {
    final from = _drag;
    _drag = null;
    if (_locked) return setState(() {});
    final at = _slotAt(p);
    if (from != null && _dragMoved) {
      // arrastró: soltar en el estante de abajo del dedo
      if (at != null && at.$1 >= 0 && at.$1 != from.$1) {
        final c = _freeNear(at.$1, at.$2);
        if (c >= 0) return _move(from.$1, from.$2, at.$1, c);
      }
      _audio.play('bad', volume: .3);
      _shakeAt = from;
      _shakeT = DateTime.now();
      return setState(() {});
    }
    // toque: elegir un producto y después tocar dónde va
    if (at == null) return setState(() => _sel = null);
    final g = _g!;
    if (at.$1 == -1) {
      // tocó un producto de la cinta: queda elegido
      _audio.play('tap', volume: .4);
      return setState(() => _sel = _sel == at ? null : at);
    }
    if (!g.usable(at.$1)) {
      _audio.play('bad', volume: .3);
      return setState(() => _sel = null);
    }
    final sel = _sel;
    if (sel != null && at.$1 != sel.$1 && g.front(at.$1)[at.$2] < 0) {
      return _move(sel.$1, sel.$2, at.$1, at.$2);
    }
    if (g.front(at.$1)[at.$2] >= 0 && _pinnedAt(at)) return _pinnedTap(at);
    if (g.front(at.$1)[at.$2] >= 0) {
      _audio.play('tap', volume: .4);
      return setState(() => _sel = sel == at ? null : at);
    }
    if (sel != null && at.$1 != sel.$1) {
      final c = _freeNear(at.$1, at.$2);
      if (c >= 0) return _move(sel.$1, sel.$2, at.$1, c);
    }
    setState(() => _sel = null);
  }

  // ---------------- red ----------------
  Future<void> _send() async {
    final room = _room;
    if (room == null || !room.isHost || _g == null) return;
    await room.send({
      'ev': 'st',
      'seed': _seed,
      'mode': _mode,
      'goal': _goal,
      'seats': _seats,
      'score': _score,
      'moves': _moves,
      'done': _done,
      'prog': {..._prog, _me: _myProg},
      'el': _secs,
      'over': _over,
      'win': _winner,
    });
  }

  void _report() {
    final g = _g;
    if (_room == null || g == null) return;
    _room!.sendHost({'ev': 'pr', 's': _myScore + (g.done ? 50 : 0), 'm': _myMoves, 'p': _myProg});
  }

  void _onLive((String, Map<String, dynamic>) e) {
    final (src, d) = e;
    if (!mounted) return;
    if (_host) {
      if (d['ev'] == 'pr' && _g != null && !_over && _seats.contains(src)) {
        // el puntaje solo sube
        _score[src] = max(_score[src] ?? 0, (d['s'] as num?)?.toInt() ?? 0);
        _moves[src] = max(_moves[src] ?? 0, (d['m'] as num?)?.toInt() ?? 0);
        _prog[src] = (d['p'] as num?)?.toInt() ?? 0;
        _checkEnd();
      }
      return;
    }
    if (d['ev'] != 'st' || src != _room!.host) return;
    final seed = (d['seed'] as num).toInt();
    _mode = '${d['mode'] ?? 'time'}';
    _goal = (d['goal'] as num?)?.toInt() ?? 3;
    if (_g == null || _seed != seed) {
      _seed = seed;
      _level = 1;
      _base = 0;
      _movesBase = 0;
      _shuffles = 2;
      _g = Gondola(seed, 1);
      _endShown = false;
      _levelUpAt = null;
      _pops.clear();
      _audio.play('start');
    }
    _seats = [for (final x in d['seats'] as List) '$x'];
    Map<String, int> ints(Object? m) => {for (final e in (m as Map? ?? {}).entries) '${e.key}': (e.value as num).toInt()};
    _score = ints(d['score']);
    _moves = ints(d['moves']);
    _prog = ints(d['prog']);
    _done = {for (final e in (d['done'] as Map? ?? {}).entries) '${e.key}': e.value == true};
    _score[_me] = max(_score[_me] ?? 0, _myScore); // lo mío lo sé mejor yo
    _moves[_me] = _myMoves;
    _startAt = DateTime.now().subtract(Duration(seconds: (d['el'] as num?)?.toInt() ?? 0));
    final wasOver = _over;
    _over = d['over'] == true;
    _winner = d['win'] as String?;
    if (_over && !wasOver) _finish();
    setState(() {});
  }

  Future<void> _again() async {
    if (widget.solo || _room == null) return _start(level: _race ? 1 : _level);
    final res = await createRoom('sort', _room!.others, rematchOf: widget.mid);
    if (res != null && mounted) openGame(context, res.$2, res.$1, replace: true);
  }

  // ---------------- pantalla ----------------
  static const _sky = [Color(0xFF38BDF8), Color(0xFF818CF8), Color(0xFFF472B6)];

  /// Decorado de cada nivel: pared (dos colores y hacia dónde van las rayas), mueble, fondo del casillero, tabla y piso.
  static const _themes = <(Color, Color, Alignment, Color, Color, Color, Color, Color, Color)>[
    (Color(0xFFF9A8D4), Color(0xFFFBCFE8), Alignment(-.86, 0), Color(0xFFF7C98B), Color(0xFF6B3F1D), Color(0xFFA86E3B), Color(0xFFF2B872), Color(0xFF9A4A2E), Color(0xFF7C2D12)),
    (Color(0xFF7DD3FC), Color(0xFFBAE6FD), Alignment(-.86, -.86), Color(0xFFFDE68A), Color(0xFF1E3A8A), Color(0xFF3B82F6), Color(0xFFFCD34D), Color(0xFFFDE68A), Color(0xFFF59E0B)),
    (Color(0xFF86EFAC), Color(0xFFBBF7D0), Alignment(-1, -.86), Color(0xFFFFFFFF), Color(0xFF14532D), Color(0xFF16A34A), Color(0xFFE5E7EB), Color(0xFF65A30D), Color(0xFF3F6212)),
    (Color(0xFFFDBA74), Color(0xFFFED7AA), Alignment(-.8, .8), Color(0xFFB45309), Color(0xFF431407), Color(0xFF7C2D12), Color(0xFFD97706), Color(0xFF57534E), Color(0xFF292524)),
    (Color(0xFFC4B5FD), Color(0xFFDDD6FE), Alignment(-.86, 0), Color(0xFFF5D0FE), Color(0xFF4C1D95), Color(0xFF7C3AED), Color(0xFFE879F9), Color(0xFF6D28D9), Color(0xFF3B0764)),
    (Color(0xFFFDE047), Color(0xFFFEF08A), Alignment(-.9, -.5), Color(0xFFEF4444), Color(0xFF7F1D1D), Color(0xFFB91C1C), Color(0xFFFCA5A5), Color(0xFF0EA5E9), Color(0xFF075985)),
    (Color(0xFF5EEAD4), Color(0xFF99F6E4), Alignment(-1, -.8), Color(0xFFE2E8F0), Color(0xFF0F172A), Color(0xFF334155), Color(0xFF94A3B8), Color(0xFF0F766E), Color(0xFF134E4A)),
    (Color(0xFFFCA5A5), Color(0xFFFECACA), Alignment(-.82, .4), Color(0xFFFEF3C7), Color(0xFF78350F), Color(0xFFB45309), Color(0xFFFBBF24), Color(0xFFBE123C), Color(0xFF881337)),
  ];
  (Color, Color, Alignment, Color, Color, Color, Color, Color, Color) get _th => _themes[(_level - 1) % _themes.length];

  @override
  Widget build(BuildContext context) {
    final g = _g;
    return Scaffold(
      backgroundColor: _sky[1],
      body: Container(
        decoration: BoxDecoration(
          gradient: g == null
              ? const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: _sky)
              // jugando: pared rosa a rayas, como un almacén de juguete
              : LinearGradient(
                  begin: Alignment(-1, _th.$3.y == 0 ? 0 : -1),
                  end: _th.$3,
                  tileMode: TileMode.repeated,
                  colors: [_th.$1, _th.$1, _th.$2, _th.$2],
                  stops: const [0, .5, .5, 1]),
        ),
        child: Stack(children: [
          // burbujas de colores de fondo
          if (g == null)
          for (final (x, y, r, c) in const [
            (-.9, -.8, 130.0, Color(0x33FDE047)),
            (.9, -.5, 90.0, Color(0x33FFFFFF)),
            (-.7, .7, 110.0, Color(0x3334D399)),
            (.8, .85, 150.0, Color(0x33FB923C)),
          ])
            Align(alignment: Alignment(x, y), child: IgnorePointer(child: Container(width: r * 2, height: r * 2, decoration: BoxDecoration(shape: BoxShape.circle, color: c)))),
          SafeArea(child: g == null ? (_host ? _setup() : _waiting()) : _playing(g)),
          Positioned.fill(child: IgnorePointer(child: Confetti(shot: _confetti))),
          if (_over && g != null) Positioned.fill(child: _endCard()),
        ]),
      ),
    );
  }

  /// Texto gordo con borde, estilo cartel de juguete.
  static const _ink = Color(0xFF2A1050); // el borde grueso de todo

  /// Botón redondo dibujado (casa, pausa, seguir, música, silencio); si la imagen faltara, el ícono de siempre.
  Widget _emo(String code, IconData icon, Color color) => Image.asset(
        'assets/gems/u_r_${const {'2b05': 'home', '23f8': 'pause', '25b6': 'play', '1f3b5': 'music', '1f507': 'mute'}[code]}.png',
        width: 48,
        height: 48,
        filterQuality: FilterQuality.medium,
        errorBuilder: (_, __, ___) => Icon(icon, color: color, size: 30),
      );

  Widget _title(String t, {double size = 34, Color color = Colors.white}) => Stack(children: [
        Text(t,
            textAlign: TextAlign.center,
            style: TextStyle(
                fontSize: size,
                fontWeight: FontWeight.w900,
                letterSpacing: 1,
                foreground: Paint()
                  ..style = PaintingStyle.stroke
                  ..strokeWidth = size * .32
                  ..strokeJoin = StrokeJoin.round
                  ..color = _ink)),
        Text(t, textAlign: TextAlign.center, style: TextStyle(fontSize: size, fontWeight: FontWeight.w900, letterSpacing: 1, color: color)),
      ]);

  /// Botón de caramelo: color fuerte, borde blanco y sombra dura.
  Widget _candy(String label, VoidCallback? onTap, {Color color = const Color(0xFF22C55E), String? image, double height = 60, bool on = true}) {
    final dark = HSLColor.fromColor(color).withLightness((HSLColor.fromColor(color).lightness - .2).clamp(0, 1)).toColor();
    final pill = gemArt['u_pill_${pillFor(color)}'];
    return GestureDetector(
      onTap: onTap,
      child: Opacity(
        opacity: onTap == null ? .45 : 1,
        child: CustomPaint(
          // el botón dibujado (apagado si la opción no está elegida)
          painter: pill == null ? null : Slice3(pill, !on),
          child: Container(
          height: height,
          padding: const EdgeInsets.symmetric(horizontal: 20),
          decoration: pill != null ? null : BoxDecoration(
            gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: const [0, .48, .52, 1],
                colors: on ? [Color.lerp(color, Colors.white, .55)!, Color.lerp(color, Colors.white, .2)!, color, dark] : const [Colors.white, Color(0xFFF1EAFE), Color(0xFFE4D9FB), Color(0xFFD6C8F5)]),
            borderRadius: BorderRadius.circular(height / 2),
            border: Border.all(color: _ink, width: 4),
            boxShadow: const [BoxShadow(color: _ink, offset: Offset(0, 6))],
          ),
          child: Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
            if (image != null) ...[Image.asset(_img(image), width: height * .6, height: height * .6), const SizedBox(width: 8)],
            Flexible(
              child: Text(label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: on || pill != null ? Colors.white : const Color(0xFF4C1D95), fontSize: height * .38, fontWeight: FontWeight.w900, shadows: on || pill != null ? const [Shadow(color: _ink, offset: Offset(0, 2.5)), Shadow(color: _ink, offset: Offset(1.5, 0)), Shadow(color: _ink, offset: Offset(-1.5, 0)), Shadow(color: _ink, offset: Offset(0, -1.5))] : null)),
            ),
          ]),
        ),
        ),
      ),
    );
  }

  Widget _panel(Widget child, {EdgeInsets pad = const EdgeInsets.all(16)}) => gemArt['u_panel_cream'] != null
      // el panel crema con borde de chocolate, estirado sin deformar las esquinas
      ? CustomPaint(painter: Slice9(gemArt['u_panel_cream']!, corner: 52, show: 34), child: Padding(padding: pad + const EdgeInsets.all(10), child: child))
      : Container(
        padding: pad,
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: .92),
          borderRadius: BorderRadius.circular(30),
          border: Border.all(color: _ink, width: 5),
          boxShadow: const [BoxShadow(color: _ink, offset: Offset(0, 8))],
        ),
        child: child,
      );

  Widget _back() => Align(
        alignment: Alignment.topLeft,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: GestureDetector(
            onTap: () => _over ? Navigator.pop(context) : Navigator.maybePop(context),
            child: _emo('2b05', Icons.arrow_back_rounded, const Color(0xFFF97316)),
          ),
        ),
      );

  Widget _logo() => Column(mainAxisSize: MainAxisSize.min, children: [
        Row(mainAxisSize: MainAxisSize.min, children: [
          for (final (n, a) in const [('p0', -.25), ('fx_cart', 0.0), ('p13', .25)])
            Transform.rotate(angle: a + sin(_tick / 9 + a * 6) * .08, child: Image.asset(_img(n), width: n == 'fx_cart' ? 96 : 60)),
        ]),
        _title('LA GÓNDOLA', size: 40, color: const Color(0xFFFDE047)),
        _title('¡juntá de a tres!', size: 18),
      ]);

  Widget _setup() {
    final options = _goals[_mode]!;
    String unit(int v) => switch (_mode) { 'time' => '$v min', 'points' => '$v pts', _ => '$v mov.' };
    return Stack(children: [
      _back(),
      Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 60, 20, 20),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              _logo(),
              const SizedBox(height: 22),
              _panel(Column(mainAxisSize: MainAxisSize.min, children: [
                Text(_online ? 'Sumar rivales de la compu' : '¿Contra quién?', style: const TextStyle(color: Color(0xFF4C1D95), fontSize: 20, fontWeight: FontWeight.w900)),
                const SizedBox(height: 10),
                Wrap(spacing: 8, runSpacing: 10, alignment: WrapAlignment.center, children: [
                  for (var n = 0; n <= 4 - (_online ? _room!.players.length : 1); n++)
                    _candy(n == 0 ? (_online ? 'Ninguno' : 'Solo') : '$n compu${n > 1 ? 's' : ''}', () => setState(() => _botCount = n), color: const Color(0xFF22C55E), height: 44, on: _botCount == n),
                ]),
                if (_botCount > 0) ...[
                  const SizedBox(height: 10),
                  Wrap(spacing: 8, runSpacing: 10, alignment: WrapAlignment.center, children: [
                    for (final (k, label) in const [(0, 'Tranqui'), (1, 'Normal'), (2, 'Rápida')])
                      _candy(label, () => setState(() => _botSkill = k), color: const Color(0xFFF97316), height: 40, on: _botSkill == k),
                  ]),
                ],
              ]), pad: const EdgeInsets.all(12)),
              const SizedBox(height: 14),
              if (_race)
                _panel(Column(mainAxisSize: MainAxisSize.min, children: [
                  const Text('¿Cómo se gana?', style: TextStyle(color: Color(0xFF4C1D95), fontSize: 20, fontWeight: FontWeight.w900)),
                  const SizedBox(height: 10),
                  Wrap(spacing: 8, runSpacing: 10, alignment: WrapAlignment.center, children: [
                    for (final (m, label, im, col) in const [
                      ('time', 'Tiempo', 'fx_clock', Color(0xFF0EA5E9)),
                      ('points', 'Puntos', 'fx_star', Color(0xFFF59E0B)),
                      ('moves', 'Movidas', 'fx_ok', Color(0xFFEC4899)),
                    ])
                      _candy(label, () => setState(() {
                            _mode = m;
                            _goal = _goals[m]![1];
                          }), color: col, image: im, height: 50, on: _mode == m),
                  ]),
                  const SizedBox(height: 14),
                  Wrap(spacing: 8, runSpacing: 10, alignment: WrapAlignment.center, children: [
                    for (final v in options) _candy(unit(v), () => setState(() => _goal = v), color: const Color(0xFF8B5CF6), height: 44, on: _goal == v),
                  ]),
                  const SizedBox(height: 10),
                  Text(
                      switch (_mode) {
                        'time' => 'Todos con los mismos estantes. Cuando se acaba el tiempo, gana quien juntó más puntos.',
                        'points' => 'Gana el primero que llega a $_goal puntos.',
                        _ => 'Cada uno tiene $_goal movidas: gana quien les saca más puntos.',
                      },
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Color(0xFF6D28D9), fontWeight: FontWeight.w700)),
                ]))
              else
                _panel(Column(mainAxisSize: MainAxisSize.min, children: [
                  Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Image.asset(_img('fx_trophy'), width: 40),
                    const SizedBox(width: 8),
                    Text('Vas por el nivel $_bestLevel', style: const TextStyle(color: Color(0xFF4C1D95), fontSize: 20, fontWeight: FontWeight.w900)),
                  ]),
                  const SizedBox(height: 6),
                  Text(
                      _botCount > 0
                          ? 'Las compus juegan tu mismo nivel. Vaciá la góndola antes que ellas y antes de que se acabe el tiempo. En cada nivel nuevo, el reloj y sus barras arrancan de cero.'
                          : 'Tocá un producto y después el estante, o arrastralo. Tres iguales juntos se van. ¡Vaciá la góndola antes de que se acabe el tiempo!',
                      textAlign: TextAlign.center, style: TextStyle(color: Color(0xFF6D28D9), fontWeight: FontWeight.w700)),
                ])),
              const SizedBox(height: 22),
              _candy(_race ? '¡EMPEZAR!' : '¡JUGAR!', () => _start(level: _race ? 1 : _bestLevel), image: 'fx_party', height: 72),
              if (!_race && _bestLevel > 1) ...[
                const SizedBox(height: 14),
                _candy('Desde el nivel 1', () => _start(level: 1), color: const Color(0xFF0EA5E9), height: 48),
              ],
            ]),
          ),
        ),
      ),
    ]);
  }

  Widget _waiting() => Stack(children: [
        _back(),
        Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            _logo(),
            const SizedBox(height: 24),
            _bar((_tick % 40) / 40, const Color(0xFF22C55E), width: 220),
            const SizedBox(height: 12),
            _title('${_room?.name(_room!.host) ?? ''} está acomodando los estantes…', size: 18),
          ]),
        ),
      ]);

  /// Barra de caramelo (rayada) para el tiempo o el avance.
  Widget _bar(double v, Color color, {double width = double.infinity, double height = 22}) => Container(
        width: width,
        height: height,
        decoration: BoxDecoration(color: const Color(0xFF3B1D6E), borderRadius: BorderRadius.circular(height / 2), border: Border.all(color: _ink, width: 4), boxShadow: const [BoxShadow(color: _ink, offset: Offset(0, 3))]),
        clipBehavior: Clip.antiAlias,
        child: Align(
          alignment: Alignment.centerLeft,
          child: FractionallySizedBox(
            widthFactor: v.clamp(0.0, 1.0),
            heightFactor: 1,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: const Alignment(-1, -1),
                  end: const Alignment(-.82, 1),
                  tileMode: TileMode.repeated,
                  colors: [color, color, Color.lerp(color, Colors.white, .45)!, Color.lerp(color, Colors.white, .45)!],
                  stops: const [0, .5, .5, 1],
                ),
              ),
            ),
          ),
        ),
      );

  /// Botón de ayuda con el contador en un globito, como en los juegos de góndola.
  Widget _help(String image, int n, VoidCallback? onTap, Color color) => GestureDetector(
        onTap: onTap,
        child: Opacity(
          opacity: onTap == null ? .5 : 1,
          child: Stack(clipBehavior: Clip.none, children: [
            Container(
              width: 62,
              height: 52,
              decoration: BoxDecoration(
                gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color.lerp(color, Colors.white, .35)!, color]),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: _ink, width: 4),
                boxShadow: const [BoxShadow(color: _ink, offset: Offset(0, 5))],
              ),
              child: Center(child: Image.asset(_img(image), width: 34)),
            ),
            Positioned(
              right: -6,
              top: -8,
              child: Container(
                width: 26,
                height: 26,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: const Color(0xFFEF4444), shape: BoxShape.circle, border: Border.all(color: _ink, width: 3)),
                child: Text(n < 0 ? '∞' : '$n', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: n < 0 ? 16 : 13)),
              ),
            ),
          ]),
        ),
      );

  Widget _badge(String image, String text, {Color color = const Color(0xFF7C3AED)}) => Container(
        padding: const EdgeInsets.fromLTRB(6, 4, 12, 4),
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(22), border: Border.all(color: _ink, width: 3.5), boxShadow: const [BoxShadow(color: _ink, offset: Offset(0, 4))]),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Image.asset(_img(image), width: 26, height: 26),
          const SizedBox(width: 5),
          Text(text, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 18, shadows: [Shadow(color: _ink, offset: Offset(0, 2))])),
        ]),
      );

  Widget _playing(Gondola g) {
    // reloj / avance
    double frac;
    String clock;
    var barColor = const Color(0xFF22C55E);
    if (!_race) {
      final left = max(0, _soloLimit - _secs);
      frac = left / _soloLimit;
      clock = '${left ~/ 60}:${(left % 60).toString().padLeft(2, '0')}';
    } else if (_mode == 'time') {
      final left = max(0, _goal * 60 - _secs);
      frac = left / (_goal * 60);
      clock = '${left ~/ 60}:${(left % 60).toString().padLeft(2, '0')}';
    } else if (_mode == 'points') {
      frac = _myScore / _goal;
      clock = '$_myScore / $_goal';
      barColor = const Color(0xFFF59E0B);
    } else {
      frac = 1 - _myMoves / _goal;
      clock = 'quedan ${max(0, _goal - _myMoves)}';
      barColor = const Color(0xFFEC4899);
    }
    if (frac < .25 && (!_race || _mode != 'points')) barColor = const Color(0xFFEF4444);
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(8, 6, 8, 0),
        child: Row(children: [
          GestureDetector(
            onTap: () => _over ? Navigator.pop(context) : Navigator.maybePop(context),
            child: _emo('2b05', Icons.arrow_back_rounded, const Color(0xFFF97316)),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Row(children: [
                _badge('fx_trophy', 'Nivel $_level', color: const Color(0xFF0EA5E9)),
                const SizedBox(width: 6),
                _badge('fx_star', '$_myScore', color: const Color(0xFFF59E0B)),
                const SizedBox(width: 6),
                if (g.combo > 1 && _pops.isNotEmpty) _badge('fx_fire', 'x${g.combo}', color: const Color(0xFFEF4444)),
              ]),
            ),
          ),
          if (!_race) ...[
            GestureDetector(
              onTap: _pause,
              child: _pausedAt == null ? _emo('23f8', Icons.pause_rounded, const Color(0xFF0EA5E9)) : _emo('25b6', Icons.play_arrow_rounded, const Color(0xFF0EA5E9)),
            ),
            const SizedBox(width: 6),
          ],
          GestureDetector(
            onTap: () async {
              await _audio.setMusic(!_audio.music);
              if (mounted) setState(() {});
            },
            child: _audio.music ? _emo('1f3b5', Icons.music_note_rounded, const Color(0xFFEC4899)) : _emo('1f507', Icons.music_off_rounded, const Color(0xFFEC4899)),
          ),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
        child: Row(children: [
          Transform.scale(
            scale: frac < .25 && (!_race || _mode == 'time') ? 1 + sin(_tick / 2).abs() * .25 : 1,
            child: Image.asset(_img(_race && _mode != 'time' ? (_mode == 'points' ? 'fx_star' : 'fx_ok') : 'fx_clock'), width: 30),
          ),
          const SizedBox(width: 6),
          Expanded(child: _bar(frac, barColor)),
          const SizedBox(width: 8),
          _title(clock, size: 17),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
        child: Row(children: [
          Image.asset(_img('fx_cart'), width: 30),
          const SizedBox(width: 6),
          Expanded(child: _bar(g.total == 0 ? 0 : 1 - g.left / g.total, const Color(0xFF22C55E), height: 18)),
          const SizedBox(width: 8),
          _title('${g.total == 0 ? 0 : (100 - g.left * 100 ~/ g.total)}%', size: 15),
        ]),
      ),
      if (_seats.length > 1)
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 0),
          child: Row(children: [
            // cada jugador es una barra de color que se va llenando a medida que vacía su góndola
            for (final (i, sId) in (_race ? ([..._seats]..sort((a, b) => (_score[b] ?? 0) - (_score[a] ?? 0))) : _seats).indexed)
              Expanded(
                child: Padding(
                  padding: EdgeInsets.only(left: i == 0 ? 0 : 5),
                  child: () {
                    final mine = sId == _me;
                    final col = const [Color(0xFF22C55E), Color(0xFFF97316), Color(0xFF0EA5E9), Color(0xFFEC4899)][_seats.indexOf(sId) % 4];
                    final pr = (mine ? _myProg : (_prog[sId] ?? 0)) / 100;
                    return Stack(alignment: Alignment.center, children: [
                      _bar(pr, col, height: 34),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                              !_race
                                  ? '${_name(sId)} ${(pr * 100).round()}%'
                                  : '${_name(sId)} ${mine ? _myScore : (_score[sId] ?? 0)}${_mode == 'moves' ? ' · ${max(0, _goal - (mine ? _myMoves : (_moves[sId] ?? 0)))}m' : ''}',
                              maxLines: 1,
                              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 13, shadows: [Shadow(color: Colors.black, blurRadius: 4)])),
                        ),
                      ),
                    ]);
                  }(),
                ),
              ),
          ]),
        ),
      Expanded(
        child: _pausedAt != null
            ? Center(
                child: _panel(Column(mainAxisSize: MainAxisSize.min, children: [
                  Image.asset(_img('fx_pause'), width: 80),
                  _title('EN PAUSA', size: 28, color: const Color(0xFFFDE047)),
                  const SizedBox(height: 12),
                  _candy('Seguir', _pause, image: 'fx_ok', height: 54),
                ])),
              )
            : _board(g),
      ),
      // piso de madera con las ayudas y la barra de racha
      Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [_th.$8, _th.$9]),
          border: Border(top: BorderSide(color: _th.$4, width: 4)),
        ),
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
        child: Row(children: [
          _help('fx_bulb', -1, _locked ? null : _showHint, const Color(0xFF0EA5E9)),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: () {
                final since = DateTime.now().millisecondsSinceEpoch - g.lastMatchMs;
                final live = g.combo > 0 && since < 5000;
                return Column(mainAxisSize: MainAxisSize.min, children: [
                  _title(live ? 'RACHA x${g.combo}' : 'RACHA', size: 15, color: live ? const Color(0xFFFDE047) : Colors.white),
                  const SizedBox(height: 4),
                  _bar(live ? 1 - since / 5000 : 0, const Color(0xFFFACC15), height: 16),
                ]);
              }(),
            ),
          ),
          _help('fx_magnet', _magnets, _locked || _magnets <= 0 ? null : _magnet, const Color(0xFFEF4444)),
          const SizedBox(width: 10),
          _help('fx_shuffle', _shuffles, _locked || _shuffles <= 0 ? null : _shuffle, const Color(0xFF8B5CF6)),
        ]),
      ),
    ]);
  }

  Widget _board(Gondola g) => LayoutBuilder(builder: (context, box) {
        final n = g.shelves;
        final cols = g.cols, rows = g.rows;
        int cx(int s) => g.cell[s].$1;
        int cy(int s) => g.cell[s].$2;
        final hasBelt = g.belt.isNotEmpty;
        final beltH = hasBelt ? min(78.0, box.maxHeight * .14) : 0.0;
        // el ancho manda; si sobra alto, los casilleros se estiran hacia arriba para aprovecharlo
        // casilleros anchos y bajos: apenas más altos que los productos (sin lugar desperdiciado arriba)
        const tall = .47; // alto / ancho
        final cw = min((box.maxWidth - 16) / cols, (box.maxHeight - beltH - 16) / rows / tall);
        final ch = cw * tall;
        final left = (box.maxWidth - cw * cols) / 2, top = beltH + (box.maxHeight - beltH - ch * rows) / 2;
        _bItem = beltH * .8;
        _bSpacing = _bItem * 1.45;
        _bLoop = max(box.maxWidth + _bSpacing * 2, g.belt.length * _bSpacing);
        _bSpeed = 38.0 + _level * 3;
        _beltRect = hasBelt ? Rect.fromLTWH(0, 0, box.maxWidth, beltH) : Rect.zero;
        _cw = cw;
        _ch = ch;
        _area = Rect.fromLTWH(left, top, cw * cols, ch * rows);
        final step = cw * .91 / 3; // lugar de cada producto (para tocar)
        final item = step * 1.04; // casi todo el ancho de su lugar: grandes pero separados // se dibujan un poco más grandes y se pisan apenas, como en una góndola llena
        // el primero y el último quedan pegados a los bordes de adentro; el del medio, al centro
        final inner0 = cw * .045, innerW = cw * .91;
        Offset slot(int s, int c) => Offset(left + cx(s) * cw + inner0 + (innerW - item) * c / 2, top + cy(s) * ch + ch * .93 - item);
        final drag = _drag, moving = drag != null && _dragMoved;
        final now = DateTime.now();
        return Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: (e) => _down(e.localPosition),
          onPointerMove: (e) => _moveFinger(e.localPosition),
          onPointerUp: (e) => _up(e.localPosition),
          onPointerCancel: (e) => setState(() => _drag = null),
          child: Stack(clipBehavior: Clip.none, children: [
            // la cinta: productos que pasan de largo; se agarran al pasar o se espera a que vuelvan
            if (hasBelt) ...[
              Positioned(
                left: 0,
                right: 0,
                top: beltH * .12,
                height: beltH * .84,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    border: const Border.symmetric(horizontal: BorderSide(color: Color(0xFFE5E7EB), width: 3)),
                    gradient: LinearGradient(
                      begin: Alignment(-1 - (_beltT * _bSpeed / 40) % 1 * .16, 0),
                      end: Alignment(-.84 - (_beltT * _bSpeed / 40) % 1 * .16, 0),
                      tileMode: TileMode.repeated,
                      colors: const [Color(0xFF475569), Color(0xFF475569), Color(0xFF334155), Color(0xFF334155)],
                      stops: const [0, .5, .5, 1],
                    ),
                  ),
                ),
              ),
              for (var i = 0; i < g.belt.length; i++)
                if (g.belt[i] >= 0 && !(moving && drag == (-1, i)))
                  () {
                    final picked = _sel == (-1, i) || _hint.contains((-1, i));
                    return Positioned(
                      left: _beltX(i) - (picked ? _bItem * .1 : 0),
                      top: beltH * .12 - (picked ? _bItem * .12 : 0) + sin(_tick / 5 + i) * beltH * .03,
                      width: _bItem * (picked ? 1.2 : 1),
                      height: _bItem * (picked ? 1.2 : 1),
                      child: DecoratedBox(
                        decoration: picked ? const BoxDecoration(shape: BoxShape.circle, boxShadow: [BoxShadow(color: Color(0xCCFDE047), blurRadius: 18, spreadRadius: 2)]) : const BoxDecoration(),
                        child: Image.asset(_img('p${g.belt[i]}')),
                      ),
                    );
                  }(),
            ],
            // el mueble de madera clara (un marco por casillero: sirve para cualquier forma)
            for (var s = 0; s < n; s++)
              Positioned(
                left: left + cx(s) * cw - 5,
                top: top + cy(s) * ch - 5,
                width: cw + 10,
                height: ch + 10,
                child: const DecoratedBox(decoration: BoxDecoration(color: Color(0x55000000), borderRadius: BorderRadius.all(Radius.circular(10)))),
              ),
            for (var s = 0; s < n; s++)
              Positioned(
                left: left + cx(s) * cw - 4,
                top: top + cy(s) * ch - 6,
                width: cw + 8,
                height: ch + 8,
                child: DecoratedBox(decoration: BoxDecoration(color: _th.$4, borderRadius: const BorderRadius.all(Radius.circular(9)))),
              ),
            // casilleros: fondo marrón, sombra arriba y la tabla abajo
            for (var s = 0; s < n; s++)
              Positioned(
                left: left + cx(s) * cw + cw * .035,
                top: top + cy(s) * ch + ch * .035,
                width: cw * .93,
                height: ch * .93,
                child: Container(
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [_th.$5, Color.lerp(_th.$5, _th.$6, .7)!, _th.$6], stops: const [0, .35, 1]),
                    borderRadius: BorderRadius.circular(cw * .04),
                    border: _hint.any((h) => h.$1 == s) ? Border.all(color: const Color(0xFF4ADE80), width: cw * .035) : null,
                  ),
                  child: Align(
                    alignment: Alignment.bottomCenter,
                    child: Container(height: ch * .09, color: _th.$7),
                  ),
                ),
              ),
            // la fila de atrás: siluetas oscuras, un poco más arriba
            for (var s = 0; s < n; s++)
              if (g.back(s) != null)
                for (var c = 0; c < 3; c++)
                  if (g.back(s)![c] >= 0)
                    Positioned(
                      left: slot(s, c).dx + item * .1,
                      top: slot(s, c).dy - item * .16,
                      width: item * .9,
                      height: item * .9,
                      child: Image.asset(_img('p${g.back(s)![c]}'), color: Color.lerp(_th.$5, Colors.black, .35)!.withValues(alpha: .9), colorBlendMode: BlendMode.srcATop),
                    ),
            // la fila de adelante (con rebote de gelatina al caer o al pasar adelante)
            for (var s = 0; s < n; s++)
              for (var c = 0; c < 3; c++)
                if (g.front(s)[c] >= 0 && !(moving && drag == (s, c)))
                  () {
                    final picked = _sel == (s, c) || _hint.contains((s, c));
                    final bob = picked ? sin(_tick / 3) * item * .06 : 0.0;
                    var (jx, jy) = _jelly(_landAt[(s, c)], now);
                    if (jx == 1) (jx, jy) = _jelly(_revealAt[s]?.add(Duration(milliseconds: c * 60)), now, amp: .22);
                    if (picked) {
                      // elegido: late como gelatina
                      final w = sin(_tick / 2.2) * .07;
                      jx = 1 + w;
                      jy = 1 - w;
                    }
                    if (jx == 1 && !picked) {
                      // cada tanto, alguno pega un saltito (para que la góndola se vea viva)
                      final beat = (_tick ~/ 4 + s * 7 + c * 13) % 97;
                      if (beat < 4) {
                        final w = sin(beat / 4 * pi) * .09;
                        jx = 1 - w;
                        jy = 1 + w;
                      }
                    }
                    final shakeMs = now.difference(_shakeT).inMilliseconds;
                    final shake = _shakeAt == (s, c) && shakeMs < 350 ? sin(shakeMs / 22) * item * .12 * (1 - shakeMs / 350) : 0.0;
                    return Positioned(
                      left: slot(s, c).dx - (picked ? item * .09 : 0) + shake,
                      top: slot(s, c).dy - (picked ? item * .24 : 0) + bob,
                      width: item * (picked ? 1.18 : 1),
                      height: item * (picked ? 1.18 : 1),
                      child: Transform(
                        alignment: Alignment.bottomCenter,
                        transform: Matrix4.diagonal3Values(jx, jy, 1),
                        child: DecoratedBox(
                          decoration: picked
                              ? const BoxDecoration(shape: BoxShape.circle, boxShadow: [BoxShadow(color: Color(0xCCFDE047), blurRadius: 18, spreadRadius: 2)])
                              : (Gondola.isBomb(g.front(s)[c])
                                  // explosivo: resplandor rojo que late
                                  ? BoxDecoration(shape: BoxShape.circle, boxShadow: [BoxShadow(color: Color.fromARGB((120 + 110 * sin(_tick / 2.4).abs()).round(), 255, 40, 20), blurRadius: 14 + 8 * sin(_tick / 2.4).abs(), spreadRadius: 1)])
                                  : const BoxDecoration()),
                          child: Gondola.isBomb(g.front(s)[c])
                              ? Image.asset(_img('p${g.front(s)[c]}'), color: Color.fromARGB((70 * sin(_tick / 2.4).abs()).round(), 255, 0, 0), colorBlendMode: BlendMode.srcATop)
                              : Image.asset(_img('p${g.front(s)[c]}')),
                        ),
                      ),
                    );
                  }(),
            // candaditos: el producto no se mueve hasta que le traigan sus dos iguales
            for (var s = 0; s < n; s++)
              for (var c = 0; c < 3; c++)
                if (g.front(s)[c] >= 0 && g.pinned(s, c))
                  Positioned(
                    left: slot(s, c).dx + item * .56,
                    top: slot(s, c).dy + item * .5,
                    width: item * .46,
                    height: item * .46,
                    child: IgnorePointer(child: Image.asset(_img('fx_lock'))),
                  ),
            // trabados: vidrio (se rompe con una jugada de al lado) o cadena con candado y contador
            for (var s = 0; s < n; s++)
              if (g.lock[s] > 0)
                Positioned(
                  left: left + cx(s) * cw + cw * .035,
                  top: top + cy(s) * ch + ch * .035,
                  width: cw * .93,
                  height: ch * .93,
                  child: IgnorePointer(
                    child: g.glass[s]
                        ? Container(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(cw * .04),
                              border: Border.all(color: const Color(0xCCFFFFFF), width: 2),
                              gradient: const LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [Color(0x99FFFFFF), Color(0x44BAE6FD), Color(0x88FFFFFF), Color(0x44BAE6FD), Color(0x77FFFFFF)],
                                stops: [0, .3, .45, .7, 1],
                              ),
                            ),
                          )
                        : Container(
                            decoration: BoxDecoration(color: const Color(0x99332211), borderRadius: BorderRadius.circular(cw * .04)),
                            child: Stack(alignment: Alignment.center, children: [
                              Positioned.fill(child: Opacity(opacity: .85, child: Image.asset(_img('fx_chain'), fit: BoxFit.contain))),
                              Image.asset(_img('fx_lock'), width: ch * .7),
                              Align(
                                alignment: const Alignment(.85, -.85),
                                child: Container(
                                  width: ch * .4,
                                  height: ch * .4,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(color: const Color(0xFFF97316), shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 2)),
                                  child: Text('${g.lock[s]}', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: ch * .24)),
                                ),
                              ),
                            ]),
                          ),
                  ),
                ),
            // puertas cerradas: el casillero quedó vacío y ya no se usa
            for (var s = 0; s < n; s++)
              if (g.closed[s])
                Positioned(
                  left: left + cx(s) * cw + cw * .035,
                  top: top + cy(s) * ch + ch * .035,
                  width: cw * .93,
                  height: ch * .93,
                  child: IgnorePointer(
                    child: Row(children: [
                      for (final right in const [false, true])
                        Expanded(
                          child: Transform(
                            // las dos hojas se cierran desde los costados y rebotan al tocar
                            alignment: right ? Alignment.centerRight : Alignment.centerLeft,
                            transform: Matrix4.diagonal3Values(
                                () {
                                  final t = _closeAt[s] == null ? 1.0 : (now.difference(_closeAt[s]!).inMilliseconds / 450).clamp(0.0, 1.0);
                                  return Curves.bounceOut.transform(t);
                                }(),
                                1,
                                1),
                          child: Container(
                            margin: const EdgeInsets.all(1),
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFFFCD9A5), Color(0xFFE9A862)]),
                              borderRadius: BorderRadius.circular(cw * .03),
                              border: Border.all(color: const Color(0xFFB7793A), width: 2),
                            ),
                            alignment: right ? const Alignment(-.75, 0) : const Alignment(.75, 0),
                            child: Container(width: cw * .06, height: cw * .06, decoration: const BoxDecoration(color: Color(0xFF8B5A2B), shape: BoxShape.circle)),
                          ),
                          ),
                        ),
                    ]),
                  ),
                ),
            // recién abiertos: estallido
            for (final o in _opens)
              () {
                final t = (now.difference(o.$2).inMilliseconds / 500).clamp(0.0, 1.0);
                return Positioned(
                  left: left + cx(o.$1) * cw,
                  top: top + cy(o.$1) * ch,
                  width: cw,
                  height: ch,
                  child: IgnorePointer(child: Opacity(opacity: 1 - t, child: Transform.scale(scale: .6 + t, child: Image.asset(_img('fx_boom'))))),
                );
              }(),
            // los tres que se van: saltan, crecen y se apagan, con chispas
            for (final p in _pops)
              () {
                final t = (now.difference(p.at).inMilliseconds / 600).clamp(0.0, 1.0);
                final px = left + cx(p.shelf) * cw + cw / 2, py = top + cy(p.shelf) * ch + ch * .5;
                final w = max(cw, 130.0);
                return Positioned(
                  left: px - w / 2,
                  top: py - w / 2 - t * ch * .35,
                  width: w,
                  height: w,
                  child: IgnorePointer(
                    child: Opacity(
                      opacity: 1 - t,
                      child: Stack(alignment: Alignment.center, children: [
                        Transform.rotate(angle: t * 2, child: Image.asset(_img('fx_spark'), width: w * (.5 + t * .6))),
                        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                          for (final k in p.kinds) Transform.scale(scale: 1 + t * .5, child: Image.asset(_img('p$k'), width: w * .26)),
                        ]),
                        for (final (ax, ay) in const [(-.8, -.3), (.8, -.5), (.2, .8)])
                          Align(alignment: Alignment(ax * (.4 + t * .6), ay * (.4 + t * .6)), child: Image.asset(_img('fx_star'), width: w * .16)),
                        Align(alignment: const Alignment(0, -.95), child: _title('+${p.pts}${p.combo > 1 ? '  ¡x${p.combo}!' : ''}${_race ? '' : '  +3 s'}', size: 20, color: const Color(0xFFFDE047))),
                      ]),
                    ),
                  ),
                );
              }(),
            // el que se está arrastrando
            if (moving && _kindAt(drag!) >= 0)
              Positioned(
                left: _dragAt.dx - item * .8,
                top: _dragAt.dy - item * 1.3,
                width: item * 1.6,
                height: item * 1.6,
                child: IgnorePointer(
                  child: Transform.rotate(
                    angle: sin(_tick / 2.5) * .12,
                    child: Transform(alignment: Alignment.topCenter, transform: Matrix4.diagonal3Values(1 - sin(_tick / 2) * .05, 1 + sin(_tick / 2) * .05, 1), child: Image.asset(_img('p${_kindAt(drag)}'))),
                  ),
                ),
              ),
            // festejo de tablero vacío
            if (_levelUpAt != null)
              Positioned.fill(
                child: IgnorePointer(
                  child: Center(
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Transform.scale(scale: 1 + sin(_tick / 2) * .08, child: Image.asset(_img('fx_party'), width: 120)),
                      _title('¡GÓNDOLA VACÍA!', size: 30, color: const Color(0xFFFDE047)),
                      _title('+50', size: 26),
                    ]),
                  ),
                ),
              ),
            if (_myMovesOut && !_over)
              Positioned.fill(child: IgnorePointer(child: Center(child: _panel(_title('¡Sin movidas! Esperando a los demás…', size: 18, color: const Color(0xFFFDE047)))))),
          ]),
        );
      });

  Widget _endCard() {
    final won = _race ? _winner == _me : _won;
    final tie = _race && _winner == 'empate';
    final rank = [..._seats]..sort((a, b) => (_score[b] ?? 0) - (_score[a] ?? 0));
    return Container(
      color: const Color(0x994C1D95),
      alignment: Alignment.center,
      padding: const EdgeInsets.all(20),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: _panel(Column(mainAxisSize: MainAxisSize.min, children: [
          Transform.scale(scale: 1 + sin(_tick / 4) * .05, child: Image.asset(_img(won ? 'fx_trophy' : (tie ? 'fx_ok' : 'fx_clock')), width: 96)),
          _title(
              _race ? (won ? '¡GANASTE!' : (tie ? '¡EMPATE!' : 'Ganó ${_name(_winner ?? '')}')) : (_winner != null ? '${_name(_winner!)} vació su góndola antes' : '¡Se acabó el tiempo!'),
              size: 28,
              color: const Color(0xFFFDE047)),
          const SizedBox(height: 10),
          if (_race)
            for (var i = 0; i < rank.length; i++)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(children: [
                  Text('${i + 1}.', style: const TextStyle(color: Color(0xFF4C1D95), fontWeight: FontWeight.w900, fontSize: 18)),
                  const SizedBox(width: 8),
                  Expanded(child: Text(_name(rank[i]), style: const TextStyle(color: Color(0xFF4C1D95), fontWeight: FontWeight.w800, fontSize: 18))),
                  Image.asset(_img('fx_star'), width: 22),
                  Text(' ${_score[rank[i]] ?? 0}', style: const TextStyle(color: Color(0xFF4C1D95), fontWeight: FontWeight.w900, fontSize: 18)),
                ]),
              )
          else
            Text('Quedaste en el nivel $_level con $_myScore puntos. Se guarda: la próxima seguís desde acá.', textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFF4C1D95), fontWeight: FontWeight.w800, fontSize: 17)),
          const SizedBox(height: 16),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Flexible(child: _candy('Salir', () => Navigator.maybePop(context), color: const Color(0xFFF97316), height: 52)),
            const SizedBox(width: 12),
            if (_host) Flexible(child: _candy(_race ? 'Revancha' : 'Reintentar', _again, image: 'fx_party', height: 52)),
          ]),
        ])),
      ),
    );
  }
}


/// Rival de la compu: juega de verdad su propia góndola (los mismos tableros), a su ritmo.
class _Bot {
  final int seed, skill;
  final Random r;
  int level, base = 0, movesBase = 0;
  /// Por niveles: cuando termina su góndola se queda ahí (ganó el nivel); si no, sigue con la que viene.
  final bool ladder;
  late Gondola g = Gondola(seed, level);
  DateTime next = DateTime.now().add(const Duration(seconds: 2));
  _Bot(this.seed, this.skill, this.r, {this.level = 1, this.ladder = false});

  int get score => base + g.score;
  int get moves => movesBase + g.moves;

  void play() {
    final now = DateTime.now();
    if (now.isBefore(next) || (ladder && g.done)) return;
    // más hábil = piensa menos y ve más seguido la jugada buena
    // en los niveles altos piensan un poco más rápido
    final ms = (const [2600, 1700, 1050][skill] * max(.6, 1 - level * .03)).round();
    next = now.add(Duration(milliseconds: ms ~/ 2 + r.nextInt(ms)));
    if (g.stuck) g.shuffle(r);
    // más hábil = se equivoca menos
    final m = r.nextDouble() < const [.6, .8, .95][skill] ? g.smart(r) : null;
    if (m != null) {
      g.move(m[0], m[1], m[2], m[3], nowMs: now.millisecondsSinceEpoch);
    } else {
      final from = [for (var i = 0; i < g.belt.length; i++) if (g.belt[i] >= 0) (-1, i), for (var s = 0; s < g.shelves; s++) for (var c = 0; c < 3; c++) if (g.usable(s) && g.front(s)[c] >= 0) (s, c)];
      final to = [for (var s = 0; s < g.shelves; s++) for (var c = 0; c < 3; c++) if (g.usable(s) && g.front(s)[c] < 0) (s, c)];
      if (from.isNotEmpty && to.isNotEmpty) {
        final f = from[r.nextInt(from.length)], t = to[r.nextInt(to.length)];
        g.move(f.$1, f.$2, t.$1, t.$2, nowMs: now.millisecondsSinceEpoch);
      }
    }
    if (g.done && !ladder) {
      base += g.score + 50;
      movesBase += g.moves;
      level++;
      g = Gondola(seed, level);
    }
  }
}
