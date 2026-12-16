import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'game_fx.dart';
import 'games.dart';
import 'widgets.dart';

/// Colores de fondo de cada juego.
const gameThemes = <String, List<Color>>{
  'ttt': [Color(0xFF1E1B4B), Color(0xFF6D28D9), Color(0xFFBE185D)],
  'c4': [Color(0xFF0B1240), Color(0xFF1D4ED8), Color(0xFF0891B2)],
  'ppt': [Color(0xFF3B0A0A), Color(0xFFC2410C), Color(0xFFD97706)],
  'dam': [Color(0xFF1C1210), Color(0xFF6B3A16), Color(0xFFA16207)],
  'bn': [Color(0xFF031E2B), Color(0xFF0E6488), Color(0xFF1E3A8A)],
  'ahg': [Color(0xFF052E1B), Color(0xFF166534), Color(0xFF0F766E)],
  'tet': [Color(0xFF050816), Color(0xFF312E81), Color(0xFF86198F)],
  'pac': [Color(0xFF03040F), Color(0xFF1E3A8A), Color(0xFFCA8A04)],
  'tut': [Color(0xFF3B0A2A), Color(0xFFDB2777), Color(0xFFF59E0B)],
  'quiz': [Color(0xFF12052E), Color(0xFF7C3AED), Color(0xFF0E7490)],
  'chess': [Color(0xFF1C1208), Color(0xFF5B3A1A), Color(0xFF1E293B)],
  'dam4': [Color(0xFF2A1A0E), Color(0xFF8B5A2B), Color(0xFF3A2614)],
  'lin4': [Color(0xFF0B1240), Color(0xFF1D4ED8), Color(0xFF7C3AED)],
  'mines': [Color(0xFF0F2A1D), Color(0xFF16A34A), Color(0xFF14532D)],
  'sort': [Color(0xFF38BDF8), Color(0xFF818CF8), Color(0xFFF472B6)],
  'gems': [Color(0xFF0B1026), Color(0xFF7C3AED), Color(0xFFDB2777)],
  'soli': [Color(0xFF064E3B), Color(0xFF059669), Color(0xFF065F46)],
  'poker': [Color(0xFF140808), Color(0xFF7F1D1D), Color(0xFF14532D)],
  'escoba': [Color(0xFF052E16), Color(0xFF166534), Color(0xFF713F12)],
  'truco': [Color(0xFF052E16), Color(0xFF7F1D1D), Color(0xFF713F12)],
  'conga': [Color(0xFF052E16), Color(0xFF1E3A8A), Color(0xFF713F12)],
  'doble': [Color(0xFF0B0B14), Color(0xFFEC4899), Color(0xFF1565C0)],
  'generala': [Color(0xFF051A10), Color(0xFF167A43), Color(0xFF5B3415)],
  'tactica': [Color(0xFF040814), Color(0xFF1E3A8A), Color(0xFFE53935)],
  'tank': [Color(0xFF0B1410), Color(0xFF166534), Color(0xFF84CC16)],
  'bomb': [Color(0xFF120B1F), Color(0xFF6D28D9), Color(0xFFF97316)],
  'ship': [Color(0xFF02010A), Color(0xFF312E81), Color(0xFF22D3EE)],
  'race': [Color(0xFF0C0A1D), Color(0xFF1E3A8A), Color(0xFFF43F5E)],
  'climb': [Color(0xFF0B1026), Color(0xFF1D4ED8), Color(0xFF7DD3FC)],
  'circus': [Color(0xFF1A0610), Color(0xFFBE123C), Color(0xFFFBBF24)],
  'moto': [Color(0xFF0C1222), Color(0xFF0369A1), Color(0xFFF59E0B)],
};

const gameIcons = {'ttt': '❌⭕', 'c4': '🔴🟡', 'ppt': '✊✋✌️', 'dam': '⚪⚫', 'bn': '🚢💥', 'ahg': '🔤🪢', 'tet': '🧱⚡', 'pac': '😋👻', 'tut': '🍓🔤', 'quiz': '🧠❓', 'chess': '♟️👑', 'dam4': '⚪🔴', 'lin4': '🔴🔵', 'mines': '💣🚩', 'sort': '🛒🍎', 'gems': '💎✨', 'soli': '🂡🃁', 'poker': '♠️♥️', 'escoba': '🧹🃏', 'truco': '🗡️🏆', 'conga': '🃏✂️', 'doble': '🌗🃏', 'generala': '🎲🎲', 'tactica': '🌍⚔️', 'tank': '🛡️💥', 'bomb': '💣🔥', 'ship': '🚀👾', 'race': '🏎️💨', 'climb': '🧗❄️', 'circus': '🤡🔥', 'moto': '🏍️⛰️'};

const _red = Color(0xFFEF4444), _yellow = Color(0xFFFACC15);
const _pink = Color(0xFFF472B6), _cyan = Color(0xFF22D3EE);

/// Texto de estado de la partida para [me].
String gameStatus(Game g, String me) {
  final mine = me == g.a ? 0 : 1;
  if (g.winner == 'empate') return '🤝 Empate';
  if (g.winner != null) return g.winner == me ? '🏆 ¡Ganaste!' : '😅 Ganó ${g.nameOf(g.winner!)}';
  if (g.type == 'ppt') return g.board[mine].isEmpty ? '👉 Elegí tu jugada' : 'Esperando a ${g.nameOf(g.other(me))}…';
  if (g.type == 'bn' && g.board.contains('?')) return g.turn == me ? '💣 ¡Te tiraron!' : '🎯 Esperando el resultado…';
  if (g.type == 'ahg' && g.board.isEmpty) return me == g.a ? '✍️ Elegí la palabra' : '⏳ ${g.nameOf(g.a)} está eligiendo la palabra';
  if (g.type == 'ahg') {
    if (me != g.b) return '👀 Adivina ${g.nameOf(g.b)}';
    return '${g.x['pend'] ?? ''}'.isNotEmpty ? '⏳ Esperando…' : '👉 Elegí una letra';
  }
  if (const ['tet', 'pac', 'tut', 'quiz', 'chess', 'dam4', 'lin4', 'mines', 'soli', 'sort', 'gems', 'poker', 'escoba', 'truco', 'conga', 'doble', 'generala', 'tactica', 'tank', 'bomb', 'ship', 'race', 'climb', 'circus', 'moto'].contains(g.type)) return '⚡ En vivo · tocá para entrar';
  if (g.type == 'dam' && g.turn == me && g.x['lock'] != null) return '⚡ ¡Seguí comiendo!';
  return g.turn == me ? '👉 Te toca' : '⏳ Turno de ${g.nameOf(g.turn)}';
}

/// ¿Le toca a [id]? (para iluminar su lugar)
bool gameActive(Game g, String id) {
  if (g.over) return false;
  if (const ['tet', 'pac', 'tut', 'quiz', 'chess', 'dam4', 'lin4', 'mines', 'soli', 'sort', 'gems', 'poker', 'escoba', 'truco', 'conga', 'doble', 'generala', 'tactica', 'tank', 'bomb', 'ship', 'race', 'climb', 'circus', 'moto'].contains(g.type)) return true;
  if (g.type == 'ppt') return g.board[id == g.a ? 0 : 1].isEmpty;
  if (g.type == 'ahg') return g.board.isEmpty ? id == g.a : (id == g.b ? '${g.x['pend'] ?? ''}'.isEmpty : '${g.x['pend'] ?? ''}'.isNotEmpty);
  return g.turn == id;
}

/// Ficha o símbolo que representa a [id] en el juego.
Widget gameSymbol(Game g, String id, {double size = 22}) {
  final isA = id == g.a;
  switch (g.type) {
    case 'ttt':
      return SizedBox(width: size, height: size, child: CustomPaint(painter: _MarkPainter(isA ? 'X' : 'O', 1)));
    case 'c4':
      return _ball(isA ? _red : _yellow, size);
    case 'dam':
      return _ball(isA ? const Color(0xFFF5F0E6) : const Color(0xFF292524), size);
    case 'bn':
      return Icon(Icons.directions_boat_filled_rounded, size: size, color: Colors.white);
    case 'ahg':
      return Icon(isA ? Icons.edit_rounded : Icons.search_rounded, size: size, color: Colors.white);
    default:
      return Text('✊', style: TextStyle(fontSize: size * .9));
  }
}

Widget _ball(Color c, double size) => Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          center: const Alignment(-.35, -.4),
          colors: [Color.lerp(c, Colors.white, .55)!, c, Color.lerp(c, Colors.black, .45)!],
          stops: const [0, .55, 1],
        ),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: .35), blurRadius: 4, offset: const Offset(0, 2))],
      ),
    );

/// Tablero de cualquier juego. Sin [onMove] es sólo para mirar (vista previa del chat).
class GameBoard extends StatefulWidget {
  final Game game;
  final String me;
  final void Function(int code)? onMove;
  final VoidCallback? onShuffle; // batalla naval: reubicar barcos
  final VoidCallback? onPickWord; // ahorcado: elegir palabra
  final bool preview;
  const GameBoard({
    super.key,
    required this.game,
    required this.me,
    this.onMove,
    this.onShuffle,
    this.onPickWord,
    this.preview = false,
  });

  @override
  State<GameBoard> createState() => _GameBoardState();
}

class _GameBoardState extends State<GameBoard> {
  int _sel = -1; // damas: ficha elegida
  int _hover = -1; // columna / casilla bajo el mouse

  Game get g => widget.game;
  String get me => widget.me;
  bool get _canPlay => widget.onMove != null;

  void _move(int code) {
    if (!_canPlay) return;
    widget.onMove!(code);
  }

  @override
  Widget build(BuildContext context) {
    return switch (g.type) {
      'ttt' => _ttt(),
      'c4' => _c4(),
      'dam' => _dam(),
      'bn' => _bn(),
      'ahg' => _ahg(),
      'tet' => _tet(),
      'pac' => _pacPreview(),
      'tut' => _tutPreview(),
      'quiz' => _quizPreview(),
      'chess' => _chessPreview(),
      'dam4' || 'lin4' => _board4Preview(),
      'sort' => _simplePreview('🍎 🍎 🍎', 'La Góndola'),
      'gems' => _simplePreview('💎 💎 💎', 'Diamantes'),
      'mines' || 'soli' => _simplePreview(g.type == 'mines' ? '💣 🚩 💣' : '🂡 🂮 🃁', g.type == 'mines' ? 'Buscaminas' : 'Solitario'),
      'poker' => _simplePreview('♠️ ♥️ ♦️ ♣️', 'Póker'),
      'escoba' => _simplePreview('🧹 15 🧹', 'Escoba de 15'),
      'truco' => _simplePreview('¡TRUCO!', 'Truco'),
      'conga' => _simplePreview('✂️ -10 ✂️', 'La Conga'),
      'doble' => _simplePreview('🌗 +5 🌗', 'Doble Cara'),
      'generala' => _simplePreview('🎲 50 🎲', 'Generala'),
      'tactica' => _simplePreview('🌍 ⚔️ 🌍', 'Táctica Global'),
      'tank' || 'bomb' || 'ship' || 'race' || 'climb' || 'circus' || 'moto' => _arcadePreview(),
      _ => _ppt(),
    };
  }

  // ---------------- tetris (vista previa; se juega en TetrisPage) ----------------
  Widget _tet() {
    const colors = [Color(0xFF22D3EE), Color(0xFFC084FC), Color(0xFFFDE047), Color(0xFF4ADE80), Color(0xFFFB7185)];
    const art = ['..T....I', '.TTT...I', 'SS..O..I', '.SSOO.LI', 'ZZ.OOLLL'];
    final pts = (g.x['pts'] as Map?) ?? const {};
    return Container(
      width: 300,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: LinearGradient(colors: [Colors.white.withValues(alpha: .16), Colors.white.withValues(alpha: .04)]),
        border: Border.all(color: const Color(0xFF22D3EE).withValues(alpha: .7), width: 1.5),
        boxShadow: [BoxShadow(color: const Color(0xFFE879F9).withValues(alpha: .35), blurRadius: 24)],
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        for (final row in art)
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            for (var k = 0; k < row.length; k++)
              Container(
                width: 22,
                height: 22,
                margin: const EdgeInsets.all(1.5),
                decoration: row[k] == '.'
                    ? null
                    : BoxDecoration(
                        borderRadius: BorderRadius.circular(5),
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [Colors.white.withValues(alpha: .8), colors['TISOZL'.indexOf(row[k]) % colors.length]],
                        ),
                        boxShadow: [BoxShadow(color: colors['TISOZL'.indexOf(row[k]) % colors.length].withValues(alpha: .7), blurRadius: 8)],
                      ),
              ),
          ]),
        const SizedBox(height: 10),
        Text(
          g.over ? 'Vos ${pts[me] ?? 0} · ${g.nameOf(g.other(me))} ${pts[g.other(me)] ?? 0}' : 'De a dos, en vivo',
          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 16),
        ),
      ]),
    );
  }

  Widget _arcadePreview() {
    final pts = (g.x['pts'] as Map?) ?? const {};
    final cols = gameThemes[g.type]!;
    return Container(
      width: 300,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: LinearGradient(colors: [cols[0], cols[1]]),
        border: Border.all(color: cols[2], width: 2),
        boxShadow: [BoxShadow(color: cols[2].withValues(alpha: .5), blurRadius: 22)],
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(gameIcons[g.type] ?? '🎮', style: const TextStyle(fontSize: 46)),
        const SizedBox(height: 8),
        Text(
          g.over ? [for (final e in pts.entries) '${e.key == me ? 'Vos' : (g.x['names'] as Map?)?[e.key] ?? '?'} ${e.value}'].join(' · ') : 'En vivo · hasta 4',
          textAlign: TextAlign.center,
          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 16),
        ),
      ]),
    );
  }

  Widget _simplePreview(String emoji, String name) => Container(
        width: 300,
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          gradient: const LinearGradient(colors: [Color(0xFF16A34A), Color(0xFF065F46)]),
          border: Border.all(color: Colors.white, width: 2),
        ),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(emoji, style: const TextStyle(fontSize: 30, color: Colors.white)),
          const SizedBox(height: 6),
          Text(g.over ? 'Partida terminada' : name, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 18)),
        ]),
      );

  Widget _board4Preview() {
    final four = ((g.x['players'] as List?)?.length ?? 2) > 2;
    final dam = g.type == 'dam4';
    return Container(
      width: 300,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: LinearGradient(colors: dam ? const [Color(0xFFF1DDBA), Color(0xFF9C6B3C)] : const [Color(0xFF3B82F6), Color(0xFF1E3A8A)]),
        border: Border.all(color: Colors.white, width: 2),
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Text('⚪ 🔴 ⚫ 🔵', style: TextStyle(fontSize: 30)),
        const SizedBox(height: 6),
        Text(g.over ? 'Partida terminada' : '${dam ? 'Damas' : 'Cuatro en línea'}${four ? ' de a 4' : ''}',
            style: TextStyle(color: dam ? const Color(0xFF3E2A14) : Colors.white, fontWeight: FontWeight.w900, fontSize: 18)),
      ]),
    );
  }

  Widget _chessPreview() {
    final n = ((g.x['players'] as List?)?.length ?? 2) > 2 ? 'Cruz de 4' : 'Ajedrez';
    return Container(
      width: 300,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: const LinearGradient(colors: [Color(0xFFF0D9B5), Color(0xFFB58863)]),
        border: Border.all(color: Colors.white, width: 2),
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Text('♜ ♞ ♝ ♛ ♚', style: TextStyle(fontSize: 30, color: Color(0xFF3E2A14))),
        const SizedBox(height: 6),
        Text(g.over ? 'Partida terminada' : n, style: const TextStyle(color: Color(0xFF3E2A14), fontWeight: FontWeight.w900, fontSize: 18)),
      ]),
    );
  }

  Widget _quizPreview() {
    final pts = (g.x['pts'] as Map?) ?? const {};
    const cols = [Color(0xFFEF4444), Color(0xFF3B82F6), Color(0xFFF59E0B), Color(0xFF22C55E)];
    return Container(
      width: 300,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: LinearGradient(colors: [Colors.white.withValues(alpha: .2), Colors.white.withValues(alpha: .06)]),
        border: Border.all(color: const Color(0xFFA78BFA).withValues(alpha: .8), width: 2),
        boxShadow: [BoxShadow(color: const Color(0xFF8B5CF6).withValues(alpha: .4), blurRadius: 24)],
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Text('🧠', style: TextStyle(fontSize: 44)),
        const SizedBox(height: 8),
        for (var r = 0; r < 2; r++)
          Row(children: [
            for (var c = 0; c < 2; c++)
              Expanded(
                child: Container(
                  height: 26,
                  margin: const EdgeInsets.all(3),
                  decoration: BoxDecoration(color: cols[r * 2 + c], borderRadius: BorderRadius.circular(9)),
                ),
              ),
          ]),
        const SizedBox(height: 8),
        for (final e in pts.entries)
          Text('${e.key == me ? 'Vos' : ((g.x['names'] as Map?)?['${e.key}'] ?? 'Jugador')}: ${e.value}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
      ]),
    );
  }

  Widget _tutPreview() {
    final pts = (g.x['pts'] as Map?) ?? const {};
    return Container(
      width: 300,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: LinearGradient(colors: [Colors.white.withValues(alpha: .2), Colors.white.withValues(alpha: .06)]),
        border: Border.all(color: _yellow.withValues(alpha: .8), width: 2),
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          for (final l in ['T', 'U', 'T', 'T', 'I'])
            Container(
              width: 40,
              height: 40,
              margin: const EdgeInsets.all(3),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: _yellow,
                boxShadow: [BoxShadow(color: _yellow.withValues(alpha: .6), blurRadius: 10)],
              ),
              child: Text(l, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 20, color: Color(0xFF7C2D12))),
            ),
        ]),
        const SizedBox(height: 10),
        Text(
          g.over ? 'Vos ${pts[me] ?? 0} · ${g.nameOf(g.other(me))} ${pts[g.other(me)] ?? 0}' : '5 rondas · letra al azar',
          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 16),
        ),
      ]),
    );
  }

  Widget _pacPreview() {
    final pts = (g.x['pts'] as Map?) ?? const {};
    return Container(
      width: 300,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        color: const Color(0xFF05061A).withValues(alpha: .7),
        border: Border.all(color: const Color(0xFF60A5FA), width: 2),
        boxShadow: [BoxShadow(color: const Color(0xFF2563EB).withValues(alpha: .5), blurRadius: 22)],
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          const Text('😋', style: TextStyle(fontSize: 34)),
          for (var k = 0; k < 4; k++)
            Container(width: 8, height: 8, margin: const EdgeInsets.symmetric(horizontal: 7), decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0xFFFFE4C4))),
          const Text('👻', style: TextStyle(fontSize: 34)),
        ]),
        const SizedBox(height: 10),
        Text(
          g.over ? 'Vos ${pts[me] ?? 0} · ${g.nameOf(g.other(me))} ${pts[g.other(me)] ?? 0}' : 'De a dos, en vivo',
          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 16),
        ),
      ]),
    );
  }

  // ---------------- ta-te-ti ----------------
  Widget _ttt() {
    const cell = 96.0, gap = 10.0, pad = 14.0;
    final myTurn = _canPlay && !g.over && g.turn == me;
    Offset center(int i) => Offset(pad + (i % 3) * (cell + gap) + cell / 2, pad + (i ~/ 3) * (cell + gap) + cell / 2);
    return Container(
      padding: const EdgeInsets.all(pad),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: .07),
        borderRadius: BorderRadius.circular(30),
        border: Border.all(color: Colors.white.withValues(alpha: .18)),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: .3), blurRadius: 30, offset: const Offset(0, 12))],
      ),
      child: Stack(clipBehavior: Clip.none, children: [
        Column(mainAxisSize: MainAxisSize.min, children: [
          for (var r = 0; r < 3; r++)
            Padding(
              padding: EdgeInsets.only(bottom: r < 2 ? gap : 0),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                for (var c = 0; c < 3; c++)
                  Padding(
                    padding: EdgeInsets.only(right: c < 2 ? gap : 0),
                    child: Builder(builder: (_) {
                      final i = r * 3 + c;
                      final v = g.board[i];
                      final can = myTurn && v.isEmpty;
                      return MouseRegion(
                        cursor: can ? SystemMouseCursors.click : MouseCursor.defer,
                        onEnter: (_) => setState(() => _hover = i),
                        onExit: (_) => setState(() => _hover = -1),
                        child: GestureDetector(
                          onTap: can ? () => _move(i) : null,
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 180),
                            width: cell,
                            height: cell,
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [
                                  Colors.white.withValues(alpha: g.line.contains(i) ? .32 : (can && _hover == i ? .22 : .13)),
                                  Colors.white.withValues(alpha: .04),
                                ],
                              ),
                              borderRadius: BorderRadius.circular(22),
                              border: Border.all(color: Colors.white.withValues(alpha: g.line.contains(i) ? .6 : .14), width: 1.5),
                            ),
                            child: v.isEmpty
                                ? (can && _hover == i
                                    ? Opacity(opacity: .25, child: CustomPaint(painter: _MarkPainter(g.mark(me), 1)))
                                    : null)
                                : TweenAnimationBuilder<double>(
                                    key: ValueKey('$i$v'),
                                    tween: Tween(begin: 0, end: 1),
                                    duration: const Duration(milliseconds: 380),
                                    curve: Curves.easeOutCubic,
                                    builder: (context, p, child) => CustomPaint(painter: _MarkPainter(v, p)),
                                  ),
                          ),
                        ),
                      );
                    }),
                  ),
              ]),
            ),
        ]),
        if (g.line.length == 3)
          Positioned.fill(
            left: -pad,
            top: -pad,
            right: -pad,
            bottom: -pad,
            child: IgnorePointer(
              child: TweenAnimationBuilder<double>(
                key: ValueKey(g.line.join()),
                tween: Tween(begin: 0, end: 1),
                duration: const Duration(milliseconds: 500),
                curve: Curves.easeOut,
                builder: (_, p, child) => CustomPaint(painter: _LinePainter(center(g.line.first), center(g.line.last), p)),
              ),
            ),
          ),
      ]),
    );
  }

  // ---------------- cuatro en línea ----------------
  Widget _c4() {
    const cell = 48.0;
    final myTurn = _canPlay && !g.over && g.turn == me;
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 14),
      decoration: BoxDecoration(
        gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF2563EB), Color(0xFF1E3A8A)]),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: const Color(0xFF60A5FA), width: 2),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: .45), blurRadius: 28, offset: const Offset(0, 14))],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          for (var c = 0; c < 7; c++)
            MouseRegion(
              cursor: myTurn ? SystemMouseCursors.click : MouseCursor.defer,
              onEnter: (_) => setState(() => _hover = c),
              onExit: (_) => setState(() => _hover = -1),
              child: GestureDetector(
                onTap: myTurn ? () => _move(c) : null,
                child: Container(
                  color: myTurn && _hover == c ? Colors.white.withValues(alpha: .12) : Colors.transparent,
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    for (var r = 0; r < 6; r++)
                      SizedBox(
                        width: cell,
                        height: cell,
                        child: Stack(alignment: Alignment.center, children: [
                          // agujero
                          Container(
                            width: cell - 10,
                            height: cell - 10,
                            decoration: const BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: RadialGradient(center: Alignment(0, -.6), colors: [Color(0xFF0B1024), Color(0xFF172554)]),
                            ),
                          ),
                          if (g.board[r * 7 + c].isNotEmpty)
                            TweenAnimationBuilder<double>(
                              key: ValueKey('${r * 7 + c}${g.board[r * 7 + c]}'),
                              tween: Tween(begin: -(r + 1) * cell, end: 0),
                              duration: Duration(milliseconds: 280 + r * 70),
                              curve: Curves.bounceOut,
                              builder: (_, dy, child) => Transform.translate(offset: Offset(0, dy), child: child),
                              child: Beat(
                                on: g.line.contains(r * 7 + c),
                                scale: 1.12,
                                child: Container(
                                  decoration: g.line.contains(r * 7 + c)
                                      ? BoxDecoration(shape: BoxShape.circle, boxShadow: [
                                          BoxShadow(color: Colors.white.withValues(alpha: .8), blurRadius: 14, spreadRadius: 1),
                                        ])
                                      : null,
                                  child: _ball(g.board[r * 7 + c] == 'R' ? _red : _yellow, cell - 12),
                                ),
                              ),
                            ),
                        ]),
                      ),
                  ]),
                ),
              ),
            ),
        ]),
      ),
    );
  }

  // ---------------- piedra, papel o tijera ----------------
  Widget _ppt() {
    const icons = {'piedra': '✊', 'papel': '✋', 'tijera': '✌️'};
    final mine = me == g.a ? 0 : 1, theirs = 1 - mine;
    final rival = g.other(me);
    Widget hand(String e, {bool win = false, bool flip = false}) => Container(
          width: 128,
          height: 128,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(colors: [Colors.white.withValues(alpha: .28), Colors.white.withValues(alpha: .05)]),
            border: Border.all(color: win ? _yellow : Colors.white.withValues(alpha: .3), width: win ? 4 : 2),
            boxShadow: win ? [BoxShadow(color: _yellow.withValues(alpha: .6), blurRadius: 30, spreadRadius: 2)] : null,
          ),
          alignment: Alignment.center,
          child: Transform.flip(flipY: flip, child: Text(e, style: const TextStyle(fontSize: 70))),
        );
    Widget label(String s) => Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(s, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 16)),
        );

    final Widget top;
    if (g.over) {
      top = PopIn(k: 'r${g.seq}', child: hand(icons[g.board[theirs]] ?? '?', win: g.winner == rival, flip: true));
    } else if (g.board[theirs].isNotEmpty) {
      top = hand('✅');
    } else {
      top = Beat(scale: 1.1, child: hand('🤔'));
    }
    final Widget bottom;
    if (g.over || g.board[mine].isNotEmpty) {
      bottom = PopIn(k: 'm${g.board[mine]}', child: hand(icons[g.board[mine]] ?? '?', win: g.winner == me));
    } else {
      bottom = Row(mainAxisSize: MainAxisSize.min, children: [
        for (final (i, name) in [(0, 'piedra'), (1, 'papel'), (2, 'tijera')])
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: _ChoiceCard(
              emoji: icons[name]!,
              label: name[0].toUpperCase() + name.substring(1),
              onTap: _canPlay ? () => _move(i) : null,
            ),
          ),
      ]);
    }
    return SizedBox(
      width: 360,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        top,
        label(g.nameOf(rival)),
        const SizedBox(height: 14),
        Text('VS', style: TextStyle(fontSize: 34, fontWeight: FontWeight.w900, color: Colors.white.withValues(alpha: .85), shadows: const [
          Shadow(color: Colors.black54, blurRadius: 10),
        ])),
        const SizedBox(height: 14),
        bottom,
        label(g.over || g.board[mine].isNotEmpty ? 'Vos' : 'Elegí'),
      ]),
    );
  }

  // ---------------- damas ----------------
  Widget _dam() {
    const cell = 44.0;
    final flip = me == g.b; // mis fichas siempre abajo
    final myTurn = _canPlay && !g.over && g.turn == me;
    final moves = myTurn ? g.damMoves(me) : const <(int, int, int)>[];
    final lock = (g.x['lock'] as num?)?.toInt() ?? -1;
    final sel = lock >= 0 ? lock : _sel;
    final targets = {for (final mv in moves) if (mv.$1 == sel) mv.$2};
    final movable = {for (final mv in moves) mv.$1};
    final mustEat = moves.isNotEmpty && moves.first.$3 >= 0;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF7A4A22), Color(0xFF3B2210)]),
          borderRadius: BorderRadius.circular(16),
          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: .55), blurRadius: 30, offset: const Offset(0, 14))],
        ),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          for (var vr = 0; vr < 8; vr++)
            Row(mainAxisSize: MainAxisSize.min, children: [
              for (var vc = 0; vc < 8; vc++)
                Builder(builder: (_) {
                  final i = flip ? (7 - vr) * 8 + (7 - vc) : vr * 8 + vc;
                  final dark = ((i ~/ 8) + (i % 8)).isOdd;
                  final v = g.board[i];
                  final isTarget = targets.contains(i);
                  final canPick = myTurn && lock < 0 && movable.contains(i);
                  return MouseRegion(
                    cursor: isTarget || canPick ? SystemMouseCursors.click : MouseCursor.defer,
                    child: GestureDetector(
                      onTap: !myTurn
                          ? null
                          : () {
                              if (isTarget) {
                                final from = sel;
                                setState(() => _sel = -1);
                                _move(from * 64 + i);
                              } else if (canPick) {
                                HapticFeedback.selectionClick();
                                GameAudio.instance.play('tap', volume: .5);
                                setState(() => _sel = i);
                              }
                            },
                      child: Container(
                        width: cell,
                        height: cell,
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: !dark
                                ? const [Color(0xFFF6E7C8), Color(0xFFE2C694)]
                                : (g.line.contains(i)
                                    ? const [Color(0xFFB7791F), Color(0xFF8A5A14)]
                                    : const [Color(0xFF8B5A2B), Color(0xFF5C3A1A)]),
                          ),
                        ),
                        child: Stack(alignment: Alignment.center, children: [
                          if (i == sel)
                            Container(
                              decoration: BoxDecoration(
                                border: Border.all(color: const Color(0xFF4ADE80), width: 3),
                                color: const Color(0xFF4ADE80).withValues(alpha: .18),
                              ),
                            ),
                          if (v.isNotEmpty)
                            PopIn(
                              k: '$i$v',
                              duration: const Duration(milliseconds: 360),
                              child: AnimatedScale(
                                scale: i == sel ? 1.14 : 1,
                                duration: const Duration(milliseconds: 160),
                                child: _checker(v, cell - 9, glow: canPick && i != sel),
                              ),
                            ),
                          if (isTarget)
                            Beat(
                              scale: 1.3,
                              child: Container(
                                width: 16,
                                height: 16,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: const Color(0xFF4ADE80),
                                  boxShadow: [BoxShadow(color: const Color(0xFF4ADE80).withValues(alpha: .8), blurRadius: 10)],
                                ),
                              ),
                            ),
                        ]),
                      ),
                    ),
                  );
                }),
            ]),
        ]),
      ),
      if (myTurn && mustEat) ...[
        const SizedBox(height: 10),
        Beat(
          child: Text(lock >= 0 ? '⚡ ¡Seguí comiendo!' : '⚡ Tenés que comer',
              style: const TextStyle(color: _yellow, fontWeight: FontWeight.w800, fontSize: 16)),
        ),
      ],
    ]);
  }

  Widget _checker(String v, double size, {bool glow = false}) {
    final white = v.toLowerCase() == 'a';
    final king = v == v.toUpperCase();
    final base = white ? const Color(0xFFF5EFE3) : const Color(0xFF2B2724);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          center: const Alignment(-.3, -.35),
          colors: white
              ? const [Color(0xFFFFFFFF), Color(0xFFEDE4D3), Color(0xFFB9AC95)]
              : const [Color(0xFF6B6461), Color(0xFF2B2724), Color(0xFF0C0A09)],
          stops: const [0, .6, 1],
        ),
        boxShadow: [
          BoxShadow(color: Colors.black.withValues(alpha: .55), blurRadius: 5, offset: const Offset(0, 3)),
          if (glow) BoxShadow(color: const Color(0xFF4ADE80).withValues(alpha: .75), blurRadius: 10, spreadRadius: 1),
        ],
      ),
      alignment: Alignment.center,
      child: Container(
        width: size * .66,
        height: size * .66,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: Color.lerp(base, white ? Colors.brown : Colors.white, .28)!, width: 2),
        ),
        alignment: Alignment.center,
        child: king
            ? Icon(Icons.star_rounded, size: size * .5, color: const Color(0xFFFBBF24), shadows: const [Shadow(color: Colors.black54, blurRadius: 4)])
            : null,
      ),
    );
  }

  // ---------------- batalla naval ----------------
  Widget _sea(String owner, {required double cell, required bool showShips, bool interactive = false}) {
    final base = g.seaBase(owner);
    final shown = <int>{
      if (showShips) for (final s in g.fleet) ...s,
      for (final s in (g.x['fleet_${owner == g.a ? 'a' : 'b'}'] as List? ?? const []))
        for (final c in s as List) (c as num).toInt(),
    };
    final small = cell < 26;
    return Container(
      padding: EdgeInsets.all(small ? 4 : 8),
      decoration: BoxDecoration(
        gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF0E7490), Color(0xFF0C4A6E), Color(0xFF082F49)]),
        borderRadius: BorderRadius.circular(small ? 10 : 18),
        border: Border.all(color: const Color(0xFF67E8F9).withValues(alpha: .5), width: small ? 1 : 2),
        boxShadow: small ? null : [BoxShadow(color: Colors.black.withValues(alpha: .45), blurRadius: 24, offset: const Offset(0, 12))],
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        for (var r = 0; r < 8; r++)
          Row(mainAxisSize: MainAxisSize.min, children: [
            for (var c = 0; c < 8; c++)
              Builder(builder: (_) {
                final k = r * 8 + c;
                final v = g.board[base + k];
                final can = interactive && v.isEmpty;
                final ship = shown.contains(k);
                return MouseRegion(
                  cursor: can ? SystemMouseCursors.precise : MouseCursor.defer,
                  onEnter: interactive ? (_) => setState(() => _hover = k) : null,
                  onExit: interactive ? (_) => setState(() => _hover = -1) : null,
                  child: GestureDetector(
                    onTap: can ? () => _move(k) : null,
                    child: Container(
                      width: cell,
                      height: cell,
                      margin: EdgeInsets.all(small ? .8 : 1.5),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(small ? 3 : 7),
                        gradient: ship
                            ? LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: v == 's'
                                    ? const [Color(0xFF7F1D1D), Color(0xFF450A0A)]
                                    : const [Color(0xFFCBD5E1), Color(0xFF64748B)],
                              )
                            : LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [
                                  Color.lerp(const Color(0xFF0EA5E9), const Color(0xFF0369A1), ((r + c) % 4) / 4)!
                                      .withValues(alpha: can && _hover == k ? .95 : .55),
                                  const Color(0xFF075985).withValues(alpha: .55),
                                ],
                              ),
                        border: can && _hover == k ? Border.all(color: _red, width: 2) : null,
                      ),
                      child: _shot(v, cell, k),
                    ),
                  ),
                );
              }),
          ]),
      ]),
    );
  }

  Widget? _shot(String v, double cell, int k) {
    switch (v) {
      case 'o':
        return PopIn(
          k: 'o$k',
          child: Stack(alignment: Alignment.center, children: [
            Container(
              width: cell * .62,
              height: cell * .62,
              decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: Colors.white.withValues(alpha: .45), width: 1.5)),
            ),
            Container(width: cell * .26, height: cell * .26, decoration: const BoxDecoration(shape: BoxShape.circle, color: Colors.white70)),
          ]),
        );
      case 'x':
      case 's':
        return Stack(alignment: Alignment.center, children: [
          // explosión que se agranda y se apaga
          TweenAnimationBuilder<double>(
            key: ValueKey('b$k$v'),
            tween: Tween(begin: 0, end: 1),
            duration: const Duration(milliseconds: 700),
            curve: Curves.easeOut,
            builder: (_, p, child) => p >= 1
                ? const SizedBox.shrink()
                : Container(
                    width: cell * (.4 + 1.6 * p),
                    height: cell * (.4 + 1.6 * p),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RadialGradient(colors: [
                        const Color(0xFFFDE047).withValues(alpha: 1 - p),
                        const Color(0xFFF97316).withValues(alpha: (1 - p) * .8),
                        const Color(0xFFDC2626).withValues(alpha: 0),
                      ]),
                    ),
                  ),
          ),
          PopIn(
            k: 'f$k$v',
            child: Icon(
              v == 's' ? Icons.whatshot_rounded : Icons.local_fire_department_rounded,
              size: cell * .8,
              color: v == 's' ? const Color(0xFFFB923C) : const Color(0xFFFDE047),
              shadows: const [Shadow(color: Color(0xFFDC2626), blurRadius: 8)],
            ),
          ),
        ]);
      case '?':
        return Beat(scale: 1.25, child: Icon(Icons.gps_fixed_rounded, size: cell * .8, color: _red));
      default:
        return null;
    }
  }

  Widget _bn() {
    final rival = g.other(me);
    final myTurn = _canPlay && !g.over && g.turn == me && !g.board.contains('?');
    int hits(String owner) {
      final base = g.seaBase(owner);
      return g.board.sublist(base, base + 64).where((c) => c == 's' || c == 'x').length;
    }

    final total = Game.fleetSizes.fold<int>(0, (a, b) => a + b);
    TextStyle st(double s, {FontWeight w = FontWeight.w600}) => TextStyle(color: Colors.white, fontSize: s, fontWeight: w);
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Text('🎯 Mar de ${g.nameOf(rival)}', style: st(17, w: FontWeight.w800)),
      const SizedBox(height: 8),
      _sea(rival, cell: 38, showShips: false, interactive: myTurn),
      if (!widget.preview) ...[
        const SizedBox(height: 16),
        Row(mainAxisSize: MainAxisSize.min, children: [
          _sea(me, cell: 17, showShips: true),
          const SizedBox(width: 16),
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('⚓ Tu flota', style: st(16, w: FontWeight.w800)),
            const SizedBox(height: 4),
            Text('Le pegaste: ${hits(rival)} de $total', style: st(13)),
            Text('Te pegaron: ${hits(me)} de $total', style: st(13)),
            if (widget.onShuffle != null && g.canShuffle(me)) ...[
              const SizedBox(height: 6),
              FilledButton.tonalIcon(
                onPressed: widget.onShuffle,
                icon: const Icon(Icons.shuffle_rounded, size: 20),
                label: const Text('Mover barcos'),
              ),
            ],
          ]),
        ]),
      ],
    ]);
  }

  // ---------------- ahorcado ----------------
  Widget _ahg() {
    if (g.board.isEmpty) {
      return Container(
        width: 340,
        padding: const EdgeInsets.all(28),
        decoration: _chalkboard(),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('🔤', style: TextStyle(fontSize: 54)),
          const SizedBox(height: 10),
          if (me == g.a && widget.onPickWord != null)
            FilledButton.icon(
              style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 16)),
              onPressed: widget.onPickWord,
              icon: const Icon(Icons.edit_rounded, size: 26),
              label: const Text('Elegir palabra', style: TextStyle(fontSize: 18)),
            )
          else
            Beat(child: Text('Esperando la palabra…', style: _chalk(18))),
        ]),
      );
    }
    final used = '${g.x['used'] ?? ''}';
    final guessing = _canPlay && me == g.b && !g.over && '${g.x['pend'] ?? ''}'.isEmpty;
    final word = '${g.sec ?? ''}';
    final lost = g.over && g.winner == g.a;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Container(
        width: 360,
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 18),
        decoration: _chalkboard(),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          TweenAnimationBuilder<double>(
            key: ValueKey('e${g.errors}'),
            tween: Tween(begin: 0, end: 1),
            duration: const Duration(milliseconds: 600),
            builder: (_, p, child) => CustomPaint(size: const Size(170, 150), painter: _Gallows(g.errors, p, lost: lost)),
          ),
          const SizedBox(height: 10),
          // cada palabra junta (no se corta entre renglones)
          Wrap(alignment: WrapAlignment.center, spacing: 18, runSpacing: 12, children: [
            for (final word in _words(g.board))
              Row(mainAxisSize: MainAxisSize.min, children: [
                for (final k in word)
                  Container(
                    width: 24,
                    margin: const EdgeInsets.symmetric(horizontal: 2.5),
                    padding: const EdgeInsets.only(bottom: 3),
                    decoration: BoxDecoration(border: Border(bottom: BorderSide(color: Colors.white.withValues(alpha: .85), width: 2.5))),
                    child: g.board[k].isEmpty
                        ? const SizedBox(height: 26)
                        : PopIn(
                            k: '$k${g.board[k]}',
                            child: Text(g.board[k],
                                textAlign: TextAlign.center,
                                style: _chalk(22).copyWith(color: lost && !used.contains(g.board[k]) ? const Color(0xFFFCA5A5) : Colors.white)),
                          ),
                  ),
              ]),
          ]),
          const SizedBox(height: 10),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            for (var k = 0; k < Game.maxErrors; k++)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: Icon(k < g.errors ? Icons.favorite_border_rounded : Icons.favorite_rounded,
                    size: 20, color: k < g.errors ? Colors.white38 : const Color(0xFFF87171)),
              ),
          ]),
          if (me == g.a && word.isNotEmpty && !g.over) ...[
            const SizedBox(height: 6),
            Text('Tu palabra: $word', style: _chalk(14).copyWith(color: Colors.white60)),
          ],
        ]),
      ),
      if (me == g.b && !widget.preview) ...[
        const SizedBox(height: 14),
        SizedBox(
          width: 360,
          child: Wrap(alignment: WrapAlignment.center, spacing: 5, runSpacing: 6, children: [
            for (final l in Game.letters.split(''))
              _Key(
                letter: l,
                state: !used.contains(l) ? 0 : (g.board.contains(l) ? 1 : 2),
                onTap: guessing && !used.contains(l) ? () => _move(l.codeUnitAt(0)) : null,
              ),
          ]),
        ),
      ],
    ]);
  }

  /// Posiciones de cada palabra (separadas por espacios).
  static List<List<int>> _words(List<String> board) {
    final out = <List<int>>[[]];
    for (var k = 0; k < board.length; k++) {
      if (board[k] == ' ') {
        out.add([]);
      } else {
        out.last.add(k);
      }
    }
    return out.where((w) => w.isNotEmpty).toList();
  }

  BoxDecoration _chalkboard() => BoxDecoration(
        gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF2F4F3E), Color(0xFF1B3327)]),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFF9A6B3E), width: 9),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: .5), blurRadius: 26, offset: const Offset(0, 12))],
      );

  TextStyle _chalk(double s) => TextStyle(
        color: Colors.white,
        fontSize: s,
        fontWeight: FontWeight.w800,
        letterSpacing: 1,
        shadows: [Shadow(color: Colors.white.withValues(alpha: .35), blurRadius: 4)],
      );
}

/// Tarjeta grande para elegir piedra, papel o tijera.
class _ChoiceCard extends StatefulWidget {
  final String emoji, label;
  final VoidCallback? onTap;
  const _ChoiceCard({required this.emoji, required this.label, this.onTap});

  @override
  State<_ChoiceCard> createState() => _ChoiceCardState();
}

class _ChoiceCardState extends State<_ChoiceCard> {
  bool _over = false;

  @override
  Widget build(BuildContext context) => MouseRegion(
        cursor: widget.onTap != null ? SystemMouseCursors.click : MouseCursor.defer,
        onEnter: (_) => setState(() => _over = true),
        onExit: (_) => setState(() => _over = false),
        child: GestureDetector(
          onTap: widget.onTap,
          child: AnimatedScale(
            scale: _over ? 1.1 : 1,
            duration: const Duration(milliseconds: 150),
            child: Container(
              width: 100,
              padding: const EdgeInsets.symmetric(vertical: 14),
              decoration: BoxDecoration(
                gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [
                  Colors.white.withValues(alpha: .30),
                  Colors.white.withValues(alpha: .08),
                ]),
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: Colors.white.withValues(alpha: _over ? .8 : .3), width: 2),
                boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: .3), blurRadius: 14, offset: const Offset(0, 6))],
              ),
              child: Column(children: [
                Text(widget.emoji, style: const TextStyle(fontSize: 50)),
                const SizedBox(height: 4),
                Text(widget.label, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
              ]),
            ),
          ),
        ),
      );
}

/// Tecla del ahorcado (0 libre, 1 acierto, 2 error).
class _Key extends StatelessWidget {
  final String letter;
  final int state;
  final VoidCallback? onTap;
  const _Key({required this.letter, required this.state, this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = switch (state) {
      1 => const [Color(0xFF4ADE80), Color(0xFF15803D)],
      2 => const [Color(0xFF7F1D1D), Color(0xFF450A0A)],
      _ => const [Color(0xFFFFF7E6), Color(0xFFE8D5B0)],
    };
    final key = Container(
      width: 36,
      height: 42,
      decoration: BoxDecoration(
        gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: colors),
        borderRadius: BorderRadius.circular(9),
        boxShadow: state == 0 ? [BoxShadow(color: Colors.black.withValues(alpha: .4), blurRadius: 0, offset: const Offset(0, 3))] : null,
      ),
      alignment: Alignment.center,
      child: Text(letter,
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w900,
            color: state == 0 ? const Color(0xFF3B2A14) : Colors.white.withValues(alpha: state == 2 ? .4 : 1),
          )),
    );
    return MouseRegion(
      cursor: onTap != null ? SystemMouseCursors.click : MouseCursor.defer,
      child: GestureDetector(onTap: onTap, child: state == 0 ? key : PopIn(k: '$letter$state', child: key)),
    );
  }
}

/// X u O de neón que se dibuja en [p] (0 a 1).
class _MarkPainter extends CustomPainter {
  final String mark;
  final double p;
  _MarkPainter(this.mark, this.p);

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    final c = size.center(Offset.zero);
    final r = s * .3;
    final w = max(3.0, s * .12);
    final rect = Rect.fromCircle(center: c, radius: r);
    final colors = mark == 'X' ? const [_pink, Color(0xFFFB7185)] : const [_cyan, Color(0xFF818CF8)];
    final glow = Paint()
      ..color = colors[0].withValues(alpha: .6)
      ..strokeWidth = w * 1.6
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, w * .7);
    final pen = Paint()
      ..shader = LinearGradient(colors: colors).createShader(rect)
      ..strokeWidth = w
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    if (mark == 'X') {
      final p1 = (p * 2).clamp(0.0, 1.0), p2 = ((p - .5) * 2).clamp(0.0, 1.0);
      final a1 = c + Offset(-r, -r), b1 = c + Offset(r, r);
      final a2 = c + Offset(r, -r), b2 = c + Offset(-r, r);
      for (final paint in [glow, pen]) {
        if (p1 > 0) canvas.drawLine(a1, Offset.lerp(a1, b1, p1)!, paint);
        if (p2 > 0) canvas.drawLine(a2, Offset.lerp(a2, b2, p2)!, paint);
      }
    } else {
      for (final paint in [glow, pen]) {
        canvas.drawArc(rect, -pi / 2, 2 * pi * p, false, paint);
      }
    }
  }

  @override
  bool shouldRepaint(_MarkPainter old) => old.p != p || old.mark != mark;
}

/// Raya brillante sobre las tres ganadoras.
class _LinePainter extends CustomPainter {
  final Offset a, b;
  final double p;
  _LinePainter(this.a, this.b, this.p);

  @override
  void paint(Canvas canvas, Size size) {
    final d = (b - a);
    final ext = d / d.distance * 30;
    final from = a - ext, to = Offset.lerp(a - ext, b + ext, p)!;
    canvas.drawLine(
        from,
        to,
        Paint()
          ..color = Colors.white.withValues(alpha: .7)
          ..strokeWidth = 16
          ..strokeCap = StrokeCap.round
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8));
    canvas.drawLine(
        from,
        to,
        Paint()
          ..color = Colors.white
          ..strokeWidth = 7
          ..strokeCap = StrokeCap.round);
  }

  @override
  bool shouldRepaint(_LinePainter old) => old.p != p;
}

/// Horca y muñeco a tiza. La parte nueva se dibuja de a poco ([p]).
class _Gallows extends CustomPainter {
  final int errors;
  final double p;
  final bool lost;
  _Gallows(this.errors, this.p, {this.lost = false});

  @override
  void paint(Canvas canvas, Size size) {
    final chalk = Paint()
      ..color = Colors.white.withValues(alpha: .88)
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    final dust = Paint()
      ..color = Colors.white.withValues(alpha: .25)
      ..strokeWidth = 9
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3);
    final body = Paint()
      ..color = lost ? const Color(0xFFFCA5A5) : const Color(0xFFFDE68A)
      ..strokeWidth = 4.5
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    final w = size.width, h = size.height;
    void line(Offset a, Offset b, Paint paint, [double q = 1]) {
      canvas.drawLine(a, Offset.lerp(a, b, q)!, paint);
    }

    for (final paint in [dust, chalk]) {
      line(Offset(10, h - 4), Offset(w * .6, h - 4), paint);
      line(Offset(w * .22, h - 4), Offset(w * .22, 8), paint);
      line(Offset(w * .22, 8), Offset(w * .7, 8), paint);
      line(Offset(w * .22, 34), Offset(w * .22 + 26, 8), paint);
      line(Offset(w * .7, 8), Offset(w * .7, 24), paint);
    }
    final cx = w * .7;
    final parts = <void Function(double)>[
      (q) => canvas.drawArc(Rect.fromCircle(center: Offset(cx, 38), radius: 14), -pi / 2, 2 * pi * q, false, body),
      (q) => line(Offset(cx, 52), Offset(cx, 98), body, q),
      (q) => line(Offset(cx, 62), Offset(cx - 20, 82), body, q),
      (q) => line(Offset(cx, 62), Offset(cx + 20, 82), body, q),
      (q) => line(Offset(cx, 98), Offset(cx - 17, 128), body, q),
      (q) => line(Offset(cx, 98), Offset(cx + 17, 128), body, q),
    ];
    for (var k = 0; k < errors && k < parts.length; k++) {
      parts[k](k == errors - 1 ? p : 1);
    }
    if (lost) {
      // carita triste
      final face = Paint()
        ..color = body.color
        ..strokeWidth = 2.5
        ..style = PaintingStyle.stroke;
      canvas.drawLine(Offset(cx - 7, 33), Offset(cx - 3, 37), face);
      canvas.drawLine(Offset(cx - 3, 33), Offset(cx - 7, 37), face);
      canvas.drawLine(Offset(cx + 3, 33), Offset(cx + 7, 37), face);
      canvas.drawLine(Offset(cx + 7, 33), Offset(cx + 3, 37), face);
    }
  }

  @override
  bool shouldRepaint(_Gallows old) => old.errors != errors || old.p != p || old.lost != lost;
}

/// Lugar de cada jugador arriba de la pantalla del juego.
class PlayerBadge extends StatelessWidget {
  final Game game;
  final String id;
  final bool me;
  const PlayerBadge({super.key, required this.game, required this.id, required this.me});

  @override
  Widget build(BuildContext context) {
    final active = gameActive(game, id);
    final won = game.winner == id;
    final name = me ? 'Vos' : game.nameOf(id);
    return Beat(
      on: active,
      scale: 1.05,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 250),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: active || won ? .2 : .08),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: won ? _yellow : Colors.white.withValues(alpha: active ? .9 : .2), width: active || won ? 2.5 : 1),
          boxShadow: active || won
              ? [BoxShadow(color: (won ? _yellow : Colors.white).withValues(alpha: .35), blurRadius: 18, spreadRadius: 1)]
              : null,
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (won) const Text('👑 ', style: TextStyle(fontSize: 18)),
          gameSymbol(game, id),
          const SizedBox(width: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 110),
            child: Text(name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15)),
          ),
        ]),
      ),
    );
  }
}

/// Color de acento por si algún widget lo necesita fuera del tablero.
Color gameAccent(String type) => (gameThemes[type] ?? [kAccent, kAccent, kAccent])[2];
