// Prueba de los juegos: turnos, ganadores, empates y jugadas inválidas.
import 'package:wifidrop/games.dart';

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

  print(ok ? 'JUEGOS: OK' : 'JUEGOS: FALLA');
  if (!ok) throw Exception('juegos');
}
