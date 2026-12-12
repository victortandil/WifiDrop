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

const _bg = [Color(0xFF1C1208), Color(0xFF5B3A1A), Color(0xFF1E293B)];
const _cpu = 'cpu';
const _seatNames4 = ['Sur', 'Oeste', 'Norte', 'Este'];
const _colors4 = [Color(0xFFEF4444), Color(0xFF3B82F6), Color(0xFFFACC15), Color(0xFF22C55E)];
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

class _ChessPageState extends State<ChessPage> {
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
  bool _thinking = false;
  int _confetti = 0;
  bool _endShown = false;
  int _level = 1; // compu: 0 fácil · 1 normal · 2 difícil
  int _clockMin = 0; // 0 = sin reloj
  List<double> _left = []; // segundos que le quedan a cada asiento
  DateTime _turnStart = DateTime.now();
  Map<String, dynamic>? _saved; // partida guardada para seguir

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
      _mode = int.parse(ChessPage.demo);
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
    _timer = Timer.periodic(const Duration(milliseconds: 250), (_) => _loop());
    if (_host) _loadSave();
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
  String get _saveKey => widget.solo ? 'chess_solo' : 'chess_${widget.mid}';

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
  double get _elapsed => DateTime.now().difference(_turnStart).inMilliseconds / 1000;

  /// Segundos que le quedan al asiento [s] (el que juega va descontando).
  double _remaining(int s) {
    if (_clockMin == 0 || s >= _left.length) return 0;
    final g = _g;
    return max(0, _left[s] - (g != null && !g.over && g.turn == s ? _elapsed : 0));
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
    if (_targets.isNotEmpty || (_clockMin > 0 && g != null && !g.over)) setState(() {});
    // se terminó el tiempo de quien juega (lo decide el anfitrión)
    if (g != null && _host && _clockMin > 0 && !g.over && _remaining(g.turn) <= 0) {
      final outBefore = g.out.length;
      final s = g.turn;
      _left[s] = 0;
      if (g.timeout(s)) {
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
    if (!g.play(seat, from, to, promo: promo)) return;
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
      if (_host) {
        _doMove(_mySeat, from, sq, promo);
      } else {
        // se juega ya en pantalla y se le avisa al anfitrión (que manda la verdad)
        final capture = g.board[sq] > 0;
        final outBefore = g.out.length;
        if (g.play(_mySeat, from, sq, promo: promo)) {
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
      _g = Chess.replay(mode, moves);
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
          const SizedBox(width: 44, height: 44, child: CircularProgressIndicator(color: Color(0xFFF5DEB3), strokeWidth: 4)),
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
        card(4, 'Cruz de 4', 'Cuatro tableros y uno vacío en el medio'),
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
            ? 'Juegan de a uno por turno. Los peones coronan al llegar a la base de cualquier tablero. Quien recibe mate o pierde el rey queda afuera: gana el último en pie.'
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
      _choices([(0, 'Sin reloj'), (3, '⏱ 3 min'), (5, '⏱ 5 min'), (10, '⏱ 10 min')], _clockMin, (v) => _clockMin = v),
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
    final status = g.over
        ? (g.winner == null || g.winner! < 0 ? '🤝 Tablas · ${g.endReason}' : (_seats[g.winner!] == _me ? '🏆 ¡Ganaste!' : '🏆 Ganó ${_name(_seats[g.winner!])}'))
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
                      painter: _BoardPainter(g, _quarter, _sel, _targets, _col, _tick),
                    ),
                  );
                }),
              ),
            ),
          ),
        ),
      ),
      if (g.players == 4)
        const Padding(
          padding: EdgeInsets.only(bottom: 4),
          child: Text('Pellizcá para acercar el tablero', style: TextStyle(color: Colors.white54, fontSize: 12)),
        ),
      if (g.over)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
          child: Row(children: [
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
    final label = '${g.players == 4 ? '${_seatNames4[s]} · ' : ''}${_name(_seats.length > s ? _seats[s] : _cpu)}';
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
  _BoardPainter(this.g, this.quarter, this.sel, this.targets, this.col, this.tick);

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

    const light = Color(0xFFF0D9B5), dark = Color(0xFFB58863);
    const lightC = Color(0xFFE8E2D0), darkC = Color(0xFF9C8E78); // tablero del medio
    // marco
    if (n == 8) {
      canvas.drawRRect(RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(8)), Paint()..color = const Color(0xFF3E2A14));
    }
    final checked = <int>{};
    for (var s = 0; s < g.players; s++) {
      if (g.alive[s] && g.inCheck(s)) checked.add(g.kingOf(s));
    }
    for (var i = 0; i < n * n; i++) {
      final r = i ~/ n, c = i % n;
      if (!g.valid(r, c)) continue;
      final center = n == 24 && r >= 8 && r < 16 && c >= 8 && c < 16;
      final isLight = (r + c).isEven;
      var color = center ? (isLight ? lightC : darkC) : (isLight ? light : dark);
      if (i == g.lastFrom || i == g.lastTo) color = Color.lerp(color, const Color(0xFFF6F669), .55)!;
      if (i == sel) color = Color.lerp(color, const Color(0xFF7FC97F), .7)!;
      final rect = rectOf(i);
      canvas.drawRect(rect, Paint()..color = color);
      if (checked.contains(i)) {
        canvas.drawRect(rect, Paint()..shader = RadialGradient(colors: [const Color(0xEEFF2222), const Color(0x00FF2222)]).createShader(rect));
      }
    }
    // bordes de los tableros de cada jugador en la cruz
    if (n == 24) {
      final arms = [(16, 8, 0), (8, 0, 1), (0, 8, 2), (8, 16, 3)];
      for (final (r0, c0, seat) in arms) {
        final a = rectOf(r0 * n + c0), b = rectOf((r0 + 7) * n + c0 + 7);
        final rr = a.expandToInclude(b);
        canvas.drawRect(rr.deflate(1), Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = max(2, cell * .12)
          ..color = col(seat).withValues(alpha: g.alive[seat] ? .9 : .25));
      }
    }
    // piezas
    for (var i = 0; i < n * n; i++) {
      final p = g.board[i];
      if (p <= 0) continue;
      final rect = rectOf(i).deflate(cell * .06);
      _drawPiece(canvas, rect, Chess.typeOf(p), col(Chess.ownerOf(p)));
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

  @override
  bool shouldRepaint(_BoardPainter old) => true;
}

/// Dibuja una pieza dentro de [rect] con su color (borde contrastado).
void _drawPiece(Canvas canvas, Rect rect, int type, Color color) {
  canvas.save();
  canvas.translate(rect.left, rect.top);
  canvas.scale(rect.width / 100, rect.height / 100);
  final fill = Paint()..color = color;
  final dark = color.computeLuminance() < .3;
  final stroke = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 5
    ..strokeJoin = StrokeJoin.round
    ..color = dark ? const Color(0xFFF5F5F5) : const Color(0xFF1A1A1A);
  final shadow = Paint()..color = Colors.black.withValues(alpha: .25);
  canvas.drawOval(const Rect.fromLTWH(18, 86, 64, 10), shadow);
  final base = RRect.fromRectAndRadius(const Rect.fromLTWH(20, 76, 60, 14), const Radius.circular(5));
  void both(Path p) {
    canvas.drawPath(p, fill);
    canvas.drawPath(p, stroke);
  }

  switch (type) {
    case Chess.pawn:
      both(Path()
        ..moveTo(34, 78)
        ..quadraticBezierTo(38, 56, 44, 50)
        ..lineTo(56, 50)
        ..quadraticBezierTo(62, 56, 66, 78)
        ..close());
      both(Path()..addOval(Rect.fromCircle(center: const Offset(50, 38), radius: 14)));
    case Chess.rook:
      both(Path()
        ..moveTo(28, 78)
        ..lineTo(32, 36)
        ..lineTo(68, 36)
        ..lineTo(72, 78)
        ..close());
      both(Path()
        ..moveTo(26, 38)
        ..lineTo(26, 18)
        ..lineTo(36, 18)
        ..lineTo(36, 26)
        ..lineTo(45, 26)
        ..lineTo(45, 18)
        ..lineTo(55, 18)
        ..lineTo(55, 26)
        ..lineTo(64, 26)
        ..lineTo(64, 18)
        ..lineTo(74, 18)
        ..lineTo(74, 38)
        ..close());
    case Chess.knight:
      both(Path()
        ..moveTo(30, 78)
        ..quadraticBezierTo(30, 52, 46, 42)
        ..lineTo(26, 50)
        ..lineTo(22, 40)
        ..quadraticBezierTo(34, 16, 56, 14)
        ..lineTo(60, 6)
        ..lineTo(64, 16)
        ..quadraticBezierTo(78, 26, 74, 78)
        ..close());
      canvas.drawCircle(const Offset(50, 26), 3.5, stroke..style = PaintingStyle.fill);
      stroke.style = PaintingStyle.stroke;
    case Chess.bishop:
      both(Path()
        ..moveTo(34, 78)
        ..quadraticBezierTo(30, 50, 50, 20)
        ..quadraticBezierTo(70, 50, 66, 78)
        ..close());
      both(Path()..addOval(Rect.fromCircle(center: const Offset(50, 14), radius: 6)));
      canvas.drawLine(const Offset(46, 38), const Offset(56, 50), stroke);
    case Chess.queen:
      both(Path()
        ..moveTo(28, 78)
        ..lineTo(18, 30)
        ..lineTo(34, 50)
        ..lineTo(40, 22)
        ..lineTo(50, 46)
        ..lineTo(60, 22)
        ..lineTo(66, 50)
        ..lineTo(82, 30)
        ..lineTo(72, 78)
        ..close());
      for (final x in [18.0, 40.0, 60.0, 82.0]) {
        both(Path()..addOval(Rect.fromCircle(center: Offset(x, x == 18 || x == 82 ? 26 : 18), radius: 5)));
      }
    default: // rey
      both(Path()
        ..moveTo(28, 78)
        ..quadraticBezierTo(18, 44, 36, 40)
        ..quadraticBezierTo(50, 36, 64, 40)
        ..quadraticBezierTo(82, 44, 72, 78)
        ..close());
      both(Path()
        ..moveTo(46, 40)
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
        ..lineTo(54, 40)
        ..close());
  }
  canvas.drawRRect(base, fill);
  canvas.drawRRect(base, stroke);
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
      canvas.drawRect(Rect.fromLTWH(c * cell, r * cell, cell, cell), Paint()..color = (r + c).isEven ? const Color(0xFFF0D9B5) : const Color(0xFFB58863));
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
