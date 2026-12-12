/// Juegos para el chat (ta-te-ti, cuatro en línea, piedra-papel-tijera).
/// El estado completo viaja en cada jugada; gana el que tenga el número de jugada más alto.
class Game {
  final String type; // 'ttt' | 'c4' | 'ppt'
  final String a, b; // ids: a empieza (ttt: X, c4: rojo)
  final String aName, bName;
  List<String> board; // ttt: 9 · c4: 42 (6 filas x 7) · ppt: [elección a, elección b]
  String turn; // id de quien juega (ttt/c4)
  int seq; // número de jugada
  String? winner; // id, 'empate' o null
  List<int> line; // casillas ganadoras (para resaltarlas)

  Game({
    required this.type,
    required this.a,
    required this.b,
    required this.aName,
    required this.bName,
    List<String>? board,
    String? turn,
    this.seq = 0,
    this.winner,
    List<int>? line,
  })  : board = board ?? List.filled(type == 'ttt' ? 9 : (type == 'c4' ? 42 : 2), ''),
        turn = turn ?? a,
        line = line ?? [];

  static const names = {'ttt': 'Ta-te-ti', 'c4': 'Cuatro en línea', 'ppt': 'Piedra, papel o tijera'};
  String get title => names[type] ?? 'Juego';
  bool get over => winner != null;
  String nameOf(String id) => id == a ? aName : bName;
  String mark(String id) => type == 'ttt' ? (id == a ? 'X' : 'O') : (id == a ? 'R' : 'A');

  Map<String, dynamic> toJson() => {
        'type': type,
        'a': a,
        'b': b,
        'an': aName,
        'bn': bName,
        'board': board,
        'turn': turn,
        'seq': seq,
        if (winner != null) 'winner': winner,
        if (line.isNotEmpty) 'line': line,
      };

  factory Game.fromJson(Map j) => Game(
        type: '${j['type']}',
        a: '${j['a']}',
        b: '${j['b']}',
        aName: '${j['an'] ?? ''}',
        bName: '${j['bn'] ?? ''}',
        board: [for (final x in (j['board'] as List)) '$x'],
        turn: '${j['turn']}',
        seq: (j['seq'] as num?)?.toInt() ?? 0,
        winner: j['winner'] as String?,
        line: [for (final x in (j['line'] as List? ?? const [])) (x as num).toInt()],
      );

  /// Nueva partida con los mismos jugadores (empieza el que no empezó antes).
  Game rematch() => Game(type: type, a: b, b: a, aName: bName, bName: aName);

  /// Jugada de [player]. Devuelve false si no vale (no es su turno, casilla ocupada, etc.).
  bool play(String player, int cell) {
    if (over) return false;
    switch (type) {
      case 'ttt':
        if (player != turn || cell < 0 || cell > 8 || board[cell].isNotEmpty) return false;
        board[cell] = mark(player);
        _checkTtt();
      case 'c4':
        if (player != turn || cell < 0 || cell > 6) return false;
        // cae hasta la fila libre más baja de la columna
        var row = -1;
        for (var r = 5; r >= 0; r--) {
          if (board[r * 7 + cell].isEmpty) {
            row = r;
            break;
          }
        }
        if (row < 0) return false;
        board[row * 7 + cell] = mark(player);
        _checkC4();
      case 'ppt':
        // cell: 0 piedra, 1 papel, 2 tijera
        final i = player == a ? 0 : 1;
        if (cell < 0 || cell > 2 || board[i].isNotEmpty) return false;
        board[i] = ['piedra', 'papel', 'tijera'][cell];
        _checkPpt();
      default:
        return false;
    }
    if (!over) turn = turn == a ? b : a;
    seq++;
    return true;
  }

  void _checkTtt() {
    const lines = [
      [0, 1, 2], [3, 4, 5], [6, 7, 8], [0, 3, 6], [1, 4, 7], [2, 5, 8], [0, 4, 8], [2, 4, 6],
    ];
    for (final l in lines) {
      final v = board[l[0]];
      if (v.isNotEmpty && v == board[l[1]] && v == board[l[2]]) {
        winner = v == 'X' ? a : b;
        line = l;
        return;
      }
    }
    if (board.every((c) => c.isNotEmpty)) winner = 'empate';
  }

  void _checkC4() {
    const dirs = [(0, 1), (1, 0), (1, 1), (1, -1)];
    for (var r = 0; r < 6; r++) {
      for (var c = 0; c < 7; c++) {
        final v = board[r * 7 + c];
        if (v.isEmpty) continue;
        for (final (dr, dc) in dirs) {
          final cells = <int>[];
          for (var k = 0; k < 4; k++) {
            final rr = r + dr * k, cc = c + dc * k;
            if (rr < 0 || rr > 5 || cc < 0 || cc > 6 || board[rr * 7 + cc] != v) break;
            cells.add(rr * 7 + cc);
          }
          if (cells.length == 4) {
            winner = v == 'R' ? a : b;
            line = cells;
            return;
          }
        }
      }
    }
    if (board.every((c) => c.isNotEmpty)) winner = 'empate';
  }

  void _checkPpt() {
    final x = board[0], y = board[1];
    if (x.isEmpty || y.isEmpty) return;
    if (x == y) {
      winner = 'empate';
      return;
    }
    const beats = {'piedra': 'tijera', 'papel': 'piedra', 'tijera': 'papel'};
    winner = beats[x] == y ? a : b;
  }

  /// Combina con lo que llegó del otro equipo (piedra-papel-tijera: los dos eligen a la vez).
  void mergeFrom(Game other) {
    if (type != 'ppt') return;
    for (var i = 0; i < 2; i++) {
      if (board[i].isEmpty && other.board[i].isNotEmpty) board[i] = other.board[i];
    }
    _checkPpt();
    seq = (seq > other.seq ? seq : other.seq) + 1;
  }

  /// En piedra-papel-tijera, lo que eligió el otro no se muestra hasta que eligieron los dos.
  bool hidden(int i) => type == 'ppt' && !over && board[i].isNotEmpty;
}
