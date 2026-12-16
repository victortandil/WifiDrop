import 'dart:math';

/// Juegos para el chat (ta-te-ti, cuatro en línea, piedra-papel-tijera, damas,
/// batalla naval y ahorcado).
/// El estado completo viaja en cada jugada; gana el que tenga el número de jugada más alto.
/// Lo secreto (la flota propia, la palabra del ahorcado) queda en [sec] y nunca se manda:
/// el equipo dueño del secreto contesta solo cada disparo o letra ([resolve]).
class Game {
  final String type; // 'ttt' | 'c4' | 'ppt' | 'dam' | 'bn' | 'ahg'
  final String a, b; // ids: a empieza (ttt: X, c4: rojo)
  final String aName, bName;
  List<String> board; // ttt: 9 · c4: 42 (6 filas x 7) · ppt: [elección a, elección b]
  String turn; // id de quien juega (ttt/c4)
  int seq; // número de jugada
  String? winner; // id, 'empate' o null
  List<int> line; // casillas ganadoras (para resaltarlas)
  Map<String, dynamic> x; // datos propios de cada juego (damas: pieza que sigue comiendo; ahorcado: letras)
  dynamic sec; // secreto local: flota (batalla naval) o palabra (ahorcado). No viaja.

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
    Map<String, dynamic>? x,
    this.sec,
  })  : board = board ?? _initial(type),
        turn = turn ?? (type == 'ahg' ? b : a),
        line = line ?? [],
        x = x ?? {};

  static List<String> _initial(String type) {
    switch (type) {
      case 'ttt':
        return List.filled(9, '');
      case 'c4':
        return List.filled(42, '');
      case 'dam':
        // b arriba (filas 0-2), a abajo (filas 5-7), sólo en casillas oscuras
        return [
          for (var i = 0; i < 64; i++)
            ((i ~/ 8) + (i % 8)).isOdd ? ((i ~/ 8) < 3 ? 'b' : ((i ~/ 8) > 4 ? 'a' : '')) : ''
        ];
      case 'bn':
        return List.filled(128, ''); // 0-63 disparos al mar de a · 64-127 al mar de b
      case 'ahg':
        return []; // letras de la palabra a medida que se descubren
      case 'tet':
      case 'pac':
      case 'tut':
      case 'quiz':
      case 'chess':
      case 'dam4':
      case 'mines':
      case 'poker':
      case 'escoba':
      case 'truco':
      case 'conga':
      case 'doble':
      case 'generala':
      case 'tactica':
      case 'soli':
      case 'sort':
      case 'gems':
      case 'lin4':
      case 'tank':
      case 'bomb':
      case 'ship':
      case 'race':
      case 'climb':
      case 'circus':
      case 'moto':
        return []; // se juega en vivo; acá queda sólo el resultado
      default:
        return List.filled(2, '');
    }
  }

  static const names = {
    'ttt': 'Ta-te-ti',
    'c4': 'Cuatro en línea',
    'ppt': 'Piedra, papel o tijera',
    'dam': 'Damas',
    'bn': 'Batalla naval',
    'ahg': 'Ahorcado',
    'tet': 'Tetris',
    'pac': 'Mordisco',
    'tut': 'Tutti Frutti',
    'quiz': 'Sabelotodo',
    'chess': 'Ajedrez',
    'dam4': 'Damas',
    'lin4': 'Cuatro en línea',
    'mines': 'Buscaminas',
    'sort': 'La Góndola',
    'gems': 'Diamantes',
    'soli': 'Solitario',
    'poker': 'Póker',
    'escoba': 'Escoba de 15',
    'truco': 'Truco',
    'conga': 'La Conga',
    'doble': 'Doble Cara',
    'generala': 'Generala',
    'tactica': 'Táctica Global',
    'tank': 'Tanques',
    'bomb': 'Bombas',
    'ship': 'Naves',
    'race': 'Carrera',
    'climb': 'Escaladores',
    'circus': 'Circo',
    'moto': 'Motos',
  };
  static const maxErrors = 6;
  static const fleetSizes = [4, 3, 3, 2, 2];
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
        if (x.isNotEmpty) 'x': x,
        if (sec != null) 'sec': sec,
      };

  /// Lo que se manda al otro equipo: todo menos el secreto.
  static Map<String, dynamic> wire(Map<String, dynamic> j) => Map.of(j)..remove('sec');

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
        x: Map<String, dynamic>.from(j['x'] as Map? ?? const {}),
        sec: j['sec'],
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
      case 'dam':
        if (!_playDamas(player, cell)) return false;
        seq++;
        return true;
      case 'bn':
        // disparo al mar del otro; el otro equipo contesta solo si fue agua o tocado
        final base = player == a ? 64 : 0;
        if (player != turn || cell < 0 || cell > 63 || board[base + cell].isNotEmpty || board.contains('?')) return false;
        board[base + cell] = '?';
        turn = other(player);
        seq++;
        return true;
      case 'ahg':
        // cell: código de la letra
        final l = String.fromCharCode(cell);
        final used = '${x['used'] ?? ''}';
        if (player != b || turn != b || board.isEmpty || used.contains(l) || '${x['pend'] ?? ''}'.isNotEmpty) return false;
        if (!_letters.contains(l)) return false;
        x['used'] = used + l;
        x['pend'] = l;
        turn = a;
        seq++;
        return true;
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

  String other(String id) => id == a ? b : a;

  /// Juego en vivo terminado: [win] es el id del ganador o 'empate'.
  void finishLive(String win, Map<String, int> scores) {
    if (over) return;
    winner = win;
    x['pts'] = scores;
    seq++;
  }

  /// Tetris: terminó porque [loser] llegó arriba. Guarda los puntos de los dos.
  void finishTetris(String loser, Map<String, int> scores) {
    if (over) return;
    winner = other(loser);
    x['pts'] = scores;
    seq++;
  }

  // ---------------- damas ----------------
  // Reglas: los peones avanzan en diagonal y comen sólo hacia adelante; la dama (al coronar)
  // se mueve y come a cualquier distancia en diagonal. Comer es obligatorio y se sigue
  // comiendo con la misma pieza mientras se pueda. Pierde quien no tiene piezas ni jugadas.

  static bool _mineDam(String v, String who) => v.toLowerCase() == who;
  String _side(String player) => player == a ? 'a' : 'b';

  /// Jugadas válidas de [player]: (desde, hasta, comida o -1).
  List<(int, int, int)> damMoves(String player) {
    final side = _side(player);
    final lock = (x['lock'] as num?)?.toInt() ?? -1;
    final caps = <(int, int, int)>[], moves = <(int, int, int)>[];
    for (var i = 0; i < 64; i++) {
      final v = board[i];
      if (v.isEmpty || !_mineDam(v, side)) continue;
      if (lock >= 0 && i != lock) continue;
      final king = v == v.toUpperCase();
      final fwd = side == 'a' ? -1 : 1;
      final r = i ~/ 8, c = i % 8;
      for (final (dr, dc) in [(-1, -1), (-1, 1), (1, -1), (1, 1)]) {
        if (king) {
          var rr = r + dr, cc = c + dc;
          while (_in(rr, cc) && board[rr * 8 + cc].isEmpty) {
            moves.add((i, rr * 8 + cc, -1));
            rr += dr;
            cc += dc;
          }
          if (_in(rr, cc) && !_mineDam(board[rr * 8 + cc], side)) {
            final cap = rr * 8 + cc;
            var lr = rr + dr, lc = cc + dc;
            while (_in(lr, lc) && board[lr * 8 + lc].isEmpty) {
              caps.add((i, lr * 8 + lc, cap));
              lr += dr;
              lc += dc;
            }
          }
        } else {
          if (dr != fwd) continue;
          final rr = r + dr, cc = c + dc;
          if (!_in(rr, cc)) continue;
          final t = board[rr * 8 + cc];
          if (t.isEmpty) {
            moves.add((i, rr * 8 + cc, -1));
          } else if (!_mineDam(t, side)) {
            final lr = rr + dr, lc = cc + dc;
            if (_in(lr, lc) && board[lr * 8 + lc].isEmpty) caps.add((i, lr * 8 + lc, rr * 8 + cc));
          }
        }
      }
    }
    if (caps.isNotEmpty || lock >= 0) return caps;
    return moves;
  }

  static bool _in(int r, int c) => r >= 0 && r < 8 && c >= 0 && c < 8;

  bool _playDamas(String player, int code) {
    if (player != turn) return false;
    final from = code ~/ 64, to = code % 64;
    final mv = damMoves(player).where((m) => m.$1 == from && m.$2 == to).firstOrNull;
    if (mv == null) return false;
    final side = _side(player);
    var piece = board[from];
    board[from] = '';
    if (mv.$3 >= 0) board[mv.$3] = '';
    var crowned = false;
    if (piece == side && (to ~/ 8) == (side == 'a' ? 0 : 7)) {
      piece = side.toUpperCase();
      crowned = true;
    }
    board[to] = piece;
    line = [from, to];
    if (mv.$3 >= 0 && !crowned) {
      // ¿puede seguir comiendo con la misma pieza?
      x['lock'] = to;
      if (damMoves(player).isNotEmpty) return true;
    }
    x.remove('lock');
    turn = other(player);
    if (damMoves(turn).isEmpty) winner = player;
    return true;
  }

  // ---------------- batalla naval ----------------

  /// Flota al azar en un mar de 8×8 (barcos rectos que no se tocan).
  static List<List<int>> randomFleet([Random? rnd]) {
    final r = rnd ?? Random();
    while (true) {
      final taken = <int>{};
      final fleet = <List<int>>[];
      var ok = true;
      for (final size in fleetSizes) {
        var placed = false;
        for (var tries = 0; tries < 200 && !placed; tries++) {
          final horiz = r.nextBool();
          final row = r.nextInt(horiz ? 8 : 9 - size), col = r.nextInt(horiz ? 9 - size : 8);
          final cells = [for (var k = 0; k < size; k++) horiz ? row * 8 + col + k : (row + k) * 8 + col];
          bool near(int cell) {
            for (var dr = -1; dr <= 1; dr++) {
              for (var dc = -1; dc <= 1; dc++) {
                final rr = cell ~/ 8 + dr, cc = cell % 8 + dc;
                if (_in(rr, cc) && taken.contains(rr * 8 + cc)) return true;
              }
            }
            return false;
          }

          if (cells.any(near)) continue;
          taken.addAll(cells);
          fleet.add(cells);
          placed = true;
        }
        if (!placed) {
          ok = false;
          break;
        }
      }
      if (ok) return fleet;
    }
  }

  List<List<int>> get fleet => [
        for (final s in (sec as List? ?? const [])) [for (final c in s as List) (c as num).toInt()]
      ];

  /// Casillas del mar de [id] dentro de [board].
  int seaBase(String id) => id == a ? 0 : 64;

  // ---------------- ahorcado ----------------

  static const _letters = 'ABCDEFGHIJKLMNÑOPQRSTUVWXYZ';
  static String get letters => _letters;

  /// Palabra en mayúsculas, sin tildes (la Ñ queda). Null si no sirve.
  static String? normalizeWord(String w) {
    const map = {'Á': 'A', 'É': 'E', 'Í': 'I', 'Ó': 'O', 'Ú': 'U', 'Ü': 'U'};
    final up = w.trim().toUpperCase().replaceAll(RegExp(r'\s+'), ' ');
    final out = StringBuffer();
    for (final ch in up.split('')) {
      final c = map[ch] ?? ch;
      if (c != ' ' && !_letters.contains(c)) return null;
      out.write(c);
    }
    final s = out.toString();
    final n = s.replaceAll(' ', '').length;
    return n >= 2 && s.length <= 30 ? s : null;
  }

  static const randomWords = [
    'MATE', 'ASADO', 'EMPANADA', 'GUITARRA', 'MONTAÑA', 'BICICLETA', 'MARIPOSA', 'CHOCOLATE',
    'COMPUTADORA', 'TELEFONO', 'ELEFANTE', 'JIRAFA', 'PINGUINO', 'CANGURO', 'TORMENTA', 'ARCOIRIS',
    'VOLCAN', 'GLACIAR', 'CASCADA', 'DESIERTO', 'BIBLIOTECA', 'HOSPITAL', 'AEROPUERTO', 'ESTACION',
    'MEDIALUNA', 'ALFAJOR', 'DULCE DE LECHE', 'PIZZA', 'MILANESA', 'FUTBOL', 'TANGO', 'BANDONEON',
    'ASTRONAUTA', 'PLANETA', 'GALAXIA', 'TELESCOPIO', 'DINOSAURIO', 'PIRATA', 'TESORO', 'CASTILLO',
    'DRAGON', 'MAGO', 'ESPEJO', 'PARAGUAS', 'ZAPATILLA', 'SOMBRERO', 'BUFANDA', 'CUMPLEAÑOS',
    'VACACIONES', 'CARPINCHO', 'HORNERO', 'OMBU', 'PATAGONIA', 'CATARATAS', 'GAUCHO', 'TERMO',
    'NARANJA', 'FRUTILLA', 'DURAZNO', 'SANDIA', 'ZANAHORIA', 'CEBOLLA', 'MAPACHE', 'TORTUGA',
  ];

  /// El que eligió la palabra la guarda (sólo en su equipo) y arranca la partida.
  void setWord(String word) {
    sec = word;
    board = [for (final ch in word.split('')) ch == ' ' ? ' ' : ''];
    turn = b;
    seq++;
  }

  int get errors => (x['err'] as num?)?.toInt() ?? 0;

  // ---------------- respuestas automáticas ----------------

  /// Si hay algo esperando la respuesta de [me] (disparo a mi flota, letra a mi palabra),
  /// lo contesta con el secreto local. Devuelve true si cambió algo (hay que mandarlo).
  bool resolve(String me) {
    if (over) return false;
    if (type == 'bn' && sec != null) {
      final base = seaBase(me);
      final i = board.indexOf('?', base);
      if (i < 0 || i >= base + 64) return false;
      final cell = i - base;
      final ship = fleet.where((s) => s.contains(cell)).firstOrNull;
      final shooter = other(me);
      if (ship == null) {
        board[i] = 'o'; // agua: me toca a mí
        turn = me;
      } else {
        board[i] = 'x'; // tocado: vuelve a tirar
        if (ship.every((c) => board[base + c] != '' && board[base + c] != 'o')) {
          for (final c in ship) {
            board[base + c] = 's'; // hundido
          }
        }
        turn = shooter;
        if (fleet.every((s) => s.every((c) => board[base + c] == 's'))) {
          winner = shooter;
          x['fleet_${me == a ? 'a' : 'b'}'] = fleet; // al terminar se muestra la flota
        }
      }
      seq++;
      return true;
    }
    if (type == 'ahg' && me == a && sec != null) {
      final l = '${x['pend'] ?? ''}';
      if (l.isEmpty) return false;
      final word = '$sec';
      x.remove('pend');
      if (word.contains(l)) {
        for (var k = 0; k < word.length; k++) {
          if (word[k] == l) board[k] = l;
        }
      } else {
        x['err'] = errors + 1;
      }
      if (!board.contains('')) {
        winner = b;
      } else if (errors >= maxErrors) {
        winner = a;
        board = word.split('');
      }
      turn = b;
      seq++;
      return true;
    }
    return false;
  }

  /// Prepara lo secreto propio si falta (flota nueva en batalla naval).
  bool ensureSecret() {
    if (type == 'bn' && sec == null) {
      sec = randomFleet();
      return true;
    }
    return false;
  }

  /// Batalla naval: todavía se pueden reubicar los barcos (nadie disparó a mi mar).
  bool canShuffle(String me) {
    if (type != 'bn' || over) return false;
    final base = seaBase(me);
    return board.sublist(base, base + 64).every((c) => c.isEmpty);
  }

  /// En piedra-papel-tijera, lo que eligió el otro no se muestra hasta que eligieron los dos.
  bool hidden(int i) => type == 'ppt' && !over && board[i].isNotEmpty;
}
