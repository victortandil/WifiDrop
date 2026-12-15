import 'dart:math';

/// La Góndola: casilleros con tres lugares y varias filas hacia el fondo.
/// Se mueven los productos de adelante; tres iguales en un casillero se van, y cuando
/// el frente queda vacío pasa adelante la fila de atrás.
/// Hay casilleros con vidrio o con cadena, que se abren cuando los de alrededor juntan tres,
/// y a los que quedan vacíos del todo se les cierra la puerta.
class Gondola {
  static const kindsTotal = 307;
  final int seed, level;
  late final int shelves, layers, kinds;

  /// Forma del mueble: cada casillero ocupa una celda (columna, fila) de una grilla.
  late final int cols, rows;
  late final List<(int, int)> cell;

  /// stock[casillero] = filas (la de adelante primero); cada fila son 3 lugares (-1 = vacío).
  late final List<List<List<int>>> stock;

  /// Trabados: cuántas jugadas de tres de los vecinos faltan para abrirlos (0 = abierto).
  late final List<int> lock;

  /// Los trabados que son de vidrio (se rompen con una sola jugada vecina); los otros llevan cadena.
  late final List<bool> glass;

  /// Puerta cerrada: el casillero quedó vacío y ya no se puede usar.
  late final List<bool> closed;
  int score = 0, moves = 0, cleared = 0, combo = 0;
  int _lastMatchMs = -100000;
  int get lastMatchMs => _lastMatchMs;
  int _dry = 0;
  late final int total; // productos al empezar

  /// Casilleros que cambiaron en la última jugada (para animar): abiertos y cerrados.
  final List<int> justOpened = [], justClosed = [];

  static const _masks = [
    ['###', '###', '###'],
    ['.##.', '####', '####', '.##.'],
    ['####', '#..#', '####', '#..#', '####'],
    ['####', '####', '####', '####'],
    ['####', '.##.', '####', '.##.', '####'],
    ['####', '####', '####', '####', '####'],
    ['####', '####', '#..#', '####', '####', '####'],
    ['####', '####', '####', '####', '####', '####'],
    ['#..#', '####', '####', '####', '####', '#..#'],
    ['####', '#..#', '####', '####', '#..#', '####'],
  ];

  static List<String> mask(int level) => level <= 8 ? _masks[level - 1] : _masks[7 + (level - 8) % 3];

  /// Filas hacia el fondo y variedad de productos de cada nivel.
  static (int, int) depth_(int level) => (min(8, 3 + level ~/ 2), kindsTotal);

  /// Cinta: productos que pasan de largo arriba del mueble (desde el nivel 4). Se agarran al pasar.
  late final List<int> belt;

  Gondola(this.seed, this.level) {
    final m = mask(max(1, level));
    cols = m.first.length;
    rows = m.length;
    cell = [for (var y = 0; y < rows; y++) for (var x = 0; x < cols; x++) if (m[y][x] == '#') (x, y)];
    final s = shelves = cell.length;
    final (l, k) = depth_(max(1, level));
    layers = l;
    final reserve = 3 + s ~/ 6;
    final onShelves = s * 3 - reserve + s * (l - 1) * 2;
    final beltN = level < 4 ? 0 : min(15, 6 + 3 * ((level - 4) ~/ 2));
    // el total es múltiplo de 3: lo que no entra en los casilleros va a la cinta
    total = ((onShelves + beltN) ~/ 3) * 3;
    final nBelt = beltN == 0 ? 0 : beltN - (onShelves + beltN) % 3;
    final r = Random(seed * 31 + level * 7919);
    final triples = total ~/ 3;
    // poca repetición: al principio 7 de cada 10 tríos son de un producto distinto; desde el nivel 5, todos
    kinds = min(k, max(6, (triples * (.64 + .08 * level).clamp(.7, 1.0)).round()));
    final pool = List.generate(kindsTotal, (i) => i)..shuffle(r);
    final items = <int>[for (var t = 0; t < triples; t++) ...List.filled(3, pool[t % kinds])]..shuffle(r);
    stock = [for (var i = 0; i < s; i++) [for (var j = 0; j < l; j++) [-1, -1, -1]]];
    var n = 0;
    belt = [for (var i = 0; i < nBelt; i++) items[n++]];
    // atrás: dos por fila (siempre queda un lugar libre cuando la fila pasa adelante)
    for (var j = 1; j < l; j++) {
      for (var i = 0; i < s; i++) {
        final skip = r.nextInt(3);
        for (var c = 0; c < 3; c++) {
          if (c != skip) stock[i][j][c] = items[n++];
        }
      }
    }
    // adelante: el resto, repartido al azar
    final spots = [for (var i = 0; i < s; i++) for (var c = 0; c < 3; c++) (i, c)]..shuffle(r);
    for (final (i, c) in spots) {
      if (n >= items.length) break;
      stock[i][0][c] = items[n++];
    }
    // ningún casillero arranca con tres iguales
    for (var i = 0; i < s; i++) {
      final f = stock[i][0];
      if (f[0] >= 0 && f[0] == f[1] && f[1] == f[2]) {
        for (var o = 1; o < s; o++) {
          final g = stock[(i + o) % s][0];
          final c = g.indexWhere((x) => x >= 0 && x != f[0]);
          if (c >= 0) {
            final t = g[c];
            g[c] = f[0];
            f[0] = t;
            break;
          }
        }
      }
    }
    // trabados: solo casilleros con el frente lleno (así los lugares libres quedan a mano)
    lock = List.filled(s, 0);
    glass = List.filled(s, false);
    closed = List.filled(s, false);
    final full = [for (var i = 0; i < s; i++) if (stock[i][0].every((x) => x >= 0)) i]..shuffle(r);
    final nGlass = level < 2 ? 0 : min(4, level - 1), nChain = level < 3 ? 0 : min(4, (level - 1) ~/ 2);
    var u = 0;
    for (var i = 0; i < nGlass && u < full.length && u < s ~/ 3; i++, u++) {
      lock[full[u]] = 1;
      glass[full[u]] = true;
    }
    for (var i = 0; i < nChain && u < full.length && u < s ~/ 3; i++, u++) {
      lock[full[u]] = 2 + r.nextInt(2);
    }
  }

  List<int> front(int s) => stock[s][0];
  List<int>? back(int s) => stock[s].length > 1 ? stock[s][1] : null;
  int depth(int s) => stock[s].length - 1;
  bool usable(int s) => lock[s] == 0 && !closed[s];

  /// Los casilleros de alrededor (también en diagonal).
  Iterable<int> around(int s) sync* {
    final (x, y) = cell[s];
    for (var i = 0; i < shelves; i++) {
      final (a, b) = cell[i];
      if (i != s && (a - x).abs() <= 1 && (b - y).abs() <= 1) yield i;
    }
  }

  int get left => belt.where((x) => x >= 0).length + stock.fold(0, (a, sh) => a + sh.fold(0, (b, l) => b + l.where((x) => x >= 0).length));
  bool get done => left == 0;
  int get emptyFront {
    var n = 0;
    for (var s = 0; s < shelves; s++) {
      if (usable(s)) n += stock[s][0].where((x) => x < 0).length;
    }
    return n;
  }

  /// [fs] = -1 es la cinta, y [fc] cuál de sus productos.
  bool canMove(int fs, int fc, int ts, int tc) =>
      fs == -1
          ? fc >= 0 && fc < belt.length && belt[fc] >= 0 && ts >= 0 && ts < shelves && tc >= 0 && tc < 3 && usable(ts) && stock[ts][0][tc] < 0
          : fs >= 0 && fs < shelves && ts >= 0 && ts < shelves && fc >= 0 && fc < 3 && tc >= 0 && tc < 3 && fs != ts && usable(fs) && usable(ts) && stock[fs][0][fc] >= 0 && stock[ts][0][tc] < 0;

  /// Mueve un producto. Devuelve el casillero donde se juntaron tres iguales (-1 si no hubo, -2 si no se puede).
  int move(int fs, int fc, int ts, int tc, {int nowMs = 0}) {
    if (!canMove(fs, fc, ts, tc)) return -2;
    justOpened.clear();
    justClosed.clear();
    if (fs == -1) {
      stock[ts][0][tc] = belt[fc];
      belt[fc] = -1;
    } else {
      stock[ts][0][tc] = stock[fs][0][fc];
      stock[fs][0][fc] = -1;
    }
    moves++;
    var hit = -1;
    final f = stock[ts][0];
    if (f[0] >= 0 && f[0] == f[1] && f[1] == f[2]) {
      stock[ts][0] = [-1, -1, -1];
      // seguidos (menos de 5 segundos entre uno y otro) valen cada vez más
      combo = nowMs - _lastMatchMs < 5000 ? combo + 1 : 1;
      _lastMatchMs = nowMs;
      score += 10 * combo;
      hit = ts;
      _matched(ts);
    } else if (++_dry >= 10) {
      // muchas movidas sin juntar: todo lo trabado afloja un paso (así nunca se traba la partida)
      _dry = 0;
      for (var i = 0; i < shelves; i++) {
        _loosen(i);
      }
    }
    if (fs >= 0) _advance(fs);
    _advance(ts);
    if (fs >= 0) _door(fs);
    _door(ts);
    return hit;
  }

  void _matched(int s) {
    cleared++;
    _dry = 0;
    for (final n in around(s)) {
      _loosen(n);
    }
  }

  void _loosen(int s) {
    if (lock[s] > 0 && --lock[s] == 0) justOpened.add(s);
  }

  void _advance(int s) {
    while (stock[s].length > 1 && stock[s][0].every((x) => x < 0)) {
      stock[s].removeAt(0);
    }
  }

  /// Si el casillero quedó vacío del todo, se le cierra la puerta (mientras quede lugar de sobra para jugar).
  void _door(int s) {
    if (closed[s] || lock[s] > 0 || stock[s].length > 1 || stock[s][0].any((x) => x >= 0)) return;
    if (left == 0) return;
    final open = [for (var i = 0; i < shelves; i++) if (!closed[i]) i].length;
    if (open - 1 < 5 || emptyFront - 3 < 4) return;
    if (around(s).any((n) => lock[n] > 0)) return; // hace falta para abrir al vecino
    closed[s] = true;
    justClosed.add(s);
  }

  /// Mezcla lo que queda en los casilleros abiertos (respetando cuántos hay en cada fila).
  void shuffle(Random r) {
    justOpened.clear();
    justClosed.clear();
    final open = [for (var i = 0; i < shelves; i++) if (usable(i)) stock[i]];
    final items = <int>[for (final sh in open) for (final l in sh) ...l.where((x) => x >= 0)]..shuffle(r);
    var n = 0;
    for (final sh in open) {
      for (final l in sh) {
        for (var c = 0; c < 3; c++) {
          if (l[c] >= 0) l[c] = items[n++];
        }
      }
    }
    // si al mezclar quedaron tres iguales adelante, se van solos
    for (var s = 0; s < shelves; s++) {
      final f = stock[s][0];
      if (usable(s) && f[0] >= 0 && f[0] == f[1] && f[1] == f[2]) {
        stock[s][0] = [-1, -1, -1];
        score += 10;
        _matched(s);
        _advance(s);
      }
    }
  }

  /// Imán: se lleva tres iguales que estén a la vista, estén donde estén. Devuelve el producto (-1 si no hay).
  int magnet() {
    justOpened.clear();
    justClosed.clear();
    final where = <int, List<(int, int)>>{};
    for (var s = 0; s < shelves; s++) {
      if (!usable(s)) continue;
      for (var c = 0; c < 3; c++) {
        final k = stock[s][0][c];
        if (k >= 0) (where[k] ??= []).add((s, c));
      }
    }
    final k = where.keys.where((k) => where[k]!.length >= 3).firstOrNull;
    if (k == null) return -1;
    final touched = <int>{};
    for (final (s, c) in where[k]!.take(3)) {
      stock[s][0][c] = -1;
      touched.add(s);
    }
    score += 10;
    cleared++;
    _dry = 0;
    for (final s in touched) {
      _advance(s);
    }
    for (final s in touched) {
      _door(s);
    }
    return k;
  }

  /// Una jugada que junta tres (para la pista): [de casillero, lugar, a casillero, lugar].
  List<int>? hint() {
    for (var t = 0; t < shelves; t++) {
      final f = stock[t][0];
      final e = f.indexOf(-1);
      if (!usable(t) || e < 0 || f.where((x) => x < 0).length != 1) continue;
      final k = f.firstWhere((x) => x >= 0);
      if (f.where((x) => x == k).length != 2) continue;
      for (var s = 0; s < shelves; s++) {
        if (s == t || !usable(s)) continue;
        final c = stock[s][0].indexOf(k);
        if (c >= 0) return [s, c, t, e];
      }
      final b = belt.indexOf(k);
      if (b >= 0) return [-1, b, t, e];
    }
    return null;
  }

  /// ¿Queda alguna movida? (si no, hay que mezclar)
  bool get stuck {
    if (done) return false;
    final targets = [for (var t = 0; t < shelves; t++) if (usable(t) && stock[t][0].contains(-1)) t];
    if (targets.isEmpty) return true;
    if (belt.any((x) => x >= 0)) return false;
    for (var s = 0; s < shelves; s++) {
      if (usable(s) && stock[s][0].any((x) => x >= 0) && targets.any((t) => t != s)) return false;
    }
    return true;
  }
}
