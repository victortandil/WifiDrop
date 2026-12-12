import 'dart:async';
import 'dart:math';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'game_fx.dart';
import 'game_page.dart';
import 'games.dart';
import 'main.dart';
import 'state.dart';
import 'tutti.dart';

const _gold = Color(0xFFFDE047), _rose = Color(0xFFF472B6), _mint = Color(0xFF4ADE80);

/// Tutti Frutti: letra al azar que no se repite, categorías que cambian cada ronda.
/// Solo contra la Compu o de a dos en vivo (el primero que completa canta ¡BASTA!).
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
  int _ticks = 0;

  final List<String> _letters = [];
  final List<List<String>> _cats = [];
  final Map<int, List<String>> _mine = {}, _rival = {};
  final Set<int> _myBasta = {}, _rivalBasta = {}, _myNext = {}, _rivalNext = {};
  final Map<int, Set<int>> _myAnnul = {}, _rivalAnnul = {}; // _myAnnul[r]: respuestas del otro que anulé
  Set<String> _usedBefore = {};
  bool _rivalReady = false, _showFinal = false, _recorded = false;
  int _rivalProgress = 0, _confetti = 0, _spunRound = -1, _resultsRound = -1;
  DateTime _roundStart = DateTime.now();
  DateTime? _stopAt;
  List<TextEditingController> _ctrl = [];
  String _rollLetter = 'A';

  // la Compu
  List<String> _cpuAns = [];
  double? _cpuBastaAt;

  static const _spin = 2.6;

  String get _me => appState.me.id;
  ChatMessage? get _m => appState.chats[widget.peerId]?.where((x) => x.id == widget.mid).firstOrNull;
  Game? get _game => _m?.game == null ? null : Game.fromJson(_m!.game!);
  bool get _host => widget.solo || TuttiPage.demo.isNotEmpty || _game?.a == _me;
  int get _r => _letters.length - 1;
  String get _rivalName => widget.solo ? 'Compu' : appState.chatName(widget.peerId);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _audio.load().then((_) {
      if (mounted) setState(() {});
    });
    _audio.startMusic();
    if (TuttiPage.demo.isNotEmpty) {
      _demo();
      return;
    }
    final g = _game;
    if (widget.solo) {
      _usedBefore = {...TuttiPage.soloUsed};
    } else {
      _usedBefore = {for (final l in (g?.x['used'] as List? ?? const [])) '$l'};
      _sub = appState.tetrisLive.listen(_onLive);
    }
    if (!widget.solo && g != null && g.over) {
      _showFinal = true;
    }
    _timer = Timer.periodic(const Duration(milliseconds: 100), (_) => _tick());
  }

  void _demo() {
    _letters.add('M');
    _cats.add(['nombre', 'animal', 'fruta', 'pais', 'comida', 'color']);
    _roundStart = DateTime.now().subtract(const Duration(seconds: 40));
    _spunRound = 0;
    _ctrl = [for (final w in ['Martina', 'Mono', 'Manzana', 'México', '', '']) TextEditingController(text: w)];
    if (TuttiPage.demo == 'results') {
      _mine[0] = ['Martina', 'Mono', 'Manzana', 'México', 'Milanesa', 'Marrón'];
      _rival[0] = ['Marcos', 'Mono', 'Mandarina', '', 'Matambre', 'Rojo'];
      _myAnnul[0] = {5};
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _sub?.cancel();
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
    final letter = Tutti.pickLetter({..._usedBefore, ..._letters}, _rnd);
    _letters.add(letter);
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
    if (widget.solo) {
      _cpuAns = [for (final c in _cats[_r]) Tutti.cpuAnswer(c, _letters[_r], _rnd)];
      // si completó todo, canta basta en algún momento
      _cpuBastaAt = _cpuAns.every((a) => a.isNotEmpty) ? 45 + _rnd.nextDouble() * 45 : null;
    }
  }

  double get _elapsed => DateTime.now().difference(_roundStart).inMilliseconds / 1000;

  String get _phase {
    if (_showFinal) return 'final';
    if (_letters.isEmpty) return 'wait';
    if (TuttiPage.demo == 'play') return 'play';
    if (_elapsed < _spin && !_mine.containsKey(_r)) return 'spin';
    if (!_mine.containsKey(_r)) return _stopAt != null ? 'stop' : 'play';
    if (!_rival.containsKey(_r)) return 'sent';
    return 'results';
  }

  int get _secondsLeft => max(0, (Tutti.seconds - (_elapsed - _spin)).ceil());

  void _tick() {
    if (!mounted) return;
    _ticks++;
    final ph = _phase;
    if (ph == 'wait' && _host && (widget.solo || _rivalReady)) _newRound();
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
      if (widget.solo && _cpuBastaAt != null && _elapsed - _spin >= _cpuBastaAt!) {
        _cpuBastaAt = null;
        _rivalBasta.add(_r);
        _rival[_r] = _cpuAns;
        _stopAt = DateTime.now().add(const Duration(seconds: 3));
        _audio.play('boom', volume: .7);
        HapticFeedback.heavyImpact();
      }
    }
    if (ph == 'stop' && _stopAt != null && DateTime.now().isAfter(_stopAt!)) _submit();
    if (ph == 'results' && _resultsRound != _r) {
      _resultsRound = _r;
      _audio.play('good');
    }
    // host: pasar de ronda cuando alguien pidió la siguiente
    if (ph == 'results' && _host && _r < Tutti.rounds - 1 && (_myNext.contains(_r) || _rivalNext.contains(_r))) _newRound();
    if (!widget.solo && _ticks % 8 == 0) _send();
    setState(() {});
  }

  void _submit() {
    if (_letters.isEmpty || _mine.containsKey(_r)) return;
    _mine[_r] = [for (final c in _ctrl) c.text.trim()];
    if (widget.solo) _rival[_r] ??= _cpuAns;
    FocusManager.instance.primaryFocus?.unfocus();
    _send();
  }

  void _basta() {
    if (_phase != 'play' || !_ctrl.every((c) => c.text.trim().isNotEmpty)) return;
    _myBasta.add(_r);
    _audio.play('boom', volume: .8);
    HapticFeedback.heavyImpact();
    _submit();
  }

  void _next() {
    _myNext.add(_r);
    _send();
    if (_host) _newRound();
  }

  void _toFinal() {
    setState(() => _showFinal = true);
    final (me, rv) = _totals();
    final win = me > rv ? _me : (me < rv ? widget.peerId : 'empate');
    _audio.play(win == _me ? 'win' : (win == 'empate' ? 'draw' : 'lose'));
    if (win == _me) _confetti++;
    if (!widget.solo && !_recorded) {
      _recorded = true;
      final m = _m;
      if (m?.game != null) {
        final g = Game.fromJson(m!.game!)..finishLive(win, {_me: me, widget.peerId: rv});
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
        _mine.clear();
        _rival.clear();
        _myBasta.clear();
        _rivalBasta.clear();
        _myNext.clear();
        _showFinal = false;
        _spunRound = -1;
        _resultsRound = -1;
      });
      return;
    }
    final g = _game;
    if (g == null) return;
    final r = g.rematch();
    var used = {..._usedBefore, ..._letters};
    if (used.length > Tutti.letters.length - Tutti.rounds) used = {};
    r.x['used'] = used.toList();
    final nm = appState.addOutgoingGame(widget.peerId, r.toJson());
    final p = appState.peers[widget.peerId];
    if (p == null || !await client.sendGame(p, nm.id, r.toJson())) appState.setMsgStatus(nm, MsgStatus.failed);
    if (mounted) openGame(context, widget.peerId, nm.id, replace: true);
  }

  // ---------------- red (estado completo cada vez: si se pierde un paquete no pasa nada) ----------------
  Future<void> _send() async {
    if (widget.solo || TuttiPage.demo.isNotEmpty) return;
    final p = appState.peers[widget.peerId];
    if (p == null) return;
    await client.sendTetris(p, {
      'mid': widget.mid,
      'ev': 'tutti',
      'ready': true,
      if (_host) 'L': _letters,
      if (_host) 'C': _cats,
      'A': {for (final e in _mine.entries) '${e.key}': e.value},
      'B': _myBasta.toList(),
      'V': {for (final e in _myAnnul.entries) '${e.key}': e.value.toList()},
      'N': _myNext.toList(),
      'P': _ctrl.where((c) => c.text.trim().isNotEmpty).length,
    });
  }

  void _onLive((String, Map<String, dynamic>) e) {
    final (peer, d) = e;
    if (peer != widget.peerId || d['mid'] != widget.mid || !mounted) return;
    _rivalReady = true;
    final wasEmpty = _letters.isEmpty;
    if (!_host && d['L'] is List && (d['L'] as List).length > _letters.length) {
      final l = [for (final x in d['L'] as List) '$x'];
      final c = [for (final x in d['C'] as List) [for (final y in x as List) '$y']];
      _letters
        ..clear()
        ..addAll(l);
      _cats
        ..clear()
        ..addAll(c);
      _beginRound();
    }
    final a = d['A'];
    if (a is Map) {
      for (final e in a.entries) {
        _rival[int.parse('${e.key}')] = [for (final x in e.value as List) '$x'];
      }
    }
    for (final x in (d['B'] as List? ?? const [])) {
      final r = (x as num).toInt();
      if (_rivalBasta.add(r) && r == _r && !_mine.containsKey(_r) && _stopAt == null) {
        _stopAt = DateTime.now().add(const Duration(seconds: 3));
        _audio.play('boom', volume: .7);
        HapticFeedback.heavyImpact();
      }
    }
    final v = d['V'];
    if (v is Map) {
      for (final e in v.entries) {
        _rivalAnnul[int.parse('${e.key}')] = {for (final x in e.value as List) (x as num).toInt()};
      }
    }
    _rivalNext.addAll([for (final x in (d['N'] as List? ?? const [])) (x as num).toInt()]);
    _rivalProgress = (d['P'] as num?)?.toInt() ?? _rivalProgress;
    if (wasEmpty) _send();
    setState(() {});
  }

  // ---------------- puntos ----------------
  (List<int>, List<int>) _roundPts(int r) {
    final mine = _mine[r] ?? const [], rival = _rival[r] ?? const [];
    final l = _letters[r];
    return (
      Tutti.score(mine, rival, l, annulMine: _rivalAnnul[r] ?? const {}, annulTheirs: _myAnnul[r] ?? const {}),
      Tutti.score(rival, mine, l, annulMine: _myAnnul[r] ?? const {}, annulTheirs: _rivalAnnul[r] ?? const {}),
    );
  }

  (int, int) _totals() {
    var a = 0, b = 0;
    for (var r = 0; r < _letters.length; r++) {
      if (!_mine.containsKey(r) || !_rival.containsKey(r)) continue;
      final (x, y) = _roundPts(r);
      a += x.fold(0, (s, v) => s + v);
      b += y.fold(0, (s, v) => s + v);
    }
    return (a, b);
  }

  // ---------------- pantalla ----------------
  @override
  Widget build(BuildContext context) {
    final ph = _phase;
    final (tMe, tRival) = _totals();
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
              setState(() {});
            },
            icon: Icon(_audio.music ? Icons.music_note_rounded : Icons.music_off_rounded),
          ),
          IconButton(
            iconSize: 28,
            onPressed: () async {
              await _audio.setSounds(!_audio.sounds);
              setState(() {});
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
                constraints: const BoxConstraints(maxWidth: 640),
                child: Column(children: [
                  if (ph != 'wait' && ph != 'final') _header(ph, tMe, tRival),
                  Expanded(
                    child: switch (ph) {
                      'wait' => _waiting(),
                      'spin' => Center(child: _letterDisc(_rollLetter, 150, spinning: true)),
                      'results' => _results(),
                      'final' => _final(tMe, tRival),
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
                  Text('cantó $_rivalName', style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w700)),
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

  Widget _header(String ph, int tMe, int tRival) {
    final left = _secondsLeft;
    final frac = ph == 'play' || ph == 'stop' ? (left / Tutti.seconds).clamp(0.0, 1.0) : 1.0;
    final urgent = (ph == 'play' && left <= 10);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      child: _glass(
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('RONDA ${_r + 1}/${Tutti.rounds}', style: const TextStyle(color: _gold, fontWeight: FontWeight.w900, letterSpacing: 2, fontSize: 12)),
              const SizedBox(height: 4),
              Text('Vos $tMe', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 16)),
              Text('$_rivalName $tRival', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: Colors.white.withValues(alpha: .75), fontWeight: FontWeight.w700)),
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
                      child: Text(ph == 'play' || ph == 'stop' ? '$left' : '✓',
                          style: TextStyle(color: urgent ? const Color(0xFFFCA5A5) : Colors.white, fontWeight: FontWeight.w900, fontSize: 18)),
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

  Widget _waiting() => Center(
        child: _glass(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const SizedBox(width: 44, height: 44, child: CircularProgressIndicator(color: _gold, strokeWidth: 4)),
              const SizedBox(height: 14),
              Text('Esperando a $_rivalName', style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800)),
              const SizedBox(height: 6),
              Text('Tiene que abrir la partida en el chat.', style: TextStyle(color: Colors.white.withValues(alpha: .7))),
            ]),
          ),
        ),
      );

  Widget _form(String ph) {
    final letter = _letters[_r];
    final locked = ph != 'play';
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      children: [
        if (!widget.solo || ph == 'sent')
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Center(
              child: Text(
                ph == 'sent'
                    ? '⏳ Esperando las respuestas de $_rivalName…'
                    : (_rivalBasta.contains(_r) ? '¡$_rivalName cantó basta!' : '✍️ $_rivalName completó $_rivalProgress de ${Tutti.perRound}'),
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
              ),
            ),
          ),
        for (var i = 0; i < _cats[_r].length; i++)
          TweenAnimationBuilder<double>(
            key: ValueKey('c$_r$i'),
            tween: Tween(begin: 0, end: 1),
            duration: Duration(milliseconds: 350 + i * 90),
            curve: Curves.easeOutBack,
            builder: (context, v, child) => Opacity(opacity: v.clamp(0, 1), child: Transform.translate(offset: Offset(40 * (1 - v), 0), child: child)),
            child: Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _catField(i, letter, locked),
            ),
          ),
      ],
    );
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

  Widget _results() {
    final (mine, rival) = _roundPts(_r);
    final sumMe = mine.fold(0, (s, v) => s + v), sumRival = rival.fold(0, (s, v) => s + v);
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      children: [
        Center(
          child: PopIn(
            k: 'res$_r',
            child: _neon(sumMe > sumRival ? '¡Ganaste la ronda!' : (sumMe < sumRival ? 'Ronda para $_rivalName' : 'Ronda empatada'), 24, _gold),
          ),
        ),
        if (!widget.solo)
          Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 6),
            child: Text('Tocá una respuesta de $_rivalName para anularla si no vale',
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
                  Text('${Tutti.cat(_cats[_r][i]).emoji}  ${Tutti.cat(_cats[_r][i]).name}',
                      style: const TextStyle(color: _gold, fontWeight: FontWeight.w900, fontSize: 12)),
                  const SizedBox(height: 6),
                  Row(children: [
                    Expanded(child: _answer('Vos', (_mine[_r] ?? const [])[i], mine[i], annulled: (_rivalAnnul[_r] ?? const {}).contains(i))),
                    const SizedBox(width: 8),
                    Expanded(
                      child: GestureDetector(
                        onTap: widget.solo || (_rival[_r] ?? const [''])[i].isEmpty
                            ? null
                            : () {
                                final s = _myAnnul.putIfAbsent(_r, () => {});
                                s.contains(i) ? s.remove(i) : s.add(i);
                                _audio.play('tap', volume: .4);
                                _send();
                                setState(() {});
                              },
                        child: _answer(_rivalName, (_rival[_r] ?? const [])[i], rival[i], annulled: (_myAnnul[_r] ?? const {}).contains(i)),
                      ),
                    ),
                  ]),
                ]),
              ),
            ),
          ),
        Center(child: Text('Esta ronda: vos $sumMe · $_rivalName $sumRival', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 16))),
      ],
    );
  }

  Widget _answer(String who, String text, int pts, {bool annulled = false}) {
    final color = switch (pts) { 20 => _mint, 10 => const Color(0xFF22D3EE), 5 => _gold, _ => Colors.white38 };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: .22),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: .7)),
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

  Widget _final(int tMe, int tRival) {
    if (_letters.isEmpty) {
      // partida vieja abierta desde el chat: los puntos quedaron guardados
      final pts = (_game?.x['pts'] as Map?) ?? const {};
      tMe = (pts[_me] as num?)?.toInt() ?? 0;
      tRival = (pts[widget.peerId] as num?)?.toInt() ?? 0;
    }
    final won = tMe > tRival, tie = tMe == tRival;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: _glass(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(won ? '🏆' : (tie ? '🤝' : '🍋'), style: const TextStyle(fontSize: 64)),
              _neon(won ? '¡GANASTE!' : (tie ? 'EMPATE' : 'GANÓ ${_rivalName.toUpperCase()}'), 32, _gold),
              const SizedBox(height: 14),
              Row(mainAxisSize: MainAxisSize.min, children: [
                Column(children: [const Text('Vos', style: TextStyle(color: Colors.white70)), _neon('$tMe', 30, _mint)]),
                const SizedBox(width: 30),
                Column(children: [Text(_rivalName, style: const TextStyle(color: Colors.white70)), _neon('$tRival', 30, _rose)]),
              ]),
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
                    decoration: BoxDecoration(
                      gradient: LinearGradient(colors: colors),
                      borderRadius: BorderRadius.circular(24),
                      boxShadow: [BoxShadow(color: colors.first.withValues(alpha: .55), blurRadius: 20, offset: const Offset(0, 6))],
                    ),
                    child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Icon(icon, color: Colors.white, size: 30),
                      const SizedBox(width: 10),
                      Text(label, style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w900, letterSpacing: 2)),
                    ]),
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
        final waiting = !_host && _myNext.contains(_r);
        return big(waiting ? 'ESPERANDO…' : 'SIGUIENTE', Icons.arrow_forward_rounded, waiting ? null : _next, const [Color(0xFF22C55E), Color(0xFF0EA5E9)]);
      case 'final':
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
          child: Row(children: [
            Expanded(child: big(widget.solo ? 'OTRA' : 'REVANCHA', Icons.replay_rounded, _again, const [Color(0xFFF59E0B), Color(0xFFDB2777)])),
            Expanded(child: big('SALIR', Icons.close_rounded, () => Navigator.pop(context), [Colors.white24, Colors.white12])),
          ]),
        );
      default:
        return const SizedBox(height: 14);
    }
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
