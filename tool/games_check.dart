// Prueba de los juegos: turnos, ganadores, empates y jugadas inválidas.
import 'package:wifidrop/games.dart';
import 'package:wifidrop/tetris.dart';

void main() {
  var ok = true;
  void expect(String what, bool cond) {
    print('${cond ? 'OK   ' : 'FALLA'} $what');
    if (!cond) ok = false;
  }

  var g = Game(type: 'ttt', a: 'A', b: 'B', aName: 'Ana', bName: 'Beto');
  expect('ta-te-ti: empieza A', g.turn == 'A');
  expect('ta-te-ti: B no puede jugar fuera de turno', !g.play('B', 0));
  for (final (p, c) in [('A', 0), ('B', 3), ('A', 1), ('B', 4), ('A', 2)]) {
    g.play(p, c);
  }
  expect('ta-te-ti: gana A con la fila de arriba', g.winner == 'A' && g.line.join(',') == '0,1,2');
  expect('ta-te-ti: terminado no acepta más jugadas', !g.play('B', 8));
  g = Game(type: 'ttt', a: 'A', b: 'B', aName: '', bName: '');
  for (final (p, c) in [('A', 0), ('B', 1), ('A', 2), ('B', 4), ('A', 3), ('B', 5), ('A', 7), ('B', 6), ('A', 8)]) {
    g.play(p, c);
  }
  expect('ta-te-ti: empate', g.winner == 'empate');
  expect('ta-te-ti: viaja y vuelve igual', Game.fromJson(g.toJson()).board.join() == g.board.join());

  var c = Game(type: 'c4', a: 'A', b: 'B', aName: '', bName: '');
  for (final (p, col) in [('A', 0), ('B', 1), ('A', 0), ('B', 1), ('A', 0), ('B', 1), ('A', 0)]) {
    c.play(p, col);
  }
  expect('cuatro en línea: gana A en vertical', c.winner == 'A' && c.line.length == 4);
  c = Game(type: 'c4', a: 'A', b: 'B', aName: '', bName: '');
  for (final (p, col) in [('A', 0), ('B', 0), ('A', 1), ('B', 1), ('A', 2), ('B', 2), ('A', 3)]) {
    c.play(p, col);
  }
  expect('cuatro en línea: gana A en horizontal', c.winner == 'A');
  c = Game(type: 'c4', a: 'A', b: 'B', aName: '', bName: '');
  var full = true;
  for (var i = 0; i < 6; i++) {
    full = c.play(c.turn, 0) && full;
  }
  expect('cuatro en línea: columna llena no acepta más', !c.play(c.turn, 0) && full);

  final p = Game(type: 'ppt', a: 'A', b: 'B', aName: '', bName: '');
  p.play('A', 0); // piedra
  expect('piedra-papel-tijera: no se ve hasta que eligen los dos', p.hidden(0) && p.winner == null);
  p.play('B', 2); // tijera
  expect('piedra-papel-tijera: piedra gana a tijera', p.winner == 'A');
  final r = p.rematch();
  expect('revancha: empieza el otro y tablero limpio', r.a == 'B' && r.board.every((x) => x.isEmpty));

  // ---------- damas ----------
  var d = Game(type: 'dam', a: 'A', b: 'B', aName: '', bName: '');
  expect('damas: 12 fichas por lado', d.board.where((x) => x == 'a').length == 12 && d.board.where((x) => x == 'b').length == 12);
  expect('damas: empieza A con 7 jugadas', d.turn == 'A' && d.damMoves('A').length == 7);
  final back = Game(type: 'dam', a: 'A', b: 'B', aName: '', bName: '', board: List.filled(64, ''))
    ..board[37] = 'a'
    ..board[1] = 'b';
  expect('damas: el peón no va hacia atrás', !back.play('A', 37 * 64 + 46) && back.play('A', 37 * 64 + 28));
  // tablero armado a mano (casillas oscuras): A en 37 y B en 28 y 12 → come dos y corona
  d = Game(type: 'dam', a: 'A', b: 'B', aName: '', bName: '', board: List.filled(64, ''));
  d.board[37] = 'a';
  d.board[28] = 'b';
  d.board[12] = 'b';
  d.board[57] = 'a'; // otra ficha propia que podría moverse sin comer
  final ms = d.damMoves('A');
  expect('damas: comer es obligatorio', ms.isNotEmpty && ms.every((m) => m.$3 >= 0));
  expect('damas: come y salta', d.play('A', 37 * 64 + 19) && d.board[28].isEmpty && d.board[19] == 'a');
  expect('damas: sigue comiendo con la misma ficha', d.turn == 'A' && (d.x['lock'] as int) == 19);
  expect('damas: con la otra no puede', !d.play('A', 57 * 64 + 48));
  expect('damas: segunda comida', d.play('A', 19 * 64 + 5) && d.board[12].isEmpty);
  expect('damas: corona al llegar arriba', d.board[5] == 'A');
  expect('damas: B sin fichas → gana A', d.winner == 'A');
  // dama voladora
  d = Game(type: 'dam', a: 'A', b: 'B', aName: '', bName: '', board: List.filled(64, ''));
  d.board[62] = 'A';
  d.board[35] = 'b';
  d.board[1] = 'b';
  expect('damas: la dama come de lejos', d.damMoves('A').any((m) => m.$1 == 62 && m.$3 == 35 && m.$2 == 26));
  expect('damas: viaja y vuelve igual', Game.fromJson(d.toJson()).board.join(',') == d.board.join(','));

  // ---------- batalla naval ----------
  final fl = Game.randomFleet();
  final cells = fl.expand((s) => s).toList();
  expect('naval: flota de 5 barcos sin superponerse', fl.length == 5 && cells.toSet().length == 14);
  final ga = Game(type: 'bn', a: 'A', b: 'B', aName: '', bName: '', sec: [[0, 1], [10, 11, 12]]);
  final gb = Game.fromJson(Game.wire(ga.toJson()))..sec = [[63, 62]];
  expect('naval: la flota no viaja', !Game.wire(ga.toJson()).containsKey('sec'));
  expect('naval: dispara A', ga.play('A', 63) && !ga.play('A', 5));
  var atB = Game.fromJson(Game.wire(ga.toJson()))..sec = gb.sec;
  expect('naval: B contesta solo (tocado) y A vuelve a tirar', atB.resolve('B') && atB.board[64 + 63] == 'x' && atB.turn == 'A');
  var atA = Game.fromJson(Game.wire(atB.toJson()))..sec = ga.sec;
  atA.play('A', 62);
  atB = Game.fromJson(Game.wire(atA.toJson()))..sec = gb.sec;
  atB.resolve('B');
  expect('naval: hundido y gana A', atB.board[127] == 's' && atB.board[126] == 's' && atB.winner == 'A');
  final w = Game(type: 'bn', a: 'A', b: 'B', aName: '', bName: '');
  w.play('A', 7);
  final wb = Game.fromJson(w.toJson())..sec = [[0, 1]];
  wb.resolve('B');
  expect('naval: agua → le toca a B', wb.board[64 + 7] == 'o' && wb.turn == 'B');

  // ---------- ahorcado ----------
  expect('ahorcado: normaliza tildes y deja la ñ', Game.normalizeWord(' Pingüino ñandú ') == 'PINGUINO ÑANDU');
  expect('ahorcado: rechaza números', Game.normalizeWord('abc1') == null);
  final h = Game(type: 'ahg', a: 'A', b: 'B', aName: '', bName: '')..setWord('OSO');
  final hb = Game.fromJson(Game.wire(h.toJson()));
  expect('ahorcado: la palabra no viaja', hb.sec == null && hb.board.length == 3);
  expect('ahorcado: A no adivina', !hb.play('A', 'O'.codeUnitAt(0)));
  expect('ahorcado: B elige letra', hb.play('B', 'O'.codeUnitAt(0)) && !hb.play('B', 'S'.codeUnitAt(0)));
  var ha = Game.fromJson(Game.wire(hb.toJson()))..sec = 'OSO';
  expect('ahorcado: A contesta solo', ha.resolve('A') && ha.board.join(',') == 'O,,O' && ha.turn == 'B');
  ha.play('B', 'S'.codeUnitAt(0));
  ha.resolve('A');
  expect('ahorcado: B adivina y gana', ha.winner == 'B');
  final hl = Game(type: 'ahg', a: 'A', b: 'B', aName: '', bName: '')..setWord('SOL');
  for (final l in 'QWERTY'.split('')) {
    hl.play('B', l.codeUnitAt(0));
    hl.resolve('A');
  }
  expect('ahorcado: 6 errores → gana A y se ve la palabra', hl.winner == 'A' && hl.board.join() == 'SOL');

  // ---------- tetris ----------
  var tt = Tetris(seed: 1);
  expect('tetris: arranca con pieza y 5 próximas', !tt.over && tt.next.length == 5);
  var moves = 0;
  while (tt.move(-1)) {
    moves++;
  }
  expect('tetris: no se sale por la izquierda', moves <= 3 && tt.current.every((c) => c.$1 >= 0));
  tt = Tetris(seed: 2);
  tt.piece = 'I';
  tt.rot = 0;
  tt.px = 3;
  tt.py = -1;
  for (var x = 0; x < 10; x++) {
    if (x < 3 || x > 6) tt.cells[19 * 10 + x] = 'G';
  }
  tt.hardDrop();
  expect('tetris: la I acostada cae al fondo y borra la línea', tt.lines == 1 && tt.cells.sublist(190).every((c) => c.isEmpty));
  tt = Tetris(seed: 3);
  for (var y = 16; y < 20; y++) {
    for (var x = 0; x < 9; x++) {
      tt.cells[y * 10 + x] = 'G';
    }
  }
  tt.piece = 'I';
  tt.rot = 1;
  tt.px = 7;
  tt.py = 0;
  tt.hardDrop();
  expect('tetris: TETRIS (4 líneas) manda 4 de basura', tt.lines == 4 && tt.lastSent == 4 && tt.garbageSent == 4);
  tt = Tetris(seed: 5);
  tt.pendingGarbage = 2;
  tt.hardDrop();
  final bottom = tt.cells.sublist(180);
  expect('tetris: la basura sube desde abajo con un agujero por fila', bottom.where((c) => c == 'G').length == 18);
  tt = Tetris(seed: 6);
  tt.pendingGarbage = 3;
  for (var x = 0; x < 10; x++) {
    if (x != 4) tt.cells[19 * 10 + x] = 'G';
    if (x != 4) tt.cells[18 * 10 + x] = 'G';
  }
  tt.piece = 'I';
  tt.rot = 1;
  tt.px = 2;
  tt.py = 0;
  tt.hardDrop();
  expect('tetris: hacer líneas descuenta la basura que venía', tt.pendingGarbage == 2 && tt.garbageSent == 0);
  tt = Tetris(seed: 7);
  for (var i = 0; i < 40; i++) {
    if (i % 10 != 9) tt.cells[i] = 'G'; // filas de arriba casi llenas (con hueco: no se borran)
  }
  tt.hardDrop();
  expect('tetris: lleno hasta arriba → perdió', tt.over);
  tt = Tetris(seed: 8);
  tt.piece = 'T';
  tt.rot = 0;
  tt.px = 8; // contra la pared derecha
  expect('tetris: gira contra la pared corriéndose', tt.rotate() || tt.rotate());
  expect('tetris: guardar cambia la pieza una vez por turno', tt.holdPiece() && !tt.holdPiece());
  expect('tetris: foto de 200 casillas', tt.snapshot().length == 200);

  print(ok ? 'JUEGOS: OK' : 'JUEGOS: FALLA');
  if (!ok) throw Exception('juegos');
}
