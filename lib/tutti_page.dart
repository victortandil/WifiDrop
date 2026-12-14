import 'dart:async';
import 'dart:math';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'game_fx.dart';
import 'game_page.dart';
import 'games.dart';
import 'live_room.dart';
import 'main.dart';
import 'tutti.dart';

const _gold = Color(0xFFFDE047), _rose = Color(0xFFF472B6), _mint = Color(0xFF4ADE80);
const _cpuNames = ['Compu', 'Robotina'];

/// Tutti Frutti de 2 a 8 jugadores: letra al azar que no se repite y categorías que
/// cambian. Solo contra la Compu (y Robotina) o en una sala en vivo: el primero que
/// completa canta ¡BASTA! y a los demás les quedan 3 segundos.
class TuttiPage extends StatefulWidget {
  final String peerId, mid;
  final bool solo;
  const TuttiPage({super.key, required this.peerId, required this.mid, this.solo = false});

  /// Pruebas: '' normal, 'play' escribiendo, 'results' viendo puntos.
  static String demo = '';

  /// Letras ya jugadas solo en esta sesión (para no repetir entre partidas).
  static final soloUsed = <String>{};

  @override
  State<TuttiPage> createState() => _TuttiPageState();
}

class _TuttiPageState extends State<TuttiPage> with WidgetsBindingObserver {
  final _audio = GameAudio.instance;
  final _rnd = Random();
  Timer? _timer;
  StreamSubscription? _sub;
  LiveRoom? _room;
  int _ticks = 0;

  late List<String> _players; // incluye "yo" y, solo, las compus
  final List<String> _letters = [];
  final List<List<String>> _cats = [];
  final Map<String, Map<int, List<String>>> _ans = {}; // jugador → ronda → respuestas
  final Map<int, String> _bastaBy = {}; // ronda → quién cantó basta
  final Map<String, Map<int, Map<String, Set<int>>>> _votes = {}; // quién anula → ronda → a quién → categorías
  final Map<String, Set<int>> _next = {}; // quién pidió la ronda siguiente
  final Map<String, int> _progress = {};
  Set<String> _usedBefore = {};
  bool _showFinal = false, _recorded = false;
  int _confetti = 0, _spunRound = -1, _resultsRound = -1;
  DateTime _roundStart = DateTime.now();
  DateTime? _stopAt;
  List<TextEditingController> _ctrl = [];
  String _rollLetter = 'A';
  final Map<String, List<String>> _cpuAns = {};
  final Map<String, double> _cpuBastaAt = {};

  static const _spin = 2.6;

  String get _me => appState.me.id;
  Game? get _game {
    final m = appState.chats[widget.peerId]?.where((x) => x.id == widget.mid).firstOrNull;
    return m?.game == null ? null : Game.fromJson(m!.game!);
  }

  bool get _host => widget.solo || TuttiPage.demo.isNotEmpty || (_room?.isHost ?? true);
  int get _r => _letters.length - 1;
  List<String> get _others => _players.where((p) => p != _me).toList();
  bool _isCpu(String p) => p.startsWith('cpu');
  String _name(String p) {
    if (p == _me) return 'Vos';
    if (_isCpu(p)) return _cpuNames[int.tryParse(p.substring(3)) ?? 0];
    if (TuttiPage.demo.isNotEmpty) return p == 'pc1' ? 'Victor' : 'Ana';
    return _room?.name(p) ?? 'Jugador';
  }

  Map<int, List<String>> _of(String p) => _ans.putIfAbsent(p, () => {});

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _audio.load().then((_) {
      if (mounted) setState(() {});
    });
    _audio.startMusic();
    if (TuttiPage.demo.isNotEmpty) {
      _players = [_me, 'pc1', 'pc2'];
      _demo();
      return;
    }
    if (widget.solo) {
      _players = [_me, 'cpu0', 'cpu1'];
      _usedBefore = {...TuttiPage.soloUsed};
    } else {
      final g = _game;
      if (g != null) {
        _room = LiveRoom.of(g, widget.mid, _me)..start();
        _sub = _room!.stream.listen(_onLive);
        _players = List.of(_room!.players);
        _usedBefore = {for (final l in (g.x['used'] as List? ?? const [])) '$l'};
        if (g.over) _showFinal = true;
      } else {
        _players = [_me];
      }
    }
    _timer = Timer.periodic(const Duration(milliseconds: 100), (_) => _tick());
  }

  void _demo() {
    _letters.add('M');
    _cats.add(['nombre', 'animal', 'fruta', 'pais', 'comida', 'color']);
    _roundStart = DateTime.now().subtract(const Duration(seconds: 40));
    _spunRound = 0;
    _ctrl = [for (final w in ['Martina', 'Mono', 'Manzana', 'México', '', '']) TextEditingController(text: w)];
    _progress['pc1'] = 4;
    _progress['pc2'] = 2;
    if (TuttiPage.demo == 'results') {
      _of(_me)[0] = ['Martina', 'Mono', 'Manzana', 'México', 'Milanesa', 'Marrón'];
      _of('pc1')[0] = ['Marcos', 'Mono', 'Mandarina', '', 'Matambre', 'Rojo'];
      _of('pc2')[0] = ['Mara', 'Mulita', 'Manzana', 'Marruecos', '', 'Magenta'];
      _votes[_me] = {0: {'pc1': {5}}};
      _votes['pc2'] = {0: {'pc1': {5}}};
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _sub?.cancel();
    _room?.dispose();
    for (final c in _ctrl) {
      c.dispose();
    }
    WidgetsBinding.instance.removeObserver(this);
    _audio.stopMusic();
    if (widget.solo) TuttiPage.soloUsed.addAll(_letters);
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

  // ---------------- rondas ----------------
  void _newRound() {
    if (!_host || _letters.length >= Tutti.rounds) return;
    _letters.add(Tutti.pickLetter({..._usedBefore, ..._letters}, _rnd));
    _cats.add(Tutti.pickCats(_rnd, avoid: _cats.isEmpty ? const [] : _cats.last));
    _beginRound();
    _send();
  }

  void _beginRound() {
    _roundStart = DateTime.now();
    _stopAt = null;
    for (final c in _ctrl) {
      c.dispose();
    }
    _ctrl = [for (var i = 0; i < Tutti.perRound; i++) TextEditingController()];
    for (final p in _players.where(_isCpu)) {
      final skill = p == 'cpu0' ? .8 : .65;
      _cpuAns[p] = [for (final c in _cats[_r]) Tutti.cpuAnswer(c, _letters[_r], _rnd, skill: skill)];
      _cpuBastaAt.remove(p);
      if (_cpuAns[p]!.every((a) => a.isNotEmpty)) _cpuBastaAt[p] = 45 + _rnd.nextDouble() * 50;
    }
  }

  double get _elapsed => DateTime.now().difference(_roundStart).inMilliseconds / 1000;

  /// Jugadores que cuentan para cerrar la ronda (los que no dan señales hace rato, no).
  List<String> get _active => [
        for (final p in _players)
          if (p == _me || _isCpu(p) || TuttiPage.demo.isNotEmpty || (_room?.silence(p) ?? 0) < 20) p
      ];

  bool _allIn(int r) => _active.every((p) => _of(p).containsKey(r));

  String get _phase {
    if (_showFinal) return 'final';
    if (_letters.isEmpty) return 'wait';
    if (TuttiPage.demo == 'play') return 'play';
    if (_elapsed < _spin && !_of(_me).containsKey(_r)) return 'spin';
    if (!_of(_me).containsKey(_r)) return _stopAt != null ? 'stop' : 'play';
    if (!_allIn(_r)) return 'sent';
    return 'results';
  }

  int get _secondsLeft => max(0, (Tutti.seconds - (_elapsed - _spin)).ceil());

  void _tick() {
    if (!mounted) return;
    _ticks++;
    final ph = _phase;
    if (ph == 'wait' && _host && (widget.solo || (_room != null && _room!.others.every((o) => _room!.silence(o) < 3)))) _newRound();
    if (ph == 'spin') {
      _rollLetter = Tutti.letters[_rnd.nextInt(Tutti.letters.length)];
      if (_ticks.isEven) _audio.play('tap', volume: .18);
    }
    if (ph == 'play' && _spunRound != _r) {
      _spunRound = _r;
      _audio.play('start');
      HapticFeedback.mediumImpact();
    }
    if (ph == 'play') {
      if (_secondsLeft <= 0) _submit();
      for (final e in _cpuBastaAt.entries.toList()) {
        if (_elapsed - _spin >= e.value && !_bastaBy.containsKey(_r)) {
          _cpuBastaAt.remove(e.key);
          _of(e.key)[_r] = _cpuAns[e.key]!;
          _basted(e.key);
        }
      }
    }
    if (ph == 'stop' && _stopAt != null && DateTime.now().isAfter(_stopAt!)) _submit();
    // si se pasó mucho el tiempo, los que no mandaron quedan con todo vacío
    if (ph == 'sent' && _elapsed - _spin > Tutti.seconds + 25) {
      for (final p in _active) {
        _of(p).putIfAbsent(_r, () => List.filled(Tutti.perRound, ''));
      }
    }
    if (ph == 'results' && _resultsRound != _r) {
      _resultsRound = _r;
      _audio.play('good');
    }
    if (ph == 'results' && _host && _r < Tutti.rounds - 1 && _next.values.any((s) => s.contains(_r))) _newRound();
    if (_room != null && _ticks % 8 == 0) _send();
    // el anfitrión se fue: se muestra cómo quedó
    if (_room != null && !_host && _letters.isNotEmpty && !_showFinal && _room!.silence(_room!.host) > 30) _toFinal();
    setState(() {});
  }

  /// Alguien cantó basta: a los demás les quedan 3 segundos.
  void _basted(String who) {
    if (_bastaBy.containsKey(_r)) return;
    _bastaBy[_r] = who;
    if (who != _me && !_of(_me).containsKey(_r) && _stopAt == null) {
      _stopAt = DateTime.now().add(const Duration(seconds: 3));
      _audio.play('boom', volume: .7);
      HapticFeedback.heavyImpact();
    }
  }

  void _submit() {
    if (_letters.isEmpty || _of(_me).containsKey(_r)) return;
    _of(_me)[_r] = [for (final c in _ctrl) c.text.trim()];
    for (final p in _players.where(_isCpu)) {
      _of(p).putIfAbsent(_r, () => _cpuAns[p] ?? const []);
    }
    FocusManager.instance.primaryFocus?.unfocus();
    _send();
  }

  void _basta() {
    if (_phase != 'play' || !_ctrl.every((c) => c.text.trim().isNotEmpty)) return;
    _basted(_me);
    _audio.play('boom', volume: .8);
    HapticFeedback.heavyImpact();
    _submit();
  }

  void _askNext() {
    _next.putIfAbsent(_me, () => {}).add(_r);
    _send();
    if (_host) _newRound();
  }

  void _toFinal() {
    setState(() => _showFinal = true);
    final rank = _ranking();
    final tie = rank.length > 1 && rank[0].$2 == rank[1].$2;
    final won = !tie && rank.first.$1 == _me;
    _audio.play(won ? 'win' : (tie ? 'draw' : 'lose'));
    if (won) _confetti++;
    if (_room != null && !_recorded) {
      _recorded = true;
      _room!.record(tie ? 'empate' : rank.first.$1, {for (final (p, s) in rank) p: s});
      for (final m in _room!.messages()) {
        final g = Game.fromJson(m.game!);
        g.x['used'] = [..._usedBefore, ..._letters];
        appState.updateGame(m, g.toJson());
      }
    }
  }

  Future<void> _again() async {
    if (widget.solo) {
      _usedBefore.addAll(_letters);
      TuttiPage.soloUsed.addAll(_letters);
      if (_usedBefore.length > Tutti.letters.length - Tutti.rounds) _usedBefore.clear();
      setState(() {
        _letters.clear();
        _cats.clear();
        _ans.clear();
        _bastaBy.clear();
        _votes.clear();
        _next.clear();
        _showFinal = false;
        _spunRound = -1;
        _resultsRound = -1;
      });
      return;
    }
    if (_room == null) return;
    final res = await createRoom('tut', _room!.others, rematchOf: widget.mid);
    if (res == null) return;
    var used = {..._usedBefore, ..._letters};
    if (used.length > Tutti.letters.length - Tutti.rounds) used = {};
    // la sala nueva arranca sin estas letras
    for (final o in _room!.others) {
      for (final m in [...?appState.chats[o]?.where((x) => x.id == res.$1)]) {
        if (m.game == null) continue;
        final g = Game.fromJson(m.game!);
        g.x['used'] = used.toList();
        appState.updateGame(m, g.toJson());
      }
    }
    if (mounted) openGame(context, res.$2, res.$1, replace: true);
  }

  // ---------------- red (cada uno manda su estado completo; si se pierde uno, no pasa nada) ----------------
  Future<void> _send() async {
    final room = _room;
    if (room == null) return;
    await room.send({
      'ev': 'tutti',
      if (_host) 'L': _letters,
      if (_host) 'C': _cats,
      'A': {for (final e in _of(_me).entries) '${e.key}': e.value},
      'B': [for (final e in _bastaBy.entries) if (e.value == _me) e.key],
      'V': {
        for (final e in (_votes[_me] ?? const <int, Map<String, Set<int>>>{}).entries)
          '${e.key}': {for (final t in e.value.entries) t.key: t.value.toList()}
      },
      'N': (_next[_me] ?? const <int>{}).toList(),
      'P': _ctrl.where((c) => c.text.trim().isNotEmpty).length,
    });
  }

  void _onLive((String, Map<String, dynamic>) e) {
    final (src, d) = e;
    if (!mounted || d['ev'] != 'tutti') return;
    if (!_host && src == _room!.host && d['L'] is List && (d['L'] as List).length > _letters.length) {
      _letters
        ..clear()
        ..addAll([for (final x in d['L'] as List) '$x']);
      _cats
        ..clear()
        ..addAll([for (final x in d['C'] as List) [for (final y in x as List) '$y']]);
      _beginRound();
    }
    final a = d['A'];
    if (a is Map) {
      for (final en in a.entries) {
        _of(src)[int.parse('${en.key}')] = [for (final x in en.value as List) '$x'];
      }
    }
    for (final x in (d['B'] as List? ?? const [])) {
      final r = (x as num).toInt();
      if (r == _r) _basted(src);
    }
    final v = d['V'];
    if (v is Map) {
      final mine = _votes.putIfAbsent(src, () => {});
      for (final en in v.entries) {
        mine[int.parse('${en.key}')] = {
          for (final t in (en.value as Map).entries) '${t.key}': {for (final i in t.value as List) (i as num).toInt()}
        };
      }
    }
    _next.putIfAbsent(src, () => {}).addAll([for (final x in (d['N'] as List? ?? const [])) (x as num).toInt()]);
    _progress[src] = (d['P'] as num?)?.toInt() ?? 0;
    setState(() {});
  }

  // ---------------- puntos ----------------
  /// Una respuesta queda anulada si la anuló al menos la mitad de los demás jugadores.
  Map<String, Set<int>> _annulled(int r) {
    final out = <String, Set<int>>{};
    final voters = _active.length - 1;
    for (final target in _players) {
      for (var i = 0; i < Tutti.perRound; i++) {
        final n = _votes.entries.where((v) => v.key != target && (v.value[r]?[target]?.contains(i) ?? false)).length;
        if (n > 0 && n * 2 >= max(1, voters)) out.putIfAbsent(target, () => {}).add(i);
      }
    }
    return out;
  }

  Map<String, List<int>> _roundPts(int r) =>
      Tutti.scoreAll({for (final p in _players) p: _of(p)[r] ?? const []}, _letters[r], annulled: _annulled(r));

  int _total(String p) {
    var s = 0;
    for (var r = 0; r < _letters.length; r++) {
      if (!_allIn(r)) continue;
      s += _roundPts(r)[p]!.fold(0, (a, b) => a + b);
    }
    return s;
  }

  List<(String, int)> _ranking() {
    if (_letters.isEmpty) {
      // partida vieja abierta desde el chat: los puntos quedaron guardados
      final pts = (_game?.x['pts'] as Map?) ?? const {};
      return [for (final e in pts.entries) ('${e.key}', (e.value as num).toInt())]..sort((a, b) => b.$2.compareTo(a.$2));
    }
    return [for (final p in _players) (p, _total(p))]..sort((a, b) => b.$2.compareTo(a.$2));
  }

  // ---------------- pantalla ----------------
  @override
  Widget build(BuildContext context) {
    final ph = _phase;
    return Scaffold(
      extendBodyBehindAppBar: true,
      backgroundColor: const Color(0xFF2A0A1E),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        foregroundColor: Colors.white,
        elevation: 0,
        title: FittedBox(
          fit: BoxFit.scaleDown,
          child: ShaderMask(
            shaderCallback: (r) => const LinearGradient(colors: [_gold, _rose, _mint]).createShader(r),
            child: const Text('TUTTI FRUTTI', style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: 1.5, color: Colors.white)),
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
        colors: const [Color(0xFF3B0A2A), Color(0xFF9D174D), Color(0xFFB45309)],
        child: Stack(children: [
          SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: Column(children: [
                  if (ph != 'wait' && ph != 'final') _header(ph),
                  Expanded(
                    child: switch (ph) {
                      'wait' => _waiting(),
                      'spin' => Center(child: _letterDisc(_rollLetter, 150, spinning: true)),
                      'results' => _results(),
                      'final' => _final(),
                      _ => _form(ph),
                    },
                  ),
                  _bottom(ph),
                ]),
              ),
            ),
          ),
          if (ph == 'stop' && _stopAt != null)
            IgnorePointer(
              child: Container(
                color: Colors.black.withValues(alpha: .35),
                alignment: Alignment.center,
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  _neon('¡BASTA!', 54, const Color(0xFFEF4444)),
                  Text('cantó ${_name(_bastaBy[_r] ?? '')}', style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w700)),
                  PopIn(
                    k: _stopAt!.difference(DateTime.now()).inSeconds,
                    child: _neon('${max(1, _stopAt!.difference(DateTime.now()).inMilliseconds ~/ 1000 + 1)}', 90, _gold),
                  ),
                ]),
              ),
            ),
          Positioned.fill(child: Confetti(shot: _confetti)),
        ]),
      ),
    );
  }

  Widget _header(String ph) {
    final left = _secondsLeft;
    final frac = ph == 'play' || ph == 'stop' ? (left / Tutti.seconds).clamp(0.0, 1.0) : 1.0;
    final urgent = ph == 'play' && left <= 10;
    final rank = [for (final p in _players) (p, _total(p))]..sort((a, b) => b.$2.compareTo(a.$2));
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      child: _glass(
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('RONDA ${_r + 1}/${Tutti.rounds}', style: const TextStyle(color: _gold, fontWeight: FontWeight.w900, letterSpacing: 2, fontSize: 12)),
              const SizedBox(height: 2),
              for (final (p, s) in rank.take(4))
                Text('${_name(p)} $s',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: Colors.white.withValues(alpha: p == _me ? 1 : .75), fontWeight: p == _me ? FontWeight.w900 : FontWeight.w700, fontSize: 13)),
            ]),
          ),
          if (ph != 'spin') _letterDisc(_letters[_r], 70),
          Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              child: Beat(
                on: urgent,
                scale: 1.12,
                period: const Duration(milliseconds: 500),
                child: SizedBox(
                  width: 62,
                  height: 62,
                  child: CustomPaint(
                    painter: _Ring(frac, urgent ? const Color(0xFFEF4444) : _mint),
                    child: Center(
                      child: ph == 'play' || ph == 'stop'
                          ? Text('$left', style: TextStyle(color: urgent ? const Color(0xFFFCA5A5) : Colors.white, fontWeight: FontWeight.w900, fontSize: 18))
                          : const Icon(Icons.check_rounded, color: Colors.white),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _waiting() {
    final others = _room?.others ?? const <String>[];
    return Center(
      child: _glass(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const SizedBox(width: 44, height: 44, child: CircularProgressIndicator(color: _gold, strokeWidth: 4)),
            const SizedBox(height: 14),
            Text(_host ? 'Esperando jugadores' : 'Esperando que arranque ${_name(_room?.host ?? '')}',
                style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            for (final o in others)
              Text('${(_room!.silence(o) < 3) ? '✅' : '⏳'} ${_name(o)}', style: const TextStyle(color: Colors.white, fontSize: 16)),
            const SizedBox(height: 6),
            Text('Cada uno tiene que abrir la partida en el chat.', style: TextStyle(color: Colors.white.withValues(alpha: .7))),
            if (_host && others.any((o) => _room!.silence(o) < 3)) ...[
              const SizedBox(height: 12),
              FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: _gold, foregroundColor: const Color(0xFF3B0A2A)),
                onPressed: _newRound,
                icon: const Icon(Icons.play_arrow_rounded),
                label: const Text('Empezar con los que están'),
              ),
            ],
          ]),
        ),
      ),
    );
  }

  Widget _form(String ph) {
    final letter = _letters[_r];
    final locked = ph != 'play';
    final waitingFor = _active.where((p) => !_of(p).containsKey(_r)).map(_name).join(', ');
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 4, children: [
            if (ph == 'sent')
              Text('⏳ Esperando a $waitingFor…', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700))
            else
              for (final p in _others)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(color: Colors.black.withValues(alpha: .2), borderRadius: BorderRadius.circular(12)),
                  child: Text(
                    '✍️ ${_name(p)} ${_isCpu(p) ? '…' : '${_progress[p] ?? 0}/${Tutti.perRound}'}',
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 12.5),
                  ),
                ),
          ]),
        ),
        for (var i = 0; i < _cats[_r].length; i++)
          TweenAnimationBuilder<double>(
            key: ValueKey('c$_r$i'),
            tween: Tween(begin: 0, end: 1),
            duration: Duration(milliseconds: 350 + i * 90),
            curve: Curves.easeOutBack,
            builder: (context, v, child) => Opacity(opacity: v.clamp(0, 1), child: Transform.translate(offset: Offset(40 * (1 - v), 0), child: child)),
            child: Padding(padding: const EdgeInsets.only(bottom: 10), child: _catField(i, letter, locked)),
          ),
      ],
    );
  }

  Widget _results() {
    final pts = _roundPts(_r);
    final annulled = _annulled(_r);
    final sums = {for (final p in _players) p: pts[p]!.fold(0, (a, b) => a + b)};
    final best = sums.values.fold(0, max);
    final winners = sums.entries.where((e) => e.value == best).map((e) => e.key).toList();
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      children: [
        Center(
          child: PopIn(
            k: 'res$_r',
            child: _neon(winners.length > 1 ? 'Ronda empatada' : (winners.first == _me ? '¡Ganaste la ronda!' : 'Ronda para ${_name(winners.first)}'), 24, _gold),
          ),
        ),
        if (!widget.solo)
          Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 6),
            child: Text('Tocá una respuesta de otro para anularla si no vale (cuenta si la anula la mitad)',
                textAlign: TextAlign.center, style: TextStyle(color: Colors.white.withValues(alpha: .7), fontSize: 12.5)),
          ),
        const SizedBox(height: 6),
        for (var i = 0; i < _cats[_r].length; i++)
          TweenAnimationBuilder<double>(
            key: ValueKey('r$_r$i'),
            tween: Tween(begin: 0, end: 1),
            duration: Duration(milliseconds: 300 + i * 160),
            curve: Curves.easeOutBack,
            builder: (context, v, child) => Opacity(opacity: v.clamp(0, 1), child: Transform.scale(scale: .85 + .15 * v, child: child)),
            child: Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _glass(
                pad: 8,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${Tutti.cat(_cats[_r][i]).emoji}  ${Tutti.cat(_cats[_r][i]).name}', style: const TextStyle(color: _gold, fontWeight: FontWeight.w900, fontSize: 12)),
                  const SizedBox(height: 6),
                  LayoutBuilder(builder: (context, box) {
                    final cols = _players.length <= 2 ? 2 : (box.maxWidth > 520 ? 3 : 2);
                    final w = (box.maxWidth - (cols - 1) * 8) / cols;
                    return Wrap(spacing: 8, runSpacing: 8, children: [
                      for (final p in _players)
                        SizedBox(
                          width: w,
                          child: GestureDetector(
                            onTap: widget.solo || p == _me || (_of(p)[_r] ?? const [''])[i].isEmpty ? null : () => _vote(p, i),
                            child: _answer(_name(p), (_of(p)[_r] ?? List.filled(Tutti.perRound, ''))[i], pts[p]![i],
                                annulled: annulled[p]?.contains(i) ?? false, myVote: _votes[_me]?[_r]?[p]?.contains(i) ?? false),
                          ),
                        ),
                    ]);
                  }),
                ]),
              ),
            ),
          ),
        Center(
          child: Text('Esta ronda: ${[for (final p in _players) '${_name(p)} ${sums[p]}'].join(' · ')}',
              textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15)),
        ),
      ],
    );
  }

  void _vote(String target, int i) {
    final s = _votes.putIfAbsent(_me, () => {}).putIfAbsent(_r, () => {}).putIfAbsent(target, () => {});
    s.contains(i) ? s.remove(i) : s.add(i);
    _audio.play('tap', volume: .4);
    _send();
    setState(() {});
  }

  Widget _answer(String who, String text, int pts, {bool annulled = false, bool myVote = false}) {
    final color = switch (pts) { 20 => _mint, 10 => const Color(0xFF22D3EE), 5 => _gold, _ => Colors.white38 };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: .22),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: myVote ? const Color(0xFFEF4444) : color.withValues(alpha: .7), width: myVote ? 2 : 1),
      ),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(who, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: Colors.white.withValues(alpha: .6), fontSize: 11)),
            Text(text.isEmpty ? '—' : text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                  fontSize: 15,
                  decoration: annulled ? TextDecoration.lineThrough : null,
                  decorationColor: const Color(0xFFEF4444),
                  decorationThickness: 3,
                )),
          ]),
        ),
        PopIn(
          k: '$pts$annulled',
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(10)),
            child: Text(annulled ? '✗' : '$pts', style: const TextStyle(color: Color(0xFF1F1300), fontWeight: FontWeight.w900)),
          ),
        ),
      ]),
    );
  }

  Widget _final() {
    final rank = _ranking();
    final tie = rank.length > 1 && rank[0].$2 == rank[1].$2;
    final won = !tie && rank.isNotEmpty && rank.first.$1 == _me;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: _glass(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(won ? '🏆' : (tie ? '🤝' : '🍋'), style: const TextStyle(fontSize: 64)),
              _neon(won ? '¡GANASTE!' : (tie ? 'EMPATE' : 'GANÓ ${_name(rank.isEmpty ? '' : rank.first.$1).toUpperCase()}'), 32, _gold),
              const SizedBox(height: 14),
              for (var i = 0; i < rank.length; i++)
                PopIn(
                  k: 'f$i',
                  duration: Duration(milliseconds: 500 + i * 200),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Text('${['🥇', '🥈', '🥉'].elementAtOrNull(i) ?? '${i + 1}º'}  ${_name(rank[i].$1)}  ${rank[i].$2}',
                        style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: rank[i].$1 == _me ? FontWeight.w900 : FontWeight.w600)),
                  ),
                ),
              const SizedBox(height: 12),
              Wrap(spacing: 6, children: [
                for (final l in _letters)
                  Container(
                    width: 30,
                    height: 30,
                    alignment: Alignment.center,
                    decoration: const BoxDecoration(shape: BoxShape.circle, color: _gold),
                    child: Text(l, style: const TextStyle(fontWeight: FontWeight.w900, color: Color(0xFF7C2D12))),
                  ),
              ]),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _bottom(String ph) {
    Widget big(String label, IconData icon, VoidCallback? onTap, List<Color> colors, {bool pulse = false}) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 14),
          child: Beat(
            on: pulse,
            scale: 1.04,
            child: Opacity(
              opacity: onTap == null ? .45 : 1,
              child: Material(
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
                      boxShadow: [BoxShadow(color: colors.first.withValues(alpha: .55), blurRadius: 20, offset: const Offset(0, 6))],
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
              ),
            ),
          ),
        );
    switch (ph) {
      case 'play':
        final ready = _ctrl.isNotEmpty && _ctrl.every((c) => c.text.trim().isNotEmpty);
        return big('¡BASTA!', Icons.front_hand_rounded, ready ? _basta : null, const [Color(0xFFEF4444), Color(0xFFDB2777)], pulse: ready);
      case 'results':
        if (_r >= Tutti.rounds - 1) return big('VER FINAL', Icons.emoji_events_rounded, _toFinal, const [Color(0xFFF59E0B), Color(0xFFDB2777)]);
        final waiting = !_host && (_next[_me]?.contains(_r) ?? false);
        return big(waiting ? 'ESPERANDO…' : 'SIGUIENTE', Icons.arrow_forward_rounded, waiting ? null : _askNext, const [Color(0xFF22C55E), Color(0xFF0EA5E9)]);
      case 'final':
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
          child: Row(children: [
            if (_host) Expanded(child: big(widget.solo ? 'OTRA' : 'REVANCHA', Icons.replay_rounded, _again, const [Color(0xFFF59E0B), Color(0xFFDB2777)])),
            Expanded(child: big('SALIR', Icons.close_rounded, () => Navigator.pop(context), [Colors.white24, Colors.white12])),
          ]),
        );
      default:
        return const SizedBox(height: 14);
    }
  }

  Widget _letterDisc(String l, double size, {bool spinning = false}) {
    final disc = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: const RadialGradient(center: Alignment(-.3, -.4), colors: [Color(0xFFFFF7B0), _gold, Color(0xFFF59E0B)]),
        boxShadow: [
          BoxShadow(color: _gold.withValues(alpha: .7), blurRadius: size * .35),
          BoxShadow(color: _rose.withValues(alpha: .5), blurRadius: size * .7, offset: Offset(0, size * .1)),
        ],
        border: Border.all(color: Colors.white, width: size * .04),
      ),
      alignment: Alignment.center,
      child: Text(l, style: TextStyle(fontSize: size * .55, fontWeight: FontWeight.w900, color: const Color(0xFF7C2D12))),
    );
    if (spinning) {
      return Column(mainAxisSize: MainAxisSize.min, children: [
        Transform.rotate(angle: sin(_ticks * .9) * .25, child: disc),
        const SizedBox(height: 18),
        _neon('Sorteando la letra…', 22, _gold),
      ]);
    }
    return PopIn(k: 'L$_r', duration: const Duration(milliseconds: 700), child: disc);
  }


  Widget _catField(int i, String letter, bool locked) {
    final cat = Tutti.cat(_cats[_r][i]);
    final text = _ctrl[i].text;
    final ok = Tutti.valid(text, letter);
    return _glass(
      pad: 8,
      glow: text.isEmpty ? Colors.white : (ok ? _mint : const Color(0xFFEF4444)),
      child: Row(children: [
        Container(
          width: 46,
          height: 46,
          decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withValues(alpha: .18)),
          alignment: Alignment.center,
          child: Text(cat.emoji, style: const TextStyle(fontSize: 24)),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text(cat.name.toUpperCase(), style: const TextStyle(color: _gold, fontWeight: FontWeight.w900, fontSize: 11, letterSpacing: 1.5)),
            TextField(
              controller: _ctrl[i],
              enabled: !locked,
              textCapitalization: TextCapitalization.words,
              textInputAction: i < _ctrl.length - 1 ? TextInputAction.next : TextInputAction.done,
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) {
                if (i == _ctrl.length - 1) _basta();
              },
              style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800),
              cursorColor: _gold,
              decoration: InputDecoration(
                isDense: true,
                border: InputBorder.none,
                hintText: '$letter…',
                hintStyle: TextStyle(color: Colors.white.withValues(alpha: .35), fontSize: 20, fontWeight: FontWeight.w800),
              ),
            ),
          ]),
        ),
        if (text.isNotEmpty)
          PopIn(
            k: ok,
            child: Icon(ok ? Icons.check_circle_rounded : Icons.error_rounded, color: ok ? _mint : const Color(0xFFF87171), size: 28),
          ),
      ]),
    );
  }

  Widget _glass({required Widget child, Color glow = Colors.white, double pad = 12}) => Container(
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), boxShadow: [BoxShadow(color: glow.withValues(alpha: .18), blurRadius: 16)]),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
            child: Container(
              padding: EdgeInsets.all(pad),
              decoration: BoxDecoration(
                gradient: LinearGradient(colors: [Colors.white.withValues(alpha: .18), Colors.white.withValues(alpha: .06)]),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: glow.withValues(alpha: .45), width: 1.2),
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

class _Ring extends CustomPainter {
  final double frac;
  final Color color;
  _Ring(this.frac, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final r = Rect.fromLTWH(4, 4, size.width - 8, size.height - 8);
    canvas.drawArc(r, 0, 2 * pi, false, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6
      ..color = Colors.white.withValues(alpha: .15));
    canvas.drawArc(r, -pi / 2, 2 * pi * frac, false, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6
      ..strokeCap = StrokeCap.round
      ..color = color
      ..maskFilter = const MaskFilter.blur(BlurStyle.solid, 3));
  }

  @override
  bool shouldRepaint(_Ring old) => old.frac != frac || old.color != color;
}
