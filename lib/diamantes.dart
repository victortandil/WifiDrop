import 'dart:math';

/// Un paso de una jugada (para animar): qué se va, qué especial nace, y cómo queda el tablero al caer.
class GemStep {
  /// El tablero justo antes de que se vayan las gemas de este paso.
  final List<int> color, special;
  final Set<int> cleared;

  /// Especial que nace en una casilla (la gema de ahí no se va): 1 llama, 2 estrella, 3 cubo.
  final Map<int, int> made;

  /// El tablero después de caer y rellenar; [fromRow] dice de qué fila vino cada gema (negativa = nueva, de arriba).
  final List<int> afterColor, afterSpecial, fromRow;
  final int points, chain;

  /// Efectos: (1 explosión de llama, 2 rayo de estrella, 3 cubo; casilla).
  final List<(int, int)> fx;

  /// El hielo antes y después del paso, y las casillas donde se rompió una capa.
  final List<int> ice, afterIce;
  final Set<int> thawed;
  GemStep(this.color, this.special, this.cleared, this.made, this.afterColor, this.afterSpecial, this.fromRow, this.points, this.chain, this.fx, this.ice, this.afterIce, this.thawed);
}

/// Diamantes: tablero de 10×10; se intercambian dos gemas vecinas para alinear tres o más iguales.
/// Cuatro en línea dejan una gema de llama (explota 3×3), una L o T deja una estrella (limpia fila y columna)
/// y cinco en línea dejan un cubo (comodín: se lleva todas las del color con el que se lo cambia).
class Diamantes {
  static const n = 10, cells = 100, colors = 7, cube = 7;
  static const flame = 1, star = 2, hyper = 3, bomb = 4, cross = 5, nova = 6;

  /// Cohetes: limpian su fila ([rocketH]) o su columna ([rocketV]).
  static const rocketH = 7, rocketV = 8;

  /// La bomba no tiene color: es una ficha aparte (como el cubo).
  static const bombC = 8;

  /// Las demás especiales (cohetes, estrella, aspa, supernova, llama) tampoco tienen color: no se alinean con
  /// nada; se activan al moverlas a una casilla vecina (explotan ahí) o cuando las alcanza otra explosión.
  static const spC = 9;
  static bool isSquare(List<int> r) => r.length == 4 && r[1] == r[0] + 1 && r[2] == r[0] + n;

  /// Casilla que no existe (el tablero puede tener huecos según su forma).
  static const hole = -2;

  /// Formas de tablero: '#' es casilla, '.' es hueco.
  static const shapes = [
    '##########' '##########' '##########' '##########' '##########' '##########' '##########' '##########' '##########' '##########',
    '.########.' '##########' '##########' '##########' '##########' '##########' '##########' '##########' '##########' '.########.',
    '##########' '##########' '##########' '##########' '####..####' '####..####' '##########' '##########' '##########' '##########',
    '..######..' '..######..' '##########' '##########' '##########' '##########' '##########' '##########' '..######..' '..######..',
    '####..####' '##########' '##########' '##########' '.########.' '.########.' '##########' '##########' '##########' '####..####',
    '##########' '##########' '##.####.##' '##########' '##########' '##########' '##########' '##.####.##' '##########' '##########',
    '..######..' '.########.' '##########' '##########' '##########' '##########' '##########' '##########' '.########.' '..######..',
    '##########' '#.######.#' '##########' '##########' '####..####' '####..####' '##########' '##########' '#.######.#' '##########',
    '#..####..#' '##########' '##########' '##########' '##########' '##########' '##########' '##########' '##########' '#..####..#',
    '...####...' '..######..' '.########.' '##########' '##########' '##########' '##########' '.########.' '..######..' '...####...',
  ];
  final int seed, shape;
  bool open(int i) => shapes[shape].codeUnitAt(i) == 35;
  late final Random _r;
  final List<int> color = List.filled(cells, 0), special = List.filled(cells, 0);

  /// Gemas trabadas: 1 congelada, 2 con cadena (hay que romperla dos veces). No se pueden mover;
  /// se liberan alineándolas o con una explosión. El hielo viaja con la gema cuando cae.
  final List<int> ice = List.filled(cells, 0);
  int score = 0, moves = 0, gems = 0, bestChain = 0;

  /// Cuántos colores se usan (menos colores: salen más combinaciones).
  final int palette;

  Diamantes(this.seed, {int shape = 0, int frozen = 0, bool chains = false, int palette = colors, int gifts = 0})
      : shape = shape % shapes.length,
        palette = palette < 5 ? 5 : (palette > colors ? colors : palette) {
    _r = Random(seed * 7919 + 13);
    _fresh();
    if (frozen > 0) {
      final spots = [for (var i = 0; i < cells; i++) if (open(i)) i];
      for (var tries = 0; tries < 40; tries++) {
        ice.fillRange(0, cells, 0);
        spots.shuffle(_r);
        for (var k = 0; k < min(frozen, spots.length ~/ 3); k++) {
          ice[spots[k]] = chains && k % 3 == 0 ? 2 : 1;
        }
        if (hint() != null) break;
        if (tries == 39) ice.fillRange(0, cells, 0);
      }
    }
    // especiales sueltas de regalo, para arrancar con algo
    if (gifts > 0) {
      final spots = [for (var i = 0; i < cells; i++) if (open(i) && ice[i] == 0) i]..shuffle(_r);
      for (var k = 0; k < min(gifts, spots.length); k++) {
        special[spots[k]] = const [rocketH, rocketV, flame, star, cross][(k + seed.abs()) % 5];
        color[spots[k]] = spC;
      }
    }
  }

  static int row(int i) => i ~/ n;
  static int col(int i) => i % n;
  static bool adjacent(int a, int b) => a >= 0 && b >= 0 && a < cells && b < cells && ((row(a) == row(b) && (col(a) - col(b)).abs() == 1) || (col(a) == col(b) && (row(a) - row(b)).abs() == 1));

  void _fresh() {
    for (var tries = 0; tries < 200; tries++) {
      for (var i = 0; i < cells; i++) {
        special[i] = 0;
        if (!open(i)) {
          color[i] = hole;
          continue;
        }
        for (var att = 0;; att++) {
          final c = _r.nextInt(palette);
          final x = col(i), y = row(i);
          if (att < 40) {
            if (x >= 2 && y >= 2 && color[i - n - 1] == c && color[i - 2 * n - 2] == c) continue;
            if (x <= n - 3 && y >= 2 && color[i - n + 1] == c && color[i - 2 * n + 2] == c) continue;
          }
          if (x >= 2 && color[i - 1] == c && color[i - 2] == c) continue;
          if (x >= 1 && y >= 1 && color[i - 1] == c && color[i - n] == c && color[i - n - 1] == c) continue;
          if (y >= 2 && color[i - n] == c && color[i - 2 * n] == c) continue;
          color[i] = c;
          break;
        }
      }
      if (hint() != null && runs().isEmpty) return;
    }
  }

  /// Todas las líneas de tres o más iguales (horizontales, verticales y diagonales) y los cuadrados de 2×2.
  List<List<int>> runs() {
    final out = <List<int>>[];
    for (var y = 0; y < n; y++) {
      var x = 0;
      while (x < n) {
        final c = color[y * n + x];
        var e = x + 1;
        while (e < n && color[y * n + e] == c) {
          e++;
        }
        if (c >= 0 && c < colors && e - x >= 3) out.add([for (var k = x; k < e; k++) y * n + k]);
        x = e;
      }
    }
    for (var x = 0; x < n; x++) {
      var y = 0;
      while (y < n) {
        final c = color[y * n + x];
        var e = y + 1;
        while (e < n && color[e * n + x] == c) {
          e++;
        }
        if (c >= 0 && c < colors && e - y >= 3) out.add([for (var k = y; k < e; k++) k * n + x]);
        y = e;
      }
    }
    // diagonales
    for (var i = 0; i < cells; i++) {
      final c = color[i];
      if (c < 0 || c >= colors) continue;
      final x = col(i), y = row(i);
      for (final dx in const [1, -1]) {
        final px = x - dx, py = y - 1;
        if (px >= 0 && px < n && py >= 0 && color[py * n + px] == c) continue; // no es la punta
        final line = [i];
        var qx = x + dx, qy = y + 1;
        while (qx >= 0 && qx < n && qy < n && color[qy * n + qx] == c) {
          line.add(qy * n + qx);
          qx += dx;
          qy++;
        }
        if (line.length >= 3) out.add(line);
      }
    }
    for (var y = 0; y < n - 1; y++) {
      for (var x = 0; x < n - 1; x++) {
        final i = y * n + x, c = color[i];
        if (c >= 0 && c < colors && color[i + 1] == c && color[i + n] == c && color[i + n + 1] == c) out.add([i, i + 1, i + n, i + n + 1]);
      }
    }
    return out;
  }

  /// ¿La gema de [i] forma parte de una línea de tres o más?
  bool _lineAt(int i) {
    final c = color[i];
    if (c < 0 || c >= colors) return false;
    final x = col(i), y = row(i);
    // un cuadrado de 2×2 que incluya esta casilla
    for (final dy in const [-1, 0]) {
      for (final dx in const [-1, 0]) {
        final x0 = x + dx, y0 = y + dy;
        if (x0 < 0 || y0 < 0 || x0 >= n - 1 || y0 >= n - 1) continue;
        final k = y0 * n + x0;
        if (color[k] == c && color[k + 1] == c && color[k + n] == c && color[k + n + 1] == c) return true;
      }
    }
    // las dos diagonales
    for (final dx in const [1, -1]) {
      var len = 1;
      for (final dir in const [1, -1]) {
        var qx = x + dx * dir, qy = y + dir;
        while (qx >= 0 && qx < n && qy >= 0 && qy < n && color[qy * n + qx] == c) {
          len++;
          qx += dx * dir;
          qy += dir;
        }
      }
      if (len >= 3) return true;
    }
    var a = x, b = x;
    while (a > 0 && color[y * n + a - 1] == c) {
      a--;
    }
    while (b < n - 1 && color[y * n + b + 1] == c) {
      b++;
    }
    if (b - a >= 2) return true;
    a = y;
    b = y;
    while (a > 0 && color[(a - 1) * n + x] == c) {
      a--;
    }
    while (b < n - 1 && color[(b + 1) * n + x] == c) {
      b++;
    }
    return b - a >= 2;
  }

  void _swapCells(int a, int b) {
    final c = color[a], s = special[a];
    color[a] = color[b];
    special[a] = special[b];
    color[b] = c;
    special[b] = s;
    final k = ice[a];
    ice[a] = ice[b];
    ice[b] = k;
  }

  bool _loose(int i) => color[i] >= cube || special[i] != 0;

  /// Las casillas que rompe una especial desde [c] ([boost]: más fuerte, cuando se juntan dos).
  List<int> blast(int c, int sp, {bool boost = false}) {
    final out = <int>[];
    final cx = col(c), cy = row(c);
    void add(int x, int y) {
      if (x >= 0 && x < n && y >= 0 && y < n && open(y * n + x)) out.add(y * n + x);
    }

    void lines(int w) {
      for (var k = 0; k < n; k++) {
        for (var d = -w; d <= w; d++) {
          add(k, cy + d);
          add(cx + d, k);
        }
      }
    }

    switch (sp) {
      case flame:
        final r = boost ? 2 : 1;
        for (var dy = -r; dy <= r; dy++) {
          for (var dx = -r; dx <= r; dx++) {
            add(cx + dx, cy + dy);
          }
        }
      case bomb:
        final r = boost ? 2 : 1;
        for (var dy = -r; dy <= r; dy++) {
          for (var dx = -r; dx <= r; dx++) {
            if (dx.abs() + dy.abs() <= r + 1) add(cx + dx, cy + dy);
          }
        }
      case star:
        lines(boost ? 1 : 0);
      case cross:
        for (var k = -n; k <= n; k++) {
          add(cx + k, cy + k);
          add(cx + k, cy - k);
        }
        if (boost) lines(0);
      case nova:
        lines(boost ? 2 : 1);
      case rocketH:
        for (var k = 0; k < n; k++) {
          for (var d = boost ? -1 : 0; d <= (boost ? 1 : 0); d++) {
            add(k, cy + d);
          }
        }
      case rocketV:
        for (var k = 0; k < n; k++) {
          for (var d = boost ? -1 : 0; d <= (boost ? 1 : 0); d++) {
            add(cx + d, k);
          }
        }
    }
    return out;
  }

  /// ¿Cambiar [a] con [b] sirve? (forma una línea o un cuadrado, o alguna de las dos es una especial)
  bool canSwap(int a, int b) {
    if (!adjacent(a, b) || color[a] < 0 || color[b] < 0 || ice[a] > 0 || ice[b] > 0) return false;
    if (_loose(a) || _loose(b)) return true;
    _swapCells(a, b);
    final ok = _lineAt(a) || _lineAt(b);
    _swapCells(a, b);
    return ok;
  }

  /// Cuántas gemas se irían de entrada con ese cambio (para que la compu elija).
  int gain(int a, int b) {
    if (!adjacent(a, b) || color[a] < 0 || color[b] < 0 || ice[a] > 0 || ice[b] > 0) return 0;
    if (color[a] == cube || color[b] == cube) {
      final other = color[a] == cube ? color[b] : color[a];
      return other >= cube ? cells : color.where((c) => c == other).length + 1;
    }
    if (_loose(a) && _loose(b)) return 14;
    if (_loose(a) || _loose(b)) return 13;
    _swapCells(a, b);
    final set = <int>{for (final r in runs()) ...r};
    final v = (_lineAt(a) || _lineAt(b)) ? set.length : 0;
    _swapCells(a, b);
    return v;
  }

  // ---- Ensayo de jugadas (para la pista): una copia del tablero donde se prueba qué pasaría ----
  bool _trial = false;
  int _trialN = 0;

  Diamantes._copyOf(Diamantes o)
      : seed = o.seed,
        shape = o.shape,
        palette = o.palette {
    _r = Random(1);
    color.setAll(0, o.color);
    special.setAll(0, o.special);
    ice.setAll(0, o.ice);
    _trial = true;
  }

  /// La mejor jugada [a, b] para sugerir, o null si no queda ninguna. Orden de preferencia:
  /// 1) la que arma una gema especial en el acto (la más poderosa primero);
  /// 2) la que, al caer las gemas que ya están en el tablero, termina armando una especial;
  /// 3) la que más gemas se lleva. A igualdad, la de más abajo.
  /// (Las gemas nuevas que entran de arriba son al azar: no se cuentan, así la pista no promete de más.)
  List<int>? bestHint() {
    const rank = {nova: 6, hyper: 5, cross: 4, star: 4, rocketH: 3, rocketV: 3, bomb: 2, flame: 2};
    List<int>? best;
    var bestV = -1;
    for (final m in allMoves().reversed) {
      var v = 0;
      try {
        final t = Diamantes._copyOf(this);
        final steps = t.swap(m[0], m[1]);
        if (steps == null || steps.isEmpty) continue;
        var cleared = 0, direct = 0, later = 0;
        for (var i = 0; i < steps.length; i++) {
          cleared += steps[i].cleared.length;
          for (final sp in steps[i].made.values) {
            final r = rank[sp] ?? 1;
            if (i == 0) {
              if (r > direct) direct = r;
            } else if (r > later) {
              later = r;
            }
          }
        }
        v = direct * 100000 + later * 1000 + (cleared > 999 ? 999 : cleared);
      } catch (_) {
        v = 0; // si el ensayo falla, esa jugada vale como una común
      }
      if (v > bestV) {
        bestV = v;
        best = m;
      }
    }
    return best ?? hint();
  }

  /// Una jugada posible [a, b], o null si no queda ninguna.
  List<int>? hint() {
    // de abajo hacia arriba: las jugadas de abajo mueven más el tablero (y es donde uno mira primero)
    for (var i = cells - 1; i >= 0; i--) {
      if (col(i) < n - 1 && canSwap(i, i + 1)) return [i, i + 1];
      if (row(i) < n - 1 && canSwap(i, i + n)) return [i, i + n];
    }
    return null;
  }

  List<List<int>> allMoves() => [
        for (var i = 0; i < cells; i++) ...[
          if (col(i) < n - 1 && canSwap(i, i + 1)) [i, i + 1],
          if (row(i) < n - 1 && canSwap(i, i + n)) [i, i + n],
        ]
      ];

  /// Intercambia dos gemas vecinas. Devuelve los pasos (cascadas) o null si el cambio no sirve.
  /// Activa la especial de [c] ahí mismo, sin moverla (tocándola dos veces). Cuenta como una jugada.
  /// El cubo, como no tiene una gema al lado que le diga el color, se lleva el que más hay.
  List<GemStep>? fire(int c) {
    if (c < 0 || c >= cells || !open(c) || ice[c] > 0 || !_loose(c)) return null;
    moves++;
    if (color[c] == cube) {
      final top = _topColor();
      special[c] = 0;
      return _resolve(const {}, forced: {c, for (var i = 0; i < cells; i++) if (open(i) && color[i] == top) i}, firstFx: [(3, c)]);
    }
    return _resolve(const {}, forced: {c});
  }

  List<GemStep>? swap(int a, int b) {
    if (!canSwap(a, b)) return null;
    moves++;
    final la = _loose(a), lb = _loose(b);
    if (la && lb) return _combo(a, b);
    if (color[a] == cube || color[b] == cube) {
      // cubo con una gema común: se lleva todas las de ese color
      final other = color[color[a] == cube ? b : a];
      final forced = <int>{a, b, for (var i = 0; i < cells; i++) if (open(i) && color[i] == other) i};
      // el cubo se gasta: deja de ser especial para que no se dispare otra vez
      for (final x in [a, b]) {
        if (color[x] == cube) special[x] = 0;
      }
      return _resolve(const {}, forced: forced, firstFx: [(3, color[a] == cube ? a : b)]);
    }
    if (la || lb) {
      // cualquier otra especial: se mueve y se activa en la casilla a la que llega
      final dest = la ? b : a;
      _swapCells(a, b);
      return _resolve(const {}, forced: {dest});
    }
    _swapCells(a, b);
    return _resolve({a, b});
  }

  int _topColor() {
    final count = List.filled(colors, 0);
    for (var i = 0; i < cells; i++) {
      final x = color[i];
      if (x >= 0 && x < colors && ice[i] == 0) count[x]++;
    }
    var top = 0;
    for (var k = 1; k < colors; k++) {
      if (count[k] > count[top]) top = k;
    }
    return top;
  }

  /// Las casillas que rompen dos especiales combinadas en [c] (sin contar al cubo, que va aparte):
  /// cohete + cohete: la fila y la columna · cohete + bomba (o llama): 3 filas y 3 columnas ·
  /// bomba + bomba: una explosión grande · supernova + supernova: todo el tablero ·
  /// cualquier otra pareja: lo que rompe cada una, agrandado.
  Set<int> comboCells(int c, int sa, int sb) {
    bool rocket(int s) => s == rocketH || s == rocketV;
    bool boom(int s) => s == bomb || s == flame;
    if (rocket(sa) && rocket(sb)) return blast(c, star).toSet();
    if ((rocket(sa) && boom(sb)) || (boom(sa) && rocket(sb))) return blast(c, nova).toSet();
    if (sa == nova && sb == nova) return {for (var i = 0; i < cells; i++) if (open(i)) i};
    if (boom(sa) && boom(sb)) {
      final cx = col(c), cy = row(c);
      return {
        for (var dy = -3; dy <= 3; dy++)
          for (var dx = -3; dx <= 3; dx++)
            if (dx.abs() + dy.abs() <= 4 && cx + dx >= 0 && cx + dx < n && cy + dy >= 0 && cy + dy < n && open((cy + dy) * n + cx + dx)) (cy + dy) * n + cx + dx
      };
    }
    return {...blast(c, sa, boost: true), ...blast(c, sb, boost: true)};
  }

  /// Dos especiales que se cambian entre sí: la que se mueve ([a]) cae sobre la otra ([b]) y se combinan ahí.
  List<GemStep> _combo(int a, int b) {
    final sa = color[a] == cube ? hyper : special[a], sb = color[b] == cube ? hyper : special[b];
    if (sa == hyper && sb == hyper) {
      // dos cubos: todo el tablero
      special[a] = special[b] = 0;
      return _resolve(const {}, forced: {for (var i = 0; i < cells; i++) if (open(i)) i}, firstFx: [(3, a), (3, b)]);
    }
    if (sa == hyper || sb == hyper) {
      // cubo con otra especial: todas las gemas del color que más hay se vuelven esa especial, y se disparan
      final cubeAt = sa == hyper ? a : b, sp = sa == hyper ? sb : sa;
      final top = _topColor();
      final forced = <int>{a, b};
      var k = 0;
      for (var i = 0; i < cells; i++) {
        if (!open(i) || color[i] != top) continue;
        forced.add(i);
        if (ice[i] > 0) continue; // las trabadas solo pierden el hielo
        // los cohetes salen uno acostado y uno parado, para repartir
        special[i] = sp == rocketH || sp == rocketV ? (k++ % 2 == 0 ? rocketH : rocketV) : sp;
        color[i] = sp == bomb ? bombC : spC;
      }
      special[cubeAt] = 0;
      return _resolve(const {}, forced: forced, firstFx: [(3, cubeAt)]);
    }
    final area = comboCells(b, sa, sb);
    special[a] = special[b] = 0; // ya se gastaron las dos: lo que rompen va en [area]
    bool rocket(int s) => s == rocketH || s == rocketV;
    bool boom(int s) => s == bomb || s == flame;
    final fx = rocket(sa) && rocket(sb)
        ? [(star, b)]
        : ((rocket(sa) && boom(sb)) || (boom(sa) && rocket(sb)))
            ? [(nova, b), (bomb, b)]
            : (sa == nova && sb == nova ? [(nova, b), (3, b)] : [(sa, b), (sb, b)]);
    return _resolve(const {}, forced: {a, b, ...area}, firstFx: fx);
  }

  List<GemStep> _resolve(Set<int> moved, {Set<int>? forced, List<(int, int)>? firstFx, Set<int> boost = const {}}) {
    final steps = <GemStep>[];
    var chain = 0;
    var chainColored = 0;
    while (chain < 60) {
      final made = <int, int>{};
      final cleared = <int>{};
      final fx = <(int, int)>[...?firstFx];
      firstFx = null;
      if (forced != null) {
        cleared.addAll(forced);
        forced = null;
      } else {
        final rs = runs();
        if (rs.isEmpty) break;
        final lines = [for (final r in rs) if (!isSquare(r)) r];
        final at = <int, List<List<int>>>{}; // casilla → las líneas en las que está
        for (final r in rs) {
          cleared.addAll(r);
        }
        for (final r in lines) {
          for (final i in r) {
            (at[i] ??= []).add(r);
          }
        }
        int pick(List<int> r) => r.firstWhere(moved.contains, orElse: () => r[1]);
        // seis o más en línea: supernova; cinco: cubo
        for (final r in lines) {
          if (r.length >= 6) {
            made[pick(r)] = nova;
          } else if (r.length == 5) {
            made[pick(r)] = hyper;
          }
        }
        // cruce de dos líneas: en esquina (L) de 3 y 3, bomba; una L más grande, estrella; por el medio
        // (T o cruz), aspa; y si es grande (7 o más), supernova. Vale para cualquier dirección.
        for (final e in at.entries) {
          if (e.value.length < 2 || made.containsKey(e.key)) continue;
          final total = e.value[0].length + e.value[1].length - 1;
          final middle = e.value.any((r) => r.first != e.key && r.last != e.key);
          made[e.key] = total >= 7 ? nova : (middle ? cross : (total == 5 ? bomb : star));
        }
        // cuatro en línea (si esa línea no dejó ya otra cosa): cohete. Línea acostada, cohete acostado
        // (limpia la fila); línea parada, cohete parado (limpia la columna). En diagonal: la que baja
        // hacia la derecha deja el acostado y la otra, el parado. La bomba sale del cuadrado de 2×2.
        for (final r in lines) {
          if (r.length != 4 || r.any(made.containsKey)) continue;
          final step = r[1] - r[0];
          made[pick(r)] = step == 1 || step == n + 1 ? rocketH : rocketV;
        }
        // cuadrado de 2×2 (si no es parte de una línea): bomba
        for (final r in rs) {
          if (isSquare(r) && !r.any(made.containsKey) && !r.any(at.containsKey)) made[pick(r)] = bomb;
        }
        // Las cadenas también dejan especiales, pero con medida para que una jugada no se vuelva interminable:
        // como mucho dos por paso (las mejores) y, de las que explotan solas al alinearse (estrella, aspa,
        // supernova), una sola por jugada si nacen en cadena. Bombas y cubos no explotan solos: esos van siempre.
        if (chain > 0) {
          made.removeWhere((k, v) {
            if (v == bomb || v == hyper) return false;
            if (chainColored >= 1) return true;
            chainColored++;
            return false;
          });
        }
        if (made.length > 2) {
          const rank = {nova: 5, hyper: 4, cross: 3, star: 2, rocketH: 2, rocketV: 2, bomb: 1, flame: 1};
          final keep = (made.keys.toList()..sort((a, b) => (rank[made[b]] ?? 0) - (rank[made[a]] ?? 0))).take(2).toSet();
          made.removeWhere((k, _) => !keep.contains(k));
        }
      }
      chain++;
      final beforeI = [...ice];
      // las especiales que se van, se disparan (y pueden disparar a otras)
      final queue = [...cleared];
      while (queue.isNotEmpty) {
        final c = queue.removeLast();
        final sp = special[c];
        if (ice[c] > 0) continue; // trabada: solo se le rompe el hielo
        if (sp == 0 && color[c] != cube) continue;
        final extra = <int>[];
        if (sp != 0 && sp != hyper) {
          fx.add((sp, c));
          extra.addAll(blast(c, sp, boost: boost.contains(c)));
        } else if (sp == hyper) {
          // un cubo alcanzado por una explosión: se lleva el color que más hay
          fx.add((3, c));
          final top = _topColor();
          for (var i = 0; i < cells; i++) {
            if (color[i] == top) extra.add(i);
          }
        }
        special[c] = 0; // ya se disparó
        for (final e in extra) {
          if (cleared.add(e)) queue.add(e);
        }
      }
      // las trabadas no se van: pierden una capa de hielo
      final thawed = <int>{};
      cleared.removeWhere((c) {
        if (ice[c] <= 0) return false;
        ice[c]--;
        thawed.add(c);
        return true;
      });
      made.removeWhere((k, _) => thawed.contains(k));
      // una gema recién creada en una casilla que además explotó, igual queda
      final beforeC = [...color], beforeS = [...special];
      var pts = 10 * cleared.length * (chain > 5 ? 5 : chain) + 5 * thawed.length;
      for (final v in made.values) {
        pts += const {hyper: 100, nova: 150, cross: 60, star: 50, bomb: 40, rocketH: 40, rocketV: 40}[v] ?? 20;
      }
      for (final c in cleared) {
        final m = made[c];
        if (m != null) {
          special[c] = m;
          color[c] = m == hyper ? cube : (m == bomb ? bombC : spC); // las especiales no tienen color
        } else {
          color[c] = -1;
          special[c] = 0;
        }
      }
      gems += cleared.length - made.length;
      // caen y entran nuevas por arriba
      final fromRow = List.filled(cells, 0);
      for (var x = 0; x < n; x++) {
        // las casillas de la columna (sin los huecos), de arriba hacia abajo: las gemas pasan de largo los huecos
        final ys = [for (var y = 0; y < n; y++) if (open(y * n + x)) y];
        var w = ys.length - 1;
        for (var k = ys.length - 1; k >= 0; k--) {
          final i = ys[k] * n + x;
          if (color[i] < 0) continue;
          final t = ys[w] * n + x;
          final c = color[i], s = special[i], ic = ice[i];
          color[i] = -1;
          special[i] = 0;
          ice[i] = 0;
          color[t] = c;
          special[t] = s;
          ice[t] = ic;
          fromRow[t] = ys[k];
          w--;
        }
        final missing = w + 1;
        for (var k = w; k >= 0; k--) {
          final t = ys[k] * n + x;
          // (al ensayar una jugada, lo que entra de arriba no se conoce: va un valor que no combina con nada)
          color[t] = _trial ? 1000 + (_trialN++) : _r.nextInt(palette);
          special[t] = 0;
          ice[t] = 0;
          fromRow[t] = k - missing; // entran desde arriba del tablero, en fila
        }
      }
      score += pts;
      if (chain > bestChain) bestChain = chain;
      steps.add(GemStep(beforeC, beforeS, cleared, made, [...color], [...special], fromRow, pts, chain, fx, beforeI, [...ice], thawed));
      moved = const {};
      boost = const {};
    }
    // por las dudas (una cadena larguísima): que nunca quede una línea armada sin resolver
    for (var fix = 0; fix < 400; fix++) {
      final rs = runs();
      if (rs.isEmpty) break;
      for (final r in rs) {
        color[r[1]] = (color[r[1]] + 1 + _r.nextInt(colors - 1)) % colors;
      }
    }
    if (steps.isNotEmpty) steps.last.afterColor.setAll(0, color); // que lo último que se muestra sea lo que quedó
    return steps;
  }

  /// Mezcla el tablero cuando no quedan jugadas (las especiales viajan con su gema).
  // ── ayudas ──

  /// Martillo: rompe una casilla (si es una especial, se dispara; si está trabada, le saca una capa).
  List<GemStep> hammer(int c) => !open(c) || color[c] < 0 ? [] : _resolve(const {}, forced: {c});

  /// Rayo: se lleva todas las gemas del color de [c].
  List<GemStep> zap(int c) {
    final k = color[c];
    if (k < 0 || k >= colors) return [];
    return _resolve(const {}, forced: {for (var i = 0; i < cells; i++) if (color[i] == k) i}, firstFx: [(3, c)]);
  }

  /// Imán: todas las gemas del color de [c] se vienen a su alrededor (las trabadas no se mueven).
  /// Qué gema fue a dónde en el último imán (para animar el vuelo).
  final Map<int, int> lastFly = {};

  List<GemStep> magnet(int c) {
    lastFly.clear();
    final k = color[c];
    if (k < 0 || k >= colors) return [];
    int far(int i) {
      final dx = col(i) - col(c), dy = row(i) - row(c);
      return max(dx.abs(), dy.abs()) * 1000 + dx * dx + dy * dy;
    }

    final targets = [for (var i = 0; i < cells; i++) if (open(i) && i != c && ice[i] == 0) i]..sort((a, b) => far(a) - far(b));
    final mine = [for (final i in targets) if (color[i] == k) i];
    final want = targets.take(mine.length).toSet();
    final src = [for (final i in mine) if (!want.contains(i)) i];
    final dst = [for (final i in want) if (color[i] != k) i];
    for (var j = 0; j < min(src.length, dst.length); j++) {
      _swapCells(src[j], dst[j]);
      lastFly[src[j]] = dst[j];
      lastFly[dst[j]] = src[j];
    }
    return _resolve({c});
  }

  void reshuffle() {
    for (var tries = 0; tries < 300; tries++) {
      final spots = [for (var i = 0; i < cells; i++) if (open(i)) i];
      final order = [...spots]..shuffle(_r);
      final c = [for (final i in order) color[i]], s = [for (final i in order) special[i]], ic = [for (final i in order) ice[i]];
      for (var k = 0; k < spots.length; k++) {
        color[spots[k]] = c[k];
        special[spots[k]] = s[k];
        ice[spots[k]] = ic[k];
      }
      if (runs().isEmpty && hint() != null) return;
    }
    _fresh();
  }
}
