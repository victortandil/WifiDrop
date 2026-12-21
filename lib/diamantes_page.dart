import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'diamantes.dart';
import 'game_art.dart';
import 'game_fx.dart';
import 'game_page.dart';
import 'games.dart';
import 'live_room.dart';
import 'main.dart';

/// Diamantes: alinear tres o más gemas iguales. Solo (clásico, contrarreloj o relax)
/// o contra hasta 3 rivales, reales o de la compu: por tiempo, a un puntaje o con movidas contadas.
class DiamantesPage extends StatefulWidget {
  final String peerId, mid;
  final bool solo;
  const DiamantesPage({super.key, required this.peerId, required this.mid, this.solo = false});

  /// Para las capturas automáticas: '1' arranca directo una partida ('' = pantalla de armado).
  static String demo = '';

  @override
  State<DiamantesPage> createState() => _DiamantesPageState();
}

class _Spark {
  final Offset at, vel;
  final Color color;
  final double born, size;
  _Spark(this.at, this.vel, this.color, this.born, this.size);
}

class _Float {
  final Offset at;
  final String text;
  final double born, size;
  final Color color;
  _Float(this.at, this.text, this.born, this.size, this.color);
}

class _Beam {
  final int kind, cell; // 1 anillo de llama, 2 rayo de estrella, 3 destello de cubo
  final double born;
  _Beam(this.kind, this.cell, this.born);
}

class _DiamantesPageState extends State<DiamantesPage> with SingleTickerProviderStateMixin {
  static const n = Diamantes.n;
  final _audio = GameAudio.instance;
  final _rnd = Random();
  LiveRoom? _room;
  StreamSubscription? _sub;
  late final Ticker _ticker;
  double _now = 0; // segundos desde que se abrió la pantalla
  int _frame = 0;

  // armado
  String _solo = 'classic'; // classic · time · relax
  String _mode = 'time'; // contra otros: time · points · moves
  int _goal = 3;
  static const _goals = {
    'time': [2, 3, 5],
    'points': [3000, 6000, 10000],
    'moves': [20, 30, 50],
  };
  int _botCount = 0, _botSkill = 1;
  final Map<String, _GemBot> _bots = {};
  Map<String, int> _best = {};

  // partida
  Diamantes? _g;
  int _seed = 0, _level = 1, _levelBase = 0;
  double _bar = .5; // contrarreloj
  DateTime? _startAt, _pausedAt;
  bool _over = false, _endShown = false, _won = false;
  String? _winner, _endWhy;
  List<String> _seats = [];
  Map<String, int> _score = {}, _moves = {};
  Map<String, bool> _done = {};
  int _confetti = 0;
  double _lastNet = 0;

  // lo que se ve (el motor ya resolvió la jugada; esto la va mostrando)
  List<int> _dc = [], _ds = [];
  Path? _shapePath;
  String _shapeKey = '';
  List<GemStep> _steps = [];
  int _si = 0;
  int _phase = 0; // 0 quieto · 1 cambiando · 2 se van · 3 caen · 4 vuelve (no servía)
  double _t0 = 0;
  int _sa = -1, _sb = -1;
  int _sel = -1;
  List<int>? _hint;
  final List<ui.Image?> _arrowImg = [null, null]; // las flechas de la pista: ↔ y ↕
  double _hintAt = -10, _idleAt = 0, _levelUpAt = -10, _shuffleAt = -10;
  final List<_Spark> _sparks = [];
  final List<_Float> _floats = [];
  final List<_Beam> _beams = [];
  int _shownScore = 0;
  String _cheer = '';
  double _cheerAt = -10;

  // dedo
  Rect _board = Rect.zero;
  int _downCell = -1;
  Offset _downAt = Offset.zero;

  static const _durSwap = .15, _durClear = .26, _durFall = .36;

  String get _me => appState.me.id;
  bool get _online => !widget.solo && _room != null;
  bool get _vs => _online || _botCount > 0;
  bool get _host => widget.solo || (_room?.isHost ?? true);
  String _name(String id) => id == _me ? 'Vos' : (id.startsWith('cpu') ? const ['Compu Ana', 'Compu Beto', 'Compu Cata'][int.parse(id.substring(3)) % 3] : (_room?.name(id) ?? 'Jugador'));
  int get _secs => _startAt == null ? 0 : (_pausedAt ?? DateTime.now()).difference(_startAt!).inSeconds;
  /// Forma del tablero: solo, cambia en cada nivel (el primero es el cuadrado entero); entre varios, sale de la semilla.
  int get _shape => _vs ? _seed % Diamantes.shapes.length : ((_level - 1) ~/ 3) % Diamantes.shapes.length;

  /// Gemas trabadas (solo): desde el nivel 2 hay congeladas, y desde el 4 algunas con cadena.
  int get _frozen => 0; // sin gemas trabadas (el motor las sigue sabiendo manejar)
  bool get _chains => _vs || _level >= 4;
  Diamantes _newBoard(int seed) => Diamantes(seed, shape: _shape, frozen: _frozen, chains: _chains, gifts: 3);

  // ayudas: martillo, rayo, mezclar e imán
  final Map<String, int> _tools = {'hammer': 0, 'zap': 0, 'mix': 0, 'magnet': 0};
  String? _tool; // la que está elegida, esperando que toquen una gema
  static const _toolInfo = {
    'hammer': ('🔨', 'Martillo: tocá la casilla que querés romper', Color(0xFFB45309)),
    'zap': ('⚡', 'Rayo: tocá una gema y se van todas las de ese color', Color(0xFFCA8A04)),
    'mix': ('🔀', 'Mezclar', Color(0xFF0D9488)),
    'magnet': ('🧲', 'Imán: tocá una gema y las de su color se juntan a su alrededor', Color(0xFFBE123C)),
  };

  void _pressTool(String t) {
    final g = _g;
    if (g == null || _locked || (_tools[t] ?? 0) <= 0) return;
    // mezclar necesita el tablero quieto; las otras se pueden usar aunque haya piezas cayendo
    if (_busy && (t == 'mix' || (_phase != 2 && _phase != 3))) return;
    _audio.play('tap', volume: .4);
    if (t == 'mix') {
      _tools[t] = _tools[t]! - 1;
      _saveProgress();
      _tool = null;
      _sel = -1;
      _hint = null;
      g.reshuffle();
      _dc = [...g.color];
      _ds = [...g.special];
      _shuffleAt = _now;
      _audio.play('g_shuffle');
      return;
    }
    _tool = _tool == t ? null : t;
    _sel = -1;
  }

  void _useTool(int c) {
    final g = _g!, t = _tool!;
    if (t != 'hammer' && (g.color[c] < 0 || g.color[c] >= Diamantes.colors)) return; // rayo e imán necesitan una gema de color
    if (_busy) {
      // en plena animación: lo que hace la ayuda se suma a la cola y se ve apenas termina lo anterior
      final more = switch (t) { 'hammer' => g.hammer(c), 'zap' => g.zap(c), _ => g.magnet(c) };
      _tools[t] = _tools[t]! - 1;
      _saveProgress();
      _tool = null;
      _sel = -1;
      _hint = null;
      _steps = [..._steps, ...more];
      if (t == 'magnet') _holdQueue = true; // el imán reacomoda todo: hasta que se vea, no se toca nada más
      _audio.play(const {'hammer': 'g_pop2', 'zap': 'g_power', 'magnet': 'g_unlock'}[t] ?? 'boom', volume: .8);
      return;
    }
    // la foto de antes, para que con el imán se vea a las gemas volar hasta su lugar
    _dc = [...g.color];
    _ds = [...g.special];
    final steps = switch (t) { 'hammer' => g.hammer(c), 'zap' => g.zap(c), _ => g.magnet(c) };
    _fly = t == 'magnet' ? {...g.lastFly} : {};
    _tools[t] = _tools[t]! - 1;
    _saveProgress();
    _tool = null;
    _sel = -1;
    _hint = null;
    _steps = steps;
    _si = 0;
    _audio.play(const {'hammer': 'g_pop2', 'zap': 'g_power', 'magnet': 'g_unlock'}[t] ?? 'boom', volume: .8);
    if (_fly.isNotEmpty) {
      _phase = 5;
      _t0 = _now;
    } else if (steps.isEmpty) {
      _settled(g);
    } else {
      _startClear();
    }
  }

  Map<int, int> _fly = {};
  static const _durFly = .55;

  Widget _toolBtn(String t) {
    final left = _tools[t] ?? 0, on = _tool == t;
    return GestureDetector(
      onTap: () => setState(() => _pressTool(t)),
      child: Opacity(
        opacity: left > 0 ? 1 : .4,
        child: Stack(clipBehavior: Clip.none, children: [
          Container(
            width: 60,
            height: 60,
            alignment: Alignment.center,
            // el aro dorado (celeste cuando la ayuda está elegida)
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: const Color(0xFFFFF1D6),
              image: DecorationImage(image: AssetImage('assets/gems/${on ? 'u_ring_blue' : 'u_ring'}.png'), fit: BoxFit.fill),
              boxShadow: [BoxShadow(color: on ? Colors.white : _ink, offset: on ? Offset.zero : const Offset(0, 4), blurRadius: on ? 14 : 0)],
            ),
            // el emoji de cada ayuda (si la imagen faltara, queda el dibujo de antes)
            child: Image.asset(
              'assets/gems/t_$t.png',
              width: 42,
              height: 42,
              filterQuality: FilterQuality.medium,
              errorBuilder: (_, __, ___) => t == 'magnet'
                  ? const SizedBox(width: 30, height: 30, child: CustomPaint(painter: _MagnetIcon()))
                  : Icon(const {'hammer': Icons.gavel_rounded, 'zap': Icons.bolt_rounded, 'mix': Icons.shuffle_rounded}[t], color: Colors.white, size: 32),
            ),
          ),
          Positioned(
            right: -4,
            top: -4,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              decoration: BoxDecoration(color: const Color(0xFFEF4444), borderRadius: BorderRadius.circular(12), border: Border.all(color: _ink, width: 3)),
              child: Text('$left', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 14)),
            ),
          ),
        ]),
      ),
    );
  }

  /// Fondo: cambia en cada nivel.
  int get _scene => _g == null ? 0 : (_vs ? _seed % _scenes.length : (_level - 1) % _scenes.length);

  /// Qué paisaje va de fondo.
  int get _bg {
    if (_g == null) return 0;
    final t = _vs ? _seed % gemThemes : (_level - 1) % gemThemes;
    final second = !_vs && ((_level - 1) ~/ gemThemes).isOdd;
    return second ? const [4, 5, 2, 3][t] : t;
  }

  int get _need => 1000 + _level * 500; // puntos para pasar de nivel (con las cadenas y diagonales se junta rápido)

  // objetivo del nivel (solo, sin reloj): romper todo el hielo; en Clásico, con las movidas contadas
  int _iceStart = 0, _levelMoves0 = 0;
  int get _iceLeft => _g?.ice.fold<int>(0, (a, b) => a + b) ?? 0;
  bool get _limited => !_vs && _solo == 'classic';
  int get _budget => 30;
  int get _movesLeft => max(0, _budget - ((_g?.moves ?? 0) - _levelMoves0));
  void _levelInit() {
    _iceStart = _iceLeft;
    _levelMoves0 = _g?.moves ?? 0;
  }

  // también mientras llueve el tablero (nivel nuevo o mezcla): no se juega hasta que todo esté en su lugar
  bool get _busy => _phase != 0 || _now - _shuffleAt < 1.0;
  bool get _movesOut => _vs && _mode == 'moves' && (_g?.moves ?? 0) >= _goal;
  bool get _locked => _g == null || _over || _pausedAt != null || _movesOut;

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
    _audio.startMusic('music');
    if (!widget.solo) {
      final g = _game;
      if (g != null) {
        _room = LiveRoom.of(g, widget.mid, _me)..start();
        _sub = _room!.stream.listen(_onLive);
      }
    }
    // los dibujos de las piezas (4 juegos de 7), las especiales y la bomba (se cargan una vez)
    loadArt([
      for (var th = 0; th < gemThemes; th++)
        for (var k = 0; k < Diamantes.colors; k++) 'p_${th}_$k',
      's_flame', 's_star', 's_cross', 's_nova',
      for (var th = 0; th < gemThemes; th++) ...['s_bomb_$th', 's_cube_$th'],
      for (var k = 0; k < Diamantes.colors; k++) ...['s_rowr_$k', 's_colr_$k'],
      'u_medal_gold', 'u_medal_silver', 'u_ribbon_blue', 'u_ribbon_gold',
      for (final c in artPills.values) 'u_pill_$c',
      'u_panel', 'u_ribbon_red', 'u_star_off', 'u_star_on',
      'u_tile_0', 'u_tile_2', 'u_tile_3',
    ], () {
      if (mounted) setState(() {}); // la pantalla de armado no se redibuja sola
    });
    // las flechas de la pista: ↔ si las gemas están lado a lado, ↕ si están una sobre otra
    for (final (k, code) in const [(0, '2194'), (1, '2195')]) {
      rootBundle.load('assets/gems/e_$code.png').then((d) async {
        final codec = await ui.instantiateImageCodec(d.buffer.asUint8List());
        final img = (await codec.getNextFrame()).image;
        if (mounted) _arrowImg[k] = img;
      }).catchError((_) {});
    }
    SharedPreferences.getInstance().then((p) {
      if (!mounted) return;
      setState(() {
        _best = {for (final m in ['classic', 'time', 'relax']) m: p.getInt('gemsBest_$m') ?? 0};
        for (final m in ['classic', 'relax']) {
          _savedLevel[m] = p.getInt('gemsLevel_$m') ?? 1;
          _savedScore[m] = p.getInt('gemsScore_$m') ?? 0;
          final t = [for (final x in (p.getString('gemsTools_$m') ?? '').split(',')) int.tryParse(x)];
          if (t.length == 4 && !t.contains(null)) _savedTools[m] = [for (final x in t) x!.clamp(0, 5).toInt()];
        }
      });
    });
    _ticker = createTicker(_tick)..start();
    if (DiamantesPage.demo.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _start();
        final l = int.tryParse(DiamantesPage.demo) ?? 1;
        if (l > 1) {
          // para las capturas: un nivel más alto (otro fondo y otra forma)
          _level = l;
          final g = _g = _newBoard(_seed);
          _levelInit();
          _dc = [...g.color];
          _ds = [...g.special];
        }
        if (DiamantesPage.demo == 'esp') {
          for (final (cellI, v) in const [(46, 1), (48, 2), (56, 1)]) {
            _g!.ice[cellI] = v;
          }
          // para las capturas: una de cada especial, en fila
          final g = _g!;
          g.special[11] = Diamantes.rocketH;
          g.special[14] = Diamantes.rocketV;
          for (final (k, sp) in const [(0, 1), (1, 4), (2, 2), (3, 5), (4, 3), (5, 6)]) {
            g.special[30 + k] = sp;
            g.color[30 + k] = sp == Diamantes.hyper ? Diamantes.cube : (sp == Diamantes.bomb ? Diamantes.bombC : Diamantes.spC);
          }
          g.color[11] = g.color[14] = Diamantes.spC;
          _dc = [...g.color];
          _ds = [...g.special];
          _sel = 33;
        }
        if (DiamantesPage.demo == 'ayuda') _help();
        if (DiamantesPage.demo == 'fin') setState(() => _end('Se acabaron las movidas'));
      });
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _sub?.cancel();
    _room?.dispose();
    _audio.stopMusic();
    super.dispose();
  }

  // ---------------- partida ----------------
  void _start() {
    _seed = _rnd.nextInt(1 << 30);
    _begin();
    _send();
  }

  // nivel y puntos guardados (Clásico y Relax siguen donde quedaron)
  final Map<String, int> _savedLevel = {}, _savedScore = {};
  bool get _keeps => !_vs && _solo != 'time';

  Future<void> _saveProgress({bool clear = false}) async {
    if (!_keeps) return;
    final lv = clear ? 1 : _level, sc = clear ? 0 : _levelBase;
    _savedLevel[_solo] = lv;
    _savedScore[_solo] = sc;
    if (clear) {
      _tools.updateAll((k, v) => k == 'zap' || k == 'magnet' ? 2 : 3);
    }
    _savedTools[_solo] = [for (final k in _toolInfo.keys) _tools[k] ?? 0];
    try {
      final p = await SharedPreferences.getInstance();
      await p.setInt('gemsLevel_$_solo', lv);
      await p.setInt('gemsScore_$_solo', sc);
      await p.setString('gemsTools_$_solo', _savedTools[_solo]!.join(','));
    } catch (_) {}
  }

  /// Las ayudas que quedan también se guardan (Clásico y Relax).
  final Map<String, List<int>> _savedTools = {};

  void _begin() {
    _level = _keeps ? (_savedLevel[_solo] ?? 1) : 1;
    final g = _g = _newBoard(_keeps ? _seed + _level * 101 : _seed);
    if (_keeps) g.score = _savedScore[_solo] ?? 0;
    _levelInit();
    _dc = [...g.color];
    _ds = [...g.special];
    _steps = [];
    _phase = 0;
    _sel = -1;
    _hint = null;
    _levelBase = g.score;
    _tool = null;
    _tools.updateAll((k, v) => _vs ? 1 : (k == 'zap' || k == 'magnet' ? 2 : 3));
    final kept = _keeps ? _savedTools[_solo] : null;
    if (kept != null && kept.length == _toolInfo.length) {
      var i = 0;
      for (final k in _toolInfo.keys) {
        _tools[k] = kept[i++];
      }
    }
    _bar = .5;
    _over = false;
    _endShown = false;
    _won = false;
    _winner = null;
    _endWhy = null;
    _pausedAt = null;
    _shownScore = g.score;
    _sparks.clear();
    _floats.clear();
    _beams.clear();
    if (_host) {
      _seats = [...(_online ? _room!.players : [_me])];
      _bots.clear();
      for (var i = 0; i < min(_botCount, 4 - _seats.length + _bots.length); i++) {
        if (_seats.length >= 4) break;
        _seats.add('cpu$i');
        _bots['cpu$i'] = _GemBot(_newBoard(_seed), _botSkill, _rnd);
      }
      _score = {for (final s in _seats) s: 0};
      _moves = {for (final s in _seats) s: 0};
      _done = {for (final s in _seats) s: false};
    }
    _startAt = DateTime.now();
    _shuffleAt = _now; // entrada: las gemas caen en cascada
    _idleAt = _now;
    _audio.play('start');
    setState(() {});
  }

  void _tick(Duration d) {
    final t = d.inMicroseconds / 1e6;
    final double dt = (t - _now).clamp(0.0, .1).toDouble();
    _now = t;
    _frame++;
    final g = _g;
    gemTheme = g == null ? 0 : (_vs ? _seed % gemThemes : (_level - 1) % gemThemes);
    if (g != null && _pausedAt == null) {
      _advance(g);
      // la pista sale sola si pasan 5 segundos sin jugar
      if (_hint == null && _phase == 0 && !_locked && _tool == null && _now - _idleAt > 5 && _now - _touchAt > 5) {
        _hint = g.bestHint(); // la mejor jugada: primero las que arman una gema especial
        _hintAt = _now;
      }
      if (_shownScore < g.score) _shownScore += max(1, (g.score - _shownScore) ~/ 8);
      if (!_over) {
        if (!_vs && _solo == 'time' && !_busy) {
          // contrarreloj: la barra baja cada vez más rápido
          _bar -= dt * (.022 + _level * .005);
          if (_bar <= 0) _end('Se acabó el tiempo');
        }
        if (_vs && _host) {
          _score[_me] = g.score;
          _moves[_me] = g.moves;
          for (final e in _bots.entries) {
            if (_mode != 'moves' || e.value.g.moves < _goal) e.value.play();
            _score[e.key] = e.value.g.score;
            _moves[e.key] = e.value.g.moves;
          }
          _checkEnd();
          if (_now - _lastNet > 1) {
            _lastNet = _now;
            _send();
          }
        } else if (_online && _now - _lastNet > 2) {
          _lastNet = _now;
          _report();
        }
      }
    }
    _sparks.removeWhere((s) => _now - s.born > .7);
    _floats.removeWhere((f) => _now - f.born > 1.1);
    _beams.removeWhere((b) => _now - b.born > .45);
    if (mounted) setState(() {});
  }

  /// Avanza la animación de la jugada en curso.
  void _advance(Diamantes g) {
    final el = _now - _t0;
    switch (_phase) {
      case 1:
        if (el < _durSwap) return;
        if (_steps.isEmpty) {
          _phase = 4; // no servía: vuelve
          _t0 = _now;
          _audio.play('g_denied', volume: .7);
        } else {
          _si = 0;
          _startClear();
        }
      case 4:
        if (el >= _durSwap) _phase = 0;
      case 5:
        // imán: terminaron de volar
        if (el < _durFly) return;
        _fly = {};
        if (_steps.isEmpty) {
          _phase = 0;
          _idleAt = _now;
          _settled(g);
        } else {
          _si = 0;
          _startClear();
        }
      case 2:
        if (el < _durClear) return;
        _phase = 3;
        _t0 = _now;
        final st = _steps[_si];
        _dc = st.afterColor;
        _ds = st.afterSpecial;
      case 3:
        if (el < _durFall) return;
        // las piezas que caen y se asientan: un golpecito suave (tres parecidos, para que no canse)
        _audio.play('g_land${1 + _rnd.nextInt(3)}', volume: .55);
        if (_si + 1 < _steps.length) {
          _si++;
          _startClear();
        } else {
          _phase = 0;
          _steps = [];
          _idleAt = _now;
          _settled(g);
        }
    }
  }

  Offset _center(int i) => Offset(_board.left + (Diamantes.col(i) + .5) * _board.width / n, _board.top + (Diamantes.row(i) + .5) * _board.height / n);

  void _startClear() {
    final st = _steps[_si];
    _phase = 2;
    _t0 = _now;
    _dc = st.color;
    _ds = st.special;
    final cell = _board.width / n;
    // chispas de cada gema que se va
    for (final c in st.cleared) {
      if (st.made.containsKey(c)) continue;
      final col = _gemColors[st.color[c].clamp(0, 7)];
      for (var k = 0; k < 3 && _sparks.length < 260; k++) {
        final a = _rnd.nextDouble() * 2 * pi;
        _sparks.add(_Spark(_center(c), Offset(cos(a), sin(a)) * cell * (1.5 + _rnd.nextDouble() * 2.5), col, _now, cell * (.08 + _rnd.nextDouble() * .1)));
      }
    }
    // hielo que se rompe
    for (final c in st.thawed) {
      for (var k = 0; k < 4 && _sparks.length < 260; k++) {
        final a = _rnd.nextDouble() * 2 * pi;
        _sparks.add(_Spark(_center(c), Offset(cos(a), sin(a)) * cell * (1 + _rnd.nextDouble() * 2), const Color(0xFFBFE9FF), _now, cell * (.07 + _rnd.nextDouble() * .08)));
      }
    }
    if (st.thawed.isNotEmpty) _audio.play('tap', volume: .6);
    for (final (k, c) in st.fx) {
      _beams.add(_Beam(k, c, _now));
    }
    // puntos flotando en el medio de lo que se fue
    var sum = Offset.zero;
    for (final c in st.cleared) {
      sum += _center(c);
    }
    final mid = st.cleared.isEmpty ? _board.center : sum / st.cleared.length.toDouble();
    _floats.add(_Float(mid, '+${st.points}', _now, cell * (.42 + min(.4, st.chain * .08)), Colors.white));
    // cuando nace una especial, un cartelito dice qué hace
    // (uno solo por paso, para que no se encimen)
    for (final e in st.made.entries.take(1)) {
      _floats.add(_Float(
          _center(e.key) - Offset(0, cell * .7),
          const {1: '🔥 Llama: explota alrededor', 2: '✚ Estrella: fila y columna', 3: '★ Cubo: se lleva un color', 4: '💣 Bomba: movela y explota', 5: '✖ Aspa: las dos diagonales', 6: '✹ Supernova: 3 filas y 3 columnas', 7: '🚀 Cohete: limpia su fila', 8: '🚀 Cohete: limpia su columna'}[e.value] ?? '',
          _now,
          cell * .3,
          const Color(0xFFFDE68A)));
    }
    if (st.chain >= 2) {
      _cheer = const ['¡Bien!', '¡Genial!', '¡Increíble!', '¡Fantástico!', '¡Imparable!'][min(4, st.chain - 2)];
      _cheerAt = _now;
    }
    final big = st.fx.isNotEmpty;
    // explosión si se disparó una especial; si no, un sonido de combinación que cambia con la cadena
    // explosión si se disparó una especial. Si no, un sonido de combinación al azar (nunca dos veces
    // seguidas el mismo): los comunes son burbujitas suaves y en cadena van los más «musicales».
    if (big) {
      _audio.play('g_bomb', volume: .85);
    } else {
      final pool = st.chain <= 1
          ? const ['g_pop', 'g_pop2', 'g_pop3', 'g_pop4', 'g_pop5', 'g_bloop', 'g_match1', 'g_match5', 'g_match6']
          : const ['g_match2', 'g_match3', 'g_match4', 'g_match7', 'g_match8', 'g_match9'];
      var pick = pool[_rnd.nextInt(pool.length)];
      if (pick == _lastMatchSnd) pick = pool[(pool.indexOf(pick) + 1 + _rnd.nextInt(pool.length - 1)) % pool.length];
      _lastMatchSnd = pick;
      _audio.play(pick, volume: st.chain <= 1 ? .6 : .7);
    }
    if (big) HapticFeedback.mediumImpact();
    if (st.made.isNotEmpty) _audio.play('g_power', volume: .6);
    // contrarreloj: lo que se va recarga la barra
    if (!_vs && _solo == 'time') _bar = min(1.0, _bar + st.cleared.length * .011 * (1 + st.chain * .15));
  }

  /// Terminó de acomodarse el tablero después de una jugada.
  void _settled(Diamantes g) {
    _holdQueue = false;
    _dc = [...g.color];
    _ds = [...g.special];
    if (!_vs) {
      // niveles (clásico y relax por puntos; contrarreloj por barra llena)
      final up = _solo == 'time' ? _bar >= 1 : g.score - _levelBase >= _need;
      if (up) {
        if (_limited && _movesLeft > 0) {
          // las movidas que sobran valen puntos
          g.score += 20 * _movesLeft;
          _floats.add(_Float(_board.center + Offset(0, _board.width / n * 1.3), '+${20 * _movesLeft} por movidas', _now, _board.width / n * .42, const Color(0xFFFDE68A)));
        }
        _levelBase = g.score;
        _level++;
        _bar = .5;
        _tools.updateAll((k, v) => min(5, v + 1)); // una ayuda más de cada una por nivel
        _levelUpAt = _now;
        // nivel nuevo: tablero nuevo, con otra forma (los puntos siguen)
        final old = g;
        g = _g = _newBoard(_seed + _level * 101)
          ..score = old.score
          ..moves = old.moves
          ..gems = old.gems
          ..bestChain = old.bestChain;
        _levelInit();
        _saveProgress();
        _dc = [...g.color];
        _ds = [...g.special];
        _sel = -1;
        _hint = null;
        _shuffleAt = _now;
        _confetti++;
        _audio.play('g_level', volume: .9);
      }
    }
    if (_limited && !_over && _movesLeft <= 0 && (g.moves > _levelMoves0)) _end('Se acabaron las movidas');
    if (!_over && g.hint() == null) {
      // sin jugadas: se mezcla solo
      g.reshuffle();
      _dc = [...g.color];
      _ds = [...g.special];
      _shuffleAt = _now;
      _audio.play('g_shuffle');
    }
    if (_vs) {
      _score[_me] = g.score;
      _moves[_me] = g.moves;
      _host ? _checkEnd() : _report();
    }
  }

  void _end(String why) {
    if (_over) return;
    _over = true;
    _won = false;
    _endWhy = why;
    // perdió: la próxima vez sigue en este mismo nivel, desde el principio del nivel, y con las ayudas
    // recargadas (si le quedaban más que las de base, conserva esas)
    _tools.updateAll((k, v) => max(v, k == 'zap' || k == 'magnet' ? 2 : 3));
    _saveProgress();
    _finish();
  }

  void _checkEnd() {
    if (!_host || _over || !_vs) return;
    String? end;
    if (_mode == 'time' && _secs >= _goal * 60) end = 'time';
    if (_mode == 'points' && _score.values.any((v) => v >= _goal)) end = 'points';
    if (_mode == 'moves') {
      for (final s in _seats) {
        if ((_moves[s] ?? 0) >= _goal) _done[s] = true;
      }
      final active = _seats.where((s) => s == _me || s.startsWith('cpu') || (_room?.silence(s) ?? 0) < 20);
      // se espera a que termine la jugada que se está viendo
      if ((active.every((s) => _done[s] == true) && !_busy) || _secs >= 600) end = 'moves';
    }
    if (end == null) return;
    _over = true;
    final best = _score.values.fold(0, max);
    final tops = [for (final s in _seats) if (_score[s] == best) s];
    _winner = tops.length == 1 ? tops.first : 'empate';
    _send();
    _finish();
  }

  Future<void> _finish() async {
    if (_endShown) return;
    _endShown = true;
    _sel = -1;
    final won = _vs ? _winner == _me : false;
    Future.delayed(const Duration(milliseconds: 300), () => _audio.play(won ? 'win' : (_vs && _winner != 'empate' ? 'lose' : 'draw')));
    if (won) _confetti++;
    if (_online && _host) {
      _room!.record(_winner == null || _winner!.startsWith('cpu') ? 'empate' : _winner!, {for (final s in _seats) if (!s.startsWith('cpu')) s: _score[s] ?? 0});
    }
    final g = _g;
    if (!_vs && g != null && g.score > (_best[_solo] ?? 0)) {
      _best[_solo] = g.score;
      _won = true; // récord
      _confetti++;
      (await SharedPreferences.getInstance()).setInt('gemsBest_$_solo', g.score);
    }
  }

  // ---------------- jugar ----------------
  /// ¿Se puede tocar esta casilla ahora? Sí aunque haya piezas cayendo o explotando en otra parte,
  /// siempre que a ESA pieza no le vaya a pasar nada en lo que queda de la animación.
  bool _free(int c) {
    final g = _g;
    if (g == null || _locked || c < 0 || !g.open(c)) return false;
    if (!_busy) return true;
    if (_holdQueue || (_phase != 2 && _phase != 3) || _now - _shuffleAt < 1.0) return false;
    final r = Diamantes.row(c);
    for (var k = _si; k < _steps.length; k++) {
      final st = _steps[k];
      if (st.cleared.contains(c) || st.thawed.contains(c) || st.fromRow[c] != r) return false;
    }
    return true;
  }

  /// Jugada hecha mientras todavía se acomoda la anterior: el cambio se ve ya mismo y lo que provoca
  /// se suma a la cola (se ve apenas termina lo que estaba pasando).
  void _swapWhileBusy(Diamantes g, int a, int b) {
    if (!_free(a) || !_free(b) || (_limited && _movesLeft <= 0)) return;
    final more = g.swap(a, b);
    if (more == null) {
      _audio.play('g_denied', volume: .5);
      return;
    }
    void sw(List<int> l) {
      final t = l[a];
      l[a] = l[b];
      l[b] = t;
    }

    for (var k = _si; k < _steps.length; k++) {
      final st = _steps[k];
      for (final l in [st.color, st.special, st.afterColor, st.afterSpecial, st.ice, st.afterIce]) {
        sw(l);
      }
    }
    // lo que se está mostrando suele ser una de esas mismas listas (ya quedó cambiada): no darla vuelta dos veces
    bool shared(List<int> l) => _steps.skip(_si).any((st) => identical(l, st.color) || identical(l, st.afterColor) || identical(l, st.special) || identical(l, st.afterSpecial));
    if (!shared(_dc)) sw(_dc);
    if (!shared(_ds)) sw(_ds);
    _qa = a;
    _qb = b;
    _qAt = _now;
    _steps = [..._steps, ...more];
    _sel = -1;
    _hint = null;
    _audio.play('g_swap', volume: .5);
  }

  bool _holdQueue = false;
  int _qa = -1, _qb = -1; // la última jugada hecha en plena animación (para deslizarla)
  double _qAt = -10;

  void _trySwap(int a, int b) {
    final g = _g;
    if (g == null || _locked || !Diamantes.adjacent(a, b)) return;
    if (_busy) return _swapWhileBusy(g, a, b);
    _hint = null;
    _sel = -1;
    _sa = a;
    _sb = b;
    _dc = [...g.color];
    _ds = [...g.special];
    _steps = g.swap(a, b) ?? [];
    _si = 0;
    _phase = 1;
    _t0 = _now;
    _audio.play('tap', volume: .35);
  }

  /// Activa en su lugar la especial de [c] (segundo toque sobre la misma).
  void _fire(int c) {
    final g = _g!;
    _hint = null;
    _sel = -1;
    if (_busy) {
      // en plena animación: se suma a la cola y se ve apenas termina lo anterior
      if (_limited && _movesLeft <= 0) return;
      final more = g.fire(c);
      if (more != null) _steps = [..._steps, ...more];
      return;
    }
    _sa = _sb = c;
    _dc = [...g.color];
    _ds = [...g.special];
    _steps = g.fire(c) ?? [];
    _si = 0;
    _phase = 1;
    _t0 = _now;
    _audio.play('tap', volume: .35);
  }

  int _cellAt(Offset p) {
    if (!_board.contains(p)) return -1;
    final c = ((p.dx - _board.left) / (_board.width / n)).floor().clamp(0, n - 1), r = ((p.dy - _board.top) / (_board.height / n)).floor().clamp(0, n - 1);
    return r * n + c;
  }

  double _touchAt = 0;
  String _lastMatchSnd = '';

  void _down(Offset p) {
    _touchAt = _now;
    _hint = null;
    final at = _cellAt(p);
    _downCell = _free(at) ? at : -1;
    _downAt = p;
  }

  void _move(Offset p) {
    // deslizar una gema hacia un costado
    final from = _downCell;
    if (from < 0) return;
    final d = p - _downAt, cell = _board.width / n;
    if (d.distance < cell * .35) return;
    final horizontal = d.dx.abs() > d.dy.abs();
    final to = horizontal ? from + (d.dx > 0 ? 1 : -1) : from + (d.dy > 0 ? n : -n);
    _downCell = -1;
    if (to >= 0 && to < Diamantes.cells && Diamantes.adjacent(from, to)) _trySwap(from, to);
  }

  void _up(Offset p) {
    // tocar una y después su vecina
    final c = _downCell;
    _downCell = -1;
    if (c < 0 || !_free(c)) return;
    if (_tool != null) return _useTool(c);
    if (_sel >= 0 && Diamantes.adjacent(_sel, c)) return _trySwap(_sel, c);
    // tocar otra vez la especial ya elegida: se activa ahí mismo
    if (_sel == c && !_locked && (_g!.special[c] != 0 || _g!.color[c] >= Diamantes.cube)) return _fire(c);
    _audio.play('tap', volume: .3);
    _sel = _sel == c ? -1 : c;
  }

  /// Qué hace la gema especial que está elegida (para mostrarlo abajo).
  String? get _selInfo {
    final g = _g;
    if (_tool != null) return _toolInfo[_tool]!.$2;
    if (g == null || _sel < 0 || _phase != 0) return null;
    if (g.ice[_sel] == 2) return 'Encadenada: no se mueve. Alineala o explotala dos veces para soltarla';
    if (g.ice[_sel] == 1) return 'Congelada: no se mueve. Alineala con otras o explotala para romper el hielo';
    if (g.color[_sel] == Diamantes.cube) return 'Cubo: cambialo con una gema y se lleva todas las de ese color. Con otra especial, mucho más';
    if (g.color[_sel] == Diamantes.bombC) return 'Bomba: movela a una casilla vecina y explota ahí';
    return switch (g.special[_sel]) {
      Diamantes.cross => 'Aspa: movela a una casilla vecina y limpia las dos diagonales de ahí',
      Diamantes.rocketH => 'Cohete acostado: movelo a una casilla vecina y limpia esa fila',
      Diamantes.rocketV => 'Cohete parado: movelo a una casilla vecina y limpia esa columna',
      Diamantes.nova => 'Supernova: movela a una casilla vecina y limpia 3 filas y 3 columnas',
      Diamantes.flame => 'Llama: movela a una casilla vecina y explota las 8 de alrededor',
      Diamantes.star => 'Estrella: movela a una casilla vecina y limpia esa fila y esa columna',
      _ => null,
    };
  }

  /// Ayuda: las tres gemas especiales, con su dibujo y qué hacen.
  void _help() {
    final was = _pausedAt == null && !_vs && _g != null && !_over;
    if (was) _pause();
    showDialog<void>(
      context: context,
      builder: (c) => Dialog(
        backgroundColor: Colors.transparent,
        child: _panel(SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
          _title('Gemas especiales', size: 22, color: const Color(0xFFFDE68A)),
          const SizedBox(height: 8),
          for (final (kind, sp, name, how, what) in const [
            (4, 1, 'Llama', 'Viene suelta al empezar cada nivel', 'Explota las 8 gemas que tiene alrededor.'),
            (8, 4, 'Bomba', 'Una L de 3 y 3 (para cualquier lado), o un cuadrado de 2×2', 'Explota donde cae y rompe todo lo de alrededor.'),
            (3, 2, 'Estrella', 'Una L más grande (4 y 3), o viene suelta', 'Limpia toda la fila y toda la columna.'),
            (0, 5, 'Aspa', 'Alineá en forma de T o de cruz', 'Limpia las dos diagonales.'),
            (1, 7, 'Cohete', 'Alineá 4 (derecho o en diagonal)', 'Línea acostada: cohete acostado, limpia toda su fila. Línea parada: cohete parado, limpia toda su columna.'),
            (7, 3, 'Cubo', 'Alineá 5 gemas', 'Cambialo con una gema vecina y se lleva todas las de ese color.'),
            (6, 6, 'Supernova', 'Alineá 6, o un cruce de 7 o más', 'Limpia 3 filas y 3 columnas.'),
          ])
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(width: 52, height: 52, child: CustomPaint(painter: _OneGem(kind, sp))),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(name, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 16)),
                    Text('Cómo sale: $how', style: const TextStyle(color: Color(0xFFFDE68A), fontWeight: FontWeight.w700, fontSize: 12.5)),
                    Text(what, style: const TextStyle(color: Colors.white70, fontSize: 12.5)),
                  ]),
                ),
              ]),
            ),
          const SizedBox(height: 4),
          const Text('Las especiales no tienen color: movelas a cualquier casilla vecina y se activan ahí, donde caen. También se disparan si las alcanza otra explosión.\n\nLas líneas también valen en diagonal. En cada nivel vienen 3 especiales sueltas de regalo.', textAlign: TextAlign.center, style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 12.5)),
          const SizedBox(height: 6),
          const Text('Ayudas (abajo): 🔨 martillo rompe una casilla · ⚡ rayo se lleva un color · 🔀 mezcla el tablero · 🧲 imán junta un color alrededor de la gema que toques. Ganás una de cada una por nivel.', textAlign: TextAlign.center, style: TextStyle(color: Color(0xFFFDE68A), fontWeight: FontWeight.w700, fontSize: 12.5)),
          const SizedBox(height: 6),
          const Text('Combos (cambiá entre sí dos especiales vecinas):\n• Cohete + cohete: la fila y la columna.\n• Cohete + bomba o llama: 3 filas y 3 columnas.\n• Bomba + bomba: una explosión gigante.\n• Estrella, aspa o supernova con otra: lo de las dos, agrandado.\n• Supernova + supernova: todo el tablero.\n• Cubo + otra especial: el color que más hay se vuelve esa especial y se disparan todas.\n• Cubo + cubo: todo el tablero.', textAlign: TextAlign.center, style: TextStyle(color: Color(0xFFFDE68A), fontWeight: FontWeight.w700, fontSize: 12.5)),
          const SizedBox(height: 4),
          const Text('Tocá una especial en el tablero y se marca lo que limpiaría desde donde está. Tocala otra vez y se activa ahí mismo, sin moverla.', textAlign: TextAlign.center, style: TextStyle(color: Colors.white60, fontSize: 12.5)),
          const SizedBox(height: 10),
          _jewel('Entendido', () => Navigator.pop(c), color: const Color(0xFF16A34A), height: 46),
        ]))),
      ),
    ).then((_) {
      if (was && mounted) setState(_pause);
    });
  }

  void _pause() {
    if (_vs || _over || _g == null) return;
    final p = _pausedAt;
    if (p == null) {
      _pausedAt = DateTime.now();
    } else {
      _startAt = _startAt?.add(DateTime.now().difference(p));
      _pausedAt = null;
    }
  }

  // ---------------- red ----------------
  Future<void> _send() async {
    final room = _room;
    if (room == null || !room.isHost || _g == null) return;
    await room.send({'ev': 'st', 'seed': _seed, 'mode': _mode, 'goal': _goal, 'seats': _seats, 'score': _score, 'moves': _moves, 'done': _done, 'el': _secs, 'over': _over, 'win': _winner});
  }

  void _report() {
    final g = _g;
    if (_room == null || g == null) return;
    _room!.sendHost({'ev': 'pr', 's': g.score, 'm': g.moves});
  }

  void _onLive((String, Map<String, dynamic>) e) {
    final (src, d) = e;
    if (!mounted) return;
    if (_host) {
      if (d['ev'] == 'pr' && _g != null && !_over && _seats.contains(src)) {
        _score[src] = max(_score[src] ?? 0, (d['s'] as num?)?.toInt() ?? 0);
        _moves[src] = max(_moves[src] ?? 0, (d['m'] as num?)?.toInt() ?? 0);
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
      _begin();
    }
    _seats = [for (final x in d['seats'] as List) '$x'];
    Map<String, int> ints(Object? m) => {for (final e in (m as Map? ?? {}).entries) '${e.key}': (e.value as num).toInt()};
    _score = ints(d['score']);
    _moves = ints(d['moves']);
    _done = {for (final e in (d['done'] as Map? ?? {}).entries) '${e.key}': e.value == true};
    _score[_me] = max(_score[_me] ?? 0, _g?.score ?? 0);
    _moves[_me] = _g?.moves ?? 0;
    _startAt = DateTime.now().subtract(Duration(seconds: (d['el'] as num?)?.toInt() ?? 0));
    final wasOver = _over;
    _over = d['over'] == true;
    _winner = d['win'] as String?;
    if (_over && !wasOver) _finish();
  }

  Future<void> _again() async {
    if (widget.solo || _room == null) return _start();
    final res = await createRoom('gems', _room!.others, rematchOf: widget.mid);
    if (res != null && mounted) openGame(context, res.$2, res.$1, replace: true);
  }

  // ---------------- pantalla ----------------
  static const _gemColors = [
    Color(0xFFEF4444), // rojo
    Color(0xFFF97316), // naranja
    Color(0xFFFACC15), // amarillo
    Color(0xFF22C55E), // verde
    Color(0xFF3B82F6), // azul
    Color(0xFFA855F7), // violeta
    Color(0xFFE2E8F0), // perla
    Color(0xFFFFFFFF), // cubo
  ];

  @override
  Widget build(BuildContext context) {
    // letra gordita y redonda, de juego, en toda esta pantalla
    final th = Theme.of(context);
    return Theme(
      data: th.copyWith(textTheme: th.textTheme.apply(fontFamily: 'Lilita'), primaryTextTheme: th.primaryTextTheme.apply(fontFamily: 'Lilita')),
      child: Builder(builder: _page),
    );
  }

  Widget _page(BuildContext context) {
    final g = _g;
    return Scaffold(
      backgroundColor: const Color(0xFF0B1026),
      body: Stack(children: [
        // Fondo: un paisaje que va con las piezas del nivel (planeta de cristales con las gemas, desierto
        // con los dulces, pradera con las frutas, bosque con las criaturas); en la segunda vuelta, ciudad y nieve.
        Positioned.fill(
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 700),
            child: Image.asset(
              'assets/gems/bg_$_bg.jpg',
              key: ValueKey(_bg),
              fit: BoxFit.cover,
              width: double.infinity,
              height: double.infinity,
              gaplessPlayback: true,
              errorBuilder: (_, __, ___) => CustomPaint(painter: _SkyPainter(_now, _scene), size: Size.infinite),
            ),
          ),
        ),
        // un velo oscuro arriba y abajo, para que los textos y botones se lean sobre cualquier paisaje
        const Positioned.fill(
          child: IgnorePointer(
            child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, stops: [0, .3, .7, 1], colors: [Color(0x8C0B1026), Color(0x260B1026), Color(0x330B1026), Color(0x990B1026)]))),
          ),
        ),
        SafeArea(child: g == null ? (_host ? _setup() : _waiting()) : _playing(g)),
        Positioned.fill(child: IgnorePointer(child: Confetti(shot: _confetti))),
        if (_over && g != null) Positioned.fill(child: _endCard(g)),
      ]),
    );
  }

  static const _ink = Color(0xFF1B1140); // el borde grueso de todo

  Widget _title(String t, {double size = 34, Color color = Colors.white, Color edge = const Color(0xFF1E1B4B)}) => Stack(children: [
        Text(t,
            textAlign: TextAlign.center,
            style: TextStyle(
                fontSize: size,
                fontWeight: FontWeight.w900,
                letterSpacing: 1,
                foreground: Paint()
                  ..style = PaintingStyle.stroke
                  ..strokeWidth = size * .3
                  ..strokeJoin = StrokeJoin.round
                  ..color = edge)),
        Text(t, textAlign: TextAlign.center, style: TextStyle(fontSize: size, fontWeight: FontWeight.w900, letterSpacing: 1, color: color)),
      ]);

  /// Botón de joya: brillante, con borde dorado.
  static String _pillFor(Color c) => pillFor(c);

  Widget _jewel(String label, VoidCallback? onTap, {Color color = const Color(0xFF7C3AED), IconData? icon, double height = 56, bool on = true}) => GestureDetector(
        onTap: onTap,
        child: Opacity(
          opacity: onTap == null ? .45 : 1,
          child: CustomPaint(
            painter: gemArt['u_pill_${_pillFor(color)}'] == null ? null : Slice3(gemArt['u_pill_${_pillFor(color)}']!, !on),
            child: Container(
            height: height,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            decoration: gemArt['u_pill_${_pillFor(color)}'] != null
                ? null
                : BoxDecoration(
              gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: const [0, .48, .52, 1],
                  colors: on
                      ? [Color.lerp(color, Colors.white, .55)!, Color.lerp(color, Colors.white, .2)!, color, Color.lerp(color, Colors.black, .12)!]
                      : const [Color(0xFF6B6690), Color(0xFF5B567E), Color(0xFF4A456C), Color(0xFF423D63)]),
              borderRadius: BorderRadius.circular(height / 2),
              border: Border.all(color: _ink, width: 4),
              boxShadow: [const BoxShadow(color: _ink, offset: Offset(0, 6)), if (on) BoxShadow(color: color.withValues(alpha: .55), blurRadius: 16, offset: const Offset(0, 6))],
            ),
            child: Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
              if (icon != null) ...[Icon(icon, color: Colors.white, size: height * .46), const SizedBox(width: 6)],
              Flexible(
                child: Text(label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: Colors.white, fontSize: height * .38, fontWeight: FontWeight.w900, letterSpacing: .5, shadows: const [Shadow(color: _ink, offset: Offset(0, 2.5)), Shadow(color: _ink, offset: Offset(1.5, 0)), Shadow(color: _ink, offset: Offset(-1.5, 0)), Shadow(color: _ink, offset: Offset(0, -1.5))])),
              ),
            ]),
          ),
          ),
        ),
      );

  Widget _panel(Widget child, {EdgeInsets pad = const EdgeInsets.all(14)}) => gemArt['u_panel'] != null
      // el panel de madera, estirado sin deformar las esquinas
      ? CustomPaint(painter: Slice9(gemArt['u_panel']!), child: Padding(padding: pad + const EdgeInsets.all(8), child: child))
      : Container(
        padding: pad,
        decoration: BoxDecoration(
          gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xF24F46E5), Color(0xF2312E81)]),
          borderRadius: BorderRadius.circular(30),
          border: Border.all(color: _ink, width: 5),
          boxShadow: const [BoxShadow(color: _ink, offset: Offset(0, 8)), BoxShadow(color: Color(0x66FDE68A), blurRadius: 0, spreadRadius: -7)],
        ),
        child: child,
      );

  Widget _round(IconData icon, VoidCallback onTap, {Color color = const Color(0xFF4F46E5), String? emoji, String? art}) => GestureDetector(
        onTap: onTap,
        child: art != null
            ? Image.asset('assets/gems/u_r_$art.png', width: 50, height: 50, filterQuality: FilterQuality.medium, errorBuilder: (_, __, ___) => Icon(icon, color: Colors.white, size: 30))
            : Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            gradient: RadialGradient(center: const Alignment(-.3, -.5), colors: emoji != null ? [Colors.white, Color.lerp(color, Colors.white, .72)!] : [Color.lerp(color, Colors.white, .6)!, color]),
            shape: BoxShape.circle,
            border: Border.all(color: _ink, width: 4),
            boxShadow: const [BoxShadow(color: _ink, offset: Offset(0, 5))],
          ),
          alignment: Alignment.center,
          child: emoji == null
              ? Icon(icon, color: Colors.white, size: 26, shadows: const [Shadow(color: _ink, offset: Offset(0, 2))])
              : Image.asset('assets/gems/e_$emoji.png', width: 30, height: 30, filterQuality: FilterQuality.medium, errorBuilder: (_, __, ___) => Icon(icon, color: color, size: 26)),
        ),
      );

  /// Fila de gemas que giran de adorno.
  Widget _gemRow(double size) => SizedBox(
        height: size * 1.3,
        child: CustomPaint(
          size: Size(size * 7.6, size * 1.3),
          painter: _RowPainter(_now, size),
        ),
      );

  Widget _logo() => Column(mainAxisSize: MainAxisSize.min, children: [
        _gemRow(38),
        _title('DIAMANTES', size: 42, color: const Color(0xFFFDE68A)),
        _title('alineá tres o más', size: 16),
      ]);

  Widget _setup() {
    final options = _goals[_mode]!;
    String unit(int v) => switch (_mode) { 'time' => '$v min', 'points' => '$v pts', _ => '$v mov.' };
    final maxBots = 4 - (_online ? _room!.players.length : 1);
    return Stack(children: [
      Align(alignment: Alignment.topLeft, child: Padding(padding: const EdgeInsets.all(8), child: _round(Icons.arrow_back_rounded, () => Navigator.maybePop(context), art: 'home'))),
      Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 60, 18, 20),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              _logo(),
              const SizedBox(height: 18),
              _panel(Column(mainAxisSize: MainAxisSize.min, children: [
                Text(_online ? 'Sumar rivales de la compu' : '¿Contra quién?', style: const TextStyle(color: Color(0xFFFDE68A), fontSize: 18, fontWeight: FontWeight.w900)),
                const SizedBox(height: 10),
                Wrap(spacing: 8, runSpacing: 10, alignment: WrapAlignment.center, children: [
                  for (var k = 0; k <= maxBots; k++)
                    _jewel(k == 0 ? (_online ? 'Ninguno' : 'Solo') : '$k compu${k > 1 ? 's' : ''}', () => setState(() => _botCount = k), color: const Color(0xFF16A34A), height: 42, on: _botCount == k),
                ]),
                if (_botCount > 0) ...[
                  const SizedBox(height: 10),
                  Wrap(spacing: 8, runSpacing: 10, alignment: WrapAlignment.center, children: [
                    for (final (k, label) in const [(0, 'Tranqui'), (1, 'Normal'), (2, 'Rápida')])
                      _jewel(label, () => setState(() => _botSkill = k), color: const Color(0xFFEA580C), height: 38, on: _botSkill == k),
                  ]),
                ],
              ])),
              const SizedBox(height: 12),
              if (_vs)
                _panel(Column(mainAxisSize: MainAxisSize.min, children: [
                  const Text('¿Cómo se gana?', style: TextStyle(color: Color(0xFFFDE68A), fontSize: 18, fontWeight: FontWeight.w900)),
                  const SizedBox(height: 10),
                  Wrap(spacing: 8, runSpacing: 10, alignment: WrapAlignment.center, children: [
                    for (final (m, label, ic, col) in const [
                      ('time', 'Tiempo', Icons.timer_rounded, Color(0xFF0284C7)),
                      ('points', 'Puntos', Icons.star_rounded, Color(0xFFD97706)),
                      ('moves', 'Movidas', Icons.swap_horiz_rounded, Color(0xFFDB2777)),
                    ])
                      _jewel(label, () => setState(() {
                            _mode = m;
                            _goal = _goals[m]![1];
                          }), color: col, icon: ic, height: 46, on: _mode == m),
                  ]),
                  const SizedBox(height: 12),
                  Wrap(spacing: 8, runSpacing: 10, alignment: WrapAlignment.center, children: [
                    for (final v in options) _jewel(unit(v), () => setState(() => _goal = v), height: 40, on: _goal == v),
                  ]),
                  const SizedBox(height: 8),
                  Text(
                      switch (_mode) {
                        'time' => 'Todos arrancan con el mismo tablero. Al acabarse el tiempo, gana quien tiene más puntos.',
                        'points' => 'Gana el primero que llega a $_goal puntos.',
                        _ => 'Cada uno tiene $_goal movidas: gana quien les saca más puntos.',
                      },
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w600)),
                ]))
              else
                _panel(Column(mainAxisSize: MainAxisSize.min, children: [
                  const Text('Modo', style: TextStyle(color: Color(0xFFFDE68A), fontSize: 18, fontWeight: FontWeight.w900)),
                  const SizedBox(height: 10),
                  Wrap(spacing: 8, runSpacing: 10, alignment: WrapAlignment.center, children: [
                    for (final (m, label, ic, col) in const [
                      ('classic', 'Clásico', Icons.diamond_rounded, Color(0xFF7C3AED)),
                      ('time', 'Contrarreloj', Icons.bolt_rounded, Color(0xFFDC2626)),
                      ('relax', 'Relax', Icons.spa_rounded, Color(0xFF0D9488)),
                    ])
                      _jewel(label, () => setState(() => _solo = m), color: col, icon: ic, height: 46, on: _solo == m),
                  ]),
                  const SizedBox(height: 8),
                  Text(
                      switch (_solo) {
                        'classic' => 'Juntá los puntos de cada nivel con 30 movidas. Las que sobran dan puntos; si se acaban, perdiste.',
                        'time' => 'La barra de tiempo baja sola y se recarga con cada jugada. Si se llena, pasás de nivel; si se vacía, perdiste.',
                        _ => 'Pasás de nivel por puntos, sin reloj, sin límite de movidas y sin perder.',
                      },
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w600)),
                  if ((_best[_solo] ?? 0) > 0) ...[
                    const SizedBox(height: 6),
                    Text('Tu récord: ${_best[_solo]}', style: const TextStyle(color: Color(0xFFFDE68A), fontWeight: FontWeight.w900)),
                  ],
                ])),
              const SizedBox(height: 20),
              _jewel(_vs ? '¡EMPEZAR!' : '¡JUGAR!', _start, color: const Color(0xFFDB2777), icon: Icons.play_arrow_rounded, height: 68),
              const SizedBox(height: 12),
              if (_keeps && (_savedLevel[_solo] ?? 1) > 1) ...[
                Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Flexible(child: _title('Seguís desde el nivel ${_savedLevel[_solo]}', size: 17, color: const Color(0xFFFDE68A))),
                  const SizedBox(width: 10),
                  _jewel('De cero', () => setState(() => _saveProgress(clear: true)), color: const Color(0xFFDC2626), height: 38),
                ]),
                const SizedBox(height: 12),
              ],
              _jewel('¿Qué hacen las gemas especiales?', _help, color: const Color(0xFF4F46E5), icon: Icons.question_mark_rounded, height: 42),
            ]),
          ),
        ),
      ),
    ]);
  }

  Widget _waiting() => Stack(children: [
        Align(alignment: Alignment.topLeft, child: Padding(padding: const EdgeInsets.all(8), child: _round(Icons.arrow_back_rounded, () => Navigator.maybePop(context), art: 'home'))),
        Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            _logo(),
            const SizedBox(height: 22),
            _title('${_room?.name(_room!.host) ?? ''} está eligiendo cómo se juega…', size: 17),
          ]),
        ),
      ]);

  /// Barra brillante (avance, tiempo o meta).
  static const _rainbow = [Color(0xFFFF3B6B), Color(0xFFFF8A1F), Color(0xFFFFE03D), Color(0xFF3DDC5B), Color(0xFF29C7F5), Color(0xFF5B6CFF), Color(0xFFC04DFF)];

  /// Barra gordita con borde grueso; [rainbow]: se va descubriendo un arcoíris.
  Widget _barW(double v, List<Color> colors, {double height = 20, bool rainbow = false}) => Container(
        height: height,
        decoration: BoxDecoration(color: const Color(0xFF2A1F5C), borderRadius: BorderRadius.circular(height / 2), border: Border.all(color: _ink, width: 4), boxShadow: const [BoxShadow(color: _ink, offset: Offset(0, 4))]),
        clipBehavior: Clip.antiAlias,
        child: LayoutBuilder(builder: (context, box) {
          final w = box.maxWidth, f = v.clamp(0.0, 1.0);
          return Stack(children: [
            // la parte llena, con las dos puntas redondeadas (nunca más angosta que alta, para que la punta entre)
            if (f > 0)
              Positioned(
                left: 0,
                top: 0,
                bottom: 0,
                width: max(w * f, min(w, box.maxHeight)),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(height),
                  child: Stack(children: [
                    Positioned(left: 0, top: 0, bottom: 0, width: w, child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(colors: rainbow ? _rainbow : colors)))),
                    // brillo de arriba, como de caramelo
                    Positioned(left: 6, right: 6, top: 2, height: height * .2, child: DecoratedBox(decoration: BoxDecoration(color: Colors.white.withValues(alpha: .45), borderRadius: BorderRadius.circular(height)))),
                    // destello suave que recorre la parte llena
                    if (f > 0.1)
                      Positioned(
                        left: (w * f + 40) * ((_now * .5) % 1) - 40,
                        top: 0,
                        bottom: 0,
                        width: 40,
                        child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(colors: [Colors.white.withValues(alpha: 0), Colors.white.withValues(alpha: .35), Colors.white.withValues(alpha: 0)]))),
                      ),
                  ]),
                ),
              ),
          ]);
        }),
      );

  Widget _playing(Diamantes g) {
    double frac;
    String label;
    var cols = const [Color(0xFF22C55E), Color(0xFFA3E635)];
    if (_vs) {
      if (_mode == 'time') {
        final left = max(0, _goal * 60 - _secs);
        frac = left / (_goal * 60);
        label = '${left ~/ 60}:${(left % 60).toString().padLeft(2, '0')}';
        if (frac < .2) cols = const [Color(0xFFDC2626), Color(0xFFF97316)];
      } else if (_mode == 'points') {
        frac = g.score / _goal;
        label = '$_shownScore / $_goal';
        cols = const [Color(0xFFD97706), Color(0xFFFDE047)];
      } else {
        frac = 1 - g.moves / _goal;
        label = 'quedan ${max(0, _goal - g.moves)}';
        cols = const [Color(0xFFDB2777), Color(0xFFF472B6)];
      }
    } else if (_solo == 'time') {
      frac = _bar;
      label = 'Nivel $_level';
      if (frac < .25) cols = const [Color(0xFFDC2626), Color(0xFFF97316)];
    } else {
      frac = (g.score - _levelBase) / _need;
      label = 'Nivel $_level';
      cols = const [Color(0xFF7C3AED), Color(0xFFE879F9)];
    }
    final low = frac < .25 && (_vs ? _mode == 'time' : _solo == 'time');
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(8, 6, 8, 0),
        child: Row(children: [
          _round(Icons.arrow_back_rounded, () => Navigator.maybePop(context), art: 'home'),
          const SizedBox(width: 10),
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Transform.scale(
                scale: g.score > _shownScore ? 1.08 : 1.0,
                alignment: Alignment.centerLeft,
                child: _title('$_shownScore', size: 42, color: const Color(0xFFFDE68A)),
              ),
            ),
          ),
          _round(Icons.question_mark_rounded, _help, color: const Color(0xFF7C3AED), art: 'help'),
          const SizedBox(width: 6),
          if (!_vs) _round(_pausedAt == null ? Icons.pause_rounded : Icons.play_arrow_rounded, () => setState(_pause), color: const Color(0xFF0284C7), art: _pausedAt == null ? 'pause' : 'play'),
          const SizedBox(width: 6),
          _round(_audio.music ? Icons.music_note_rounded : Icons.music_off_rounded, () async {
            await _audio.setMusic(!_audio.music);
            if (mounted) setState(() {});
          }, color: const Color(0xFFDB2777), art: _audio.music ? 'music' : 'mute'),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
        child: Row(children: [
          if (!_vs) ...[
            // el nivel, en un círculo
            Container(
              width: 46,
              height: 46,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                gradient: const RadialGradient(center: Alignment(-.3, -.5), colors: [Color(0xFFFFF3A3), Color(0xFFFFB020)]),
                shape: BoxShape.circle,
                border: Border.all(color: _ink, width: 4),
                boxShadow: const [BoxShadow(color: _ink, offset: Offset(0, 4))],
              ),
              child: FittedBox(fit: BoxFit.scaleDown, child: Padding(padding: const EdgeInsets.all(3), child: _title('$_level', size: 22))),
            ),
            const SizedBox(width: 8),
          ],
          Expanded(
            child: Transform.scale(
              scale: low ? 1 + sin(_now * 9).abs() * .03 : 1,
              child: _vs
                  ? _barW(frac, cols, height: 30, rainbow: !low)
                  // tres estrellas que se van prendiendo a medida que se llena
                  : LayoutBuilder(
                      builder: (context, box) => SizedBox(
                        height: 40,
                        child: Stack(clipBehavior: Clip.none, alignment: Alignment.centerLeft, children: [
                          Positioned(left: 0, right: 14, top: 5, height: 30, child: _barW(frac, cols, height: 30, rainbow: !low)),
                          for (final (at, sz) in const [(.33, 30.0), (.66, 30.0), (1.0, 40.0)])
                            Positioned(
                              left: (box.maxWidth - 14) * at - sz / 2 - (at == 1.0 ? 6 : 0),
                              top: 20 - sz / 2 - 2,
                              child: Transform.scale(
                                scale: frac >= at ? 1.08 + sin(_now * 5 + at * 6) * .08 : 1,
                                child: Image.asset('assets/gems/${frac >= at ? 'u_star_on' : 'u_star_off'}.png', width: sz, height: sz, filterQuality: FilterQuality.medium, errorBuilder: (_, __, ___) => const SizedBox()),
                              ),
                            ),
                        ]),
                      ),
                    ),
            ),
          ),
          if (_vs) ...[const SizedBox(width: 10), _title(label, size: 21)],
        ]),
      ),
      if (_limited)
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Center(
            child: Transform.scale(
              scale: _movesLeft <= 5 ? 1 + sin(_now * 8).abs() * .06 : 1,
              child: Container(
                padding: const EdgeInsets.fromLTRB(8, 5, 18, 5),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      stops: const [0, .48, .52, 1],
                      colors: _movesLeft <= 5
                          ? const [Color(0xFFFFA3A3), Color(0xFFFF6B6B), Color(0xFFEF4444), Color(0xFFDC2626)]
                          : const [Color(0xFF8BE9FF), Color(0xFF38C6F4), Color(0xFF1EA7E8), Color(0xFF1687D6)]),
                  borderRadius: BorderRadius.circular(26),
                  border: Border.all(color: _ink, width: 4),
                  boxShadow: const [BoxShadow(color: _ink, offset: Offset(0, 5))],
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Container(
                    width: 36,
                    height: 36,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: const Color(0xFFFFE03D), shape: BoxShape.circle, border: Border.all(color: _ink, width: 3)),
                    child: const Icon(Icons.swap_horiz_rounded, color: _ink, size: 24),
                  ),
                  const SizedBox(width: 8),
                  _title('$_movesLeft', size: 26, color: const Color(0xFFFFF3A3)),
                  const SizedBox(width: 6),
                  _title('movidas', size: 18),
                ]),
              ),
            ),
          ),
        ),
      if (_seats.length > 1)
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 0),
          child: Row(children: [
            for (final (i, sId) in ([..._seats]..sort((a, b) => (_score[b] ?? 0) - (_score[a] ?? 0))).indexed)
              Expanded(
                child: Padding(
                  padding: EdgeInsets.only(left: i == 0 ? 0 : 5),
                  child: () {
                    final mine = sId == _me;
                    final sc = mine ? g.score : (_score[sId] ?? 0);
                    final top = max(1, _mode == 'points' ? _goal : _score.values.fold(g.score, max));
                    final c = const [Color(0xFF22C55E), Color(0xFFF97316), Color(0xFF38BDF8), Color(0xFFF472B6)][_seats.indexOf(sId) % 4];
                    return Stack(alignment: Alignment.center, children: [
                      _barW(sc / top, [Color.lerp(c, Colors.black, .3)!, c], height: 30),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text('${_name(sId)} $sc${_mode == 'moves' ? ' · ${max(0, _goal - (mine ? g.moves : (_moves[sId] ?? 0)))}m' : ''}',
                              maxLines: 1, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 13, shadows: [Shadow(color: Colors.black, blurRadius: 4)])),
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
                  _title('EN PAUSA', size: 28, color: const Color(0xFFFDE68A)),
                  const SizedBox(height: 12),
                  _jewel('Seguir', () => setState(_pause), color: const Color(0xFF16A34A), icon: Icons.play_arrow_rounded),
                ])),
              )
            : _boardW(g),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 2, 14, 6),
        child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [for (final t in _toolInfo.keys) _toolBtn(t)]),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 12),
        child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          _jewel('MENÚ', () => _over ? Navigator.pop(context) : Navigator.maybePop(context), color: const Color(0xFF16A34A), height: 50),
          if (_movesOut && !_over)
            Flexible(child: _title('¡Sin movidas!', size: 15, color: const Color(0xFFFDE68A)))
          else if (_selInfo != null)
            Flexible(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Text(_selInfo!, textAlign: TextAlign.center, maxLines: 3, style: const TextStyle(color: Color(0xFFFDE68A), fontWeight: FontWeight.w800, fontSize: 12.5, shadows: [Shadow(color: Colors.black, blurRadius: 4)])),
              ),
            ),
          const SizedBox(width: 70),
        ]),
      ),
    ]);
  }

  Widget _boardW(Diamantes g) => LayoutBuilder(builder: (context, box) {
        final side = min(box.maxWidth - 12, box.maxHeight - 12);
        final left = (box.maxWidth - side) / 2, top = (box.maxHeight - side) / 2;
        _board = Rect.fromLTWH(left, top, side, side);
        return Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: (e) => _down(e.localPosition),
          onPointerMove: (e) => _move(e.localPosition),
          onPointerUp: (e) => _up(e.localPosition),
          child: CustomPaint(
            size: Size(box.maxWidth, box.maxHeight),
            painter: _BoardPainter(this),
          ),
        );
      });

  Widget _endCard(Diamantes g) {
    final won = _vs && _winner == _me;
    final tie = _vs && _winner == 'empate';
    final rank = [..._seats]..sort((a, b) => (_score[b] ?? 0) - (_score[a] ?? 0));
    return Container(
      color: const Color(0xB3000014),
      alignment: Alignment.center,
      padding: const EdgeInsets.all(20),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: _panel(Column(mainAxisSize: MainAxisSize.min, children: [
          // medalla: dorada si ganó o hizo récord; si no, plateada
          // (se usan las imágenes ya cargadas: aparecen al instante)
          gemArt[(_vs ? won : _won) ? 'u_medal_gold' : 'u_medal_silver'] == null
              ? _gemRow(30)
              : RawImage(image: gemArt[(_vs ? won : _won) ? 'u_medal_gold' : 'u_medal_silver'], width: 62, height: 62, filterQuality: FilterQuality.medium),
          const SizedBox(height: 2),
          // el título sobre una cinta
          Stack(alignment: Alignment.center, children: [
            if (gemArt[(_vs ? won : _won) ? 'u_ribbon_gold' : 'u_ribbon_blue'] != null)
              RawImage(image: gemArt[(_vs ? won : _won) ? 'u_ribbon_gold' : 'u_ribbon_blue'], width: 250, fit: BoxFit.fitWidth, filterQuality: FilterQuality.medium),
            Padding(
              padding: const EdgeInsets.fromLTRB(40, 0, 40, 8),
              child: FittedBox(fit: BoxFit.scaleDown, child: _title(_vs ? (won ? '¡GANASTE!' : (tie ? '¡EMPATE!' : 'Ganó ${_name(_winner ?? '')}')) : (_endWhy ?? 'Fin'), size: 24, color: Colors.white)),
            ),
          ]),
          const SizedBox(height: 10),
          if (_vs)
            for (var i = 0; i < rank.length; i++)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(children: [
                  Text('${i + 1}.', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 18)),
                  const SizedBox(width: 8),
                  Expanded(child: Text(_name(rank[i]), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 18))),
                  Text('${rank[i] == _me ? g.score : (_score[rank[i]] ?? 0)}', style: const TextStyle(color: Color(0xFFFDE68A), fontWeight: FontWeight.w900, fontSize: 18)),
                ]),
              )
          else ...[
            _title('${g.score}', size: 34),
            Text('Nivel $_level · mejor cadena x${g.bestChain}', style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w700)),
            if (_won) const Padding(padding: EdgeInsets.only(top: 6), child: Text('¡Nuevo récord!', style: TextStyle(color: Color(0xFFFDE68A), fontWeight: FontWeight.w900, fontSize: 18))),
          ],
          const SizedBox(height: 16),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Flexible(child: _jewel('Salir', () => Navigator.pop(context), color: const Color(0xFFEA580C), height: 50)),
            const SizedBox(width: 12),
            if (_host) Flexible(child: _jewel(_online ? 'Revancha' : 'Otra vez', _again, color: const Color(0xFF16A34A), height: 50)),
          ]),
        ])),
      ),
    );
  }
}

/// Rival de la compu: juega de verdad su propio tablero (arranca igual que el tuyo).
class _GemBot {
  final Diamantes g;
  final int skill;
  final Random r;
  DateTime next = DateTime.now().add(const Duration(seconds: 2));
  _GemBot(this.g, this.skill, this.r);

  void play() {
    final now = DateTime.now();
    if (now.isBefore(next)) return;
    final ms = const [5200, 3800, 2600][skill];
    var wait = ms ~/ 2 + r.nextInt(ms);
    var moves = g.allMoves();
    if (moves.isEmpty) {
      g.reshuffle();
      moves = g.allMoves();
      if (moves.isEmpty) return;
    }
    // La más hábil busca seguido la jugada que más gemas se lleva; las otras, pocas veces.
    // Los golpes grandes (cubo, bomba, dos especiales juntas) no los busca a propósito salvo la difícil:
    // a una persona le lleva rato armarlos y verlos.
    List<int> m = moves[r.nextInt(moves.length)];
    if (r.nextDouble() < const [.12, .35, .7][skill]) {
      var best = -1;
      for (final x in moves) {
        final v = g.gain(x[0], x[1]);
        if (v >= 13 && skill < 2) continue;
        if (v > best) {
          best = v;
          m = x;
        }
      }
    }
    final steps = g.swap(m[0], m[1]);
    // igual que a una persona, cada paso de la cadena le lleva tiempo (mientras cae todo, no juega)
    wait += 700 + 650 * (steps?.length ?? 0);
    next = now.add(Duration(milliseconds: wait));
  }
}

// ---------------- dibujo ----------------



/// Cuántos juegos de piezas hay (gemas, dulces, frutas, criaturas) y cuál se está mostrando.
const gemThemes = 4;
int gemTheme = 0;
const _gemBadge = {Diamantes.flame: 's_flame', Diamantes.star: 's_star', Diamantes.cross: 's_cross', Diamantes.nova: 's_nova'};

/// El dibujo de una especial (no tienen color: el cohete es siempre el mismo).
ui.Image? _badgeArt(int special, int kind) => special == Diamantes.rocketH || special == Diamantes.rocketV
    ? gemArt[special == Diamantes.rocketH ? 's_rowr_0' : 's_colr_0']
    : gemArt[_gemBadge[special]];

/// Dibuja una gema tallada, tipo cristal. [kind] 0–6 colores, 7 cubo; [special] 1 llama, 2 estrella.
/// Un destello de cuatro puntas (el brillito que cruza las gemas).
void _sparkle(Canvas canvas, Offset at, double size, double k) {
  if (k <= 0 || size <= 0) return;
  final path = Path();
  for (var j = 0; j < 8; j++) {
    final rad = j.isEven ? size : size * .22, ang = j * pi / 4 + k * .5;
    final o = at + Offset(cos(ang), sin(ang)) * rad;
    j == 0 ? path.moveTo(o.dx, o.dy) : path.lineTo(o.dx, o.dy);
  }
  path.close();
  canvas.drawCircle(at, size * .9, Paint()..shader = RadialGradient(colors: [Color.fromARGB((120 * k).round(), 255, 255, 255), const Color(0x00FFFFFF)]).createShader(Rect.fromCircle(center: at, radius: size * .9)));
  canvas.drawPath(path, Paint()..color = Color.fromARGB((235 * k).round().clamp(0, 255), 255, 255, 255));
}

/// [shine] (0 a 1): cuánto brilla en este momento (la gema se aclara y le cruza un destello).
void paintGem(Canvas canvas, Offset c, double size, int kind, int special, double t, {double alpha = 1, double shine = 0}) {
  if (kind < 0 || size <= 0) return;
  final r = size / 2;
  if (kind == Diamantes.bombC) {
    // la bomba: negra, con un rojo que late y la mecha encendida
    final a0 = alpha.clamp(0.0, 1.0);
    int al0(double v) => (v * a0 * 255).round().clamp(0, 255);
    final pulse = .5 + .5 * sin(t * 6);
    canvas.drawCircle(c, r * (1.15 + .15 * pulse), Paint()..shader = RadialGradient(colors: [Color.fromARGB(al0(.55 + .4 * pulse), 255, 40, 20), const Color(0x00FF2814)]).createShader(Rect.fromCircle(center: c, radius: r * 1.3)));
    final bi = gemArt['s_bomb_${gemTheme % gemThemes}']; // cada juego de piezas tiene su bomba
    if (bi != null) {
      // el emoji de la bomba, latiendo
      final w = size * (.92 + .06 * pulse);
      canvas.drawImageRect(
          bi,
          Rect.fromLTWH(0, 0, bi.width.toDouble(), bi.height.toDouble()),
          Rect.fromCenter(center: c, width: w, height: w),
          Paint()
            ..filterQuality = FilterQuality.medium
            ..color = Color.fromARGB(al0(1), 255, 255, 255));
      canvas.drawCircle(c + Offset(-r * .1, r * .12), r * .6, Paint()..color = Color.fromARGB(al0(.12 + .2 * pulse), 255, 30, 20));
      return;
    }
    final bc = c + Offset(0, r * .1), br = r * .72;
    canvas.drawCircle(bc + Offset(0, r * .08), br, Paint()..color = Color.fromARGB(al0(.35), 0, 0, 0));
    canvas.drawCircle(bc, br, Paint()..shader = RadialGradient(center: const Alignment(-.35, -.4), colors: [Color.fromARGB(al0(1), 120, 40, 40), Color.fromARGB(al0(1), 30, 8, 8)]).createShader(Rect.fromCircle(center: bc, radius: br)));
    canvas.drawCircle(bc, br, Paint()..color = Color.fromARGB(al0(.15 + .4 * pulse), 255, 30, 20));
    canvas.drawCircle(
        bc,
        br,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = r * .07
          ..color = Color.fromARGB(al0(.9), 20, 0, 0));
    canvas.drawOval(Rect.fromCenter(center: bc + Offset(-br * .35, -br * .4), width: br * .5, height: br * .28), Paint()..color = Color.fromARGB(al0(.7), 255, 255, 255));
    // boquilla, mecha y chispa
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: bc + Offset(0, -br * .98), width: br * .5, height: br * .3), Radius.circular(br * .08)), Paint()..color = Color.fromARGB(al0(1), 70, 60, 60));
    final tip = bc + Offset(br * .55, -br * 1.45);
    canvas.drawPath(
        Path()
          ..moveTo(bc.dx, bc.dy - br * 1.1)
          ..quadraticBezierTo(bc.dx + br * .1, bc.dy - br * 1.6, tip.dx, tip.dy),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = r * .09
          ..color = Color.fromARGB(al0(1), 214, 180, 120));
    canvas.drawCircle(tip, r * (.16 + .08 * pulse), Paint()..color = Color.fromARGB(al0(.9), 255, 150, 20));
    canvas.drawCircle(tip, r * (.08 + .04 * pulse), Paint()..color = Color.fromARGB(al0(1), 255, 250, 200));
    return;
  }
  if (special != 0 && kind != Diamantes.cube) {
    // una especial: no tiene color; su dibujo ocupa toda la casilla, con un resplandor que late
    final sa = alpha.clamp(0.0, 1.0);
    int sal(double v) => (v * sa * 255).round().clamp(0, 255);
    final warm = special == Diamantes.flame;
    final pulse = .6 + .4 * sin(t * 6);
    canvas.drawCircle(
        c,
        r * (1.16 + .08 * pulse),
        Paint()
          ..shader = RadialGradient(colors: [warm ? Color.fromARGB(sal(.8 * pulse), 255, 140, 0) : Color.fromARGB(sal(.3 + .3 * pulse), 255, 255, 255), const Color(0x00FFFFFF)])
              .createShader(Rect.fromCircle(center: c, radius: r * 1.28)));
    final si = _badgeArt(special, kind);
    if (si != null) {
      final w = size * (1.04 + .05 * sin(t * 5));
      canvas.drawImageRect(
          si,
          Rect.fromLTWH(0, 0, si.width.toDouble(), si.height.toDouble()),
          Rect.fromCenter(center: c, width: w, height: w),
          Paint()
            ..filterQuality = FilterQuality.medium
            ..color = Color.fromARGB(sal(1), 255, 255, 255));
      return;
    }
  }
  final base = _DiamantesPageState._gemColors[kind.clamp(0, 7)];
  List<Offset> ring(int sides, double rot, double k) => [for (var i = 0; i < sides; i++) Offset(cos(rot + i * 2 * pi / sides), sin(rot + i * 2 * pi / sides)) * k];
  // contorno de cada gema (en unidades del radio)
  final List<Offset> out = switch (kind) {
    0 => const [Offset(-.5, -.82), Offset(.5, -.82), Offset(.82, -.5), Offset(.82, .5), Offset(.5, .82), Offset(-.5, .82), Offset(-.82, .5), Offset(-.82, -.5)], // rojo: cuadrado con las puntas talladas
    1 => ring(6, pi / 6, .92), // naranja: hexágono
    2 => const [Offset(0, -.96), Offset(.5, -.5), Offset(.82, 0), Offset(.5, .5), Offset(0, .96), Offset(-.5, .5), Offset(-.82, 0), Offset(-.5, -.5)], // amarillo: rombo
    3 => ring(8, pi / 8, .92), // verde: octágono
    4 => const [Offset(-.55, -.8), Offset(.55, -.8), Offset(.94, -.22), Offset(0, .94), Offset(-.94, -.22)], // azul: brillante
    5 => const [Offset(0, -.94), Offset(.92, .72), Offset(-.92, .72)], // violeta: triángulo
    6 => ring(12, 0, .86), // perla: talla redonda
    _ => ring(4, t * 1.6, .9), // cubo
  };
  final table = kind == 4 ? const Offset(0, -.28) : (kind == 5 ? const Offset(0, .12) : Offset.zero); // centro de la cara de arriba
  final k = kind == 5 ? .42 : .5;
  final inn = [for (final o in out) table + (o - table) * k];
  Offset p(Offset o) => c + o * r;
  Path poly(List<Offset> pts) {
    final path = Path()..moveTo(p(pts.first).dx, p(pts.first).dy);
    for (final o in pts.skip(1)) {
      path.lineTo(p(o).dx, p(o).dy);
    }
    return path..close();
  }

  final shape = poly(out), inner = poly(inn);
  final a = alpha.clamp(0.0, 1.0);
  int al(double v) => (v * a * 255).round().clamp(0, 255);
  final box = Rect.fromCircle(center: c, radius: r);
  // resplandor de las especiales
  if (special == Diamantes.flame) {
    final pulse = .6 + .4 * sin(t * 7);
    canvas.drawCircle(c, r * (1.18 + .1 * pulse), Paint()..shader = RadialGradient(colors: [Color.fromARGB(al(.9 * pulse), 255, 140, 0), const Color(0x00FF3D00)]).createShader(Rect.fromCircle(center: c, radius: r * 1.3)));
  } else if (special == Diamantes.star || special == Diamantes.cross || special == Diamantes.nova || special == Diamantes.rocketH || special == Diamantes.rocketV) {
    canvas.drawCircle(c, r * 1.2, Paint()..shader = RadialGradient(colors: [Color.fromARGB(al(.55 + .25 * sin(t * 6)), 255, 255, 255), const Color(0x00FFFFFF)]).createShader(Rect.fromCircle(center: c, radius: r * 1.25)));
  }
  final art = gemArt[kind == Diamantes.cube ? 's_cube_${gemTheme % gemThemes}' : 'p_${gemTheme % gemThemes}_$kind'];
  if (art != null) {
    // la pieza dibujada (el cubo gira despacito y late)
    final ip = Paint()
      ..filterQuality = FilterQuality.medium
      ..color = Color.fromARGB(al(1), 255, 255, 255);
    Rect src(ui.Image i) => Rect.fromLTWH(0, 0, i.width.toDouble(), i.height.toDouble());
    final w = size * (kind == Diamantes.cube ? 1.04 + .05 * sin(t * 4) : 1.1);
    canvas.drawImageRect(art, src(art), Rect.fromCenter(center: c, width: w, height: w), ip);
    if (shine > 0) {
      // brillo: la misma pieza sumada encima (solo se aclara la gema) y un destello arriba a la izquierda
      canvas.drawImageRect(
          art,
          src(art),
          Rect.fromCenter(center: c, width: w, height: w),
          Paint()
            ..filterQuality = FilterQuality.medium
            ..blendMode = BlendMode.plus
            ..color = Color.fromARGB(al(.30 * shine), 255, 255, 255));
      _sparkle(canvas, c + Offset(-r * .34, -r * .38), r * .42 * (.5 + .5 * shine), shine * a);
    }
    // la especial va como un sello abajo a la derecha, para que se siga viendo qué pieza es
    final badge = kind == Diamantes.cube ? null : _badgeArt(special, kind);
    if (badge != null) {
      final bw = size * (.67 + .05 * sin(t * 5));
      final at = c + Offset(r * .33, r * .33);
      canvas.drawCircle(at, bw * .5, Paint()..color = Color.fromARGB(al(.9), 27, 17, 64));
      canvas.drawCircle(
          at,
          bw * .5,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = r * .07
            ..color = Color.fromARGB(al(1), 255, 255, 255));
      canvas.drawImageRect(badge, src(badge), Rect.fromCenter(center: at, width: bw * .84, height: bw * .84), ip);
    }
    return;
  }
  // sombra en el piso
  canvas.drawPath(shape.shift(Offset(0, r * .1)), Paint()..color = Color.fromARGB(al(.32), 0, 0, 0));
  // cuerpo de cristal: deja pasar un poco el fondo y es más claro en el centro
  final body = Paint();
  if (kind == Diamantes.cube) {
    body.shader = SweepGradient(
      transform: GradientRotation(t * 2.5),
      colors: const [Color(0xFFEF4444), Color(0xFFFACC15), Color(0xFF22C55E), Color(0xFF3B82F6), Color(0xFFA855F7), Color(0xFFEF4444)],
    ).createShader(box);
  } else {
    body.shader = RadialGradient(
      center: const Alignment(-.2, -.3),
      radius: 1.0,
      colors: [Color.lerp(base, Colors.white, .3)!.withAlpha(al(.95)), base.withAlpha(al(.9)), Color.lerp(base, Colors.black, .5)!.withAlpha(al(.93))],
      stops: const [0, .55, 1],
    ).createShader(box);
  }
  canvas.drawPath(shape, body);
  // facetas de la corona: las que miran a la luz (arriba a la izquierda) brillan; las otras quedan en sombra
  final nv = out.length;
  for (var i = 0; i < nv; i++) {
    final o1 = out[i], o2 = out[(i + 1) % nv], i1 = inn[i], i2 = inn[(i + 1) % nv];
    final mid = (o1 + o2) / 2 - table;
    final len = mid.distance == 0 ? 1.0 : mid.distance;
    final light = (-(mid.dx * .55 + mid.dy * .83) / len); // -1 sombra … 1 luz
    final facet = Path()
      ..moveTo(p(o1).dx, p(o1).dy)
      ..lineTo(p(o2).dx, p(o2).dy)
      ..lineTo(p(i2).dx, p(i2).dy)
      ..lineTo(p(i1).dx, p(i1).dy)
      ..close();
    canvas.drawPath(facet, Paint()..color = light >= 0 ? Color.fromARGB(al(.06 + .32 * light), 255, 255, 255) : Color.fromARGB(al(.08 + .4 * -light), 0, 0, 30));
    // aristas finas
    canvas.drawLine(
        p(o1),
        p(i1),
        Paint()
          ..strokeWidth = r * .03
          ..color = Color.fromARGB(al(.35), 255, 255, 255));
  }
  // la cara de arriba (la «mesa»): un vidrio claro con reflejo en diagonal
  canvas.drawPath(inner, Paint()..shader = LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color.fromARGB(al(.42), 255, 255, 255), Color.fromARGB(al(.04), 255, 255, 255), Color.fromARGB(al(.16), 255, 255, 255)], stops: const [0, .5, 1]).createShader(box));
  canvas.drawPath(
      inner,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = r * .04
        ..color = Color.fromARGB(al(.6), 255, 255, 255));
  canvas.drawPath(
      shape,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = r * .08
        ..strokeJoin = StrokeJoin.round
        ..color = Color.lerp(base, Colors.black, .6)!.withAlpha(al(1)));
  // destellos: uno fijo y una estrellita que titila
  canvas.drawOval(Rect.fromCenter(center: c + Offset(-r * .3, -r * .4), width: r * .38, height: r * .18), Paint()..color = Color.fromARGB(al(.85), 255, 255, 255));
  final tw = (sin(t * 2.3) + 1) / 2;
  if (tw > .7) {
    final sc = c + Offset(r * .34, -r * .3), sl = r * .26 * (tw - .7) / .3;
    final sp = Paint()
      ..strokeWidth = r * .05
      ..strokeCap = StrokeCap.round
      ..color = Color.fromARGB(al(.95), 255, 255, 255);
    canvas.drawLine(sc - Offset(sl, 0), sc + Offset(sl, 0), sp);
    canvas.drawLine(sc - Offset(0, sl), sc + Offset(0, sl), sp);
  }
  // el dibujo que cuenta qué hace cada especial
  final edge = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;
  final em = kind == Diamantes.cube ? gemArt['s_cube_${gemTheme % gemThemes}'] : _badgeArt(special, kind);
  if (em != null && (special != 0 || kind == Diamantes.cube)) {
    // el emoji de la especial, encima de la gema (late un poquito)
    final w = size * (.48 + .04 * sin(t * 5));
    final at = c + Offset(0, r * .04);
    canvas.drawCircle(at, w * .5, Paint()..color = Color.fromARGB(al(.28), 20, 10, 50));
    canvas.drawImageRect(
        em,
        Rect.fromLTWH(0, 0, em.width.toDouble(), em.height.toDouble()),
        Rect.fromCenter(center: at, width: w, height: w),
        Paint()
          ..filterQuality = FilterQuality.medium
          ..color = Color.fromARGB(al(1), 255, 255, 255));
  } else if (special == Diamantes.flame) {
    // una llama en el centro: explota lo de alrededor
    final fl = .9 + .1 * sin(t * 9);
    Path flameP(double w, double h) => Path()
      ..moveTo(c.dx, c.dy - h * fl)
      ..quadraticBezierTo(c.dx + w * 1.1, c.dy - h * .1, c.dx + w * .55, c.dy + h * .55)
      ..quadraticBezierTo(c.dx, c.dy + h * .95, c.dx - w * .55, c.dy + h * .55)
      ..quadraticBezierTo(c.dx - w * 1.1, c.dy - h * .1, c.dx, c.dy - h * fl)
      ..close();
    canvas.drawPath(flameP(r * .46, r * .7), Paint()..color = Color.fromARGB(al(1), 124, 20, 0));
    canvas.drawPath(flameP(r * .38, r * .6), Paint()..color = Color.fromARGB(al(1), 255, 120, 0));
    canvas.drawPath(flameP(r * .2, r * .34).shift(Offset(0, r * .14)), Paint()..color = Color.fromARGB(al(1), 255, 230, 90));
  } else if (special == Diamantes.star || special == Diamantes.cross || special == Diamantes.nova || special == Diamantes.rocketH || special == Diamantes.rocketV) {
    // flechas que muestran para dónde limpia: en cruz (estrella), en diagonal (aspa) o para todos lados (supernova)
    const q = .7071;
    final dirs = [
      if (special != Diamantes.cross) ...const [Offset(1, 0), Offset(-1, 0), Offset(0, 1), Offset(0, -1)],
      if (special != Diamantes.star) ...const [Offset(q, q), Offset(-q, q), Offset(q, -q), Offset(-q, -q)],
    ];
    void arrows(Color col, double w) {
      edge
        ..color = col
        ..strokeWidth = w;
      final l = r * .62, h = r * .2;
      for (final d in dirs) {
        final tip = c + d * l, side = Offset(-d.dy, d.dx);
        canvas.drawLine(c, tip, edge);
        canvas.drawLine(tip, tip - d * h + side * h, edge);
        canvas.drawLine(tip, tip - d * h - side * h, edge);
      }
    }

    arrows(Color.fromARGB(al(1), 30, 27, 75), r * .24);
    arrows(Color.fromARGB(al(1), 255, 255, 255), r * (special == Diamantes.nova ? .1 : .12));
    if (special == Diamantes.nova) canvas.drawCircle(c, r * .17, Paint()..color = Color.fromARGB(al(1), 255, 240, 150));
  } else if (kind == Diamantes.cube) {
    // el cubo: una estrellita blanca en el medio (comodín)
    final st = Path();
    for (var i = 0; i < 10; i++) {
      final ang = -pi / 2 + i * pi / 5 + t;
      final rad = r * (i.isEven ? .42 : .18);
      final q = c + Offset(cos(ang), sin(ang)) * rad;
      i == 0 ? st.moveTo(q.dx, q.dy) : st.lineTo(q.dx, q.dy);
    }
    st.close();
    canvas.drawPath(st, Paint()..color = Color.fromARGB(al(1), 30, 27, 75));
    canvas.drawPath(st, Paint()..color = Color.fromARGB(al(.95), 255, 255, 255)..style = PaintingStyle.stroke..strokeWidth = r * .07);
  }
}

/// Un imán de herradura (no hay ícono de imán en los de siempre).
class _MagnetIcon extends CustomPainter {
  const _MagnetIcon();
  @override
  void paint(Canvas canvas, Size s) {
    final w = s.width, r = Rect.fromLTWH(w * .17, w * .12, w * .66, w * .66);
    Path u() => Path()
      ..moveTo(w * .17, w * .92)
      ..lineTo(w * .17, w * .45)
      ..arcTo(r, pi, pi, false)
      ..lineTo(w * .83, w * .92);
    Paint st(Color c, double k) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * k
      ..color = c;
    canvas.drawPath(u(), st(const Color(0xFF1B1140), .38));
    canvas.drawPath(u(), st(Colors.white, .24));
    // las puntas, de otro color
    for (final x in [.17, .83]) {
      canvas.drawLine(Offset(w * x, w * .92), Offset(w * x, w * .68), st(const Color(0xFFFDE047), .24));
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => false;
}

/// Una sola gema (para la ayuda).
class _OneGem extends CustomPainter {
  final int kind, special;
  _OneGem(this.kind, this.special);
  @override
  void paint(Canvas canvas, Size s) => paintGem(canvas, s.center(Offset.zero), s.shortestSide * .8, kind, special, 1.2);
  @override
  bool shouldRepaint(covariant CustomPainter old) => false;
}

class _RowPainter extends CustomPainter {
  final double t, size;
  _RowPainter(this.t, this.size);
  @override
  void paint(Canvas canvas, Size s) {
    for (var k = 0; k < 7; k++) {
      final bob = sin(t * 3 + k * .9) * size * .12;
      paintGem(canvas, Offset(s.width / 7 * (k + .5), s.height / 2 + bob), size * (1 + .06 * sin(t * 4 + k)), k, 0, t);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => true;
}

/// Fondo: cielo de noche con resplandores que se mueven y estrellas que titilan.
/// Fondos: tres colores del cielo (de arriba a abajo) y cuatro nubes de color.
const _scenes = <(List<Color>, List<Color>)>[
  ([Color(0xFF0B1026), Color(0xFF2E1065), Color(0xFF7C2D12)], [Color(0x553B82F6), Color(0x55A855F7), Color(0x44F97316), Color(0x4422C55E)]),
  ([Color(0xFF021B2B), Color(0xFF064E63), Color(0xFF0F766E)], [Color(0x5522D3EE), Color(0x5534D399), Color(0x443B82F6), Color(0x44FDE68A)]),
  ([Color(0xFF1A0B2E), Color(0xFF6D1A5B), Color(0xFFDB2777)], [Color(0x55F472B6), Color(0x55A855F7), Color(0x44FB923C), Color(0x44FDE68A)]),
  ([Color(0xFF04140C), Color(0xFF14532D), Color(0xFF3F6212)], [Color(0x5584CC16), Color(0x5522C55E), Color(0x44FACC15), Color(0x4414B8A6)]),
  ([Color(0xFF1C0A05), Color(0xFF7C2D12), Color(0xFFD97706)], [Color(0x55F97316), Color(0x55EF4444), Color(0x44FDE047), Color(0x44DB2777)]),
  ([Color(0xFF05070F), Color(0xFF1E293B), Color(0xFF334155)], [Color(0x5560A5FA), Color(0x55E2E8F0), Color(0x4494A3B8), Color(0x44A78BFA)]),
  ([Color(0xFF0C0A2A), Color(0xFF1E3A8A), Color(0xFF0EA5E9)], [Color(0x5538BDF8), Color(0x55818CF8), Color(0x44F0ABFC), Color(0x44FFFFFF)]),
  ([Color(0xFF14041F), Color(0xFF4C1D95), Color(0xFF0F766E)], [Color(0x55C084FC), Color(0x552DD4BF), Color(0x44F472B6), Color(0x4460A5FA)]),
  ([Color(0xFF1F0510), Color(0xFF881337), Color(0xFF4C0519)], [Color(0x55FB7185), Color(0x55FDBA74), Color(0x44E879F9), Color(0x44FDE68A)]),
  ([Color(0xFF07111F), Color(0xFF134E4A), Color(0xFF7E22CE)], [Color(0x552DD4BF), Color(0x55C084FC), Color(0x44FDE047), Color(0x4438BDF8)]),
];

class _SkyPainter extends CustomPainter {
  final double t;
  final int scene;
  _SkyPainter(this.t, this.scene);
  @override
  void paint(Canvas canvas, Size s) {
    final rect = Offset.zero & s;
    final (sky, clouds) = _scenes[scene % _scenes.length];
    canvas.drawRect(rect, Paint()..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: sky, stops: const [0, .6, 1]).createShader(rect));
    var q = 0;
    for (final (x, y, r, sp) in const [
      (.2, .25, .45, .13),
      (.85, .15, .4, .09),
      (.7, .8, .5, .11),
      (.1, .9, .35, .07),
    ]) {
      final col = clouds[q++];
      // en cada fondo las nubes quedan en otro lugar
      final c = Offset(((x + scene * .23) % 1.0 + sin(t * sp) * .06) * s.width, (y + cos(t * sp * 1.3) * .04) * s.height);
      final rad = r * s.shortestSide;
      canvas.drawCircle(c, rad, Paint()..shader = RadialGradient(colors: [col, col.withAlpha(0)]).createShader(Rect.fromCircle(center: c, radius: rad)));
    }
    final rnd = Random(7 + scene);
    for (var k = 0; k < 60; k++) {
      final p = Offset(rnd.nextDouble() * s.width, rnd.nextDouble() * s.height * .75);
      final tw = .35 + .65 * sin(t * (1 + rnd.nextDouble() * 2) + k).abs();
      canvas.drawCircle(p, .6 + rnd.nextDouble() * 1.4, Paint()..color = Color.fromARGB((tw * 200).round(), 255, 255, 255));
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => true;
}

class _BoardPainter extends CustomPainter {
  final _DiamantesPageState s;
  _BoardPainter(this.s);

  @override
  void paint(Canvas canvas, Size size) {
    const n = Diamantes.n;
    final b = s._board, cell = b.width / n, now = s._now;
    Offset at(double col, double row) => Offset(b.left + (col + .5) * cell, b.top + (row + .5) * cell);
    // marco y casillas, con la forma del tablero
    final g = s._g;
    bool open(int i) => g == null || g.open(i);
    // el contorno se arma una vez por forma y tamaño
    final key = '${g?.shape}|$b';
    if (s._shapeKey != key || s._shapePath == null) {
      var sp = Path();
      for (var i = 0; i < Diamantes.cells; i++) {
        if (open(i)) sp = Path.combine(PathOperation.union, sp, Path()..addRect(Rect.fromLTWH(b.left + Diamantes.col(i) * cell - .5, b.top + Diamantes.row(i) * cell - .5, cell + 1, cell + 1)));
      }
      s._shapePath = sp;
      s._shapeKey = key;
    }
    final shapePath = s._shapePath!;
    // baldosa según el juego de piezas, elegida para que ninguna pieza se pierda contra el fondo
    final tile = gemArt['u_tile_${const [2, 3, 0, 2][gemTheme % gemThemes]}'];
    if (tile != null) {
      // una baldosa por casilla (cambia con el juego de piezas), apenas transparente
      final tp = Paint()
        ..filterQuality = FilterQuality.medium
        ..color = const Color(0xB8FFFFFF);
      final src = Rect.fromLTWH(0, 0, tile.width.toDouble(), tile.height.toDouble());
      for (var i = 0; i < Diamantes.cells; i++) {
        if (open(i)) canvas.drawImageRect(tile, src, Rect.fromLTWH(b.left + Diamantes.col(i) * cell, b.top + Diamantes.row(i) * cell, cell, cell), tp);
      }
    } else {
      canvas.drawPath(shapePath, Paint()..color = const Color(0x700B1026));
      for (var i = 0; i < Diamantes.cells; i++) {
        if (open(i) && (Diamantes.row(i) + Diamantes.col(i)).isEven) {
          canvas.drawRect(Rect.fromLTWH(b.left + Diamantes.col(i) * cell, b.top + Diamantes.row(i) * cell, cell, cell), Paint()..color = const Color(0x12FFFFFF));
        }
      }
    }
    canvas.drawPath(
        shapePath,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 13
          ..strokeJoin = StrokeJoin.round
          ..color = const Color(0xFF1B1140));
    canvas.drawPath(
        shapePath,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 6
          ..strokeJoin = StrokeJoin.round
          ..shader = const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFFFDE68A), Color(0xFFB45309), Color(0xFFFDE68A)]).createShader(b));
    final dc = s._dc, ds = s._ds;
    if (s._phase == 0 && s._sel >= 0 && s._sel < ds.length && (ds[s._sel] != 0 || dc[s._sel] == Diamantes.cube)) {
      // vista previa de lo que hace la especial elegida
      canvas.save();
      canvas.clipPath(shapePath);
      final i = s._sel, pulse = .34 + .12 * sin(now * 6);
      final hl = Paint()..color = Color.fromARGB((pulse * 255).round(), 255, 255, 255);
      if (dc[i] == Diamantes.cube || g == null) {
        canvas.drawRect(b, hl..color = Color.fromARGB((pulse * 140).round(), 200, 160, 255));
      } else {
        final warm = ds[i] == Diamantes.flame || ds[i] == Diamantes.bomb;
        hl.color = warm ? Color.fromARGB((pulse * 255).round(), 255, 140, 40) : Color.fromARGB((pulse * 255).round(), 255, 255, 255);
        for (final x in g.blast(i, ds[i]).toSet()) {
          canvas.drawRect(Rect.fromLTWH(b.left + Diamantes.col(x) * cell, b.top + Diamantes.row(x) * cell, cell, cell), hl);
        }
      }
      canvas.restore();
    }
    canvas.save();
    canvas.clipRect(b);
    canvas.clipPath(shapePath);
    final el = now - s._t0;
    final gem = cell * .86;
    final st = s._steps.isNotEmpty && s._si < s._steps.length ? s._steps[s._si] : null;
    final hint = s._hint != null && s._phase == 0 ? s._hint! : const <int>[];
    // el hielo que corresponde a lo que se está mostrando
    final iceNow = st != null && s._phase == 3 ? st.afterIce : (st != null && s._phase != 0 ? st.ice : (g?.ice ?? const <int>[]));
    for (var i = 0; i < dc.length; i++) {
      var col = Diamantes.col(i).toDouble(), row = Diamantes.row(i).toDouble();
      var scale = 1.0, alpha = 1.0, shine = 0.0;
      final kind = dc[i];
      if (kind == Diamantes.hole) continue;
      switch (s._phase) {
        case 1 || 4:
          // las dos gemas se cruzan (y si no servía, vuelven)
          if (i == s._sa || i == s._sb) {
            final o = i == s._sa ? s._sb : s._sa;
            var k = Curves.easeInOut.transform((el / _DiamantesPageState._durSwap).clamp(0.0, 1.0));
            if (s._phase == 4) k = 1 - k;
            col += (Diamantes.col(o) - col) * k;
            row += (Diamantes.row(o) - row) * k;
          }
        case 5:
          // imán: cada gema vuela hasta la casilla que le toca
          final to = s._fly[i];
          if (to != null) {
            final k = Curves.easeInOutBack.transform((el / _DiamantesPageState._durFly).clamp(0.0, 1.0));
            col += (Diamantes.col(to) - col) * k;
            row += (Diamantes.row(to) - row) * k;
            scale = 1 + sin(k.clamp(0.0, 1.0) * pi) * .2;
          }
        case 2:
          if (st != null && st.cleared.contains(i)) {
            final k = (el / _DiamantesPageState._durClear).clamp(0.0, 1.0);
            if (st.made.containsKey(i)) {
              scale = 1 + sin(k * pi) * .35; // la que se vuelve especial, late
            } else {
              scale = 1 + sin(k * pi) * .25 - k * k;
              alpha = 1 - k * k;
            }
          }
        case 3:
          if (st != null) {
            // caen desde su fila anterior y rebotan al llegar
            final from = st.fromRow[i].toDouble();
            if (from != row) {
              final k = Curves.bounceOut.transform((el / _DiamantesPageState._durFall).clamp(0.0, 1.0));
              row = from + (row - from) * k;
            }
          }
        default:
          // entrada del tablero (o mezcla): llueven por columnas
          final since = now - s._shuffleAt - Diamantes.col(i) * .035 - (Diamantes.n - 1 - Diamantes.row(i)) * .03;
          if (since < .45) {
            final k = Curves.bounceOut.transform((since / .45).clamp(0.0, 1.0));
            row = row - (1 - k) * (Diamantes.n + 1);
          }
          if (i == s._sel) scale = 1.12 + sin(now * 9) * .06;
          if (hint.contains(i)) scale = 1.1 + sin(now * 10) * .1;
          // brillo suave, por tiempo (no por cuadros): una ola cruza el tablero en diagonal cada tanto,
          // y además cada gema titila sola de vez en cuando
          if (i != s._sel && !hint.contains(i) && since >= .45) {
            final u = (now % 5.5) - (Diamantes.col(i) + Diamantes.row(i)) * .055;
            if (u > 0 && u < .7) shine = sin(pi * u / .7);
            final own = (now + i * 1.93) % (6.0 + (i * 37 % 9));
            if (own < .6) shine = max(shine, sin(pi * own / .6));
            shine = shine * shine * (3 - 2 * shine); // entra y sale despacio
            scale = 1 + .05 * shine;
          }
      }
      if (scale <= 0 || alpha <= 0) continue;
      // jugada hecha en plena animación: las dos piezas se deslizan a su lugar nuevo
      if ((i == s._qa || i == s._qb) && now - s._qAt < _DiamantesPageState._durSwap * 1.4) {
        final other = i == s._qa ? s._qb : s._qa;
        final k = 1 - Curves.easeOut.transform(((now - s._qAt) / (_DiamantesPageState._durSwap * 1.4)).clamp(0.0, 1.0));
        col += (Diamantes.col(other) - Diamantes.col(i)) * k;
        row += (Diamantes.row(other) - Diamantes.row(i)) * k;
      }
      final c = at(col, row);
      if (i == s._sel && s._phase == 0) {
        canvas.drawCircle(c, cell * .5, Paint()..color = const Color(0x55FFFFFF));
        canvas.drawCircle(
            c,
            cell * .48,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 3
              ..color = const Color(0xFFFDE68A));
      }
      paintGem(canvas, c, gem * scale, kind, ds[i], now + i * .13, alpha: alpha, shine: shine);
      final lock = i < iceNow.length ? iceNow[i] : 0;
      if (lock > 0) {
        // hielo: un bloque celeste translúcido encima de la gema
        final ir = RRect.fromRectAndRadius(Rect.fromCenter(center: c, width: cell * .94, height: cell * .94), Radius.circular(cell * .16));
        canvas.drawRRect(ir, Paint()..shader = const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0x99E0F7FF), Color(0x5590D5FF), Color(0x88CDEFFF)]).createShader(ir.outerRect));
        canvas.drawRRect(
            ir,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = cell * .05
              ..color = const Color(0xDDFFFFFF));
        canvas.drawLine(c + Offset(-cell * .34, -cell * .18), c + Offset(-cell * .12, -cell * .36), Paint()..color = const Color(0xCCFFFFFF)..strokeWidth = cell * .05..strokeCap = StrokeCap.round);
        if (lock > 1) {
          // cadena cruzada y candado
          for (final d in const [Offset(1, 1), Offset(1, -1)]) {
            canvas.drawLine(c - d * (cell * .42), c + d * (cell * .42), Paint()..color = const Color(0xFF1F2937)..strokeWidth = cell * .15..strokeCap = StrokeCap.round);
            canvas.drawLine(
                c - d * (cell * .42),
                c + d * (cell * .42),
                Paint()
                  ..color = const Color(0xFFCBD5E1)
                  ..strokeWidth = cell * .08
                  ..strokeCap = StrokeCap.round);
          }
          final lk = Rect.fromCenter(center: c + Offset(0, cell * .05), width: cell * .34, height: cell * .28);
          canvas.drawArc(Rect.fromCenter(center: c - Offset(0, cell * .1), width: cell * .2, height: cell * .24), pi, pi, false, Paint()..style = PaintingStyle.stroke..strokeWidth = cell * .06..color = const Color(0xFF475569));
          canvas.drawRRect(RRect.fromRectAndRadius(lk, Radius.circular(cell * .06)), Paint()..color = const Color(0xFFFACC15));
          canvas.drawCircle(lk.center, cell * .04, Paint()..color = const Color(0xFF713F12));
        }
      }
    }
    if (s._phase == 0 && s._sel >= 0 && s._sel < ds.length && g != null && (ds[s._sel] != 0 || dc[s._sel] == Diamantes.cube)) {
      // vista previa, por encima de las gemas: cada casilla que se va a romper queda teñida y con un marco
      // que late, y una onda sale desde la especial para que se vea hasta dónde llega
      final i = s._sel, beat = .5 + .5 * sin(now * 7);
      final cubeSel = dc[i] == Diamantes.cube;
      final warm = ds[i] == Diamantes.flame || ds[i] == Diamantes.bomb;
      final tint = cubeSel ? const Color(0xFFC4A0FF) : (warm ? const Color(0xFFFF8A1F) : const Color(0xFFFFF27A));
      final cells = cubeSel ? [for (var x = 0; x < dc.length; x++) if (dc[x] >= 0) x] : g.blast(i, ds[i]).toSet().toList();
      final sx = Diamantes.col(i), sy = Diamantes.row(i);
      var far = 1;
      for (final x in cells) {
        far = max(far, max((Diamantes.col(x) - sx).abs(), (Diamantes.row(x) - sy).abs()));
      }
      final wave = (now * 1.6) % 1.0 * (far + 1.5);
      for (final x in cells) {
        if (x == i) continue;
        final r = Rect.fromLTWH(b.left + Diamantes.col(x) * cell, b.top + Diamantes.row(x) * cell, cell, cell).deflate(cell * .05);
        final rr = RRect.fromRectAndRadius(r, Radius.circular(cell * .16));
        final d = max((Diamantes.col(x) - sx).abs(), (Diamantes.row(x) - sy).abs()).toDouble();
        // la onda: más brillo en las casillas por las que va pasando
        final hit = cubeSel ? 0.0 : (1 - (wave - d).abs()).clamp(0.0, 1.0);
        canvas.drawRRect(rr, Paint()..color = tint.withValues(alpha: (cubeSel ? .10 : .22) + .10 * beat + .30 * hit));
        canvas.drawRRect(
            rr,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = cell * (.055 + .03 * hit)
              ..color = Color.lerp(tint, Colors.white, .35 + .65 * hit)!.withValues(alpha: (cubeSel ? .45 : .7) + .3 * beat));
      }
    }
    canvas.restore();
    // rayos, anillos y destellos de las especiales
    for (final bm in s._beams) {
      final k = ((now - bm.born) / .45).clamp(0.0, 1.0);
      final c = at(Diamantes.col(bm.cell).toDouble(), Diamantes.row(bm.cell).toDouble());
      final a = ((1 - k) * 255).round();
      if (bm.kind == 1) {
        canvas.drawCircle(
            c,
            cell * (.5 + k * 1.6),
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = cell * .35 * (1 - k)
              ..color = Color.fromARGB(a, 255, 160, 40));
      } else if (bm.kind == 2 || bm.kind == Diamantes.rocketH || bm.kind == Diamantes.rocketV) {
        // estrella: fila y columna; cohetes: solo una de las dos
        final w = cell * .5 * (1 - k * .6);
        final p = Paint()..color = Color.fromARGB(a, 255, 255, 220);
        if (bm.kind != Diamantes.rocketV) canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(b.left, c.dy - w / 2, b.width, w), Radius.circular(w / 2)), p);
        if (bm.kind != Diamantes.rocketH) canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(c.dx - w / 2, b.top, w, b.height), Radius.circular(w / 2)), p);
      } else if (bm.kind == 4) {
        // bomba: fogonazo y onda grande
        canvas.drawCircle(c, cell * (1 + k * 1.8), Paint()..color = Color.fromARGB((a * .5).round(), 255, 90, 30));
        canvas.drawCircle(
            c,
            cell * (.6 + k * 2.6),
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = cell * .5 * (1 - k)
              ..color = Color.fromARGB(a, 255, 200, 80));
      } else if (bm.kind == 5 || bm.kind == 6) {
        final lp = Paint()
          ..strokeCap = StrokeCap.round
          ..strokeWidth = cell * (bm.kind == 6 ? 1.6 : .5) * (1 - k * .6)
          ..color = Color.fromARGB(a, bm.kind == 6 ? 255 : 180, 240, 255);
        final far = b.width * 1.5;
        for (final d in bm.kind == 5 ? const [Offset(1, 1), Offset(1, -1)] : const [Offset(1, 0), Offset(0, 1)]) {
          canvas.save();
          canvas.clipRect(b);
          canvas.drawLine(c - d * far, c + d * far, lp);
          canvas.restore();
        }
      } else {
        canvas.drawRect(b, Paint()..color = Color.fromARGB((a * .45).round(), 255, 255, 255));
        canvas.drawCircle(
            c,
            cell * (1 + k * 5),
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = cell * .3 * (1 - k)
              ..color = Color.fromARGB(a, 200, 160, 255));
      }
    }
    // chispas
    for (final sp in s._sparks) {
      final k = (now - sp.born) / .7;
      final p = sp.at + sp.vel * (k * .7) + Offset(0, cell * 2.2 * k * k);
      canvas.drawCircle(p, sp.size * (1 - k), Paint()..color = sp.color.withValues(alpha: (1 - k).clamp(0.0, 1.0)));
      canvas.drawCircle(p, sp.size * .45 * (1 - k), Paint()..color = Color.fromARGB(((1 - k) * 230).round().clamp(0, 255), 255, 255, 255));
    }
    // puntos que suben
    void text(String t, Offset c, double fs, Color color, double alpha) {
      for (final stroke in [true, false]) {
        final tp = TextPainter(
          text: TextSpan(
              text: t,
              style: TextStyle(
                  fontFamily: 'Lilita',
                  fontSize: fs,
                  fontWeight: FontWeight.w900,
                  foreground: stroke
                      ? (Paint()
                        ..style = PaintingStyle.stroke
                        ..strokeWidth = fs * .2
                        ..strokeJoin = StrokeJoin.round
                        ..color = const Color(0xFF1E1B4B).withValues(alpha: alpha))
                      : (Paint()..color = color.withValues(alpha: alpha)))),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, c - Offset(tp.width / 2, tp.height / 2));
      }
    }

    for (final f in s._floats) {
      final k = (now - f.born) / 1.1;
      text(f.text, f.at - Offset(0, cell * 1.2 * Curves.easeOut.transform(k.clamp(0.0, 1.0))), f.size * (1 + .3 * sin(min(1.0, k * 3) * pi)), f.color, (1 - k * k).clamp(0.0, 1.0));
    }
    final ck = now - s._cheerAt;
    if (ck < 1.1) {
      text(s._cheer, b.center - Offset(0, cell * .5), cell * .7 * Curves.elasticOut.transform((ck / .6).clamp(0.0, 1.0)), const Color(0xFFFDE68A), (1 - max(0.0, ck - .7) / .4).clamp(0.0, 1.0));
    }
    final lk = now - s._levelUpAt;
    if (lk < 1.6) {
      final rb = gemArt['u_ribbon_red'];
      if (rb != null) {
        final pop = Curves.elasticOut.transform((lk / .7).clamp(0.0, 1.0)), fade = (1 - max(0.0, lk - 1.1) / .5).clamp(0.0, 1.0);
        final w = b.width * .98 * pop;
        canvas.drawImageRect(rb, Rect.fromLTWH(0, 0, rb.width.toDouble(), rb.height.toDouble()), Rect.fromCenter(center: b.center + Offset(0, cell * .12), width: w, height: w * rb.height / rb.width),
            Paint()
              ..filterQuality = FilterQuality.medium
              ..color = Color.fromARGB((fade * 255).round(), 255, 255, 255));
      }
      text('¡NIVEL ${s._level}!', b.center, cell * .95 * Curves.elasticOut.transform((lk / .7).clamp(0.0, 1.0)), Colors.white, (1 - max(0.0, lk - 1.1) / .5).clamp(0.0, 1.0));
    }
    // pista: una flecha doble que va y viene entre las dos gemas a cambiar
    if (hint.length == 2) {
      final a = at(Diamantes.col(hint[0]).toDouble(), Diamantes.row(hint[0]).toDouble()), c2 = at(Diamantes.col(hint[1]).toDouble(), Diamantes.row(hint[1]).toDouble());
      final img = s._arrowImg[(c2.dy - a.dy).abs() > (c2.dx - a.dx).abs() ? 1 : 0];
      if (img != null) {
        // la imagen de la flecha: aparece expandiéndose con rebote y después late
        final since = now - s._hintAt;
        final pop = Curves.elasticOut.transform((since / .7).clamp(0.0, 1.0));
        final beat = 1 + sin(since * 6).abs() * .12;
        final w = cell * .65 * pop * beat, h = w * img.height / img.width;
        final mid = Offset.lerp(a, c2, .5)!;
        canvas.save();
        canvas.translate(mid.dx, mid.dy);
        // va cambiando de color de a poco (una vuelta entera cada 6 segundos), con un resplandor del mismo tono
        final ang = since * 2 * pi / 6;
        final glow = HSVColor.fromAHSV(1, (210 + ang * 180 / pi) % 360, .9, 1).toColor();
        canvas.drawCircle(
            Offset.zero,
            w * .62,
            Paint()
              ..color = glow.withValues(alpha: .55 * pop.clamp(0.0, 1.0))
              ..maskFilter = MaskFilter.blur(BlurStyle.normal, w * .22));
        final cs = cos(ang), sn = sin(ang);
        canvas.drawImageRect(img, Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()), Rect.fromCenter(center: Offset.zero, width: w, height: h), Paint()
              ..filterQuality = FilterQuality.medium
              // giro de tono (el blanco de la flecha queda blanco; cambia el color del fondo)
              ..colorFilter = ColorFilter.matrix(<double>[
                .213 + cs * .787 - sn * .213, .715 - cs * .715 - sn * .715, .072 - cs * .072 + sn * .928, 0, 0,
                .213 - cs * .213 + sn * .143, .715 + cs * .285 + sn * .140, .072 - cs * .072 - sn * .283, 0, 0,
                .213 - cs * .213 - sn * .787, .715 - cs * .715 + sn * .715, .072 + cs * .928 + sn * .072, 0, 0,
                0, 0, 0, 1, 0,
              ])
              ..color = const Color(0xD6FFFFFF)); // apenas transparente, para que se vean las gemas de abajo
        canvas.restore();
        return;
      }
      final dir = (c2 - a) / (c2 - a).distance, side = Offset(-dir.dy, dir.dx);
      final fade = ((now - s._hintAt) / .3).clamp(0.0, 1.0);
      final mid = Offset.lerp(a, c2, .5)! + dir * (sin(now * 7) * cell * .12);
      final half = cell * (.42 + sin(now * 7).abs() * .06), head = cell * .2;
      final p1 = mid - dir * half, p2 = mid + dir * half;
      void arrow(Color col, double w) {
        final pt = Paint()
          ..color = col.withValues(alpha: fade)
          ..style = PaintingStyle.stroke
          ..strokeWidth = w
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round;
        canvas.drawLine(p1, p2, pt);
        for (final (tip, sg) in [(p1, 1.0), (p2, -1.0)]) {
          canvas.drawPath(
              Path()
                ..moveTo(tip.dx + (dir.dx * sg + side.dx) * head, tip.dy + (dir.dy * sg + side.dy) * head)
                ..lineTo(tip.dx, tip.dy)
                ..lineTo(tip.dx + (dir.dx * sg - side.dx) * head, tip.dy + (dir.dy * sg - side.dy) * head),
              pt);
        }
      }

      arrow(const Color(0xFF1B1140), cell * .2);
      arrow(const Color(0xFFFFE03D), cell * .1);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => true;
}
