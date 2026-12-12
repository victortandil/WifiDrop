import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'chess.dart';
import 'game_fx.dart';
import 'game_page.dart';
import 'games.dart';
import 'live_room.dart';
import 'main.dart';

const _bg = [Color(0xFF2E2E2C), Color(0xFF4A4A47), Color(0xFF3A3A38)];
const _cpu = 'cpu';
const _colors4 = [Color(0xFFF8FAFC), Color(0xFFC8303C), Color(0xFF1F2937), Color(0xFF2F6FD0)]; // blancas, rojas, negras, azules
const _colors2 = [Color(0xFFF8FAFC), Color(0xFF1F2937)];

/// Ajedrez: clásico de 2 o en cruz de 4 (con la compu ocupando lugares libres).
class ChessPage extends StatefulWidget {
  final String peerId, mid;
  final bool solo;
  const ChessPage({super.key, required this.peerId, required this.mid, this.solo = false});

  /// Pruebas: '', '2', '4' (partida a medio jugar con una pieza elegida).
  static String demo = '';

  @override
  State<ChessPage> createState() => _ChessPageState();
}

class _ChessPageState extends State<ChessPage> with SingleTickerProviderStateMixin {
  final _audio = GameAudio.instance;
  final _rnd = Random();
  LiveRoom? _room;
  StreamSubscription? _sub;
  Timer? _timer;
  int _tick = 0;

  int _mode = 2;
  List<String> _seats = [];
  Chess? _g;
  int? _sel;
  List<int> _targets = [];
  List<int> _danger = []; // piezas propias que quedarían en peligro (se marcan en rojo)
  int _dangerTo = -1;
  bool _paused = false; // el reloj no corre mientras se lee el aviso del modo ayuda
  bool _asking = false;
  bool _help = true; // modo ayuda: avisa si una jugada deja piezas para que las coman
  bool _thinking = false;
  int _confetti = 0;
  bool _endShown = false;
  int _level = 1; // compu: 0 fácil · 1 normal · 2 difícil
  int _clockMin = 0; // 0 = sin reloj
  List<double> _left = []; // segundos que le quedan a cada asiento
  DateTime _turnStart = DateTime.now();
  Map<String, dynamic>? _saved; // partida guardada para seguir
  _MoveFx? _fx; // animación de la última jugada
  late final AnimationController _anim = AnimationController(vsync: this, duration: const Duration(milliseconds: 560))
    ..addListener(() {
      if (mounted) setState(() {});
    });

  String get _me => appState.me.id;
  bool get _host => widget.solo || ChessPage.demo.isNotEmpty || (_room?.isHost ?? true);
  List<String> get _humans => widget.solo || _room == null ? [_me] : _room!.players;
  int get _mySeat => _seats.indexOf(_me);
  String _name(String id) => id == _cpu ? 'Compu' : (id == _me ? 'Vos' : (_room?.name(id) ?? 'Jugador'));
  Color _col(int seat) => (_g?.players ?? _mode) == 4 ? _colors4[seat] : _colors2[seat];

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
    if (ChessPage.demo.isNotEmpty) {
      _mode = int.parse(ChessPage.demo[0]);
      _seats = _mode == 4 ? [_me, _cpu, 'pc2', _cpu] : [_me, 'pc1'];
      final g = Chess(_mode);
      final r = Random(3);
      for (var k = 0; k < (_mode == 4 ? 14 : 8); k++) {
        final m = g.bestMove(g.turn, r);
        if (m == null) break;
        g.play(g.turn, m.$1, m.$2);
      }
      while (g.turn != 0 && !g.over) {
        final m = g.bestMove(g.turn, r)!;
        g.play(g.turn, m.$1, m.$2);
      }
      _g = g;
      if (ChessPage.demo.endsWith('a')) {
        // captura a mitad de animación
        final caps = [for (final m in g.legal(g.turn)) if (g.board[m.$2] > 0) m];
        final m = caps.isNotEmpty ? caps.first : g.legal(g.turn).first;
        final prev = List.of(g.board);
        g.play(g.turn, m.$1, m.$2);
        _fx = _MoveFx.diff(prev, g.board, m.$1, m.$2);
        _anim.value = caps.isNotEmpty ? .8 : .5;
      }
      _clockMin = 5;
      _left = List.filled(_mode, 287.0);
      _turnStart = DateTime.now();
      final mine = [for (final m in g.legal(0)) m.$1].toSet().toList()..sort();
      if (mine.isNotEmpty) {
        _sel = mine[mine.length ~/ 2];
        _targets = g.targets(_sel!);
      }
      return;
    }
    if (!widget.solo) {
      final g = _game;
      if (g != null) {
        _room = LiveRoom.of(g, widget.mid, _me)..start();
        _sub = _room!.stream.listen(_onLive);
        if (_room!.players.length > 2) _mode = 4;
      }
    }
    SharedPreferences.getInstance().then((p) {
      if (mounted) setState(() => _help = p.getBool('chess_help') ?? true);
    });
    _timer = Timer.periodic(const Duration(milliseconds: 250), (_) => _loop());
    if (_host) _loadSave();
  }

  @override
  void dispose() {
    _save();
    _anim.dispose();
    _timer?.cancel();
    _sub?.cancel();
    _room?.dispose();
    _audio.stopMusic();
    super.dispose();
  }

  // ---------------- partida ----------------
  void _start() {
    final humans = _humans;
    final seats = List.filled(_mode, _cpu);
    // con dos personas en el de 4, quedan enfrentadas
    final order = _mode == 4 ? [0, 2, 1, 3] : [0, 1];
    for (var k = 0; k < humans.length && k < _mode; k++) {
      seats[order[k]] = humans[k];
    }
    setState(() {
      _seats = seats;
      _g = Chess(_mode);
      _sel = null;
      _targets = [];
      _endShown = false;
      _left = List.filled(_mode, _clockMin * 60.0);
      _turnStart = DateTime.now();
      _saved = null;
    });
    _audio.play('start');
    _send();
    _save();
  }

  // ---------------- guardar y seguir después ----------------
  String get _saveKey => widget.solo ? 'chess14_solo' : 'chess14_${widget.mid}';

  Future<void> _loadSave() async {
    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.getString(_saveKey);
      if (raw == null) return;
      final j = jsonDecode(raw) as Map<String, dynamic>;
      final g = Chess.replay((j['mode'] as num).toInt(), j['moves'] as List);
      if (g.over) return;
      if (mounted && _g == null) setState(() => _saved = j);
    } catch (_) {}
  }

  void _resume() {
    final j = _saved!;
    setState(() {
      _mode = (j['mode'] as num).toInt();
      _seats = [for (final x in j['seats'] as List) '$x'];
      _level = (j['level'] as num?)?.toInt() ?? 1;
      _clockMin = (j['clock'] as num?)?.toInt() ?? 0;
      _left = [for (final x in (j['left'] as List? ?? List.filled(_mode, 0))) (x as num).toDouble()];
      _g = Chess.replay(_mode, j['moves'] as List);
      _turnStart = DateTime.now();
      _saved = null;
      _endShown = false;
    });
    _audio.play('start');
    _send();
  }

  Future<void> _save() async {
    final g = _g;
    if (!_host || g == null || ChessPage.demo.isNotEmpty) return;
    try {
      final p = await SharedPreferences.getInstance();
      if (g.over) {
        await p.remove(_saveKey);
        return;
      }
      _commitClockPreview();
      await p.setString(_saveKey, jsonEncode({'mode': g.players, 'seats': _seats, 'moves': g.history, 'level': _level, 'clock': _clockMin, 'left': _left}));
    } catch (_) {}
  }

  // ---------------- reloj ----------------
  /// Segundos que se le suman a una persona cuando se queda sin tiempo y la compu mueve por ella.
  int get _bonus => _clockMin <= 1 ? 20 : 30;

  double get _elapsed => DateTime.now().difference(_turnStart).inMilliseconds / 1000;

  /// Segundos que le quedan al asiento [s] (el que juega va descontando).
  double _remaining(int s) {
    if (_clockMin == 0 || s >= _left.length) return 0;
    final g = _g;
    return max(0, _left[s] - (g != null && !g.over && g.turn == s && !_paused ? _elapsed : 0));
  }

  /// Descuenta el tiempo usado por quien estaba jugando y arranca el del siguiente.
  void _commitClock() {
    final g = _g;
    if (_clockMin > 0 && g != null && g.turn < _left.length) _left[g.turn] = _remaining(g.turn);
    _turnStart = DateTime.now();
  }

  void _commitClockPreview() {
    final g = _g;
    if (_clockMin > 0 && g != null && !g.over && g.turn < _left.length) {
      _left[g.turn] = _remaining(g.turn);
      _turnStart = DateTime.now();
    }
  }

  void _loop() {
    if (!mounted) return;
    _tick++;
    final g = _g;
    if (g != null && _host && !g.over && !_thinking && _seats.isNotEmpty && _seats[g.turn] == _cpu) {
      _thinking = true;
      final n = g.history.length;
      Future.delayed(Duration(milliseconds: 500 + _rnd.nextInt(500)), () {
        if (!mounted || _g != g || g.history.length != n || g.over) {
          _thinking = false;
          return;
        }
        final m = g.bestMove(g.turn, _rnd, level: _level);
        if (m != null) _doMove(g.turn, m.$1, m.$2, Chess.queen);
        _thinking = false;
      });
    }
    if (_targets.isNotEmpty || _danger.isNotEmpty || (_clockMin > 0 && g != null && !g.over)) setState(() {});
    // se terminó el tiempo de quien juega (lo decide el anfitrión)
    // si el aviso quedó abierto pero la partida cambió (por la red), se cierra solo
    if (_asking && (g == null || g.over || g.turn != _mySeat)) {
      _asking = false;
      Navigator.of(context, rootNavigator: true).maybePop(false);
    }
    // ya no queda ninguna persona en juego: termina (no se queda jugando la compu sola)
    if (g != null && _host && !g.over && _seats.isNotEmpty && ![for (var k = 0; k < g.players; k++) if (g.alive[k] && _seats[k] != _cpu) k].isNotEmpty) {
      g.endNow('no queda nadie más que la compu');
      _finish();
      _send();
      _save();
      setState(() {});
      return;
    }
    if (g != null && _host && _clockMin > 0 && !g.over && !_paused && _remaining(g.turn) <= 0 && _seats[g.turn] != _cpu) {
      // a una persona se le terminó el tiempo: la compu juega por ella (una jugada válida)
      // y le suma unos segundos, así no pierde la partida
      final s = g.turn;
      final m = g.bestMove(s, _rnd, level: 0);
      if (m != null) {
        _doMove(s, m.$1, m.$2, Chess.queen);
        _left[s] = _bonus.toDouble();
        if (_seats[s] == _me) {
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(SnackBar(behavior: SnackBarBehavior.floating, content: Text('⏱ Se te terminó el tiempo: la compu movió por vos. Te sumo $_bonus segundos.')));
        }
        _send();
        _save();
        return;
      }
    }
    if (g != null && _host && _clockMin > 0 && !g.over && !_paused && _remaining(g.turn) <= 0) {
      final outBefore = g.out.length;
      final s = g.turn;
      _left[s] = 0;
      final prev = List.of(g.board);
      if (g.timeout(s)) {
        _animate(prev);
        if (_seats[s] == _me) {
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(const SnackBar(behavior: SnackBarBehavior.floating, content: Text('⏱ Se te terminó el tiempo')));
        }
        _turnStart = DateTime.now();
        _afterMove(false, outBefore);
        _send();
        _save();
      }
    }
    if (_room != null && _host && _tick % 8 == 0) _send();
    if (_room != null && !_host && _tick % 8 == 0) _room!.sendHost({'ev': 'hi'});
  }

  void _doMove(int seat, int from, int to, int promo) {
    final g = _g!;
    final capture = g.board[to] > 0 || (Chess.typeOf(g.board[from]) == Chess.pawn && from % g.size != to % g.size && from ~/ g.size != to ~/ g.size);
    final outBefore = g.out.length;
    final turnBefore = g.turn;
    final keep = _remaining(turnBefore);
    final prev = List.of(g.board);
    if (!g.play(seat, from, to, promo: promo)) return;
    _animate(prev, from: from, to: to);
    if (_clockMin > 0) _left[turnBefore] = keep;
    _turnStart = DateTime.now();
    _afterMove(capture, outBefore);
    _send();
    _save();
  }

  void _afterMove(bool capture, int outBefore) {
    final g = _g!;
    _sel = null;
    _targets = [];
    if (g.over) {
      _finish();
    } else if (g.out.length > outBefore) {
      _audio.play('boom');
      HapticFeedback.heavyImpact();
    } else if (_anyCheck()) {
      _audio.play('shake', volume: .8);
    } else {
      _audio.play(capture ? 'capture' : 'place', volume: .8);
    }
    setState(() {});
  }

  /// Anima el paso de [prev] al tablero actual (la pieza que se mueve viaja; lo comido estalla).
  void _animate(List<int> prev, {int? from, int? to}) {
    final g = _g;
    if (g == null) return;
    _fx = _MoveFx.diff(prev, g.board, from, to);
    _anim.forward(from: 0);
  }

  /// Solo contra la compu: vuelve atrás hasta antes de mi última jugada.
  bool get _canUndo => _room == null && (_g?.movers.contains(_mySeat) ?? false);

  void _undoMove() {
    final g = _g;
    if (g == null || !_canUndo) return;
    final k = g.movers.lastIndexOf(_mySeat);
    final prev = List.of(g.board);
    final ng = Chess.replay(g.players, g.history.sublist(0, k));
    setState(() {
      _g = ng;
      _sel = null;
      _targets = [];
      _endShown = false;
      _turnStart = DateTime.now();
    });
    HapticFeedback.selectionClick();
    _audio.play('tap', volume: .6);
    _animate(prev);
    _save();
  }

  bool _anyCheck() {
    final g = _g!;
    for (var s = 0; s < g.players; s++) {
      if (g.alive[s] && g.inCheck(s)) return true;
    }
    return false;
  }

  void _finish() {
    if (_endShown) return;
    _endShown = true;
    final g = _g!;
    final won = g.winner != null && g.winner! >= 0 && _seats[g.winner!] == _me;
    _audio.play(won ? 'win' : (g.winner == -1 ? 'draw' : 'lose'));
    if (won) _confetti++;
    if (_room != null && _host) {
      final w = g.winner == null || g.winner! < 0 ? 'empate' : _seats[g.winner!];
      final scores = <String, int>{};
      for (var s = 0; s < _seats.length; s++) {
        if (_seats[s] == _cpu) continue;
        // puntos: cuánto aguantó (el último en pie, más)
        scores[_seats[s]] = g.alive[s] ? g.players : g.out.indexOf(s) + 1;
      }
      _room!.record(w == _cpu ? 'empate' : w, scores);
    }
  }

  Future<void> _tap(int sq) async {
    final g = _g;
    if (g == null || g.over || _mySeat < 0 || g.turn != _mySeat) {
      // fuera de turno igual se pueden ver los movimientos de las piezas propias
      if (g != null && _mySeat >= 0 && Chess.ownerOf(g.board[sq]) == _mySeat) {
        setState(() {
          _sel = sq;
          _targets = _previewTargets(sq);
        });
      }
      return;
    }
    if (_sel != null && _targets.contains(sq)) {
      var promo = Chess.queen;
      if (g.isPromotion(_sel!, sq)) promo = await _askPromo() ?? Chess.queen;
      final from = _sel!;
      // ¿esta jugada deja alguna pieza para que la coman? avisar y pedir confirmación
      final risky = _help ? g.newlyHanging(from, sq) : const <int>[];
      if (_help && risky.isNotEmpty) {
        setState(() {
          _danger = [for (final i in risky) i == sq ? from : i];
          _dangerTo = sq;
        });
        // el reloj se detiene mientras leés el aviso
        _commitClockPreview();
        _paused = true;
        _asking = true;
        final ok = await _askRisky(g, from, sq, risky);
        _asking = false;
        _paused = false;
        _turnStart = DateTime.now();
        if (!mounted) return;
        setState(() {
          _danger = [];
          _dangerTo = -1;
        });
        if (ok != true || _g != g || g.turn != _mySeat) return;
      }
      if (_host) {
        _doMove(_mySeat, from, sq, promo);
      } else {
        // se juega ya en pantalla y se le avisa al anfitrión (que manda la verdad)
        final capture = g.board[sq] > 0;
        final outBefore = g.out.length;
        final prev = List.of(g.board);
        if (g.play(_mySeat, from, sq, promo: promo)) {
          _animate(prev, from: from, to: sq);
          _afterMove(capture, outBefore);
          for (final ms in const [0, 600, 1800]) {
            Future.delayed(Duration(milliseconds: ms), () {
              if (_g == g) _room?.sendHost({'ev': 'cm', 'n': g.history.length - 1, 'm': [from, sq, promo]});
            });
          }
        }
      }
      return;
    }
    if (Chess.ownerOf(g.board[sq]) == _mySeat) {
      HapticFeedback.selectionClick();
      _audio.play('tap', volume: .4);
      setState(() {
        _sel = sq;
        _targets = g.targets(sq);
      });
    } else {
      setState(() {
        _sel = null;
        _targets = [];
      });
    }
  }

  static const _pieceNames = ['', 'el peón', 'el caballo', 'el alfil', 'la torre', 'la dama', 'el rey'];

  Future<bool?> _askRisky(Chess g, int from, int to, List<int> risky) {
    final names = <String>[];
    for (final i in risky) {
      final n = _pieceNames[Chess.typeOf(g.board[i == to ? from : i])];
      if (!names.contains(n)) names.add(n);
    }
    final list = names.length == 1 ? names.first : '${names.sublist(0, names.length - 1).join(', ')} y ${names.last}';
    HapticFeedback.mediumImpact();
    _audio.play('shake', volume: .5);
    return showDialog<bool>(
      context: context,
      barrierColor: Colors.black26,
      builder: (ctx) => AlertDialog(
        alignment: Alignment.bottomCenter,
        icon: const Icon(Icons.warning_amber_rounded, color: Color(0xFFDC2626), size: 40),
        title: const Text('¡Cuidado!', style: TextStyle(fontWeight: FontWeight.w900)),
        content: Text('Si movés ahí, te pueden comer $list en la próxima jugada. ${risky.length == 1 ? 'Está marcada' : 'Están marcadas'} en rojo.\n\n¿Querés mover igual?', textAlign: TextAlign.center, style: const TextStyle(fontSize: 16)),
        actionsAlignment: MainAxisAlignment.spaceEvenly,
        actions: [
          OutlinedButton.icon(onPressed: () => Navigator.pop(ctx, false), icon: const Icon(Icons.close_rounded), label: const Text('Cancelar', style: TextStyle(fontWeight: FontWeight.w800))),
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFDC2626)),
            onPressed: () => Navigator.pop(ctx, true),
            icon: const Icon(Icons.check_rounded),
            label: const Text('Mover igual', style: TextStyle(fontWeight: FontWeight.w800)),
          ),
        ],
      ),
    );
  }

  /// Vista previa fuera de turno: movimientos que tendría si le tocara.
  List<int> _previewTargets(int sq) {
    final g = _g!;
    final seat = Chess.ownerOf(g.board[sq]);
    final keep = g.turn;
    g.turn = seat;
    final t = g.targets(sq);
    g.turn = keep;
    return t;
  }

  Future<int?> _askPromo() => showDialog<int>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('¿En qué corona el peón?'),
          content: Wrap(spacing: 10, runSpacing: 10, alignment: WrapAlignment.center, children: [
            for (final (t, n) in const [(Chess.queen, 'Dama'), (Chess.rook, 'Torre'), (Chess.bishop, 'Alfil'), (Chess.knight, 'Caballo')])
              InkWell(
                onTap: () => Navigator.pop(c, t),
                borderRadius: BorderRadius.circular(14),
                child: Container(
                  width: 74,
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(color: const Color(0xFFF5DEB3), borderRadius: BorderRadius.circular(14)),
                  child: Column(children: [
                    SizedBox(width: 44, height: 44, child: CustomPaint(painter: _PiecePainter(t, _col(_mySeat)))),
                    Text(n, style: const TextStyle(fontWeight: FontWeight.w800, color: Colors.black)),
                  ]),
                ),
              ),
          ]),
        ),
      );

  // ---------------- red ----------------
  Future<void> _send() async {
    final room = _room;
    final g = _g;
    if (room == null || !room.isHost || g == null) return;
    await room.send({'ev': 'cs', 'mode': g.players, 'seats': _seats, 'moves': g.history, 'clock': _clockMin, 'left': _left, 'el': (_elapsed * 1000).round()});
  }

  void _onLive((String, Map<String, dynamic>) e) {
    final (src, d) = e;
    if (!mounted) return;
    if (_host) {
      if (d['ev'] == 'cm' && _g != null) {
        final g = _g!;
        final n = (d['n'] as num?)?.toInt() ?? -1;
        final m = [for (final x in d['m'] as List) (x as num).toInt()];
        if (n == g.history.length && _seats.indexOf(src) == g.turn) {
          _doMove(g.turn, m[0], m[1], m[2]);
        } else {
          _send();
        }
      }
      return;
    }
    if (d['ev'] != 'cs' || src != _room!.host) return;
    final moves = d['moves'] as List? ?? const [];
    final mode = (d['mode'] as num).toInt();
    final seats = [for (final x in d['seats'] as List) '$x'];
    _clockMin = (d['clock'] as num?)?.toInt() ?? 0;
    _left = [for (final x in (d['left'] as List? ?? const [])) (x as num).toDouble()];
    _turnStart = DateTime.now().subtract(Duration(milliseconds: (d['el'] as num?)?.toInt() ?? 0));
    final g = _g;
    if (g == null || g.players != mode || moves.length != g.history.length || !_sameStart(moves, g)) {
      final before = g?.history.length ?? 0;
      final outBefore = g?.out.length ?? 0;
      _seats = seats;
      _mode = mode;
      final prev = g == null ? null : List.of(g.board);
      _g = Chess.replay(mode, moves);
      if (prev != null && g!.players == mode && _g!.history.length == before + 1) _animate(prev, from: _g!.lastFrom, to: _g!.lastTo);
      if (g == null) _audio.play('start');
      if (_g!.history.length > before && g != null) {
        _afterMove(false, outBefore);
      } else {
        setState(() {});
      }
      if (_g!.over) _finish();
    }
  }

  bool _sameStart(List moves, Chess g) {
    for (var k = 0; k < moves.length; k++) {
      final a = moves[k] as List, b = g.history[k];
      if ((a[0] as num).toInt() != b[0] || (a[1] as num).toInt() != b[1]) return false;
    }
    return true;
  }

  Future<void> _again() async {
    if (widget.solo || _room == null) {
      _start();
      return;
    }
    final res = await createRoom('chess', _room!.others, rematchOf: widget.mid);
    if (res != null && mounted) openGame(context, res.$2, res.$1, replace: true);
  }

  // ---------------- pantalla ----------------
  @override
  Widget build(BuildContext context) {
    final g = _g;
    return Scaffold(
      extendBodyBehindAppBar: true,
      backgroundColor: _bg.first,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        foregroundColor: Colors.white,
        elevation: 0,
        title: const Text('AJEDREZ', style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: 3)),
        actions: [
          if (g != null)
            IconButton(
              iconSize: 30,
              tooltip: _help ? 'Modo ayuda activado: te aviso si dejás piezas para que te las coman' : 'Modo ayuda desactivado',
              onPressed: () async {
                setState(() => _help = !_help);
                ScaffoldMessenger.of(context)
                  ..hideCurrentSnackBar()
                  ..showSnackBar(SnackBar(
                    behavior: SnackBarBehavior.floating,
                    duration: const Duration(seconds: 2),
                    content: Text(_help ? '🛟 Modo ayuda activado: te aviso si una jugada deja piezas en peligro' : 'Modo ayuda desactivado'),
                  ));
                try {
                  (await SharedPreferences.getInstance()).setBool('chess_help', _help);
                } catch (_) {}
              },
              icon: Icon(_help ? Icons.health_and_safety_rounded : Icons.health_and_safety_outlined, color: _help ? const Color(0xFF4ADE80) : Colors.white54),
            ),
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
        colors: _bg,
        child: Stack(children: [
          SafeArea(child: g == null ? (_host ? _setup() : _waiting()) : _playing(g)),
          Positioned.fill(child: Confetti(shot: _confetti)),
        ]),
      ),
    );
  }

  Widget _waiting() => Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const SizedBox(width: 44, height: 44, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 4)),
          const SizedBox(height: 14),
          Text('${_room?.name(_room!.host) ?? ''} está armando la partida', style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800)),
        ]),
      );

  Widget _setup() {
    final humans = _humans.length;
    final can2 = humans <= 2;
    if (!can2) _mode = 4;
    Widget card(int mode, String title, String sub) {
      final on = _mode == mode;
      final enabled = mode == 4 || can2;
      return Expanded(
        child: Opacity(
          opacity: enabled ? 1 : .35,
          child: GestureDetector(
            onTap: enabled ? () => setState(() => _mode = mode) : null,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              margin: const EdgeInsets.all(6),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(20),
                color: on ? const Color(0xFFF5DEB3) : Colors.white.withValues(alpha: .08),
                border: Border.all(color: on ? Colors.white : Colors.white24, width: on ? 3 : 1),
                boxShadow: on ? const [BoxShadow(color: Color(0x88F5DEB3), blurRadius: 18)] : null,
              ),
              child: Column(children: [
                SizedBox(height: 96, child: AspectRatio(aspectRatio: 1, child: CustomPaint(painter: _MiniBoardPainter(mode)))),
                const SizedBox(height: 8),
                Text(title, style: TextStyle(color: on ? Colors.black : Colors.white, fontWeight: FontWeight.w900, fontSize: 17)),
                Text(sub, textAlign: TextAlign.center, style: TextStyle(color: on ? Colors.black87 : Colors.white70, fontSize: 12)),
              ]),
            ),
          ),
        ),
      );
    }

    final cpus = _mode - min(humans, _mode);
    return ListView(padding: const EdgeInsets.all(16), children: [
      const SizedBox(height: 8),
      const Center(child: Text('♞', style: TextStyle(fontSize: 64, color: Color(0xFFF5DEB3)))),
      const SizedBox(height: 10),
      Row(children: [
        card(2, 'Clásico', 'Dos jugadores'),
        card(4, 'Cruz de 4', 'Cuatro jugadores en un tablero en cruz'),
      ]),
      const SizedBox(height: 12),
      Center(
        child: Text(
          '${humans == 1 ? 'Vos' : '$humans personas'}${cpus > 0 ? ' + $cpus de la compu' : ''}',
          style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w800),
        ),
      ),
      const SizedBox(height: 6),
      Text(
        _mode == 4
            ? 'Juegan de a uno por turno (blancas, rojas, negras, azules). Los peones coronan al llegar al borde contrario. Quien recibe mate o pierde el rey queda afuera: gana el último en pie.'
            : 'Reglas normales: enroque, captura al paso, coronación, jaque mate y tablas.',
        textAlign: TextAlign.center,
        style: const TextStyle(color: Colors.white70),
      ),
      const SizedBox(height: 16),
      if (cpus > 0) ...[
        _lbl('COMPU'),
        _choices([(0, '🙂 Fácil'), (1, '😐 Normal'), (2, '😈 Difícil')], _level, (v) => _level = v),
        const SizedBox(height: 12),
      ],
      _lbl('RELOJ POR JUGADOR'),
      if (_clockMin > 0)
        Padding(
          padding: const EdgeInsets.only(bottom: 6, left: 4),
          child: Text('Si se te acaba el tiempo, la compu mueve por vos y te suma $_bonus segundos.', style: const TextStyle(color: Colors.white60, fontSize: 12)),
        ),
      _choices([(0, 'Sin reloj'), (1, '⏱ 1 min'), (3, '⏱ 3 min'), (5, '⏱ 5 min'), (10, '⏱ 10 min')], _clockMin, (v) => _clockMin = v),
      const SizedBox(height: 22),
      if (_saved != null) ...[
        SizedBox(
          height: 56,
          child: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(foregroundColor: Colors.white, side: const BorderSide(color: Color(0xFFF5DEB3), width: 2), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22))),
            onPressed: _resume,
            icon: const Icon(Icons.restore_rounded),
            label: Text('Seguir la partida guardada (${(_saved!['moves'] as List).length} jugadas)', style: const TextStyle(fontWeight: FontWeight.w900)),
          ),
        ),
        const SizedBox(height: 10),
      ],
      SizedBox(
        height: 62,
        child: FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: const Color(0xFFF5DEB3), foregroundColor: Colors.black, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22))),
          onPressed: _start,
          icon: const Icon(Icons.play_arrow_rounded, size: 32),
          label: const Text('¡JUGAR!', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900, letterSpacing: 2)),
        ),
      ),
    ]);
  }

  Widget _lbl(String t) => Padding(
        padding: const EdgeInsets.only(bottom: 6, left: 4),
        child: Text(t, style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w900, letterSpacing: 2, fontSize: 12)),
      );

  Widget _choices(List<(int, String)> opts, int value, void Function(int) set) => Wrap(spacing: 8, runSpacing: 6, children: [
        for (final (v, label) in opts)
          ChoiceChip(
            label: Text(label, style: const TextStyle(fontWeight: FontWeight.w800)),
            selected: value == v,
            onSelected: (_) => setState(() => set(v)),
          ),
      ]);

  String _fmtClock(double secs) {
    final t = secs.ceil();
    return '${t ~/ 60}:${(t % 60).toString().padLeft(2, '0')}';
  }

  /// Cuartos de vuelta para que mi tablero quede abajo.
  int get _quarter {
    final s = max(0, _mySeat);
    if ((_g?.players ?? 2) == 2) return s == 1 ? 2 : 0;
    return const [0, 3, 2, 1][s];
  }

  Widget _playing(Chess g) {
    final mySeat = _mySeat;
    final myTurn = !g.over && g.turn == mySeat;
    final out = mySeat >= 0 && !g.alive[mySeat];
    final status = g.over
        ? (g.winner == null || g.winner! < 0
            ? '🤝 Tablas · ${g.endReason}'
            : (_seats[g.winner!] == _me ? '🏆 ¡Ganaste!' : '${out ? '😵 Quedaste afuera · ' : '🏆 '}Ganó ${_name(_seats[g.winner!])}'))
        : (myTurn ? (g.inCheck(mySeat) ? '⚠️ ¡Jaque! Te toca' : '👉 Te toca') : 'Juega ${_name(_seats[g.turn])}${_seats[g.turn] == _cpu ? '…' : ''}');
    return Column(children: [
      // jugadores
      Padding(
        padding: const EdgeInsets.fromLTRB(10, 4, 10, 6),
        child: Wrap(alignment: WrapAlignment.center, spacing: 6, runSpacing: 6, children: [
          for (var s = 0; s < g.players; s++) _playerChip(g, s),
        ]),
      ),
      AnimatedContainer(
        duration: const Duration(milliseconds: 250),
        margin: const EdgeInsets.symmetric(horizontal: 14),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: myTurn ? const Color(0xFFF5DEB3) : Colors.white.withValues(alpha: .1),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Text(status, textAlign: TextAlign.center, style: TextStyle(color: myTurn ? Colors.black : Colors.white, fontWeight: FontWeight.w900, fontSize: 16)),
      ),
      const SizedBox(height: 8),
      Expanded(
        child: Center(
          child: AspectRatio(
            aspectRatio: 1,
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: InteractiveViewer(
                maxScale: g.players == 4 ? 4 : 2,
                child: LayoutBuilder(builder: (context, box) {
                  final side = box.maxWidth;
                  return GestureDetector(
                    onTapUp: (d) {
                      final cell = side / g.size;
                      final dr = (d.localPosition.dy / cell).floor(), dc = (d.localPosition.dx / cell).floor();
                      final (r, c) = _fromDisplay(dr, dc, g.size);
                      if (g.valid(r, c)) _tap(r * g.size + c);
                    },
                    child: CustomPaint(
                      size: Size(side, side),
                      painter: _BoardPainter(g, _quarter, _sel, _targets, _col, _tick, _danger, _dangerTo, _anim.isAnimating || _anim.value > 0 && _anim.value < 1 ? _fx : null, _anim.value),
                    ),
                  );
                }),
              ),
            ),
          ),
        ),
      ),
      if (!g.over && (g.players == 4 || _canUndo))
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
          child: Row(children: [
            Expanded(
              child: g.players == 4 ? const Text('Pellizcá para acercar el tablero', style: TextStyle(color: Colors.white54, fontSize: 12)) : const SizedBox(),
            ),
            if (_canUndo) _undoBtn(),
          ]),
        ),
      if (g.over)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
          child: Row(children: [
            if (_canUndo) ...[_undoBtn(), const SizedBox(width: 10)],
            if (_host)
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(minimumSize: const Size(0, 56), backgroundColor: const Color(0xFFF5DEB3), foregroundColor: Colors.black),
                  onPressed: _again,
                  icon: const Icon(Icons.replay_rounded),
                  label: Text(widget.solo || _room == null ? 'Otra' : 'Revancha', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 17)),
                ),
              ),
            if (_host) const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 56), foregroundColor: Colors.white),
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.close_rounded),
                label: const Text('Salir', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 17)),
              ),
            ),
          ]),
        ),
    ]);
  }

  Widget _undoBtn() => Tooltip(
        message: 'Deshacer mi última jugada',
        child: IconButton.filled(
          iconSize: 30,
          style: IconButton.styleFrom(minimumSize: const Size(56, 56), backgroundColor: Colors.white.withValues(alpha: .16), foregroundColor: Colors.white),
          onPressed: _undoMove,
          icon: const Icon(Icons.undo_rounded),
        ),
      );

  (int, int) _fromDisplay(int r, int c, int n) {
    var rr = r, cc = c;
    // girar al revés: (4 - q) vueltas en sentido horario
    for (var k = 0; k < (4 - _quarter) % 4; k++) {
      final t = rr;
      rr = cc;
      cc = n - 1 - t;
    }
    return (rr, cc);
  }

  Widget _playerChip(Chess g, int s) {
    final turn = !g.over && g.turn == s;
    final dead = !g.alive[s];
    final label = _name(_seats.length > s ? _seats[s] : _cpu);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 250),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: turn ? Colors.white : Colors.white.withValues(alpha: .1),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _col(s), width: turn ? 3 : 2),
        boxShadow: turn ? [BoxShadow(color: _col(s).withValues(alpha: .7), blurRadius: 14)] : null,
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        SizedBox(width: 20, height: 20, child: CustomPaint(painter: _PiecePainter(Chess.king, _col(s)))),
        const SizedBox(width: 6),
        Text(label,
            style: TextStyle(
              color: turn ? Colors.black : Colors.white,
              fontWeight: FontWeight.w800,
              decoration: dead ? TextDecoration.lineThrough : null,
            )),
        if (dead) const Text(' ✖', style: TextStyle(color: Color(0xFFF87171), fontWeight: FontWeight.w900)),
        if (_clockMin > 0 && !dead) ...[
          const SizedBox(width: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: _remaining(s) < 30 ? const Color(0xFFDC2626) : Colors.black.withValues(alpha: .35),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(_fmtClock(_remaining(s)), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontFeatures: [FontFeature.tabularFigures()])),
          ),
        ],
        if (!dead && g.inCheck(s)) const Text(' ¡jaque!', style: TextStyle(color: Color(0xFFF87171), fontWeight: FontWeight.w900)),
      ]),
    );
  }
}

/// Tablero: casillas, cruz de 4, último movimiento, jaques y movimientos posibles.
class _BoardPainter extends CustomPainter {
  final Chess g;
  final int quarter;
  final int? sel;
  final List<int> targets;
  final Color Function(int) col;
  final int tick;
  final List<int> danger;
  final int dangerTo;
  final _MoveFx? fx;
  final double t;
  _BoardPainter(this.g, this.quarter, this.sel, this.targets, this.col, this.tick, this.danger, this.dangerTo, this.fx, this.t);

  (int, int) _disp(int r, int c) {
    var rr = r, cc = c;
    for (var k = 0; k < quarter; k++) {
      final t = rr;
      rr = cc;
      cc = g.size - 1 - t;
    }
    return (rr, cc);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final n = g.size;
    final cell = size.width / n;
    Rect rectOf(int sq) {
      final (r, c) = _disp(sq ~/ n, sq % n);
      return Rect.fromLTWH(c * cell, r * cell, cell, cell);
    }

    const light = Color(0xFFDCDCDA), dark = Color(0xFFADADAB);
    // marco
    // sombra suave debajo del tablero
    for (var i = 0; i < n * n; i++) {
      if (g.valid(i ~/ n, i % n)) canvas.drawRect(rectOf(i).shift(Offset(cell * .06, cell * .08)), Paint()..color = const Color(0x33000000));
    }
    final checked = <int>{};
    for (var s = 0; s < g.players; s++) {
      if (g.alive[s] && g.inCheck(s)) checked.add(g.kingOf(s));
    }
    for (var i = 0; i < n * n; i++) {
      final r = i ~/ n, c = i % n;
      if (!g.valid(r, c)) continue;
      final isLight = (r + c).isEven;
      var color = isLight ? light : dark;
      if (i == g.lastFrom || i == g.lastTo) color = Color.lerp(color, const Color(0xFFF6F669), .55)!;
      if (i == sel) color = Color.lerp(color, const Color(0xFF7FC97F), .7)!;
      final rect = rectOf(i);
      canvas.drawRect(rect, Paint()..color = color);
      if (danger.contains(i)) color = Color.lerp(color, const Color(0xFFEF4444), .75)!;
      if (checked.contains(i)) {
        canvas.drawRect(rect, Paint()..shader = RadialGradient(colors: [const Color(0xEEFF2222), const Color(0x00FF2222)]).createShader(rect));
      }
    }
    // piezas (las que se están moviendo o apareciendo se dibujan aparte)
    final fx = this.fx;
    final hidden = <int>{if (fx != null) ...[for (final m in fx.moves) m.$2, ...fx.come]};
    for (var i = 0; i < n * n; i++) {
      final p = g.board[i];
      if (p <= 0 || hidden.contains(i)) continue;
      final rect = rectOf(i).deflate(cell * .06);
      _drawPiece(canvas, rect, Chess.typeOf(p), col(Chess.ownerOf(p)));
    }
    if (fx != null) _paintFx(canvas, fx, rectOf, cell);
    // piezas en peligro: anillo rojo que late; y la casilla a la que se quiere mover
    final beat = .5 + .5 * sin(tick * .9);
    for (final d in danger) {
      canvas.drawRect(rectOf(d).deflate(cell * .04), Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = cell * (.07 + .04 * beat)
        ..color = const Color(0xFFDC2626));
    }
    if (dangerTo >= 0) {
      final r = rectOf(dangerTo);
      canvas.drawCircle(r.center, cell * .3, Paint()..color = const Color(0x55DC2626));
      canvas.drawCircle(r.center, cell * .3, Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = cell * .06
        ..color = const Color(0xFFDC2626));
    }
    // movimientos posibles: puntos y anillos (que laten)
    final pulse = .85 + .15 * sin(tick * .6);
    for (final t in targets) {
      final rect = rectOf(t);
      final cap = g.board[t] > 0;
      if (cap) {
        canvas.drawCircle(rect.center, cell * .46, Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = cell * .09
          ..color = const Color(0xCCDC2626));
      } else {
        canvas.drawCircle(rect.center, cell * .17 * pulse, Paint()..color = const Color(0x99166534));
      }
    }
  }

  void _paintFx(Canvas canvas, _MoveFx fx, Rect Function(int) rectOf, double cell) {
    final p = Curves.easeInOutCubic.transform(min(1, t / .7));
    const hitAt = .62;
    // lo que se va: lo comido aguanta hasta que llega la pieza y estalla; lo demás se desvanece
    for (final (sq, piece) in fx.gone) {
      final rect = rectOf(sq).deflate(cell * .06);
      final type = Chess.typeOf(piece), color = col(Chess.ownerOf(piece));
      final hit = fx.moves.any((m) => m.$2 == sq);
      if (!hit) {
        _drawPiece(canvas, rect, type, color, alpha: 1 - t);
      } else if (t < hitAt) {
        _drawPiece(canvas, rect, type, color);
      } else {
        final k = (t - hitAt) / (1 - hitAt);
        _drawPiece(canvas, rect, type, color, alpha: 1 - k, scale: 1 + .5 * k, turn: .5 * k);
        final c = rect.center;
        canvas.drawCircle(c, cell * (.3 + .5 * k), Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = cell * .08 * (1 - k)
          ..color = Colors.white.withValues(alpha: 1 - k));
        for (var j = 0; j < 10; j++) {
          final a = j * pi / 5 + .3;
          final d = cell * (.25 + .6 * k);
          canvas.drawCircle(c + Offset(cos(a) * d, sin(a) * d), cell * .07 * (1 - k) + .5, Paint()..color = (j.isEven ? color : const Color(0xFFFFE08A)).withValues(alpha: 1 - k));
        }
      }
    }
    for (final sq in fx.come) {
      final piece = g.board[sq];
      if (piece > 0) _drawPiece(canvas, rectOf(sq).deflate(cell * .06), Chess.typeOf(piece), col(Chess.ownerOf(piece)), alpha: t);
    }
    // las que viajan: se levantan un poco en el medio del recorrido
    for (final (from, to, piece) in fx.moves) {
      final a = rectOf(from), b = rectOf(to);
      final lift = sin(pi * p);
      final r = Rect.lerp(a, b, p)!.deflate(cell * .06);
      canvas.drawOval(Rect.fromCenter(center: r.center + Offset(cell * .08 * lift, cell * .36), width: cell * (.7 - .15 * lift), height: cell * .2), Paint()..color = Colors.black.withValues(alpha: .18 + .15 * lift));
      final shown = t >= .7 && g.board[to] > 0 ? g.board[to] : piece; // al coronar cambia al llegar
      _drawPiece(canvas, r.shift(Offset(0, -cell * .18 * lift)), Chess.typeOf(shown), col(Chess.ownerOf(shown)), scale: 1 + .16 * lift);
    }
  }

  @override
  bool shouldRepaint(_BoardPainter old) => true;
}

/// Lo que cambió en el tablero con una jugada (o al deshacer): piezas que viajan,
/// piezas que se van (comidas o de un jugador eliminado) y piezas que vuelven a aparecer.
class _MoveFx {
  final List<(int, int, int)> moves; // desde, hasta, pieza
  final List<(int, int)> gone; // casilla, pieza
  final Set<int> come;
  _MoveFx(this.moves, this.gone, this.come);

  factory _MoveFx.diff(List<int> prev, List<int> now, int? from, int? to) {
    final v = <int>{}, a = <int>{};
    for (var i = 0; i < now.length; i++) {
      if (prev[i] > 0 && prev[i] != now[i]) v.add(i);
      if (now[i] > 0 && now[i] != prev[i]) a.add(i);
    }
    final moves = <(int, int, int)>[];
    if (from != null && to != null && v.contains(from) && a.contains(to)) {
      moves.add((from, to, prev[from]));
      v.remove(from);
      a.remove(to);
    }
    // el resto se empareja por pieza igual (la torre del enroque, varias jugadas deshechas)
    final n = sqrt(now.length).round();
    for (final dest in a.toList()) {
      int? bestSq;
      var bestD = 1 << 30;
      for (final src in v) {
        if (prev[src] != now[dest]) continue;
        final d = (src ~/ n - dest ~/ n).abs() + (src % n - dest % n).abs();
        if (d < bestD) {
          bestD = d;
          bestSq = src;
        }
      }
      if (bestSq != null) {
        moves.add((bestSq, dest, prev[bestSq]));
        v.remove(bestSq);
        a.remove(dest);
      }
    }
    return _MoveFx(moves, [for (final i in v) (i, prev[i])], a);
  }
}

/// Dibuja una pieza estilo Staunton dentro de [rect], con volumen (degradé) y borde.
void _drawPiece(Canvas canvas, Rect rect, int type, Color color, {double alpha = 1, double scale = 1, double turn = 0}) {
  if (alpha <= 0) return;
  canvas.save();
  if (alpha < 1) canvas.saveLayer(rect.inflate(rect.width), Paint()..color = Colors.white.withValues(alpha: alpha.clamp(0, 1)));
  final c = rect.center;
  canvas.translate(c.dx, c.dy);
  if (turn != 0) canvas.rotate(turn);
  canvas.scale(rect.width / 100 * scale, rect.height / 100 * scale);
  canvas.translate(-50, -50);
  final dark = color.computeLuminance() < .05;
  final line = dark ? const Color(0xFF0B0F19) : Color.lerp(color, Colors.black, .68)!;
  final detail = dark ? const Color(0xFFCBD5E1) : line;
  final fill = Paint()
    ..shader = LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [Color.lerp(color, Colors.white, dark ? .28 : .42)!, color, Color.lerp(color, Colors.black, dark ? .2 : .22)!],
      stops: const [0, .55, 1],
    ).createShader(const Rect.fromLTWH(10, 5, 80, 90));
  final stroke = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 3.6
    ..strokeJoin = StrokeJoin.round
    ..strokeCap = StrokeCap.round
    ..color = line;
  final shine = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 3
    ..strokeCap = StrokeCap.round
    ..color = Colors.white.withValues(alpha: dark ? .22 : .45);
  void both(Path p) {
    canvas.drawPath(p, fill);
    canvas.drawPath(p, stroke);
  }

  void rr(double x, double y, double w, double h, [double r = 4]) => both(Path()..addRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x, y, w, h), Radius.circular(r))));
  void base() {
    rr(28, 70, 44, 9, 3.5);
    rr(20, 78, 60, 13, 5);
    canvas.drawLine(const Offset(27, 82), const Offset(45, 82), shine);
  }

  canvas.drawOval(const Rect.fromLTWH(18, 88, 64, 9), Paint()..color = Colors.black.withValues(alpha: .22));
  switch (type) {
    case Chess.pawn:
      both(Path()
        ..moveTo(35, 74)
        ..cubicTo(38, 64, 44, 60, 44, 50)
        ..lineTo(56, 50)
        ..cubicTo(56, 60, 62, 64, 65, 74)
        ..close());
      rr(35, 46, 30, 7, 3.5);
      both(Path()..addOval(Rect.fromCircle(center: const Offset(50, 33), radius: 13.5)));
      canvas.drawArc(Rect.fromCircle(center: const Offset(50, 33), radius: 8.5), pi * 1.05, pi * .45, false, shine);
      rr(24, 74, 52, 16, 5);
      canvas.drawLine(const Offset(31, 79), const Offset(46, 79), shine);
    case Chess.rook:
      both(Path()
        ..moveTo(33, 72)
        ..lineTo(36, 40)
        ..lineTo(64, 40)
        ..lineTo(67, 72)
        ..close());
      both(Path()
        ..moveTo(28, 42)
        ..lineTo(28, 15)
        ..lineTo(38, 15)
        ..lineTo(38, 22)
        ..lineTo(45, 22)
        ..lineTo(45, 15)
        ..lineTo(55, 15)
        ..lineTo(55, 22)
        ..lineTo(62, 22)
        ..lineTo(62, 15)
        ..lineTo(72, 15)
        ..lineTo(72, 42)
        ..close());
      canvas.drawLine(const Offset(31, 34), const Offset(69, 34), stroke);
      canvas.drawLine(const Offset(41, 46), const Offset(40, 66), shine);
      base();
    case Chess.knight:
      both(Path()
        ..moveTo(31, 72)
        ..cubicTo(31, 60, 40, 54, 46, 47)
        ..lineTo(40, 49)
        ..cubicTo(32, 54, 23, 56, 19, 49)
        ..cubicTo(15, 43, 21, 37, 28, 33)
        ..cubicTo(34, 27, 37, 19, 45, 15)
        ..lineTo(45, 6)
        ..lineTo(54, 13)
        ..cubicTo(72, 16, 82, 34, 80, 52)
        ..cubicTo(79, 61, 73, 66, 72, 72)
        ..close());
      // crin
      canvas.drawPath(
          Path()
            ..moveTo(56, 17)
            ..cubicTo(68, 24, 74, 38, 73, 58),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3
            ..strokeCap = StrokeCap.round
            ..color = detail.withValues(alpha: .75));
      canvas.drawOval(Rect.fromCenter(center: const Offset(40, 27), width: 7, height: 5), Paint()..color = detail);
      canvas.drawCircle(const Offset(24, 45), 2.2, Paint()..color = detail);
      canvas.drawLine(const Offset(33, 32), const Offset(43, 19), shine);
      base();
    case Chess.bishop:
      both(Path()
        ..moveTo(38, 72)
        ..cubicTo(40, 64, 37, 60, 39, 54)
        ..lineTo(61, 54)
        ..cubicTo(63, 60, 60, 64, 62, 72)
        ..close());
      both(Path()
        ..moveTo(50, 15)
        ..cubicTo(65, 27, 69, 42, 62, 54)
        ..lineTo(38, 54)
        ..cubicTo(31, 42, 35, 27, 50, 15)
        ..close());
      rr(34, 51, 32, 7, 3.5);
      both(Path()..addOval(Rect.fromCircle(center: const Offset(50, 11), radius: 5.5)));
      canvas.drawLine(const Offset(56, 27), const Offset(46, 40), Paint()
        ..strokeWidth = 4
        ..strokeCap = StrokeCap.round
        ..color = detail);
      canvas.drawLine(const Offset(41, 30), const Offset(39, 44), shine);
      base();
    case Chess.queen:
      both(Path()
        ..moveTo(31, 70)
        ..lineTo(19, 31)
        ..lineTo(34, 49)
        ..lineTo(36, 25)
        ..lineTo(46, 47)
        ..lineTo(50, 21)
        ..lineTo(54, 47)
        ..lineTo(64, 25)
        ..lineTo(66, 49)
        ..lineTo(81, 31)
        ..lineTo(69, 70)
        ..close());
      for (final (x, y) in const [(19.0, 28.0), (36.0, 22.0), (50.0, 17.0), (64.0, 22.0), (81.0, 28.0)]) {
        both(Path()..addOval(Rect.fromCircle(center: Offset(x, y), radius: 5)));
      }
      canvas.drawLine(const Offset(34, 62), const Offset(66, 62), stroke);
      canvas.drawLine(const Offset(33, 54), const Offset(37, 66), shine);
      base();
    default: // rey
      both(Path()
        ..moveTo(46, 36)
        ..lineTo(46, 24)
        ..lineTo(38, 24)
        ..lineTo(38, 16)
        ..lineTo(46, 16)
        ..lineTo(46, 6)
        ..lineTo(54, 6)
        ..lineTo(54, 16)
        ..lineTo(62, 16)
        ..lineTo(62, 24)
        ..lineTo(54, 24)
        ..lineTo(54, 36)
        ..close());
      both(Path()
        ..moveTo(31, 70)
        ..cubicTo(20, 54, 26, 38, 42, 40)
        ..cubicTo(46, 40, 48, 42, 50, 46)
        ..cubicTo(52, 42, 54, 40, 58, 40)
        ..cubicTo(74, 38, 80, 54, 69, 70)
        ..close());
      rr(42, 33, 16, 7, 3);
      canvas.drawLine(const Offset(50, 47), const Offset(50, 66), stroke);
      canvas.drawLine(const Offset(30, 54), const Offset(35, 64), shine);
      base();
  }
  if (alpha < 1) canvas.restore();
  canvas.restore();
}

class _PiecePainter extends CustomPainter {
  final int type;
  final Color color;
  _PiecePainter(this.type, this.color);
  @override
  void paint(Canvas canvas, Size size) => _drawPiece(canvas, Offset.zero & size, type, color);
  @override
  bool shouldRepaint(_PiecePainter old) => old.type != type || old.color != color;
}

/// Dibujito del tablero para elegir el modo.
class _MiniBoardPainter extends CustomPainter {
  final int mode;
  _MiniBoardPainter(this.mode);
  @override
  void paint(Canvas canvas, Size size) {
    final g = Chess(mode);
    final cell = size.width / g.size;
    for (var i = 0; i < g.size * g.size; i++) {
      final r = i ~/ g.size, c = i % g.size;
      if (!g.valid(r, c)) continue;
      canvas.drawRect(Rect.fromLTWH(c * cell, r * cell, cell, cell), Paint()..color = (r + c).isEven ? const Color(0xFFDCDCDA) : const Color(0xFFADADAB));
      final p = g.board[i];
      if (p > 0) {
        final color = mode == 4 ? _colors4[Chess.ownerOf(p)] : _colors2[Chess.ownerOf(p)];
        canvas.drawCircle(Offset((c + .5) * cell, (r + .5) * cell), cell * .35, Paint()..color = color);
      }
    }
  }

  @override
  bool shouldRepaint(_MiniBoardPainter old) => old.mode != mode;
}
