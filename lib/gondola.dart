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

  // Dos casilleros por fila (anchos y bajos): así los productos se ven bien grandes en el celular.
  static const _masks = [
    ['##', '##', '##'],
    ['##', '##', '##', '##'],
    ['##', '#.', '##', '.#', '##'],
    ['##', '##', '##', '##', '##'],
    ['.#', '##', '##', '##', '#.'],
    ['##', '##', '##', '##', '##'],
    ['#.', '##', '##', '##', '##'],
    ['##', '##', '##', '##', '##'],
    ['##', '##', '.#', '##', '##'],
    ['##', '##', '##', '##', '.#'],
  ];

  static List<String> mask(int level) => level <= 8 ? _masks[level - 1] : _masks[7 + (level - 8) % 3];

  /// Productos con candadito: no se pueden mover; solo se van trayéndoles los otros dos iguales.
  /// Misma forma que [stock] (casillero → fila → lugar).
  late final List<List<List<bool>>> pin;
  bool pinned(int s, int c) => pin[s][0][c];
  int get pinsLeft => pin.fold(0, (a, sh) => a + sh.fold(0, (b, l) => b + l.where((x) => x).length));

  /// Productos explosivos (bomba y dinamita): al juntar tres, estallan y se llevan productos de alrededor.
  static const bombKinds = [307, 308];
  static bool isBomb(int k) => k >= 307;

  /// Lo que voló en la última jugada: (casillero donde se vio, producto).
  final List<(int, int)> justBlasted = [];
  late final Random _fx;

  /// Filas hacia el fondo y variedad de productos de cada nivel.
  static (int, int) depth_(int level) => (min(9, 3 + level ~/ 2), kindsTotal);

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
    // cada vez menos lugares libres para maniobrar
    final reserve = 3 + (level >= 9 ? s ~/ 12 : (level >= 6 ? s ~/ 8 : s ~/ 6)) + (level < 4 ? 0 : 3); // con cinta hace falta más lugar libre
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
    // Los tríos se reparten por capas: los tres iguales quedan casi siempre a la misma profundidad
    // (o en capas vecinas), así cada fila que aparece se puede ir resolviendo.
    // desde el nivel 2, algunos tríos son explosivos
    _fx = Random(seed * 17 + level);
    final nBombs = level < 2 ? 0 : min(4, 1 + level ~/ 3);
    final bombAt = <int>{for (var b = 0; b < nBombs; b++) ((b + 1) * triples ~/ (nBombs + 1))};
    var bi = 0;
    final items = <int>[for (var t = 0; t < triples; t++) ...List.filled(3, bombAt.contains(t) ? bombKinds[bi++ % 2] : pool[t % kinds])];
    final block = 2 * s;
    for (var a = 0; a < items.length; a += block) {
      final part = items.sublist(a, min(items.length, a + block))..shuffle(r);
      items.setRange(a, a + part.length, part);
    }
    stock = [for (var i = 0; i < s; i++) [for (var j = 0; j < l; j++) [-1, -1, -1]]];
    belt = List.filled(nBelt, -1);
    // lugares, del fondo hacia adelante; atrás van dos por fila (siempre queda un lugar libre cuando pasa adelante)
    final places = <(int, int, int)>[];
    for (var j = l - 1; j >= 1; j--) {
      final layer = <(int, int, int)>[];
      for (var i = 0; i < s; i++) {
        final skip = r.nextInt(3);
        for (var c = 0; c < 3; c++) {
          if (c != skip) layer.add((i, j, c));
        }
      }
      places.addAll(layer..shuffle(r));
    }
    // adelante (y la cinta): el resto, repartido al azar
    final frontN = items.length - places.length - nBelt;
    final spots = [for (var i = 0; i < s; i++) for (var c = 0; c < 3; c++) (i, 0, c)]..shuffle(r);
    places.addAll([...spots.take(frontN), for (var i = 0; i < nBelt; i++) (-1, 0, i)]..shuffle(r));
    for (var n = 0; n < items.length && n < places.length; n++) {
      final (i, j, c) = places[n];
      i == -1 ? belt[c] = items[n] : stock[i][j][c] = items[n];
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
    // Candaditos (desde el nivel 3): en algunos tríos, uno de los tres queda fijo.
    // Se elige el que está más al fondo: así sus dos compañeros siempre aparecen antes o a la vez que él,
    // y nunca queda un candado esperando algo que está tapado por otro candado.
    pin = [for (var i = 0; i < s; i++) [for (var j = 0; j < l; j++) [false, false, false]]];
    if (level >= 3) {
      final where = <int, List<(int, int, int)>>{};
      for (var i = 0; i < s; i++) {
        for (var j = 0; j < l; j++) {
          for (var c = 0; c < 3; c++) {
            final k2 = stock[i][j][c];
            if (k2 >= 0 && !isBomb(k2)) (where[k2] ??= []).add((i, j, c));
          }
        }
      }
      final onBelt = belt.toSet();
      final cands = [for (final e in where.entries) if (e.value.length == 3 && !onBelt.contains(e.key)) e.value]..shuffle(r);
      final want = (cands.length * min(.45, .12 + level * .03)).round();
      for (final g in cands.take(want)) {
        final deep = ([...g]..sort((x, y) => y.$2 - x.$2)).first;
        pin[deep.$1][deep.$2][deep.$3] = true;
      }
    }
    // trabados: solo casilleros con el frente lleno (así los lugares libres quedan a mano)
    lock = List.filled(s, 0);
    glass = List.filled(s, false);
    closed = List.filled(s, false);
    final full = [for (var i = 0; i < s; i++) if (stock[i][0].every((x) => x >= 0)) i]..shuffle(r);
    final nGlass = level < 2 ? 0 : min(6, level - 1), nChain = level < 3 ? 0 : min(5, (level - 1) ~/ 2);
    var u = 0;
    for (var i = 0; i < nGlass && u < full.length && u < s ~/ 3; i++, u++) {
      lock[full[u]] = 1;
      glass[full[u]] = true;
    }
    for (var i = 0; i < nChain && u < full.length && u < s ~/ 3; i++, u++) {
      lock[full[u]] = 2 + r.nextInt(2 + min(2, level ~/ 5)); // cadenas más duras en los niveles altos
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
          // de la cinta se baja si queda lugar de sobra, o si con eso se juntan tres
          ? fc >= 0 && fc < belt.length && belt[fc] >= 0 && ts >= 0 && ts < shelves && tc >= 0 && tc < 3 && usable(ts) && stock[ts][0][tc] < 0 && (emptyFront >= 4 || stock[ts][0].where((x) => x == belt[fc]).length == 2)
          : fs >= 0 && fs < shelves && ts >= 0 && ts < shelves && fc >= 0 && fc < 3 && tc >= 0 && tc < 3 && fs != ts && usable(fs) && usable(ts) && stock[fs][0][fc] >= 0 && !pin[fs][0][fc] && stock[ts][0][tc] < 0;

  /// Mueve un producto. Devuelve el casillero donde se juntaron tres iguales (-1 si no hubo, -2 si no se puede).
  int move(int fs, int fc, int ts, int tc, {int nowMs = 0}) {
    if (!canMove(fs, fc, ts, tc)) return -2;
    justOpened.clear();
    justClosed.clear();
    justBlasted.clear();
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
      final boom = isBomb(f[0]);
      stock[ts][0] = [-1, -1, -1];
      pin[ts][0] = [false, false, false];
      if (boom) _explode(ts);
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
    if (justBlasted.isNotEmpty) {
      // la explosión tocó otros casilleros: se acomodan todos
      for (var i = 0; i < shelves; i++) {
        _advance(i);
      }
    }
    if (fs >= 0) _advance(fs);
    _advance(ts);
    if (fs >= 0) _door(fs);
    _door(ts);
    if (justBlasted.isNotEmpty) {
      for (var i = 0; i < shelves; i++) {
        _door(i);
      }
    }
    return hit;
  }

  /// Explosión en [s]: se lleva hasta dos productos que estén a la vista alrededor, y con cada uno
  /// sus otros dos iguales (estén donde estén), para que nunca quede un trío sin poder armarse.
  void _explode(int s) {
    final near = <(int, int)>[
      for (final n in around(s))
        if (usable(n))
          for (var c = 0; c < 3; c++)
            if (stock[n][0][c] >= 0 && !isBomb(stock[n][0][c])) (n, c),
    ]..shuffle(_fx);
    final hitKinds = <int>{};
    for (final (n, c) in near) {
      if (hitKinds.length >= 2) break;
      final k = stock[n][0][c];
      if (k < 0 || !hitKinds.add(k)) continue;
      stock[n][0][c] = -1;
      pin[n][0][c] = false;
      justBlasted.add((n, k));
      // los otros dos: primero los que estén más a la vista
      var need = 2;
      for (var layer = 0; need > 0 && layer < 12; layer++) {
        for (var sh = 0; need > 0 && sh < shelves; sh++) {
          if (layer >= stock[sh].length) continue;
          for (var x = 0; need > 0 && x < 3; x++) {
            if (stock[sh][layer][x] == k) {
              stock[sh][layer][x] = -1;
              pin[sh][layer][x] = false;
              need--;
              if (layer == 0 && usable(sh)) justBlasted.add((sh, k));
            }
          }
        }
      }
      for (var i = 0; need > 0 && i < belt.length; i++) {
        if (belt[i] == k) {
          belt[i] = -1;
          need--;
        }
      }
      score += 5;
    }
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
      pin[s].removeAt(0);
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
    // al mezclar se sueltan los candaditos de esos casilleros (si no, podría quedar uno imposible)
    for (var i = 0; i < shelves; i++) {
      if (!usable(i)) continue;
      for (final l in pin[i]) {
        l.fillRange(0, 3, false);
      }
    }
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
        pin[s][0] = [false, false, false];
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
      pin[s][0][c] = false;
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

  /// Para la pista: tres iguales que están a la vista (en casilleros abiertos o en la cinta), estén donde estén.
  /// Cada uno es (casillero, lugar); casillero -1 = la cinta. Prefiere los que ya tienen dos juntos.
  List<(int, int)>? visibleTriple() {
    final where = <int, List<(int, int)>>{};
    for (var i = 0; i < belt.length; i++) {
      if (belt[i] >= 0) (where[belt[i]] ??= []).add((-1, i));
    }
    for (var s = 0; s < shelves; s++) {
      if (!usable(s)) continue;
      for (var c = 0; c < 3; c++) {
        final k = stock[s][0][c];
        if (k >= 0) (where[k] ??= []).add((s, c));
      }
    }
    List<(int, int)>? best;
    var bestTogether = -1;
    for (final l in where.values) {
      if (l.length < 3) continue;
      // cuántos están ya en un mismo casillero
      final per = <int, int>{};
      for (final (s, _) in l) {
        if (s >= 0) per[s] = (per[s] ?? 0) + 1;
      }
      final together = per.values.fold(0, (a, b) => a > b ? a : b);
      if (together > bestTogether) {
        bestTogether = together;
        final home = per.entries.where((e) => e.value == together).firstOrNull?.key;
        // primero los que ya están juntos
        best = ([...l]..sort((x, y) => (y.$1 == home ? 1 : 0) - (x.$1 == home ? 1 : 0))).take(3).toList();
      }
    }
    return best;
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
        for (var c = 0; c < 3; c++) {
          if (stock[s][0][c] == k && !pin[s][0][c]) return [s, c, t, e];
        }
      }
      final b = belt.indexOf(k);
      if (b >= 0) return [-1, b, t, e];
    }
    return null;
  }

  /// Una jugada razonable (para los rivales de la compu y las pruebas): juntar tres si se puede;
  /// si no, arrimar un producto a otro igual; si no, ir vaciando el casillero con menos cosas.
  List<int>? smart(Random r) {
    final h = hint();
    if (h != null) return h;
    final free = [for (var t = 0; t < shelves; t++) if (usable(t) && stock[t][0].contains(-1)) t];
    if (free.isEmpty) return null;
    int count(int sh, int k) => stock[sh][0].where((x) => x == k).length;
    // arrimar: un producto suelto va a donde ya hay uno igual
    final sources = <(int, int, int)>[
      for (var i = 0; i < belt.length; i++) if (belt[i] >= 0) (-1, i, belt[i]),
      for (var sh = 0; sh < shelves; sh++)
        if (usable(sh))
          for (var c = 0; c < 3; c++) if (stock[sh][0][c] >= 0 && !pin[sh][0][c]) (sh, c, stock[sh][0][c]),
    ]..shuffle(r);
    for (final (fs, fc, k) in sources) {
      if (fs >= 0 && count(fs, k) >= 2) continue; // ya está en pareja
      for (final t in free) {
        if (t == fs || count(t, k) != 1) continue;
        final tc = stock[t][0].indexOf(-1);
        if (canMove(fs, fc, t, tc)) return [fs, fc, t, tc];
      }
    }
    // vaciar el casillero con menos productos adelante, para que pase la fila de atrás
    final dig = [for (var sh = 0; sh < shelves; sh++) if (usable(sh) && stock[sh].length > 1 && stock[sh][0].any((x) => x >= 0)) sh]
      ..shuffle(r)
      ..sort((x, y) => stock[x][0].where((v) => v >= 0).length - stock[y][0].where((v) => v >= 0).length);
    for (final fs in dig) {
      var fc = -1;
      for (var c = 0; c < 3; c++) {
        if (stock[fs][0][c] >= 0 && !pin[fs][0][c]) fc = c;
      }
      if (fc < 0) continue; // solo queda lo que tiene candado
      final ts = [for (final t in free) if (t != fs) t]..shuffle(r);
      // mejor a un casillero que no vaya a pasar de fila enseguida
      ts.sort((x, y) => stock[y][0].where((v) => v >= 0).length - stock[x][0].where((v) => v >= 0).length);
      if (ts.isNotEmpty) return [fs, fc, ts.first, stock[ts.first][0].indexOf(-1)];
    }
    // lo que haya
    for (final (fs, fc, _) in sources) {
      for (final t in free) {
        final tc = stock[t][0].indexOf(-1);
        if (canMove(fs, fc, t, tc)) return [fs, fc, t, tc];
      }
    }
    return null;
  }

  /// ¿Queda alguna movida? (si no, hay que mezclar)
  bool get stuck {
    if (done) return false;
    for (var t = 0; t < shelves; t++) {
      if (!usable(t)) continue;
      final tc = stock[t][0].indexOf(-1);
      if (tc < 0) continue;
      for (var i = 0; i < belt.length; i++) {
        if (canMove(-1, i, t, tc)) return false;
      }
      for (var s = 0; s < shelves; s++) {
        if (s != t && usable(s) && [0, 1, 2].any((c) => stock[s][0][c] >= 0 && !pin[s][0][c])) return false;
      }
    }
    return true;
  }
}
