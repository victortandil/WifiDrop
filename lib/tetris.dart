import 'dart:math';

/// Tetris (lógica pura, sin pantalla): tablero 10×20, bolsa de 7 piezas, giro con
/// "patadas" contra la pared, pieza guardada, sombra, niveles y líneas de basura
/// para el modo de a dos.
class Tetris {
  static const w = 10, h = 20;

  /// Formas en sus 4 giros (celdas x,y dentro de una caja 4×4).
  static const _shapes = <String, List<List<(int, int)>>>{
    'I': [
      [(0, 1), (1, 1), (2, 1), (3, 1)],
      [(2, 0), (2, 1), (2, 2), (2, 3)],
      [(0, 2), (1, 2), (2, 2), (3, 2)],
      [(1, 0), (1, 1), (1, 2), (1, 3)],
    ],
    'O': [
      [(1, 0), (2, 0), (1, 1), (2, 1)],
      [(1, 0), (2, 0), (1, 1), (2, 1)],
      [(1, 0), (2, 0), (1, 1), (2, 1)],
      [(1, 0), (2, 0), (1, 1), (2, 1)],
    ],
    'T': [
      [(1, 0), (0, 1), (1, 1), (2, 1)],
      [(1, 0), (1, 1), (2, 1), (1, 2)],
      [(0, 1), (1, 1), (2, 1), (1, 2)],
      [(1, 0), (0, 1), (1, 1), (1, 2)],
    ],
    'S': [
      [(1, 0), (2, 0), (0, 1), (1, 1)],
      [(1, 0), (1, 1), (2, 1), (2, 2)],
      [(1, 1), (2, 1), (0, 2), (1, 2)],
      [(0, 0), (0, 1), (1, 1), (1, 2)],
    ],
    'Z': [
      [(0, 0), (1, 0), (1, 1), (2, 1)],
      [(2, 0), (1, 1), (2, 1), (1, 2)],
      [(0, 1), (1, 1), (1, 2), (2, 2)],
      [(1, 0), (0, 1), (1, 1), (0, 2)],
    ],
    'J': [
      [(0, 0), (0, 1), (1, 1), (2, 1)],
      [(1, 0), (2, 0), (1, 1), (1, 2)],
      [(0, 1), (1, 1), (2, 1), (2, 2)],
      [(1, 0), (1, 1), (0, 2), (1, 2)],
    ],
    'L': [
      [(2, 0), (0, 1), (1, 1), (2, 1)],
      [(1, 0), (1, 1), (1, 2), (2, 2)],
      [(0, 1), (1, 1), (2, 1), (0, 2)],
      [(0, 0), (1, 0), (1, 1), (1, 2)],
    ],
  };
  static const kinds = ['I', 'O', 'T', 'S', 'Z', 'J', 'L'];

  /// Tablero: '' vacío, una letra de pieza, o 'G' (basura).
  final List<String> cells = List.filled(w * h, '', growable: true);
  final Random _rnd;
  final List<String> _bag = [];
  final List<String> next = [];

  String piece = 'T';
  int rot = 0, px = 3, py = 0;
  String? hold;
  bool _held = false;
  bool over = false;

  int score = 0, lines = 0;
  int get level => lines ~/ 10 + 1;

  /// Basura que llega del otro y entra al apoyar la próxima pieza.
  int pendingGarbage = 0;

  /// Total de líneas de basura mandadas (para no perder ninguna si se cae un paquete).
  int garbageSent = 0;

  /// Filas que se borraron en la última jugada (para el destello).
  List<int> lastCleared = [];
  int combo = -1;

  Tetris({int? seed}) : _rnd = Random(seed) {
    _fill();
    _spawn();
  }

  void _fill() {
    while (next.length < 5) {
      if (_bag.isEmpty) _bag.addAll(List.of(kinds)..shuffle(_rnd));
      next.add(_bag.removeLast());
    }
  }

  List<(int, int)> cellsOf(String k, int r, int x, int y) => [for (final (cx, cy) in _shapes[k]![r % 4]) (x + cx, y + cy)];

  List<(int, int)> get current => cellsOf(piece, rot, px, py);

  bool _fits(String k, int r, int x, int y) {
    for (final (cx, cy) in cellsOf(k, r, x, y)) {
      if (cx < 0 || cx >= w || cy >= h) return false;
      if (cy >= 0 && cells[cy * w + cx].isNotEmpty) return false;
    }
    return true;
  }

  void _spawn([String? k]) {
    piece = k ?? next.removeAt(0);
    _fill();
    rot = 0;
    px = 3;
    py = piece == 'I' ? -1 : 0;
    if (!_fits(piece, rot, px, py)) over = true;
  }

  bool move(int dx) {
    if (over || !_fits(piece, rot, px + dx, py)) return false;
    px += dx;
    return true;
  }

  /// Gira (dir 1 horario, -1 antihorario) probando correrse si choca.
  bool rotate([int dir = 1]) {
    if (over || piece == 'O') return false;
    final nr = (rot + dir) % 4;
    for (final (kx, ky) in const [(0, 0), (-1, 0), (1, 0), (-2, 0), (2, 0), (0, -1)]) {
      if (_fits(piece, nr, px + kx, py + ky)) {
        rot = nr;
        px += kx;
        py += ky;
        return true;
      }
    }
    return false;
  }

  /// Baja un paso. Si no puede, la apoya. Devuelve true si bajó.
  bool step({bool soft = false}) {
    if (over) return false;
    if (_fits(piece, rot, px, py + 1)) {
      py++;
      if (soft) score += 1;
      return true;
    }
    lock();
    return false;
  }

  /// Fila donde caería (para la sombra).
  int get ghostY {
    var y = py;
    while (_fits(piece, rot, px, y + 1)) {
      y++;
    }
    return y;
  }

  /// Caída directa. Devuelve cuántas filas bajó.
  int hardDrop() {
    if (over) return 0;
    final d = ghostY - py;
    py += d;
    score += d * 2;
    lock();
    return d;
  }

  bool holdPiece() {
    if (over || _held) return false;
    final h0 = hold;
    hold = piece;
    _held = true;
    _spawn(h0);
    return true;
  }

  /// Líneas de basura que generó la última pieza apoyada.
  int lastSent = 0;

  /// Piezas apoyadas (para saber cuándo hubo una jugada nueva).
  int pieces = 0;

  /// Apoya la pieza, borra líneas, suma puntos, calcula basura y saca la próxima.
  void lock() {
    pieces++;
    for (final (cx, cy) in current) {
      if (cy < 0) {
        over = true;
        continue;
      }
      cells[cy * w + cx] = piece;
    }
    lastCleared = [];
    for (var y = 0; y < h; y++) {
      if (List.generate(w, (x) => cells[y * w + x]).every((c) => c.isNotEmpty)) lastCleared.add(y);
    }
    for (final y in lastCleared) {
      cells.removeRange(y * w, y * w + w);
      cells.insertAll(0, List.filled(w, ''));
    }
    final n = lastCleared.length;
    lastSent = 0;
    if (n > 0) {
      combo++;
      score += const [0, 100, 300, 500, 800][n] * level + 50 * combo * level;
      lines += n;
      lastSent = const [0, 0, 1, 2, 4][n] + (combo >= 2 ? 1 : 0);
      // la basura que manda primero descuenta la que estaba por recibir
      final cancel = min(lastSent, pendingGarbage);
      pendingGarbage -= cancel;
      lastSent -= cancel;
      garbageSent += lastSent;
    } else {
      combo = -1;
      _applyGarbage();
    }
    _held = false;
    if (!over) _spawn();
  }

  void _applyGarbage() {
    if (pendingGarbage <= 0) return;
    final n = min(pendingGarbage, h);
    pendingGarbage = 0;
    final hole = _rnd.nextInt(w);
    // si se sale por arriba, perdió
    for (var x = 0; x < n * w; x++) {
      if (cells[x].isNotEmpty) over = true;
    }
    cells.removeRange(0, n * w);
    for (var k = 0; k < n; k++) {
      cells.addAll([for (var x = 0; x < w; x++) x == hole ? '' : 'G']);
    }
  }

  /// Velocidad de caída (milisegundos por fila) según el nivel.
  int get gravityMs => max(60, (900 * pow(0.82, level - 1)).round());

  /// Altura del montón (0 vacío, 20 lleno).
  int get stackHeight {
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        if (cells[y * w + x].isNotEmpty) return h - y;
      }
    }
    return 0;
  }

  static List<(int, int)> shapeOf(String k) => _shapes[k]![0];

  /// Tablero con la pieza actual, en texto (para mandarlo al otro): 200 caracteres.
  String snapshot() {
    final b = List.of(cells);
    if (!over) {
      for (final (cx, cy) in current) {
        if (cy >= 0 && cy < h) b[cy * w + cx] = piece;
      }
    }
    return b.map((c) => c.isEmpty ? '.' : c).join();
  }
}
