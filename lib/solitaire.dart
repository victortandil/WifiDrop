import 'dart:math';

/// Solitario clásico (Klondike, se roba de a una carta).
/// Cartas 0..51: palo = id ~/ 13 (0 ♠, 1 ♥, 2 ♦, 3 ♣), número = id % 13 (0 = A … 12 = K).
/// Jugadas: [0] robar (o dar vuelta el mazo) · [1, origen, índice, destino] con origen y
/// destino 0..6 = columnas, 7 = descarte, 8..11 = pilas de cada palo.
class Klondike {
  static const waste = 7, found0 = 8;
  final int seed;
  final List<int> stock = [], discard = [];
  final List<List<int>> tab = List.generate(7, (_) => []);
  final List<int> down = List.filled(7, 0); // cartas boca abajo al fondo de cada columna
  final List<List<int>> found = List.generate(4, (_) => []);
  final List<List<int>> history = [];
  int passes = 0; // veces que se dio vuelta el mazo

  Klondike(this.seed) {
    final deck = List.generate(52, (i) => i)..shuffle(Random(seed));
    var k = 0;
    for (var c = 0; c < 7; c++) {
      for (var j = 0; j <= c; j++) {
        tab[c].add(deck[k++]);
      }
      down[c] = c;
    }
    stock.addAll(deck.sublist(k));
  }

  static int suit(int card) => card ~/ 13;
  static int rank(int card) => card % 13;
  static bool red(int card) => suit(card) == 1 || suit(card) == 2;

  int get progress => found.fold(0, (a, f) => a + f.length);
  bool get won => progress == 52;

  bool canFound(int card) => found[suit(card)].length == rank(card);

  bool canTab(int card, int col) {
    final t = tab[col];
    if (t.isEmpty) return rank(card) == 12;
    final top = t.last;
    return red(top) != red(card) && rank(top) == rank(card) + 1;
  }

  /// Carta en el origen (para el índice dado).
  int? cardAt(int src, int idx) {
    if (src < 7) return idx >= down[src] && idx < tab[src].length ? tab[src][idx] : null;
    if (src == waste) return discard.isEmpty ? null : discard.last;
    final f = found[src - found0];
    return f.isEmpty ? null : f.last;
  }

  bool valid(List<int> m) {
    if (m.isEmpty) return false;
    if (m[0] == 0) return stock.isNotEmpty || discard.isNotEmpty;
    if (m.length < 4) return false;
    final (src, idx, dst) = (m[1], m[2], m[3]);
    if (src == dst || src < 0 || src > 11 || dst < 0 || dst > 11 || dst == waste) return false;
    final card = cardAt(src, idx);
    if (card == null) return false;
    final top = src < 7 ? idx == tab[src].length - 1 : true;
    if (dst >= found0) return top && dst - found0 == suit(card) && canFound(card);
    return canTab(card, dst);
  }

  bool apply(List<int> m) {
    if (!valid(m)) return false;
    history.add(List.of(m));
    if (m[0] == 0) {
      if (stock.isEmpty) {
        stock.addAll(discard.reversed);
        discard.clear();
        passes++;
      } else {
        discard.add(stock.removeLast());
      }
      return true;
    }
    final (src, idx, dst) = (m[1], m[2], m[3]);
    List<int> moving;
    if (src < 7) {
      moving = tab[src].sublist(idx);
      tab[src].removeRange(idx, tab[src].length);
      if (tab[src].length == down[src] && down[src] > 0) down[src]--; // se da vuelta la de abajo
    } else if (src == waste) {
      moving = [discard.removeLast()];
    } else {
      moving = [found[src - found0].removeLast()];
    }
    if (dst >= found0) {
      found[dst - found0].addAll(moving);
    } else {
      tab[dst].addAll(moving);
    }
    return true;
  }

  static Klondike replay(int seed, List moves) {
    final g = Klondike(seed);
    for (final m in moves) {
      if (!g.apply([for (final x in m as List) (x as num).toInt()])) break;
    }
    return g;
  }

  /// La mejor jugada al tocar una carta: a su pila si se puede; si no, a una columna.
  List<int>? autoMove(int src, int idx) {
    final card = cardAt(src, idx);
    if (card == null) return null;
    final top = src < 7 ? idx == tab[src].length - 1 : true;
    if (top && src < found0 && canFound(card)) return [1, src, idx, found0 + suit(card)];
    // primero columnas con cartas, después una vacía (solo para un rey que deja algo atrás)
    for (final empty in [false, true]) {
      for (var c = 0; c < 7; c++) {
        if (c == src || tab[c].isEmpty != empty) continue;
        if (empty && src < 7 && idx == 0) continue; // mover un rey de una columna vacía a otra no sirve
        if (canTab(card, c)) return [1, src, idx, c];
      }
    }
    return null;
  }

  /// Todas las cartas que se pueden subir a las pilas ahora (para el botón de subir todo).
  List<int>? nextToFoundation() {
    if (discard.isNotEmpty && canFound(discard.last)) return [1, waste, discard.length - 1, found0 + suit(discard.last)];
    for (var c = 0; c < 7; c++) {
      if (tab[c].isEmpty) continue;
      final card = tab[c].last;
      if (canFound(card)) return [1, c, tab[c].length - 1, found0 + suit(card)];
    }
    return null;
  }

  /// ¿Queda alguna jugada útil? (sin contar robar del mazo)
  bool get canMoveSomething {
    if (nextToFoundation() != null) return true;
    if (discard.isNotEmpty && autoMove(waste, discard.length - 1) != null) return true;
    for (var c = 0; c < 7; c++) {
      if (down[c] > 0 && down[c] < tab[c].length && autoMove(c, down[c]) != null) return true;
    }
    return false;
  }

  /// Jugada de la compu (o null si se trabó): 0 fácil, 1 normal, 2 difícil.
  List<int>? cpu(Random r, {int level = 1}) {
    if (won) return null;
    // 1) subir a las pilas
    final f = nextToFoundation();
    if (f != null && (level > 0 || r.nextInt(3) > 0)) return f;
    // 2) mover una escalera para dar vuelta una carta tapada (la columna con más tapadas primero)
    final cols = [for (var c = 0; c < 7; c++) if (down[c] > 0 && down[c] < tab[c].length) c];
    if (level == 2) cols.sort((a, b) => down[b].compareTo(down[a]));
    for (final c in cols) {
      final m = autoMove(c, down[c]);
      if (m != null && m[3] < 7) return m;
    }
    // 3) el descarte a una columna
    if (discard.isNotEmpty) {
      final m = autoMove(waste, discard.length - 1);
      if (m != null && m[3] < 7) return m;
    }
    // 4) robar (como mucho unas vueltas al mazo)
    if ((stock.isNotEmpty || discard.isNotEmpty) && passes < (level == 0 ? 2 : 3 + level)) return [0];
    if (f != null) return f;
    return null;
  }
}
