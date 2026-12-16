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
  GemStep(this.color, this.special, this.cleared, this.made, this.afterColor, this.afterSpecial, this.fromRow, this.points, this.chain, this.fx);
}

/// Diamantes: tablero de 8×8; se intercambian dos gemas vecinas para alinear tres o más iguales.
/// Cuatro en línea dejan una gema de llama (explota 3×3), una L o T deja una estrella (limpia fila y columna)
/// y cinco en línea dejan un cubo (comodín: se lleva todas las del color con el que se lo cambia).
class Diamantes {
  static const n = 8, cells = 64, colors = 7, cube = 7;
  static const flame = 1, star = 2, hyper = 3;

  /// Casilla que no existe (el tablero puede tener huecos según su forma).
  static const hole = -2;

  /// Formas de tablero: '#' es casilla, '.' es hueco.
  static const shapes = [
    '################################################################',
    '.######.' '########' '########' '########' '########' '########' '########' '.######.',
    '########' '########' '########' '###..###' '###..###' '########' '########' '########',
    '..####..' '..####..' '########' '########' '########' '########' '..####..' '..####..',
    '###..###' '########' '########' '.######.' '.######.' '########' '########' '###..###',
    '########' '########' '##.##.##' '########' '########' '##.##.##' '########' '########',
    '..####..' '.######.' '########' '########' '########' '########' '.######.' '..####..',
    '########' '#.####.#' '########' '###..###' '###..###' '########' '#.####.#' '########',
    '#..##..#' '########' '########' '########' '########' '########' '########' '#..##..#',
    '...##...' '..####..' '.######.' '########' '########' '.######.' '..####..' '...##...',
  ];
  final int seed, shape;
  bool open(int i) => shapes[shape].codeUnitAt(i) == 35;
  late final Random _r;
  final List<int> color = List.filled(cells, 0), special = List.filled(cells, 0);
  int score = 0, moves = 0, gems = 0, bestChain = 0;

  Diamantes(this.seed, {int shape = 0}) : shape = shape % shapes.length {
    _r = Random(seed * 7919 + 13);
    _fresh();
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
        while (true) {
          final c = _r.nextInt(colors);
          final x = col(i), y = row(i);
          if (x >= 2 && color[i - 1] == c && color[i - 2] == c) continue;
          if (y >= 2 && color[i - n] == c && color[i - 2 * n] == c) continue;
          color[i] = c;
          break;
        }
      }
      if (hint() != null) return;
    }
  }

  /// Todas las líneas de tres o más iguales (horizontales y verticales).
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
        if (c >= 0 && c != cube && e - x >= 3) out.add([for (var k = x; k < e; k++) y * n + k]);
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
        if (c >= 0 && c != cube && e - y >= 3) out.add([for (var k = y; k < e; k++) k * n + x]);
        y = e;
      }
    }
    return out;
  }

  /// ¿La gema de [i] forma parte de una línea de tres o más?
  bool _lineAt(int i) {
    final c = color[i];
    if (c < 0 || c == cube) return false;
    final x = col(i), y = row(i);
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
  }

  /// ¿Cambiar [a] con [b] sirve? (forma una línea, o uno de los dos es un cubo)
  bool canSwap(int a, int b) {
    if (!adjacent(a, b) || color[a] < 0 || color[b] < 0) return false;
    if (color[a] == cube || color[b] == cube) return true;
    _swapCells(a, b);
    final ok = _lineAt(a) || _lineAt(b);
    _swapCells(a, b);
    return ok;
  }

  /// Cuántas gemas se irían de entrada con ese cambio (para que la compu elija).
  int gain(int a, int b) {
    if (!adjacent(a, b) || color[a] < 0 || color[b] < 0) return 0;
    if (color[a] == cube || color[b] == cube) {
      final other = color[a] == cube ? color[b] : color[a];
      return other == cube ? cells : color.where((c) => c == other).length + 1;
    }
    _swapCells(a, b);
    final set = <int>{for (final r in runs()) ...r};
    final v = (_lineAt(a) || _lineAt(b)) ? set.length : 0;
    _swapCells(a, b);
    return v;
  }

  /// Una jugada posible [a, b], o null si no queda ninguna.
  List<int>? hint() {
    for (var i = 0; i < cells; i++) {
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
  List<GemStep>? swap(int a, int b) {
    if (!canSwap(a, b)) return null;
    moves++;
    if (color[a] == cube || color[b] == cube) {
      // cubo: se lleva todas las del color de la otra gema (dos cubos: todo el tablero)
      final other = color[a] == cube ? color[b] : color[a];
      final forced = <int>{a, b};
      for (var i = 0; i < cells; i++) {
        if (open(i) && (other == cube || color[i] == other)) forced.add(i);
      }
      // el cubo se gasta: deja de ser especial para que no se dispare otra vez
      for (final x in [a, b]) {
        if (color[x] == cube) special[x] = 0;
      }
      return _resolve(const {}, forced: forced, firstFx: [(3, color[a] == cube ? a : b)]);
    }
    _swapCells(a, b);
    return _resolve({a, b});
  }

  List<GemStep> _resolve(Set<int> moved, {Set<int>? forced, List<(int, int)>? firstFx}) {
    final steps = <GemStep>[];
    var chain = 0;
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
        final seen = <int, int>{}; // casilla → en cuántas líneas está
        for (final r in rs) {
          for (final i in r) {
            seen[i] = (seen[i] ?? 0) + 1;
          }
          cleared.addAll(r);
        }
        int pick(List<int> r) => r.firstWhere(moved.contains, orElse: () => r[1]);
        // cinco o más en línea: cubo
        for (final r in rs) {
          if (r.length >= 5) made[pick(r)] = hyper;
        }
        // cruce de dos líneas (L o T): estrella
        for (final e in seen.entries) {
          if (e.value >= 2) made.putIfAbsent(e.key, () => star);
        }
        // cuatro en línea (si esa línea no dejó ya otra cosa): llama
        for (final r in rs) {
          if (r.length == 4 && !r.any(made.containsKey)) made[pick(r)] = flame;
        }
      }
      chain++;
      // las especiales que se van, se disparan (y pueden disparar a otras)
      final queue = [...cleared];
      while (queue.isNotEmpty) {
        final c = queue.removeLast();
        final sp = special[c];
        if (sp == 0 && color[c] != cube) continue;
        final extra = <int>[];
        if (sp == flame) {
          fx.add((1, c));
          for (var dy = -1; dy <= 1; dy++) {
            for (var dx = -1; dx <= 1; dx++) {
              final x = col(c) + dx, y = row(c) + dy;
              if (x >= 0 && x < n && y >= 0 && y < n && open(y * n + x)) extra.add(y * n + x);
            }
          }
        } else if (sp == star) {
          fx.add((2, c));
          for (var k = 0; k < n; k++) {
            for (final e in [row(c) * n + k, k * n + col(c)]) {
              if (open(e)) extra.add(e);
            }
          }
        } else if (sp == hyper) {
          // un cubo alcanzado por una explosión: se lleva el color que más hay
          fx.add((3, c));
          final count = List.filled(colors, 0);
          for (final x in color) {
            if (x >= 0 && x < colors) count[x]++;
          }
          var top = 0;
          for (var k = 1; k < colors; k++) {
            if (count[k] > count[top]) top = k;
          }
          for (var i = 0; i < cells; i++) {
            if (color[i] == top) extra.add(i);
          }
        }
        special[c] = 0; // ya se disparó
        for (final e in extra) {
          if (cleared.add(e)) queue.add(e);
        }
      }
      // una gema recién creada en una casilla que además explotó, igual queda
      final beforeC = [...color], beforeS = [...special];
      var pts = 10 * cleared.length * chain;
      for (final v in made.values) {
        pts += v == hyper ? 100 : (v == star ? 50 : 20);
      }
      for (final c in cleared) {
        final m = made[c];
        if (m != null) {
          special[c] = m;
          if (m == hyper) color[c] = cube;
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
          final c = color[i], s = special[i];
          color[i] = -1;
          special[i] = 0;
          color[t] = c;
          special[t] = s;
          fromRow[t] = ys[k];
          w--;
        }
        final missing = w + 1;
        for (var k = w; k >= 0; k--) {
          final t = ys[k] * n + x;
          color[t] = _r.nextInt(colors);
          special[t] = 0;
          fromRow[t] = k - missing; // entran desde arriba del tablero, en fila
        }
      }
      score += pts;
      if (chain > bestChain) bestChain = chain;
      steps.add(GemStep(beforeC, beforeS, cleared, made, [...color], [...special], fromRow, pts, chain, fx));
      moved = const {};
    }
    return steps;
  }

  /// Mezcla el tablero cuando no quedan jugadas (las especiales viajan con su gema).
  void reshuffle() {
    for (var tries = 0; tries < 300; tries++) {
      final spots = [for (var i = 0; i < cells; i++) if (open(i)) i];
      final order = [...spots]..shuffle(_r);
      final c = [for (final i in order) color[i]], s = [for (final i in order) special[i]];
      for (var k = 0; k < spots.length; k++) {
        color[spots[k]] = c[k];
        special[spots[k]] = s[k];
      }
      if (runs().isEmpty && hint() != null) return;
    }
    _fresh();
  }
}
