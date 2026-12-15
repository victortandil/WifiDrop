import 'dart:math';

/// La Góndola: estantes con tres lugares y varias filas hacia el fondo.
/// Se mueven los productos de adelante; tres iguales en un estante se van, y cuando
/// el frente de un estante queda vacío pasa adelante la fila de atrás.
class Gondola {
  static const kindsTotal = 64;
  final int seed, level;
  late final int shelves, layers, kinds;

  /// stock[estante] = filas (la de adelante primero); cada fila son 3 lugares (-1 = vacío).
  late final List<List<List<int>>> stock;
  int score = 0, moves = 0, cleared = 0, combo = 0;
  int _lastMatchMs = -100000;
  int get lastMatchMs => _lastMatchMs;
  final int total; // productos al empezar

  /// Estantes, filas y variedad de productos de cada nivel.
  static (int, int, int) shape(int level) => switch (level) {
        <= 1 => (9, 2, 6),
        2 => (12, 2, 8),
        3 => (12, 3, 10),
        4 => (16, 3, 13),
        5 => (20, 3, 16),
        6 => (20, 4, 18),
        7 => (24, 4, 22),
        _ => (24, min(6, 4 + (level - 7) ~/ 2), min(kindsTotal, 22 + 2 * (level - 7))),
      };

  /// Estantes con candado: cuántas jugadas de tres faltan para que se abran (0 = abierto).
  /// También aflojan solos: cada 8 movidas sin juntar tres, bajan uno (para que nunca traben la partida).
  late final List<int> lock;
  int _dry = 0;

  Gondola(this.seed, this.level) : total = _count(level) {
    final (s, l, k) = shape(level);
    shelves = s;
    layers = l;
    final r = Random(seed * 31 + level * 7919);
    final triples = total ~/ 3;
    kinds = min(k, triples);
    final pool = List.generate(kindsTotal, (i) => i)..shuffle(r);
    final items = <int>[for (var t = 0; t < triples; t++) ...List.filled(3, pool[t % kinds])]..shuffle(r);
    stock = [for (var i = 0; i < s; i++) [for (var j = 0; j < l; j++) [-1, -1, -1]]];
    var n = 0;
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
    // ningún estante arranca con tres iguales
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
    // candados (desde el nivel 3): solo en estantes con el frente lleno, así los lugares libres quedan a mano
    lock = List.filled(s, 0);
    final full = [for (var i = 0; i < s; i++) if (stock[i][0].every((x) => x >= 0)) i]..shuffle(r);
    final nl = level < 3 ? 0 : min(min(4, (level - 1) ~/ 2), full.length);
    for (var i = 0; i < nl; i++) {
      lock[full[i]] = 2 + r.nextInt(3);
    }
  }

  void _unlockStep() {
    for (var i = 0; i < lock.length; i++) {
      if (lock[i] > 0) lock[i]--;
    }
  }

  static int _count(int level) {
    final (s, l, _) = shape(level);
    final reserve = max(3, s ~/ 2);
    return ((s * 3 - reserve + s * (l - 1) * 2) ~/ 3) * 3;
  }

  List<int> front(int s) => stock[s][0];
  List<int>? back(int s) => stock[s].length > 1 ? stock[s][1] : null;
  int depth(int s) => stock[s].length - 1;

  int get left => stock.fold(0, (a, sh) => a + sh.fold(0, (b, l) => b + l.where((x) => x >= 0).length));
  bool get done => left == 0;
  int get emptyFront {
    var n = 0;
    for (var s = 0; s < shelves; s++) {
      if (lock[s] == 0) n += stock[s][0].where((x) => x < 0).length;
    }
    return n;
  }

  bool canMove(int fs, int fc, int ts, int tc) =>
      fs >= 0 && fs < shelves && ts >= 0 && ts < shelves && fc >= 0 && fc < 3 && tc >= 0 && tc < 3 && fs != ts && lock[fs] == 0 && lock[ts] == 0 && stock[fs][0][fc] >= 0 && stock[ts][0][tc] < 0;

  /// Mueve un producto. Devuelve el estante donde se juntaron tres iguales (-1 si no hubo).
  int move(int fs, int fc, int ts, int tc, {int nowMs = 0}) {
    if (!canMove(fs, fc, ts, tc)) return -2;
    stock[ts][0][tc] = stock[fs][0][fc];
    stock[fs][0][fc] = -1;
    moves++;
    var hit = -1;
    final f = stock[ts][0];
    if (f[0] >= 0 && f[0] == f[1] && f[1] == f[2]) {
      stock[ts][0] = [-1, -1, -1];
      cleared++;
      // seguidos (menos de 5 segundos entre uno y otro) valen cada vez más
      combo = nowMs - _lastMatchMs < 5000 ? combo + 1 : 1;
      _lastMatchMs = nowMs;
      score += 10 * combo;
      hit = ts;
      _dry = 0;
      _unlockStep();
    } else if (++_dry >= 8) {
      _dry = 0;
      _unlockStep();
    }
    _advance(fs);
    _advance(ts);
    return hit;
  }

  void _advance(int s) {
    while (stock[s].length > 1 && stock[s][0].every((x) => x < 0)) {
      stock[s].removeAt(0);
    }
  }

  /// Mezcla todo lo que queda (respetando cuántos hay en cada fila).
  void shuffle(Random r) {
    final open = [for (var i = 0; i < shelves; i++) if (lock[i] == 0) stock[i]];
    final items = <int>[for (final sh in open) for (final l in sh) ...l.where((x) => x >= 0)]..shuffle(r);
    var n = 0;
    for (final sh in open) {
      for (final l in sh) {
        for (var c = 0; c < 3; c++) {
          if (l[c] >= 0) l[c] = items[n++];
        }
      }
    }
    // si al mezclar quedaron tres iguales adelante, se van solos (sin puntos de racha)
    for (var s = 0; s < shelves; s++) {
      final f = stock[s][0];
      if (lock[s] == 0 && f[0] >= 0 && f[0] == f[1] && f[1] == f[2]) {
        stock[s][0] = [-1, -1, -1];
        cleared++;
        score += 10;
        _advance(s);
        _unlockStep();
      }
    }
  }

  /// Una jugada que junta tres (para la pista): [de estante, lugar, a estante, lugar].
  List<int>? hint() {
    for (var t = 0; t < shelves; t++) {
      final f = stock[t][0];
      final e = f.indexOf(-1);
      if (lock[t] > 0 || e < 0 || f.where((x) => x < 0).length != 1) continue;
      final k = f.firstWhere((x) => x >= 0);
      if (f.where((x) => x == k).length != 2) continue;
      for (var s = 0; s < shelves; s++) {
        if (s == t || lock[s] > 0) continue;
        final c = stock[s][0].indexOf(k);
        if (c >= 0) return [s, c, t, e];
      }
    }
    return null;
  }
}
