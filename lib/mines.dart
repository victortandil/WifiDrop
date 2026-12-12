import 'dart:math';

/// Buscaminas.
/// · De 2 a 4 (por turnos): todos destapan en el mismo tablero. Cada casilla segura que se
///   abre suma 1 punto a quien la abrió; pisar una mina resta [penalty] y la mina queda a la
///   vista. Termina cuando se abren todas las seguras: gana quien tiene más puntos.
/// · Clásico (1 jugador): pisar una mina pierde, abrir todas las seguras gana.
/// La primera casilla nunca es mina (las minas se ponen después del primer toque, con [seed]).
class Mines {
  static const penalty = 10;
  final int players, rows, cols, mines, seed;
  late List<bool> mine;
  bool placed = false;
  late List<int> opened; // -1 tapada · asiento que la abrió
  late List<int> adj;
  late List<int> score;
  final List<int> booms = []; // minas que explotaron
  int turn = 0;
  int? winner; // asiento; -1 = empate (o perdiste, en el clásico)
  String endReason = '';
  final List<List<int>> history = [];
  final List<int> movers = [];
  int lastCell = -1;

  Mines(this.players, this.rows, this.cols, this.mines, this.seed) {
    mine = List.filled(rows * cols, false);
    opened = List.filled(rows * cols, -1);
    adj = List.filled(rows * cols, 0);
    score = List.filled(max(1, players), 0);
  }

  /// Tamaños: clásico 0 fácil 9×9/10, 1 medio 16×16/40, 2 difícil 30×16/99;
  /// por turnos: 2 → 12×12/24, 3 o 4 → 16×16/45.
  factory Mines.create(int players, int seed, {int level = 1}) {
    if (players == 1) {
      return switch (level) { 0 => Mines(1, 9, 9, 10, seed), 2 => Mines(1, 30, 16, 99, seed), _ => Mines(1, 16, 16, 40, seed) };
    }
    return players == 2 ? Mines(2, 12, 12, 24, seed) : Mines(players, 16, 16, 45, seed);
  }

  bool get over => winner != null;
  bool get classic => players == 1;
  int get safeLeft => [for (var i = 0; i < mine.length; i++) if (!mine[i] && opened[i] < 0) i].length;

  Iterable<int> around(int cell) sync* {
    final r = cell ~/ cols, c = cell % cols;
    for (var dr = -1; dr <= 1; dr++) {
      for (var dc = -1; dc <= 1; dc++) {
        if (dr == 0 && dc == 0) continue;
        final rr = r + dr, cc = c + dc;
        if (rr >= 0 && rr < rows && cc >= 0 && cc < cols) yield rr * cols + cc;
      }
    }
  }

  void _place(int first) {
    final r = Random(seed);
    final avoid = {first, ...around(first)};
    final cells = [for (var i = 0; i < rows * cols; i++) if (!avoid.contains(i)) i]..shuffle(r);
    for (final i in cells.take(mines)) {
      mine[i] = true;
    }
    for (var i = 0; i < mine.length; i++) {
      adj[i] = around(i).where((j) => mine[j]).length;
    }
    placed = true;
  }

  /// Destapa [cell] (m = [casilla]). False si no vale.
  bool apply(int seat, List<int> m) {
    if (over || seat != turn || m.isEmpty) return false;
    final cell = m[0];
    if (cell < 0 || cell >= opened.length || opened[cell] >= 0) return false;
    if (!placed) _place(cell);
    history.add([cell]);
    movers.add(seat);
    lastCell = cell;
    if (mine[cell]) {
      opened[cell] = seat;
      booms.add(cell);
      if (classic) {
        winner = -1;
        endReason = '¡Pisaste una mina!';
        return true;
      }
      score[seat] -= penalty;
    } else {
      // abre la casilla y, si es un cero, todo lo que la rodea
      final stack = [cell];
      while (stack.isNotEmpty) {
        final i = stack.removeLast();
        if (opened[i] >= 0 || mine[i]) continue;
        opened[i] = seat;
        score[seat]++;
        if (adj[i] == 0) stack.addAll(around(i).where((j) => opened[j] < 0));
      }
    }
    if (safeLeft == 0) {
      if (classic) {
        winner = 0;
        endReason = '¡Despejaste todo el campo!';
      } else {
        final top = score.reduce(max);
        final who = [for (var s = 0; s < players; s++) if (score[s] == top) s];
        winner = who.length == 1 ? who.first : -1;
        endReason = 'se abrieron todas las casillas seguras';
      }
      return true;
    }
    if (!classic) turn = (turn + 1) % players;
    return true;
  }

  static Mines replay(int players, int seed, int level, List moves) {
    final g = Mines.create(players, seed, level: level);
    for (final m in moves) {
      if (!g.apply(g.turn, [((m as List).first as num).toInt()])) break;
    }
    return g;
  }

  int lastTurnStart(int seat) => movers.lastIndexOf(seat);

  /// Lo que se puede deducir mirando el tablero (como lo vería una persona):
  /// casillas tapadas seguras y casillas que seguro son minas.
  (Set<int>, Set<int>) deduce() {
    final safe = <int>{}, known = <int>{...booms};
    var changed = true;
    while (changed) {
      changed = false;
      for (var i = 0; i < opened.length; i++) {
        if (opened[i] < 0 || mine[i] || adj[i] == 0) continue;
        final hidden = [for (final j in around(i)) if (opened[j] < 0) j];
        final k = hidden.where(known.contains).length + around(i).where((j) => booms.contains(j)).length;
        final unknown = hidden.where((j) => !known.contains(j) && !safe.contains(j)).toList();
        if (unknown.isEmpty) continue;
        if (k == adj[i]) {
          safe.addAll(unknown);
          changed = true;
        } else if (adj[i] - k == unknown.length) {
          known.addAll(unknown);
          changed = true;
        }
      }
    }
    return (safe, known.difference({...booms}));
  }

  /// Jugada de la compu: 0 fácil, 1 normal, 2 difícil.
  List<int>? cpu(int seat, Random r, {int level = 1}) {
    final hidden = [for (var i = 0; i < opened.length; i++) if (opened[i] < 0) i];
    if (hidden.isEmpty) return null;
    if (!placed) return [rows ~/ 2 * cols + cols ~/ 2];
    if (level == 0 && r.nextInt(3) == 0) return [hidden[r.nextInt(hidden.length)]];
    final (safe, known) = deduce();
    if (safe.isNotEmpty) {
      final l = safe.toList();
      if (level == 2) {
        // la segura que más abre (un cero abre más)
        l.sort((a, b) => adj[a].compareTo(adj[b]));
        return [l.first];
      }
      return [l[r.nextInt(l.length)]];
    }
    final cand = hidden.where((i) => !known.contains(i)).toList();
    if (cand.isEmpty) return [hidden[r.nextInt(hidden.length)]];
    if (level == 0) return [cand[r.nextInt(cand.length)]];
    // la que parece menos peligrosa
    final left = mines - booms.length - known.length;
    final density = left / max(1, cand.length);
    double risk(int c) {
      var p = density;
      for (final j in around(c)) {
        if (opened[j] < 0 || mine[j] || adj[j] == 0) continue;
        final hid = [for (final x in around(j)) if (opened[x] < 0) x];
        final k = hid.where(known.contains).length + around(j).where(booms.contains).length;
        final unk = hid.where((x) => !known.contains(x)).length;
        if (unk > 0) p = max(p, (adj[j] - k) / unk);
      }
      return p + r.nextDouble() * (level == 2 ? .01 : .08);
    }

    cand.sort((a, b) => risk(a).compareTo(risk(b)));
    return [cand.first];
  }
}
