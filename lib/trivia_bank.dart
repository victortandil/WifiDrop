import 'dart:math';

import 'trivia_otqa.dart';
import 'trivia_tables.dart';


/// Una pregunta de Sabelotodo: texto, 4 opciones (la correcta es [c]) y dificultad 1 a 3.
class TQ {
  final String cat, q;
  final List<String> o;
  final int c, d;

  /// Dos opciones incorrectas que esconde el comodín 50/50.
  final List<int> h;
  const TQ(this.cat, this.q, this.o, this.c, this.d, [this.h = const []]);

  /// Identificador estable (no cambia entre aperturas de la app).
  String get id {
    var x = 0x811c9dc5;
    for (final u in (q + o[c < 0 ? 0 : c]).codeUnits) {
      x = ((x ^ u) * 0x01000193) & 0xFFFFFFFF;
    }
    return x.toRadixString(36);
  }

  Map<String, dynamic> toJson() => {'k': cat, 'q': q, 'o': o, 'c': c, 'd': d};
  factory TQ.fromJson(Map j) => TQ('${j['k']}', '${j['q']}', [for (final x in j['o'] as List) '$x'], (j['c'] as num?)?.toInt() ?? -1, (j['d'] as num).toInt(),
      [for (final x in (j['h'] as List? ?? const [])) (x as num).toInt()]);

  /// La misma pregunta sin decir cuál es la correcta (para mandarla a los jugadores).
  Map<String, dynamic> toPublic() => {'k': cat, 'q': q, 'o': o, 'd': d, 'h': h};
}

class TCat {
  final String id, name, emoji;
  final int color; // ARGB, como Color(color)
  const TCat(this.id, this.name, this.emoji, this.color);
}

/// Banco de preguntas: cientos escritas a mano y miles generadas a partir de datos
/// firmes (países, química, inglés, cálculo, números romanos, unidades).
class TriviaBank {
  static const cats = <TCat>[
    TCat('cultura', 'Cultura general', '⭐', 0xFFF59E0B),
    TCat('historia', 'Historia', '🏛️', 0xFFB45309),
    TCat('geografia', 'Geografía', '🗺️', 0xFF0EA5E9),
    TCat('capitales', 'Capitales', '🏙️', 0xFF2563EB),
    TCat('continentes', 'Continentes', '🌍', 0xFF0D9488),
    TCat('monedas', 'Monedas', '💰', 0xFFCA8A04),
    TCat('idiomas', 'Idiomas del mundo', '🗣️', 0xFF7C3AED),
    TCat('argentina', 'Argentina', '🧉', 0xFF38BDF8),
    TCat('provincias', 'Provincias argentinas', '📍', 0xFF0284C7),
    TCat('ciencia', 'Ciencia', '🔬', 0xFF16A34A),
    TCat('quimica', 'Química', '⚗️', 0xFF059669),
    TCat('cuerpo', 'Cuerpo humano', '🫀', 0xFFDC2626),
    TCat('animales', 'Animales', '🐾', 0xFF65A30D),
    TCat('naturaleza', 'Naturaleza y clima', '🌿', 0xFF16A34A),
    TCat('espacio', 'Espacio', '🪐', 0xFF4F46E5),
    TCat('matematica', 'Cálculo mental', '🧮', 0xFFDB2777),
    TCat('romanos', 'Números romanos', '🏺', 0xFF9333EA),
    TCat('unidades', 'Medidas y unidades', '📏', 0xFF0891B2),
    TCat('ingles', 'Inglés', '🇬🇧', 0xFF1D4ED8),
    TCat('palabras', 'Sinónimos y antónimos', '🔤', 0xFFC026D3),
    TCat('ortografia', 'Ortografía', '✏️', 0xFFE11D48),
    TCat('refranes', 'Refranes', '💬', 0xFFEA580C),
    TCat('literatura', 'Literatura', '📚', 0xFF92400E),
    TCat('arte', 'Arte', '🎨', 0xFFD946EF),
    TCat('musica', 'Música', '🎵', 0xFF8B5CF6),
    TCat('cine', 'Cine y TV', '🎬', 0xFFEF4444),
    TCat('historietas', 'Historietas y dibujos', '🦸', 0xFFF97316),
    TCat('espectaculos', 'Espectáculos', '🎭', 0xFFBE185D),
    TCat('curiosos', 'Datos curiosos', '🤓', 0xFF0F766E),
    TCat('increible', 'Aunque no lo crea', '😲', 0xFFA21CAF),
    TCat('acertijos', 'Adivinanzas y acertijos', '🧩', 0xFF15803D),
    TCat('deportes', 'Deportes', '⚽', 0xFF22C55E),
    TCat('futbol', 'Fútbol argentino', '🏟️', 0xFF0EA5E9),
    TCat('autos', 'Autos y motores', '🏎️', 0xFFDC2626),
    TCat('tecnologia', 'Tecnología', '💻', 0xFF64748B),
    TCat('inventos', 'Inventos', '💡', 0xFFFACC15),
    TCat('comida', 'Comida', '🍝', 0xFFF97316),
    TCat('mitologia', 'Mitología', '⚡', 0xFF6366F1),
  ];

  static TCat cat(String id) => cats.firstWhere((c) => c.id == id, orElse: () => cats.first);

  /// Tope de preguntas por categoría, para que estén niveladas: las generadas
  /// (capitales, cálculo…) no pasan a la categoría escrita a mano más grande.
  static int maxPerCat = 360;

  static List<TQ>? _all;

  /// Todas las preguntas (se arman una sola vez).
  static List<TQ> all() => _all ??= _build();

  static Map<String, int> counts() {
    final m = <String, int>{};
    for (final q in all()) {
      m[q.cat] = (m[q.cat] ?? 0) + 1;
    }
    return m;
  }

  /// Preguntas ya salidas (la página las guarda en el aparato para no repetir entre partidas).
  static final seen = <String>{};

  /// [n] preguntas al azar de [catIds] (vacío = todas), con las opciones mezcladas,
  /// alternando categorías y sin repetir las que ya salieron (mientras haya).
  static List<TQ> pick(Set<String> catIds, int n, Random r, {int minD = 1}) {
    var pool = all().where((q) => (catIds.isEmpty || catIds.contains(q.cat)) && q.d >= minD).toList();
    if (pool.length < n) pool = all().where((q) => catIds.isEmpty || catIds.contains(q.cat)).toList();
    var fresh = pool.where((q) => !seen.contains(q.id)).toList();
    if (fresh.length < n) {
      // ya salieron casi todas: se olvidan las de este grupo y se empieza de nuevo
      final ids = {for (final q in pool) q.id};
      seen.removeWhere(ids.contains);
      fresh = pool;
    }
    // repartir entre categorías para que no salgan cinco de lo mismo seguidas
    final byCat = <String, List<TQ>>{};
    for (final q in fresh..shuffle(r)) {
      byCat.putIfAbsent(q.cat, () => []).add(q);
    }
    final keys = byCat.keys.toList()..shuffle(r);
    final out = <TQ>[];
    var i = 0;
    while (out.length < n && byCat.values.any((l) => l.isNotEmpty)) {
      final l = byCat[keys[i % keys.length]]!;
      if (l.isNotEmpty) out.add(l.removeLast());
      i++;
    }
    for (final q in out) {
      seen.add(q.id);
    }
    while (seen.length > 12000) {
      seen.remove(seen.first);
    }
    return [for (final q in out) shuffled(q, r)];
  }

  /// Mezcla las opciones manteniendo cuál es la correcta.
  static TQ shuffled(TQ q, Random r) {
    final idx = [0, 1, 2, 3]..shuffle(r);
    final c = idx.indexOf(q.c);
    final wrong = [0, 1, 2, 3]..remove(c)..shuffle(r);
    return TQ(q.cat, q.q, [for (final i in idx) q.o[i]], c, q.d, wrong.take(2).toList());
  }

  // ---------------- armado ----------------
  static List<TQ> _build() {
    final out = <TQ>[];
    final r = Random(20261212);
    _curated(out);
    _tables(out, Random(31));
    _sequences(out, Random(41));
    _countries(out, r);
    _provinces(out, r);
    _elements(out, r);
    _english(out, r);
    _math(out, Random(7));
    _roman(out, Random(11));
    _units(out, Random(13));
    // sin preguntas repetidas (la primera gana: lo escrito a mano va antes que lo generado)
    const generic = {'¿Cuál está bien escrita?', '¿Qué palabra lleva tilde?', '¿Qué palabra NO lleva tilde?'};
    final texts = <String>{};
    out.retainWhere((q) => generic.contains(q.q) || texts.add('${q.q.toLowerCase()}|${q.o[q.c].toLowerCase()}'));
    // que ninguna categoría generada tape a las demás: tope por categoría
    final byCat = <String, List<TQ>>{};
    for (final q in out) {
      byCat.putIfAbsent(q.cat, () => []).add(q);
    }
    final capped = <TQ>[];
    final cr = Random(99);
    for (final l in byCat.values) {
      if (l.length > maxPerCat) l.shuffle(cr);
      capped.addAll(l.take(maxPerCat));
    }
    return capped;
  }

  static final handWritten = <String>{};

  /// Tablas de datos "clave|valor": cada fila da una pregunta (y otra al revés),
  /// con opciones incorrectas sacadas de la misma tabla, así son del mismo tipo.
  /// "@pregunta con {k}|pregunta al revés con {v}|dificultad" define la plantilla;
  /// cada fila: clave|valor[|dificultad[|grupo]] (el grupo hace las opciones más parecidas).
  static void _tables(List<TQ> out, Random r) {
    String cat = 'cultura';
    var fwd = '', rev = '';
    var d0 = 2;
    final rows = <List<String>>[];
    void flush() {
      if (rows.isEmpty) return;
      for (final row in rows) {
        final k = row[0], v = row[1];
        final d = (row.length > 2 ? int.tryParse(row[2]) : null) ?? d0;
        final g = row.length > 3 ? row[3] : '';
        final sameG = [for (final o in rows) if (g.isNotEmpty && o.length > 3 && o[3] == g) o];
        if (fwd.isNotEmpty) {
          final near = [for (final o in sameG) if (o[1] != v) o[1]];
          final all = [for (final o in rows) if (o[1] != v) o[1]];
          final w = _wrong(v, near, all, r);
          if (w.length == 3) out.add(TQ(cat, fwd.replaceAll('{k}', k).replaceAll('{v}', v), [v, ...w], 0, d));
        }
        if (rev.isNotEmpty) {
          // al revés, las opciones no pueden tener el mismo valor (sería otra respuesta válida)
          final near = [for (final o in sameG) if (o[1] != v && o[0] != k) o[0]];
          final all = [for (final o in rows) if (o[1] != v && o[0] != k) o[0]];
          final w = _wrong(k, near, all, r);
          if (w.length == 3) out.add(TQ(cat, rev.replaceAll('{k}', k).replaceAll('{v}', v), [k, ...w], 0, min(3, d)));
        }
      }
      handWritten.add(cat);
      rows.clear();
    }

    for (final ln in tablesData.split('\n')) {
      if (ln.trim().isEmpty) continue;
      if (ln.startsWith('## ')) {
        flush();
        cat = ln.substring(3).trim();
        continue;
      }
      if (ln.startsWith('@')) {
        flush();
        final p = ln.substring(1).split('|');
        fwd = p[0].trim();
        rev = p.length > 1 ? p[1].trim() : '';
        d0 = p.length > 2 ? int.tryParse(p[2].trim()) ?? 2 : 2;
        continue;
      }
      final p = [for (final x in ln.split('|')) x.trim()];
      if (p.length >= 2) rows.add(p);
    }
    flush();
  }

  /// Series de números: ¿qué número sigue?
  static void _sequences(List<TQ> out, Random r) {
    final made = <String>{};
    for (var i = 0; i < 900 && made.length < 330; i++) {
      final kind = i % 8;
      late List<int> seq;
      late int next;
      late int d;
      switch (kind) {
        case 0: // suma fija
          final a = 1 + r.nextInt(30), s = 2 + r.nextInt(12);
          seq = [for (var k = 0; k < 5; k++) a + s * k];
          next = a + s * 5;
          d = 1;
        case 1: // resta fija
          final a = 80 + r.nextInt(120), s = 3 + r.nextInt(12);
          seq = [for (var k = 0; k < 5; k++) a - s * k];
          next = a - s * 5;
          d = 1;
        case 2: // multiplica
          final a = 1 + r.nextInt(5), m = 2 + r.nextInt(2);
          seq = [for (var k = 0; k < 5; k++) a * pow(m, k).toInt()];
          next = a * pow(m, 5).toInt();
          d = 2;
        case 3: // diferencias crecientes
          final a = 1 + r.nextInt(10), s = 1 + r.nextInt(4);
          seq = [a];
          for (var k = 1; k < 6; k++) {
            seq.add(seq.last + s * k);
          }
          next = seq.removeLast();
          d = 2;
        case 4: // cuadrados desde n
          final a = 1 + r.nextInt(8);
          seq = [for (var k = 0; k < 5; k++) (a + k) * (a + k)];
          next = (a + 5) * (a + 5);
          d = 2;
        case 5: // tipo Fibonacci
          final a = 1 + r.nextInt(5), b = a + 1 + r.nextInt(5);
          seq = [a, b];
          for (var k = 0; k < 4; k++) {
            seq.add(seq[seq.length - 1] + seq[seq.length - 2]);
          }
          next = seq.removeLast();
          d = 3;
        case 6: // alterna +a, -b
          final a = 20 + r.nextInt(30), up = 4 + r.nextInt(8), down = 1 + r.nextInt(up - 1);
          seq = [a];
          for (var k = 0; k < 5; k++) {
            seq.add(seq.last + (k.isEven ? up : -down));
          }
          next = seq.removeLast();
          d = 3;
        default: // por 2 más 1
          final a = 1 + r.nextInt(6);
          seq = [a];
          for (var k = 0; k < 5; k++) {
            seq.add(seq.last * 2 + 1);
          }
          next = seq.removeLast();
          d = 3;
      }
      final key = seq.join(',');
      if (!made.add(key)) continue;
      final opts = <int>{next};
      final step = (seq.last - seq[seq.length - 2]).abs();
      for (final x in [next + 1, next - 1, next + 2, seq.last + step, next + step, next - 2, next * 2]..shuffle(r)) {
        if (opts.length >= 4) break;
        if (x >= 0 && x != seq.last) opts.add(x);
      }
      if (opts.length < 4) continue;
      out.add(TQ('acertijos', '¿Qué número sigue? ${seq.join(', ')}, …', [for (final x in opts) fmt(x)], 0, d));
    }
  }

  static void _curated(List<TQ> out) {
    String cat = 'cultura';
    for (final ln in [..._curatedData.split('\n'), ...otqaData.split('\n')]) {
      if (ln.startsWith('## ')) {
        cat = ln.substring(3).split('|').first;
        continue;
      }
      final p = ln.split('|');
      if (p.length != 6) continue;
      out.add(TQ(cat, p[1], p.sublist(2), 0, int.parse(p[0])));
      handWritten.add(cat);
    }
  }

  /// 3 distractores distintos de [correct], preferentemente de [near].
  static List<String> _wrong(String correct, List<String> near, List<String> pool, Random r) {
    final picked = <String>{};
    for (final list in [List.of(near)..shuffle(r), List.of(pool)..shuffle(r)]) {
      for (final x in list) {
        if (picked.length >= 3) break;
        if (x != correct && x.isNotEmpty && x != '-') picked.add(x);
      }
    }
    return picked.toList();
  }

  static void _countries(List<TQ> out, Random r) {
    final rows = [for (final ln in _countryData.split('\n')) ln.split('|')];
    final capitals = [for (final c in rows) if (c[1] != '-') c[1]];
    const conts = ['América', 'Europa', 'Asia', 'África', 'Oceanía'];
    for (final c in rows) {
      final name = c[0], cap = c[1], cont = c[2], cur = c[3], lang = c[4];
      final tier = int.parse(c[5]);
      final sameCont = [for (final o in rows) if (o[2] == cont && o[1] != '-' && o[0] != name) o[1]];
      if (cap != '-' && cap != name) {
        out.add(TQ('capitales', '¿Cuál es la capital de $name?', [cap, ..._wrong(cap, sameCont, capitals, r)], 0, tier));
        final countriesSame = [for (final o in rows) if (o[2] == cont && o[0] != name) o[0]];
        out.add(TQ('capitales', '¿De qué país es capital $cap?', [name, ..._wrong(name, countriesSame, [for (final o in rows) o[0]], r)], 0, tier));
      }
      if (cont != '-') {
        final wrong = (List.of(conts)..remove(cont)..shuffle(r)).take(3).toList();
        out.add(TQ('continentes', '¿En qué continente está $name?', [cont, ...wrong], 0, tier == 1 ? 1 : (tier == 2 ? 1 : 2)));
        final otherCont = [for (final o in rows) if (o[2] != cont && o[2] != '-') o[0]];
        out.add(TQ('continentes', '¿Cuál de estos países está en ${cont == 'América' || cont == 'Asia' || cont == 'Europa' || cont == 'África' || cont == 'Oceanía' ? cont : 'ese continente'}?', [name, ..._wrong(name, const [], otherCont, r)], 0, min(3, tier + 1)));
      }
      final curCount = rows.where((o) => o[3] == cur).length;
      if (cur != '-' && curCount == 1) {
        final near = [for (final o in rows) if (o[2] == cont && o[0] != name) o[0]];
        out.add(TQ('monedas', '¿Qué país usa como moneda el $cur?', [name, ..._wrong(name, near, [for (final o in rows) o[0]], r)], 0, min(3, tier + 1)));
      }
      final langCount = rows.where((o) => o[4] == lang).length;
      if (lang != '-' && langCount == 1) {
        final near = [for (final o in rows) if (o[2] == cont && o[0] != name) o[0]];
        out.add(TQ('idiomas', '¿En qué país se habla principalmente el $lang?', [name, ..._wrong(name, near, [for (final o in rows) o[0]], r)], 0, min(3, tier + 1)));
      }
      if (cur != '-') {
        final curs = {for (final o in rows) if (o[3] != '-' && o[3] != 'euro') o[3]}.toList();
        final nearCur = cur == 'euro' ? ['libra esterlina', 'franco suizo', 'corona sueca', 'corona noruega', 'zloty'] : {for (final x in rows) if (x[2] == cont && x[3] != '-' && x[3] != cur) x[3]}.toList();
        out.add(TQ('monedas', '¿Cuál es la moneda de $name?', [cur, ..._wrong(cur, nearCur, [...curs, 'euro'], r)], 0, min(3, tier + (cur == 'euro' ? 0 : 1))));
      }
      if (lang != '-') {
        final langs = {for (final o in rows) if (o[4] != '-') o[4]}.toList();
        final nearLang = {for (final x in rows) if (x[2] == cont && x[4] != '-' && x[4] != lang) x[4]}.toList();
        out.add(TQ('idiomas', '¿Qué idioma se habla principalmente en $name?', [lang, ..._wrong(lang, nearLang, langs, r)], 0, tier));
      }
    }
  }

  static void _provinces(List<TQ> out, Random r) {
    const p = {
      'Buenos Aires': 'La Plata', 'Catamarca': 'San Fernando del Valle de Catamarca', 'Chaco': 'Resistencia', 'Chubut': 'Rawson',
      'Corrientes': 'Corrientes', 'Córdoba': 'Córdoba', 'Entre Ríos': 'Paraná', 'Formosa': 'Formosa', 'Jujuy': 'San Salvador de Jujuy',
      'La Pampa': 'Santa Rosa', 'La Rioja': 'La Rioja', 'Mendoza': 'Mendoza', 'Misiones': 'Posadas', 'Neuquén': 'Neuquén',
      'Río Negro': 'Viedma', 'Salta': 'Salta', 'San Juan': 'San Juan', 'San Luis': 'San Luis', 'Santa Cruz': 'Río Gallegos',
      'Santa Fe': 'Santa Fe', 'Santiago del Estero': 'Santiago del Estero', 'Tierra del Fuego': 'Ushuaia', 'Tucumán': 'San Miguel de Tucumán',
    };
    final caps = p.values.toList(), provs = p.keys.toList();
    for (final e in p.entries) {
      if (e.key == e.value || (e.key == 'Corrientes')) continue; // mismo nombre: demasiado fácil
      final hard = const ['Chubut', 'Río Negro', 'La Pampa', 'Santa Cruz', 'Catamarca'].contains(e.key) ? 3 : 2;
      out.add(TQ('provincias', '¿Cuál es la capital de la provincia de ${e.key}?', [e.value, ..._wrong(e.value, const [], caps, r)], 0, hard));
      out.add(TQ('provincias', '¿De qué provincia es capital ${e.value}?', [e.key, ..._wrong(e.key, const [], provs, r)], 0, hard));
    }
  }

  static void _elements(List<TQ> out, Random r) {
    final rows = [for (final ln in _elementData.split('\n')) ln.split('|')];
    final syms = [for (final e in rows) e[0]], names = [for (final e in rows) e[1]];
    for (final e in rows) {
      final d = int.parse(e[3]);
      final similar = [for (final s in syms) if (s != e[0] && s[0] == e[0][0]) s];
      out.add(TQ('quimica', '¿Cuál es el símbolo químico del ${e[1].toLowerCase()}?', [e[0], ..._wrong(e[0], similar, syms, r)], 0, d));
      out.add(TQ('quimica', '¿Qué elemento químico tiene el símbolo ${e[0]}?', [e[1], ..._wrong(e[1], const [], names, r)], 0, d));
      final z = int.parse(e[2]);
      {
        final nearNames = [for (final o in rows) if ((int.parse(o[2]) - z).abs() <= 6 && o[1] != e[1]) o[1]];
        out.add(TQ('quimica', '¿Qué elemento tiene número atómico $z?', [e[1], ..._wrong(e[1], nearNames, names, r)], 0, z <= 10 ? 2 : 3));
      }
      if (z <= 20 || const [26, 29, 47, 79, 80, 82, 92].contains(z)) {
        final opts = <String>{'$z'};
        for (final dz in [1, -1, 2, -2, 3, 10, -10]..shuffle(r)) {
          if (opts.length >= 4) break;
          if (z + dz > 0) opts.add('${z + dz}');
        }
        out.add(TQ('quimica', '¿Cuál es el número atómico del ${e[1].toLowerCase()}?', opts.toList(), 0, z <= 8 ? 2 : 3));
      }
    }
  }

  static void _english(List<TQ> out, Random r) {
    final rows = [for (final ln in _englishData.split('\n')) ln.split('|')];
    final en = [for (final w in rows) w[0]], es = [for (final w in rows) w[1]];
    for (final w in rows) {
      final d = int.parse(w[2]);
      final verb = w[0].startsWith('to ');
      final sameKindEn = [for (final x in en) if (x.startsWith('to ') == verb) x];
      final sameKindEs = [for (final x in rows) if (x[0].startsWith('to ') == verb) x[1]];
      out.add(TQ('ingles', '¿Qué significa "${w[0]}"?', [w[1], ..._wrong(w[1], [for (final x in sameKindEs) if (x != w[1]) x], es, r)], 0, d));
      out.add(TQ('ingles', '¿Cómo se dice "${w[1]}" en inglés?', [w[0], ..._wrong(w[0], sameKindEn, en, r)], 0, d));
    }
  }

  static String fmt(num n) {
    final neg = n < 0;
    var s = n.abs().toString();
    if (n is double && n == n.roundToDouble()) s = n.abs().round().toString();
    final parts = s.split('.');
    final b = StringBuffer();
    for (var i = 0; i < parts[0].length; i++) {
      if (i > 0 && (parts[0].length - i) % 3 == 0) b.write('.');
      b.write(parts[0][i]);
    }
    return '${neg ? '-' : ''}$b${parts.length > 1 ? ',${parts[1]}' : ''}';
  }

  /// Opciones numéricas creíbles alrededor de [v].
  static List<String> _numOpts(int v, Random r, {List<int> deltas = const [1, -1, 2, -2, 10, -10, 5, -5]}) {
    final s = <int>{v};
    for (final d in List.of(deltas)..shuffle(r)) {
      if (s.length >= 4) break;
      if (v + d >= 0) s.add(v + d);
    }
    var k = 3;
    while (s.length < 4) {
      s.add(v + k++);
    }
    final l = s.toList();
    return [fmt(l.first), for (final x in l.skip(1)) fmt(x)];
  }

  static void _math(List<TQ> out, Random r) {
    for (var i = 0; i < 1000; i++) {
      final kind = i % 12;
      late String q;
      late int v;
      late int d;
      var deltas = const [1, -1, 2, -2, 10, -10, 5, -5];
      switch (kind) {
        case 0:
          final a = 11 + r.nextInt(80), b = 11 + r.nextInt(80);
          q = '¿Cuánto es $a + $b?';
          v = a + b;
          d = 1;
        case 1:
          final a = 40 + r.nextInt(60), b = 11 + r.nextInt(30);
          q = '¿Cuánto es $a − $b?';
          v = a - b;
          d = 1;
        case 2:
          final a = 2 + r.nextInt(8), b = 2 + r.nextInt(8);
          q = '¿Cuánto es $a × $b?';
          v = a * b;
          d = 1;
          deltas = [a, -a, b, -b, 1, -1];
        case 3:
          final a = 12 + r.nextInt(30), b = 3 + r.nextInt(7);
          q = '¿Cuánto es $a × $b?';
          v = a * b;
          d = 2;
          deltas = [b, -b, 10, -10, 1];
        case 4:
          final b = 3 + r.nextInt(9), res = 3 + r.nextInt(12);
          q = '¿Cuánto es ${b * res} ÷ $b?';
          v = res;
          d = 2;
          deltas = [1, -1, 2, -2, 3];
        case 5:
          final p = [10, 20, 25, 50][r.nextInt(4)], base = (2 + r.nextInt(18)) * 20;
          q = '¿Cuánto es el $p % de ${fmt(base)}?';
          v = base * p ~/ 100;
          d = p == 50 || p == 10 ? 1 : 2;
          deltas = [v ~/ 2, -v ~/ 2, 10, -10, 5];
        case 6:
          final a = 4 + r.nextInt(12);
          q = '¿Cuánto es $a²?';
          v = a * a;
          d = a <= 10 ? 2 : 3;
          deltas = [a, -a, 2 * a - 1, 1];
        case 7:
          final a = 4 + r.nextInt(17);
          q = '¿Cuál es la raíz cuadrada de ${a * a}?';
          v = a;
          d = a <= 12 ? 2 : 3;
          deltas = [1, -1, 2, -2];
        case 8:
          final a = 2 + r.nextInt(9), b = 2 + r.nextInt(9), c = 2 + r.nextInt(9);
          q = '¿Cuánto es $a + $b × $c?';
          v = a + b * c;
          d = 3;
          deltas = [(a + b) * c - v, 1, -1, b];
        case 9:
          final a = 11 + r.nextInt(18), b = 11 + r.nextInt(18);
          q = '¿Cuánto es $a × $b?';
          v = a * b;
          d = 3;
          deltas = [10, -10, a, -a, b];
        case 10:
          final a = 100 + r.nextInt(900), b = 100 + r.nextInt(900);
          q = '¿Cuánto es ${fmt(a)} + ${fmt(b)}?';
          v = a + b;
          d = 2;
          deltas = [100, -100, 10, -10, 1];
        default:
          final base = (2 + r.nextInt(30)) * 20;
          q = '¿Cuánto es el doble de la mitad de ${fmt(base)}, más 15?';
          v = base + 15;
          d = 2;
          deltas = [-15, base ~/ 2, 15, 30];
      }
      out.add(TQ('matematica', q, _numOpts(v, r, deltas: deltas), 0, d));
    }
  }

  static String roman(int n) {
    const vals = [1000, 900, 500, 400, 100, 90, 50, 40, 10, 9, 5, 4, 1];
    const syms = ['M', 'CM', 'D', 'CD', 'C', 'XC', 'L', 'XL', 'X', 'IX', 'V', 'IV', 'I'];
    final b = StringBuffer();
    for (var i = 0; i < vals.length; i++) {
      while (n >= vals[i]) {
        b.write(syms[i]);
        n -= vals[i];
      }
    }
    return b.toString();
  }

  static void _roman(List<TQ> out, Random r) {
    final used = <int>{};
    for (var i = 0; i < 700; i++) {
      final n = i < 80 ? 1 + r.nextInt(60) : (i < 330 ? 41 + r.nextInt(460) : 500 + r.nextInt(3400));
      if (!used.add(n)) continue;
      final d = n <= 40 ? 1 : (n < 500 ? 2 : 3);
      final near = <int>{n};
      for (final x in [n + 1, n - 1, n + 10, n - 10, n + 5, n - 5, n + 50]..shuffle(r)) {
        if (near.length >= 4) break;
        if (x > 0) near.add(x);
      }
      final opts = near.toList();
      if (i.isEven) {
        out.add(TQ('romanos', '¿Qué número es ${roman(n)}?', [for (final x in opts) fmt(x)], 0, d));
      } else {
        out.add(TQ('romanos', '¿Cómo se escribe ${fmt(n)} en números romanos?', [for (final x in opts) roman(x)], 0, d));
      }
    }
  }

  static void _units(List<TQ> out, Random r) {
    const conv = [
      ('kilómetros', 'metros', 1000, 1), ('metros', 'centímetros', 100, 1), ('kilogramos', 'gramos', 1000, 1),
      ('horas', 'minutos', 60, 1), ('minutos', 'segundos', 60, 2), ('días', 'horas', 24, 2), ('semanas', 'días', 7, 1),
      ('litros', 'mililitros', 1000, 2), ('docenas', 'unidades', 12, 1), ('metros', 'milímetros', 1000, 2),
      ('toneladas', 'kilogramos', 1000, 2), ('horas', 'segundos', 3600, 3), ('años (no bisiestos)', 'días', 365, 2),
      ('decenas', 'unidades', 10, 1), ('centenas', 'unidades', 100, 1), ('milenios', 'años', 1000, 2), ('siglos', 'años', 100, 1),
      ('décadas', 'años', 10, 1), ('metros cuadrados', 'centímetros cuadrados', 10000, 3), ('hectáreas', 'metros cuadrados', 10000, 3),
      ('litros', 'centímetros cúbicos', 1000, 3), ('kilómetros', 'centímetros', 100000, 3), ('días', 'minutos', 1440, 3),
      ('gramos', 'miligramos', 1000, 2), ('kilogramos', 'gramos', 1000, 1), ('pares', 'unidades', 2, 1), ('quintales', 'kilogramos', 100, 3),
    ];
    final seenU = <String>{};
    for (var i = 0; i < 520; i++) {
      final (from, to, f, d) = conv[i % conv.length];
      final n = 2 + r.nextInt(i < 80 ? 8 : 40);
      final v = n * f;
      if (!seenU.add('$n$from$to')) continue;
      out.add(TQ('unidades', '¿Cuántos $to son $n $from?', _numOpts(v, r, deltas: [f, -f, v * 9, -(v ~/ 10) + v, f ~/ 10 == 0 ? 1 : f ~/ 10]), 0, n > 9 ? min(3, d + 1) : d));
    }
  }

  // ---------------- datos ----------------
  // país | capital | continente | moneda | idioma | qué tan conocido (1 a 3); "-" = no preguntar
  static const _countryData = r'''Argentina|Buenos Aires|América|peso argentino|español|1
Brasil|Brasilia|América|real|portugués|1
Chile|Santiago|América|peso chileno|español|1
Uruguay|Montevideo|América|peso uruguayo|español|1
Paraguay|Asunción|América|guaraní|-|1
Perú|Lima|América|sol|español|1
Ecuador|Quito|América|dólar estadounidense|español|1
Colombia|Bogotá|América|peso colombiano|español|1
Venezuela|Caracas|América|bolívar|español|1
Bolivia|-|América|boliviano|-|1
Guyana|Georgetown|América|-|inglés|3
Surinam|Paramaribo|América|-|neerlandés|3
México|Ciudad de México|América|peso mexicano|español|1
Estados Unidos|Washington D. C.|América|dólar estadounidense|inglés|1
Canadá|Ottawa|América|dólar canadiense|-|2
Cuba|La Habana|América|peso cubano|español|1
República Dominicana|Santo Domingo|América|peso dominicano|español|2
Haití|Puerto Príncipe|América|-|-|2
Jamaica|Kingston|América|-|inglés|2
Guatemala|Ciudad de Guatemala|América|quetzal|español|2
Honduras|Tegucigalpa|América|lempira|español|2
El Salvador|San Salvador|América|-|español|2
Nicaragua|Managua|América|córdoba|español|2
Costa Rica|San José|América|colón|español|2
Panamá|Ciudad de Panamá|América|-|español|2
Belice|Belmopán|América|-|inglés|3
Bahamas|Nasáu|América|-|inglés|3
Trinidad y Tobago|Puerto España|América|-|inglés|3
Barbados|Bridgetown|América|-|inglés|3
España|Madrid|Europa|euro|español|1
Francia|París|Europa|euro|francés|1
Italia|Roma|Europa|euro|italiano|1
Alemania|Berlín|Europa|euro|alemán|1
Portugal|Lisboa|Europa|euro|portugués|1
Reino Unido|Londres|Europa|libra esterlina|inglés|1
Irlanda|Dublín|Europa|euro|-|2
Bélgica|Bruselas|Europa|euro|-|2
Países Bajos|Ámsterdam|Europa|euro|neerlandés|2
Suiza|Berna|Europa|franco suizo|-|2
Austria|Viena|Europa|euro|alemán|2
Grecia|Atenas|Europa|euro|griego|1
Suecia|Estocolmo|Europa|corona sueca|sueco|2
Noruega|Oslo|Europa|corona noruega|noruego|2
Dinamarca|Copenhague|Europa|corona danesa|danés|2
Finlandia|Helsinki|Europa|euro|-|2
Islandia|Reikiavik|Europa|-|islandés|3
Polonia|Varsovia|Europa|esloti|polaco|2
Chequia|Praga|Europa|corona checa|checo|2
Eslovaquia|Bratislava|Europa|euro|eslovaco|3
Hungría|Budapest|Europa|forinto|húngaro|2
Rumania|Bucarest|Europa|leu|rumano|2
Serbia|Belgrado|Europa|-|serbio|3
Croacia|Zagreb|Europa|euro|croata|2
Eslovenia|Liubliana|Europa|euro|esloveno|3
Bosnia y Herzegovina|Sarajevo|Europa|-|-|3
Montenegro|Podgorica|Europa|-|-|3
Albania|Tirana|Europa|-|albanés|3
Macedonia del Norte|Skopie|Europa|-|macedonio|3
Ucrania|Kiev|Europa|grivna|ucraniano|2
Bielorrusia|Minsk|Europa|-|-|3
Lituania|Vilna|Europa|euro|lituano|3
Letonia|Riga|Europa|euro|letón|3
Estonia|Tallin|Europa|euro|estonio|3
Moldavia|Chisináu|Europa|-|-|3
Luxemburgo|Luxemburgo|Europa|euro|-|2
Malta|La Valeta|Europa|euro|-|3
Mónaco|Mónaco|Europa|euro|francés|2
Andorra|Andorra la Vieja|Europa|euro|catalán|3
San Marino|San Marino|Europa|euro|italiano|3
Liechtenstein|Vaduz|Europa|franco suizo|alemán|3
Rusia|Moscú|-|rublo|ruso|1
Turquía|Ankara|-|lira turca|turco|2
China|Pekín|Asia|yuan|chino mandarín|1
Japón|Tokio|Asia|yen|japonés|1
India|Nueva Delhi|Asia|rupia india|hindi|1
Corea del Sur|Seúl|Asia|won surcoreano|coreano|1
Corea del Norte|Pionyang|Asia|-|coreano|2
Vietnam|Hanói|Asia|dong|vietnamita|2
Tailandia|Bangkok|Asia|baht|tailandés|2
Filipinas|Manila|Asia|peso filipino|-|2
Malasia|Kuala Lumpur|Asia|ringgit|-|2
Singapur|Singapur|Asia|dólar de Singapur|-|2
Camboya|Nom Pen|Asia|riel|camboyano|3
Laos|Vientián|Asia|-|laosiano|3
Myanmar|Naipyidó|Asia|-|birmano|3
Bangladés|Daca|Asia|taka|bengalí|3
Pakistán|Islamabad|Asia|rupia pakistaní|-|2
Afganistán|Kabul|Asia|afgani|-|2
Irán|Teherán|Asia|rial iraní|persa|2
Irak|Bagdad|Asia|dinar iraquí|-|2
Siria|Damasco|Asia|-|árabe|2
Jordania|Amán|Asia|dinar jordano|árabe|3
Líbano|Beirut|Asia|-|árabe|2
Arabia Saudita|Riad|Asia|riyal saudí|árabe|2
Emiratos Árabes Unidos|Abu Dabi|Asia|dírham|árabe|2
Catar|Doha|Asia|riyal catarí|árabe|2
Kuwait|Kuwait|Asia|dinar kuwaití|árabe|3
Omán|Mascate|Asia|rial omaní|árabe|3
Yemen|Saná|Asia|-|árabe|3
Nepal|Katmandú|Asia|rupia nepalí|nepalí|2
Mongolia|Ulán Bator|Asia|tugrik|mongol|3
Uzbekistán|Taskent|Asia|-|uzbeko|3
Bután|Timbu|Asia|-|-|3
Egipto|El Cairo|África|libra egipcia|árabe|1
Marruecos|Rabat|África|dírham marroquí|-|2
Argelia|Argel|África|dinar argelino|-|2
Túnez|Túnez|África|dinar tunecino|-|2
Libia|Trípoli|África|-|árabe|2
Sudán|Jartum|África|-|-|3
Etiopía|Adís Abeba|África|birr|-|2
Kenia|Nairobi|África|chelín keniano|-|2
Tanzania|Dodoma|África|-|-|3
Uganda|Kampala|África|-|-|3
Ruanda|Kigali|África|-|-|3
Somalia|Mogadiscio|África|-|somalí|3
Nigeria|Abuya|África|naira|-|2
Ghana|Acra|África|cedi|-|2
Senegal|Dakar|África|-|francés|2
Malí|Bamako|África|-|-|3
Níger|Niamey|África|-|-|3
Chad|Yamena|África|-|-|3
Camerún|Yaundé|África|-|-|3
Angola|Luanda|África|kwanza|portugués|2
Mozambique|Maputo|África|-|portugués|3
Zimbabue|Harare|África|-|-|3
Zambia|Lusaka|África|-|-|3
Namibia|Windhoek|África|-|-|3
Botsuana|Gaborone|África|-|-|3
Madagascar|Antananarivo|África|-|-|3
Australia|Canberra|Oceanía|dólar australiano|inglés|1
Nueva Zelanda|Wellington|Oceanía|dólar neozelandés|-|2
Fiyi|Suva|Oceanía|-|-|3
Papúa Nueva Guinea|Port Moresby|Oceanía|-|-|3
Samoa|Apia|Oceanía|-|-|3
Grenada|Saint George's|América|dólar del Caribe Oriental|inglés|3
Santa Lucía|Castries|América|dólar del Caribe Oriental|inglés|3
Dominica|Roseau|América|dólar del Caribe Oriental|inglés|3
Antigua y Barbuda|Saint John's|América|dólar del Caribe Oriental|inglés|3
San Vicente y las Granadinas|Kingstown|América|dólar del Caribe Oriental|inglés|3
San Cristóbal y Nieves|Basseterre|América|dólar del Caribe Oriental|inglés|3
Bulgaria|Sofía|Europa|lev|búlgaro|2
Chipre|Nicosia|-|euro|griego|2
Georgia|Tiflis|-|lari|georgiano|3
Armenia|Ereván|-|dram|armenio|3
Azerbaiyán|Bakú|-|manat|azerí|3
Kazajistán|Astaná|-|tenge|kazajo|3
Kirguistán|Biskek|Asia|som|kirguís|3
Tayikistán|Dusambé|Asia|somoni|tayiko|3
Turkmenistán|Asjabad|Asia|manat turcomano|turcomano|3
Sri Lanka|-|Asia|rupia de Sri Lanka|cingalés|2
Maldivas|Malé|Asia|rufiya|divehi|3
Indonesia|Yakarta|Asia|rupia indonesia|indonesio|2
Brunéi|Bandar Seri Begawan|Asia|dólar de Brunéi|malayo|3
Timor Oriental|Dili|Asia|dólar estadounidense|tetun|3
Baréin|Manama|Asia|dinar bareiní|árabe|3
Israel|-|Asia|nuevo séquel|hebreo|1
Eritrea|Asmara|África|nakfa|tigriña|3
Yibuti|Yibuti|África|franco yibutiano|francés|3
Sudán del Sur|Yuba|África|libra sursudanesa|inglés|3
República Centroafricana|Bangui|África|franco CFA|francés|3
República del Congo|Brazzaville|África|franco CFA|francés|3
República Democrática del Congo|Kinsasa|África|franco congoleño|francés|2
Gabón|Libreville|África|franco CFA|francés|3
Guinea Ecuatorial|Malabo|África|franco CFA|español|3
Santo Tomé y Príncipe|Santo Tomé|África|dobra|portugués|3
Burkina Faso|Uagadugú|África|franco CFA|francés|3
Costa de Marfil|Yamusukro|África|franco CFA|francés|2
Liberia|Monrovia|África|dólar liberiano|inglés|3
Sierra Leona|Freetown|África|leone|inglés|3
Guinea|Conakri|África|franco guineano|francés|3
Guinea-Bisáu|Bisáu|África|franco CFA|portugués|3
Gambia|Banjul|África|dalasi|inglés|3
Mauritania|Nuakchot|África|uguiya|árabe|3
Cabo Verde|Praia|África|escudo caboverdiano|portugués|3
Togo|Lomé|África|franco CFA|francés|3
Benín|Porto Novo|África|franco CFA|francés|3
Malaui|Lilongüe|África|kwacha malauí|inglés|3
Burundi|Gitega|África|franco burundés|kirundi|3
Lesoto|Maseru|África|loti|sesoto|3
Esuatini|Mbabane|África|lilangeni|suazi|3
Mauricio|Port Louis|África|rupia mauriciana|inglés|3
Seychelles|Victoria|África|rupia de Seychelles|criollo seychelense|3
Comoras|Moroni|África|franco comorense|comorense|3
Vanuatu|Port Vila|Oceanía|vatu|bislama|3
Islas Salomón|Honiara|Oceanía|dólar de las Islas Salomón|inglés|3
Tonga|Nukualofa|Oceanía|paanga|tongano|3
Kiribati|Tarawa|Oceanía|dólar australiano|inglés|3
Tuvalu|Funafuti|Oceanía|dólar australiano|tuvaluano|3
Palaos|Ngerulmud|Oceanía|dólar estadounidense|palauano|3
Micronesia|Palikir|Oceanía|dólar estadounidense|inglés|3
Islas Marshall|Majuro|Oceanía|dólar estadounidense|marshalés|3
Nauru|-|Oceanía|dólar australiano|nauruano|3
Vaticano|Ciudad del Vaticano|Europa|euro|italiano|1''';

  // dificultad | pregunta | correcta | incorrecta | incorrecta | incorrecta
  static const _curatedData = r'''## historia|Historia|🏛️
1|¿En qué año llegó Cristóbal Colón a América?|1492|1510|1453|1500
1|¿En qué año se declaró la independencia argentina?|1816|1810|1853|1806
1|¿Qué fecha se recuerda en Argentina por la Revolución de Mayo?|25 de mayo de 1810|9 de julio de 1816|20 de junio de 1820|17 de agosto de 1850
2|¿Quién creó la bandera argentina?|Manuel Belgrano|José de San Martín|Domingo F. Sarmiento|Mariano Moreno
2|¿Qué cordillera cruzó San Martín con el Ejército de los Andes?|Los Andes|Los Alpes|Los Pirineos|El Himalaya
1|¿En qué año terminó la Segunda Guerra Mundial?|1945|1939|1918|1950
1|¿En qué año comenzó la Primera Guerra Mundial?|1914|1918|1905|1939
2|¿En qué año cayó el Muro de Berlín?|1989|1991|1975|1961
2|¿En qué año llegó el ser humano a la Luna por primera vez?|1969|1972|1961|1957
2|¿Qué civilización construyó Machu Picchu?|Inca|Azteca|Maya|Olmeca
2|¿Qué civilización fundó Tenochtitlan?|Azteca|Inca|Maya|Tolteca
1|¿En qué país están las pirámides de Guiza?|Egipto|México|Perú|Sudán
2|¿Quién fue el primer emperador de Roma?|Augusto|Julio César|Nerón|Calígula
3|¿En qué año se produjo la Revolución Francesa?|1789|1815|1689|1848
2|¿Qué barco se hundió en 1912 tras chocar con un iceberg?|Titanic|Lusitania|Britannic|Queen Mary
3|¿Quién fue el primer presidente de la Nación Argentina con la Constitución de 1853?|Justo José de Urquiza|Bernardino Rivadavia|Bartolomé Mitre|Julio A. Roca
2|¿Qué presidente argentino es conocido como "el padre del aula"?|Domingo F. Sarmiento|Nicolás Avellaneda|Hipólito Yrigoyen|Juan B. Alberdi
3|¿En qué año se sancionó la Constitución Nacional Argentina?|1853|1816|1880|1912
2|¿Qué muralla se construyó en el norte de China?|La Gran Muralla|El Muro de Adriano|La Muralla de Ávila|El Muro de Berlín
3|¿Quién fue el líder de la independencia de la India por la no violencia?|Mahatma Gandhi|Nelson Mandela|Jawaharlal Nehru|Martin Luther King
2|¿Quién fue el primer presidente negro de Sudáfrica?|Nelson Mandela|Desmond Tutu|Kofi Annan|Thabo Mbeki
3|¿Qué imperio tenía su capital en Constantinopla?|Bizantino|Persa|Mongol|Carolingio
2|¿Cómo se llamaba la nave de Colón que encalló en 1492?|Santa María|La Pinta|La Niña|Victoria
3|¿En qué año comenzó la Guerra de Malvinas?|1982|1978|1986|1976
2|¿Qué país regaló la Estatua de la Libertad a Estados Unidos?|Francia|Reino Unido|España|Italia
1|¿Qué civilización construyó las pirámides de Guiza?|Egipcia|Romana|Azteca|Griega
1|¿Quién fue el primer presidente de Estados Unidos?|George Washington|Abraham Lincoln|Thomas Jefferson|John Adams
1|¿Qué muro cayó en 1989 en Alemania?|El Muro de Berlín|El Muro de Adriano|La Gran Muralla|El Muro de las Lamentaciones
1|¿Qué imperio tenía su capital en Roma?|El Imperio romano|El Imperio inca|El Imperio otomano|El Imperio mongol
1|¿En qué siglo llegó Colón a América?|XV|XIV|XVI|XVII
1|¿Qué pueblo andino tenía su capital en Cusco?|Los incas|Los mayas|Los aztecas|Los guaraníes
1|¿Qué pueblo fundó Tenochtitlan, actual Ciudad de México?|Los aztecas|Los incas|Los mayas|Los olmecas
1|¿Qué guerra mundial terminó en 1945?|La Segunda|La Primera|La Tercera|La Guerra Fría
1|¿Qué hombre pisó primero la Luna en 1969?|Neil Armstrong|Yuri Gagarin|Buzz Aldrin|John Glenn
1|¿Qué general cruzó los Andes para liberar Chile?|José de San Martín|Simón Bolívar|Manuel Belgrano|Bernardo O'Higgins
2|¿En qué año comenzó la Revolución francesa?|1789|1776|1804|1815
2|¿Qué emperador francés fue derrotado en Waterloo?|Napoleón Bonaparte|Luis XIV|Carlomagno|Luis XVI
2|¿En qué año comenzó la Segunda Guerra Mundial?|1939|1941|1914|1945
2|¿Qué país lanzó la primera bomba atómica en una guerra?|Estados Unidos|Alemania|Rusia|Japón
2|¿Sobre qué ciudad se lanzó la primera bomba atómica?|Hiroshima|Nagasaki|Tokio|Osaka
2|¿Qué líder indio promovió la resistencia no violenta?|Mahatma Gandhi|Nehru|Buda|Dalái Lama
2|¿Qué presidente sudafricano estuvo 27 años preso?|Nelson Mandela|Desmond Tutu|Jacob Zuma|Thabo Mbeki
2|¿Qué libertador es conocido como "El Libertador" de Venezuela y Colombia?|Simón Bolívar|San Martín|Sucre|Miranda
2|¿Qué reyes católicos financiaron el viaje de Colón?|Isabel y Fernando|Carlos y Juana|Felipe y María|Alfonso y Leonor
2|¿Qué ciudad quedó sepultada por el Vesubio en el año 79?|Pompeya|Atenas|Cartago|Troya
2|¿Qué faraón niño tiene una tumba famosa descubierta en 1922?|Tutankamón|Ramsés II|Keops|Akenatón
2|¿Qué navegante portugués dio nombre al estrecho del sur de América?|Fernando de Magallanes|Vasco da Gama|Pedro Álvares Cabral|Bartolomeu Dias
2|¿Qué navegante llegó a la India rodeando África en 1498?|Vasco da Gama|Colón|Magallanes|Américo Vespucio
2|¿Qué continente lleva el nombre de un navegante italiano?|América|Oceanía|Asia|África
2|¿Qué revolución comenzó en Rusia en 1917?|La Revolución rusa|La Revolución francesa|La Revolución industrial|La Revolución gloriosa
2|¿Qué alianza enfrentó a Estados Unidos y la URSS sin guerra directa?|La Guerra Fría|La Primera Guerra|La Guerra de los Cien Años|La Guerra de Secesión
2|¿Qué presidente estadounidense abolió la esclavitud durante la guerra civil?|Abraham Lincoln|George Washington|Franklin Roosevelt|Ulysses Grant
2|¿Qué invento de Gutenberg revolucionó el siglo XV?|La imprenta|El telescopio|La brújula|El reloj
2|¿Quién pintó la Capilla Sixtina y era también escultor?|Miguel Ángel|Leonardo|Rafael|Donatello
2|¿Qué ciudad fue dividida por un muro durante la Guerra Fría?|Berlín|Viena|Praga|Varsovia
2|¿De qué región eran originarios los vikingos?|Escandinavia|Grecia|Egipto|Persia
3|¿En qué año cayó el Imperio romano de Occidente?|476|1453|1066|800
3|¿En qué año cayó Constantinopla en manos otomanas?|1453|1492|1204|1517
3|¿Quién fue coronado emperador en el año 800?|Carlomagno|Julio César|Constantino|Otón I
3|¿Qué batalla de 1066 dio Inglaterra a los normandos?|Hastings|Waterloo|Agincourt|Trafalgar
3|¿Qué tratado de 1494 repartió tierras entre España y Portugal?|Tordesillas|Versalles|Utrecht|Westfalia
3|¿Qué tratado puso fin a la Primera Guerra Mundial?|Versalles|Tordesillas|Utrecht|París de 1763
3|¿Qué emperador inca fue capturado por Pizarro?|Atahualpa|Huáscar|Pachacútec|Manco Cápac
3|¿Qué emperador azteca recibió a Hernán Cortés?|Moctezuma|Cuauhtémoc|Itzcóatl|Netzahualcóyotl
3|¿Qué virreinato tuvo capital en Buenos Aires desde 1776?|Virreinato del Río de la Plata|Virreinato del Perú|Nueva Granada|Nueva España
3|¿Cuál fue el único combate de San Martín en suelo argentino?|Combate de San Lorenzo|Batalla de Maipú|Batalla de Chacabuco|Batalla de Tucumán
3|¿En qué batalla de 1817 triunfó el Ejército de los Andes en Chile?|Chacabuco|Ayacucho|Pichincha|Caseros
3|¿Qué batalla de 1852 terminó con el gobierno de Rosas?|Caseros|Pavón|Cepeda|Vuelta de Obligado
3|¿Qué presidente argentino fundó muchas escuelas y fue llamado "padre del aula"?|Domingo F. Sarmiento|Bartolomé Mitre|Julio A. Roca|Nicolás Avellaneda
3|¿En qué año se sancionó la Constitución argentina?|1853|1816|1810|1880
3|¿Qué ley argentina de 1912 estableció el voto secreto y obligatorio?|Ley Sáenz Peña|Ley 1420|Ley de Residencia|Ley Avellaneda
3|¿En qué año votaron las mujeres por primera vez en una elección nacional argentina?|1951|1912|1930|1983
1|¿Qué pueblo construyó Machu Picchu?|Los incas|Los mayas|Los aztecas|Los mapuches
1|¿Qué animal usaban los incas para cargar mercadería en los Andes?|La llama|El caballo|El camello|El burro
1|¿Qué época histórica es anterior a la escritura?|La prehistoria|La Edad Media|La Edad Moderna|La Edad Contemporánea
1|¿Dónde pintaban los hombres primitivos sus dibujos?|En las paredes de las cuevas|En tablas de madera|En papiros|En pieles curtidas
1|¿Qué usaban los caballeros medievales para protegerse?|Armaduras de metal|Cotas de cuero de búfalo|Escudos de bronce griego|Petos de mimbre
1|¿Qué construían los reyes medievales para defenderse?|Castillos|Pirámides|Zigurats|Templos de columnas
2|¿Qué escritura usaban los antiguos egipcios?|Jeroglíficos|Alfabeto latino|Cuneiforme|Runas
2|¿Qué escritura usaban los sumerios en tablillas de arcilla?|Cuneiforme|Jeroglíficos|Sánscrito|Ogham
2|¿Qué ciudad griega era famosa por sus guerreros?|Esparta|Atenas|Corinto|Delfos
2|¿Qué ciudad griega es considerada cuna de la democracia?|Atenas|Esparta|Tebas|Olimpia
2|¿Qué rey macedonio conquistó un imperio hasta la India?|Alejandro Magno|Filipo II|Darío|Ciro
2|¿Qué general cartaginés cruzó los Alpes con elefantes?|Aníbal|Escipión|Julio César|Atila
2|¿Qué líder romano fue asesinado en los idus de marzo?|Julio César|Augusto|Nerón|Calígula
2|¿Quién fue el primer emperador romano?|Augusto|Julio César|Tiberio|Constantino
2|¿Qué emperador romano legalizó el cristianismo?|Constantino|Nerón|Diocleciano|Trajano
2|¿Qué líder huno fue llamado "el azote de Dios"?|Atila|Gengis Kan|Tamerlán|Alarico
2|¿Qué líder mongol fundó el imperio más grande contiguo de la historia?|Gengis Kan|Kublai Kan|Atila|Tamerlán
2|¿Qué viajero veneciano llegó a la China de Kublai Kan?|Marco Polo|Colón|Vasco da Gama|Magallanes
2|¿Qué guerra duró en realidad 116 años entre Francia e Inglaterra?|La Guerra de los Cien Años|La Guerra de los Treinta Años|La Guerra de Crimea|Las Cruzadas
2|¿Qué heroína francesa fue quemada en 1431?|Juana de Arco|María Antonieta|Catalina de Médici|Leonor de Aquitania
2|¿Qué enfermedad mató a gran parte de Europa en el siglo XIV?|La peste negra|La viruela|La gripe española|El cólera
2|¿Qué reina francesa fue guillotinada en 1793?|María Antonieta|Josefina|Catalina|Isabel
2|¿Qué reina británica reinó 63 años en el siglo XIX?|Victoria|Isabel I|Ana|María
2|¿Qué reina británica reinó 70 años hasta 2022?|Isabel II|Victoria|Isabel I|María II
2|¿Qué país fue gobernado por zares?|Rusia|Austria|Turquía|Polonia
2|¿Qué barco se hundió en su viaje inaugural en 1912?|Titanic|Lusitania|Britannic|Queen Mary
2|¿Qué presidente estadounidense fue asesinado en Dallas en 1963?|John F. Kennedy|Abraham Lincoln|Martin Luther King|Richard Nixon
2|¿Qué activista dio el discurso "Tengo un sueño"?|Martin Luther King|Malcolm X|Rosa Parks|Nelson Mandela
2|¿Qué presidente estadounidense renunció por el caso Watergate?|Richard Nixon|Gerald Ford|Jimmy Carter|Lyndon Johnson
2|¿Qué país se dividió en dos entre 1949 y 1990 en Europa?|Alemania|Austria|Italia|Polonia
3|¿Qué civilización floreció en el valle del Indo con Mohenjo-Daro?|La harappa|La sumeria|La egipcia|La persa
3|¿Qué rey babilonio creó uno de los primeros códigos de leyes?|Hammurabi|Nabucodonosor|Sargón|Ciro
3|¿Qué rey persa liberó a los judíos de Babilonia?|Ciro el Grande|Darío|Jerjes|Artajerjes
3|¿Qué batalla del 480 a. C. enfrentó a 300 espartanos con los persas?|Termópilas|Maratón|Salamina|Platea
3|¿Qué dinastía china construyó gran parte de la muralla actual?|Ming|Han|Qin|Tang
3|¿Qué emperador chino fue enterrado con un ejército de terracota?|Qin Shi Huang|Kublai Kan|Puyi|Wu
3|¿Qué reformador religioso clavó 95 tesis en 1517?|Martín Lutero|Juan Calvino|Erasmo|Enrique VIII
3|¿Qué rey inglés rompió con Roma para divorciarse?|Enrique VIII|Eduardo VI|Jacobo I|Carlos I
3|¿Qué armada española fue derrotada por Inglaterra en 1588?|La Armada Invencible|La flota de Indias|La Liga Santa|La Armada de Lepanto
3|¿Qué batalla naval de 1571 frenó a los otomanos en el Mediterráneo?|Lepanto|Trafalgar|Salamina|Actium
3|¿Qué batalla naval de 1805 ganó Nelson contra Napoleón?|Trafalgar|Lepanto|Abukir|Jutlandia
3|¿Qué conferencia de 1945 reunió a Roosevelt, Churchill y Stalin?|Yalta|Potsdam|Teherán|Versalles
3|¿Qué plan de EE. UU. ayudó a reconstruir Europa tras la Segunda Guerra?|El Plan Marshall|El New Deal|La Doctrina Monroe|El Plan Cóndor
3|¿Qué crisis de 1962 casi provoca una guerra nuclear?|La crisis de los misiles en Cuba|La guerra de Corea|El bloqueo de Berlín|La crisis de Suez
3|¿Qué revolución lideró Fidel Castro en 1959?|La Revolución cubana|La Revolución mexicana|La Revolución sandinista|La Revolución bolivariana
3|¿Qué revolución comenzó en 1910 en México?|La Revolución mexicana|La Revolución cristera|La Guerra de Reforma|La Independencia
3|¿Qué presidente chileno murió en el golpe de 1973?|Salvador Allende|Eduardo Frei|Augusto Pinochet|Ricardo Lagos
3|¿Qué militar cruzó los Andes con el Ejército de los Andes junto a San Martín, al frente chileno?|Bernardo O'Higgins|José Miguel Carrera|Manuel Rodríguez|Ramón Freire
3|¿En qué batalla de 1824 se selló la independencia sudamericana?|Ayacucho|Junín|Maipú|Boyacá
3|¿Qué militar venezolano ganó la batalla de Ayacucho?|Antonio José de Sucre|Simón Bolívar|Francisco de Miranda|José Antonio Páez
## ciencia|Ciencia|🔬
1|¿Cuál es el estado del agua a 100 °C a nivel del mar?|Gaseoso|Sólido|Líquido|Plasma
1|¿Qué gas necesitan las plantas para la fotosíntesis?|Dióxido de carbono|Oxígeno|Nitrógeno|Helio
1|¿A qué temperatura se congela el agua (en °C)?|0|10|-10|4
2|¿Qué científico formuló la teoría de la relatividad?|Albert Einstein|Isaac Newton|Galileo Galilei|Nikola Tesla
2|¿Quién formuló la ley de la gravitación universal?|Isaac Newton|Albert Einstein|Johannes Kepler|Charles Darwin
2|¿Quién propuso la teoría de la evolución por selección natural?|Charles Darwin|Gregor Mendel|Louis Pasteur|Alexander Fleming
2|¿Quién descubrió la penicilina?|Alexander Fleming|Louis Pasteur|Marie Curie|Robert Koch
2|¿Cuál es la fórmula química del agua?|H₂O|CO₂|O₂|NaCl
2|¿Qué parte de la célula contiene el ADN?|El núcleo|La membrana|El citoplasma|La pared celular
1|¿Qué órgano de las plantas hace la mayor parte de la fotosíntesis?|Las hojas|Las raíces|El tallo|Las flores
2|¿Cuál es la unidad de medida de la fuerza?|Newton|Joule|Watt|Pascal
2|¿Cuál es la unidad de la corriente eléctrica?|Amperio|Voltio|Ohmio|Watt
3|¿Cuál es la velocidad aproximada de la luz en el vacío?|300.000 km/s|30.000 km/s|3.000 km/s|1.000.000 km/s
2|¿Cómo se llama el cambio de sólido a líquido?|Fusión|Evaporación|Condensación|Sublimación
3|¿Cómo se llama el paso directo de sólido a gas?|Sublimación|Fusión|Solidificación|Condensación
2|¿Qué científica ganó dos premios Nobel en distintas ciencias?|Marie Curie|Rosalind Franklin|Ada Lovelace|Lise Meitner
1|¿Qué instrumento se usa para medir la temperatura?|Termómetro|Barómetro|Anemómetro|Higrómetro
2|¿Qué instrumento mide la presión atmosférica?|Barómetro|Termómetro|Pluviómetro|Sismógrafo
3|¿Cuál es el pH del agua pura a 25 °C?|7|1|14|10
2|¿Qué tipo de energía tiene un objeto en movimiento?|Cinética|Potencial|Química|Nuclear
3|¿Qué partícula del átomo tiene carga negativa?|Electrón|Protón|Neutrón|Núcleo
3|¿Qué partícula del átomo no tiene carga?|Neutrón|Protón|Electrón|Ion
2|¿Cuántos colores tiene el arcoíris?|7|5|6|8
3|¿Cómo se llama la fuerza que se opone al movimiento entre superficies?|Rozamiento|Gravedad|Inercia|Empuje
1|¿A qué temperatura hierve el agua a nivel del mar?|100 °C|50 °C|80 °C|120 °C
1|¿A qué temperatura se congela el agua?|0 °C|-10 °C|10 °C|4 °C
1|¿Qué gas respiramos para vivir?|Oxígeno|Nitrógeno|Helio|Dióxido de carbono
1|¿Qué gas exhalamos al respirar?|Dióxido de carbono|Oxígeno|Hidrógeno|Helio
1|¿Qué fuerza hace que las cosas caigan al suelo?|La gravedad|El magnetismo|La fricción|La electricidad
1|¿Cuántos estados de la materia se enseñan en la escuela primaria?|3: sólido, líquido y gaseoso|2|5|7
1|¿Qué necesitan las plantas para hacer la fotosíntesis?|Luz, agua y dióxido de carbono|Luz, oxígeno y nitrógeno|Agua, sal y oxígeno|Oscuridad, agua y calor
1|¿Qué instrumento sirve para ver cosas muy pequeñas?|Microscopio|Telescopio|Periscopio|Estetoscopio
1|¿Qué instrumento mide la temperatura?|Termómetro|Barómetro|Velocímetro|Balanza
1|¿Qué atrae un imán?|El hierro|El cobre|El aluminio|El oro
2|¿Qué científico formuló la ley de la gravitación universal?|Isaac Newton|Einstein|Kepler|Copérnico
2|¿Qué científico propuso la teoría de la evolución por selección natural?|Charles Darwin|Gregor Mendel|Louis Pasteur|Lamarck
2|¿Quién es considerado el padre de la genética?|Gregor Mendel|Darwin|Watson|Pasteur
2|¿Qué científica ganó dos premios Nobel en ciencias distintas?|Marie Curie|Rosalind Franklin|Ada Lovelace|Lise Meitner
2|¿Qué científico descubrió la penicilina?|Alexander Fleming|Louis Pasteur|Robert Koch|Edward Jenner
2|¿Cuál es la velocidad de la luz, aproximadamente?|300.000 km/s|300 km/s|30.000 km/s|3.000.000 km/s
2|¿Qué parte del átomo tiene carga negativa?|El electrón|El protón|El neutrón|El núcleo
2|¿Qué parte del átomo no tiene carga?|El neutrón|El electrón|El protón|El ion
2|¿Qué unidad mide la fuerza?|Newton|Julio|Vatio|Pascal
2|¿Qué unidad mide la energía?|Julio|Newton|Amperio|Voltio
2|¿Qué unidad mide la corriente eléctrica?|Amperio|Voltio|Ohmio|Vatio
2|¿Qué unidad mide la resistencia eléctrica?|Ohmio|Voltio|Amperio|Hercio
2|¿Qué unidad mide la frecuencia?|Hercio|Decibel|Newton|Lumen
2|¿Qué mide la escala de Richter?|La magnitud de los terremotos|El viento|La dureza de los minerales|La acidez
2|¿Qué mide la escala de Mohs?|La dureza de los minerales|Los terremotos|La temperatura|El brillo de las estrellas
2|¿Cuál es el mineral más duro de la escala de Mohs?|Diamante|Cuarzo|Topacio|Corindón
2|¿Qué valor de pH tiene el agua pura?|7|0|14|1
2|¿Qué tipo de energía produce un panel solar?|Eléctrica|Nuclear|Eólica|Geotérmica
2|¿Qué color se obtiene al mezclar luz roja, verde y azul?|Blanco|Negro|Marrón|Gris
2|¿Qué fenómeno separa la luz blanca en colores en un prisma?|La refracción|La reflexión|La difracción del sonido|La evaporación
2|¿Qué viaja más rápido, la luz o el sonido?|La luz|El sonido|Viajan igual|Depende del día
2|¿En qué medio no puede viajar el sonido?|En el vacío|En el agua|En el aire|En el metal
3|¿Qué partícula descubrió J. J. Thomson en 1897?|El electrón|El neutrón|El protón|El fotón
3|¿Quién descubrió el neutrón?|James Chadwick|Ernest Rutherford|Niels Bohr|Enrico Fermi
3|¿Qué científico propuso el modelo atómico con núcleo tras el experimento de la lámina de oro?|Ernest Rutherford|Dalton|Bohr|Thomson
3|¿Qué ecuación es la más famosa de Einstein?|E = mc²|F = ma|PV = nRT|V = IR
3|¿Qué ley dice que a toda acción corresponde una reacción igual y opuesta?|Tercera ley de Newton|Primera ley de Newton|Ley de Ohm|Ley de Boyle
3|¿Qué ley relaciona voltaje, corriente y resistencia?|Ley de Ohm|Ley de Hooke|Ley de Coulomb|Ley de Faraday
3|¿Qué es el cero absoluto en grados Celsius, aproximadamente?|-273 °C|-100 °C|-459 °C|0 °C
3|¿Qué científico argentino ganó el Nobel de Medicina en 1947?|Bernardo Houssay|Luis Federico Leloir|César Milstein|René Favaloro
3|¿Qué científico argentino ganó el Nobel de Química en 1970?|Luis Federico Leloir|Bernardo Houssay|César Milstein|Carlos Saavedra Lamas
3|¿Qué científico argentino ganó el Nobel de Medicina en 1984 por los anticuerpos monoclonales?|César Milstein|Leloir|Houssay|Favaloro
3|¿Qué médico argentino desarrolló el bypass coronario?|René Favaloro|Bernardo Houssay|Ramón Carrillo|Cecilia Grierson
3|¿Quién fue la primera médica argentina?|Cecilia Grierson|Alicia Moreau|Julieta Lanteri|Elvira Rawson
3|¿Qué constante física se representa con la letra h?|Constante de Planck|Constante gravitatoria|Número de Avogadro|Constante de Boltzmann
3|¿Cuántos huesos tiene el oído medio?|3|1|5|7
1|¿Qué estado del agua es el hielo?|Sólido|Líquido|Gaseoso|Plasma
1|¿Qué estado del agua es el vapor?|Gaseoso|Sólido|Líquido|Cristal
1|¿Qué fenómeno hace que el agua se convierta en vapor al calentarla?|Evaporación|Condensación|Fusión|Solidificación
1|¿Qué pasa con el hielo cuando hace calor?|Se derrite (fusión)|Se sublima siempre|Se condensa|Se solidifica más
1|¿De dónde obtienen energía las plantas?|De la luz del Sol|Del suelo directamente|Del oxígeno del aire|Del agua de lluvia
1|¿Qué parte de la planta absorbe agua del suelo?|La raíz|La hoja|La flor|El fruto
1|¿Qué parte de la planta suele hacer la fotosíntesis?|La hoja|La raíz|La semilla|La corteza
2|¿Qué gas liberan las plantas en la fotosíntesis?|Oxígeno|Dióxido de carbono|Nitrógeno|Metano
2|¿Qué pigmento verde tienen las plantas?|Clorofila|Melanina|Caroteno|Hemoglobina
2|¿Qué es la condensación?|El paso de gas a líquido|De sólido a líquido|De líquido a sólido|De sólido a gas
2|¿Qué es la sublimación?|El paso directo de sólido a gas|De gas a líquido|De líquido a gas|De líquido a sólido
2|¿Qué ciclo describe el movimiento del agua entre mar, nubes y lluvia?|El ciclo del agua|El ciclo de Krebs|El ciclo lunar|El ciclo de la roca
2|¿Qué tipo de roca se forma al enfriarse el magma?|Ígnea|Sedimentaria|Metamórfica|Caliza
2|¿Qué tipo de roca se forma por capas de sedimentos?|Sedimentaria|Ígnea|Metamórfica|Volcánica
2|¿Qué capa de la Tierra está debajo de la corteza?|El manto|El núcleo|La atmósfera|La litosfera
2|¿De qué está hecho principalmente el núcleo de la Tierra?|Hierro y níquel|Roca y agua|Oro y plata|Carbono
2|¿Qué capa de la atmósfera protege de los rayos ultravioleta?|La capa de ozono|La troposfera baja|La ionosfera|La exosfera
2|¿Qué es un ecosistema?|Seres vivos y su ambiente interactuando|Un tipo de célula|Un planeta|Una máquina
2|¿Qué es un herbívoro en una cadena alimentaria?|Un consumidor primario|Un productor|Un descomponedor|Un depredador tope
2|¿Qué organismos descomponen la materia muerta?|Hongos y bacterias|Plantas|Aves|Peces
2|¿Qué es la célula?|La unidad básica de los seres vivos|Un órgano|Un tejido grande|Un átomo
2|¿Qué orgánulo produce energía en la célula?|La mitocondria|El núcleo|La vacuola|La pared celular
2|¿Qué molécula guarda la información genética?|ADN|ATP|Glucosa|Colesterol
2|¿Qué científicos describieron la doble hélice del ADN en 1953?|Watson y Crick|Darwin y Wallace|Curie y Becquerel|Pasteur y Koch
2|¿Qué científica tomó la famosa "Foto 51" del ADN?|Rosalind Franklin|Marie Curie|Barbara McClintock|Dorothy Hodgkin
3|¿Qué ley dice que un cuerpo en reposo sigue en reposo si no actúa una fuerza?|Primera ley de Newton, de inercia|Segunda ley|Tercera ley|Ley de Hooke
3|¿Qué fórmula expresa la segunda ley de Newton?|F = m · a|E = mc²|V = I · R|P = m · g · h
3|¿Qué principio explica que un barco flote?|El principio de Arquímedes|El de Pascal|El de Bernoulli|El de Fermat
3|¿Qué principio explica la sustentación de las alas de un avión, en parte?|El de Bernoulli|El de Arquímedes|El de Pascal|El de Huygens
3|¿Qué ley relaciona la presión y el volumen de un gas a temperatura constante?|Ley de Boyle|Ley de Charles|Ley de Ohm|Ley de Hooke
3|¿Qué científico descubrió la radiactividad en 1896?|Henri Becquerel|Marie Curie|Rutherford|Röntgen
3|¿Qué elementos descubrieron los esposos Curie?|Polonio y radio|Uranio y torio|Radón y helio|Plutonio y cesio
3|¿Qué es un isótopo?|Átomos del mismo elemento con distinto número de neutrones|Una molécula de agua|Un ion positivo|Un tipo de enlace
3|¿Qué partícula de luz describió Einstein en el efecto fotoeléctrico?|El fotón|El electrón|El quark|El gluón
3|¿Qué partícula fue confirmada en el CERN en 2012?|El bosón de Higgs|El neutrino|El quark top|El positrón
3|¿Qué es la entropía, en términos simples?|Una medida del desorden de un sistema|La energía del Sol|La velocidad del sonido|La masa de un átomo
3|¿Qué teoría describe el origen del universo con una gran expansión?|El Big Bang|La deriva continental|La relatividad especial|La evolución
3|¿Qué científico propuso la deriva continental?|Alfred Wegener|Charles Lyell|James Hutton|Darwin
3|¿Qué supercontinente unía todos los continentes hace unos 300 millones de años?|Pangea|Gondwana|Laurasia|Rodinia
3|¿Qué naturalista argentino estudió fósiles y fundó una teoría sobre el origen del hombre en la pampa?|Florentino Ameghino|Francisco P. Moreno|Eduardo Holmberg|Ángel Gallardo
3|¿Qué dinosaurio gigante fue hallado en Neuquén y es de los más grandes conocidos?|Argentinosaurus|Tyrannosaurus|Velociraptor|Triceratops
3|¿Qué dinosaurio carnívoro argentino fue de los más grandes, hallado en Neuquén?|Giganotosaurus|Tiranosaurio|Alosaurio|Espinosaurio
## cuerpo|Cuerpo humano|🫀
1|¿Cuántos huesos tiene aproximadamente un adulto?|206|150|300|412
1|¿Qué órgano bombea la sangre?|El corazón|El hígado|El pulmón|El riñón
2|¿Cuál es el órgano más grande del cuerpo humano?|La piel|El hígado|El intestino|El cerebro
2|¿Cuál es el hueso más largo del cuerpo?|El fémur|La tibia|El húmero|La columna
2|¿Cuántos dientes tiene un adulto con la dentadura completa?|32|28|24|36
2|¿Qué órgano filtra la sangre y produce la orina?|El riñón|El hígado|El páncreas|El bazo
3|¿Qué glándula produce la insulina?|El páncreas|La tiroides|El hígado|La hipófisis
2|¿Cuántas cámaras tiene el corazón humano?|4|2|3|6
2|¿En qué parte del ojo está la pupila?|En el iris|En la retina|En el cristalino|En la córnea
3|¿Cuál es el hueso más pequeño del cuerpo?|El estribo|El martillo|La falange|El yunque
1|¿Qué sentido se asocia con la lengua?|El gusto|El olfato|El tacto|El oído
2|¿Qué transporta la hemoglobina?|Oxígeno|Glucosa|Agua|Proteínas
2|¿Qué tipo de sangre es el donante universal?|0 negativo|AB positivo|A positivo|B negativo
3|¿Cómo se llama el músculo que separa el tórax del abdomen?|Diafragma|Bíceps|Trapecio|Pectoral
2|¿Qué órgano almacena la bilis?|La vesícula biliar|El estómago|El páncreas|El riñón
1|¿Cuántos pulmones tenemos?|2|1|3|4
3|¿Cómo se llaman las células que defienden al cuerpo de infecciones?|Glóbulos blancos|Glóbulos rojos|Plaquetas|Neuronas
2|¿Qué vitamina produce la piel con el sol?|Vitamina D|Vitamina C|Vitamina A|Vitamina B12
1|¿Con qué órgano respiramos?|Los pulmones|El estómago|El corazón|Los riñones
1|¿Cuántos sentidos tiene el cuerpo según la enseñanza clásica?|5|3|7|10
1|¿Qué órgano usamos para pensar?|El cerebro|El corazón|El hígado|El páncreas
1|¿Qué parte del cuerpo protege al cerebro?|El cráneo|Las costillas|La columna|La pelvis
1|¿Cuántos dedos tiene una persona en total, entre manos y pies?|20|10|15|24
1|¿Qué protegen las costillas?|Los pulmones y el corazón|El cerebro|Los riñones|El estómago
1|¿Qué parte del ojo tiene color?|El iris|La pupila|La córnea|La retina
1|¿Dónde se digiere la comida principalmente?|En el estómago e intestinos|En los pulmones|En el corazón|En el cerebro
1|¿Qué líquido rojo circula por las venas?|La sangre|La linfa|La saliva|El sudor
2|¿Cuántos huesos tiene un adulto?|206|186|226|300
2|¿Qué órgano filtra la sangre y produce orina?|Los riñones|El hígado|El bazo|La vejiga
2|¿Qué órgano produce la bilis?|El hígado|La vesícula|El páncreas|El estómago
2|¿Qué órgano produce la insulina?|El páncreas|El hígado|El riñón|El bazo
2|¿Qué células de la sangre transportan oxígeno?|Glóbulos rojos|Glóbulos blancos|Plaquetas|Neuronas
2|¿Qué células de la sangre defienden de infecciones?|Glóbulos blancos|Glóbulos rojos|Plaquetas|Plasma
2|¿Qué ayudan a hacer las plaquetas?|Coagular la sangre|Transportar oxígeno|Digerir|Pensar
2|¿Qué músculo es el más grande del cuerpo?|El glúteo mayor|El bíceps|El cuádriceps|El corazón
2|¿Qué vitamina abunda en los cítricos?|Vitamina C|Vitamina D|Vitamina K|Vitamina E
2|¿Qué mineral es clave para huesos y dientes?|Calcio|Hierro|Sodio|Yodo
2|¿Qué mineral forma parte de la hemoglobina?|Hierro|Calcio|Zinc|Potasio
2|¿Cuál es el grupo sanguíneo donante universal?|O negativo|AB positivo|A positivo|B negativo
2|¿Cuál es el grupo sanguíneo receptor universal?|AB positivo|O negativo|A negativo|B positivo
2|¿Cuántos dientes de leche tiene un niño?|20|32|28|16
2|¿Qué conecta los músculos con los huesos?|Los tendones|Los ligamentos|Los cartílagos|Los nervios
2|¿Qué une hueso con hueso en las articulaciones?|Los ligamentos|Los tendones|Las venas|Los músculos
2|¿Qué parte del cerebro controla el equilibrio?|El cerebelo|El hipotálamo|El bulbo raquídeo|La corteza frontal
2|¿Cuál es la temperatura normal del cuerpo humano?|Alrededor de 36,5 °C|30 °C|40 °C|33 °C
3|¿Cuántos litros de sangre tiene un adulto, aproximadamente?|5|2|10|8
3|¿Qué arteria es la más grande del cuerpo?|La aorta|La carótida|La femoral|La pulmonar
3|¿Cuál es la glándula más grande del cuerpo?|El hígado|El páncreas|La tiroides|La hipófisis
3|¿Qué glándula regula el metabolismo y está en el cuello?|La tiroides|La hipófisis|Las suprarrenales|El timo
3|¿Qué hormona se libera ante el miedo o el estrés agudo?|Adrenalina|Insulina|Melatonina|Estrógeno
3|¿Qué hormona regula el sueño?|Melatonina|Insulina|Adrenalina|Tiroxina
3|¿Cuántos pares de cromosomas tiene el ser humano?|23|46|21|24
3|¿Qué parte de la neurona recibe señales de otras?|Las dendritas|El axón|La mielina|El núcleo
3|¿Cuántas vértebras tiene la columna cervical?|7|5|12|10
3|¿Cuántos pares de costillas tiene una persona?|12|10|14|11
3|¿Qué parte del ojo convierte la luz en señales nerviosas?|La retina|El cristalino|La córnea|El iris
3|¿Qué parte del intestino absorbe la mayoría de los nutrientes?|El intestino delgado|El intestino grueso|El estómago|El esófago
1|¿Con qué sentido percibimos los olores?|El olfato|El gusto|El tacto|La vista
1|¿Qué órgano es el principal del sentido del tacto?|La piel|Los ojos|La nariz|La lengua
1|¿Con qué órgano sentimos los sabores?|La lengua|La nariz|Los dientes|Los labios
1|¿Qué parte del cuerpo une la mano con el brazo?|La muñeca|El codo|El hombro|El tobillo
1|¿Qué parte del cuerpo une el pie con la pierna?|El tobillo|La rodilla|La cadera|La muñeca
1|¿Qué parte del cuerpo une el brazo y el antebrazo?|El codo|La muñeca|El hombro|La rodilla
1|¿Qué parte del cuerpo usamos para masticar?|Los dientes|La lengua|Los labios|La garganta
1|¿Cuántos ojos tiene una persona?|2|1|3|4
2|¿Qué es el ombligo?|La cicatriz del cordón umbilical|Un músculo|Un hueso|Una glándula
2|¿Qué tubo lleva la comida de la boca al estómago?|El esófago|La tráquea|La laringe|El intestino
2|¿Qué tubo lleva el aire a los pulmones?|La tráquea|El esófago|La faringe|El bronquiolo final
2|¿Dónde están las cuerdas vocales?|En la laringe|En la nariz|En los pulmones|En el esófago
2|¿Qué músculo ayuda a respirar y está debajo de los pulmones?|El diafragma|El abdominal|El pectoral|El trapecio
2|¿Qué hueso forma la mandíbula inferior?|El maxilar inferior|El esfenoides|El occipital|El temporal
2|¿Qué hueso es la rótula?|El de la rodilla|El del codo|El del hombro|El de la cadera
2|¿Dónde está la tibia?|En la pierna|En el brazo|En el cráneo|En el pie
2|¿Dónde está el húmero?|En el brazo|En la pierna|En la pelvis|En la columna
2|¿Qué órgano tiene forma de frijol y hay dos?|Los riñones|Los pulmones|Los ovarios únicamente|El corazón
2|¿Qué sustancia da color a la piel?|La melanina|La hemoglobina|La insulina|La queratina
2|¿De qué proteína están hechos el pelo y las uñas?|Queratina|Colágeno|Melanina|Hemoglobina
2|¿Qué proteína de la sangre transporta oxígeno?|Hemoglobina|Insulina|Queratina|Albúmina
2|¿Qué parte del ojo regula cuánta luz entra?|La pupila mediante el iris|La retina|El nervio óptico|La esclerótica
2|¿Qué parte del oído nos ayuda con el equilibrio?|El oído interno|El tímpano|La oreja|El conducto auditivo
2|¿Qué glándulas producen la saliva?|Las salivales|Las sudoríparas|La tiroides|Las suprarrenales
2|¿Qué órgano acumula la orina antes de expulsarla?|La vejiga|El riñón|El uréter|El intestino
2|¿Qué parte del cerebro es la más grande?|El cerebro (hemisferios)|El cerebelo|El bulbo raquídeo|El tálamo
2|¿Qué sistema del cuerpo incluye cerebro, médula y nervios?|El sistema nervioso|El sistema digestivo|El sistema circulatorio|El sistema óseo
3|¿Qué hueso protege la médula espinal?|La columna vertebral|El esternón|La clavícula|El fémur
3|¿Cuántas vértebras tiene la columna humana, aproximadamente, sin contar las fusionadas?|24 móviles|12|50|100
3|¿Qué hueso plano está en el centro del pecho?|El esternón|La clavícula|El omóplato|El atlas
3|¿Cómo se llama la primera vértebra del cuello?|Atlas|Axis|Sacro|Cóccix
3|¿Qué tejido conecta los huesos en las articulaciones y amortigua?|El cartílago|El músculo liso|La grasa|El tendón
3|¿Qué válvula separa la aurícula y el ventrículo izquierdos?|La mitral|La tricúspide|La aórtica|La pulmonar
3|¿Qué vaso lleva sangre del corazón a los pulmones?|La arteria pulmonar|La vena cava|La aorta|La vena pulmonar
3|¿Qué vasos son los más finos del cuerpo?|Los capilares|Las arterias|Las venas|La aorta
3|¿Qué órgano produce glóbulos rojos en el adulto?|La médula ósea|El bazo|El hígado|El corazón
3|¿Qué glándula está en el cerebro y controla a otras glándulas?|La hipófisis|La tiroides|El páncreas|El timo
3|¿Qué parte del cerebro regula la temperatura y el hambre?|El hipotálamo|El cerebelo|La corteza occipital|El hipocampo
3|¿Qué parte del cerebro es clave para la memoria?|El hipocampo|El cerebelo|El bulbo|La hipófisis
3|¿Qué lóbulo del cerebro procesa la visión?|El occipital|El frontal|El temporal|El parietal
3|¿Qué enzima de la saliva empieza a digerir el almidón?|La amilasa|La pepsina|La lipasa|La tripsina
3|¿Qué ácido produce el estómago para digerir?|Ácido clorhídrico|Ácido sulfúrico|Ácido cítrico|Ácido acético
3|¿Qué órgano absorbe principalmente el agua de los restos de comida?|El intestino grueso|El estómago|El esófago|El páncreas
3|¿Qué tipo de células transmiten impulsos nerviosos?|Neuronas|Eritrocitos|Osteocitos|Adipocitos
3|¿Qué sustancia recubre los axones y acelera los impulsos?|La mielina|La melanina|La queratina|El colesterol
3|¿Cuántos dientes definitivos tiene un adulto sin muelas del juicio?|28|32|24|30
## animales|Animales|🐾
1|¿Cuál es el animal terrestre más rápido?|El guepardo|El león|El caballo|La gacela
1|¿Cuál es el animal más grande del planeta?|La ballena azul|El elefante africano|El tiburón ballena|La jirafa
1|¿Cuántas patas tiene una araña?|8|6|10|4
1|¿Cuántas patas tiene un insecto?|6|8|4|10
2|¿Qué animal es el hornero?|Un ave|Un reptil|Un mamífero|Un insecto
2|¿Cuál es el roedor más grande del mundo?|El carpincho|La vizcacha|El castor|La nutria
2|¿Qué mamífero puede volar?|El murciélago|La ardilla voladora|El colibrí|El pingüino
2|¿Cómo se llama la cría del caballo?|Potrillo|Ternero|Cachorro|Lechón
2|¿Qué animal tiene la gestación más larga?|El elefante|La ballena|La jirafa|El rinoceronte
2|¿Cuántos corazones tiene un pulpo?|3|1|2|5
3|¿Qué ave fue elegida ave nacional argentina en 1928 por votación escolar?|El hornero|El cóndor|El ñandú|El tero
1|¿Qué animal es conocido como "el rey de la selva"?|El león|El tigre|El elefante|El gorila
2|¿De qué se alimenta principalmente el oso panda?|Bambú|Peces|Frutas|Insectos
2|¿Qué animal cambia de color para camuflarse?|El camaleón|La iguana|La tortuga|El cocodrilo
3|¿Cuál es el único mamífero que pone huevos, junto con los equidnas?|El ornitorrinco|El canguro|El koala|El armadillo
2|¿Qué animal produce la seda?|El gusano de seda|La araña|La abeja|La polilla gris
2|¿Dónde viven los pingüinos emperador?|En la Antártida|En el Ártico|En Groenlandia|En Alaska
1|¿Qué animal hace "miau"?|El gato|El perro|La vaca|El pato
2|¿Cómo se llama la cría de la vaca?|Ternero|Potrillo|Cordero|Lechón
3|¿Cuál es el ave más grande del mundo?|El avestruz|El cóndor|El emú|El albatros
2|¿Qué animal es un marsupial?|El canguro|El mono|El oso|El lobo
1|¿Qué animal es conocido como el rey de la selva?|El león|El tigre|El elefante|El gorila
1|¿Qué animal da leche que tomamos habitualmente?|La vaca|El caballo|El cerdo|La gallina
1|¿Qué animal pone huevos y hace "cocoroco"?|La gallina|El pato|La vaca|El perro
1|¿Qué animal tiene trompa?|El elefante|El rinoceronte|La jirafa|El hipopótamo
1|¿Qué animal tiene el cuello más largo?|La jirafa|El avestruz|El camello|El caballo
1|¿Qué insecto produce miel?|La abeja|La avispa|La hormiga|La mosca
1|¿Qué animal es símbolo de Australia y lleva a su cría en una bolsa?|El canguro|El koala|El ornitorrinco|El emú
1|¿Qué ave no puede volar y vive en la Antártida?|El pingüino|La gaviota|El albatros|El cóndor
1|¿Qué animal es el más grande del planeta?|La ballena azul|El elefante africano|El tiburón ballena|La jirafa
1|¿En qué se convierte una oruga?|En mariposa|En abeja|En escarabajo|En araña
1|¿Qué animal es el mejor amigo del hombre según el dicho?|El perro|El gato|El caballo|El loro
2|¿Cómo se llama la cría de la oveja?|Cordero|Lechón|Ternero|Pollito
2|¿Cómo se llama la cría del cerdo?|Lechón|Cordero|Potrillo|Cabrito
2|¿Qué animal es un marsupial americano?|La comadreja overa|El canguro|El koala|El wombat
2|¿Qué ave voladora tiene una de las mayores envergaduras y vive en los Andes?|El cóndor andino|El águila calva|El halcón|El ñandú
2|¿Qué ave corredora vive en las llanuras argentinas?|El ñandú|El avestruz|El emú|El kiwi
2|¿Qué mamífero pone huevos y tiene pico de pato?|El ornitorrinco|El castor|La nutria|El pato
2|¿Qué animal es el felino más grande de América?|El yaguareté|El puma|El ocelote|El gato montés
2|¿Qué animal es el roedor más grande del mundo?|El carpincho|El castor|La vizcacha|La liebre patagónica
2|¿Qué animal es el más lento del mundo entre los mamíferos?|El perezoso|El koala|La tortuga|El caracol
2|¿Qué animal NO es un mamífero?|El tiburón|El delfín|La ballena|La foca
2|¿Qué animal es un anfibio?|La rana|La lagartija|La serpiente|La tortuga
2|¿Qué animal es un reptil?|El cocodrilo|La salamandra|La rana|El delfín
2|¿Qué come el oso panda principalmente?|Bambú|Pescado|Miel|Carne
2|¿Qué animal construye diques en los ríos?|El castor|La nutria|El carpincho|El pato
2|¿Cómo se llama el grupo de lobos?|Manada|Cardumen|Bandada|Enjambre
2|¿Cómo se llama el grupo de peces?|Cardumen|Manada|Bandada|Jauría
2|¿Cómo se llama el grupo de abejas?|Enjambre|Rebaño|Cardumen|Piara
2|¿Qué animal es el más venenoso del mar, según muchos expertos?|La avispa de mar|El tiburón blanco|La morena|El pez payaso
2|¿Qué serpiente es la más larga del mundo?|La pitón reticulada|La anaconda|La cobra real|La boa
2|¿Qué animal emite ecolocalización para orientarse en la oscuridad?|El murciélago|La lechuza|El gato|El topo
3|¿Cuántas jorobas tiene un camello bactriano?|2|1|3|Ninguna
3|¿Cuántas jorobas tiene un dromedario?|1|2|3|Ninguna
3|¿Qué animal argentino es el monumento natural de la provincia de Misiones?|El yaguareté|El tapir|El oso hormiguero|El aguará guazú
3|¿Qué cánido de patas largas vive en el norte argentino?|El aguará guazú|El zorro gris|El lobo marino|El coyote
3|¿Qué ballena llega cada año a Península Valdés?|La ballena franca austral|La ballena azul|La jorobada|El cachalote
3|¿Qué ave es el ave nacional argentina?|El hornero|El cóndor|El ñandú|El benteveo
3|¿Qué animal es el ancestro salvaje de la llama?|El guanaco|La vicuña|La alpaca|El camello
3|¿Qué camélido silvestre de la Puna tiene la lana más fina?|La vicuña|El guanaco|La llama|La alpaca
3|¿Qué animal tiene el mordisco más fuerte medido?|El cocodrilo de agua salada|El tiburón blanco|El león|La hiena
3|¿Qué mamífero marino tiene un colmillo largo en espiral?|El narval|La morsa|El dugongo|La orca
3|¿Qué insecto puede cargar muchas veces su propio peso, uno de los más fuertes?|El escarabajo pelotero|La mosca|El mosquito|La libélula
3|¿Qué animal tiene la gestación más corta de los mamíferos, unos 12 días?|La zarigüeya|El ratón|El conejo|El hámster
1|¿Qué animal hace "muuu"?|La vaca|La oveja|El caballo|El cerdo
1|¿Qué animal tiene caparazón y es muy lento en tierra?|La tortuga|El armadillo|El cangrejo ermitaño|El pangolín
1|¿Qué animal vive en una colmena?|La abeja|La hormiga|La avispa solitaria|La mariposa
1|¿Qué animal salta y vive en estanques, y croa?|La rana|El axolote|La salamandra|El tritón
1|¿Qué animal tiene púas para defenderse?|El puercoespín|El conejo|El hámster|La ardilla
1|¿Qué animal es famoso por su memoria y sus grandes orejas?|El elefante|El burro|El conejo|El murciélago
1|¿Qué ave habla imitando sonidos humanos?|El loro|La paloma|El gorrión|La gallina
1|¿Qué animal marino tiene ocho brazos con ventosas?|El pulpo|El calamar|La sepia|El nautilo
2|¿Qué animal es el más alto del mundo?|La jirafa|El elefante|El avestruz|El camello
2|¿Qué animal tiene la mordida más famosa del Amazonas y dientes afilados en cardumen?|La piraña|El dorado|El surubí|El pacú
2|¿Qué tiburón es el pez más grande del mundo?|El tiburón ballena|El tiburón blanco|El tiburón martillo|El tiburón tigre
2|¿Qué animal hiberna en invierno en muchas regiones frías?|El oso|El león|La jirafa|El camello
2|¿Qué animal es el símbolo de China y come bambú?|El oso panda|El tigre|El yak|El mono dorado
2|¿Qué ave rosada se para en una pata?|El flamenco|La garza|La cigüeña|El ibis
2|¿Qué ave es el símbolo de la paz?|La paloma blanca|El águila|El cisne|El colibrí
2|¿Qué ave nocturna es símbolo de la sabiduría?|La lechuza o el búho|El cuervo|El halcón|La gaviota
2|¿Qué animal es pariente del caballo y tiene rayas?|La cebra|El okapi|El burro|La mula
2|¿Qué animal es una cruza de yegua y burro?|La mula|La cebra|El poni|El asno salvaje
2|¿Qué animal es el pariente más cercano a la jirafa?|El okapi|El camello|El ciervo|El antílope
2|¿Qué animal tiene el olfato más desarrollado entre estos?|El oso|El gato|El caballo|El conejo
2|¿Qué animal argentino se hace bolita para protegerse?|El mataco o quirquincho bola|El zorro|La vizcacha|La mara
2|¿Qué roedor argentino parecido a una liebre vive en la Patagonia?|La mara|La vizcacha|El cuis|La chinchilla
2|¿Qué animal argentino de río tiene patas palmeadas y es el roedor más grande?|El carpincho|El coipo|La nutria marina|El castor
2|¿Qué mamífero marino vive en las costas patagónicas y tiene melena el macho?|El lobo marino de un pelo|La foca leopardo|El elefante marino|La morsa
2|¿Qué animal es el más grande de la Patagonia terrestre entre los herbívoros nativos?|El guanaco|El huemul|El ñandú|La mara
2|¿Qué ciervo está en peligro y aparece en el escudo chileno?|El huemul|El ciervo de los pantanos|El venado de las pampas|El pudú
2|¿Qué ciervo es uno de los más pequeños del mundo y vive en los bosques andinos?|El pudú|El huemul|La corzuela|El ciervo colorado
2|¿Qué animal argentino come hormigas con su lengua larga?|El oso hormiguero|El tatú carreta|El aguará guazú|El coatí
3|¿Qué animal de Australia pone huevos y tiene púas?|El equidna|El ornitorrinco|El wombat|El demonio de Tasmania
3|¿Qué ave de Nueva Zelanda no vuela y da nombre a una fruta?|El kiwi|El emú|El kakapo|El moa
3|¿Qué ave puede imitar casi cualquier sonido, incluso una motosierra?|El ave lira|El loro gris|El cuervo|El sinsonte
3|¿Qué pez puede dar descargas eléctricas fuertes?|La anguila eléctrica|La raya común|El pez globo|El pez espada
3|¿Qué animal es la medusa con tentáculos de varios metros llamada "fragata portuguesa"?|Un sifonóforo, colonia de organismos|Una medusa simple|Un pulpo|Un pez
3|¿Qué animal tiene el récord del ave más rápida en picada?|El halcón peregrino|El águila real|El vencejo|El albatros
3|¿Qué ave tiene la mayor envergadura del mundo?|El albatros viajero|El cóndor andino|El pelícano|El marabú
3|¿Qué animal argentino es el armadillo más grande del mundo?|El tatú carreta|El pichiciego|El peludo|El mataco
3|¿Qué armadillo argentino diminuto y rosado vive bajo la arena?|El pichiciego|El tatú carreta|El peludo|La mulita
3|¿Qué tortuga marina es la más grande del mundo?|La tortuga laúd|La tortuga verde|La carey|La boba
3|¿Qué animal tiene sangre fría?|Los reptiles|Los mamíferos|Las aves|Los murciélagos
3|¿Qué tipo de animal es la ballena?|Mamífero|Pez|Anfibio|Reptil
3|¿Qué insecto social cultiva hongos en sus nidos?|La hormiga cortadora de hojas|La abeja|La avispa|La cucaracha
## geografia|Geografía|🗺️
1|¿Cuál es el océano más grande?|Pacífico|Atlántico|Índico|Ártico
2|¿Cuál es el río más caudaloso del mundo?|Amazonas|Nilo|Misisipi|Yangtsé
2|¿Cuál es la montaña más alta del mundo?|Everest|Aconcagua|K2|Kilimanjaro
2|¿Cuál es la montaña más alta de América?|Aconcagua|Everest|Denali|Chimborazo
2|¿Cuál es el desierto cálido más grande del mundo?|Sahara|Atacama|Gobi|Kalahari
3|¿Cuál es el desierto más árido del mundo (no polar)?|Atacama|Sahara|Gobi|Namib
2|¿Cuál es el país más grande del mundo en superficie?|Rusia|Canadá|China|Estados Unidos
2|¿Cuál es el país más poblado de América del Sur?|Brasil|Argentina|Colombia|Perú
2|¿Qué país tiene forma de bota?|Italia|Grecia|Portugal|Croacia
2|¿Qué estrecho separa a Sudamérica de la Antártida?|Pasaje de Drake|Estrecho de Gibraltar|Canal de Panamá|Estrecho de Bering
3|¿En qué país está el lago Titicaca, además de Perú?|Bolivia|Chile|Ecuador|Argentina
2|¿Qué cataratas están en la frontera entre Argentina y Brasil?|Iguazú|Niágara|Victoria|Ángel
2|¿Por qué país pasa la línea del Ecuador y le da nombre?|Ecuador|Colombia|Perú|Venezuela
3|¿Cuál es el lago más profundo del mundo?|Baikal|Titicaca|Victoria|Superior
2|¿Qué río pasa por El Cairo?|Nilo|Congo|Níger|Tigris
2|¿Qué río pasa por París?|Sena|Támesis|Danubio|Rin
2|¿Qué río pasa por Londres?|Támesis|Sena|Tíber|Elba
3|¿Qué río pasa por Roma?|Tíber|Po|Arno|Danubio
2|¿Cuál es el país más pequeño del mundo?|Ciudad del Vaticano|Mónaco|San Marino|Liechtenstein
2|¿En qué continente está el desierto de Gobi?|Asia|África|América|Oceanía
1|¿Qué país es vecino de Argentina al oeste?|Chile|Uruguay|Paraguay|Brasil
1|¿Cuál es el continente más grande?|Asia|África|América|Europa
1|¿Qué río atraviesa Egipto?|Nilo|Amazonas|Danubio|Ganges
1|¿En qué continente está el desierto del Sahara?|África|Asia|América|Oceanía
1|¿Qué océano baña la costa argentina?|Atlántico|Pacífico|Índico|Ártico
1|¿Qué cordillera recorre el oeste de Sudamérica?|Los Andes|Los Alpes|El Himalaya|Los Urales
1|¿Qué país es el más largo y angosto de Sudamérica?|Chile|Perú|Argentina|Uruguay
1|¿En qué país están las cataratas del Niágara, entre otros?|Estados Unidos y Canadá|México|Brasil|Argentina
1|¿Qué país es famoso por los canguros?|Australia|Nueva Zelanda|Sudáfrica|Indonesia
2|¿Cuál es el país más grande del mundo por superficie?|Rusia|Canadá|China|Estados Unidos
2|¿Cuál es el país más grande de Sudamérica?|Brasil|Argentina|Perú|Colombia
2|¿Cuál es el país más poblado de África?|Nigeria|Egipto|Etiopía|Sudáfrica
2|¿Cuál es el país más pequeño del mundo?|Vaticano|Mónaco|San Marino|Liechtenstein
2|¿Qué mar separa Europa de África?|Mediterráneo|Mar Negro|Mar Rojo|Mar Caspio
2|¿Qué estrecho separa España de Marruecos?|Gibraltar|Magallanes|Bósforo|Ormuz
2|¿Qué canal une el Atlántico y el Pacífico en Centroamérica?|Canal de Panamá|Canal de Suez|Canal de Kiel|Canal de la Mancha
2|¿Qué canal une el Mediterráneo con el mar Rojo?|Canal de Suez|Canal de Panamá|Canal de Corinto|Canal de Kiel
2|¿Qué lago es el más alto navegable del mundo?|Titicaca|Victoria|Baikal|Nahuel Huapi
2|¿Entre qué países está el lago Titicaca?|Perú y Bolivia|Chile y Bolivia|Perú y Ecuador|Argentina y Chile
2|¿En qué país está la isla de Bali?|Indonesia|Filipinas|Tailandia|Malasia
2|¿Qué país tiene más islas, con decenas de miles?|Suecia|Grecia|Japón|Filipinas
2|¿Qué desierto es el más árido del mundo, sin contar los polos?|Atacama|Sahara|Gobi|Kalahari
2|¿Cuál es el punto más bajo de la superficie terrestre en tierra firme?|Mar Muerto|Valle de la Muerte|Laguna del Carbón|Depresión de Qattara
2|¿Cuál es la isla más grande del mundo?|Groenlandia|Australia|Madagascar|Borneo
3|¿Qué cordillera separa Europa de Asia?|Los Urales|Los Alpes|Los Cárpatos|Los Pirineos
3|¿Qué cordillera separa España de Francia?|Los Pirineos|Los Alpes|Los Apeninos|Los Urales
3|¿Cuál es el río más largo de Europa?|Volga|Danubio|Rin|Dniéper
3|¿Por cuántos países pasa el Danubio, aproximadamente?|10|3|5|20
3|¿Cuál es el punto más bajo de Sudamérica?|Laguna del Carbón|Mar Muerto|Lago Titicaca|Valle de la Luna
3|¿En qué provincia argentina está la Laguna del Carbón?|Santa Cruz|Chubut|Neuquén|Mendoza
3|¿Qué país tiene la capital más alta del mundo (sede de gobierno)?|Bolivia|Ecuador|Perú|Nepal
3|¿Cuál es el río más largo de Asia?|Yangtsé|Ganges|Mekong|Éufrates
3|¿Qué volcán es el más alto del mundo?|Ojos del Salado|Kilimanjaro|Cotopaxi|Etna
3|¿Qué país tiene más volcanes activos?|Indonesia|Japón|Chile|Islandia
3|¿Qué línea imaginaria divide la Tierra en hemisferio norte y sur?|Ecuador|Trópico de Cáncer|Meridiano de Greenwich|Círculo polar
3|¿Qué línea marca la longitud 0?|Meridiano de Greenwich|Ecuador|Trópico de Capricornio|Línea internacional de cambio de fecha
3|¿Qué trópico pasa por el norte argentino?|Trópico de Capricornio|Trópico de Cáncer|Ecuador|Círculo polar antártico
3|¿Qué mar interior es el lago más grande del mundo por superficie?|Mar Caspio|Mar Muerto|Lago Superior|Lago Victoria
3|¿Cuál es la cascada más alta del mundo?|Salto Ángel|Cataratas del Iguazú|Niágara|Victoria
3|¿En qué país está el Salto Ángel?|Venezuela|Brasil|Colombia|Guyana
3|¿Qué estrecho separa Asia de América?|Estrecho de Bering|Estrecho de Magallanes|Estrecho de Gibraltar|Estrecho de Malaca
1|¿En qué continente está Brasil?|América|África|Europa|Asia
1|¿En qué continente está Japón?|Asia|Oceanía|Europa|América
1|¿En qué continente está Egipto?|África|Asia|Europa|Oceanía
1|¿Qué país está al norte de Estados Unidos?|Canadá|México|Groenlandia|Alaska
1|¿Qué país está al sur de Estados Unidos?|México|Cuba|Guatemala|Canadá
1|¿Cuántos continentes se suelen contar?|5 o 6, según el criterio|7 siempre|4|9
1|¿Qué es una isla?|Tierra rodeada de agua por todos lados|Tierra rodeada de agua por tres lados|Un brazo de mar que entra en la tierra|Un estrecho entre dos mares
1|¿Qué es una península?|Tierra rodeada de agua por todos lados menos uno|Tierra rodeada de agua por todos lados|Una entrada del mar en la costa|Una franja que une dos continentes
2|¿Qué país tiene más habitantes del mundo según la ONU desde 2023?|India|China|Estados Unidos|Indonesia
2|¿Qué océano está entre América y Europa?|Atlántico|Pacífico|Índico|Ártico
2|¿Qué océano baña la costa este de África y el sur de Asia?|Índico|Pacífico|Atlántico|Ártico
2|¿Qué cordillera tiene el monte Everest?|Himalaya|Andes|Alpes|Rocosas
2|¿Qué montaña es la más alta de África?|Kilimanjaro|Monte Kenia|Atlas|Ruwenzori
2|¿Qué montaña es la más alta de Europa occidental?|Mont Blanc|Matterhorn|Elbrus|Monte Rosa
2|¿Qué río atraviesa Brasil y es el más caudaloso?|Amazonas|Paraná|São Francisco|Orinoco
2|¿Qué río es el más largo de Estados Unidos sumando afluentes?|Misisipi-Misuri|Colorado|Hudson|Río Grande
2|¿Qué río forma la frontera entre México y Estados Unidos?|Río Bravo o Grande|Colorado|Misisipi|Usumacinta
2|¿Qué país de Sudamérica no tiene salida al mar, junto a Paraguay?|Bolivia|Ecuador|Uruguay|Perú
2|¿Qué país de Sudamérica tiene costas en dos océanos?|Colombia|Venezuela|Ecuador|Chile
2|¿Qué país está formado por miles de islas en el sudeste asiático, con capital en Manila?|Filipinas|Indonesia|Malasia|Japón
2|¿Qué país es una isla al sureste de África, famoso por los lémures?|Madagascar|Mauricio|Seychelles|Sri Lanka
2|¿Qué país europeo es famoso por sus fiordos?|Noruega|Grecia|Portugal|Hungría
2|¿Qué país europeo tiene la mayor parte bajo el nivel del mar con diques?|Países Bajos|Bélgica|Dinamarca|Polonia
2|¿Qué país es a la vez un continente?|Australia|Groenlandia|Brasil|India
2|¿En qué país está el monte Fuji?|Japón|China|Corea|Nepal
2|¿Qué selva es la más grande del mundo?|La Amazonia|El Congo|Borneo|La Yunga
2|¿Qué mar está entre Italia y los Balcanes?|Adriático|Egeo|Tirreno|Jónico
3|¿Qué mar está entre Grecia y Turquía?|Egeo|Adriático|Negro|Caspio
3|¿Qué estrecho une el mar Negro con el mar de Mármara?|El Bósforo|Los Dardanelos|Gibraltar|Ormuz
3|¿Qué estrecho es clave para el petróleo entre Irán y Omán?|Ormuz|Malaca|Bab el-Mandeb|Bósforo
3|¿Qué ciudad está en dos continentes?|Estambul|El Cairo|Moscú|Atenas
3|¿Qué país tiene la mayor costa marítima del mundo?|Canadá|Rusia|Australia|Indonesia
3|¿Cuál es el país más grande de África por superficie?|Argelia|Sudán|Congo|Libia
3|¿Qué río es el más largo de Sudamérica después del Amazonas?|Paraná|Orinoco|Magdalena|São Francisco
3|¿Qué desierto ocupa gran parte de Mongolia?|Gobi|Kalahari|Thar|Taklamakán
3|¿Qué desierto está en el sur de África?|Kalahari|Sahara|Gobi|Sonora
3|¿Qué cordillera atraviesa Marruecos?|El Atlas|Los Cárpatos|Los Urales|El Cáucaso
3|¿Qué lago africano es el más grande por superficie?|Victoria|Tanganica|Malawi|Chad
3|¿Qué río nace en el lago Victoria?|El Nilo Blanco|El Congo|El Níger|El Zambeze
3|¿Qué cataratas están en el río Zambeze?|Cataratas Victoria|Iguazú|Niágara|Ángel
3|¿Qué país tiene más fronteras terrestres con otros países?|China (y Rusia, ambos con 14)|Brasil|Alemania|India
3|¿Qué ciudad es la más austral del mundo con más de 50.000 habitantes?|Ushuaia|Punta Arenas|Río Gallegos|Invercargill
3|¿Qué monte de Turquía es tradicionalmente asociado al arca de Noé?|Ararat|Olimpo|Sinaí|Elbrus
3|¿Cuál es la montaña más alta de Oceanía, en Nueva Guinea?|Puncak Jaya|Kosciuszko|Aoraki|Mauna Kea
## argentina|Argentina|🇦🇷
1|¿Cuál es la flor nacional argentina?|El ceibo|La rosa|El jacarandá|La margarita
2|¿Cuál es el punto más alto de Argentina?|El Aconcagua|El Lanín|El Fitz Roy|El Tronador
2|¿Qué provincia es la más austral?|Tierra del Fuego|Santa Cruz|Chubut|Neuquén
2|¿En qué provincia están las Cataratas del Iguazú?|Misiones|Corrientes|Entre Ríos|Formosa
2|¿En qué provincia está el glaciar Perito Moreno?|Santa Cruz|Chubut|Tierra del Fuego|Río Negro
2|¿En qué provincia está Bariloche?|Río Negro|Neuquén|Chubut|Mendoza
2|¿Cuál es la provincia argentina más grande en superficie?|Buenos Aires|Santa Cruz|Chubut|Córdoba
2|¿En qué provincia está la Quebrada de Humahuaca?|Jujuy|Salta|Tucumán|Catamarca
2|¿Qué bebida es típica de compartir en Argentina?|Mate|Té|Café|Tereré
2|¿Qué baile es típico de Buenos Aires?|Tango|Cueca|Samba|Cumbia
3|¿Quién escribió "El gaucho Martín Fierro"?|José Hernández|Jorge Luis Borges|Domingo F. Sarmiento|Leopoldo Lugones
3|¿En qué provincia está Ischigualasto (Valle de la Luna)?|San Juan|La Rioja|Mendoza|Catamarca
2|¿Cuántas provincias tiene Argentina?|23|24|22|25
2|¿Qué océano baña las costas argentinas?|Atlántico|Pacífico|Índico|Ártico
3|¿Qué río forma con el Uruguay el Río de la Plata?|Paraná|Salado|Colorado|Negro
2|¿Qué día se celebra el Día de la Independencia argentina?|9 de julio|25 de mayo|20 de junio|12 de octubre
2|¿Qué día se conmemora a Belgrano (Día de la Bandera)?|20 de junio|9 de julio|17 de agosto|25 de mayo
1|¿Cuál es la capital de Argentina?|Buenos Aires|Córdoba|Rosario|Mendoza
1|¿Qué bebida caliente se toma con bombilla?|El mate|El té|El café|El cocido
1|¿Qué colores tiene la bandera argentina?|Celeste y blanco|Azul y rojo|Verde y blanco|Celeste y amarillo
1|¿Qué hay en el centro de la bandera argentina?|Un sol|Una estrella|Un escudo|Una luna
1|¿Qué se festeja el 9 de julio en Argentina?|El Día de la Independencia|La Revolución de Mayo|El Día de la Bandera|Navidad
1|¿Qué se conmemora el 20 de junio?|El Día de la Bandera|La Independencia|El Día del Trabajador|El Día del Maestro
1|¿Qué dulce argentino se unta en panqueques y alfajores?|Dulce de leche|Mermelada|Miel|Nutella
1|¿Qué cataratas argentinas están en Misiones?|Iguazú|Niágara|Victoria|Salto Grande
1|¿Qué glaciar famoso está en Santa Cruz?|Perito Moreno|Upsala|Viedma|Spegazzini
1|¿Cuál es el ave nacional?|El hornero|El cóndor|El ñandú|El colibrí
1|¿Cómo se llama el gaucho de un famoso poema de José Hernández?|Martín Fierro|Santos Vega|Don Segundo Sombra|Juan Moreira
1|¿Qué comida a las brasas es típica de Argentina?|El asado|La paella|El sushi|El curry
2|¿Qué ciudad es conocida como "la Docta"?|Córdoba|La Plata|Rosario|Tucumán
2|¿Qué ciudad es la cuna de la bandera?|Rosario|Buenos Aires|Tucumán|Paraná
2|¿En qué ciudad se declaró la independencia?|San Miguel de Tucumán|Buenos Aires|Córdoba|Salta
2|¿Qué es el Obelisco?|Un monumento de Buenos Aires|Un río|Un museo|Un estadio
2|¿Qué flor es la flor nacional argentina?|El ceibo|La rosa|El jacarandá|El girasol
2|¿Qué árbol es el árbol nacional?|El quebracho colorado|El ombú|El ceibo|El algarrobo
2|¿Cuál es la montaña más alta de Argentina?|Aconcagua|Ojos del Salado|Tupungato|Lanín
2|¿En qué provincia está el Aconcagua?|Mendoza|San Juan|Neuquén|Salta
2|¿Qué ciudad es la más austral del país?|Ushuaia|Río Gallegos|Río Grande|El Calafate
2|¿Qué himno escribió Vicente López y Planes?|El Himno Nacional Argentino|Aurora|Marcha de San Lorenzo|Saludo a la bandera
2|¿Quién compuso la música del Himno Nacional Argentino?|Blas Parera|Vicente López y Planes|Esteban Echeverría|Juan Pedro Esnaola
2|¿Qué región argentina es famosa por la vitivinicultura?|Cuyo|Patagonia|Litoral|Pampa
2|¿Qué uva es emblemática de los vinos argentinos?|Malbec|Merlot|Pinot Noir|Riesling
2|¿Qué parque nacional protege bosques de arrayanes en Neuquén?|Los Arrayanes|Los Glaciares|Iguazú|El Palmar
2|¿Qué cerro de Jujuy es famoso por tener siete colores?|Cerro de los Siete Colores|Cerro Catedral|Cerro Uritorco|Cerro Champaquí
2|¿Qué península chubutense es famosa por las ballenas?|Península Valdés|Península Mitre|Península Ushuaia|Punta Tombo
2|¿Qué colonia de pingüinos de Magallanes es de las más grandes de Sudamérica?|Punta Tombo|Puerto Madryn|Cabo Vírgenes|Bahía Blanca
2|¿Qué parque de San Juan tiene formaciones llamadas Valle de la Luna?|Ischigualasto|Talampaya|Lihué Calel|Sierra de las Quijadas
3|¿Qué presidente argentino recibió el Premio Nobel de la Paz en 1936?|Carlos Saavedra Lamas|Hipólito Yrigoyen|Marcelo T. de Alvear|Roberto Ortiz
3|¿Qué argentino recibió el Nobel de la Paz en 1980?|Adolfo Pérez Esquivel|Carlos Saavedra Lamas|Raúl Alfonsín|Jorge Bergoglio
3|¿En qué año asumió Raúl Alfonsín con el regreso de la democracia?|1983|1976|1989|1973
3|¿Qué ley de 1884 estableció la educación primaria gratuita, laica y obligatoria?|Ley 1420|Ley Sáenz Peña|Ley Avellaneda|Ley de Educación Federal
3|¿En qué año fue la guerra de Malvinas?|1982|1978|1986|1976
3|¿Qué gobernador fundó la ciudad de La Plata en 1882?|Dardo Rocha|Julio A. Roca|Sarmiento|Mitre
3|¿Quién diseñó la ciudad de La Plata?|Pedro Benoit|Dardo Rocha|Carlos Thays|Francesco Tamburini
3|¿Qué paisajista diseñó muchos parques de Buenos Aires como el Botánico?|Carlos Thays|Pedro Benoit|Le Corbusier|Prilidiano Pueyrredón
3|¿Qué es la Pampa húmeda?|Una llanura fértil del centro-este|Una selva del norte|Una meseta patagónica|Una cordillera
3|¿Cuál es la provincia más poblada?|Buenos Aires|Córdoba|Santa Fe|Mendoza
3|¿Cuál es la provincia menos poblada?|Tierra del Fuego|Santa Cruz|La Pampa|Catamarca
3|¿Cuál es la provincia más extensa?|Buenos Aires|Santa Cruz|Chubut|Río Negro
1|¿Cómo se llama la casa de gobierno argentina?|La Casa Rosada|El Palacio Blanco|El Cabildo|El Congreso
1|¿Qué plaza está frente a la Casa Rosada?|Plaza de Mayo|Plaza San Martín|Plaza del Congreso|Plaza Italia
1|¿Qué barrio porteño tiene el Caminito colorido?|La Boca|San Telmo|Palermo|Recoleta
1|¿Qué golosina argentina tiene dos galletas y relleno de dulce de leche?|El alfajor|El bombón|El turrón|La garrapiñada
1|¿Cuántas estrellas tiene la camiseta de la selección argentina después de 2022?|3|2|4|5
1|¿Qué se festeja el 25 de mayo?|La Revolución de Mayo|La Independencia|El Día de la Bandera|El Día del Trabajador
1|¿En qué hemisferio está Argentina?|Sur y oeste|Norte|Este|Norte y este
1|¿Qué idioma se habla en Argentina?|Español|Portugués|Italiano|Inglés
2|¿Cuál es la moneda de Argentina?|Peso|Austral|Real|Dólar
2|¿Qué ciudad es la capital de la provincia de Buenos Aires?|La Plata|Mar del Plata|Bahía Blanca|Buenos Aires
2|¿Qué río separa Argentina de Uruguay?|Río Uruguay|Río Paraná|Río Pilcomayo|Río Bermejo
2|¿Qué río marca el límite con Paraguay en Formosa?|Pilcomayo|Bermejo|Salado|Colorado
2|¿Qué estuario forman los ríos Paraná y Uruguay?|Río de la Plata|Delta del Tigre|Bahía Samborombón|Mar Chiquita
2|¿Qué laguna salada cordobesa es la más grande de Argentina?|Mar Chiquita|Laguna Brava|Laguna del Carbón|Laguna de Gómez
2|¿Qué país limita con Argentina al oeste?|Chile|Bolivia|Uruguay|Paraguay
2|¿Con cuántos países limita Argentina?|5|4|6|3
2|¿Qué presidente argentino fue electo tres veces?|Juan Domingo Perón|Hipólito Yrigoyen|Julio A. Roca|Carlos Menem
2|¿Qué presidente argentino creó el voto secreto con su ley?|Roque Sáenz Peña|Hipólito Yrigoyen|Julio A. Roca|Marcelo T. de Alvear
2|¿Qué presidente fue el primero electo con la ley Sáenz Peña?|Hipólito Yrigoyen|Roque Sáenz Peña|Marcelo T. de Alvear|Agustín P. Justo
2|¿Qué figura política argentina era llamada "la abanderada de los humildes"?|Eva Perón|Alicia Moreau de Justo|Isabel Perón|Cristina Kirchner
2|¿Qué fecha recuerda el Día Nacional de la Memoria por la Verdad y la Justicia?|24 de marzo|2 de abril|9 de julio|12 de octubre
2|¿Qué se conmemora el 2 de abril en Argentina?|Los veteranos y caídos en Malvinas|La Independencia|La Revolución de Mayo|El Día de la Tradición
2|¿Qué se celebra el 10 de noviembre, natalicio de José Hernández?|Día de la Tradición|Día del Maestro|Día de la Bandera|Día del Inmigrante
2|¿Qué se celebra el 11 de septiembre en Argentina?|Día del Maestro|Día del Estudiante|Día de la Tradición|Día de la Bandera
2|¿Qué se festeja el 21 de septiembre?|Día del Estudiante y la Primavera|Día del Maestro|Día de la Raza|Día del Niño
2|¿Qué prócer murió el 17 de agosto de 1850 en Francia?|José de San Martín|Manuel Belgrano|Bernardino Rivadavia|Juan Manuel de Rosas
2|¿Qué prócer murió el 20 de junio de 1820?|Manuel Belgrano|San Martín|Moreno|Güemes
2|¿Qué caudillo salteño defendió la frontera norte con sus gauchos?|Martín Miguel de Güemes|Juan Facundo Quiroga|Estanislao López|Francisco Ramírez
2|¿Qué cerro de Córdoba es famoso por supuestos avistajes de ovnis?|Uritorco|Champaquí|Pan de Azúcar|Aconcagua
2|¿Qué fiesta de Mendoza elige cada año una reina?|La Vendimia|La Fiesta del Sol|La Fiesta del Poncho|La Fiesta de la Nieve
3|¿Quién fue el primer presidente argentino con ese título?|Bernardino Rivadavia|Justo José de Urquiza|Bartolomé Mitre|Sarmiento
3|¿Qué caudillo riojano era llamado "el Tigre de los Llanos"?|Facundo Quiroga|Ángel Vicente Peñaloza|Felipe Varela|Juan Bautista Bustos
3|¿Qué caudillo riojano era apodado "el Chacho"?|Ángel Vicente Peñaloza|Facundo Quiroga|Felipe Varela|Juan Manuel de Rosas
3|¿Qué combate de 1845 enfrentó a Rosas con la flota anglo-francesa?|Vuelta de Obligado|Caseros|Pavón|Cepeda
3|¿Qué fecha recuerda la Vuelta de Obligado como Día de la Soberanía?|20 de noviembre|12 de octubre|2 de abril|17 de agosto
3|¿Qué pensador escribió las Bases que inspiraron la Constitución de 1853?|Juan Bautista Alberdi|Sarmiento|Echeverría|Mitre
3|¿Qué diario fundó Bartolomé Mitre en 1870?|La Nación|La Prensa|Clarín|La Razón
3|¿Qué edificio histórico porteño fue sede del gobierno colonial?|El Cabildo|La Casa Rosada|El Congreso|El Palacio San Martín
3|¿En qué año se inauguró el subte de Buenos Aires, el primero de Latinoamérica?|1913|1900|1930|1950
3|¿Qué línea fue la primera del subte porteño?|Línea A|Línea B|Línea C|Línea D
3|¿Qué expedición de 1879 avanzó sobre territorios indígenas de la Patagonia?|La Conquista del Desierto|La Campaña de los Andes|La Expedición Malaspina|La Vuelta de Obligado
3|¿Quién fue el primer argentino en llegar al Polo Sur por tierra, en 1965?|Jorge Leal|Hernán Pujato|Luis Piedrabuena|Perito Moreno
3|¿Qué explorador dio nombre al glaciar más famoso de Santa Cruz?|Francisco Pascasio Moreno|Luis Piedrabuena|Carlos Moyano|Ramón Lista
3|¿Qué base argentina en la Antártida tiene una escuela y familias?|Base Esperanza|Base Marambio|Base Orcadas|Base San Martín
3|¿Qué base antártica argentina es la más antigua en funcionamiento continuo, desde 1904?|Base Orcadas|Base Esperanza|Base Marambio|Base Belgrano II
1|¿Qué bebida se comparte en ronda pasando el mismo recipiente?|El mate|El tereré solamente|El café|El té
1|¿Cómo se llama la persona que ceba el mate en una ronda?|Cebador|Matero mayor|Bombillero|Pavero
1|¿Qué es el "Obelisco"?|Un monumento en la avenida 9 de Julio|Un museo|Un estadio|Un teatro
1|¿Qué avenida porteña se considera de las más anchas del mundo?|9 de Julio|Rivadavia|Corrientes|Santa Fe
1|¿Qué es el tereré?|Mate frío con hierbas o jugo|Un postre de maíz|Un baile|Un tipo de pan
2|¿Cuál es la avenida más larga de Buenos Aires?|Rivadavia|9 de Julio|Corrientes|General Paz
2|¿Qué barrio porteño es famoso por su feria de antigüedades de los domingos?|San Telmo|Palermo|Belgrano|Flores
2|¿Qué cementerio porteño es atracción turística y tiene la tumba de Evita?|La Recoleta|La Chacarita|Flores|Británico
2|¿En qué ciudad está el Puente de la Mujer?|Buenos Aires|Rosario|Córdoba|Mar del Plata
2|¿Qué ciudad se conoce como "la Feliz"?|Mar del Plata|Villa Gesell|Necochea|Pinamar
2|¿Qué ciudad se conoce como "la Perla del Atlántico"?|Mar del Plata|Puerto Madryn|Bahía Blanca|Necochea
2|¿Qué ciudad se conoce como "la ciudad de las diagonales"?|La Plata|Córdoba|Rosario|Mendoza
2|¿Qué ciudad se conoce como "la Docta"?|Córdoba|La Plata|Tucumán|Salta
2|¿Qué ciudad se conoce como la "Chicago argentina"?|Rosario|Avellaneda|La Plata|Córdoba
2|¿Qué ciudad se conoce como "el Jardín de la República"?|San Miguel de Tucumán|Mendoza|Posadas|Corrientes
2|¿Qué ciudad es conocida como "la tierra del sol y del buen vino"?|Mendoza|Neuquén|La Rioja|Cafayate
2|¿Qué ciudad se conoce como "el fin del mundo"?|Ushuaia|Río Gallegos|Río Grande|El Calafate
2|¿Qué ciudad se conoce como "la capital nacional del chocolate"?|San Carlos de Bariloche|El Bolsón|Villa La Angostura|Esquel
2|¿Qué ciudad es la "capital nacional del carnaval"?|Gualeguaychú|Corrientes|Humahuaca|Paraná
2|¿Qué localidad cordobesa organiza la Fiesta Nacional de la Cerveza?|Villa General Belgrano|Bariloche|El Bolsón|Mar del Plata
2|¿Qué es el "Paseo del Rosedal"?|Un jardín de rosas en los bosques de Palermo|Un shopping|Un barrio cerrado|Una calle peatonal
2|¿Qué es "La Trochita"?|Un tren a vapor patagónico|Un teatro|Un plato típico|Un baile
2|¿Qué deporte se juega con un "pato" y a caballo?|El pato|El polo|El horseball|La sortija
2|¿Qué es la sortija?|Un juego gaucho de enhebrar un anillo a caballo|Un anillo de bodas|Un baile|Una comida
2|¿Qué es la payada?|Un duelo de versos improvisados con guitarra|Un plato típico|Un juego de cartas|Un baile
2|¿Qué es el truco?|Un juego de cartas con mazo español|Un baile|Un tipo de mate|Una comida
2|¿Qué carta es la más alta del truco?|El ancho de espadas|El ancho de bastos|El siete de oros|El tres
2|¿Qué es el "envido" en el truco?|Un canto por los puntos de las cartas del mismo palo|Una mano perdida|Un comodín|Un empate
3|¿Quién diseñó el Palacio Barolo?|Mario Palanti|Francesco Tamburini|Alejandro Bustillo|Le Corbusier
3|¿Qué arquitecto italiano diseñó la Casa Rosada en su forma actual?|Francesco Tamburini|Mario Palanti|Víctor Meano|Juan Antonio Buschiazzo
3|¿En qué año se inauguró el Obelisco porteño?|1936|1910|1952|1880
3|¿Qué edificio porteño fue el más alto de Sudamérica cuando se terminó en 1936?|El Kavanagh|El Barolo|El Palacio Salvo|La torre Catalinas
3|¿En qué país está el Palacio Salvo, "hermano" del Barolo?|Uruguay|Chile|Paraguay|Brasil
3|¿Qué presidente argentino fue el primero en morir en ejercicio del cargo?|Manuel Quintana|Roque Sáenz Peña|Juan D. Perón|Roberto Ortiz
3|¿Cuántos años duró el mandato presidencial según la Constitución de 1853 original?|6 años|4 años|5 años|8 años
3|¿Desde la reforma de 1994, cuánto dura un mandato presidencial?|4 años|6 años|5 años|3 años
## arte|Arte|🎨
1|¿Quién pintó la Mona Lisa?|Leonardo da Vinci|Miguel Ángel|Rafael|Botticelli
2|¿Quién pintó "La noche estrellada"?|Vincent van Gogh|Claude Monet|Pablo Picasso|Salvador Dalí
2|¿Quién pintó el "Guernica"?|Pablo Picasso|Joan Miró|Salvador Dalí|Francisco de Goya
2|¿Quién pintó la Capilla Sixtina?|Miguel Ángel|Leonardo da Vinci|Rafael|Caravaggio
3|¿Quién pintó "Las meninas"?|Diego Velázquez|Francisco de Goya|El Greco|Murillo
2|¿Qué pintor es famoso por sus relojes derretidos?|Salvador Dalí|René Magritte|Pablo Picasso|Joan Miró
3|¿Quién pintó "El nacimiento de Venus"?|Sandro Botticelli|Tiziano|Rafael|Leonardo da Vinci
2|¿Qué pintora mexicana es famosa por sus autorretratos?|Frida Kahlo|Remedios Varo|Leonora Carrington|Tamara de Lempicka
3|¿Qué artista pintó "El grito"?|Edvard Munch|Gustav Klimt|Egon Schiele|Paul Gauguin
2|¿Cuáles son los colores primarios tradicionales en pintura?|Rojo, amarillo y azul|Verde, rojo y azul|Negro, blanco y gris|Naranja, violeta y verde
3|¿Qué pintor impresionista pintó una serie de nenúfares?|Claude Monet|Edgar Degas|Paul Cézanne|Camille Pissarro
3|¿En qué museo está la Mona Lisa?|El Louvre|El Prado|Los Uffizi|El MoMA
3|¿Quién pintó "La última cena"?|Leonardo da Vinci|Miguel Ángel|Rafael|Tintoretto
2|¿Quién esculpió el "David"?|Miguel Ángel|Donatello|Bernini|Rodin
3|¿Quién esculpió "El pensador"?|Auguste Rodin|Miguel Ángel|Bernini|Canova
3|¿Qué pintor argentino pintó escenas de La Boca?|Benito Quinquela Martín|Antonio Berni|Xul Solar|Emilio Pettoruti
1|¿Qué pintor se cortó parte de una oreja?|Vincent van Gogh|Picasso|Dalí|Monet
1|¿Qué colores primarios se usan en la pintura tradicional?|Rojo, amarillo y azul|Verde, violeta y naranja|Blanco y negro|Rosa, celeste y gris
1|¿Qué color se obtiene mezclando azul y amarillo?|Verde|Violeta|Naranja|Marrón
1|¿Qué color se obtiene mezclando rojo y amarillo?|Naranja|Verde|Violeta|Rosa
1|¿Qué color se obtiene mezclando rojo y azul?|Violeta|Verde|Naranja|Celeste
1|¿Qué herramienta usa un pintor para mezclar colores?|La paleta|El caballete|La espátula de escultor|El bastidor
1|¿Qué hace un escultor?|Esculturas|Grabados|Murales|Vitrales
1|¿En qué museo de París está la Mona Lisa?|El Louvre|El Prado|El Orsay|El Británico
2|¿Quién pintó La noche estrellada?|Van Gogh|Monet|Cézanne|Gauguin
2|¿Quién pintó el Guernica?|Pablo Picasso|Salvador Dalí|Joan Miró|Goya
2|¿Qué pintor es famoso por relojes derretidos?|Salvador Dalí|Picasso|Magritte|Miró
2|¿Qué pintor impresionista pintó nenúfares?|Claude Monet|Renoir|Degas|Manet
2|¿Qué pintor holandés pintó La joven de la perla?|Johannes Vermeer|Rembrandt|Van Gogh|Rubens
2|¿Quién pintó El grito?|Edvard Munch|Gustav Klimt|Van Gogh|Egon Schiele
2|¿Quién pintó El beso con mucho dorado?|Gustav Klimt|Munch|Rodin|Matisse
2|¿Quién esculpió El pensador?|Auguste Rodin|Miguel Ángel|Bernini|Donatello
2|¿Qué artista pintó latas de sopa en el arte pop?|Andy Warhol|Roy Lichtenstein|Keith Haring|Jackson Pollock
2|¿Qué muralista mexicano estuvo casado con Frida Kahlo?|Diego Rivera|Orozco|Siqueiros|Tamayo
2|¿En qué ciudad está el Museo del Prado?|Madrid|Barcelona|Sevilla|Lisboa
2|¿Qué pintor argentino retrató La Boca y su puerto?|Benito Quinquela Martín|Antonio Berni|Xul Solar|Fernando Botero
2|¿Qué artista argentino creó a Juanito Laguna y Ramona Montiel?|Antonio Berni|Quinquela Martín|Xul Solar|Pettoruti
2|¿Qué pintor colombiano es famoso por sus figuras voluminosas?|Fernando Botero|Oswaldo Guayasamín|Wifredo Lam|Roberto Matta
2|¿Qué movimiento artístico creó Picasso junto a Braque?|Cubismo|Surrealismo|Impresionismo|Barroco
2|¿A qué movimiento pertenecía Salvador Dalí?|Surrealismo|Cubismo|Impresionismo|Expresionismo
2|¿Qué técnica pinta sobre yeso húmedo en paredes?|Fresco|Óleo|Acuarela|Témpera
2|¿Qué maravilla de la India fue construida como mausoleo?|Taj Mahal|Angkor Wat|Petra|Chichén Itzá
3|¿Quién pintó Las meninas?|Diego Velázquez|Goya|El Greco|Murillo
3|¿Quién pintó El nacimiento de Venus?|Sandro Botticelli|Rafael|Tiziano|Leonardo
3|¿Quién pintó La última cena en Milán?|Leonardo da Vinci|Miguel Ángel|Caravaggio|Giotto
3|¿Qué pintor español pintó Los fusilamientos del 3 de mayo?|Francisco de Goya|Velázquez|Sorolla|Murillo
3|¿Qué pintor barroco es famoso por el claroscuro dramático en Italia?|Caravaggio|Rubens|Rembrandt|Tiepolo
3|¿Qué pintor holandés pintó La ronda de noche?|Rembrandt|Vermeer|Frans Hals|Van Eyck
3|¿Qué artista argentino pintó paisajes imaginarios y creó el neocriollo?|Xul Solar|Berni|Pettoruti|Spilimbergo
3|¿Qué pintor argentino fue pionero del cubismo en el país?|Emilio Pettoruti|Quinquela Martín|Prilidiano Pueyrredón|Cándido López
3|¿Qué pintor argentino retrató la guerra del Paraguay y perdió su brazo derecho?|Cándido López|Prilidiano Pueyrredón|Eduardo Sívori|Ernesto de la Cárcova
3|¿Quién pintó Sin pan y sin trabajo?|Ernesto de la Cárcova|Antonio Berni|Eduardo Sívori|Quinquela Martín
3|¿Qué arquitecto diseñó la Sagrada Familia de Barcelona?|Antoni Gaudí|Le Corbusier|Frank Gehry|Santiago Calatrava
3|¿Qué arquitecto diseñó el Museo Guggenheim de Bilbao?|Frank Gehry|Gaudí|Zaha Hadid|César Pelli
3|¿Qué arquitecto argentino diseñó las Torres Petronas?|César Pelli|Clorindo Testa|Mario Roberto Álvarez|Rafael Viñoly
3|¿Qué arquitecto diseñó la Biblioteca Nacional argentina con estilo brutalista?|Clorindo Testa|César Pelli|Alejandro Bustillo|Francisco Salamone
3|¿Qué escultor italiano esculpió el David en Florencia?|Miguel Ángel|Donatello|Bernini|Canova
3|¿Qué pintor pintó La persistencia de la memoria?|Salvador Dalí|René Magritte|Max Ernst|Joan Miró
3|¿En qué ciudad está la Galería Uffizi?|Florencia|Roma|Venecia|Milán
1|¿Qué se usa para pintar con agua y colores transparentes?|Acuarela|Óleo|Carbonilla|Arcilla
1|¿Con qué material se suele modelar una escultura blanda?|Arcilla|Vidrio|Acero|Papel de diario
1|¿Qué es un autorretrato?|Un retrato que el artista hace de sí mismo|Un retrato de un familiar del artista|Un retrato encargado por un rey|Un retrato de perfil
1|¿Qué es un paisaje en pintura?|Una obra que muestra la naturaleza o un lugar|Una obra con objetos sobre una mesa|Una obra que retrata a una persona|Una obra sin figuras reconocibles
1|¿Qué es una naturaleza muerta?|Una pintura de objetos inanimados como frutas o jarrones|Un paisaje de invierno|Una escena de batalla|Un retrato póstumo
1|¿Qué se usa para dibujar sombras con un tono negro intenso?|Carbonilla|Acuarela|Témpera blanca|Plastilina
1|¿Qué color se obtiene al mezclar blanco y negro?|Gris|Marrón|Beige|Azul
1|¿Qué color se obtiene al mezclar rojo y blanco?|Rosa|Naranja|Violeta|Bordó
2|¿Qué técnica arma imágenes con pedacitos de piedra o vidrio?|Mosaico|Fresco|Grabado|Collage
2|¿Qué técnica pega recortes de papel y otros materiales?|Collage|Mosaico|Óleo|Acuarela
2|¿Qué movimiento pintaba la luz y el aire libre con pinceladas sueltas en Francia?|Impresionismo|Cubismo|Barroco|Gótico
2|¿Qué pintor impresionista es famoso por sus bailarinas?|Edgar Degas|Monet|Renoir|Pissarro
2|¿Qué pintor pintó Los girasoles?|Van Gogh|Gauguin|Cézanne|Monet
2|¿Qué pintor posimpresionista pintó en Tahití?|Paul Gauguin|Van Gogh|Cézanne|Seurat
2|¿Qué pintor creó el puntillismo con miles de puntitos?|Georges Seurat|Van Gogh|Monet|Matisse
2|¿Qué pintor francés es famoso por recortes de colores y el fauvismo?|Henri Matisse|Degas|Manet|Courbet
2|¿Qué pintor ruso es considerado pionero del arte abstracto?|Vasili Kandinski|Marc Chagall|Malévich|Rothko
2|¿Qué pintor pintó Cuadrado negro, símbolo del suprematismo?|Kazimir Malévich|Kandinski|Mondrian|Klee
2|¿Qué pintor holandés pintó cuadros de líneas negras y colores primarios?|Piet Mondrian|Van Gogh|Rembrandt|Escher
2|¿Qué artista holandés dibujaba escaleras imposibles?|M. C. Escher|Mondrian|Vermeer|Bosch
2|¿Qué pintor estadounidense salpicaba pintura sobre el lienzo en el piso?|Jackson Pollock|Andy Warhol|Mark Rothko|Edward Hopper
2|¿Qué pintor belga pintó una pipa con la frase "Esto no es una pipa"?|René Magritte|Dalí|Miró|Ensor
2|¿Qué pintor español es famoso por formas simples y colores vivos con estrellas y lunas?|Joan Miró|Dalí|Picasso|Goya
2|¿Qué pintor de Ecuador pintó rostros de dolor andinos?|Oswaldo Guayasamín|Botero|Tamayo|Siqueiros
2|¿Qué artista chileno fue figura del surrealismo?|Roberto Matta|Guayasamín|Botero|Rivera
2|¿Qué museo de Nueva York se conoce como MoMA?|Museo de Arte Moderno|Museo Metropolitano|Museo Guggenheim|Museo de Historia Natural
2|¿Qué museo porteño tiene la colección de arte latinoamericano MALBA?|Museo de Arte Latinoamericano de Buenos Aires|Museo de Bellas Artes|Museo Sívori|Museo Evita
2|¿Qué museo nacional argentino está en avenida del Libertador, Recoleta?|Museo Nacional de Bellas Artes|MALBA|Museo Histórico Nacional|Museo de La Plata
2|¿En qué ciudad está el Museo del Hermitage?|San Petersburgo|Moscú|Viena|Berlín
3|¿Quién pintó El jardín de las delicias?|El Bosco|Brueghel|Durero|Van Eyck
3|¿Quién pintó El matrimonio Arnolfini?|Jan van Eyck|El Bosco|Memling|Durero
3|¿Qué pintor alemán es famoso por su autorretrato y grabados como Melancolía I?|Alberto Durero|Holbein|Cranach|Grünewald
3|¿Quién pintó La escuela de Atenas en el Vaticano?|Rafael|Miguel Ángel|Leonardo|Tiziano
3|¿Quién pintó El entierro del conde de Orgaz?|El Greco|Velázquez|Zurbarán|Ribera
3|¿Qué escultor barroco hizo el Éxtasis de santa Teresa?|Gian Lorenzo Bernini|Miguel Ángel|Canova|Donatello
3|¿Qué pintor inglés pintaba tormentas y luz sobre el mar en el romanticismo?|William Turner|John Constable|Gainsborough|Hogarth
3|¿Qué pintor romántico alemán pintó El caminante sobre el mar de nubes?|Caspar David Friedrich|Durero|Klimt|Schiele
3|¿Qué pintor francés pintó La libertad guiando al pueblo?|Eugène Delacroix|Jacques-Louis David|Géricault|Ingres
3|¿Qué pintor francés pintó La balsa de la Medusa?|Théodore Géricault|Delacroix|David|Courbet
3|¿Qué pintor estadounidense pintó Nighthawks, una cafetería de noche?|Edward Hopper|Norman Rockwell|Pollock|Warhol
3|¿Qué artista británica hizo una cama deshecha como obra de arte?|Tracey Emin|Damien Hirst|Bridget Riley|Barbara Hepworth
3|¿Qué artista argentina creó la Torre de Babel de libros en 2011?|Marta Minujín|Liliana Porter|Lucio Fontana|Nicola Costantino
3|¿Qué artista argentino hizo cortes en lienzos con el espacialismo?|Lucio Fontana|Berni|Xul Solar|Kosice
3|¿Qué artista argentino es pionero del arte cinético y de la "ciudad hidroespacial"?|Gyula Kosice|Julio Le Parc|Rogelio Polesello|León Ferrari
3|¿Qué artista argentino del arte óptico y cinético vive en Francia y trabaja con luz?|Julio Le Parc|Lucio Fontana|Marta Minujín|Luis Felipe Noé
3|¿Qué artista argentino hizo La civilización occidental y cristiana, un Cristo sobre un avión?|León Ferrari|Antonio Berni|Rogelio Polesello|Jorge de la Vega
3|¿Qué pintor argentino del siglo XIX retrató a Manuelita Rosas?|Prilidiano Pueyrredón|Cándido López|Eduardo Sívori|Benito Quinquela Martín
3|¿Qué edificio porteño diseñado por Mario Palanti se inspira en La divina comedia?|Palacio Barolo|Palacio de Aguas Corrientes|Edificio Kavanagh|Palacio Paz
3|¿Qué rascacielos porteño de 1936 fue el más alto de Sudamérica en hormigón?|Edificio Kavanagh|Palacio Barolo|Torre Catalinas|Edificio Comega
## literatura|Literatura|📚
1|¿Quién escribió "Don Quijote de la Mancha"?|Miguel de Cervantes|Lope de Vega|Federico García Lorca|Francisco de Quevedo
2|¿Quién escribió "Cien años de soledad"?|Gabriel García Márquez|Mario Vargas Llosa|Julio Cortázar|Isabel Allende
2|¿Quién escribió "Romeo y Julieta"?|William Shakespeare|Charles Dickens|Oscar Wilde|Jane Austen
2|¿Quién escribió "Rayuela"?|Julio Cortázar|Jorge Luis Borges|Ernesto Sabato|Adolfo Bioy Casares
2|¿Quién escribió "El Aleph"?|Jorge Luis Borges|Julio Cortázar|Roberto Arlt|Leopoldo Marechal
3|¿Quién escribió "El túnel"?|Ernesto Sabato|Julio Cortázar|Manuel Puig|Ricardo Piglia
2|¿Quién escribió "El principito"?|Antoine de Saint-Exupéry|Julio Verne|Víctor Hugo|Alejandro Dumas
2|¿Quién escribió "Veinte mil leguas de viaje submarino"?|Julio Verne|H. G. Wells|Robert L. Stevenson|Arthur Conan Doyle
2|¿Qué detective creó Arthur Conan Doyle?|Sherlock Holmes|Hércules Poirot|Auguste Dupin|Philip Marlowe
3|¿Quién escribió "La Odisea"?|Homero|Virgilio|Sófocles|Platón
3|¿Quién escribió "Cumbres borrascosas"?|Emily Brontë|Jane Austen|Charlotte Brontë|Mary Shelley
3|¿Quién escribió "Frankenstein"?|Mary Shelley|Bram Stoker|Edgar Allan Poe|H. P. Lovecraft
2|¿Quién escribió "Drácula"?|Bram Stoker|Mary Shelley|Oscar Wilde|Stephen King
3|¿Qué poeta chilena ganó el Premio Nobel en 1945?|Gabriela Mistral|Alfonsina Storni|Juana de Ibarbourou|Delmira Agustini
2|¿Quién escribió "Veinte poemas de amor y una canción desesperada"?|Pablo Neruda|Gabriela Mistral|Mario Benedetti|Octavio Paz
3|¿Quién escribió "La metamorfosis"?|Franz Kafka|Thomas Mann|Hermann Hesse|Albert Camus
2|¿Quién escribió "Platero y yo"?|Juan Ramón Jiménez|Antonio Machado|Federico García Lorca|Miguel Hernández
3|¿Quién escribió "Facundo"?|Domingo F. Sarmiento|Esteban Echeverría|José Mármol|Juan B. Alberdi
2|¿Quién creó a Mafalda?|Quino|Fontanarrosa|Caloi|Liniers
3|¿Quién escribió "Ficciones"?|Jorge Luis Borges|Adolfo Bioy Casares|Silvina Ocampo|Julio Cortázar
1|¿Quién escribió Don Quijote de la Mancha?|Miguel de Cervantes|Lope de Vega|Quevedo|Góngora
1|¿Cómo se llama el escudero de Don Quijote?|Sancho Panza|Rocinante|Dulcinea|Sansón Carrasco
1|¿Cómo se llama el caballo de Don Quijote?|Rocinante|Babieca|Bucéfalo|Clavileño
1|¿Qué personaje de cuento tiene una nariz que crece al mentir?|Pinocho|Peter Pan|Aladino|Hansel
1|¿Qué niña cae por la madriguera de un conejo blanco?|Alicia|Dorothy|Wendy|Heidi
1|¿Qué niño no quería crecer y vivía en el País de Nunca Jamás?|Peter Pan|Pinocho|Tom Sawyer|Oliver Twist
1|¿Qué cuento tiene un lobo que engaña a una niña de capa roja?|Caperucita Roja|Los tres chanchitos|Blancanieves|Pulgarcito
1|¿Qué escritora argentina creó Manuelita la tortuga?|María Elena Walsh|Elsa Bornemann|Gloria Fuertes|Laura Devetach
1|¿Quién escribió El principito?|Antoine de Saint-Exupéry|Julio Verne|Victor Hugo|Albert Camus
1|¿Qué animal pide al principito que lo domestique?|El zorro|La serpiente|El cordero|La rosa
2|¿Quién escribió Cien años de soledad?|Gabriel García Márquez|Mario Vargas Llosa|Julio Cortázar|Isabel Allende
2|¿Cómo se llama el pueblo de Cien años de soledad?|Macondo|Comala|Santa María|Yoknapatawpha
2|¿Quién escribió Rayuela?|Julio Cortázar|Jorge Luis Borges|Ernesto Sabato|Adolfo Bioy Casares
2|¿Quién escribió El Aleph y Ficciones?|Jorge Luis Borges|Cortázar|Sabato|Arlt
2|¿Quién escribió El túnel?|Ernesto Sabato|Borges|Cortázar|Manuel Puig
2|¿Quién escribió La invención de Morel?|Adolfo Bioy Casares|Borges|Cortázar|Silvina Ocampo
2|¿Quién escribió Cuentos de la selva?|Horacio Quiroga|Roberto Arlt|Leopoldo Lugones|Benito Lynch
2|¿Quién escribió Facundo?|Domingo F. Sarmiento|Esteban Echeverría|Bartolomé Mitre|Juan B. Alberdi
2|¿Quién escribió El matadero?|Esteban Echeverría|Sarmiento|Hernández|Mármol
2|¿Quién escribió Don Segundo Sombra?|Ricardo Güiraldes|José Hernández|Benito Lynch|Roberto Payró
2|¿Quién escribió Romeo y Julieta?|William Shakespeare|Christopher Marlowe|Molière|Cervantes
2|¿Quién escribió La Odisea?|Homero|Virgilio|Sófocles|Platón
2|¿Quién escribió La divina comedia?|Dante Alighieri|Petrarca|Boccaccio|Maquiavelo
2|¿Quién escribió Veinte mil leguas de viaje submarino?|Julio Verne|H. G. Wells|Emilio Salgari|Alejandro Dumas
2|¿Quién escribió Los tres mosqueteros?|Alejandro Dumas|Victor Hugo|Julio Verne|Balzac
2|¿Quién escribió Los miserables?|Victor Hugo|Alejandro Dumas|Émile Zola|Flaubert
2|¿Quién escribió Orgullo y prejuicio?|Jane Austen|Charlotte Brontë|Mary Shelley|Virginia Woolf
2|¿Quién escribió Frankenstein?|Mary Shelley|Bram Stoker|Edgar Allan Poe|Jane Austen
2|¿Quién escribió Drácula?|Bram Stoker|Mary Shelley|Edgar Allan Poe|Oscar Wilde
2|¿Qué escritor estadounidense escribió El cuervo?|Edgar Allan Poe|Mark Twain|Hemingway|Walt Whitman
2|¿Quién escribió Las aventuras de Tom Sawyer?|Mark Twain|Charles Dickens|Jack London|Herman Melville
2|¿Quién escribió Moby Dick?|Herman Melville|Mark Twain|Jack London|Hemingway
2|¿Quién escribió 1984?|George Orwell|Aldous Huxley|Ray Bradbury|H. G. Wells
2|¿Quién escribió Rebelión en la granja?|George Orwell|Huxley|Kafka|Golding
2|¿Quién escribió La metamorfosis, donde un hombre amanece convertido en insecto?|Franz Kafka|Albert Camus|Thomas Mann|Hermann Hesse
3|¿Qué poeta chilena ganó el primer Nobel de Literatura de Latinoamérica?|Gabriela Mistral|Pablo Neruda|Alfonsina Storni|Juana de Ibarbourou
3|¿Qué poeta chileno escribió Veinte poemas de amor y una canción desesperada?|Pablo Neruda|Vicente Huidobro|Nicanor Parra|Gabriela Mistral
3|¿Qué escritor mexicano escribió Pedro Páramo?|Juan Rulfo|Carlos Fuentes|Octavio Paz|Juan José Arreola
3|¿Qué escritor peruano ganó el Nobel en 2010?|Mario Vargas Llosa|César Vallejo|Ciro Alegría|José María Arguedas
3|¿Qué poeta argentina escribió "Tú me quieres blanca"?|Alfonsina Storni|Alejandra Pizarnik|Olga Orozco|Silvina Ocampo
3|¿Qué revista literaria fundó Victoria Ocampo?|Sur|Martín Fierro|Proa|Caras y Caretas
3|¿Quién escribió Los siete locos?|Roberto Arlt|Leopoldo Marechal|Manuel Puig|Ricardo Piglia
3|¿Quién escribió Adán Buenosayres?|Leopoldo Marechal|Roberto Arlt|Borges|Macedonio Fernández
3|¿Quién escribió El beso de la mujer araña?|Manuel Puig|Osvaldo Soriano|Ricardo Piglia|Juan José Saer
3|¿Quién escribió El Eternauta junto al dibujante Solano López?|Héctor Germán Oesterheld|Quino|Fontanarrosa|Alberto Breccia
3|¿Qué humorista gráfico argentino creó a Mafalda?|Quino|Fontanarrosa|Caloi|Landrú
3|¿Qué escritor rosarino creó a Boogie el aceitoso e Inodoro Pereyra?|Roberto Fontanarrosa|Quino|Caloi|Nik
3|¿Quién escribió Crimen y castigo?|Fiódor Dostoievski|León Tolstói|Antón Chéjov|Nikolái Gógol
3|¿Quién escribió Guerra y paz?|León Tolstói|Dostoievski|Pushkin|Turguénev
3|¿Quién escribió En busca del tiempo perdido?|Marcel Proust|Gustave Flaubert|Stendhal|André Gide
1|¿Quién escribe un libro?|El autor|El editor|El ilustrador|El traductor
1|¿Qué cuento tiene tres cerditos y un lobo que sopla?|Los tres chanchitos|Caperucita Roja|Hansel y Gretel|Pinocho
1|¿Qué cuento tiene dos hermanos y una casa de golosinas?|Hansel y Gretel|Blancanieves|La Cenicienta|Pulgarcito
1|¿Qué princesa durmió cien años hasta un beso?|La Bella Durmiente|Blancanieves|Cenicienta|Rapunzel
1|¿Qué personaje tiene un pelo larguísimo en una torre?|Rapunzel|Cenicienta|Bella|Ariel
1|¿Qué patito era distinto y se convirtió en cisne?|El patito feo|El patito Pekín|El pato silvestre|El ganso de oro
2|¿Quién escribió El patito feo y La sirenita?|Hans Christian Andersen|Hermanos Grimm|Charles Perrault|Esopo
2|¿Qué hermanos alemanes recopilaron cuentos como Hansel y Gretel?|Los hermanos Grimm|Los hermanos Lumière|Los hermanos Marx|Los hermanos Wright
2|¿Qué autor griego escribió fábulas como La liebre y la tortuga?|Esopo|Homero|Sófocles|Platón
2|¿Quién escribió Alicia en el país de las maravillas?|Lewis Carroll|J. M. Barrie|Roald Dahl|C. S. Lewis
2|¿Quién escribió Charlie y la fábrica de chocolate?|Roald Dahl|Lewis Carroll|J. K. Rowling|Michael Ende
2|¿Quién escribió La historia interminable?|Michael Ende|Roald Dahl|Cornelia Funke|Tolkien
2|¿Quién escribió El Hobbit?|J. R. R. Tolkien|C. S. Lewis|George R. R. Martin|Terry Pratchett
2|¿Quién escribió Las crónicas de Narnia?|C. S. Lewis|Tolkien|Philip Pullman|Lewis Carroll
2|¿Quién escribió La isla del tesoro?|Robert Louis Stevenson|Daniel Defoe|Jonathan Swift|Julio Verne
2|¿Quién escribió Robinson Crusoe?|Daniel Defoe|Stevenson|Swift|Melville
2|¿Quién escribió Los viajes de Gulliver?|Jonathan Swift|Daniel Defoe|Lewis Carroll|Mark Twain
2|¿Quién escribió Oliver Twist?|Charles Dickens|Mark Twain|Victor Hugo|Thomas Hardy
2|¿Qué escritora creó al detective Hércules Poirot?|Agatha Christie|Dorothy Sayers|P. D. James|Patricia Highsmith
2|¿Quién escribió La vuelta al mundo en ochenta días?|Julio Verne|H. G. Wells|Alejandro Dumas|Emilio Salgari
2|¿Quién escribió Sandokán?|Emilio Salgari|Julio Verne|Jack London|Karl May
2|¿Quién escribió Colmillo blanco?|Jack London|Mark Twain|Rudyard Kipling|James Fenimore Cooper
2|¿Quién escribió El libro de la selva?|Rudyard Kipling|Jack London|Kenneth Grahame|Horacio Quiroga
2|¿Qué escritora argentina escribió Dailan Kifki y Tutú Marambá?|María Elena Walsh|Elsa Bornemann|Graciela Montes|Ema Wolf
2|¿Qué escritora argentina escribió Socorro (doce cuentos para morirse de miedo)?|Elsa Bornemann|María Elena Walsh|Liliana Bodoc|Silvia Schujer
3|¿Qué escritora argentina escribió la saga de Los días del venado?|Liliana Bodoc|Elsa Bornemann|Graciela Montes|Ana María Shua
3|¿Qué escritor argentino escribió Los pichiciegos sobre Malvinas?|Rodolfo Fogwill|Osvaldo Soriano|Ricardo Piglia|Juan José Saer
3|¿Qué escritor argentino escribió No habrá más penas ni olvido?|Osvaldo Soriano|Rodolfo Walsh|Manuel Puig|Ricardo Piglia
3|¿Qué periodista y escritor argentino escribió Operación masacre?|Rodolfo Walsh|Osvaldo Soriano|Tomás Eloy Martínez|Haroldo Conti
3|¿Qué escritor argentino escribió Santa Evita?|Tomás Eloy Martínez|Rodolfo Walsh|Ricardo Piglia|Andrés Rivera
3|¿Qué escritora argentina escribió Nuestra parte de noche, de terror?|Mariana Enriquez|Samanta Schweblin|Claudia Piñeiro|Pola Oloixarac
3|¿Qué escritor argentino ganó el Premio Cervantes en 1979 junto a Gerardo Diego?|Jorge Luis Borges|Ernesto Sabato|Adolfo Bioy Casares|Juan Gelman
3|¿Qué poeta argentino ganó el Premio Cervantes en 2007?|Juan Gelman|Borges|Sabato|Bioy Casares
3|¿Qué poeta argentina escribió Árbol de Diana?|Alejandra Pizarnik|Alfonsina Storni|Olga Orozco|María Elena Walsh
3|¿Qué escritor nicaragüense inició el modernismo con Azul...?|Rubén Darío|José Martí|Amado Nervo|Leopoldo Lugones
3|¿Qué escritor cubano escribió Versos sencillos?|José Martí|Rubén Darío|Nicolás Guillén|Alejo Carpentier
3|¿Qué escritor estadounidense escribió El viejo y el mar?|Ernest Hemingway|John Steinbeck|William Faulkner|F. Scott Fitzgerald
3|¿Quién escribió El gran Gatsby?|F. Scott Fitzgerald|Hemingway|Steinbeck|Faulkner
3|¿Quién escribió Las uvas de la ira?|John Steinbeck|Hemingway|Faulkner|Truman Capote
3|¿Quién escribió Matar a un ruiseñor?|Harper Lee|Truman Capote|Toni Morrison|Sylvia Plath
## musica|Música|🎵
1|¿Cuántas cuerdas tiene una guitarra clásica?|6|4|5|8
2|¿Qué instrumento es típico del tango?|Bandoneón|Arpa|Charango|Gaita
2|¿Cuántas notas musicales tiene la escala básica (do, re, mi...)?|7|5|8|12
2|¿Qué compositor quedó sordo y siguió componiendo?|Ludwig van Beethoven|Wolfgang A. Mozart|Johann S. Bach|Frédéric Chopin
2|¿De qué país era Mozart?|Austria|Alemania|Italia|Francia
3|¿Quién compuso "Las cuatro estaciones"?|Antonio Vivaldi|Johann S. Bach|Georg F. Händel|Joseph Haydn
2|¿Qué instrumento tiene 88 teclas?|El piano|El órgano|El acordeón|El xilófono
2|¿Qué instrumento de viento se asocia con el jazz?|Saxofón|Bandoneón|Arpa|Violín
3|¿Qué ritmo folclórico argentino se baila con pañuelo?|Zamba|Tango|Cuarteto|Malambo
2|¿Cuántas cuerdas tiene un violín?|4|5|6|3
3|¿Qué instrumento andino es una pequeña guitarra?|Charango|Quena|Bombo|Zampoña
3|¿Qué instrumento andino es una flauta de cañas en hilera?|Zampoña|Charango|Quena|Erke
2|¿Cómo se llama un grupo de cuatro músicos?|Cuarteto|Trío|Quinteto|Dúo
2|¿Qué compositor argentino revolucionó el tango con el "nuevo tango"?|Astor Piazzolla|Carlos Gardel|Aníbal Troilo|Osvaldo Pugliese
2|¿Quién es conocido como "el Zorzal criollo"?|Carlos Gardel|Julio Sosa|Roberto Goyeneche|Hugo del Carril
1|¿Cuántas notas musicales básicas hay en la escala?|7|5|8|12
1|¿Qué instrumento tiene teclas blancas y negras?|Piano|Guitarra|Violín|Flauta
1|¿Qué instrumento tiene seis cuerdas habitualmente?|Guitarra|Violín|Arpa|Piano
1|¿Qué instrumento se toca con un arco?|Violín|Guitarra|Trompeta|Bombo
1|¿Qué instrumento andino tiene una caja hecha tradicionalmente con caparazón de quirquincho?|Charango|Quena|Sikus|Bombo legüero
1|¿Qué instrumento de viento andino es una flauta de caña?|Quena|Charango|Bandoneón|Ukelele
1|¿Cuál es la nota que sigue a do en la escala?|Re|Mi|Fa|Si
1|¿Qué grupo de Liverpool cantó Yesterday?|The Beatles|The Rolling Stones|Queen|The Who
2|¿Quién es conocido como el Rey del Rock?|Elvis Presley|Chuck Berry|Little Richard|Johnny Cash
2|¿Quién es conocido como el Rey del Pop?|Michael Jackson|Prince|Elton John|Madonna
2|¿Qué banda británica cantó Bohemian Rhapsody?|Queen|The Beatles|Pink Floyd|Led Zeppelin
2|¿Quién era el cantante de Queen?|Freddie Mercury|Mick Jagger|Bono|Robert Plant
2|¿Qué cantante argentino fue la voz de Soda Stereo?|Gustavo Cerati|Charly García|Fito Páez|Andrés Calamaro
2|¿Qué músico argentino formó Sui Generis y Serú Girán?|Charly García|Luis Alberto Spinetta|León Gieco|Fito Páez
2|¿Qué músico argentino cantó Sólo le pido a Dios?|León Gieco|Mercedes Sosa|Charly García|Víctor Heredia
2|¿Qué cantante tucumana era conocida como "La Negra"?|Mercedes Sosa|Soledad Pastorutti|Teresa Parodi|Liliana Herrero
2|¿Qué cantante de tango es conocido como "El Zorzal criollo"?|Carlos Gardel|Julio Sosa|Roberto Goyeneche|Edmundo Rivero
2|¿Qué compositor revolucionó el tango con Adiós Nonino?|Astor Piazzolla|Aníbal Troilo|Osvaldo Pugliese|Horacio Salgán
2|¿Qué compositor alemán quedó sordo y compuso la Novena Sinfonía?|Beethoven|Mozart|Bach|Brahms
2|¿Qué compositor austríaco fue niño prodigio y compuso La flauta mágica?|Mozart|Haydn|Schubert|Beethoven
2|¿Qué compositor italiano compuso Las cuatro estaciones?|Antonio Vivaldi|Verdi|Rossini|Paganini
2|¿Qué ritmo folclórico se baila con pañuelo?|La zamba|El tango|El rock|La cumbia
2|¿Cuántas líneas tiene un pentagrama?|5|4|6|7
2|¿Qué clave se usa en el pentagrama para notas agudas?|Clave de sol|Clave de fa|Clave de do|Clave de re
2|¿Qué banda argentina tuvo a Indio Solari como cantante?|Patricio Rey y sus Redonditos de Ricota|Los Fabulosos Cadillacs|Sumo|Divididos
2|¿Qué banda de Ricardo Mollo y Diego Arnedo nació tras Sumo?|Divididos|Los Piojos|La Renga|Las Pelotas
2|¿Qué banda argentina cantó Matador?|Los Fabulosos Cadillacs|Los Auténticos Decadentes|Bersuit Vergarabat|Los Pericos
2|¿Qué cantante jamaiquino popularizó el reggae en el mundo?|Bob Marley|Peter Tosh|Jimmy Cliff|Shaggy
2|¿Qué instrumento tocaba Jimi Hendrix?|Guitarra eléctrica|Batería|Bajo|Saxofón
3|¿Qué compositor escribió la Sinfonía del Nuevo Mundo?|Antonín Dvořák|Smetana|Mahler|Chaikovski
3|¿Qué compositor alemán escribió los Conciertos de Brandeburgo?|Johann Sebastian Bach|Händel|Telemann|Beethoven
3|¿Qué compositor francés escribió el Bolero?|Maurice Ravel|Claude Debussy|Erik Satie|Bizet
3|¿Qué compositor escribió El Mesías?|Georg Friedrich Händel|Bach|Haydn|Vivaldi
3|¿Qué compositor argentino escribió el ballet Estancia?|Alberto Ginastera|Astor Piazzolla|Carlos Guastavino|Ariel Ramírez
3|¿Qué compositor argentino creó la Misa Criolla?|Ariel Ramírez|Ginastera|Guastavino|Atahualpa Yupanqui
3|¿Qué folclorista escribió Los ejes de mi carreta?|Atahualpa Yupanqui|Horacio Guarany|José Larralde|Jorge Cafrune
3|¿Qué letrista escribió Cambalache?|Enrique Santos Discépolo|Homero Manzi|Alfredo Le Pera|Cátulo Castillo
3|¿Quién escribió la letra del tango Sur?|Homero Manzi|Discépolo|Le Pera|Contursi
3|¿Qué instrumento tiene 88 teclas en su versión estándar?|Piano|Órgano de iglesia|Acordeón|Clavecín
3|¿Cuántos músicos tiene un cuarteto de cuerdas?|4|3|5|8
3|¿Qué voz femenina es la más aguda?|Soprano|Contralto|Mezzosoprano|Barítono
3|¿Qué voz masculina es la más grave?|Bajo|Tenor|Barítono|Contratenor
3|¿Qué significa "piano" como indicación de dinámica?|Suave|Fuerte|Rápido|Lento
3|¿Qué significa "allegro" en música?|Rápido y alegre|Lento|Muy suave|Repetir
1|¿Qué instrumento tiene parches y se golpea con palillos?|La batería|El violín|La flauta|El arpa
1|¿Qué instrumento tiene 47 cuerdas aproximadamente y se toca con los dedos?|El arpa|La guitarra|El bajo|El piano
1|¿Qué instrumento de viento usan las bandas de jazz y es dorado y curvo?|Saxofón|Flauta dulce|Oboe|Clarinete
1|¿Qué instrumento tiene una vara que se desliza?|Trombón|Trompeta|Tuba|Corno
1|¿Qué instrumento grande de cuerda se toca parado o sentado con arco y suena grave?|Contrabajo|Violín|Viola|Mandolina
1|¿Qué hace un director de orquesta?|Dirige a los músicos|Afina los instrumentos|Escribe las partituras|Elige el repertorio del teatro
1|¿Cómo se llama un grupo de cantantes?|Coro|Orquesta|Banda de viento|Trío de cuerdas
2|¿Qué compositor polaco escribió muchas obras para piano y vivió en París?|Frédéric Chopin|Liszt|Schumann|Paderewski
2|¿Qué compositor húngaro fue un virtuoso del piano?|Franz Liszt|Chopin|Bartók|Brahms
2|¿Qué compositor austríaco es llamado "el rey del vals"?|Johann Strauss II|Mozart|Schubert|Haydn
2|¿Qué compositor escribió Para Elisa?|Beethoven|Mozart|Chopin|Bach
2|¿Qué compositor ruso escribió El vuelo del moscardón?|Rimski-Kórsakov|Chaikovski|Músorgski|Borodín
2|¿Qué compositor francés escribió Claro de luna para piano?|Claude Debussy|Ravel|Satie|Fauré
2|¿Qué cantante de tango cantaba "Mi Buenos Aires querido" en el cine de los 30?|Carlos Gardel|Hugo del Carril|Julio Sosa|Alberto Castillo
2|¿Qué bandoneonista era llamado "Pichuco"?|Aníbal Troilo|Astor Piazzolla|Juan D'Arienzo|Osvaldo Pugliese
2|¿Qué director de orquesta era llamado "el Rey del compás"?|Juan D'Arienzo|Aníbal Troilo|Osvaldo Pugliese|Carlos Di Sarli
2|¿Qué cantor de tango era llamado "el Polaco"?|Roberto Goyeneche|Julio Sosa|Edmundo Rivero|Alberto Morán
2|¿Qué cantante folklórica llamada "la Sole" surgió en Cosquín en los 90?|Soledad Pastorutti|Abel Pintos|Mercedes Sosa|Teresa Parodi
2|¿Qué grupo folklórico salteño cantó Zamba de mi esperanza en versiones famosas?|Los Chalchaleros|Los Nocheros|Los Tekis|Los Huayra
2|¿Qué cantautor argentino compuso "Rasguña las piedras"?|Charly García en Sui Generis|Luis Alberto Spinetta|Fito Páez|León Gieco
2|¿Qué músico argentino fue llamado "el Flaco"?|Luis Alberto Spinetta|Charly García|Fito Páez|Gustavo Cerati
2|¿Qué músico rosarino grabó el disco "El amor después del amor"?|Fito Páez|Charly García|Juan Carlos Baglietto|Lito Nebbia
2|¿Qué banda argentina tuvo a Andrés Calamaro y a Ariel Rot en los 80 en España?|Los Rodríguez|Los Abuelos de la Nada|Virus|Soda Stereo
2|¿Qué banda argentina de los 80 lideraba Federico Moura?|Virus|Soda Stereo|Los Twist|Zas
2|¿Qué banda argentina lidera Andrés Ciro Martínez?|Los Piojos y luego Ciro y los Persas|La Renga|Callejeros|Bersuit
2|¿Qué banda británica lanzó el disco The Dark Side of the Moon?|Pink Floyd|Queen|Led Zeppelin|Genesis
2|¿Qué banda irlandesa tiene a Bono como cantante?|U2|The Cranberries|Coldplay|Oasis
2|¿Qué cantante colombiana es famosa por "Hips Don't Lie"?|Shakira|Karol G|Juanes|Thalía
3|¿Qué compositor escribió Cuadros de una exposición?|Modest Músorgski|Rimski-Kórsakov|Borodín|Stravinski
3|¿Qué compositor alemán escribió Carmina Burana?|Carl Orff|Wagner|Brahms|Hindemith
3|¿Qué compositor austríaco escribió La creación y fue maestro de Beethoven?|Joseph Haydn|Mozart|Salieri|Schubert
3|¿Qué compositor estadounidense escribió Rhapsody in Blue?|George Gershwin|Leonard Bernstein|Aaron Copland|Cole Porter
3|¿Qué compositor escribió la música de West Side Story?|Leonard Bernstein|Gershwin|Rodgers|Sondheim como compositor
3|¿Qué guitarrista argentino fue figura del folklore en Francia y escribió Camino del indio?|Atahualpa Yupanqui|Eduardo Falú|José Larralde|Jorge Cafrune
3|¿Qué guitarrista salteño compuso Zamba de la candelaria con Jaime Dávalos?|Eduardo Falú|Gustavo Leguizamón|Atahualpa Yupanqui|Ariel Ramírez
3|¿Qué compositor salteño era apodado "el Cuchi"?|Gustavo Leguizamón|Eduardo Falú|Manuel J. Castilla|Jaime Dávalos
3|¿Qué ritmo folklórico es típico de Santiago del Estero?|La chacarera|La cueca|El chamamé|El carnavalito
3|¿Qué ritmo es típico de Corrientes, con acordeón?|El chamamé|La zamba|La vidala|La cueca
3|¿Qué ritmo cordobés tiene a la Mona Jiménez como figura?|El cuarteto|La cumbia villera|El chamamé|La chacarera
3|¿Qué es una vidala?|Un canto folklórico con caja, del noroeste|Una danza de pareja de Cuyo|Un tango cantado|Un instrumento de cuerdas
3|¿Qué es una cueca?|Una danza de pañuelo de Cuyo y Chile|Un canto mapuche|Un tango lento|Un ritmo caribeño
3|¿Qué instrumento de percusión del folklore se fabrica con tronco ahuecado y cuero?|El bombo legüero|El cajón peruano|La caja chayera|Las maracas
3|¿Cuántos tiempos tiene un compás de vals?|3|2|4|6
3|¿Qué significa "fortissimo" en una partitura?|Muy fuerte|Muy suave|Muy rápido|Muy lento
3|¿Cuántas semicorcheas entran en una negra?|4|2|8|16
3|¿Qué figura musical dura lo mismo que cuatro negras?|La redonda|La blanca|La corchea|La fusa
## deportes|Deportes|⚽
1|¿Cuántos jugadores tiene un equipo de fútbol en la cancha?|11|10|12|9
1|¿Cuántos jugadores tiene un equipo de básquet en la cancha?|5|6|7|4
2|¿En qué deporte se usa un "tee"?|Golf|Tenis|Polo|Hockey
2|¿Cuántos sets se juegan como máximo en un partido masculino de Grand Slam?|5|3|4|7
2|¿Cada cuántos años se juega el Mundial de fútbol?|4|2|3|5
2|¿Cuántos anillos tiene la bandera olímpica?|5|4|6|7
2|¿En qué deporte se destacó Manu Ginóbili?|Básquet|Tenis|Rugby|Vóley
2|¿En qué deporte se destacó Juan Manuel Fangio?|Automovilismo|Boxeo|Tenis|Fútbol
2|¿En qué deporte se destacó Gabriela Sabatini?|Tenis|Hockey|Natación|Golf
2|¿Cómo se llama la selección argentina de hockey femenino?|Las Leonas|Los Pumas|Las Panteras|Las Águilas
2|¿Cómo se llama la selección argentina de rugby?|Los Pumas|Los Leones|Los Gauchos|Los Cóndores
3|¿Cuántos puntos vale un try en rugby?|5|3|4|7
2|¿Cuántos jugadores tiene un equipo de vóley en la cancha?|6|5|7|8
3|¿Cuánto mide una maratón olímpica?|42,195 km|40 km|21,097 km|50 km
2|¿Qué país ganó el primer Mundial de fútbol, en 1930?|Uruguay|Argentina|Brasil|Italia
2|¿En qué año ganó Argentina su primer Mundial de fútbol?|1978|1986|1974|1990
2|¿En qué año ganó Argentina el Mundial en Qatar?|2022|2018|2014|2026
2|¿En qué deporte se juega con un "taco" y bolas numeradas?|Billar|Golf|Polo|Bochas
3|¿Cuántos minutos dura cada tiempo en el fútbol profesional?|45|40|30|50
2|¿En qué deporte se hace un "home run"?|Béisbol|Críquet|Hockey|Golf
1|¿En qué deporte se usa una raqueta y una red baja con volante?|Bádminton|Tenis|Pádel|Squash
1|¿En qué deporte se hace un "jaque mate"?|Ajedrez|Damas|Truco|Póker
1|¿Cuántos minutos dura un partido de fútbol sin descuentos?|90|80|60|100
1|¿Qué deporte se juega a caballo con una pelota y tacos largos?|Polo|Pato|Hockey|Golf
1|¿Cuál es el deporte nacional argentino?|El pato|El fútbol|El polo|El rugby
1|¿Cada cuántos años se juega un Mundial de fútbol?|4|2|3|5
1|¿Qué deporte practica Lionel Messi?|Fútbol|Tenis|Básquet|Rugby
2|¿En qué país se jugó el Mundial 2022?|Catar|Rusia|Brasil|Arabia Saudita
2|¿Cuántos Mundiales de fútbol ganó Argentina hasta 2022?|3|2|4|1
2|¿Qué selección ganó más Mundiales de fútbol?|Brasil|Alemania|Italia|Argentina
2|¿Qué país ganó el primer Mundial de fútbol en 1930?|Uruguay|Argentina|Brasil|Italia
2|¿Qué jugador argentino hizo "la mano de Dios" en 1986?|Diego Maradona|Jorge Valdano|Jorge Burruchaga|Mario Kempes
2|¿Qué tenista argentino ganó el US Open en 2009?|Juan Martín del Potro|Guillermo Vilas|David Nalbandian|Gastón Gaudio
2|¿Qué tenista argentino ganó Roland Garros en 2004?|Gastón Gaudio|Guillermo Coria|Guillermo Vilas|Del Potro
2|¿Qué tenista argentina ganó el US Open en 1990?|Gabriela Sabatini|Paola Suárez|Gisela Dulko|Mercedes Paz
2|¿Qué apodo tiene la selección argentina de rugby?|Los Pumas|Los Leones|Las Leonas|Los Gauchos
2|¿Qué apodo tiene la selección argentina femenina de hockey sobre césped?|Las Leonas|Las Pumas|Las Panteras|Las Gacelas
2|¿Qué apodo tiene la selección argentina de básquet que ganó el oro olímpico en 2004?|La Generación Dorada|Los Pumas|La Scaloneta|Los Gladiadores
2|¿Qué jugador argentino de básquet brilló en los San Antonio Spurs?|Emanuel Ginóbili|Luis Scola|Andrés Nocioni|Fabricio Oberto
2|¿Qué piloto argentino ganó cinco campeonatos de Fórmula 1?|Juan Manuel Fangio|Carlos Reutemann|Froilán González|Juan María Traverso
2|¿Qué boxeador argentino fue campeón mundial de peso mediano y apodado "Macho"?|Carlos Monzón|Pascual Pérez|Nicolino Locche|Sergio Martínez
2|¿Cada cuántos años se hacen los Juegos Olímpicos de verano?|4|2|5|6
2|¿Cuántos anillos tiene el símbolo olímpico?|5|4|6|7
2|¿En qué deporte se usa la palabra "ace"?|Tenis|Fútbol|Rugby|Natación
2|¿Cuántos puntos vale un tiro desde fuera de la línea de tres en básquet?|3|2|4|1
2|¿Qué distancia tiene una maratón, aproximadamente?|42 km|21 km|10 km|50 km
2|¿Qué estilo de natación es el más rápido?|Crol (libre)|Pecho|Espalda|Mariposa
2|¿En qué ciudad se jugaron los Juegos Olímpicos de 2016?|Río de Janeiro|Londres|Tokio|Pekín
2|¿Qué atleta jamaiquino tiene el récord de 100 metros llanos?|Usain Bolt|Carl Lewis|Yohan Blake|Asafa Powell
3|¿En qué año ganó Argentina su segundo Mundial, en México?|1986|1978|1990|2014
3|¿Quién fue el goleador de Argentina en el Mundial 1978?|Mario Kempes|Diego Maradona|Daniel Passarella|Leopoldo Luque
3|¿Quién era el capitán argentino en el Mundial 1978?|Daniel Passarella|Mario Kempes|Ubaldo Fillol|Osvaldo Ardiles
3|¿Quién fue el técnico campeón del mundo con Argentina en 2022?|Lionel Scaloni|Jorge Sampaoli|Alejandro Sabella|Gerardo Martino
3|¿Quién dirigió a Argentina campeona en 1986?|Carlos Bilardo|César Luis Menotti|Alfio Basile|Marcelo Bielsa
3|¿Qué arquero argentino atajó penales decisivos en la final de 2022?|Emiliano Martínez|Franco Armani|Sergio Romero|Gerónimo Rulli
3|¿En qué ciudad se jugaron los primeros Juegos Olímpicos modernos en 1896?|Atenas|París|Londres|Roma
3|¿Quién fundó los Juegos Olímpicos modernos?|Pierre de Coubertin|Jules Rimet|Avery Brundage|Juan Antonio Samaranch
3|¿Qué tenista argentino ganó Roland Garros y el US Open en 1977?|Guillermo Vilas|José Luis Clerc|Martín Jaite|Alberto Mancini
3|¿Qué nadador estadounidense ganó 23 medallas de oro olímpicas?|Michael Phelps|Mark Spitz|Ryan Lochte|Ian Thorpe
3|¿Qué gimnasta logró el primer 10 perfecto olímpico en 1976?|Nadia Comaneci|Olga Korbut|Simone Biles|Larisa Latynina
3|¿Cuántas casillas tiene un tablero de ajedrez?|64|81|100|49
3|¿Qué pieza de ajedrez solo se mueve en forma de L?|El caballo|El alfil|La torre|La dama
3|¿Qué equipo de fútbol argentino ganó más Copas Libertadores?|Independiente|Boca Juniors|River Plate|Estudiantes
1|¿Qué deporte se juega en una pileta con arcos y pelota?|Waterpolo|Natación sincronizada|Remo|Buceo
1|¿Qué deporte se juega con un disco en hielo y palos?|Hockey sobre hielo|Curling|Patinaje|Esquí
1|¿Con qué se golpea la pelota en el golf?|Con un palo|Con una raqueta|Con el pie|Con la mano
1|¿Qué deporte tiene "strikes" y "home runs"?|Béisbol|Fútbol americano|Cricket|Rugby
1|¿Qué se usa para jugar al pádel?|Paleta y pelota|Raqueta de cuerdas y volante|Palo y disco|Bate y pelota
1|¿Cuántos jugadores hay por equipo en rugby union?|15|11|13|7
1|¿Qué color de tarjeta expulsa a un jugador de fútbol?|Roja|Amarilla|Verde|Azul
2|¿Qué selección ganó el Mundial 2014 en Brasil?|Alemania|Argentina|España|Países Bajos
2|¿Qué selección ganó el Mundial 2010?|España|Países Bajos|Alemania|Italia
2|¿Qué selección ganó el Mundial 2018?|Francia|Croacia|Bélgica|Brasil
2|¿Qué país organizará el Mundial 2030 junto a España y Marruecos?|Portugal|Francia|Italia|Grecia
2|¿Qué jugador brasileño fue llamado "O Rei"?|Pelé|Ronaldo|Ronaldinho|Zico
2|¿Qué jugador portugués es famoso por el festejo "Siuuu"?|Cristiano Ronaldo|Luís Figo|Eusébio|Pepe
2|¿Qué jugador francés ganó el Mundial 1998 y fue figura del Real Madrid?|Zinedine Zidane|Thierry Henry|Michel Platini|Kylian Mbappé
2|¿Qué jugador argentino ganó más Balones de Oro?|Lionel Messi|Diego Maradona|Alfredo Di Stéfano|Gabriel Batistuta
2|¿Qué goleador argentino era llamado "Batigol"?|Gabriel Batistuta|Hernán Crespo|Sergio Agüero|Martín Palermo
2|¿Qué futbolista argentino es llamado "el Kun"?|Sergio Agüero|Carlos Tevez|Ángel Di María|Gonzalo Higuaín
2|¿Qué jugador argentino hizo el gol de la final de la Copa América 2021?|Ángel Di María|Lionel Messi|Lautaro Martínez|Rodrigo De Paul
2|¿Contra qué selección ganó Argentina la final del Mundial 2022?|Francia|Croacia|Países Bajos|Brasil
2|¿En qué estadio se jugó la final de la Copa América 2021?|Maracaná|Monumental|Centenario|Mané Garrincha
2|¿Qué tenista suizo ganó 20 Grand Slams?|Roger Federer|Stan Wawrinka|Martina Hingis|Björn Borg
2|¿Qué tenista español ganó 14 veces Roland Garros?|Rafael Nadal|Carlos Alcaraz|David Ferrer|Carlos Moyá
2|¿Qué tenista serbio tiene récord de títulos de Grand Slam masculinos?|Novak Djokovic|Roger Federer|Rafael Nadal|Pete Sampras
2|¿Qué jugador es considerado el mejor basquetbolista de los Chicago Bulls de los 90?|Michael Jordan|Scottie Pippen|Dennis Rodman|Magic Johnson
2|¿En qué deporte se destacó Luciana Aymar?|Hockey sobre césped|Tenis|Vóley|Natación
2|¿Qué regatista argentino ganó oro olímpico en Río 2016 a los 54 años?|Santiago Lange|Carlos Espínola|Paula Pareto|Juan Curuchet
2|¿En qué deporte ganó Paula Pareto el oro olímpico en 2016?|Judo|Taekwondo|Lucha|Boxeo
2|¿Qué deporte se juega en el Abierto de Palermo?|Polo|Golf|Tenis|Pato
3|¿Qué ciclista argentino ganó oro olímpico en Pekín 2008 junto a Walter Pérez?|Juan Curuchet|Gonzalo Heredia|Maximiliano Richeze|Eduardo Sepúlveda
3|¿En qué año se jugó el primer Mundial en Argentina?|1978|1930|1962|1986
3|¿Qué estadio fue sede de la final del Mundial 1978?|El Monumental|La Bombonera|El Cilindro|El Gigante de Arroyito
3|¿Qué jugador argentino tiene más partidos en la selección?|Lionel Messi|Javier Mascherano|Javier Zanetti|Ángel Di María
3|¿Qué arquero argentino atajó cuatro penales en el Mundial 1990?|Sergio Goycochea|Nery Pumpido|Ubaldo Fillol|Carlos Roa
3|¿Qué país ganó la primera Copa América en 1916?|Uruguay|Argentina|Brasil|Chile
3|¿Qué selección tiene más Copas América?|Argentina|Uruguay|Brasil|Chile
3|¿Qué club argentino ganó la primera Copa Libertadores argentina en 1964?|Independiente|Boca Juniors|Racing|Estudiantes
3|¿Qué deporte inventó James Naismith en 1891?|Básquet|Vóley|Hándbol|Béisbol
3|¿Qué deporte inventó William Morgan en 1895?|Vóley|Básquet|Tenis|Bádminton
3|¿En qué deporte se usa el término "birdie"?|Golf|Tenis|Bádminton|Béisbol
3|¿Cuántos jugadores hay en un equipo de hándbol en cancha?|7|6|5|11
3|¿Qué distancia mide una pileta olímpica?|50 metros|25 metros|100 metros|33 metros
## tecnologia|Tecnología|💻
1|¿Qué significa la sigla "WiFi" en la práctica?|Red inalámbrica|Cable de red|Disco duro|Pantalla táctil
2|¿Qué es un "navegador"?|Un programa para ver páginas web|Un antivirus|Un procesador|Un tipo de cable
2|¿Cuántos bits tiene un byte?|8|4|16|10
2|¿Qué componente es el "cerebro" de la computadora?|El procesador (CPU)|El disco|La memoria RAM|La fuente
2|¿Qué memoria se borra al apagar la computadora?|RAM|Disco SSD|Pendrive|ROM
2|¿Qué empresa creó el sistema Android?|Google|Apple|Microsoft|Samsung
2|¿Qué empresa creó Windows?|Microsoft|Apple|IBM|Google
3|¿Qué significa "URL"?|Dirección de un recurso en internet|Un tipo de virus|Un lenguaje de programación|Una memoria
3|¿Qué es el código binario?|Un sistema con ceros y unos|Un idioma de internet|Un tipo de pantalla|Un antivirus
2|¿Qué dispositivo convierte la señal de internet para la casa?|Módem o router|Teclado|Monitor|Impresora
3|¿Cuántos megabytes hay aproximadamente en un gigabyte?|1.000 (o 1.024)|100|10.000|10
2|¿Qué tecla se usa habitualmente para copiar junto con Ctrl?|C|V|X|Z
2|¿Qué combinación pega lo copiado?|Ctrl + V|Ctrl + C|Ctrl + X|Ctrl + Z
2|¿Qué combinación deshace la última acción?|Ctrl + Z|Ctrl + Y|Ctrl + A|Ctrl + P
3|¿Quién es considerada la primera programadora de la historia?|Ada Lovelace|Grace Hopper|Hedy Lamarr|Margaret Hamilton
3|¿Qué significa "PDF" en la práctica?|Un formato de documento portable|Un tipo de imagen animada|Un programa de música|Un antivirus
1|¿Qué dispositivo se usa para mover el cursor en una computadora?|El mouse|El monitor|El parlante|La impresora
1|¿Qué significa "wifi" en la práctica?|Internet o red inalámbrica|Red por cable|Conexión por Bluetooth|Datos móviles 4G
1|¿Qué aparato imprime en papel lo que hay en la computadora?|La impresora|El escáner|El router|El teclado
1|¿Qué parte de la computadora muestra la imagen?|El monitor|El disco|El procesador|La fuente
1|¿Qué tecla se usa para borrar hacia atrás?|Retroceso|Escape|Shift|Control
1|¿Qué red social es de videos cortos y nació en China?|TikTok|Facebook|LinkedIn|Twitter
1|¿Qué empresa fabrica el iPhone?|Apple|Samsung|Google|Microsoft
1|¿Qué empresa creó el sistema Windows?|Microsoft|Apple|IBM|Google
1|¿Qué empresa desarrolla el sistema Android?|Google|Apple|Microsoft|Nokia
2|¿Qué significa CPU?|Unidad central de procesamiento|Computadora personal unificada|Control de potencia universal|Cable para USB
2|¿Qué significa RAM?|Memoria de acceso aleatorio|Red de alta memoria|Registro automático de mensajes|Recurso de archivos múltiples
2|¿Qué significa "www" en las direcciones web?|World Wide Web|Web Wide World|World Web Window|Wide Web Works
2|¿Quién es considerado el creador de la World Wide Web?|Tim Berners-Lee|Bill Gates|Steve Jobs|Vint Cerf
2|¿Quiénes fundaron Apple en 1976 junto a Ronald Wayne?|Steve Jobs y Steve Wozniak|Bill Gates y Paul Allen|Larry Page y Sergey Brin|Mark Zuckerberg y Eduardo Saverin
2|¿Quiénes fundaron Microsoft?|Bill Gates y Paul Allen|Jobs y Wozniak|Page y Brin|Hewlett y Packard
2|¿Quiénes fundaron Google?|Larry Page y Sergey Brin|Bill Gates y Paul Allen|Jobs y Wozniak|Bezos y Musk
2|¿Qué empresa empezó vendiendo libros por internet?|Amazon|eBay|Mercado Libre|Alibaba
2|¿Qué empresa argentina de comercio electrónico se fundó en 1999?|Mercado Libre|Despegar|Globant|Rappi
2|¿Qué sistema de numeración usan las computadoras internamente?|Binario|Decimal|Romano|Hexadecimal solamente
2|¿Qué es un "bug" en informática?|Un error en un programa|Un programa malicioso|Una falla del hardware|Una actualización
2|¿Qué significa USB?|Bus serie universal|Unidad de sistema básico|Usuario sin bloqueo|Unidad de soporte binario
2|¿Qué unidad es más grande?|Terabyte|Gigabyte|Megabyte|Kilobyte
2|¿Cuántos megabytes tiene aproximadamente un gigabyte?|1.000|100|10|1.000.000
2|¿Qué tecnología inalámbrica conecta auriculares de corto alcance?|Bluetooth|GPS|Wifi 6E|NFC
2|¿Qué sistema usa satélites para saber tu ubicación?|GPS|Bluetooth|USB|HDMI
2|¿Qué es un "router"?|Un aparato que reparte la conexión de red|Un tipo de mouse|Un programa de dibujo|Un disco rígido
2|¿Qué lenguaje se usa para estructurar páginas web?|HTML|Python|C|SQL
2|¿Qué es el "phishing"?|Engaños para robar datos haciéndose pasar por otro|Un virus que borra archivos|Un ataque que satura un servidor|Un programa espía de teclado
2|¿Qué atajo de teclado copia texto en Windows?|Ctrl + C|Ctrl + V|Ctrl + X|Ctrl + Z
2|¿Qué atajo de teclado deshace la última acción en Windows?|Ctrl + Z|Ctrl + Y|Ctrl + A|Ctrl + S
3|¿Qué matemático británico es considerado padre de la computación moderna?|Alan Turing|Charles Babbage|John von Neumann|Claude Shannon
3|¿Qué computadora electrónica de 1946 ocupaba una habitación entera?|ENIAC|Commodore 64|Apple II|IBM PC
3|¿Qué ley dice que la cantidad de transistores en un chip se duplica cada dos años aproximadamente?|Ley de Moore|Ley de Murphy|Ley de Ohm|Ley de Metcalfe
3|¿Qué protocolo usan las páginas web seguras?|HTTPS|FTP|SMTP|HTTP sin cifrar
3|¿Qué creó Linus Torvalds en 1991?|El núcleo Linux|Windows|El lenguaje Java|Google
3|¿Qué lenguaje de programación tiene el nombre de un grupo cómico británico?|Python|Ruby|Java|Rust
3|¿Qué significa la "I" de IA?|Inteligencia|Internet|Información|Interfaz
3|¿Qué empresa creó el lenguaje Java originalmente?|Sun Microsystems|Microsoft|Apple|IBM
3|¿Cuál fue la primera computadora científica argentina, de 1961?|Clementina|Ferranti|Eniac|Gauchita
3|¿Qué es el código abierto?|Software cuyo código puede ver y modificar cualquiera|Software gratuito pero cerrado|Software sin licencia|Software que se usa solo online
3|¿Qué es una dirección IP?|Un número que identifica a un dispositivo en una red|Una contraseña|Un correo|Un tipo de cable
3|¿Qué tecnología permite pagar acercando el celular?|NFC|Bluetooth clásico|Infrarrojo|GPS
3|¿Qué sigla identifica a la red móvil de quinta generación?|5G|4K|LTE|Wi-Fi 5
3|¿En qué año se lanzó el primer iPhone?|2007|2004|2010|2001
1|¿Qué dispositivo se usa para escribir letras en la computadora?|El teclado|El mouse|El parlante|La cámara
1|¿Qué aparato sirve para escuchar música sin molestar a otros?|Auriculares|Parlantes|Micrófono|Proyector
1|¿Qué se usa para guardar archivos y llevarlos en el bolsillo?|Un pendrive|Un monitor|Un teclado|Un router
1|¿Qué aparato se usa para hacer videollamadas en la computadora?|Una cámara web|Una impresora|Un escáner|Un parlante
1|¿Qué se escribe para entrar a una cuenta protegida?|Una contraseña|Un usuario solamente|Un captcha|Una dirección IP
1|¿Qué es un correo electrónico?|Un mensaje que se manda por internet|Un mensaje de texto SMS|Un fax digital|Una llamada por internet
1|¿Qué se descarga en un celular para agregar funciones?|Aplicaciones|Controladores|Firmware|Widgets solamente
1|¿Qué tecla se usa para escribir en mayúsculas un rato?|Bloq Mayús|Escape|Tab|Supr
2|¿Qué atajo de teclado pega lo copiado en Windows?|Ctrl + V|Ctrl + C|Ctrl + P|Ctrl + Z
2|¿Qué atajo de teclado guarda un archivo en Windows?|Ctrl + S|Ctrl + G siempre|Ctrl + A|Ctrl + N
2|¿Qué atajo selecciona todo en Windows?|Ctrl + A|Ctrl + T siempre|Ctrl + E|Ctrl + Q
2|¿Qué atajo de Windows bloquea la computadora rápidamente?|Windows + L|Alt + F4|Ctrl + Esc|Windows + D
2|¿Qué atajo de Windows muestra el escritorio?|Windows + D|Windows + L|Alt + Tab|Ctrl + D
2|¿Qué atajo cambia entre ventanas abiertas en Windows?|Alt + Tab|Ctrl + Tab siempre|Shift + Tab|Windows + Q
2|¿Qué tipo de archivo es una imagen común?|.jpg|.mp3|.docx|.exe
2|¿Qué tipo de archivo es una canción común?|.mp3|.jpg|.pdf|.xlsx
2|¿Qué tipo de archivo es un documento para imprimir con formato fijo?|.pdf|.mp4|.png|.zip
2|¿Qué extensión tiene un archivo comprimido común?|.zip|.txt|.jpg|.mp3
2|¿Qué es la "nube" en informática?|Servidores en internet que guardan datos|El cielo con wifi|Un antivirus|Una red local
2|¿Qué es un "navegador web"?|Un programa para ver páginas de internet|Un buscador como Google|Un proveedor de internet|Un servidor web
2|¿Qué es un "antivirus"?|Un programa que detecta software malicioso|Un cortafuegos de red|Un programa de copias de seguridad|Un gestor de contraseñas
2|¿Qué es el "spam"?|Mensajes no deseados masivos|Mensajes cifrados|Mensajes borrados|Mensajes de voz
2|¿Qué significa "offline"?|Sin conexión|Con conexión|Apagado para siempre|En pausa de música
2|¿Qué es un "píxel"?|El punto más pequeño de una imagen digital|Un tipo de cable|Una aplicación|Un sonido
2|¿Qué significa "HD" en las pantallas?|Alta definición|Disco duro|Doble hora|Hecho digital
2|¿Qué significa "4K" en una pantalla?|Unos 4.000 píxeles de ancho|4 kilos|4 colores|4 pantallas
2|¿Qué empresa coreana fabrica los celulares Galaxy?|Samsung|LG|Sony|Huawei
2|¿Qué empresa creó la consola PlayStation?|Sony|Nintendo|Microsoft|Sega
2|¿Qué empresa creó la consola Xbox?|Microsoft|Sony|Nintendo|Apple
2|¿Qué empresa japonesa creó a Mario?|Nintendo|Sega|Sony|Capcom
3|¿Qué lenguaje de programación se usa en navegadores para hacer páginas interactivas?|JavaScript|COBOL|Fortran|Pascal
3|¿Qué lenguaje se usa para consultar bases de datos?|SQL|HTML|CSS|Swift
3|¿Qué sirve para dar estilo, colores y formas a páginas web?|CSS|SQL|Python|C++
3|¿Qué lenguaje creó Apple para sus aplicaciones en 2014?|Swift|Kotlin|Go|Rust
3|¿Qué lenguaje recomienda Google para apps de Android desde 2019?|Kotlin|Swift|Perl|Ruby
3|¿Qué tipo de memoria no se borra al apagar la computadora?|Memoria no volátil, como un SSD|RAM|Caché L1|Registro del procesador
3|¿Qué significa SSD?|Unidad de estado sólido|Sistema de seguridad digital|Super sonido digital|Servidor sin disco
3|¿Qué es un "firewall"?|Una barrera que filtra conexiones|Un antivirus|Una copia de seguridad|Un proxy de caché
3|¿Qué es la autenticación en dos pasos?|Pedir una segunda prueba además de la contraseña|Escribir la contraseña dos veces|Tener dos cuentas|Usar dos computadoras
3|¿Qué es un "algoritmo"?|Una serie de pasos para resolver un problema|Un lenguaje de programación|Un tipo de procesador|Un archivo de datos
3|¿Qué organización asigna nombres de dominio de internet a nivel mundial?|ICANN|ONU|NASA|IEEE
3|¿Qué terminación de dominio corresponde a Argentina?|.ar|.ag|.arg|.at
3|¿Qué organismo argentino administra los dominios .ar?|NIC Argentina|ENACOM|AFIP|INTI
3|¿En qué año se creó el correo electrónico con el símbolo @, aproximadamente?|1971|1990|1960|1985
3|¿Quién envió el primer correo electrónico con @?|Ray Tomlinson|Tim Berners-Lee|Vint Cerf|Bill Gates
3|¿Qué red antecesora de internet creó el Departamento de Defensa de EE. UU.?|ARPANET|ETHERNET|USENET|BITNET
3|¿Qué empresa argentina de software fue fundada en 2003 y cotiza en Nueva York?|Globant|Mercado Libre|Despegar|Satellogic
## espacio|Espacio|🪐
1|¿Cuál es el planeta más cercano al Sol?|Mercurio|Venus|Tierra|Marte
1|¿Cuál es el planeta más grande del sistema solar?|Júpiter|Saturno|Neptuno|Tierra
1|¿Qué planeta es conocido como "el planeta rojo"?|Marte|Venus|Júpiter|Mercurio
2|¿Qué planeta tiene los anillos más visibles?|Saturno|Júpiter|Urano|Neptuno
2|¿Cuántos planetas tiene el sistema solar?|8|9|7|10
2|¿Cuál es el planeta más caliente del sistema solar?|Venus|Mercurio|Marte|Júpiter
2|¿Quién fue la primera persona en pisar la Luna?|Neil Armstrong|Buzz Aldrin|Yuri Gagarin|Michael Collins
2|¿Quién fue el primer ser humano en viajar al espacio?|Yuri Gagarin|Neil Armstrong|John Glenn|Alan Shepard
2|¿Cómo se llama nuestra galaxia?|Vía Láctea|Andrómeda|Orión|Magallanes
3|¿Cuánto tarda la luz del Sol en llegar a la Tierra, aproximadamente?|8 minutos|8 segundos|1 hora|1 día
2|¿Qué es el Sol?|Una estrella|Un planeta|Un satélite|Un cometa
2|¿Cuánto tarda la Tierra en dar una vuelta al Sol?|Un año|Un mes|Un día|Una semana
3|¿Cuál es la luna más grande de Saturno?|Titán|Europa|Ganímedes|Ío
3|¿Cuál es la luna más grande del sistema solar?|Ganímedes|Titán|La Luna|Calisto
2|¿Qué cuerpo celeste dejó de ser considerado planeta en 2006?|Plutón|Ceres|Eris|Mercurio
3|¿Qué planeta gira "acostado", con su eje muy inclinado?|Urano|Neptuno|Saturno|Marte
1|¿Qué planeta es famoso por sus anillos?|Saturno|Marte|Mercurio|Venus
1|¿Qué planeta es conocido como el planeta rojo?|Marte|Venus|Júpiter|Mercurio
1|¿Cuál es la estrella más cercana a la Tierra?|El Sol|Sirio|Próxima Centauri|Betelgeuse
1|¿Qué satélite natural tiene la Tierra?|La Luna|Fobos|Titán|Europa
1|¿En qué galaxia vivimos?|La Vía Láctea|Andrómeda|Magallanes|Sombrero
1|¿Cómo se llama a quien viaja al espacio?|Astronauta|Astrónomo|Astrólogo|Aviador
1|¿En qué planeta vivimos?|La Tierra|Marte|Venus|Júpiter
2|¿Qué planeta es el más caliente del sistema solar?|Venus|Mercurio|Marte|Júpiter
2|¿Qué planeta es el más lejano del Sol?|Neptuno|Urano|Saturno|Plutón
2|¿Qué astro fue reclasificado como planeta enano en 2006?|Plutón|Ceres|Eris|La Luna
2|¿Quién fue la primera mujer en viajar al espacio?|Valentina Tereshkova|Sally Ride|Mae Jemison|Svetlana Savítskaya
2|¿Qué perra fue el primer ser vivo en orbitar la Tierra?|Laika|Belka|Strelka|Muttnik
2|¿Qué misión llevó al primer hombre a la Luna?|Apolo 11|Apolo 13|Géminis 4|Vostok 1
2|¿Cuánto tarda la Tierra en girar sobre su eje?|Un día|Un año|Una hora|Un mes
2|¿Qué galaxia grande es la vecina de la Vía Láctea?|Andrómeda|Sombrero|Remolino|Triángulo
2|¿Qué fenómeno ocurre cuando la Luna tapa al Sol?|Eclipse solar|Eclipse lunar|Luna llena|Aurora
2|¿Qué fenómeno ocurre cuando la Tierra se interpone entre el Sol y la Luna?|Eclipse lunar|Eclipse solar|Luna nueva|Equinoccio
2|¿Qué planeta tiene la Gran Mancha Roja?|Júpiter|Marte|Saturno|Neptuno
2|¿Qué planeta gira "acostado" sobre su eje?|Urano|Neptuno|Saturno|Venus
2|¿Qué telescopio espacial fue lanzado en 1990?|Hubble|James Webb|Kepler|Spitzer
2|¿Qué telescopio espacial fue lanzado en diciembre de 2021?|James Webb|Hubble|Chandra|Kepler
2|¿Qué es una estrella fugaz?|Un meteoro que arde en la atmósfera|Una estrella que se muere|Un cometa lejano|Un satélite
2|¿Qué agencia espacial es la de Estados Unidos?|NASA|ESA|CONAE|Roscosmos
2|¿Cómo se llama la agencia espacial argentina?|CONAE|INVAP|NASA|CNEA
2|¿Qué constelación tiene la forma de una cruz y se ve desde el hemisferio sur?|La Cruz del Sur|La Osa Mayor|Orión|Casiopea
2|¿Qué estrellas forman las "Tres Marías"?|El cinturón de Orión|La Cruz del Sur|Las Pléyades|La Osa Menor
3|¿Qué luna de Saturno tiene una atmósfera densa?|Titán|Encélado|Mimas|Rea
3|¿Cuál es la estrella más cercana después del Sol?|Próxima Centauri|Sirio|Alfa Centauri A|Vega
3|¿Cuál es la estrella más brillante del cielo nocturno?|Sirio|Canopus|Betelgeuse|Polaris
3|¿Cuánto tarda la luz de la Luna en llegar a la Tierra?|Algo más de 1 segundo|8 minutos|1 hora|Un día
3|¿Qué distancia es un año luz?|La que recorre la luz en un año|El tiempo de un viaje a Marte|Un año en el espacio|La distancia al Sol
3|¿Cuántas lunas conocidas tiene Marte?|2|1|0|4
3|¿Cómo se llaman las lunas de Marte?|Fobos y Deimos|Ío y Europa|Titán y Rea|Tritón y Nereida
3|¿Qué sonda fue la primera en salir del sistema solar hacia el espacio interestelar?|Voyager 1|Pioneer 10|New Horizons|Cassini
3|¿Qué misión de 2015 fotografió Plutón de cerca?|New Horizons|Voyager 2|Juno|Rosetta
3|¿Qué es una supernova?|La explosión de una estrella|Un planeta nuevo|Un tipo de cometa|Una galaxia pequeña
3|¿Qué objeto tiene una gravedad tan fuerte que ni la luz escapa?|Un agujero negro|Una estrella de neutrones|Una enana blanca|Un cuásar
3|¿Qué edad tiene el universo, aproximadamente?|13.800 millones de años|4.500 millones de años|1.000 millones de años|100.000 millones de años
3|¿Qué edad tiene la Tierra, aproximadamente?|4.500 millones de años|13.800 millones de años|10.000 años|500 millones de años
3|¿Qué satélite argentino de observación usa radar y se lanzó en 2018?|SAOCOM 1A|ARSAT-1|SAC-D|Nahuel
3|¿Qué empresa argentina fabricó los satélites ARSAT?|INVAP|CONAE|Fate|IMPSA
1|¿Qué astro ilumina la Tierra de día?|El Sol|La Luna|Venus|Marte
1|¿Cómo se llama la fase en que la Luna se ve completa?|Luna llena|Luna nueva|Cuarto creciente|Cuarto menguante
1|¿Qué usamos para mirar planetas lejanos desde casa?|Un telescopio|Un microscopio|Una lupa|Un periscopio
1|¿Qué es un cohete?|Un vehículo propulsado que viaja al espacio|Un satélite natural|Una estación espacial|Una sonda sin motor
1|¿En qué se sienten los astronautas en el espacio por la falta de peso?|Ingravidez|Hipoxia|Vértigo de altura|Presión alta
1|¿Qué forma tiene la Tierra, aproximadamente?|Esférica, algo achatada en los polos|Perfectamente esférica|Ovalada como un huevo|Achatada en el ecuador
1|¿Qué astro tiene cráteres y se ve de noche?|La Luna|Venus|Júpiter|Sirio
1|¿Cómo se llaman las rocas que caen del espacio y llegan al suelo?|Meteoritos|Cometas|Planetas|Estrellas
2|¿Qué planeta tiene un año más corto?|Mercurio|Venus|Tierra|Marte
2|¿Qué planeta es el segundo más grande?|Saturno|Neptuno|Urano|Tierra
2|¿Qué planeta tiene vientos de los más rápidos del sistema solar?|Neptuno|Mercurio|Marte|Venus
2|¿Qué planeta tiene más lunas confirmadas según los últimos conteos?|Saturno|Júpiter|Urano|Marte
2|¿Cuántas lunas tiene Venus?|Ninguna|1|2|12
2|¿Qué planeta lleva el nombre del dios romano del mar?|Neptuno|Urano|Saturno|Plutón
2|¿Qué planeta lleva el nombre del dios romano de la guerra?|Marte|Júpiter|Saturno|Mercurio
2|¿Qué se forma cuando el viento solar choca con la atmósfera cerca de los polos?|Auroras|Arcoíris|Eclipses|Mareas
2|¿Qué atrae la Luna en la Tierra causando subidas del mar?|Las mareas|Las olas del viento|Los terremotos|Las lluvias
2|¿Qué cometa famoso pasa cerca de la Tierra cada 76 años?|El cometa Halley|Hale-Bopp|Shoemaker-Levy|Encke
2|¿En qué año volverá a verse el cometa Halley, aproximadamente?|2061|2030|2100|2045
2|¿Qué astronauta caminó en la Luna junto a Armstrong?|Buzz Aldrin|Michael Collins|John Glenn|Alan Shepard
2|¿Qué astronauta quedó orbitando la Luna en el Apolo 11 sin bajar?|Michael Collins|Buzz Aldrin|Neil Armstrong|Jim Lovell
2|¿Qué misión Apolo tuvo una famosa falla con "Houston, tenemos un problema"?|Apolo 13|Apolo 11|Apolo 1|Apolo 17
2|¿Qué estación espacial está en órbita con astronautas de varios países?|La Estación Espacial Internacional|Mir|Skylab|Salyut
2|¿Qué empresa privada lanza cohetes Falcon 9?|SpaceX|Blue Origin|Boeing|Virgin Galactic
2|¿Qué estrella marca el polo norte celeste?|La estrella Polar|Sirio|Vega|Betelgeuse
2|¿Qué constelación es "el cazador" y se ve en ambos hemisferios?|Orión|Escorpio|Leo|Tauro
2|¿Qué estrella roja gigante está en el hombro de Orión?|Betelgeuse|Rigel|Sirio|Aldebarán
2|¿Qué cúmulo de estrellas se conoce como "las siete cabritas"?|Las Pléyades|Las Híades|La Cruz del Sur|El Carro
2|¿Qué galaxias satélite de la Vía Láctea se ven desde el hemisferio sur?|Las Nubes de Magallanes|Andrómeda|La galaxia del Triángulo|La galaxia Sombrero
3|¿Qué planeta descubrió William Herschel en 1781?|Urano|Neptuno|Saturno|Plutón
3|¿En qué año fue descubierto Plutón?|1930|1846|1781|1950
3|¿Qué planeta se descubrió por cálculos matemáticos en 1846?|Neptuno|Urano|Plutón|Saturno
3|¿Qué astrónomo propuso que la Tierra gira alrededor del Sol en el siglo XVI?|Nicolás Copérnico|Ptolomeo|Galileo|Kepler
3|¿Qué astrónomo descubrió las cuatro lunas grandes de Júpiter?|Galileo Galilei|Kepler|Copérnico|Tycho Brahe
3|¿Cómo se llaman las cuatro lunas galileanas?|Ío, Europa, Ganímedes y Calisto|Fobos, Deimos, Titán y Rea|Tritón, Nereida, Titania y Oberón|Mimas, Encélado, Tetis y Dione
3|¿Qué astrónomo formuló las leyes del movimiento de los planetas en órbitas elípticas?|Johannes Kepler|Newton|Copérnico|Halley
3|¿Qué luna de Júpiter tendría un océano bajo su hielo?|Europa|Ío|Calisto|Amaltea
3|¿Qué luna de Júpiter tiene muchísimos volcanes activos?|Ío|Europa|Ganímedes|Calisto
3|¿Qué es una enana blanca?|El núcleo que queda de una estrella como el Sol al morir|Un planeta helado|Un cometa|Una galaxia chica
3|¿Qué tipo de estrella es el Sol?|Una enana amarilla|Una gigante roja|Una enana blanca|Una supergigante azul
3|¿Qué tan lejos está el Sol de la Tierra, aproximadamente?|150 millones de km|1 millón de km|15 millones de km|1.500 millones de km
3|¿A qué distancia está la Luna de la Tierra, aproximadamente?|384.000 km|38.000 km|3,8 millones de km|1 millón de km
3|¿Qué rover de la NASA aterrizó en Marte en 2021 con un helicóptero?|Perseverance|Curiosity|Opportunity|Spirit
3|¿Cómo se llama el helicóptero que voló en Marte?|Ingenuity|Perseverance|Sojourner|Dragonfly
3|¿Qué programa de la NASA busca volver a llevar personas a la Luna?|Artemisa|Géminis|Mercury|Apolo 2
3|¿Qué observatorio en San Juan es famoso por sus cielos limpios?|El Leoncito|Pierre Auger|La Silla|Paranal
3|¿Qué observatorio en Malargüe, Mendoza, estudia rayos cósmicos?|Observatorio Pierre Auger|El Leoncito|Observatorio de Córdoba|Observatorio de La Plata
3|¿Qué astrónomo estadounidense demostró que el universo se expande?|Edwin Hubble|Carl Sagan|Albert Einstein|Edmond Halley
3|¿Qué divulgador presentó la serie Cosmos en 1980?|Carl Sagan|Stephen Hawking|Neil deGrasse Tyson|Isaac Asimov
## comida|Comida|🍝
1|¿Cuál es el ingrediente principal del guacamole?|Palta|Tomate|Choclo|Arvejas
2|¿De qué país es originaria la pizza moderna?|Italia|Grecia|Estados Unidos|Francia
2|¿De qué país es el sushi?|Japón|China|Corea|Tailandia
2|¿Qué se le pone al alfajor santafesino entre capas?|Dulce de leche|Mermelada|Chocolate blanco|Crema
2|¿De qué está hecho principalmente el tofu?|Soja|Arroz|Trigo|Garbanzo
2|¿Con qué se hace el pan tradicionalmente?|Harina|Arroz|Azúcar|Leche
2|¿Qué se elabora a partir del cacao?|Chocolate|Café|Vainilla|Canela
3|¿Qué especia es la más cara del mundo por peso?|Azafrán|Vainilla|Canela|Pimienta
2|¿Qué es el locro?|Un guiso|Un postre|Una bebida|Un pan
2|¿De qué está hecha la faina?|Harina de garbanzo|Harina de trigo|Papa|Maíz
2|¿Qué carne lleva tradicionalmente una milanesa?|Vaca o pollo empanados|Pescado frito|Cerdo asado|Cordero al horno
2|¿Qué país es famoso por la paella?|España|Italia|México|Portugal
3|¿De qué país son los tacos?|México|España|Perú|Colombia
3|¿Qué bebida se obtiene fermentando uvas?|Vino|Cerveza|Sidra|Hidromiel
3|¿Qué bebida se obtiene fermentando manzanas?|Sidra|Vino|Cerveza|Licor
1|¿De qué país es originaria la pizza?|Italia|Francia|Grecia|España
1|¿De qué país es originario el sushi?|Japón|China|Corea|Tailandia
1|¿Con qué se hace el guacamole?|Palta|Tomate|Pepino|Arvejas
1|¿Qué ingrediente principal tiene la tortilla de papas?|Papas y huevos|Arroz|Fideos|Choclo
1|¿Qué se usa para hacer pan?|Harina|Maicena sola|Fécula de papa|Sémola
1|¿De qué está hecho el chocolate?|Cacao|Café|Vainilla|Maní
1|¿Qué fruta es amarilla, larga y se pela?|Banana|Manzana|Pera|Ciruela
1|¿Qué animal produce los huevos que comemos habitualmente?|La gallina|El pato|La codorniz|El avestruz
1|¿Qué comida argentina es una masa rellena y horneada o frita?|Empanada|Locro|Milanesa|Choripán
1|¿Qué es un choripán?|Chorizo en pan|Morcilla en pan|Salchicha en pan|Bondiola en pan
1|¿Qué guiso argentino se come el 25 de mayo?|Locro|Puchero|Carbonada|Guiso de lentejas
2|¿Qué plato español tiene arroz con mariscos y azafrán?|Paella|Risotto|Gazpacho|Fabada
2|¿Qué sopa española se toma fría?|Gazpacho|Fabada|Cocido|Salmorejo caliente
2|¿De qué país es el taco?|México|Perú|Colombia|España
2|¿De qué país es el ceviche, como plato emblemático?|Perú|México|Chile|Ecuador
2|¿Qué plato peruano es pescado crudo marinado en limón?|Ceviche|Lomo saltado|Ají de gallina|Causa
2|¿De qué país es la feijoada?|Brasil|Portugal|Cuba|Angola
2|¿De qué país son las arepas, junto a Colombia?|Venezuela|Perú|Chile|Bolivia
2|¿Qué condimento se obtiene del pistilo de una flor y es muy caro?|Azafrán|Pimienta|Canela|Comino
2|¿De qué planta se obtiene la canela?|De la corteza de un árbol|De una semilla|De una flor|De una raíz
2|¿Qué es el hummus?|Puré de garbanzos|Puré de lentejas|Salsa de yogur|Queso de cabra
2|¿Qué se le pone a la milanesa a la napolitana?|Jamón, salsa y queso|Huevo frito|Papas fritas|Palta
2|¿Qué queso se usa en la pizza tradicional?|Mozzarella|Roquefort|Parmesano rallado solo|Queso crema
2|¿Qué cereal se usa para hacer polenta?|Maíz|Trigo|Arroz|Avena
2|¿Qué fruto seco se usa para hacer mazapán?|Almendra|Nuez|Maní|Avellana
2|¿Qué alimento se obtiene de fermentar la leche con bacterias?|Yogur|Manteca|Crema|Dulce de leche
2|¿Qué es el chimichurri?|Una salsa para carnes|Un postre|Una bebida|Un tipo de pan
2|¿Qué se hace con la yerba mate?|Se toma en infusión|Se come cruda|Se fuma|Se usa para hacer pan
2|¿Qué fruta tropical tiene corona de hojas?|Ananá|Mango|Papaya|Coco
2|¿Qué parte del cerdo es el jamón crudo?|La pata trasera|La panceta|La paleta delantera|El lomo
2|¿Qué vegetal es en realidad una flor que se come?|El brócoli|La zanahoria|La papa|La lechuga
2|¿Qué bebida italiana tiene espresso y leche espumada?|Capuchino|Té chai|Mate cocido|Submarino
2|¿Qué es un submarino en Argentina?|Leche caliente con una barra de chocolate|Un sándwich|Un helado|Una torta
3|¿De qué país es el goulash?|Hungría|Polonia|Austria|Rumania
3|¿De qué país es el borsch o sopa de remolacha, muy difundida en Europa del Este?|Ucrania|Italia|Grecia|Portugal
3|¿De qué país es el kimchi?|Corea|Japón|China|Vietnam
3|¿Qué es el tofu?|Cuajada de soja|Queso de cabra|Pasta de arroz|Gelatina de algas
3|¿Qué plato japonés lleva fideos en caldo?|Ramen|Sushi|Tempura|Sashimi
3|¿Qué se usa para envolver el sushi maki?|Alga nori|Hoja de parra|Lechuga|Papel de arroz
3|¿Qué tipo de pasta tiene forma de moño o mariposa?|Farfalle|Penne|Fusilli|Rigatoni
3|¿Qué tipo de pasta tiene forma de tubo cortado en diagonal?|Penne|Farfalle|Spaghetti|Tagliatelle
3|¿Qué salsa italiana lleva albahaca, piñones y queso?|Pesto|Bolognesa|Carbonara|Arrabbiata
3|¿Qué es el alfajor santafesino?|Galletas con dulce de leche y baño de merengue|Un alfajor de maicena|Un alfajor de chocolate|Un bizcochuelo
3|¿Qué es la carbonada?|Guiso con carne, verduras y frutas, a veces en zapallo|Un tipo de carbón|Una torta|Un pescado frito
3|¿Qué es el humita?|Pasta de choclo|Puré de papas|Una empanada dulce|Arroz con leche
3|¿De qué cereal se hace tradicionalmente el sake japonés?|Arroz|Cebada|Trigo|Maíz
1|¿Qué se le agrega al mate para hacerlo dulce?|Azúcar|Cáscara de naranja|Yerba con palo|Burrito
1|¿Qué fruta se usa para hacer limonada?|Limón|Naranja|Pomelo|Manzana
1|¿Qué verdura es naranja y les gusta a los conejos?|La zanahoria|La papa|El zapallito|La remolacha
1|¿Qué se obtiene batiendo crema mucho tiempo?|Manteca|Yogur|Queso|Leche
1|¿Qué alimento se hace con harina, agua, sal y levadura y se hornea?|El pan|La polenta|La pasta seca|El panqueque
1|¿Qué es un panqueque?|Una masa fina cocida en sartén|Un bizcochuelo|Una tortilla de huevo|Una galleta
1|¿Qué fruta roja se usa en la ensalada y en salsas?|El tomate|La frutilla|La cereza|La sandía
1|¿Con qué cereal se hace el arroz con leche?|Arroz|Trigo|Avena|Maíz
2|¿Qué plato italiano está hecho de capas de pasta, salsa y queso?|Lasaña|Ñoquis|Ravioles|Risotto
2|¿Qué se come en Argentina el 29 de cada mes por tradición?|Ñoquis|Empanadas|Locro|Pizza
2|¿Qué plato italiano es de arroz cremoso?|Risotto|Paella|Lasaña|Polenta
2|¿Qué salsa italiana lleva huevo, queso y panceta?|Carbonara|Bolognesa|Pesto|Puttanesca
2|¿Qué es el fainá?|Una masa de harina de garbanzos|Una torta de maíz|Un pan dulce|Un fiambre
2|¿Qué fiambre italiano es un embutido curado muy difundido en Argentina?|El salame|El jamón cocido|La mortadela de soja|El paté
2|¿Qué es la provoleta?|Queso provolone a la parrilla|Un pan de queso|Una salsa|Una ensalada
2|¿Qué parte de la vaca es el vacío?|Un corte de la zona del flanco|La lengua|La cola|El hígado
2|¿Qué son las mollejas?|Glándulas, como el timo, de la vaca|Un pescado|Un hongo|Un tipo de chorizo
2|¿Qué es la morcilla?|Un embutido hecho con sangre|Un chorizo de pollo|Un queso|Una empanada
2|¿Qué se toma en Argentina con leche y chocolate en barra?|El submarino|El cortado|El capuchino|La lágrima
2|¿Qué es una "lágrima" en un bar argentino?|Leche con unas gotas de café|Un café solo|Un té|Un licuado
2|¿Qué fruta es el ingrediente principal de una mermelada de damasco?|Damasco|Durazno|Ciruela|Membrillo
2|¿Qué dulce se come con queso en el postre "vigilante"?|Dulce de membrillo o batata|Dulce de leche|Mermelada de frutilla|Miel
2|¿Qué pastelería típica argentina tiene forma de cuerno?|La medialuna|El vigilante|El cañoncito|La bola de fraile
2|¿De dónde es originario el chocolate, como alimento?|De Mesoamérica|De Suiza|De Bélgica|De Francia
2|¿Qué alimento es la base de la cocina japonesa?|El arroz|El trigo|La papa|El maíz
3|¿Qué es el chipá?|Un pancito de almidón de mandioca y queso|Una sopa paraguaya|Un dulce de maní|Un guiso de maíz
3|¿Qué es la sopa paraguaya?|Un bizcocho salado de harina de maíz|Una sopa de verduras|Un caldo de pescado|Un postre
3|¿Qué es el tamal?|Masa de maíz rellena y envuelta en chala|Una empanada de trigo|Un pan dulce|Un queso
3|¿Qué plato chileno es un pastel de choclo?|Pastel de choclo|Curanto|Charquicán|Cazuela
3|¿Qué plato de Chiloé se cocina en un pozo con piedras calientes?|Curanto|Asado al disco|Pachamanca|Barbacoa
3|¿Qué plato peruano se cocina bajo tierra con piedras calientes?|Pachamanca|Ceviche|Anticucho|Causa
3|¿Qué es el anticucho?|Brochetas de corazón de res|Un postre|Un pan|Una bebida
3|¿Qué país es el mayor productor de café del mundo?|Brasil|Colombia|Vietnam|Etiopía
3|¿Qué país es originario del café según la leyenda del pastor Kaldi?|Etiopía|Brasil|Yemen|Colombia
3|¿Qué tipo de vino es el torrontés argentino?|Blanco|Tinto|Rosado|Espumante dulce
3|¿Qué es el fernet con coca, popular en Córdoba?|Un trago con un amargo de hierbas y gaseosa|Un postre|Un mate|Una cerveza
3|¿Qué es la "chocotorta"?|Torta de galletitas de chocolate, dulce de leche y queso crema|Un bizcochuelo de chocolate|Un helado|Una tarta de manzana
3|¿Qué es el "pastafrola"?|Tarta con enrejado y dulce de membrillo|Un tipo de pasta|Un pan de campo|Un alfajor
3|¿Qué legumbre es la base del falafel?|Garbanzo|Lenteja|Poroto negro|Arveja
3|¿Qué es el tahini?|Pasta de sésamo|Salsa de yogur|Puré de berenjena|Queso de oveja
3|¿Qué es el baba ganoush?|Puré de berenjena ahumada|Puré de garbanzos|Ensalada de trigo|Pan árabe
## mitologia|Mitología|⚡
2|¿Quién es el rey de los dioses en la mitología griega?|Zeus|Poseidón|Hades|Apolo
2|¿Quién es el dios griego del mar?|Poseidón|Zeus|Ares|Hermes
2|¿Quién es el dios del trueno en la mitología nórdica?|Thor|Odín|Loki|Freyr
3|¿Quién es el padre de los dioses en la mitología nórdica?|Odín|Thor|Tyr|Balder
3|¿Qué héroe griego tenía un punto débil en el talón?|Aquiles|Hércules|Perseo|Ulises
2|¿Qué criatura tiene cuerpo de caballo y torso humano?|Centauro|Minotauro|Sátiro|Grifo
3|¿Qué criatura vivía en el laberinto de Creta?|El Minotauro|La Medusa|El Cíclope|La Hidra
2|¿Qué monstruo convertía en piedra a quien la miraba?|Medusa|Hidra|Esfinge|Quimera
3|¿Qué diosa griega es la de la sabiduría?|Atenea|Afrodita|Hera|Artemisa
2|¿Quién es la diosa griega del amor?|Afrodita|Atenea|Hera|Deméter
3|¿Cuál es el equivalente romano de Zeus?|Júpiter|Marte|Neptuno|Mercurio
3|¿Qué ave renace de sus cenizas?|El fénix|El grifo|El roc|La arpía
1|¿Quién era el rey de los dioses griegos?|Zeus|Hades|Poseidón|Apolo
1|¿Qué dios griego gobernaba los mares?|Poseidón|Zeus|Ares|Hermes
1|¿Qué criatura mitológica es mitad hombre y mitad caballo?|Centauro|Minotauro|Sirena|Grifo
1|¿Qué criatura es mitad mujer y mitad pez?|Sirena|Arpía|Medusa|Esfinge
1|¿Qué ave mitológica renace de sus cenizas?|El fénix|El grifo|El roc|El pegaso
1|¿Cómo se llama el caballo alado de la mitología griega?|Pegaso|Bucéfalo|Centauro|Quimera
1|¿Qué héroe griego realizó doce trabajos?|Hércules|Aquiles|Ulises|Perseo
2|¿Qué dios griego gobernaba el inframundo?|Hades|Ares|Cronos|Apolo
2|¿Quién era la diosa griega de la sabiduría?|Atenea|Afrodita|Hera|Artemisa
2|¿Quién era la diosa griega del amor?|Afrodita|Atenea|Deméter|Hestia
2|¿Qué dios era el mensajero de los dioses griegos?|Hermes|Apolo|Dionisio|Hefesto
2|¿Qué dios griego era el del vino y la fiesta?|Dionisio|Ares|Apolo|Hermes
2|¿Qué dios griego forjaba armas en un volcán?|Hefesto|Ares|Hermes|Poseidón
2|¿Cómo se llama Zeus en la mitología romana?|Júpiter|Marte|Neptuno|Saturno
2|¿Cómo se llama Ares en la mitología romana?|Marte|Júpiter|Mercurio|Vulcano
2|¿Cómo se llama Afrodita en la mitología romana?|Venus|Minerva|Juno|Diana
2|¿Cómo se llama Poseidón en la mitología romana?|Neptuno|Plutón|Saturno|Jano
2|¿Qué gorgona convertía en piedra a quien la mirara?|Medusa|Esteno|Euríale|Equidna
2|¿Qué héroe mató a Medusa?|Perseo|Teseo|Jasón|Hércules
2|¿Qué héroe mató al Minotauro en el laberinto?|Teseo|Perseo|Aquiles|Ulises
2|¿Dónde era vulnerable Aquiles?|En el talón|En el corazón|En la cabeza|En la espalda
2|¿Quién robó el fuego a los dioses para dárselo a los hombres?|Prometeo|Atlas|Hércules|Ícaro
2|¿Qué joven voló demasiado cerca del sol con alas de cera?|Ícaro|Dédalo|Faetón|Perseo
2|¿Qué titán cargaba el cielo sobre sus hombros?|Atlas|Cronos|Prometeo|Hiperión
2|¿Qué caja liberó todos los males al ser abierta?|La caja de Pandora|El cofre de Midas|La caja de Hermes|La urna de Zeus
2|¿Qué rey convertía en oro todo lo que tocaba?|Midas|Creso|Minos|Príamo
2|¿Qué dios nórdico usa un martillo llamado Mjolnir?|Thor|Odín|Loki|Freyr
2|¿Quién es el dios padre de la mitología nórdica?|Odín|Thor|Loki|Balder
2|¿Qué dios nórdico es famoso por sus engaños?|Loki|Thor|Odín|Tyr
2|¿Cómo se llama el salón de los guerreros caídos en la mitología nórdica?|Valhalla|Olimpo|Asgard|Midgard
3|¿Quién era el dios egipcio del sol?|Ra|Osiris|Anubis|Set
3|¿Qué dios egipcio con cabeza de chacal guiaba a los muertos?|Anubis|Horus|Thot|Ra
3|¿Qué dios egipcio con cabeza de halcón era hijo de Osiris e Isis?|Horus|Anubis|Set|Ptah
3|¿Qué dios azteca era la "serpiente emplumada"?|Quetzalcóatl|Huitzilopochtli|Tláloc|Tezcatlipoca
3|¿Qué dios inca era el del sol?|Inti|Viracocha|Pachamama|Mama Quilla
3|¿Qué representa la Pachamama en los Andes?|La Madre Tierra|El dios del sol|La luna|El trueno
3|¿Qué duende del folclore litoraleño anda de noche y se le deja tabaco o miel?|El Pombero|El Familiar|El Lobizón|El Sombrerón
3|¿Qué ser del folclore argentino es el séptimo hijo varón que se transforma?|El lobizón|El Pombero|La Salamanca|El Familiar
3|¿Qué ciudad sitiaron los griegos durante diez años según la Ilíada?|Troya|Esparta|Atenas|Tebas
3|¿Qué héroe tardó diez años en volver a Ítaca?|Ulises|Aquiles|Héctor|Eneas
3|¿Cómo se llamaba la esposa de Ulises que lo esperó tejiendo?|Penélope|Helena|Andrómaca|Circe
3|¿Qué monstruo de un solo ojo enfrentó Ulises?|Polifemo|Escila|Caribdis|Cerbero
3|¿Cómo se llama el perro de tres cabezas que cuidaba el inframundo?|Cerbero|Ortro|Hidra|Quimera
3|¿Qué monstruo tenía muchas cabezas que se multiplicaban al cortarlas?|La Hidra de Lerna|La Quimera|Cerbero|La Esfinge
3|¿Qué héroe buscó el vellocino de oro con los argonautas?|Jasón|Teseo|Perseo|Orfeo
3|¿Qué músico bajó al inframundo a buscar a Eurídice?|Orfeo|Apolo|Pan|Hermes
1|¿Dónde vivían los dioses griegos?|En el monte Olimpo|En el monte Parnaso|En el monte Ida|En el monte Athos
1|¿Qué criatura de una leyenda escocesa viviría en un lago?|El monstruo del lago Ness|El yeti|El chupacabras|El kraken
1|¿Qué criatura gigante peluda viviría en el Himalaya?|El yeti|Pie Grande|El minotauro|El cíclope
1|¿Qué criatura tiene cuerpo de león y cabeza de humano en Egipto?|La esfinge|El grifo|El centauro|La quimera
1|¿Qué animal mitológico tiene un cuerno en la frente?|El unicornio|El pegaso|El grifo|El fénix
1|¿Qué criatura chupa sangre según las leyendas de Europa del Este?|El vampiro|El hombre lobo|El zombi|El duende
1|¿Qué ser mitológico escupe fuego y tiene alas?|El dragón|El grifo|El basilisco|La hidra
2|¿Qué diosa griega era la esposa de Zeus?|Hera|Atenea|Deméter|Afrodita
2|¿Qué diosa griega era la de la caza y la luna?|Artemisa|Atenea|Hera|Perséfone
2|¿Qué dios griego era el de la luz, la música y la poesía?|Apolo|Hermes|Dionisio|Ares
2|¿Qué dios griego era el de la guerra?|Ares|Atenea|Hefesto|Zeus
2|¿Qué diosa griega era la de la agricultura y las cosechas?|Deméter|Hera|Hestia|Afrodita
2|¿Qué joven fue raptada por Hades para ser reina del inframundo?|Perséfone|Eurídice|Pandora|Helena
2|¿Qué personaje se enamoró de su propio reflejo?|Narciso|Eco|Adonis|Ganimedes
2|¿Qué ninfa solo podía repetir las últimas palabras que oía?|Eco|Dafne|Calipso|Aretusa
2|¿Qué rey tenía que empujar eternamente una roca cuesta arriba?|Sísifo|Tántalo|Midas|Minos
2|¿Qué rey sufría en el inframundo hambre y sed con el agua y la fruta siempre fuera de alcance?|Tántalo|Sísifo|Ixión|Atlas
2|¿Qué princesa ayudó a Teseo a salir del laberinto con un hilo?|Ariadna|Medea|Fedra|Antígona
2|¿Qué hechicera ayudó a Jasón a conseguir el vellocino?|Medea|Circe|Ariadna|Hécate
2|¿Qué hechicera convirtió a los hombres de Ulises en cerdos?|Circe|Medea|Calipso|Penélope
2|¿Qué mujer, según la Ilíada, provocó la guerra de Troya al irse con Paris?|Helena|Casandra|Andrómaca|Hécuba
2|¿Qué truco usaron los griegos para entrar a Troya?|Un caballo de madera|Un túnel|Un barco volador|Un puente
2|¿Qué profetisa troyana decía la verdad pero nadie le creía?|Casandra|Helena|Andrómaca|Políxena
2|¿Qué guerrero troyano fue el gran rival de Aquiles?|Héctor|Paris|Eneas|Príamo
2|¿Cómo se llama el reino de los dioses en la mitología nórdica?|Asgard|Midgard|Olimpo|Jotunheim
2|¿Cómo se llama el árbol que une los mundos en la mitología nórdica?|Yggdrasil|Bifröst|Mjolnir|Ragnarök
2|¿Cómo se llama el fin del mundo en la mitología nórdica?|Ragnarök|Valhalla|Armagedón|Apocalipsis
2|¿Qué puente de arcoíris une Asgard con la Tierra?|Bifröst|Yggdrasil|Gjallar|Midgard
3|¿Qué dios egipcio fue asesinado por su hermano Set y resucitado?|Osiris|Ra|Horus|Ptah
3|¿Qué diosa egipcia con cabeza de gata era protectora del hogar?|Bastet|Isis|Sejmet|Hathor
3|¿Qué dios egipcio con cabeza de ibis era el de la escritura?|Thot|Anubis|Amón|Jnum
3|¿Qué dios maya era el de la lluvia?|Chaac|Itzamná|Kukulkán|Ixchel
3|¿Cómo se llama la serpiente emplumada en la mitología maya?|Kukulkán|Quetzalcóatl|Chaac|Hunab Ku
3|¿Qué libro sagrado maya relata la creación del mundo?|Popol Vuh|Chilam Balam|Códice Borgia|Rig Veda
3|¿Qué dios azteca era el de la lluvia?|Tláloc|Quetzalcóatl|Huitzilopochtli|Xipe Tótec
3|¿Qué dios azteca era el del sol y la guerra?|Huitzilopochtli|Tláloc|Tezcatlipoca|Xólotl
3|¿Qué dios creador de los incas surgió del lago Titicaca?|Viracocha|Inti|Pachacámac|Illapa
3|¿Qué pareja fundó el Cusco según la leyenda inca?|Manco Cápac y Mama Ocllo|Inti y Mama Quilla|Atahualpa y Huáscar|Viracocha y Pachamama
3|¿Qué dios hindú tiene cabeza de elefante?|Ganesha|Shiva|Vishnu|Brahma
3|¿Qué dios hindú es conocido como el destructor en la trimurti?|Shiva|Brahma|Vishnu|Krishna
3|¿Cómo se llama al brujo maligno en la cultura mapuche?|El kalku|El Pombero|El Familiar|La Llorona
3|¿Qué leyenda argentina habla de un perro negro que custodia ingenios azucareros?|El Familiar|El Lobizón|El Pombero|La Mulánima
3|¿Qué leyenda del noroeste cuenta de una mujer que llora buscando a sus hijos?|La Llorona|La Telesita|La Difunta Correa|La Pachamama
3|¿Qué figura de devoción popular argentina murió de sed en el desierto de San Juan con su bebé vivo?|La Difunta Correa|La Telesita|El Gauchito Gil|La Llorona
3|¿Qué figura de devoción popular correntina se identifica con cintas rojas?|El Gauchito Gil|San La Muerte|La Difunta Correa|El Pombero
3|¿Qué ser de la leyenda guaraní da origen a la yerba mate en algunas versiones?|Yarí, la hija de un anciano|El Pombero|El Yasí Yateré|El Kurupí
3|¿Qué duende guaraní rubio silba y se lleva a los niños a la siesta?|El Yasí Yateré|El Pombero|El Familiar|El Lobizón
## cine|Cine y TV|🎬
2|¿Qué premio entrega la Academia de Hollywood?|Los Óscar|Los Grammy|Los Emmy|Los Tony
2|¿Qué película argentina ganó el Óscar en 2010?|El secreto de sus ojos|Relatos salvajes|Nueve reinas|Argentina, 1985
3|¿Qué película argentina ganó el Óscar en 1986?|La historia oficial|Camila|Esperando la carroza|Tango feroz
2|¿Qué actor mudo es famoso por su personaje "Charlot"?|Charles Chaplin|Buster Keaton|Harold Lloyd|Stan Laurel
2|¿En qué ciudad está Hollywood?|Los Ángeles|Nueva York|Chicago|Miami
3|¿Qué director filmó "Psicosis"?|Alfred Hitchcock|Stanley Kubrick|Orson Welles|Billy Wilder
2|¿Cómo se llama el festival de cine más famoso de Francia?|Festival de Cannes|Festival de Venecia|Berlinale|Sundance
3|¿Qué ciudad italiana tiene un famoso festival de cine con el León de Oro?|Venecia|Roma|Milán|Florencia
2|¿Qué inventaron los hermanos Lumière?|El cinematógrafo|La radio|El teléfono|La televisión
1|¿Qué película animada tiene como protagonista a un pez payaso que busca a su hijo?|Buscando a Nemo|Tiburón|La sirenita|Madagascar
1|¿Cómo se llama el muñeco vaquero de Toy Story?|Woody|Buzz|Rex|Andy
1|¿En qué película un barco se hunde tras chocar con un iceberg?|Titanic|Poseidón|Waterworld|Master and Commander
1|¿Qué dinosaurios cobran vida en un parque temático en una película de 1993?|Jurassic Park|King Kong|Godzilla|Avatar
1|¿Qué ciudad es la capital del cine estadounidense?|Hollywood|Las Vegas|Chicago|Miami
1|¿Qué premio entrega la Academia de Hollywood?|El Óscar|El Grammy|El Emmy|El Martín Fierro
1|¿Qué animal es Dumbo?|Un elefante|Un ratón|Un caballo|Un oso
1|¿Qué película animada transcurre en la sabana con el león Simba?|El rey león|Madagascar|Zootopia|Bambi
1|¿Qué personaje de Disney pierde un zapato de cristal?|Cenicienta|Blancanieves|Bella|Ariel
1|¿Cuántos enanitos acompañan a Blancanieves?|Siete|Cinco|Seis|Ocho
1|¿Qué superhéroe vive en Ciudad Gótica?|Batman|Superman|Spider-Man|Hulk
1|¿Qué superhéroe fue picado por una araña?|Spider-Man|Batman|Iron Man|Thor
2|¿Qué director filmó E.T. y Tiburón?|Steven Spielberg|George Lucas|James Cameron|Martin Scorsese
2|¿Qué película argentina ganó el Óscar a mejor película extranjera en 2010?|El secreto de sus ojos|Relatos salvajes|Nueve reinas|Argentina, 1985
2|¿Qué película argentina ganó el primer Óscar del país en 1986?|La historia oficial|Camila|Esperando la carroza|Tango feroz
2|¿Qué actor argentino protagonizó El secreto de sus ojos?|Ricardo Darín|Guillermo Francella|Norma Aleandro|Leonardo Sbaraglia
2|¿Qué saga de películas tiene a los Jedi y la Fuerza?|La guerra de las galaxias|Star Trek|Matrix|Dune
2|¿En qué saga aparece el anillo único?|El señor de los anillos|Harry Potter|Las crónicas de Narnia|Juego de tronos
2|¿Cómo se llama la escuela de magia de Harry Potter?|Hogwarts|Narnia|Mordor|Avalon
2|¿Qué actor fue el primer James Bond del cine?|Sean Connery|Roger Moore|Daniel Craig|Pierce Brosnan
2|¿Qué película de 1999 presenta una realidad simulada con píldora roja y azul?|Matrix|Inception|Tron|Gattaca
2|¿Qué director creó Avatar y Titanic?|James Cameron|Ridley Scott|Christopher Nolan|Peter Jackson
2|¿Qué actor cómico británico creó a Mr. Bean?|Rowan Atkinson|Charles Chaplin|John Cleese|Benny Hill
2|¿Qué cómico del cine mudo era famoso por su bastón y su bombín?|Charles Chaplin|Buster Keaton|Harold Lloyd|Groucho Marx
2|¿En qué país se celebra el Festival de Cannes?|Francia|Italia|España|Alemania
2|¿En qué ciudad se realiza el festival de cine que entrega el León de Oro?|Venecia|Berlín|Cannes|San Sebastián
2|¿Qué premio entrega el Festival de Berlín?|El Oso de Oro|La Palma de Oro|El León de Oro|La Concha de Oro
2|¿Qué premio máximo entrega el Festival de Cannes?|La Palma de Oro|El Oso de Oro|El León de Oro|El Óscar
2|¿Qué película argentina de 2022 sobre el juicio a las Juntas fue nominada al Óscar?|Argentina, 1985|El clan|Relatos salvajes|La odisea de los giles
2|¿Qué animal es el protagonista de Ratatouille?|Una rata|Un gato|Un perro|Un ratón de campo
2|¿Qué película de Pixar tiene como protagonista a un robot que limpia la Tierra?|WALL-E|Robots|Cars|Up
2|¿En qué película una casa vuela atada a miles de globos?|Up|Coco|Bichos|Elementos
2|¿Qué película de Pixar transcurre en el Día de Muertos de México?|Coco|Encanto|Ratatouille|Luca
2|¿Qué serie de TV sigue a un profesor de química que fabrica drogas?|Breaking Bad|Lost|Dexter|The Wire
2|¿Qué familia animada vive en Springfield?|Los Simpson|Los Picapiedra|Los Supersónicos|Padre de familia
3|¿Qué película ganó el primer Óscar a mejor película en 1929?|Alas|Lo que el viento se llevó|Casablanca|Ben-Hur
3|¿Qué película tiene 11 premios Óscar junto a Titanic y Ben-Hur?|El señor de los anillos: el retorno del rey|El padrino|Forrest Gump|La lista de Schindler
3|¿Quién dirigió El padrino?|Francis Ford Coppola|Martin Scorsese|Brian De Palma|Sergio Leone
3|¿Qué director dirigió Psicosis y Los pájaros?|Alfred Hitchcock|Stanley Kubrick|Orson Welles|Billy Wilder
3|¿Qué director filmó 2001: Odisea del espacio?|Stanley Kubrick|Ridley Scott|Steven Spielberg|Andrei Tarkovski
3|¿Qué película de Orson Welles es considerada de las mejores de la historia?|El ciudadano|Casablanca|Vértigo|Metrópolis
3|¿Qué director argentino filmó Relatos salvajes?|Damián Szifron|Juan José Campanella|Pablo Trapero|Lucrecia Martel
3|¿Qué director dirigió El secreto de sus ojos?|Juan José Campanella|Damián Szifron|Fabián Bielinsky|Adolfo Aristarain
3|¿Qué director argentino filmó Nueve reinas?|Fabián Bielinsky|Juan José Campanella|Pablo Trapero|Marcelo Piñeyro
3|¿En qué año se proyectó la primera función pública de cine de los hermanos Lumière?|1895|1885|1905|1915
3|¿Qué película de 1927 fue la primera con diálogos sonoros?|El cantante de jazz|Metrópolis|Amanecer|Luces de la ciudad
3|¿Qué actriz tiene el récord de cuatro Óscar a mejor actriz?|Katharine Hepburn|Meryl Streep|Bette Davis|Ingrid Bergman
1|¿Qué se come típicamente en el cine?|Pochoclos|Sopa|Asado|Fideos
1|¿Cómo se llama la persona que dirige una película?|Director|Productor de sonido|Boletero|Acomodador
1|¿Qué película animada tiene a una reina que crea hielo y nieve?|Frozen|Enredados|Brave|Moana
1|¿Qué película de Disney tiene a una sirena que quiere ser humana?|La sirenita|Pocahontas|Mulán|Aladdín
1|¿Qué ogro verde protagoniza una saga animada de DreamWorks?|Shrek|Hulk|Grinch|Fiona
1|¿Qué película animada tiene a un pez azul olvidadizo llamado Dory?|Buscando a Nemo|Tiburón|La sirenita|Moana
1|¿Qué película animada tiene juguetes que cobran vida cuando nadie los ve?|Toy Story|Cars|Bichos|Monsters, Inc.
1|¿En qué película animada los monstruos asustan niños para obtener energía?|Monsters, Inc.|Coco|Up|Shrek
1|¿Qué saga tiene autos que hablan, con Rayo McQueen?|Cars|Rápidos y furiosos|Transformers|Turbo
2|¿Qué actor interpretó a Jack Sparrow en Piratas del Caribe?|Johnny Depp|Orlando Bloom|Brad Pitt|Tom Cruise
2|¿Qué actor protagonizó Forrest Gump?|Tom Hanks|Robin Williams|Kevin Costner|Tom Cruise
2|¿Qué actor protagonizó Rocky?|Sylvester Stallone|Arnold Schwarzenegger|Bruce Willis|Jean-Claude Van Damme
2|¿Qué actor interpretó a Terminator?|Arnold Schwarzenegger|Stallone|Bruce Willis|Dolph Lundgren
2|¿Qué actor interpretó a Indiana Jones?|Harrison Ford|Mel Gibson|Kevin Costner|Michael Douglas
2|¿Qué actor interpretó a Han Solo en La guerra de las galaxias original?|Harrison Ford|Mark Hamill|Carrie Fisher|Alec Guinness
2|¿Qué actor interpretó a Jack en Titanic?|Leonardo DiCaprio|Brad Pitt|Matt Damon|Johnny Depp
2|¿Qué actor ganó el Óscar por El renacido en 2016?|Leonardo DiCaprio|Tom Hardy|Matthew McConaughey|Eddie Redmayne
2|¿Qué actriz protagonizó Mujer bonita junto a Richard Gere?|Julia Roberts|Sandra Bullock|Meg Ryan|Michelle Pfeiffer
2|¿Qué actriz fue un ícono del cine en Desayuno en Tiffany's?|Audrey Hepburn|Marilyn Monroe|Grace Kelly|Elizabeth Taylor
2|¿Qué película de terror tiene a un payaso llamado Pennywise?|It|El exorcista|Scream|Halloween
2|¿Qué saga trata sobre un mago con cicatriz en forma de rayo?|Harry Potter|El señor de los anillos|Narnia|Percy Jackson
2|¿Quién escribió los libros de Harry Potter?|J. K. Rowling|J. R. R. Tolkien|C. S. Lewis|Rick Riordan
2|¿Quién dirigió la trilogía de El señor de los anillos?|Peter Jackson|Steven Spielberg|Ridley Scott|James Cameron
2|¿Qué director británico dirigió Origen e Interestelar?|Christopher Nolan|Ridley Scott|Danny Boyle|Guy Ritchie
2|¿Qué director dirigió Pulp Fiction?|Quentin Tarantino|Martin Scorsese|David Fincher|Spike Lee
2|¿Qué director mexicano ganó el Óscar por La forma del agua?|Guillermo del Toro|Alfonso Cuarón|Alejandro González Iñárritu|Carlos Reygadas
2|¿Qué director mexicano dirigió Roma, en blanco y negro?|Alfonso Cuarón|Guillermo del Toro|Iñárritu|Luis Buñuel
2|¿Qué película argentina de 2014 tiene seis historias de venganza?|Relatos salvajes|El clan|Nueve reinas|Medianeras
2|¿Qué actor argentino interpretó a Mamá Cora en Esperando la carroza?|Antonio Gasalla|Luis Brandoni|Federico Luppi|Héctor Alterio
2|¿Qué película argentina trata sobre un club de barrio en crisis?|Luna de Avellaneda|El hijo de la novia|Kamchatka|El aura
2|¿Qué actor argentino protagonizó El clan como Arquímedes Puccio?|Guillermo Francella|Ricardo Darín|Peter Lanzani|Diego Peretti
2|¿Qué actor argentino actuó en El ciudadano ilustre?|Oscar Martínez|Ricardo Darín|Luis Brandoni|Guillermo Francella
3|¿Qué película de 1939 ambientada en la guerra civil estadounidense ganó ocho Óscar?|Lo que el viento se llevó|Casablanca|El mago de Oz|Ciudadano Kane
3|¿Qué película de 1942 transcurre en un bar de Marruecos durante la guerra?|Casablanca|El halcón maltés|Lo que el viento se llevó|Tener y no tener
3|¿Qué película de 1960 tiene una escena famosa en una ducha?|Psicosis|Vértigo|Los pájaros|La ventana indiscreta
3|¿Qué película de Fritz Lang de 1927 imaginó una ciudad futurista?|Metrópolis|Nosferatu|El gabinete del doctor Caligari|M
3|¿Qué director japonés filmó Los siete samuráis?|Akira Kurosawa|Yasujirō Ozu|Hayao Miyazaki|Takeshi Kitano
3|¿Qué director japonés de animación hizo El viaje de Chihiro?|Hayao Miyazaki|Isao Takahata|Makoto Shinkai|Mamoru Hosoda
3|¿Qué director italiano filmó La dolce vita?|Federico Fellini|Roberto Rossellini|Vittorio De Sica|Pier Paolo Pasolini
3|¿Qué director sueco filmó El séptimo sello?|Ingmar Bergman|Lars von Trier|Carl Dreyer|Roy Andersson
3|¿Qué director español filmó Todo sobre mi madre?|Pedro Almodóvar|Luis Buñuel|Alejandro Amenábar|Carlos Saura
3|¿Qué película surcoreana ganó el Óscar a mejor película en 2020?|Parásitos|Oldboy|Tren a Busan|Memorias de un asesino
3|¿Qué película de 1994 dirigida por Frank Darabont transcurre en una cárcel?|Sueños de libertad|Milagros inesperados|Fuga de Alcatraz|Papillon
3|¿Qué actor interpretó al Joker en El caballero de la noche (2008)?|Heath Ledger|Joaquin Phoenix|Jack Nicholson|Jared Leto
3|¿Qué actor ganó el Óscar por Joker en 2020?|Joaquin Phoenix|Heath Ledger|Adam Driver|Leonardo DiCaprio
3|¿Qué directora argentina filmó La ciénaga?|Lucrecia Martel|María Luisa Bemberg|Anahí Berneri|Lucía Puenzo
3|¿Qué directora argentina filmó Camila y Miss Mary?|María Luisa Bemberg|Lucrecia Martel|Lucía Puenzo|Celina Murga
3|¿Qué director filmó La historia oficial?|Luis Puenzo|Héctor Olivera|Adolfo Aristarain|Fernando Solanas
3|¿Qué director filmó La Patagonia rebelde?|Héctor Olivera|Leonardo Favio|Fernando Ayala|Luis Puenzo
3|¿Qué director argentino filmó Juan Moreira y Nazareno Cruz y el lobo?|Leonardo Favio|Leopoldo Torre Nilsson|Fernando Solanas|Héctor Olivera
3|¿Qué director argentino filmó La hora de los hornos y Sur?|Fernando "Pino" Solanas|Leonardo Favio|Adolfo Aristarain|Marcelo Piñeyro
3|¿Qué actriz argentina ganó en Cannes por La historia oficial?|Norma Aleandro|Graciela Borges|Cecilia Roth|China Zorrilla
## inventos|Inventos|💡
2|¿Quién inventó la bombilla eléctrica de uso práctico?|Thomas Edison|Nikola Tesla|Alexander G. Bell|Benjamin Franklin
2|¿A quién se atribuye la invención del teléfono?|Alexander Graham Bell|Thomas Edison|Guglielmo Marconi|Samuel Morse
2|¿Quién inventó la imprenta de tipos móviles en Europa?|Johannes Gutenberg|Leonardo da Vinci|Galileo Galilei|Isaac Newton
2|¿Qué inventaron los hermanos Wright?|El avión|El automóvil|El tren|El submarino
3|¿Qué argentino inventó el método de identificación por huellas dactilares?|Juan Vucetich|Ladislao Biro|Luis Agote|Raúl Pateras Pescara
2|¿Qué inventó Ladislao Biro?|El bolígrafo (birome)|El colectivo|La tinta china|El lápiz
3|¿Qué logró Luis Agote en 1914?|La transfusión de sangre con citrato|La primera vacuna|El marcapasos|La anestesia
3|¿Quién inventó el código para el telégrafo con puntos y rayas?|Samuel Morse|Alexander G. Bell|Thomas Edison|James Watt
3|¿Qué máquina mejoró James Watt?|La máquina de vapor|El telar|El reloj|El molino
2|¿Qué invento se atribuye a Galileo para mirar el cielo (lo perfeccionó)?|El telescopio|El microscopio|El barómetro|La brújula
3|¿Qué antiguo pueblo inventó el papel?|Los chinos|Los egipcios|Los griegos|Los romanos
1|¿Qué inventó Thomas Edison que ilumina las casas?|La lámpara incandescente práctica|El teléfono|La radio|El avión
1|¿Qué invento permite hablar a distancia y se atribuye a Graham Bell?|El teléfono|El telégrafo|La radio|El celular
1|¿Qué invento se usa para ver estrellas lejanas?|El telescopio|El microscopio|El periscopio|La lupa
1|¿Qué invento de los hermanos Wright voló en 1903?|El avión|El helicóptero|El globo aerostático|El zepelín
1|¿Qué invento sirve para orientarse con un imán que apunta al norte?|La brújula|El reloj|El sextante|El mapa
1|¿Qué invento antiguo permitió transportar cargas rodando?|La rueda|La palanca|La polea|El tornillo
2|¿Quién inventó la radio, según la atribución más difundida?|Guglielmo Marconi|Nikola Tesla|Edison|Bell
2|¿Qué inventor desarrolló la corriente alterna?|Nikola Tesla|Edison|Volta|Faraday
2|¿Quién inventó la pila eléctrica?|Alessandro Volta|Galvani|Ampère|Ohm
2|¿Quién inventó la dinamita?|Alfred Nobel|Edison|Tesla|Diesel
2|¿Qué inventó James Watt que impulsó la Revolución industrial?|Una máquina de vapor mejorada|El tren|El telar|La bicicleta
2|¿Quién inventó el motor diésel?|Rudolf Diesel|Karl Benz|Henry Ford|Gottlieb Daimler
2|¿Quién popularizó la producción en cadena de autos?|Henry Ford|Karl Benz|Enzo Ferrari|Ferdinand Porsche
2|¿Quién creó la vacuna contra la viruela?|Edward Jenner|Louis Pasteur|Jonas Salk|Robert Koch
2|¿Quién desarrolló la vacuna contra la polio inyectable?|Jonas Salk|Albert Sabin|Jenner|Fleming
2|¿Qué inventor argentino creó el sistema de identificación por huellas dactilares?|Juan Vucetich|Ladislao Biro|Raúl Pateras Pescara|Domingo Liotta
2|¿Qué inventor húngaro-argentino patentó el bolígrafo?|Ladislao Biro|Juan Vucetich|Quirino Cristiani|Luis Agote
2|¿Qué médico argentino desarrolló el método de transfusión con sangre citratada en 1914?|Luis Agote|René Favaloro|Bernardo Houssay|Domingo Liotta
2|¿Qué argentino hizo el primer largometraje de dibujos animados, El Apóstol, en 1917?|Quirino Cristiani|Juan Vucetich|Ladislao Biro|Manuel Belgrano
2|¿Qué invento de 1895 permitió ver los huesos?|Los rayos X|La ecografía|La resonancia|El microscopio
2|¿Quién descubrió los rayos X?|Wilhelm Röntgen|Marie Curie|Becquerel|Tesla
2|¿Qué instrumento mejoró Galileo para mirar el cielo?|El telescopio|El reloj de péndulo|El barómetro|El microscopio
2|¿Qué inventó Benjamin Franklin para proteger edificios de las tormentas?|El pararrayos|El paraguas|El termómetro|El barómetro
2|¿Qué inventó Louis Braille?|Un sistema de lectura para ciegos|El lenguaje de señas|El código Morse|La taquigrafía
2|¿Qué inventó Samuel Morse?|Un código para el telégrafo|El teléfono|La radio|La máquina de escribir
2|¿Qué inventó Edison para grabar y reproducir sonido?|El fonógrafo|El gramófono|El micrófono|El parlante
3|¿Qué civilización inventó el papel?|China|Egipto|Grecia|Roma
3|¿Qué civilización inventó la pólvora?|China|India|Persia|Arabia
3|¿Qué inventor creó el termómetro de mercurio?|Daniel Fahrenheit|Anders Celsius|Galileo|Kelvin
3|¿Quién inventó el barómetro?|Evangelista Torricelli|Pascal|Galileo|Boyle
3|¿Qué médico argentino inventó el corazón artificial implantado en 1969 junto a Cooley?|Domingo Liotta|René Favaloro|Luis Agote|Houssay
3|¿Qué ingeniero argentino desarrolló un helicóptero funcional en los años 20?|Raúl Pateras Pescara|Jorge Newbery|Ladislao Biro|Vucetich
3|¿Qué invento de 1876 patentó Bell?|El teléfono|El fonógrafo|La bombilla|El telégrafo
3|¿Qué inventor escocés hizo la primera transmisión de televisión en 1926?|John Logie Baird|Philo Farnsworth|Marconi|Zworykin
3|¿Quién inventó el estetoscopio?|René Laennec|Hipócrates|Pasteur|Lister
3|¿Qué científico inventó la pasteurización?|Louis Pasteur|Robert Koch|Lister|Fleming
3|¿Quién inventó la World Wide Web en el CERN?|Tim Berners-Lee|Vint Cerf|Bill Gates|Alan Turing
3|¿Qué empresa lanzó el primer microprocesador comercial en 1971?|Intel|IBM|Apple|Motorola
3|¿Quién inventó el código QR en 1994?|Masahiro Hara|Steve Jobs|Shigeru Miyamoto|Akio Morita
3|¿Qué invento se le atribuye a Arquímedes para elevar agua?|El tornillo de Arquímedes|La rueda hidráulica|La bomba de vapor|El acueducto
1|¿Qué invento de los chinos sirve para remontar en el aire con hilo?|El barrilete|El paraguas|La pólvora|El abanico
1|¿Qué invento sirve para ver la hora?|El reloj|La brújula|El calendario|El termómetro
1|¿Qué invento permite hablar con alguien en cualquier lugar sin cables?|El teléfono celular|El telégrafo|La radio a galena|El fax
1|¿Qué invento sirve para conservar alimentos fríos en casa?|La heladera|El horno|El lavarropas|La licuadora
1|¿Qué invento permite andar en dos ruedas con pedales?|La bicicleta|El monopatín|El patín|El triciclo
1|¿Qué invento permitió sacar fotos?|La cámara fotográfica|El cine|La televisión|El telescopio
1|¿Qué invento sirve para escribir con tinta en una bolita?|El bolígrafo|El lápiz|La pluma de ave|La tiza
1|¿Qué invento se usa para ver en la oscuridad en una casa?|La lámpara eléctrica|La ventana|El espejo|La cortina
2|¿Qué inventor estadounidense creó el fonógrafo y tuvo más de mil patentes?|Thomas Edison|Nikola Tesla|Graham Bell|Henry Ford
2|¿Qué inventó Karl Benz en 1886?|El automóvil con motor de combustión|La bicicleta|El avión|La moto eléctrica
2|¿Qué inventó Joseph Niépce en la década de 1820?|La primera fotografía|El cine|El teléfono|El fósforo
2|¿Qué inventó Elisha Otis que hizo posibles los rascacielos?|El freno de seguridad del ascensor|La escalera mecánica|El hormigón|El vidrio templado
2|¿Qué inventó Levi Strauss junto a Jacob Davis?|Los jeans con remaches|La zapatilla|La campera|El cierre
2|¿Qué invento de 1938 de Ladislao Biro se usa a diario?|El bolígrafo|El colectivo|El dulce de leche|La birome eléctrica
2|¿Qué invento argentino de 1917 fue una película animada pionera?|El Apóstol|Patoruzito|Mafalda|Upa en apuros
2|¿Qué inventó Alexander Fleming en 1928, por un descuido?|Descubrió la penicilina|La aspirina|La vacuna de la polio|La insulina
2|¿Qué inventó el químico Félix Hoffmann en Bayer en 1897?|La aspirina|El paracetamol|La penicilina|El ibuprofeno
2|¿Qué invento de Percy Spencer surgió al ver derretirse un chocolate cerca de un radar?|El horno de microondas|La heladera|El tostador|La pava eléctrica
2|¿Qué inventó Guglielmo Marconi?|La telegrafía sin hilos (radio)|El teléfono|La televisión|El telégrafo con cables
2|¿Qué inventó Whitcomb Judson en 1893, base del actual cierre?|El cierre relámpago|El velcro|El botón|El broche
2|¿Qué invento se inspiró en los abrojos pegados al pelo de un perro?|El velcro|El cierre|La cinta adhesiva|El imán
2|¿Qué inventó John Pemberton en 1886 como jarabe medicinal?|La Coca-Cola|El chocolate|La aspirina|El café instantáneo
2|¿Qué inventaron los hermanos Montgolfier en 1783?|El globo aerostático|El avión|El paracaídas|El dirigible
2|¿Qué inventó Gutenberg hacia 1450?|La imprenta de tipos móviles|El papel|La tinta|El libro
3|¿Qué inventó Juan de la Cierva en 1923?|El autogiro|El helicóptero|El submarino|El hidroavión
3|¿Qué ingeniero español inventó un submarino en 1888?|Isaac Peral|Narcís Monturiol|Leonardo Torres Quevedo|Juan de la Cierva
3|¿Qué inventor croata-argentino ideó el sistema dactiloscópico en 1891?|Juan Vucetich|Ladislao Biro|Luis Agote|Quirino Cristiani
3|¿Qué inventó el argentino Julio Palmaz?|El stent balón-expandible|El bypass|El marcapasos|La birome
3|¿Qué inventó el argentino Raúl Pateras Pescara además de helicópteros?|El motor de pistones libres|La birome|El colectivo|La tinta indeleble
3|¿Qué vehículo popular se atribuye a creadores argentinos en 1928?|El colectivo|El taxi|El tranvía|El subte
3|¿Qué inventó Hedy Lamarr junto a George Antheil?|Un sistema de salto de frecuencias|El radar|El GPS|El teléfono móvil
3|¿Qué invento de Charles Babbage es un antecesor de la computadora?|La máquina analítica|El ábaco|La calculadora de bolsillo|El telar de Jacquard
3|¿Qué invento de Jacquard usaba tarjetas perforadas?|Un telar|Una imprenta|Una calculadora|Un reloj
3|¿Qué inventó Blaise Pascal en 1642?|Una calculadora mecánica|El barómetro|El reloj de péndulo|El microscopio
3|¿Qué inventó Christiaan Huygens en 1656?|El reloj de péndulo|El telescopio|El termómetro|El barómetro
3|¿Qué inventó Anton van Leeuwenhoek que le permitió ver bacterias?|Microscopios de gran aumento|El telescopio|Los anteojos|La lupa
3|¿Qué invento de 1947 de los Laboratorios Bell cambió la electrónica?|El transistor|El chip|La válvula|El láser
3|¿Qué invento de 1960 de Theodore Maiman produce luz muy concentrada?|El láser|El led|El neón|La fibra óptica
3|¿Qué invento de 1979 de Sony permitió escuchar música caminando?|El Walkman|El CD|El iPod|El casete
3|¿Qué invento de Martin Cooper permitió la primera llamada desde un celular en 1973?|El teléfono móvil portátil|El teléfono inalámbrico de casa|El fax|El buscapersonas
3|¿Qué invento de Willis Carrier de 1902 se usa en verano?|El aire acondicionado|El ventilador|La heladera|El freezer
3|¿Qué inventó el británico Frank Whittle en los años 30?|El motor a reacción|El helicóptero|El radar|El motor diésel
3|¿Qué inventó Robert Watson-Watt para detectar aviones?|El radar|El sonar|El GPS|La radio
3|¿Qué inventó Wilson Greatbatch en 1958 que se implanta en el pecho?|El marcapasos|El stent|La válvula cardíaca|El desfibrilador
## refranes|Refranes|💬
1|Completá: "Al que madruga..."|Dios lo ayuda|le va mal|se cansa|no duerme
1|Completá: "No hay mal que..."|por bien no venga|dure cien años|se olvide|no se cure
1|Completá: "Más vale pájaro en mano..."|que cien volando|que uno en el árbol|que dos en el nido|que nada
2|Completá: "En boca cerrada..."|no entran moscas|no hay palabras|todo se sabe|nadie habla
2|Completá: "Dime con quién andas..."|y te diré quién eres|y te diré adónde vas|y te diré qué haces|y te diré cuánto tienes
2|Completá: "A caballo regalado..."|no se le miran los dientes|no se le pone silla|se lo cuida|se lo monta
2|Completá: "Camarón que se duerme..."|se lo lleva la corriente|no come|no crece|se pierde
2|Completá: "Perro que ladra..."|no muerde|no come|no duerme|no corre
2|Completá: "El que avisa..."|no traiciona|no olvida|gana|sabe
2|Completá: "Ojos que no ven..."|corazón que no siente|boca que no habla|oídos que no oyen|mente que no piensa
3|Completá: "Del dicho al hecho..."|hay mucho trecho|no hay nada|hay un paso|se pierde todo
3|Completá: "Cría cuervos..."|y te sacarán los ojos|y tendrás amigos|y volarán lejos|y te cuidarán
3|Completá: "Agua que no has de beber..."|déjala correr|guárdala bien|tírala al mar|no la toques
3|Completá: "A falta de pan..."|buenas son tortas|buena es la sopa|se come arroz|no hay comida
3|Completá: "Quien siembra vientos..."|recoge tempestades|cosecha flores|tiene frío|no tiene lluvia
2|Completá: "Mucho ruido y..."|pocas nueces|poca paz|mucho lío|nada más
1|Completá: "No por mucho madrugar..."|amanece más temprano|se llega primero|se duerme mejor|se gana más
1|Completá: "El que busca..."|encuentra|se cansa|se pierde|pregunta
2|Completá: "A buen entendedor..."|pocas palabras bastan|muchas palabras sobran|nada le falta|le sobra tiempo
2|Completá: "Quien mucho abarca..."|poco aprieta|mucho gana|todo pierde|nada deja
2|Completá: "Al mal tiempo..."|buena cara|paraguas|abrigo|mala suerte
2|Completá: "Más vale tarde..."|que nunca|que temprano|que mal|que solo
2|Completá: "Donde fueres..."|haz lo que vieres|lleva tu casa|no hables|di la verdad
2|Completá: "El hábito..."|no hace al monje|hace al maestro|no se cambia|se aprende
2|Completá: "Zapatero..."|a tus zapatos|a tu casa|a tu oficio de noche|ponte a coser
2|Completá: "Ladrón que roba a ladrón..."|tiene cien años de perdón|va preso dos veces|es doble ladrón|no tiene perdón
2|Completá: "Muerto el perro..."|se acabó la rabia|ladra el gato|se acaba la casa|se va la pulga
2|Completá: "Cuando el río suena..."|piedras trae|agua lleva|hay tormenta|hay peces
2|Completá: "Al pan, pan..."|y al vino, vino|y a la sal, sal|y al queso, queso|y al agua, agua
2|Completá: "Mal de muchos..."|consuelo de tontos|alegría de pocos|tristeza de todos|remedio de sabios
2|¿Qué significa "estar en las nubes"?|Estar distraído|Estar feliz|Viajar en avión|Estar muy alto
2|¿Qué significa "tomar el pelo"?|Burlarse de alguien|Peinarse|Cortarse el pelo|Enojarse
2|¿Qué significa "meter la pata"?|Cometer un error|Caminar mal|Patear algo|Bailar mal
2|¿Qué significa "ponerse las pilas"?|Esforzarse o espabilarse|Cambiar las baterías|Cansarse|Dormir
2|¿Qué significa "costar un ojo de la cara"?|Ser muy caro|Doler mucho|Ser difícil de ver|Ser feo
2|¿Qué significa "estar al horno" en Argentina?|Estar en problemas|Tener calor|Estar cocinando|Estar contento
2|¿Qué significa "hacer la vista gorda"?|Fingir no ver algo|Ver mejor|Mirar con atención|Ponerse anteojos
3|Completá: "Árbol que nace torcido..."|jamás su tronco endereza|da frutos raros|da mucha sombra|se cae pronto
3|Completá: "De tal palo..."|tal astilla|tal madera|tal árbol|tal hoja
3|Completá: "Dios aprieta..."|pero no ahoga|pero no suelta|y después ayuda|y no perdona
3|Completá: "El que se quema con leche..."|ve una vaca y llora|no toma más leche|se cuida del fuego|toma agua fría
3|Completá: "Más sabe el diablo por viejo..."|que por diablo|que por sabio|que por malo|que por astuto
3|Completá: "Genio y figura..."|hasta la sepultura|hasta el final del día|para toda la vida|siempre a la vista
3|Completá: "Gato con guantes..."|no caza ratones|no se ensucia|no araña|no trepa
3|¿Qué significa "tirar la casa por la ventana"?|Gastar mucho en una celebración|Mudarse|Limpiar a fondo|Enojarse mucho
3|¿Qué significa "buscarle la quinta pata al gato"?|Complicar algo sin necesidad|Buscar algo perdido|Cuidar mascotas|Ser muy observador
3|¿Qué significa "ser uña y carne"?|Ser muy amigos|Pelearse|Ser parientes|Comer mucho
3|¿Qué significa "dormirse en los laureles"?|Descuidarse tras un éxito|Dormir en un jardín|Ganar un premio|Tener sueño
1|Completá: "Barriga llena..."|corazón contento|mente tranquila|sueño profundo|pies cansados
1|Completá: "Ver para..."|creer|saber|entender|ganar
1|Completá: "Más vale prevenir..."|que curar|que llorar|que pagar|que correr
1|Completá: "Poco a poco..."|se va lejos|se llega tarde|se pierde todo|no se gana nada
1|Completá: "La práctica hace..."|al maestro|al alumno|al campeón|al sabio
1|Completá: "Las apariencias..."|engañan|importan|cansan|alegran
1|Completá: "El tiempo es..."|oro|plata|agua|sueño
1|Completá: "A lo hecho..."|pecho|derecho|deshecho|techo
1|Completá: "Hablando del rey de Roma..."|por la puerta asoma|se fue a dormir|llegó el papa|vino el emperador
1|Completá: "Ojo por ojo..."|diente por diente|mano por mano|pie por pie|oreja por oreja
2|Completá: "En casa de herrero..."|cuchillo de palo|martillo de oro|puerta de hierro|fuego apagado
2|Completá: "Al que le quede el saco..."|que se lo ponga|que lo devuelva|que lo lave|que lo venda
2|Completá: "No dejes para mañana..."|lo que puedas hacer hoy|lo que hiciste ayer|lo que no te gusta|lo que es difícil
2|Completá: "Lo que no mata..."|engorda|enferma|cansa|duele
2|Completá: "Quien ríe último..."|ríe mejor|llora primero|pierde siempre|se queda solo
2|Completá: "Una golondrina..."|no hace verano|no vuela sola|trae la primavera|anuncia lluvia
2|Completá: "Siempre que llovió..."|paró|salió el sol|hubo barro|se inundó
2|Completá: "A río revuelto..."|ganancia de pescadores|pérdida de barcos|agua turbia|peces muertos
2|Completá: "Dios los cría..."|y ellos se juntan|y los separa|y los cuida|y los olvida
2|Completá: "En el país de los ciegos..."|el tuerto es rey|nadie ve nada|todos son iguales|el sabio calla
2|Completá: "Hijo de tigre..."|overo ha de ser|ruge fuerte|caza solo|nace con rayas
2|Completá: "Al que nace barrigón..."|es al ñudo que lo fajen|no lo cambia nadie|le gusta comer|lo cuida la madre
2|Completá: "Los últimos serán..."|los primeros|los perdedores|olvidados|los mejores
2|Completá: "Errar es..."|humano|divino|vergonzoso|imperdonable
2|Completá: "Cada loco..."|con su tema|en su casa|tiene un amigo|vale por dos
2|Completá: "Más vale solo..."|que mal acompañado|que triste|que callado|que perdido
2|Completá: "Al enemigo que huye..."|puente de plata|no lo persigas|tirale piedras|dale la espalda
2|Completá: "Tanto va el cántaro a la fuente..."|que al final se rompe|que se llena siempre|que se seca|que se pierde
2|¿Qué significa "estar entre la espada y la pared"?|Estar en una situación sin salida fácil|Estar peleando|Estar en un museo|Estar cansado
2|¿Qué significa "tirar la toalla"?|Rendirse|Ir a la playa|Lavar la ropa|Ganar
2|¿Qué significa "pagar el pato"?|Cargar con la culpa de otro|Comprar comida|Pagar la cena|Ser generoso
2|¿Qué significa "no tener pelos en la lengua"?|Decir las cosas sin rodeos|Ser muy prolijo|No hablar|Mentir
2|¿Qué significa "ser pan comido"?|Ser muy fácil|Tener hambre|Ser aburrido|Ser barato
2|¿Qué significa "llover sobre mojado"?|Sumar un problema a otro|Hacer buen tiempo|Regar el jardín|Tener suerte
2|¿Qué significa "dar en el clavo"?|Acertar|Lastimarse|Construir algo|Equivocarse
2|¿Qué significa "estar como sapo de otro pozo"?|Sentirse fuera de lugar|Estar feliz|Saltar mucho|Estar mojado
2|¿Qué significa "ponerse la camiseta"?|Comprometerse con algo|Vestirse|Ir a la cancha|Hacer deporte
2|¿Qué significa "agarrar para el lado de los tomates"?|Desviarse del tema|Ir a la verdulería|Cocinar|Ponerse colorado
3|Completá: "No hay peor sordo..."|que el que no quiere oír|que el que grita|que el que duerme|que el que canta
3|Completá: "Del árbol caído..."|todos hacen leña|nadie se acuerda|salen frutas|se hace una mesa
3|Completá: "Cuando a Roma fueres..."|haz lo que vieres|visita al papa|come pasta|habla italiano
3|Completá: "El muerto al hoyo..."|y el vivo al bollo|y el vivo a casa|y el vivo a llorar|y el vivo al trabajo
3|Completá: "Entre bueyes..."|no hay cornadas|no hay amigos|hay pasto|no hay peleas por el yugo
3|Completá: "Aunque la mona se vista de seda..."|mona se queda|parece reina|nadie la reconoce|baila mejor
3|Completá: "El que con niños se acuesta..."|mojado se levanta|temprano despierta|duerme poco|no descansa
3|Completá: "Más vale maña..."|que fuerza|que suerte|que plata|que tiempo
3|Completá: "Por la boca..."|muere el pez|entra el aire|se conoce al sabio|sale la verdad
3|¿Qué significa "hacer de tripas corazón"?|Esforzarse ante algo difícil|Comer mucho|Enamorarse|Enfermarse
3|¿Qué significa "irse por las ramas"?|Desviarse del asunto principal|Trepar árboles|Escaparse|Mentir
3|¿Qué significa "tener la sartén por el mango"?|Tener el control|Cocinar bien|Ser torpe|Estar en problemas
## ortografia|Ortografía|✏️
1|¿Cuál está bien escrita?|Hacer|Aser|Haser|Acer
1|¿Cuál está bien escrita?|Bicicleta|Vicicleta|Bisicleta|Bicicletta
2|¿Cuál está bien escrita?|Hubo|Uvo|Huvo|Ubo
2|¿Cuál está bien escrita?|Haber|Aver|Haver|Aber
2|¿Cuál está bien escrita?|Exhausto|Exausto|Ecsausto|Exaustto
2|¿Cuál está bien escrita?|Excepción|Exepción|Excepsión|Escepción
2|¿Cuál está bien escrita?|Jirafa|Girafa|Jiraffa|Girrafa
2|¿Cuál está bien escrita?|Vegetal|Begetal|Vejetal|Bejetal
3|¿Cuál está bien escrita?|Absorber|Absorver|Avsorber|Absorbver
3|¿Cuál está bien escrita?|Exuberante|Exhuberante|Exuverante|Exhuverante
3|¿Cuál está bien escrita?|Adolescente|Adolecente|Adolesente|Adoleszente
3|¿Cuál está bien escrita?|Conciencia|Consiencia|Conziencia|Consciensia
2|¿Cuál está bien escrita?|Llover|Yover|Llober|Yober
2|¿Cuál está bien escrita?|Cerveza|Cerbeza|Serveza|Cervesa
3|¿Cuál está bien escrita?|Desahuciar|Desauciar|Dezahuciar|Desahusiar
2|¿Cuál está bien escrita?|Ahorrar|Aorrar|Ahorar|Ahhorrar
3|¿Cuál está bien escrita?|Vislumbrar|Bislumbrar|Vislumvrar|Vizlumbrar
2|¿Cuál está bien escrita?|Huevo|Guevo|Uevo|Hueboo
1|¿Cuál está bien escrita?|Vaca (animal)|Baca (animal)|Vacca|Vaka
1|¿Cuál está bien escrita?|Zapato|Sapato|Zapatto|Çapato
1|¿Cuál está bien escrita?|Hormiga|Ormiga|Hormija|Jormiga
1|¿Cuál está bien escrita?|Llave|Yave|Liave|Jave
1|¿Cuál está bien escrita?|Caballo|Cabayo|Cavallo|Kaballo
1|¿Cuál está bien escrita?|Hielo|Yelo|Ielo|Hyelo
1|¿Cuál está bien escrita?|Escuela|Escuéla|Ezcuela|Hescuela
2|¿Cuál está bien escrita?|Haber estudiado|A ver estudiado|Aber estudiado|Haver estudiado
2|¿Cuál está bien escrita?|Vamos a ver la película|Vamos haber la película|Vamos a haber la película|Vamos aver la película
2|¿Cuál está bien escrita?|Hubo muchos problemas|Hubieron muchos problemas|Uvo muchos problemas|Hubo muchos ploblemas
2|¿Cuál está bien escrita?|Excelente|Exelente|Ecselente|Excelenté
2|¿Cuál está bien escrita?|Tuvo un hijo|Tubo un hijo|Tuvó un hijo|Tuvo un ijo
2|¿Cuál está bien escrita?|Vello del brazo|Bello del brazo|Veyo del brazo|Velo del brazo
2|¿Cuál está bien escrita?|Echo de menos|Hecho de menos|Echo de menoz|Hecho de menoz
2|¿Cuál está bien escrita?|Me he dado cuenta|Me e dado cuenta|Me é dado cuenta|Me eh dado cuenta
2|¿Qué palabra lleva tilde?|Árbol|Mesa|Reloj|Pared
2|¿Qué palabra lleva tilde?|Canción|Cantar|Cantante|Canto
2|¿Qué palabra lleva tilde?|Teléfono|Telefonear|Telefonista|Telefonazo
2|¿Qué palabra NO lleva tilde?|Examen|Exámenes|Jamás|Después
2|¿Qué palabra NO lleva tilde?|Joven|Jóvenes|Lápiz|Música
2|¿Cómo se clasifica "canción" según su acento?|Aguda|Grave|Esdrújula|Sobresdrújula
2|¿Cómo se clasifica "lápiz" según su acento?|Grave|Aguda|Esdrújula|Sobresdrújula
2|¿Cómo se clasifica "pájaro" según su acento?|Esdrújula|Grave|Aguda|Sobresdrújula
2|¿Qué palabras llevan siempre tilde?|Las esdrújulas|Las graves|Las agudas|Las monosílabas
2|¿Cuál está bien escrita?|Bisabuelo|Visabuelo|Bizabuelo|Vizabuelo
2|¿Cuál está bien escrita?|Garaje|Garage|Garaye|Garache
3|¿Cuál está bien escrita?|Exhortar|Exortar|Hexortar|Exhortár
3|¿Cuál está bien escrita?|Concesión|Conceción|Consesión|Conseción
3|¿Cuál está bien escrita?|Inmediatamente|Inmediátamente|Imediatamente|Inmediatamenté
3|¿Cuál está bien escrita?|Hinchar|Inchar|Hinchár|Hinchiar
3|¿Cuál está bien escrita?|Desahogar|Desaogar|Dezahogar|Desajogar
3|¿Cuál está bien escrita?|Vaivén|Vaiven|Baivén|Vaibén
3|¿Cuál está bien escrita?|Cónyuge|Cónyugue|Conyugue|Cónyuje
3|¿Cuál está bien escrita?|Idiosincrasia|Idiosincracia|Ideosincrasia|Idiosincresia
3|¿Cuál está bien escrita?|Disentería|Disenteria|Dicentería|Disentéria
3|¿Cuál está bien escrita?|Transeúnte|Transeunte|Transehúnte|Tranzeúnte
3|¿Cuál está bien escrita?|Aprehender al ladrón|Aprender al ladrón|Aprehendér al ladrón|Aprejender al ladrón
3|¿Qué palabra se escribe con tilde por hiato?|Día|Dio|Fue|Vio
3|¿Qué monosílabo lleva tilde diacrítica?|Té (bebida)|Fe|Dio|Vio
1|¿Cuál está bien escrita?|Ballena|Bayena|Vallena|Balena
1|¿Cuál está bien escrita?|Hospital|Ospital|Hosspital|Jospital
1|¿Cuál está bien escrita?|Gente|Jente|Ghente|Guente
1|¿Cuál está bien escrita?|Pingüino|Pinguino|Pingüíno|Pinghuino
1|¿Cuál está bien escrita?|Zanahoria|Sanahoria|Zanaoria|Zanahória
2|¿Cuál está bien escrita?|Hacia el norte|Asia el norte|Hacía el norte|Ascia el norte
2|¿Cuál está bien escrita?|¿Por qué no viniste?|¿Porque no viniste?|¿Porqué no viniste?|¿Por que no viniste?
2|¿Cuál está bien escrita?|No vino porque llovía|No vino por qué llovía|No vino porqué llovía|No vino por que llovía
2|¿Cuál está bien escrita?|Iba a ir|Iva a ir|Hiba a ir|Iba hir
2|¿Cuál está bien escrita?|Ahí está|Hay está|Ay está|Ahi está
2|¿Cuál está bien escrita?|Hay mucha gente|Ahí mucha gente|Ay mucha gente|Hai mucha gente
2|¿Cuál está bien escrita?|Cocer las papas|Coser las papas|Cozer las papas|Cocér las papas
2|¿Cuál está bien escrita?|Coser un botón|Cocer un botón|Cozer un botón|Cosér un botón
2|¿Cuál está bien escrita?|Votar en las elecciones|Botar en las elecciones|Vohtar en las elecciones|Votár en las elecciones
2|¿Cuál está bien escrita?|Valla publicitaria|Vaya publicitaria|Baya publicitaria|Balla publicitaria
2|¿Cuál está bien escrita?|Cayó al piso|Calló al piso|Callo al piso|Cayo al pizo
2|¿Cuál está bien escrita?|Absolutamente|Absolutamenté|Absolútamente|Asolutamente
2|¿Cuál está bien escrita?|Atrás|Atras|Hatrás|Atráz
2|¿Cuál está bien escrita?|Después|Despues|Despuéz|Dezpués
2|¿Cuál está bien escrita?|Exacto|Ecsacto|Exsacto|Hexacto
2|¿Cuál está bien escrita?|Extraño|Estraño|Extranio|Exstraño
2|¿Qué palabra lleva tilde?|Café|Casa|Mesa|Libro
2|¿Qué palabra lleva tilde?|Murciélago|Mariposa|Gusano|Caracol
2|¿Qué palabra NO lleva tilde?|Reloj|Jamón|Ratón|Avión
3|¿Cuál está bien escrita?|Asimismo|Asímismo|Así mísmo|Asimísmo
3|¿Cuál está bien escrita?|Sobre todo, me gusta el mar|Sobretodo, me gusta el mar|Sobre tódo, me gusta el mar|Sobretodo me gusta el már
3|¿Cuál está bien escrita?|A menudo|Amenudo|A ménudo|Hamenudo
3|¿Cuál está bien escrita?|Enseguida o en seguida|Ensegida|En segída|Enceguida
3|¿Cuál está bien escrita?|Acerbo (áspero)|Acérvo (áspero)|Acervo (áspero)|Hacerbo (áspero)
3|¿Cuál está bien escrita?|Espontáneo|Expontáneo|Espontaneo|Expontaneo
3|¿Cuál está bien escrita?|Hemorragia|Hemorrajia|Emorragia|Hemoragia
3|¿Cuál está bien escrita?|Avalancha|Abalancha|Avalanxa|Havalancha
3|¿Cuál está bien escrita?|Prevenir|Prebenir|Prevenír|Prevénir
3|¿Cuál está bien escrita?|Desvencijado|Desvensijado|Desbencijado|Desvencijádo
3|¿Cuál está bien escrita?|Ahuyentar|Ahullentar|Auyentar|Ahuyentár
3|¿Cuál está bien escrita?|Cohibido|Coibido|Cohivido|Cohibído
3|¿Cuál está bien escrita?|Zigzag|Sigsag|Zigzág|Sicsac
2|¿Cuál está bien escrita?|Absorber|Avsorber|Absorver|Avcorber
1|¿Cuál está bien escrita?|Acceso|Asceso|Acseso|Aceco
1|¿Cuál está bien escrita?|Acción|Asción|Acsion|Acsión
3|¿Cuál está bien escrita?|Adolescencia|Adolesencia|Adolescensia|Adolessencia
3|¿Cuál está bien escrita?|Advertencia|Adbertensia|Advertensia|Adbertencia
2|¿Cuál está bien escrita?|Ahuecar|Auecar|Ahuesar|Auesar
2|¿Cuál está bien escrita?|Ambiguo|Anbiguo|Amviguo|Anviguo
3|¿Cuál está bien escrita?|Ampliación|Anpliasión|Ampliasión|Anpliación
2|¿Cuál está bien escrita?|Árbitro|Arbitro|Arvitro|Árvitro
1|¿Cuál está bien escrita?|Atrás|Atras|Atrac|Atrác
2|¿Cuál está bien escrita?|Avellana|Aveyana|Abeyana|Abellana
3|¿Cuál está bien escrita?|Avergonzado|Avergoncado|Avergonsado|Abergonzado
1|¿Cuál está bien escrita?|Bahía|Baía|Vaía|Vahía
2|¿Cuál está bien escrita?|Ballena|Bayena|Vallena|Vayena
1|¿Cuál está bien escrita?|Bastón|Bacton|Vastón|Bactón
1|¿Cuál está bien escrita?|Bebé|Vebe|Vebé|Bevé
3|¿Cuál está bien escrita?|Biblioteca|Vivlioteca|Viblioteca|Bivlioteca
3|¿Cuál está bien escrita?|Bienvenido|Vienbenido|Vienvenido|Bienbenido
2|¿Cuál está bien escrita?|Bisabuelo|Vicabuelo|Bisavuelo|Visabuelo
2|¿Cuál está bien escrita?|Bisiesto|Visiesto|Visiecto|Biciesto
2|¿Cuál está bien escrita?|Bolsillo|Volcillo|Bolsiyo|Volsillo
2|¿Cuál está bien escrita?|Bombilla|Bomvilla|Vombilla|Bonbiya
2|¿Cuál está bien escrita?|Bostezo|Boctezo|Vostezo|Bosteso
1|¿Cuál está bien escrita?|Búho|Vúho|Vuho|Búo
1|¿Cuál está bien escrita?|Buzón|Vuzón|Busón|Bucón
2|¿Cuál está bien escrita?|Caballero|Savallero|Cavallero|Cabayero
1|¿Cuál está bien escrita?|Cabeza|Cabesa|Saveza|Caveza
2|¿Cuál está bien escrita?|Cacería|Caceria|Saceria|Sacería
2|¿Cuál está bien escrita?|Calabaza|Salabaca|Calabasa|Calavaza
2|¿Cuál está bien escrita?|Calavera|Calabera|Salavera|Salabera
2|¿Cuál está bien escrita?|Callejón|Cayejon|Cayejón|Sallejón
2|¿Cuál está bien escrita?|Calvicie|Salbicie|Calbicie|Calvisie
2|¿Cuál está bien escrita?|Cansancio|Sansancio|Sancancio|Cansansio
2|¿Cuál está bien escrita?|Canción|Cansión|Cancion|Cansion
2|¿Cuál está bien escrita?|Cerveza|Cerbeza|Cerveca|Serveza
2|¿Cuál está bien escrita?|Cicatriz|Cicatris|Sicatriz|Cisatris
2|¿Cuál está bien escrita?|Coherente|Soherente|Coerente|Soerente
2|¿Cuál está bien escrita?|Colección|Solección|Colessión|Colecsión
3|¿Cuál está bien escrita?|Conciencia|Consiencia|Conciensia|Consiensia
3|¿Cuál está bien escrita?|Conducción|Sonducción|Sondución|Conducsión
3|¿Cuál está bien escrita?|Contagioso|Sontagioso|Contagioco|Contajioso
3|¿Cuál está bien escrita?|Convivencia|Convivensia|Convibencia|Conbivencia
2|¿Cuál está bien escrita?|Corazón|Corasón|Coracon|Sorazón
2|¿Cuál está bien escrita?|Cosecha|Cosesha|Cosesa|Sosecha
2|¿Cuál está bien escrita?|Creencia|Creensia|Sreensia|Sreencia
2|¿Cuál está bien escrita?|Decisión|Decición|Desición|Desisión
2|¿Cuál está bien escrita?|Desayuno|Decayuno|Decalluno|Desalluno
3|¿Cuál está bien escrita?|Desahuciar|Decauciar|Desahusiar|Decahuciar
1|¿Cuál está bien escrita?|Desvío|Desbío|Desvio|Decvío
3|¿Cuál está bien escrita?|Diccionario|Dicionario|Dicsionario|Discionario
2|¿Cuál está bien escrita?|Dirección|Direcsión|Direcsion|Diresción
3|¿Cuál está bien escrita?|Disciplina|Dissiplina|Dicsiplina|Dicciplina
3|¿Cuál está bien escrita?|Efervescencia|Eferbescencia|Eferbescensia|Efervessencia
2|¿Cuál está bien escrita?|Ejército|Ejersito|Ejercito|Ejérsito
2|¿Cuál está bien escrita?|Elección|Elecsion|Elesción|Elecsión
2|¿Cuál está bien escrita?|Embarazo|Enbaraco|Emvarazo|Embaraso
2|¿Cuál está bien escrita?|Enhebrar|Enhevrar|Enevrar|Enebrar
1|¿Cuál está bien escrita?|Envase|Enbace|Envace|Enbase
3|¿Cuál está bien escrita?|Equivocación|Equivocasión|Equibocación|Equivosacion
1|¿Cuál está bien escrita?|Escena|Essena|Ecsena|Eccena
3|¿Cuál está bien escrita?|Excavación|Excabación|Ecccavación|Excavasión
2|¿Cuál está bien escrita?|Excursión|Excurción|Exsursión|Eccursión
2|¿Cuál está bien escrita?|Exhalar|Eshalar|Ecshalar|Exalar
2|¿Cuál está bien escrita?|Exhibir|Exhivir|Eshibir|Ecshivir
1|¿Cuál está bien escrita?|Éxito|Ésito|Éccito|Écsito
3|¿Cuál está bien escrita?|Expectativa|Expectatiba|Ecpectativa|Expestativa
2|¿Cuál está bien escrita?|Extinguir|Estinguir|Ecctinguir|Ecstinguir
3|¿Cuál está bien escrita?|Fascinante|Fassinante|Faccinante|Fasinante
1|¿Cuál está bien escrita?|Faisán|Faican|Faicán|Faisan
2|¿Cuál está bien escrita?|Festivo|Fectibo|Fectivo|Festibo
2|¿Cuál está bien escrita?|Flexible|Flecsivle|Flexivle|Flesible
2|¿Cuál está bien escrita?|Génesis|Genesic|Génesic|Génecis
2|¿Cuál está bien escrita?|Girasol|Giracol|Jirasol|Jiracol
1|¿Cuál está bien escrita?|Hábil|Ábil|Havil|Hávil
1|¿Cuál está bien escrita?|Hacha|Hasha|Acha|Asha
1|¿Cuál está bien escrita?|Halcón|Alcón|Halsón|Halson
1|¿Cuál está bien escrita?|Hamaca|Amaca|Hamasa|Amasa
2|¿Cuál está bien escrita?|Hebilla|Ebilla|Hevilla|Hebiya
3|¿Cuál está bien escrita?|Helicóptero|Elicóptero|Helicoptero|Helisóptero
1|¿Cuál está bien escrita?|Hervir|Erbir|Herbir|Ervir
2|¿Cuál está bien escrita?|Hipótesis|Hipótesic|Ipótecis|Hipótecis
1|¿Cuál está bien escrita?|Hollín|Hoyín|Oyín|Ollín
1|¿Cuál está bien escrita?|Hombro|Ombro|Homvro|Omvro
2|¿Cuál está bien escrita?|Horizonte|Horiconte|Oriconte|Horisonte
2|¿Cuál está bien escrita?|Huésped|Huecped|Huécped|Uésped
1|¿Cuál está bien escrita?|Huevo|Huebo|Uebo|Uevo
2|¿Cuál está bien escrita?|Huracán|Urasán|Uracán|Hurasán
3|¿Cuál está bien escrita?|Imaginación|Imaginasión|Imajinación|Imaginacion
2|¿Cuál está bien escrita?|Inyección|Inllección|Inyeción|Inyecsión
1|¿Cuál está bien escrita?|Jabalí|Javali|Javalí|Jabali
1|¿Cuál está bien escrita?|Jazmín|Jasmín|Jasmin|Jacmín
2|¿Cuál está bien escrita?|Jengibre|Jenjibre|Jenjivre|Jengivre
1|¿Cuál está bien escrita?|Lápiz|Lápis|Lapic|Lápic
2|¿Cuál está bien escrita?|Llovizna|Yovizna|Llovicna|Llobizna
1|¿Cuál está bien escrita?|Lluvia|Yuvia|Llubia|Yubia
1|¿Cuál está bien escrita?|Maíz|Mais|Maíc|Maís
2|¿Cuál está bien escrita?|Majestad|Majectad|Magectad|Magestad
2|¿Cuál está bien escrita?|Maravilla|Marabiya|Marabilla|Maraviya
2|¿Cuál está bien escrita?|Mayúscula|Mallúscula|Mayúcula|Mayússula
2|¿Cuál está bien escrita?|Mensaje|Mencage|Mencaje|Mensage
1|¿Cuál está bien escrita?|Mezcla|Mescla|Mezsla|Mecsla
3|¿Cuál está bien escrita?|Microscopio|Misroscopio|Misrosopio|Microssopio
1|¿Cuál está bien escrita?|Música|Musisa|Músisa|Múcica
1|¿Cuál está bien escrita?|Obvio|Ovvio|Ovbio|Obbio
2|¿Cuál está bien escrita?|Ojeroso|Ogeroco|Ogeroso|Ojeroco
1|¿Cuál está bien escrita?|Óvalo|Obalo|Ovalo|Óbalo
2|¿Cuál está bien escrita?|Oxígeno|Oxigeno|Oxíjeno|Osígeno
1|¿Cuál está bien escrita?|Pasaje|Pacage|Pacaje|Pasage
3|¿Cuál está bien escrita?|Paréntesis|Paréntecis|Paréntesic|Parentesic
2|¿Cuál está bien escrita?|Pellizco|Pellicco|Peyizco|Pellisco
2|¿Cuál está bien escrita?|Percibir|Percivir|Persivir|Persibir
2|¿Cuál está bien escrita?|Pescado|Pessado|Peccado|Pecsado
2|¿Cuál está bien escrita?|Población|Povlación|Povlacion|Poblasión
3|¿Cuál está bien escrita?|Precaución|Presaución|Precaucion|Precausión
2|¿Cuál está bien escrita?|Prohibir|Prohivir|Proivir|Proibir
2|¿Cuál está bien escrita?|Provincia|Provinsia|Probincia|Probinsia
2|¿Cuál está bien escrita?|Quebrar|Quevrar|Kevrar|Kebrar
3|¿Cuál está bien escrita?|Rascacielos|Rassacielos|Rascasielos|Racacielos
1|¿Cuál está bien escrita?|Razón|Razon|Racón|Rasón
2|¿Cuál está bien escrita?|Recibir|Resibir|Recivir|Resivir
1|¿Cuál está bien escrita?|Revés|Rebéc|Revéc|Rebés
2|¿Cuál está bien escrita?|Sabiduría|Saviduría|Cabiduría|Cabiduria
3|¿Cuál está bien escrita?|Salvavidas|Salbavidas|Salvabidac|Salvabidas
1|¿Cuál está bien escrita?|Selva|Selba|Celba|Celva
2|¿Cuál está bien escrita?|Serrucho|Cerucho|Cerrucho|Serrusho
2|¿Cuál está bien escrita?|Silbido|Silvido|Cilbido|Cilvido
3|¿Cuál está bien escrita?|Sinvergüenza|Sinbergüenza|Sinverguensa|Sinvergüensa
3|¿Cuál está bien escrita?|Sobrevivir|Sobrebivir|Covrevivir|Sovrevivir
2|¿Cuál está bien escrita?|Sollozo|Soyozo|Solloso|Coyozo
2|¿Cuál está bien escrita?|Subrayar|Subrallar|Suvrayar|Cuvrayar
2|¿Cuál está bien escrita?|Sumergir|Sumerjir|Cumergir|Cumerjir
2|¿Cuál está bien escrita?|Suspiro|Sucpiro|Cuspiro|Cucpiro
2|¿Cuál está bien escrita?|Trayecto|Trayesto|Trallesto|Trallecto
1|¿Cuál está bien escrita?|Vacío|Bacío|Vacio|Vasío
2|¿Cuál está bien escrita?|Vagabundo|Vagavundo|Bagavundo|Bagabundo
2|¿Cuál está bien escrita?|Vajilla|Vajiya|Vagilla|Bajilla
2|¿Cuál está bien escrita?|Vehículo|Vehísulo|Behículo|Vehiculo
1|¿Cuál está bien escrita?|Vejez|Veges|Vejes|Bejez
1|¿Cuál está bien escrita?|Veloz|Beloc|Beloz|Velos
1|¿Cuál está bien escrita?|Verbo|Berbo|Vervo|Bervo
2|¿Cuál está bien escrita?|Vértebra|Bértebra|Bertebra|Vértevra
1|¿Cuál está bien escrita?|Viaje|Viage|Biage|Biaje
1|¿Cuál está bien escrita?|Vicio|Visio|Bicio|Bisio
2|¿Cuál está bien escrita?|Vivienda|Vibienda|Bibienda|Bivienda
1|¿Cuál está bien escrita?|Volcán|Volsán|Bolcán|Volsan
1|¿Cuál está bien escrita?|Voz|Bos|Boz|Voc
2|¿Cuál está bien escrita?|Zanahoria|Sanahoria|Canahoria|Sanaoria
2|¿Cuál está bien escrita?|Zapallo|Zapayo|Sapayo|Sapallo
1|¿Cuál está bien escrita?|Zigzag|Cigzag|Zigsag|Sigzag
2|¿Cuál está bien escrita?|Zoológico|Soológico|Zoológiso|Zoologico
1|¿Cuál está bien escrita?|Abrazo|Avrazo|Abraso|Avraco
2|¿Cuál está bien escrita?|Absurdo|Abcurdo|Havsurdo|Avsurdo
3|¿Cuál está bien escrita?|Abundancia|Avundancia|Habundancia|Abundansia
2|¿Cuál está bien escrita?|Acelerar|Haselerar|Aselerar|Hacelerar
2|¿Cuál está bien escrita?|Acierto|Hasierto|Hacierto|Asierto
3|¿Cuál está bien escrita?|Adivinanza|Hadivinansa|Adibinanza|Adivinansa
2|¿Cuál está bien escrita?|Alcohol|Alcool|Halcohol|Alsohol
2|¿Cuál está bien escrita?|Alféizar|Alféicar|Alfeizar|Alféisar
2|¿Cuál está bien escrita?|Almacén|Halmasén|Almasén|Almacen
3|¿Cuál está bien escrita?|Amabilidad|Hamabilidad|Hamavilidad|Amavilidad
3|¿Cuál está bien escrita?|Ambulancia|Hamvulancia|Amvulancia|Ambulansia
2|¿Cuál está bien escrita?|Anzuelo|Hansuelo|Ancuelo|Ansuelo
3|¿Cuál está bien escrita?|Aprovechar|Aprobeshar|Aprobechar|Aproveshar
1|¿Cuál está bien escrita?|Árbol|Arbol|Árvol|Arvol
2|¿Cuál está bien escrita?|Arcoíris|Arsoiris|Arcoíric|Arsoíris
2|¿Cuál está bien escrita?|Arrecife|Arecife|Aresife|Arresife
2|¿Cuál está bien escrita?|Asesino|Acecino|Acesino|Asecino
3|¿Cuál está bien escrita?|Asociación|Asociasión|Hasosiación|Asosiación
2|¿Cuál está bien escrita?|Atención|Atencion|Hatensión|Atensión
2|¿Cuál está bien escrita?|Avaricia|Avarisia|Habaricia|Abaricia
2|¿Cuál está bien escrita?|Avestruz|Avestrus|Abestruz|Havestruz
1|¿Cuál está bien escrita?|Ayuno|Alluno|Hayuno|Halluno
1|¿Cuál está bien escrita?|Azúcar|Hazúsar|Azúsar|Asúcar
2|¿Cuál está bien escrita?|Azulejo|Hazulejo|Asulejo|Aculejo
2|¿Cuál está bien escrita?|Bacteria|Basteria|Vacteria|Vasteria
1|¿Cuál está bien escrita?|Balcón|Balsón|Valcón|Valsón
2|¿Cuál está bien escrita?|Ballesta|Ballecta|Vallesta|Bayesta
2|¿Cuál está bien escrita?|Barbacoa|Barvacoa|Varbacoa|Varbasoa
1|¿Cuál está bien escrita?|Barniz|Varniz|Barnis|Barnic
1|¿Cuál está bien escrita?|Bebida|Bevida|Vevida|Vebida
2|¿Cuál está bien escrita?|Berenjena|Berengena|Verenjena|Verengena
2|¿Cuál está bien escrita?|Bicicleta|Vicisleta|Bisicleta|Vicicleta
2|¿Cuál está bien escrita?|Billetera|Viyetera|Biyetera|Villetera
2|¿Cuál está bien escrita?|Bizcocho|Biscocho|Vizcocho|Vizcosho
1|¿Cuál está bien escrita?|Bocina|Vocina|Bosina|Vosina
2|¿Cuál está bien escrita?|Bohemio|Voemio|Vohemio|Boemio
2|¿Cuál está bien escrita?|Bombero|Vomvero|Bomvero|Vombero
1|¿Cuál está bien escrita?|Bosque|Voske|Vosque|Bocque
2|¿Cuál está bien escrita?|Brazalete|Vrazalete|Brasalete|Vrasalete
2|¿Cuál está bien escrita?|Brújula|Brujula|Vrújula|Vrujula
1|¿Cuál está bien escrita?|Buceo|Vuceo|Vuseo|Buseo
2|¿Cuál está bien escrita?|Burbuja|Vurvuja|Vurbuja|Burvuja
2|¿Cuál está bien escrita?|Cabello|Sabello|Cavello|Cabeyo
2|¿Cuál está bien escrita?|Cacerola|Caserola|Saserola|Sacerola
2|¿Cuál está bien escrita?|Cadáver|Cadaber|Sadáver|Cadáber
2|¿Cuál está bien escrita?|Calcetín|Calsetín|Salcetín|Salsetín
2|¿Cuál está bien escrita?|Calzado|Salzado|Salsado|Calsado
2|¿Cuál está bien escrita?|Cáscara|Cássara|Sáccara|Sáscara
2|¿Cuál está bien escrita?|Cebolla|Ceboya|Cevoya|Cevolla
2|¿Cuál está bien escrita?|Cerebro|Serevro|Cerevro|Serebro
1|¿Cuál está bien escrita?|Cerezo|Sereso|Serezo|Cereso
1|¿Cuál está bien escrita?|Césped|Sesped|Sésped|Cécped
3|¿Cuál está bien escrita?|Chalchalero|Shalchalero|Chalshalero|Salchalero
2|¿Cuál está bien escrita?|Ciclista|Sislista|Cislista|Siclista
2|¿Cuál está bien escrita?|Cigarra|Sigara|Cigara|Sigarra
2|¿Cuál está bien escrita?|Cisterna|Sicterna|Cicterna|Sisterna
2|¿Cuál está bien escrita?|Clavícula|Clabícula|Slavícula|Slabícula
1|¿Cuál está bien escrita?|Cobijo|Sovijo|Covijo|Sobijo
1|¿Cuál está bien escrita?|Cocina|Sosina|Cosina|Socina
1|¿Cuál está bien escrita?|Cohete|Coete|Sohete|Soete
2|¿Cuál está bien escrita?|Colibrí|Solibrí|Solivrí|Colivrí
3|¿Cuál está bien escrita?|Combustible|Comvustivle|Combustivle|Comvustible
2|¿Cuál está bien escrita?|Conserje|Sonserje|Concerje|Concerge
1|¿Cuál está bien escrita?|Convoy|Sonvoy|Convoll|Conboy
3|¿Cuál está bien escrita?|Corrección|Corecsión|Correcsión|Sorrección
3|¿Cuál está bien escrita?|Cosquillas|Soskillas|Sosquillas|Cosquiyas
3|¿Cuál está bien escrita?|Crecimiento|Srecimiento|Cresimiento|Sresimiento
2|¿Cuál está bien escrita?|Cuchillo|Suchillo|Sushillo|Cuchiyo
1|¿Cuál está bien escrita?|Cuervo|Suervo|Suerbo|Cuerbo
1|¿Cuál está bien escrita?|Cumbre|Sunbre|Cumvre|Sumbre
2|¿Cuál está bien escrita?|Descenso|Deccenso|Dessenso|Dessenco
2|¿Cuál está bien escrita?|Desvelo|Decbelo|Desbelo|Decvelo
2|¿Cuál está bien escrita?|Diversión|Divercion|Diverción|Dibersión
2|¿Cuál está bien escrita?|Embajada|Emvajada|Enbajada|Hemvajada
2|¿Cuál está bien escrita?|Embrujo|Enbrujo|Hembrujo|Emvrujo
3|¿Cuál está bien escrita?|Enciclopedia|Ensiclopedia|Encislopedia|Henciclopedia
3|¿Cuál está bien escrita?|Envoltorio|Henvoltorio|Enboltorio|Henboltorio
2|¿Cuál está bien escrita?|Equipaje|Ekipaje|Hequipaje|Equipage
3|¿Cuál está bien escrita?|Escalofrío|Eccalofrío|Hescalofrío|Essalofrío
2|¿Cuál está bien escrita?|Esclavo|Esclabo|Ecclavo|Esslavo
1|¿Cuál está bien escrita?|Escoba|Escova|Essoba|Hescova
2|¿Cuál está bien escrita?|Espejismo|Espejicmo|Ecpejismo|Espegismo
2|¿Cuál está bien escrita?|Estrella|Hestreya|Ectrella|Estreya
3|¿Cuál está bien escrita?|Excelencia|Exselencia|Escelencia|Excelensia
2|¿Cuál está bien escrita?|Excepción|Hexsepción|Excepsión|Exsepción
2|¿Cuál está bien escrita?|Exigencia|Exijencia|Esigensia|Exigensia
3|¿Cuál está bien escrita?|Exposición|Expocición|Exposisión|Ecposición
2|¿Cuál está bien escrita?|Fábrica|Fábrisa|Fabrisa|Fávrica
3|¿Cuál está bien escrita?|Ferrocarril|Ferocarril|Ferrocaril|Ferrosarril
2|¿Cuál está bien escrita?|Frambuesa|Frambueca|Franbuesa|Framvuesa
3|¿Cuál está bien escrita?|Generación|Generasion|Jeneración|Generasión
1|¿Cuál está bien escrita?|Gesto|Jesto|Gecto|Jecto
3|¿Cuál está bien escrita?|Habitación|Habitasión|Havitación|Avitación
1|¿Cuál está bien escrita?|Hazaña|Hacaña|Hasaña|Asaña
2|¿Cuál está bien escrita?|Hechizo|Heshiso|Heshizo|Hechiso
1|¿Cuál está bien escrita?|Hélice|Élice|Hélise|Helise
2|¿Cuál está bien escrita?|Herencia|Herensia|Erensia|Erencia
1|¿Cuál está bien escrita?|Hilván|Ilván|Hilban|Hilbán
2|¿Cuál está bien escrita?|Historia|Ictoria|Istoria|Hictoria
2|¿Cuál está bien escrita?|Holgazán|Olgacán|Holgasán|Holgacán
1|¿Cuál está bien escrita?|Hostil|Hoctil|Ostil|Octil
1|¿Cuál está bien escrita?|Huella|Ueya|Hueya|Uella
2|¿Cuál está bien escrita?|Iglesia|Iglecia|Higlecia|Higlesia
2|¿Cuál está bien escrita?|Impulso|Himpulso|Impulco|Inpulso
2|¿Cuál está bien escrita?|Incendio|Insendio|Hinsendio|Hincendio
3|¿Cuál está bien escrita?|Inclinación|Inclinasión|Hinclinación|Inslinación
1|¿Cuál está bien escrita?|Jabón|Javón|Jabon|Javon
2|¿Cuál está bien escrita?|Lluvioso|Yuvioco|Llubioso|Yuvioso
2|¿Cuál está bien escrita?|Lombriz|Lomvriz|Lombric|Lombris
3|¿Cuál está bien escrita?|Luciérnaga|Lusiérnaga|Lusiernaga|Luciernaga
3|¿Cuál está bien escrita?|Malvavisco|Malvabicco|Malbavisco|Malvabisco
2|¿Cuál está bien escrita?|Mandíbula|Mandivula|Mandívula|Mandibula
2|¿Cuál está bien escrita?|Máscara|Máccara|Mácsara|Mássara
2|¿Cuál está bien escrita?|Mayoría|Mayoria|Malloría|Malloria
3|¿Cuál está bien escrita?|Medianoche|Medianose|Medianoce|Medianoshe
2|¿Cuál está bien escrita?|Mejilla|Megilla|Mejiya|Megiya
2|¿Cuál está bien escrita?|Membrillo|Memvrillo|Menvrillo|Membriyo
2|¿Cuál está bien escrita?|Mezquita|Mesquita|Mecquita|Mezkita
3|¿Cuál está bien escrita?|Murciélago|Mursielago|Murcielago|Mursiélago
1|¿Cuál está bien escrita?|Nácar|Nasar|Nacar|Násar
3|¿Cuál está bien escrita?|Navegación|Navegacion|Nabegación|Navegasión
2|¿Cuál está bien escrita?|Nervioso|Nervioco|Nerbioso|Nerbioco
2|¿Cuál está bien escrita?|Nobleza|Noblesa|Nobleca|Novleza
2|¿Cuál está bien escrita?|Nubarrón|Nubarón|Nuvarón|Nuvarrón
3|¿Cuál está bien escrita?|Obediencia|Ovediensia|Ovediencia|Obediensia
2|¿Cuál está bien escrita?|Objeción|Ovjeción|Objesión|Objecion
1|¿Cuál está bien escrita?|Océano|Oséano|Hoséano|Oceano
2|¿Cuál está bien escrita?|Ofrecer|Ofreser|Hofrecer|Hofreser
1|¿Cuál está bien escrita?|Olvido|Holbido|Olbido|Holvido
2|¿Cuál está bien escrita?|Orquesta|Orkecta|Orquecta|Orkesta
1|¿Cuál está bien escrita?|Oveja|Hoveja|Obeja|Hobeja
2|¿Cuál está bien escrita?|Paisaje|Paicage|Paicaje|Paisage
2|¿Cuál está bien escrita?|Pasajero|Pacajero|Pacagero|Pasagero
2|¿Cuál está bien escrita?|Pesadilla|Pesadiya|Pecadiya|Pecadilla
2|¿Cuál está bien escrita?|Pizarrón|Pisarrón|Picarrón|Pizarron
2|¿Cuál está bien escrita?|Plancha|Planca|Plansha|Plansa
2|¿Cuál está bien escrita?|Polvillo|Polbiyo|Polbillo|Polviyo
2|¿Cuál está bien escrita?|Precisión|Precición|Presisión|Presision
2|¿Cuál está bien escrita?|Presencia|Precensia|Presensia|Precencia
3|¿Cuál está bien escrita?|Prevención|Prevensión|Prebención|Prebensión
2|¿Cuál está bien escrita?|Proyecto|Prollesto|Proyesto|Prollecto
2|¿Cuál está bien escrita?|Quehacer|Queacer|Quehaser|Kehacer
2|¿Cuál está bien escrita?|Reciclaje|Recislaje|Recislage|Resiclaje
2|¿Cuál está bien escrita?|Remolacha|Remolaca|Remolasa|Remolasha
3|¿Cuál está bien escrita?|Reverencia|Reberencia|Reberensia|Reverensia
1|¿Cuál está bien escrita?|Rincón|Rinson|Rinsón|Rincon
3|¿Cuál está bien escrita?|Sacacorchos|Sacasorchos|Cacacorcos|Sasacorchos
2|¿Cuál está bien escrita?|Sargento|Cargento|Carjento|Sarjento
2|¿Cuál está bien escrita?|Selección|Selessión|Selecsión|Selesción
2|¿Cuál está bien escrita?|Semejanza|Cemejanca|Cemejanza|Semejansa
3|¿Cuál está bien escrita?|Servilleta|Serviyeta|Serbiyeta|Serbilleta
1|¿Cuál está bien escrita?|Sierra|Siera|Cierra|Ciera
2|¿Cuál está bien escrita?|Silencio|Cilensio|Silensio|Cilencio
2|¿Cuál está bien escrita?|Sirviente|Sirbiente|Cirbiente|Cirviente
3|¿Cuál está bien escrita?|Sobrevivencia|Sobrevibencia|Sobrebivencia|Sovrevivencia
2|¿Cuál está bien escrita?|Sombrilla|Somvrilla|Comvrilla|Sombriya
2|¿Cuál está bien escrita?|Sorbete|Corvete|Sorvete|Corbete
2|¿Cuál está bien escrita?|Suavidad|Cuavidad|Suabidad|Cuabidad
2|¿Cuál está bien escrita?|Sucesión|Cucesión|Susesión|Cucesion
3|¿Cuál está bien escrita?|Superficie|Cuperfisie|Cuperficie|Superfisie
1|¿Cuál está bien escrita?|Tambor|Tamvor|Tanvor|Tanbor
2|¿Cuál está bien escrita?|Tiburón|Tiburon|Tivurón|Tivuron
2|¿Cuál está bien escrita?|Tobillo|Tovillo|Tobiyo|Toviyo
2|¿Cuál está bien escrita?|Travesía|Trabesía|Trabesia|Travecía
1|¿Cuál está bien escrita?|Trébol|Trebol|Trévol|Trevol
2|¿Cuál está bien escrita?|Universo|Univerco|Uniberso|Uniberco
3|¿Cuál está bien escrita?|Vacaciones|Vasacionec|Bacaciones|Vacasiones
2|¿Cuál está bien escrita?|Vainilla|Vainiya|Bainiya|Bainilla
2|¿Cuál está bien escrita?|Valentía|Valentia|Balentía|Balentia
1|¿Cuál está bien escrita?|Vasija|Basija|Bacija|Vacija
3|¿Cuál está bien escrita?|Vecindario|Vesindario|Besindario|Becindario
2|¿Cuál está bien escrita?|Velocidad|Belocidad|Belosidad|Velosidad
2|¿Cuál está bien escrita?|Vendaval|Bendabal|Bendaval|Vendabal
2|¿Cuál está bien escrita?|Venganza|Vengansa|Benganza|Benganca
2|¿Cuál está bien escrita?|Verruga|Veruga|Berruga|Beruga
2|¿Cuál está bien escrita?|Vestíbulo|Bestíbulo|Vestibulo|Vestívulo
1|¿Cuál está bien escrita?|Víbora|Vívora|Vibora|Bíbora
3|¿Cuál está bien escrita?|Vigilancia|Bijilancia|Bigilancia|Vigilansia
2|¿Cuál está bien escrita?|Violencia|Biolencia|Violensia|Biolensia
3|¿Cuál está bien escrita?|Vocabulario|Bocabulario|Bosabulario|Vocavulario
3|¿Cuál está bien escrita?|Yacimiento|Llasimiento|Llacimiento|Yasimiento
3|¿Cuál está bien escrita?|Zambullida|Zamvullida|Sanbullida|Zambuyida
2|¿Cuál está bien escrita?|Zapatilla|Capatilla|Sapatilla|Zapatiya
2|¿Cuál está bien escrita?|Zumbido|Zumvido|Sumvido|Sumbido
## palabras|Sinónimos y antónimos|🔤
1|¿Cuál es un sinónimo de "rápido"?|Veloz|Lento|Pesado|Tranquilo
1|¿Cuál es un sinónimo de "contento"?|Alegre|Triste|Enojado|Cansado
1|¿Cuál es el antónimo de "grande"?|Pequeño|Enorme|Amplio|Alto
1|¿Cuál es el antónimo de "frío"?|Caliente|Helado|Fresco|Gélido
2|¿Cuál es un sinónimo de "comenzar"?|Iniciar|Terminar|Detener|Pausar
2|¿Cuál es un sinónimo de "hermoso"?|Bello|Feo|Raro|Común
2|¿Cuál es el antónimo de "generoso"?|Tacaño|Dadivoso|Amable|Noble
2|¿Cuál es el antónimo de "valiente"?|Cobarde|Audaz|Osado|Fuerte
2|¿Cuál es un sinónimo de "astuto"?|Pícaro|Torpe|Ingenuo|Lento
2|¿Cuál es el antónimo de "ancho"?|Angosto|Amplio|Extenso|Largo
3|¿Cuál es un sinónimo de "efímero"?|Pasajero|Eterno|Duradero|Firme
3|¿Cuál es un sinónimo de "perspicaz"?|Agudo|Distraído|Torpe|Lento
3|¿Cuál es el antónimo de "prolijo" (ordenado)?|Desprolijo|Cuidadoso|Limpio|Meticuloso
3|¿Cuál es un sinónimo de "ufano"?|Orgulloso|Humilde|Triste|Callado
3|¿Cuál es el antónimo de "escaso"?|Abundante|Poco|Raro|Limitado
2|¿Cuál es un sinónimo de "enojado"?|Enfadado|Calmado|Feliz|Tranquilo
1|¿Cuál es un sinónimo de "feliz"?|Contento|Triste|Enojado|Cansado
1|¿Cuál es un sinónimo de "bonito"?|Lindo|Feo|Sucio|Viejo
1|¿Cuál es el antónimo de "alto"?|Bajo|Grande|Largo|Fuerte
1|¿Cuál es el antónimo de "abrir"?|Cerrar|Empujar|Romper|Mirar
1|¿Cuál es el antónimo de "día"?|Noche|Tarde|Mañana|Sol
1|¿Cuál es un sinónimo de "comenzar"?|Empezar|Terminar|Parar|Dejar
1|¿Cuál es el antónimo de "lleno"?|Vacío|Completo|Grande|Pesado
1|¿Cuál es un sinónimo de "auto"?|Coche|Avión|Barco|Tren
2|¿Cuál es un sinónimo de "diáfano"?|Transparente|Oscuro|Turbio|Pesado
2|¿Cuál es un sinónimo de "obstinado"?|Terco|Flexible|Dócil|Alegre
2|¿Cuál es un sinónimo de "vetusto"?|Antiguo|Nuevo|Moderno|Joven
2|¿Cuál es un sinónimo de "lúgubre"?|Sombrío|Alegre|Luminoso|Festivo
2|¿Cuál es un sinónimo de "intrépido"?|Audaz|Miedoso|Tímido|Indeciso
2|¿Cuál es el antónimo de "honesto"?|Deshonesto|Sincero|Recto|Íntegro
2|¿Cuál es el antónimo de "sumar"?|Restar|Multiplicar|Agregar|Contar
2|¿Cuál es un sinónimo de "hablar"?|Conversar|Callar|Escuchar|Escribir
2|¿Cuál es un sinónimo de "enorme"?|Gigantesco|Diminuto|Mediano|Corto
2|¿Cuál es el antónimo de "ordenado"?|Desordenado|Prolijo|Limpio|Organizado
2|¿Cuál es un sinónimo de "fatigado"?|Cansado|Descansado|Activo|Animado
2|¿Cuál es el antónimo de "antiguo"?|Moderno|Viejo|Arcaico|Remoto
2|¿Cuál es un sinónimo de "anciano"?|Viejo|Joven|Niño|Adolescente
2|¿Cuál es el antónimo de "ganar"?|Perder|Vencer|Obtener|Lograr
2|¿Qué significa "procrastinar"?|Postergar tareas|Trabajar rápido|Planificar|Descansar bien
2|¿Qué significa "ubicuo"?|Que está en todas partes|Que está perdido|Que es único|Que es muy alto
2|¿Qué significa "inefable"?|Que no se puede explicar con palabras|Que no falla|Que es ilegal|Que es feo
2|¿Qué significa "ósculo"?|Beso|Hueso|Ojo|Abrazo
2|¿Qué significa "ígneo"?|De fuego|De agua|De hielo|De tierra
3|¿Cuál es un sinónimo de "pusilánime"?|Cobarde|Valiente|Generoso|Alegre
3|¿Cuál es un sinónimo de "abyecto"?|Despreciable|Admirable|Noble|Justo
3|¿Cuál es el antónimo de "prolífico"?|Improductivo|Fecundo|Fértil|Productivo
3|¿Cuál es un sinónimo de "acérrimo"?|Tenaz|Tibio|Débil|Indiferente
3|¿Cuál es un sinónimo de "exiguo"?|Escaso|Enorme|Abundante|Sobrado
3|¿Cuál es un sinónimo de "baladí"?|Insignificante|Importante|Valioso|Grave
3|¿Cuál es el antónimo de "laxo"?|Estricto|Flojo|Relajado|Suelto
3|¿Qué significa "sempiterno"?|Que dura siempre|Que dura un día|Que es fugaz|Que vuelve
3|¿Qué significa "soslayar"?|Esquivar una dificultad|Enfrentar|Decir la verdad|Iluminar
3|¿Qué significa "dilucidar"?|Aclarar|Oscurecer|Disolver|Olvidar
3|¿Qué significa "conspicuo"?|Ilustre o notable|Escondido|Sospechoso|Pequeño
3|¿Qué significa "elucubrar"?|Elaborar ideas con mucho esfuerzo o fantasía|Dormir mucho|Comer rápido|Llorar
3|¿Qué significa "inopia"?|Pobreza o falta de algo|Abundancia|Alegría|Riqueza
3|¿Qué significa "estar en la inopia"?|Estar distraído o no enterarse|Estar enfermo|Estar de viaje|Estar contento
1|¿Cuál es el antónimo de "subir"?|Bajar|Trepar|Saltar|Escalar
1|¿Cuál es el antónimo de "entrar"?|Salir|Pasar|Llegar|Volver
1|¿Cuál es el antónimo de "rico"?|Pobre|Millonario|Feliz|Grande
1|¿Cuál es el antónimo de "duro"?|Blando|Fuerte|Rígido|Pesado
1|¿Cuál es el antónimo de "limpio"?|Sucio|Brillante|Nuevo|Ordenado
1|¿Cuál es un sinónimo de "mirar"?|Observar|Escuchar|Oler|Tocar
1|¿Cuál es un sinónimo de "casa"?|Hogar|Calle|Plaza|Escuela
1|¿Cuál es un sinónimo de "alegre"?|Contento|Triste|Serio|Aburrido
1|¿Cuál es un sinónimo de "grande"?|Amplio|Chico|Angosto|Bajo
1|¿Cuál es el antónimo de "mucho"?|Poco|Bastante|Demasiado|Todo
2|¿Cuál es un sinónimo de "célebre"?|Famoso|Desconocido|Callado|Raro
2|¿Cuál es un sinónimo de "tenaz"?|Persistente|Débil|Indeciso|Flojo
2|¿Cuál es un sinónimo de "sosegado"?|Tranquilo|Nervioso|Agitado|Ruidoso
2|¿Cuál es un sinónimo de "astuto"?|Sagaz|Ingenuo|Torpe|Lento
2|¿Cuál es un sinónimo de "escueto"?|Breve|Extenso|Detallado|Largo
2|¿Cuál es el antónimo de "ameno"?|Aburrido|Divertido|Agradable|Entretenido
2|¿Cuál es el antónimo de "humilde"?|Soberbio|Modesto|Sencillo|Pobre
2|¿Cuál es el antónimo de "transparente"?|Opaco|Claro|Cristalino|Nítido
2|¿Cuál es el antónimo de "aceptar"?|Rechazar|Admitir|Recibir|Aprobar
2|¿Cuál es el antónimo de "temprano"?|Tarde|Pronto|Antes|Ya
2|¿Cuál es un sinónimo de "bondadoso"?|Generoso|Malvado|Egoísta|Cruel
2|¿Cuál es un sinónimo de "terminar"?|Finalizar|Iniciar|Seguir|Empezar
2|¿Cuál es un sinónimo de "vivienda"?|Morada|Oficina|Fábrica|Ruta
2|¿Qué significa "melancolía"?|Tristeza vaga y profunda|Alegría intensa|Enojo repentino|Miedo
2|¿Qué significa "efervescente"?|Que libera burbujas|Que está congelado|Que es muy pesado|Que es pegajoso
2|¿Qué significa "nostalgia"?|Tristeza por recordar algo pasado|Miedo al futuro|Alegría por algo nuevo|Ganas de viajar
2|¿Qué significa "omnívoro"?|Que come de todo|Que solo come carne|Que solo come plantas|Que no come
2|¿Qué significa "herbívoro"?|Que come plantas|Que come carne|Que come insectos|Que come de todo
2|¿Qué significa "polígloto"?|Que habla varios idiomas|Que viaja mucho|Que tiene muchos amigos|Que escribe libros
2|¿Qué significa "insomnio"?|Dificultad para dormir|Dormir mucho|Soñar despierto|Roncar
3|¿Cuál es un sinónimo de "inexorable"?|Implacable|Flexible|Dudoso|Temporal
3|¿Cuál es un sinónimo de "ecuánime"?|Imparcial|Injusto|Exaltado|Ambicioso
3|¿Cuál es un sinónimo de "procaz"?|Desvergonzado|Prudente|Recatado|Tímido
3|¿Cuál es un sinónimo de "fútil"?|Trivial|Importante|Esencial|Útil
3|¿Cuál es un sinónimo de "incólume"?|Ileso|Herido|Roto|Gastado
3|¿Cuál es un sinónimo de "pertinaz"?|Obstinado|Breve|Variable|Flexible
3|¿Cuál es el antónimo de "magnánimo"?|Mezquino|Generoso|Noble|Grande
3|¿Cuál es el antónimo de "locuaz"?|Callado|Hablador|Elocuente|Charlatán
3|¿Qué significa "inocuo"?|Que no hace daño|Que es inocente|Que es ruidoso|Que es oscuro
3|¿Qué significa "taciturno"?|Callado y triste|Muy alegre|Madrugador|Hablador
3|¿Qué significa "verosímil"?|Creíble|Falso|Verdoso|Lejano
3|¿Qué significa "inane"?|Vacío, sin importancia|Lleno de vida|Enorme|Peligroso
3|¿Qué significa "denuesto"?|Insulto o injuria|Elogio|Regalo|Deuda
## cultura|Cultura general|⭐
1|¿Cuántos días tiene un año bisiesto?|366|365|364|360
1|¿Cuántos minutos tiene una hora?|60|100|30|90
1|¿Cuántos lados tiene un hexágono?|6|5|7|8
1|¿Cuántos lados tiene un triángulo?|3|4|5|6
2|¿Cuántos lados tiene un octógono?|8|6|10|12
2|¿Cuántos días tiene febrero en un año que no es bisiesto?|28|29|30|31
2|¿Cuántas semanas tiene un año?|52|48|50|56
2|¿Qué idioma tiene más hablantes nativos en el mundo?|Chino mandarín|Inglés|Español|Hindi
2|¿Cuántos jugadores hay en una partida de ajedrez?|2|4|1|3
2|¿Cuántas piezas tiene cada jugador al empezar en ajedrez?|16|12|8|20
2|¿Qué pieza de ajedrez se mueve en forma de "L"?|El caballo|El alfil|La torre|La dama
2|¿Cuántas cartas tiene un mazo español completo (sin comodines)?|48|40|52|50
3|¿Cuántas cartas se usan para jugar al truco?|40|48|52|36
2|¿Cuál es la moneda de la Unión Europea?|Euro|Libra|Franco|Marco
2|¿Cuántos años tiene un siglo?|100|10|1.000|50
2|¿Cuántos años tiene una década?|10|100|5|20
3|¿Cuántos años tiene un milenio?|1.000|100|10.000|500
2|¿Qué color se forma al mezclar azul y amarillo?|Verde|Violeta|Naranja|Marrón
2|¿Qué color se forma al mezclar rojo y azul?|Violeta|Verde|Naranja|Marrón
3|¿Cuál es el número que sigue en: 2, 4, 8, 16...?|32|24|20|30
3|¿Cuál es el número que sigue en: 1, 1, 2, 3, 5, 8...?|13|11|10|16
1|¿Cuántos días tiene una semana?|7|5|6|8
1|¿Cuántos meses tiene un año?|12|10|11|13
1|¿Qué mes tiene menos días?|Febrero|Abril|Junio|Noviembre
1|¿Qué día se celebra la Navidad?|25 de diciembre|24 de noviembre|1 de enero|6 de enero
1|¿Qué se festeja el 1 de mayo?|El Día del Trabajador|El Día de la Madre|La Independencia|El Día del Niño
1|¿Cuántas horas tiene un día?|24|12|20|48
1|¿Qué estación del año empieza en diciembre en Argentina?|Verano|Invierno|Otoño|Primavera
1|¿Qué día es el Día de la Primavera en Argentina?|21 de septiembre|21 de marzo|21 de junio|21 de diciembre
1|¿De qué color es el semáforo para frenar?|Rojo|Verde|Amarillo|Azul
1|¿Qué señal tiene forma octogonal en la calle?|Pare|Ceda el paso|Prohibido estacionar|Curva
2|¿Qué maravilla del mundo moderno está en Perú?|Machu Picchu|Chichén Itzá|Petra|El Coliseo
2|¿Qué maravilla del mundo moderno está en México?|Chichén Itzá|Machu Picchu|Cristo Redentor|Taj Mahal
2|¿Qué estatua gigante mira a Río de Janeiro?|El Cristo Redentor|La Estatua de la Libertad|El Coloso|El Cristo de los Andes
2|¿En qué ciudad está el Coliseo?|Roma|Atenas|Estambul|Milán
2|¿En qué ciudad está la Torre Eiffel?|París|Londres|Bruselas|Lyon
2|¿En qué ciudad está el Big Ben?|Londres|Dublín|Edimburgo|París
2|¿En qué ciudad está la Sagrada Familia?|Barcelona|Madrid|Valencia|Sevilla
2|¿En qué país está la torre inclinada de Pisa?|Italia|Grecia|Francia|España
2|¿Qué ciudad antigua jordana está tallada en roca rosada?|Petra|Palmira|Babilonia|Cartago
2|¿Qué es la ONU?|La Organización de las Naciones Unidas|Una empresa|Un club de fútbol|Un banco
2|¿Dónde está la sede principal de la ONU?|Nueva York|Ginebra|París|Bruselas
2|¿Qué organización internacional se ocupa de la salud?|OMS|UNESCO|FIFA|OTAN
2|¿Qué idioma es el más hablado como lengua materna en el mundo?|Chino mandarín|Inglés|Español|Hindi
2|¿En cuántos países es el español idioma oficial, aproximadamente?|20|5|10|40
2|¿Qué religión tiene como libro sagrado el Corán?|El islam|El judaísmo|El cristianismo|El budismo
2|¿Qué religión tiene como libro sagrado la Torá?|El judaísmo|El islam|El hinduismo|El budismo
2|¿Dónde vive el papa?|En el Vaticano|En Roma fuera del Vaticano|En Asís|En Jerusalén
2|¿Qué papa argentino fue elegido en 2013?|Francisco|Benedicto XVI|Juan Pablo II|León XIV
2|¿Qué número representa una docena?|12|10|6|20
2|¿Qué significa "a. C." en las fechas?|Antes de Cristo|Año común|Antiguo calendario|Antes del calendario
2|¿Qué animal representa el año 2024 en el horóscopo chino?|El dragón|El tigre|El caballo|La serpiente
2|¿Cuántos signos tiene el zodíaco occidental?|12|10|7|13
3|¿Cuántos países forman la Unión Europea en 2025?|27|28|25|30
3|¿Qué país dejó la Unión Europea en 2020?|Reino Unido|Noruega|Suiza|Irlanda
3|¿Qué ciudad es sede del Parlamento Europeo junto a Bruselas?|Estrasburgo|Luxemburgo|Ginebra|Viena
3|¿Qué premio se entrega en Oslo?|El Nobel de la Paz|El Nobel de Literatura|El Pulitzer|El Príncipe de Asturias
3|¿Qué premio literario es el más importante en lengua española?|El Premio Cervantes|El Pulitzer|El Goncourt|El Booker
3|¿Qué celebración judía dura ocho días y usa un candelabro?|Janucá|Pésaj|Yom Kipur|Purim
3|¿Qué mes es sagrado para los musulmanes por el ayuno?|Ramadán|Muharram|Shawwal|Rajab
3|¿Qué fiesta hindú es conocida como el festival de las luces?|Diwali|Holi|Navratri|Pongal
3|¿Qué fiesta hindú es famosa por arrojar polvos de colores?|Holi|Diwali|Ganesh Chaturthi|Onam
3|¿Qué sistema de escritura usan los japoneses además de los kanji?|Hiragana y katakana|Hangul|Cirílico|Devanagari
3|¿Qué alfabeto usa el idioma ruso?|Cirílico|Latino|Griego|Árabe
3|¿Qué alfabeto usa el idioma coreano?|Hangul|Kanji|Cirílico|Devanagari
3|¿Qué significa la sigla UNESCO en esencia?|Organización de la ONU para la Educación, la Ciencia y la Cultura|Unión de Escuelas|Fondo para la Infancia|Banco Mundial
3|¿Qué fondo de la ONU se ocupa de la infancia?|UNICEF|UNESCO|FAO|ACNUR
3|¿Qué organización de la ONU se ocupa de la alimentación y la agricultura?|FAO|OMS|OIT|UNICEF
3|¿Cuál es la carta más alta del truco?|El ancho de espadas|El ancho de bastos|El siete de espadas|El siete de oros
1|¿Qué se celebra el 31 de diciembre a la noche?|Año Nuevo|Navidad|Reyes|Carnaval
1|¿Qué día llegan los Reyes Magos?|6 de enero|25 de diciembre|1 de enero|31 de diciembre
1|¿Cuántos Reyes Magos hay según la tradición?|3|2|4|12
1|¿Qué se busca en Pascua en muchos países?|Huevos de chocolate|Calabazas|Regalos de Reyes|Árboles
1|¿Qué fiesta se celebra con disfraces y calabazas el 31 de octubre?|Halloween|Carnaval|Navidad|Pascua
1|¿Cuántos segundos tiene un minuto?|60|100|30|50
1|¿Qué instrumento se usa para medir el tiempo de una carrera?|Cronómetro|Termómetro|Balanza|Brújula
1|¿Qué figura geométrica tiene tres lados?|Triángulo|Cuadrado|Pentágono|Círculo
2|¿Qué es un palíndromo?|Una palabra o frase que se lee igual al revés|Un tipo de poema|Un instrumento|Una figura geométrica
2|¿Qué es un anagrama?|Una palabra formada con las letras de otra|Una palabra que se lee igual al revés|Una palabra que imita un sonido|Una palabra con significado opuesto
2|¿Qué bandera tiene una hoja de arce roja?|Canadá|Japón|Suiza|Perú
2|¿Qué bandera tiene un círculo rojo sobre fondo blanco?|Japón|Bangladés|Corea del Sur|China
2|¿Qué colores tiene la bandera de Italia?|Verde, blanco y rojo|Azul, blanco y rojo|Verde, amarillo y rojo|Negro, rojo y amarillo
2|¿Qué colores tiene la bandera de Alemania?|Negro, rojo y amarillo|Rojo, blanco y negro|Azul, blanco y rojo|Verde, blanco y negro
2|¿Qué país tiene una bandera con una cruz blanca sobre fondo rojo, cuadrada?|Suiza|Dinamarca|Inglaterra|Suecia
2|¿Qué colores tiene la bandera de Brasil?|Verde, amarillo, azul y blanco|Verde y blanco|Rojo y amarillo|Azul y blanco
2|¿Qué colores tiene la bandera de Uruguay?|Blanco y celeste con un sol|Rojo y blanco|Verde y blanco|Celeste y amarillo
2|¿Qué moneda usa el Reino Unido?|Libra esterlina|Euro|Dólar|Corona
2|¿En qué ciudad está la Estatua de la Libertad?|Nueva York|Washington|Boston|Filadelfia
2|¿En qué ciudad está la Ópera con techos en forma de velas?|Sídney|Melbourne|Auckland|Ciudad del Cabo
2|¿Qué maravilla del mundo es una muralla de miles de kilómetros?|La Gran Muralla China|El Muro de Adriano|La muralla de Ávila|La muralla de Jericó
2|¿Qué ciudad italiana tiene canales en vez de calles?|Venecia|Florencia|Nápoles|Génova
2|¿Qué deporte tradicional japonés enfrenta a luchadores grandes en un círculo?|Sumo|Karate|Judo|Kendo
2|¿Qué arte japonés consiste en doblar papel?|Origami|Ikebana|Haiku|Bonsái
2|¿Qué arte japonés cultiva árboles en miniatura?|Bonsái|Origami|Ikebana|Kabuki
3|¿Qué arte japonés es la composición floral?|Ikebana|Bonsái|Origami|Kintsugi
3|¿Qué técnica japonesa repara cerámica rota con oro?|Kintsugi|Origami|Sumi-e|Raku
3|¿Qué es un haiku?|Un poema japonés breve de tres versos|Una danza|Un plato|Un templo
3|¿Qué es la sinestesia?|Percibir un sentido con otro, como ver colores en sonidos|Un tipo de anestesia|Una enfermedad de la piel|Una figura geométrica
3|¿Qué filósofo griego fue maestro de Platón?|Sócrates|Aristóteles|Pitágoras|Heráclito
3|¿Qué filósofo griego fue maestro de Alejandro Magno?|Aristóteles|Platón|Sócrates|Diógenes
3|¿Qué filósofo francés dijo "Pienso, luego existo"?|René Descartes|Voltaire|Rousseau|Pascal
3|¿Qué filósofo chino es autor de las Analectas?|Confucio|Lao-Tse|Sun Tzu|Mencio
3|¿Qué libro de estrategia militar escribió Sun Tzu?|El arte de la guerra|El príncipe|Leviatán|La república
3|¿Quién escribió El príncipe, sobre el poder político?|Nicolás Maquiavelo|Tomás Moro|Erasmo|Hobbes
3|¿Qué filósofo escribió La república?|Platón|Aristóteles|Cicerón|Séneca
3|¿Qué emperador romano escribió las Meditaciones?|Marco Aurelio|Nerón|Augusto|Trajano
3|¿En qué ciudad está la Alhambra?|Granada|Sevilla|Córdoba|Toledo
3|¿En qué ciudad está la Mezquita-Catedral más famosa de España?|Córdoba|Granada|Sevilla|Valencia
## espectaculos
1|¿Qué artista circense camina sobre una cuerda floja?|El equilibrista|El malabarista|El payaso|El domador
1|¿Cómo se llama el que hace reír en el circo con nariz roja?|Payaso|Trapecista|Mago|Acróbata
1|¿Qué hace un ventrílocuo?|Habla sin mover los labios con un muñeco|Traga fuego|Lanza cuchillos|Adivina el futuro
1|¿Dónde se representa una obra de teatro?|En un escenario|En un estadio|En una pista de hielo|En un ring
1|¿Qué baile argentino se baila en pareja abrazados?|Tango|Malambo|Chacarera|Cumbia
1|¿Qué es un musical?|Una obra donde se canta y se baila|Un concierto de orquesta sola|Una obra sin palabras|Un desfile
1|¿Cómo se llama el que hace trucos de magia?|Mago|Bufón|Mimo|Payaso
1|¿Qué artista actúa sin hablar y con la cara pintada de blanco?|El mimo|El payaso|El mago|El tenor
1|¿Qué es una función de títeres?|Un espectáculo con muñecos|Un show de fuegos artificiales|Una carrera de autos|Un recital de rock
1|¿Qué se aplaude al final de una función?|La actuación de los artistas|El estreno de la temporada|El ensayo general|El cambio de escenografía
1|¿Qué famoso circo canadiense no usa animales?|Cirque du Soleil|Circo Rodas|Barnum|Circo de Moscú
2|¿Qué teatro de Buenos Aires es uno de los más famosos del mundo por su acústica?|Teatro Colón|Teatro Cervantes|Teatro Maipo|Teatro San Martín
2|¿En qué avenida porteña se concentran los teatros de revista y comedia?|Avenida Corrientes|Avenida de Mayo|Avenida Santa Fe|Avenida Rivadavia
2|¿Qué es una ópera?|Una obra de teatro cantada|Un baile folclórico|Una película muda|Un monólogo
2|¿Qué es el ballet?|Una danza clásica con música|Un deporte de pelota|Un tipo de ópera hablada|Un show de magia
2|¿Qué zapatillas usan las bailarinas clásicas para pararse en la punta?|Zapatillas de punta|Botas|Zuecos|Alpargatas
2|¿Qué es un monólogo?|Una actuación de una sola persona hablando|Un baile de a dos|Un coro|Una obra sin actores
2|¿Qué distrito de Nueva York es famoso por sus teatros musicales?|Broadway|Wall Street|Harlem|Brooklyn
2|¿En qué ciudad está el famoso barrio teatral West End?|Londres|París|Dublín|Madrid
2|¿Qué mago famoso escapaba de cadenas y tanques de agua?|Harry Houdini|David Copperfield|Merlín|Tamariz
2|¿Qué mago hizo "desaparecer" la Estatua de la Libertad en televisión?|David Copperfield|Harry Houdini|René Lavand|David Blaine
2|¿Qué mago argentino era famoso por hacer magia con una sola mano?|René Lavand|Fu Manchú|Tusam|Houdini
2|¿Cómo se llama el traje ajustado que usan los acróbatas?|Malla|Toga|Poncho|Sotana
2|¿Qué es el carnaval de Gualeguaychú?|Un desfile de comparsas en Entre Ríos|Un festival de jazz|Un torneo de ajedrez|Una feria del libro
2|¿Qué ciudad brasileña es famosa por su carnaval con escuelas de samba?|Río de Janeiro|Brasilia|Curitiba|Manaos
2|¿En qué ciudad cordobesa se realiza el Festival Nacional de Folclore?|Cosquín|Villa María|Jesús María|Carlos Paz
2|¿Qué festival de Jesús María combina folclore y jineteada?|Festival de Doma y Folclore|Festival de Cosquín|Vendimia|Fiesta del Sol
2|¿Qué fiesta de Mendoza celebra la cosecha de uva?|La Vendimia|La Fiesta del Poncho|Oktoberfest|La Fiesta del Mar
2|¿Qué personaje de títeres argentino creó Javier Villafañe?|Maese Trotamundos|Topo Gigio|Manuelita|Piñón Fijo
2|¿Qué programa argentino conducido por Marcelo Tinelli comenzó en 1990?|VideoMatch|Sábados de la bondad|Tato de América|Polémica en el bar
2|¿Qué conductora argentina es famosa por sus almuerzos televisivos?|Mirtha Legrand|Susana Giménez|Moria Casán|Mariana Fabbiani
2|¿Qué es un stand-up?|Humor contado por una persona parada frente al público|Una obra de títeres|Un baile urbano|Un concierto sinfónico
3|¿Qué compositor escribió el ballet El lago de los cisnes?|Chaikovski|Mozart|Verdi|Stravinski
3|¿Qué compositor escribió la ópera La traviata?|Giuseppe Verdi|Giacomo Puccini|Mozart|Richard Wagner
3|¿Qué compositor escribió la ópera Carmen?|Georges Bizet|Verdi|Puccini|Rossini
3|¿Qué compositor escribió la ópera Madama Butterfly?|Giacomo Puccini|Verdi|Wagner|Bizet
3|¿Quién escribió El barbero de Sevilla en versión ópera?|Gioachino Rossini|Mozart|Verdi|Donizetti
3|¿Qué bailarín argentino fue primera figura del American Ballet Theatre?|Julio Bocca|Maximiliano Guerra|Jorge Donn|Iñaki Urlezaga
3|¿Qué teatro de Milán es famoso por la ópera?|La Scala|La Fenice|El Liceo|El Bolshói
3|¿En qué ciudad está el Teatro Bolshói?|Moscú|San Petersburgo|Viena|Praga
3|¿En qué año se inauguró el actual Teatro Colón?|1908|1857|1936|1880
3|¿Qué dramaturgo escribió Romeo y Julieta?|William Shakespeare|Lope de Vega|Molière|Calderón de la Barca
3|¿Qué dramaturgo francés escribió El avaro y Tartufo?|Molière|Racine|Voltaire|Victor Hugo
3|¿Qué dramaturgo uruguayo-argentino escribió M'hijo el dotor?|Florencio Sánchez|Armando Discépolo|Roberto Arlt|Gregorio de Laferrère
3|¿Qué obra de Samuel Beckett trata de dos personajes que esperan a alguien que nunca llega?|Esperando a Godot|La cantante calva|Rinoceronte|Final de partida
3|¿Qué musical de Andrew Lloyd Webber trata sobre Eva Perón?|Evita|Cats|El fantasma de la ópera|Jesucristo Superstar
3|¿Qué musical transcurre en una ópera de París con un personaje enmascarado?|El fantasma de la ópera|Los miserables|Cats|Chicago
3|¿Qué musical tiene gatos como personajes?|Cats|El rey león|Mamma Mia|Hair
1|¿Qué artista del circo se balancea en barras colgadas muy alto?|El trapecista|El payaso|El mago|El domador
1|¿Qué hace un malabarista?|Lanza y atrapa objetos sin que caigan|Doma leones|Canta ópera|Hace mímica
1|¿Qué se usa para tapar el escenario antes de una función?|El telón|La alfombra|El atril|El reflector
1|¿Cómo se llama el lugar donde se sienta el público en un teatro?|La platea|El escenario|El camarín|La tramoya
1|¿Dónde se cambian de ropa los actores?|En el camarín|En la platea|En el pullman|En la boletería
1|¿Qué se compra para entrar a un espectáculo?|Una entrada|Un pasaporte|Un abono de colectivo|Un recibo de luz
1|¿Qué espectáculo tiene fuegos de colores en el cielo?|Fuegos artificiales|Desfile|Musical|Monólogo
1|¿Cómo se llama al baile tradicional de Andalucía con palmas y zapateo?|Flamenco|Tango|Samba|Vals
1|¿Qué baile brasileño es típico del carnaval?|Samba|Cumbia|Cueca|Tango
1|¿Qué baile folclórico argentino tiene zapateo y es típico de los gauchos?|Malambo|Tango|Cuarteto|Vals
2|¿Qué es la "función de gala"?|Una función especial y elegante|Una función gratis|Un ensayo|Una función para chicos
2|¿Qué es un ensayo general?|La última prueba antes del estreno|La primera lectura|Una crítica|Una función a beneficio
2|¿Qué significa "estreno"?|La primera función|La última función|Una función cancelada|Un ensayo
2|¿Qué deseo de buena suerte se dice entre actores en vez de "suerte"?|"Mucha mierda"|"Buen viaje"|"Salud"|"A comer"
2|¿Qué color se evita tradicionalmente en el escenario por superstición en el teatro hispano?|Amarillo|Azul|Rojo|Verde
2|¿Qué es el "apuntador" en el teatro clásico?|Quien sopla el texto a los actores|El que vende entradas|El que maneja luces|El director
2|¿Qué es una comparsa?|Un grupo que desfila y baila en carnaval|Un tipo de ópera|Un instrumento|Un payaso
2|¿Qué son las murgas?|Agrupaciones de carnaval que cantan y bailan|Bandas de rock|Orquestas sinfónicas|Compañías de ballet
2|¿Qué teatro de Buenos Aires es la sede del Teatro Nacional?|Teatro Nacional Cervantes|Teatro Colón|Teatro Opera|Teatro Gran Rex
2|¿Qué teatro de La Plata es uno de los centros culturales más grandes del país?|Teatro Argentino|Teatro Coliseo|Teatro del Lago|Teatro Libertador
2|¿Qué personaje de la comedia italiana viste un traje de rombos de colores?|Arlequín|Pierrot|Polichinela|Pantalone
2|¿Qué es un espectáculo de "variedades"?|Un show con números distintos: humor, música, magia|Un solo concierto|Una ópera completa|Un desfile militar
2|¿Qué personaje cómico porteño del cine y TV interpretó Alberto Olmedo?|El Manosanta y Rucucu, entre otros|Mafalda|Clemente|Isidoro Cañones
2|¿Qué humorista argentino hacía monólogos políticos con peluca y anteojos?|Tato Bores|Pepe Biondi|Alberto Olmedo|Jorge Porcel
2|¿Qué conductora argentina dice "Hola, Susana, te estamos llamando"?|Susana Giménez|Mirtha Legrand|Moria Casán|Graciela Alfano
2|¿Qué conductor argentino condujo el programa "Feliz domingo"?|Silvio Soldán|Marcelo Tinelli|Guido Kaczka|Juan Alberto Badía
2|¿Qué tipo de espectáculo es la "revista porteña"?|Show de humor, música y vedettes|Un noticiero|Una misa|Un desfile de moda
3|¿Qué famoso festival escocés de artes escénicas se hace en agosto?|El Fringe de Edimburgo|Glastonbury|Coachella|Salzburgo
3|¿Qué ciudad austríaca tiene un festival de música clásica famoso por Mozart?|Salzburgo|Viena|Graz|Linz
3|¿Qué ballet de Chaikovski se representa mucho en Navidad?|El cascanueces|La bella durmiente|Giselle|Coppélia
3|¿Qué compositor ruso escribió La consagración de la primavera?|Ígor Stravinski|Prokófiev|Shostakóvich|Rajmáninov
3|¿Qué compositor escribió el ballet Romeo y Julieta en el siglo XX?|Serguéi Prokófiev|Chaikovski|Stravinski|Ravel
3|¿Qué ópera de Mozart incluye al personaje de Papageno?|La flauta mágica|Don Giovanni|Las bodas de Fígaro|Così fan tutte
3|¿Qué compositor escribió El anillo del nibelungo?|Richard Wagner|Verdi|Mahler|Strauss
3|¿Qué ópera de Verdi transcurre en el antiguo Egipto?|Aida|Rigoletto|Otello|Nabucco
3|¿Qué ópera de Puccini transcurre entre artistas pobres de París?|La bohème|Tosca|Turandot|Manon Lescaut
3|¿Qué tenor italiano popularizó "Nessun dorma" en el Mundial 1990?|Luciano Pavarotti|Plácido Domingo|José Carreras|Andrea Bocelli
3|¿Qué tres tenores cantaron juntos en 1990?|Pavarotti, Domingo y Carreras|Pavarotti, Bocelli y Caruso|Domingo, Kraus y Caruso|Carreras, Villazón y Flórez
3|¿Qué bailarín argentino fue figura del Ballet del Siglo XX de Béjart?|Jorge Donn|Julio Bocca|Maximiliano Guerra|Hernán Cornejo
3|¿Qué bailarina argentina fue primera bailarina del American Ballet Theatre durante décadas?|Paloma Herrera|Olga Ferri|Eleonora Cassano|Marianela Núñez
3|¿Qué bailarina argentina es primera figura del Royal Ballet de Londres?|Marianela Núñez|Paloma Herrera|Ludmila Pagliero|Olga Ferri
3|¿Qué obra de teatro argentina de Griselda Gambaro trata sobre la represión?|El campo|Esperando la carroza|Made in Lanús|La nona
3|¿Qué autor escribió La nona, sobre una abuela que come sin parar?|Roberto Cossa|Griselda Gambaro|Osvaldo Dragún|Jacobo Langsner
3|¿Qué autor uruguayo escribió Esperando la carroza, luego llevada al cine?|Jacobo Langsner|Roberto Cossa|Florencio Sánchez|Mario Benedetti
3|¿Qué ciclo teatral de 1981 resistió a la dictadura argentina?|Teatro Abierto|Teatro Libre|Teatro de la Ribera|Teatro Popular
3|¿Qué dramaturgo noruego escribió Casa de muñecas?|Henrik Ibsen|August Strindberg|Chéjov|Bernard Shaw
3|¿Qué dramaturgo ruso escribió La gaviota y El jardín de los cerezos?|Antón Chéjov|Gógol|Tolstói|Gorki
3|¿Qué dramaturgo español escribió La casa de Bernarda Alba?|Federico García Lorca|Valle-Inclán|Buero Vallejo|Lope de Vega
3|¿Qué obra de Calderón de la Barca dice que "los sueños, sueños son"?|La vida es sueño|El alcalde de Zalamea|Fuenteovejuna|El burlador de Sevilla
## curiosos
1|¿De qué color es la sangre de un pulpo?|Azul|Roja|Verde|Transparente
1|¿Qué animal duerme parado?|El caballo|El perro|El gato|El cerdo
1|¿Qué fruta flota en el agua por tener mucho aire?|La manzana|La banana|La uva|La palta
1|¿Cuál es el único mamífero que puede volar?|El murciélago|La ardilla voladora|El colibrí|El pingüino
1|¿Qué animal tiene las huellas digitales más parecidas a las humanas?|El koala|El perro|El gato|El caballo
1|¿Cuántos dientes tiene un adulto con todas las muelas?|32|28|30|36
1|¿Qué animal puede dormir con un ojo abierto?|El delfín|El elefante|La vaca|La oveja
2|¿Qué alimento nunca se echa a perder si está bien guardado?|La miel|El pan|La leche|El queso fresco
2|¿Qué sentido está más ligado a los recuerdos?|El olfato|El tacto|La vista|El oído
2|¿Qué animal tiene el ojo más grande que su cerebro?|El avestruz|El caballo|La lechuza|El búho real
2|¿Cuánto tarda la luz del Sol en llegar a la Tierra?|Unos 8 minutos|Un segundo|Una hora|Un día
2|¿Qué planeta tiene un día más largo que su año?|Venus|Mercurio|Marte|Júpiter
2|¿Cuál es la letra que más se usa en español?|E|A|O|S
2|¿Qué animal es capaz de regenerar un brazo perdido?|La estrella de mar|El pulpo|El cangrejo|La medusa
2|¿Qué animal no puede saltar?|El elefante|El caballo|El perro|El cerdo
2|¿Cuántos huesos tiene un bebé al nacer, aproximadamente?|Unos 300|206|150|500
2|¿Qué sustancia del cuerpo humano es la más dura?|El esmalte dental|El hueso del fémur|La uña|El cartílago
2|¿Qué animal puede vivir sin cabeza durante días?|La cucaracha|La lombriz|La araña|La hormiga
2|¿Cuántas veces late el corazón por minuto en reposo, aproximadamente?|Entre 60 y 100|Entre 10 y 20|Entre 150 y 200|Entre 200 y 300
2|¿Cuál es el país con más husos horarios, contando sus territorios?|Francia|Rusia|Estados Unidos|China
2|¿Cuál es el único continente sin hormigas nativas?|La Antártida|Oceanía|Europa|Asia
2|¿Qué fruta es en realidad una baya, según la botánica?|La banana|La frutilla|La cereza|La manzana
2|¿Qué fruta NO es botánicamente una baya aunque lo diga su nombre en inglés?|La frutilla|La uva|El tomate|La banana
2|¿Qué animal tiene rayas también en la piel, no solo en el pelo?|El tigre|La cebra|El leopardo|El guepardo
2|¿Qué parte del cuerpo humano no tiene irrigación de sangre?|La córnea|La lengua|El labio|La oreja
2|¿Cuánto mide aproximadamente la lengua de una jirafa?|Unos 50 cm|5 cm|2 metros|1 cm
2|¿Qué ave puede volar hacia atrás?|El colibrí|El águila|La paloma|El loro
2|¿Cuántos ojos tiene una abeja?|5|2|4|8
2|¿Qué animal es el más rápido en tierra?|El guepardo|El león|El antílope|El caballo
3|¿Qué es más largo, el día en la Tierra o un día en Marte?|Un día en Marte, por unos 40 minutos|El día en la Tierra|Son exactamente iguales|Un día en Marte dura una semana
3|¿Qué porcentaje del cerebro usamos, según la ciencia?|Prácticamente todo|Solo el 10 %|El 50 %|El 25 %
3|¿Cuántos litros de saliva produce una persona por día, aproximadamente?|Entre 1 y 1,5 litros|10 litros|Medio vaso|5 litros
3|¿Qué metal es líquido a temperatura ambiente?|Mercurio|Plomo|Estaño|Aluminio
3|¿Qué animal tiene tres párpados?|El camello|La jirafa|El perro|El mono
3|¿Cuántos años puede vivir una tortuga gigante de Galápagos?|Más de 100|Unos 20|Unos 40|Unos 10
3|¿Qué ciudad tiene más puentes que Venecia?|Hamburgo|París|Roma|Madrid
3|¿Qué tipo de animal es la orca?|Un delfín|Una ballena barbada|Un tiburón|Una foca
3|¿Qué animal es el pariente vivo más cercano del elefante?|El damán|El rinoceronte|El hipopótamo|La morsa
3|¿En qué país hay más lagos que en todo el resto del mundo junto?|Canadá|Finlandia|Rusia|Suecia
3|¿Cuál es el desierto más grande del mundo?|La Antártida|El Sahara|El Gobi|Atacama
3|¿Qué animal tiene el embarazo más largo?|El elefante|La ballena azul|La jirafa|El rinoceronte
3|¿Cuánto dura aproximadamente el embarazo de una elefanta?|22 meses|9 meses|12 meses|36 meses
3|¿Qué palabra en español contiene las cinco vocales una sola vez?|Murciélago|Ventana|Elefante|Mariposa
3|¿Qué tiene de curioso la palabra "reconocer"?|Se lee igual al derecho y al revés|No tiene vocales|Tiene todas las vocales|Es la palabra más larga
3|¿Qué parte del cuerpo humano tiene más huesos?|Las manos y los pies|La columna|El cráneo|El tórax
3|¿Cuántos huesos tiene una mano humana?|27|12|20|35
1|¿Cuántas alas tiene una mosca?|2|4|6|0
1|¿Qué animal tiene la lengua azul o violeta?|La jirafa|El perro|El gato|El caballo
1|¿Qué fruta tiene las semillas por fuera?|La frutilla|La sandía|El kiwi|La naranja
1|¿Cuántas patas tiene un pulpo?|8|6|10|12
1|¿Qué animal duerme colgado cabeza abajo?|El murciélago|El búho|El mono|El koala
1|¿Qué ave tiene el pico más grande en relación con su cuerpo?|El tucán|El loro|El pelícano|La gaviota
1|¿Qué animal puede girar la cabeza unos 270 grados?|El búho|El gato|La jirafa|El perro
1|¿Cuántos colores tiene el arcoíris según la tradición?|7|5|6|9
1|¿De qué color es la piel de un oso polar debajo del pelo?|Negra|Blanca|Rosada|Gris
1|¿Qué animal tiene rayas blancas y negras y vive en África?|La cebra|El tigre|El panda|El tapir
2|¿Qué es más grande, el Sol o la Luna, en tamaño real?|El Sol, muchísimo más|La Luna|Son iguales|Depende del día
2|¿Cuántas veces cabría la Tierra dentro del Sol, aproximadamente?|Un millón|Cien|Mil|Diez mil millones
2|¿Qué parte del cuerpo humano tiene más terminaciones nerviosas por centímetro?|Las yemas de los dedos y los labios|La espalda|El codo|La rodilla
2|¿Qué animal es capaz de dormir de pie y también acostado?|El caballo|La serpiente|El pez|La lombriz
2|¿Cuántas horas duerme un gato por día, en promedio?|Entre 12 y 16|4|8|20 o más siempre
2|¿Qué tienen en común el pulpo, el calamar y la sepia?|Son cefalópodos|Son peces|Son crustáceos|Son mamíferos
2|¿Qué mineral es el principal componente de la arena común?|Cuarzo|Hierro|Oro|Calcio
2|¿Qué animal tiene huellas que no se repiten, como las humanas, en la nariz?|El perro|El gato|El caballo|La vaca
2|¿Qué es más pesado, un litro de agua o un litro de aceite?|El litro de agua|El de aceite|Pesan igual|Depende del recipiente
2|¿Cuál es el músculo más fuerte en relación con su tamaño?|El masetero, de la mandíbula|El bíceps|El cuádriceps|El glúteo
2|¿Qué porcentaje del cuerpo humano adulto es agua, aproximadamente?|60 %|10 %|30 %|90 %
2|¿Cuántos kilómetros de vasos sanguíneos tiene el cuerpo, aproximadamente?|Unos 100.000|Unos 100|Unos 1.000|Unos 10
2|¿Qué animal tiene el cerebro más grande?|El cachalote|El elefante|El ser humano|La ballena azul
2|¿Cuál es el animal terrestre más pesado?|El elefante africano|El hipopótamo|El rinoceronte blanco|La jirafa
2|¿Qué insecto vive más años: la reina de las termitas o una mosca?|La reina de las termitas|La mosca|Viven igual|Ninguna pasa un día
2|¿Cuántas cuerdas vocales tiene una persona?|2|1|4|6
2|¿Qué animal produce seda además del gusano de seda?|La araña|La hormiga|La abeja|La polilla de la ropa
2|¿Cuántas veces parpadea una persona por minuto, aproximadamente?|Entre 15 y 20|1|60|100
2|¿Qué animal es más rápido en el agua?|El pez vela|El delfín|El tiburón blanco|La orca
3|¿Cuánto pesa aproximadamente una nube cúmulo mediana?|Cientos de toneladas|Unos pocos kilos|Unas diez toneladas|Millones de toneladas por gota
3|¿Qué parte de la planta es el jengibre?|El rizoma, un tallo subterráneo|La raíz verdadera|El fruto|La hoja
3|¿Qué elemento químico abunda más en el universo?|Hidrógeno|Helio|Oxígeno|Carbono
3|¿Qué elemento químico abunda más en la corteza terrestre?|Oxígeno|Silicio|Hierro|Aluminio
3|¿Qué gas forma la mayor parte del aire?|Nitrógeno|Oxígeno|Dióxido de carbono|Argón
3|¿Qué animal tiene sangre de color verde en algunas especies?|Ciertos lagartos de Nueva Guinea|El pulpo|El tiburón|La rana común
3|¿Qué país tiene más pirámides antiguas?|Sudán|Egipto|México|Perú
3|¿Qué océano es el más salado?|El Atlántico|El Pacífico|El Índico|El Ártico
3|¿Qué mar es tan salado que se flota sin esfuerzo?|El mar Muerto|El mar Rojo|El mar Negro|El mar Caribe
3|¿Qué animal es el más longevo conocido entre los vertebrados?|El tiburón de Groenlandia|La tortuga gigante|El elefante|El loro
3|¿Qué tiene de raro el idioma de silbidos de La Gomera?|Se comunica silbando a distancia|No tiene vocales|Solo se escribe|Se habla al revés
3|¿Qué ciudad está construida sobre 118 islas pequeñas?|Venecia|Ámsterdam|Estocolmo|San Petersburgo
1|¿Cuántas teclas tiene un piano estándar?|88|76|92|100
1|¿Cuántos lados tiene una señal de PARE?|8|6|10|5
1|¿Cuántos colores tiene un cubo de Rubik clásico?|6|4|8|9
1|¿Cuántas cartas tiene un mazo de póker sin comodines?|52|48|54|40
1|¿Cuántos jugadores tiene un equipo de truco de a seis?|3|2|6|4
2|¿Qué es más largo: un año en Marte o uno en la Tierra?|Un año en Marte|Un año en la Tierra|Son iguales|Depende del hemisferio
2|¿Cuántas casillas tiene un tablero de ajedrez?|64|81|100|49
2|¿Cuántos puntos tiene en total un dado común?|21|18|24|36
2|¿Cuántas fichas tiene un dominó doble seis?|28|32|36|24
2|¿Qué número no tiene representación en números romanos?|El cero|El mil|El quinientos|El cuatro
2|¿Cuántos minutos tiene un día?|1.440|1.200|2.400|960
2|¿Cuántos segundos tiene una hora?|3.600|6.000|360|1.600
2|¿Qué letra no aparece en ningún nombre de los números del uno al cien en español?|La K|La C|La S|La V
2|¿Cuántas cuerdas tiene un violín?|4|5|6|3
2|¿Cuántas patas tiene un ciempiés realmente?|Varía, casi nunca 100|Exactamente 100|Exactamente 50|Seis
2|¿De qué color es la caja negra de un avión?|Naranja|Negra|Roja|Blanca
2|¿Qué fruta tiene más variedades cultivadas en el mundo?|La manzana|La uva de mesa|La banana|La naranja
2|¿Qué invento se creó antes: el fósforo o el encendedor?|El encendedor|El fósforo|Fueron el mismo año|Ninguno
3|¿Qué tienen de especial las palabras "aeroplano" y "murciélago"?|Tienen las cinco vocales|No tienen consonantes|Son palíndromos|Tienen tilde doble
3|¿Qué país tiene la bandera más antigua en uso continuo?|Dinamarca|Inglaterra|Francia|España
3|¿Cuál es el único país del mundo cuya bandera no es rectangular?|Nepal|Suiza|Vaticano|Bután
3|¿Qué tiene de raro la bandera de Paraguay?|Tiene dos caras distintas|Es triangular|No tiene colores|Es la única con un animal
3|¿Qué país tiene una bandera con un AK-47?|Mozambique|Angola|Zimbabue|Libia
3|¿Cuántos husos horarios usa oficialmente China?|1|5|3|4
3|¿Qué país tiene más pirámides que Egipto?|Sudán|México|Perú|Guatemala
2|¿Qué animal tiene las rayas del cuerpo como huella única, como nosotros las huellas digitales?|La cebra|El tigre de Bengala|El okapi|El mapache
2|¿Qué fruta se considera "llena de agua" en más de un 90 %?|La sandía|La banana|La palta|El coco
2|¿Qué parte del cuerpo humano no tiene vasos sanguíneos y recibe oxígeno del aire?|La córnea|La uña|El diente|El pelo
2|¿Cuál es el color que el ojo humano distingue en más matices?|El verde|El rojo|El azul|El violeta
2|¿De qué está hecho mayormente el polvo de una casa?|Fibras, polvo exterior y células de piel|Arena de la playa|Solo polen|Ceniza volcánica
2|¿Qué invento llegó primero: el fax o el teléfono?|El fax|El teléfono|Fueron el mismo año|Ninguno existe
2|¿Qué nació antes: la Universidad de Oxford o el Imperio azteca?|La Universidad de Oxford|El Imperio azteca|Fueron el mismo año|Ninguno existió
2|¿Qué duró más: la dinastía de faraones o la de los zares rusos?|La de los faraones|La de los zares|Igual|Ninguna
2|¿Qué fue primero: el tiranosaurio o el estegosaurio?|El estegosaurio|El tiranosaurio|Vivieron a la vez|Ninguno existió
2|¿Qué vivió más cerca en el tiempo del tiranosaurio: el estegosaurio o nosotros?|Nosotros|El estegosaurio|Igual|Ninguno
3|¿Por qué se le dice "OK"?|Hay varias teorías; la más aceptada viene de una broma de 1839 ("oll korrect")|Por el apellido Okay|Por un código militar oficial|Por un río de África
3|¿De dónde viene la palabra "robot"?|Del checo "robota", trabajo forzado|Del inglés "rob" robar|Del japonés|Del latín "robur"
3|¿De dónde viene la palabra "chocolate"?|Del náhuatl de los aztecas|Del francés|Del italiano|Del árabe
3|¿De dónde viene la palabra "algoritmo"?|Del nombre del matemático persa al-Juarismi|Del griego algos|Del latín algo|Del alemán
3|¿De dónde viene la palabra "ojalá"?|Del árabe: "si Dios quiere"|Del latín|Del guaraní|Del quechua
3|¿De dónde viene la palabra "cancha"?|Del quechua: recinto cercado|Del inglés|Del francés|Del árabe
3|¿De dónde viene la palabra "pibe"?|Del genovés o lunfardo|Del inglés|Del quechua|Del árabe
3|¿De dónde viene la palabra "laburo"?|Del italiano "lavoro"|Del alemán|Del latín "labrum"|Del portugués
3|¿Qué significa la palabra lunfarda "bondi"?|Colectivo|Dinero|Casa|Amigo
3|¿Qué significa la palabra lunfarda "guita"?|Dinero|Comida|Mujer|Policía
3|¿Qué significa la palabra lunfarda "mina"?|Mujer|Mina de carbón|Comida|Calle
3|¿Qué significa la palabra lunfarda "morfar"?|Comer|Dormir|Bailar|Robar
3|¿Qué significa la palabra lunfarda "fiaca"?|Pereza|Fiesta|Miedo|Frío
3|¿Qué significa la palabra lunfarda "bulín"?|Departamento o pieza|Billete|Bar|Coche
3|¿Qué significa la palabra lunfarda "cana"?|Policía o cárcel|Pelo blanco|Canasta|Cantina
## increible
1|¿Es cierto que los pulpos tienen tres corazones?|Sí, es verdad|No, tienen uno|No, tienen dos|No tienen corazón
1|¿Puede un caracol dormir durante tres años?|Sí, puede hibernar mucho tiempo|No, duerme minutos|No, nunca duerme|Solo duerme un día
1|¿Es verdad que los flamencos son rosados por lo que comen?|Sí, por los pigmentos de su comida|No, nacen rosados|No, por el sol|No, por la sal del agua
1|¿Es cierto que las vacas tienen mejores amigas?|Sí, se estresan si las separan|No, son solitarias|Solo los toros|Solo en invierno
1|¿Es verdad que la Gran Muralla China se ve a simple vista desde la Luna?|No, es un mito|Sí, se ve claramente|Solo de noche|Solo con luna llena
1|¿Es cierto que los avestruces esconden la cabeza en la tierra?|No, es un mito|Sí, cuando tienen miedo|Sí, para dormir|Sí, para comer
1|¿Es verdad que una nutria marina duerme agarrada de la mano de otra?|Sí, para no separarse|No, duermen solas|No, duermen en la arena|No duermen nunca
1|¿Es cierto que los camellos guardan agua en la joroba?|No, guardan grasa|Sí, guardan agua|Guardan leche|Está vacía
1|¿Es verdad que los perros sudan por la lengua?|No, sudan por las patas y jadean para enfriarse|Sí, solo por la lengua|No sudan nada|Por las orejas
1|¿Es cierto que los gatos siempre caen parados?|Suelen girar en el aire, pero no siempre|Siempre, sin excepción|Nunca|Solo los negros
2|¿Es cierto que los rayos nunca caen dos veces en el mismo lugar?|No, pueden caer muchas veces|Sí, nunca repiten|Solo en el mar|Solo en verano
2|¿Es verdad que en Venus el Sol sale por el oeste?|Sí, porque gira al revés|No, sale por el este|No tiene sol|Sale por el norte
2|¿Es verdad que hay más árboles en la Tierra que estrellas en la Vía Láctea?|Sí, hay más árboles|No, hay muchas más estrellas|Hay exactamente igual|No se puede estimar
2|¿Es cierto que las jirafas duermen muy poco por día?|Sí, a veces menos de dos horas|No, duermen 12 horas|No duermen|Duermen todo el día
2|¿Es verdad que Cleopatra vivió más cerca de la llegada del hombre a la Luna que de la construcción de la Gran Pirámide?|Sí, es verdad|No, es al revés|Vivió en la misma época que la pirámide|Cleopatra no existió
2|¿Es verdad que los tiburones existen desde antes que los árboles?|Sí, son más antiguos|No, los árboles son más antiguos|Aparecieron juntos|Los tiburones son recientes
2|¿Es cierto que la Torre Eiffel crece unos centímetros en verano?|Sí, por la dilatación del metal|No, siempre mide igual|Se achica en verano|Crece metros
2|¿Es verdad que las bananas son levemente radiactivas?|Sí, por su potasio|No, para nada|Solo las verdes|Solo las importadas
2|¿Es cierto que un rayo es más caliente que la superficie del Sol?|Sí, varias veces más|No, es más frío|Es igual|Los rayos no tienen temperatura
2|¿Es verdad que los koalas duermen hasta 20 horas por día?|Sí, es verdad|No, duermen 4 horas|No duermen|Duermen solo de día una hora
2|¿Es cierto que el corazón de la ballena azul pesa como un auto pequeño?|Sí, cientos de kilos|No, pesa un kilo|Pesa 10 kilos|No tiene corazón
2|¿Es verdad que los caballitos de mar machos son los que se embarazan?|Sí, el macho lleva las crías|No, siempre la hembra|Ponen huevos en la arena|Se reproducen solos
2|¿Es verdad que existe un hongo en Oregón que ocupa casi 10 km²?|Sí, es de los seres vivos más grandes|No, los hongos son chicos|Ocupa 1 metro|Es una leyenda
2|¿Es cierto que los cocodrilos no pueden sacar la lengua?|Sí, la tienen sujeta|No, la sacan como las víboras|No tienen lengua|Solo de noche
2|¿Es cierto que el sonido no viaja en el espacio?|Sí, no hay aire que lo transmita|No, viaja más rápido|Viaja igual|Solo cerca de la Luna
2|¿Es verdad que un día en Mercurio dura más que su año?|Sí, su día solar dura unos dos de sus años|No, dura una hora|Son iguales|Mercurio no gira
2|¿Es verdad que las hormigas no duermen nunca?|No, toman muchas siestas cortas|Sí, jamás duermen|Duermen todo el invierno sin despertar|Duermen 20 horas
2|¿Es cierto que las cebras son negras con rayas blancas?|Sí, su piel es oscura|No, son blancas con rayas negras|Son grises|Son marrones
3|¿Es verdad que la Universidad de Oxford es más antigua que el Imperio azteca?|Sí, ya enseñaba antes de fundarse Tenochtitlan|No, los aztecas son más antiguos|Son de la misma época|Oxford es del siglo XX
3|¿Es verdad que los pulpos pueden saborear con sus brazos?|Sí, tienen receptores en las ventosas|No, solo con la boca|No sienten gustos|Solo con los ojos
3|¿Es cierto que Escocia tiene como animal nacional al unicornio?|Sí, es verdad|No, es el león|No, es el ciervo|No, es el águila
3|¿Es verdad que existe un pez que puede caminar fuera del agua?|Sí, el saltarín del fango|No, ninguno|Solo en dibujos animados|Solo el tiburón
3|¿Es cierto que Napoleón era muy bajo?|No, medía lo normal para su época|Sí, medía 1,40|Era un gigante|Nadie sabe
3|¿Es verdad que en Australia hay más canguros que personas?|Sí, es verdad|No, hay muchos menos|Hay igual cantidad|Los canguros se extinguieron
3|¿Es cierto que el agua caliente puede congelarse más rápido que la fría en ciertas condiciones?|Sí, se llama efecto Mpemba|No, nunca|Siempre, en cualquier caso|Solo el agua salada
3|¿Es verdad que una cucharadita de estrella de neutrones pesaría miles de millones de toneladas?|Sí, es increíblemente densa|No, pesaría un kilo|Pesaría nada|Pesaría como una ballena
3|¿Es cierto que los átomos son casi completamente espacio vacío?|Sí, casi toda su masa está en el núcleo diminuto|No, están llenos|Son sólidos como bolitas|No tienen núcleo
3|¿Es verdad que la piña o ananá tarda unos dos años en crecer?|Sí, es verdad|No, crece en una semana|Crece en un mes|Tarda 20 años
3|¿Es cierto que un año en Neptuno dura unos 165 años terrestres?|Sí, es verdad|No, dura un año|Dura 12 años|Dura 1000 años
3|¿Es verdad que existe una medusa considerada biológicamente inmortal?|Sí, Turritopsis puede rejuvenecer|No, todas mueren en días|Es un mito marino|Solo en acuarios
3|¿Es cierto que las huellas de los astronautas en la Luna siguen ahí?|Sí, porque no hay viento que las borre|No, se borraron|Las borró la lluvia|Nunca dejaron huellas
3|¿Es verdad que el Monte Everest crece unos milímetros por año?|Sí, por el choque de placas|No, se achica|Siempre mide igual|Crece metros por año
1|¿Es cierto que las jirafas tienen la misma cantidad de vértebras en el cuello que los humanos?|Sí, siete|No, tienen 50|No, tienen 20|No tienen vértebras
1|¿Es verdad que los delfines duermen con medio cerebro despierto?|Sí, es verdad|No, duermen profundo|No duermen nunca|Duermen en la arena
1|¿Es cierto que una tortuga puede respirar por la cola?|Algunas especies absorben oxígeno por la cloaca|No, nunca|Respiran por las patas|Respiran por el caparazón
1|¿Es verdad que los elefantes no pueden saltar?|Sí, es verdad|No, saltan alto|Solo las crías no saltan|Saltan en el agua
1|¿Es cierto que los gatos no sienten el sabor dulce?|Sí, no lo detectan|No, lo aman|Solo los negros|Solo de chicos
1|¿Es verdad que las abejas pueden reconocer rostros humanos?|Sí, en experimentos lo lograron|No, no ven nada|Solo de noche|Solo a su apicultor por el olor
1|¿Es cierto que hay más bacterias en tu cuerpo que estrellas en la Vía Láctea?|Sí, muchísimas más|No, muchas menos|Hay igual|No tenemos bacterias
1|¿Es verdad que los pingüinos tienen rodillas?|Sí, escondidas bajo las plumas|No, no tienen|Solo los emperadores|Solo cuando nadan
1|¿Es cierto que un caracol tiene miles de dientes?|Sí, en su lengua rallada|No, no tiene dientes|Tiene dos|Tiene uno solo
1|¿Es verdad que las vacas pueden subir escaleras pero les cuesta bajarlas?|Sí, es verdad|No, no suben|Bajan saltando|Suben de espaldas
2|¿Es cierto que el corazón de un camarón está en su cabeza?|Sí, es verdad|No, en la cola|No tiene corazón|Está en las patas
2|¿Es verdad que la miel encontrada en tumbas egipcias seguía comestible?|Sí, es verdad|No, era veneno|Se volvió piedra|Nunca hubo miel
2|¿Es cierto que los ojos de un avestruz son más grandes que su cerebro?|Sí, es verdad|No, es al revés|Son iguales|No tiene ojos
2|¿Es verdad que Plutón no completó ni una órbita al Sol desde que fue descubierto en 1930?|Sí, tarda unos 248 años|No, dio cien vueltas|Dio diez vueltas|No gira alrededor del Sol
2|¿Es cierto que un rayo puede convertir arena en vidrio?|Sí, se forman fulguritas|No, imposible|Solo en volcanes|La convierte en oro
2|¿Es verdad que los perros pueden oler ciertas enfermedades?|Sí, hay perros entrenados para eso|No, nunca|Solo el resfrío|Solo si ven al médico
2|¿Es cierto que existe un lago rosado en Australia?|Sí, el lago Hillier|No, todos son azules|Es pintado|Es una leyenda
2|¿Es verdad que el monte Everest no es la montaña más alta si se mide desde la base?|Sí, el Mauna Kea es más alto desde su base|No, siempre es el más alto|El Aconcagua lo es|El K2 lo es
2|¿Es cierto que los pulpos pueden abrir frascos?|Sí, es verdad|No, imposible|Solo con ayuda|Solo frascos vacíos
2|¿Es verdad que las ardillas olvidan dónde entierran muchas nueces y así plantan árboles?|Sí, es verdad|No, recuerdan todas|No entierran nada|Las comen al instante
2|¿Es cierto que las nutrias tienen un bolsillo de piel para guardar piedras?|Sí, bajo las patas delanteras|No, es un mito|Guardan peces|No usan piedras
2|¿Es verdad que una cucaracha puede contener la respiración unos 40 minutos?|Sí, es verdad|No, segundos|No respira|Una semana
2|¿Es verdad que hay un pez que puede trepar árboles?|Sí, la perca trepadora|No, ninguno|Solo en el mar|Es un dibujo animado
2|¿Es cierto que los colibríes no pueden caminar bien?|Sí, sus patas sirven casi solo para posarse|No, corren rápido|No tienen patas|Caminan hacia atrás
3|¿Es verdad que en Japón hay más mascotas que niños menores de 15 años?|Sí, es verdad|No, hay muchos más niños|Hay igual|No hay mascotas
3|¿Es cierto que el chocolate fue usado como moneda por los aztecas?|Sí, los granos de cacao|No, nunca|Usaban el oro solamente|Usaban vainilla
3|¿Es verdad que la Torre de Pisa empezó a inclinarse durante su construcción?|Sí, por el suelo blando|No, la inclinaron a propósito|Se inclinó en 1990|Es una ilusión
3|¿Es verdad que la primera computadora "bug" fue una polilla real?|Sí, encontrada en un relé en 1947|No, fue un virus|Fue una cucaracha|Es un mito total
3|¿Es verdad que Alaska es el estado más occidental y también el más oriental de Estados Unidos?|Sí, porque sus islas cruzan el meridiano 180|No, Hawái es el más oriental|Maine es ambos|Es imposible
3|¿Es verdad que una persona produce suficiente saliva en su vida para llenar una pileta chica?|Sí, decenas de miles de litros|No, un balde|Un vaso|Nada
3|¿Es cierto que el cerebro humano consume cerca del 20 % de la energía del cuerpo?|Sí, es verdad|No, el 1 %|El 80 %|No consume energía
3|¿Es verdad que hay más combinaciones posibles de un mazo de 52 cartas que átomos en la Tierra?|Sí, muchísimas más|No, muchas menos|Hay igual|No se puede mezclar
3|¿Es verdad que el pez globo puede ser mortal si se prepara mal?|Sí, tiene una toxina potente|No, es inofensivo|Solo si está crudo de color rojo|Solo para gatos
3|¿Es verdad que la Antártida tiene una cascada de agua roja?|Sí, las Cataratas de Sangre|No, todo es hielo blanco|Es pintura|Es lava
1|¿Es cierto que el corazón de una persona late unas 100.000 veces por día?|Sí, aproximadamente|No, 100 veces|No, un millón por hora|No late solo
1|¿Es verdad que los girasoles jóvenes siguen al Sol durante el día?|Sí, es verdad|No, nunca se mueven|Solo de noche|Solo los secos
1|¿Es cierto que los dientes de los tiburones se renuevan toda la vida?|Sí, pierden y regeneran miles|No, tienen dientes fijos|No tienen dientes|Solo una vez
1|¿Es verdad que las mariposas sienten el sabor con las patas?|Sí, es verdad|No, con las alas|No sienten sabores|Con las antenas solamente
2|¿Es verdad que el Sahara fue verde hace unos miles de años?|Sí, hubo un período húmedo con lagos|No, siempre fue desierto|Era un mar helado|Era un bosque de pinos hace un año
2|¿Es cierto que el fondo del océano está menos explorado que la superficie de la Luna en mapas detallados?|Sí, se suele decir con razón|No, está todo explorado|No hay fondo|Es al revés siempre
2|¿Es verdad que las vacas tienen un estómago con cuatro compartimentos?|Sí, es verdad|No, tienen uno chico|Tienen diez estómagos|No tienen estómago
2|¿Es cierto que algunos pájaros duermen volando?|Sí, como las fragatas y vencejos|No, ninguno|Solo los pingüinos|Solo las gallinas
2|¿Es verdad que las ranas pueden congelarse y revivir en primavera?|Sí, la rana de bosque lo hace|No, mueren|Solo en dibujos|Solo los sapos de jardín
2|¿Es cierto que el ADN de dos personas cualesquiera es casi 99,9 % igual?|Sí, es verdad|No, 50 %|No, 10 %|No, nada en común
3|¿Es verdad que un estadio de fútbol entero cabría en la cabeza de un alfiler si se eliminara el espacio vacío de sus átomos?|Sí, toda la materia se comprimiría muchísimo|No, no cambiaría|Se haría más grande|No existe espacio vacío
3|¿Es cierto que en un día de Venus se puede ver el Sol salir dos veces?|No, en Venus el Sol sale una vez cada 117 días terrestres|Sí, siempre|Sí, tres veces|No hay sol en Venus
3|¿Es verdad que hay un árbol en California de casi 5.000 años de edad?|Sí, un pino longevo llamado Matusalén|No, ninguno pasa los 500|Es una leyenda|Tiene 50 años
3|¿Es cierto que la luz de algunas estrellas que vemos salió hace miles de años?|Sí, por las enormes distancias|No, llega al instante|Solo la de la Luna|Las estrellas no emiten luz
3|¿Es verdad que la Tierra no es una esfera perfecta, sino achatada en los polos?|Sí, es un geoide algo achatado|No, es perfecta|Es un cubo|Es plana
1|¿Es verdad que los caracoles tienen dientes?|Sí, miles, en una lengua rallada|No, ninguno|Solo dos|Solo de bebés
1|¿Es cierto que las jirafas casi no hacen ruido?|Sí, son muy silenciosas, aunque emiten zumbidos de noche|No, rugen fuerte|Ladran como perros|Cantan como pájaros
1|¿Es verdad que los perros pueden ver colores?|Sí, aunque menos que nosotros|No, solo blanco y negro|Ven más colores que nosotros|Solo ven rojo
1|¿Es cierto que el corazón humano late unas 100.000 veces por día?|Sí, aproximadamente|No, mil veces|No, diez millones|No, cien
1|¿Es verdad que las estrellas de mar no tienen cerebro?|Sí, tienen una red nerviosa|No, tienen uno grande|Tienen cinco cerebros|Tienen dos
2|¿Es cierto que en Saturno flotaría en una pileta gigante porque es menos denso que el agua?|Sí, su densidad media es menor que la del agua|No, es el más denso|Es igual al agua|No tiene densidad
2|¿Es verdad que el Sol representa casi toda la masa del sistema solar?|Sí, más del 99 %|No, la mitad|No, Júpiter pesa más|Solo el 10 %
2|¿Es cierto que en el espacio no se puede llorar como en la Tierra?|Sí, las lágrimas no caen y quedan pegadas al ojo|No, caen igual|Las lágrimas se congelan al instante|No se puede parpadear
2|¿Es verdad que los astronautas crecen unos centímetros en el espacio?|Sí, la columna se estira sin gravedad|No, se achican|Crecen un metro|No cambia nada nunca
2|¿Es cierto que la Luna se aleja de la Tierra cada año?|Sí, unos 3,8 cm por año|No, se acerca|Se aleja un kilómetro por año|Está siempre a la misma distancia
2|¿Es verdad que las ballenas azules tienen un corazón del tamaño de un auto pequeño?|Sí, pesa cientos de kilos|No, es como un puño|Es del tamaño de una casa|No tienen corazón
2|¿Es cierto que hay un lago en Venezuela con tormentas eléctricas casi todas las noches?|Sí, el Catatumbo en el lago de Maracaibo|No, es un mito|Es en Brasil|Es en el Titicaca
2|¿Es verdad que existe un pez que camina sobre sus aletas en el fondo marino?|Sí, como el pez murciélago|No, ninguno|Solo en ríos|Solo en dibujos
2|¿Es cierto que los pingüinos emperador pasan meses sin comer cuidando el huevo?|Sí, los machos ayunan unos cuatro meses|No, comen todos los días|Solo un día|Las hembras ayunan diez años
2|¿Es verdad que una persona pasa en promedio un tercio de su vida durmiendo?|Sí, aproximadamente|No, la mitad|Un décimo|Casi nada
2|¿Es cierto que el Amazonas no tiene puentes que lo crucen?|Sí, ninguno lo cruza en su curso principal|No, tiene cientos|Tiene uno solo en Manaos|Tiene uno en Iquitos
2|¿Es verdad que las nutrias de mar tienen el pelaje más denso del reino animal?|Sí, es verdad|No, el oso polar|No, la oveja|No tienen pelo
2|¿Es cierto que las abejas bailan para indicar dónde hay flores?|Sí, la "danza del meneo"|No, nunca|Solo cantan|Solo de noche
2|¿Es verdad que el monte Everest tiene basura de expediciones?|Sí, toneladas que se limpian cada año|No, está limpio|Solo nieve|Está prohibido subir
3|¿Es cierto que Cleopatra no era egipcia de origen sino de familia macedonia?|Sí, era de la dinastía ptolemaica|No, era nubia|Era romana|Era persa
3|¿Es verdad que los vikingos no usaban cascos con cuernos en batalla?|Sí, es un mito del siglo XIX|No, siempre los usaban|Solo los reyes|Usaban cascos de oro
3|¿Es cierto que Napoleón fue atacado una vez por cientos de conejos?|Sí, según una anécdota de una cacería|No, por leones|Por abejas|Por caballos
3|¿Es verdad que la Torre Eiffel iba a ser desmontada a los 20 años?|Sí, se salvó por su uso como antena de radio|No, siempre fue permanente|Se desmontó y se volvió a armar|Era de madera
3|¿Es cierto que el chocolate puede ser tóxico para los perros?|Sí, por la teobromina|No, les hace bien|Solo el blanco|Solo para gatos
3|¿Es verdad que en Marte hay un volcán de unos 22 km de altura, más del doble que el Everest?|Sí, el monte Olimpo|No, Marte no tiene volcanes|Es más bajo que el Aconcagua|Es del tamaño del Fuji
3|¿Es cierto que un día en la Tierra dura un poco más cada siglo?|Sí, la rotación se frena por las mareas|No, se acorta|Siempre igual|Se alarga un día por año
3|¿Es verdad que existe una isla con forma de corazón en Croacia?|Sí, Galešnjak|No, es un montaje|Está en Grecia|Está en Chile
3|¿Es cierto que el pulpo puede cambiar de color aunque ve en tonos muy limitados?|Sí, y aún se estudia cómo lo logra|No, no cambia de color|Ve más colores que nadie|Solo cambia de noche
3|¿Es verdad que la sal del mar Muerto permite flotar sin esfuerzo?|Sí, por su altísima salinidad|No, se hunde todo|Solo los niños flotan|Es agua dulce
3|¿Es cierto que hay más de 7.000 idiomas hablados en el mundo?|Sí, aproximadamente|No, unos 200|Unos 50|Más de un millón
1|¿Es verdad que los gatos pasan alrededor de dos tercios de su vida durmiendo?|Sí, duermen entre 12 y 16 horas por día|No, duermen 4 horas|Duermen solo de noche|No duermen nunca de día
1|¿Es cierto que los delfines se llaman entre sí con silbidos propios?|Sí, cada uno tiene un "nombre" silbado|No, no se comunican|Solo usan gestos|Solo ladran
1|¿Es verdad que los elefantes pueden "escuchar" con las patas?|Sí, perciben vibraciones del suelo|No, solo con las orejas|Solo con la trompa|No oyen nada
1|¿Es cierto que las vacas producen más leche escuchando música tranquila?|Hay estudios que lo sugieren|No, se secan|Producen leche chocolatada|Solo con rock pesado
1|¿Es verdad que los pingüinos regalan piedras a su pareja?|Sí, algunos machos ofrecen piedritas para el nido|No, regalan peces de oro|Regalan conchas|No forman parejas
1|¿Es cierto que los cuervos pueden recordar caras humanas?|Sí, y avisarse entre ellos|No, no distinguen caras|Solo la de su dueño|Solo de noche
1|¿Es verdad que las ratas se ríen cuando les hacen cosquillas?|Sí, con chillidos ultrasónicos|No, se enojan|No sienten cosquillas|Se duermen
1|¿Es cierto que el pez payaso puede cambiar de sexo?|Sí, de macho a hembra|No, nunca|Solo de color|Solo en acuarios
2|¿Es verdad que en Júpiter y Saturno podría llover diamantes?|Sí, según modelos de su atmósfera|No, llueve oro|No hay lluvia|Llueven rubíes en Marte
2|¿Es cierto que el sonido viaja unas cuatro veces más rápido en el agua que en el aire?|Sí, aproximadamente|No, es más lento|Viaja igual|No viaja en el agua
2|¿Es verdad que la Luna no tiene viento?|Sí, casi no tiene atmósfera|No, tiene tormentas|Tiene brisas suaves|Tiene huracanes
2|¿Es cierto que un rayo puede tener una temperatura de unos 30.000 °C?|Sí, cinco veces la superficie del Sol|No, unos 300 °C|Unos 3.000 °C|Es frío
2|¿Es verdad que una nube puede pesar más que cien elefantes?|Sí, por el agua que contiene|No, pesa nada|Pesa un kilo|Pesa lo que un auto
2|¿Es cierto que la Antártida es un desierto?|Sí, por las pocas precipitaciones|No, es una selva|Es un océano|Es una montaña de nieve sin clasificación
2|¿Es verdad que el ojo humano puede distinguir millones de colores?|Sí, alrededor de un millón o más|No, solo 7|Solo 100|Solo blanco y negro de noche
2|¿Es cierto que nos parecemos al banano en una parte de nuestro ADN?|Sí, compartimos muchos genes básicos|No, nada en común|Somos 100 % iguales|Solo en el color
2|¿Es verdad que las uñas de las manos crecen más rápido que las de los pies?|Sí, bastante más rápido|No, al revés|Crecen igual|No crecen
2|¿Es cierto que los bebés nacen sin rótulas de hueso?|Sí, al principio son de cartílago|No, nacen con rótulas duras|No tienen rodillas|Tienen dos por rodilla
2|¿Es verdad que estornudar con los ojos abiertos es casi imposible?|Sí, es un reflejo cerrarlos|No, es fácil|Solo con anteojos|Solo de noche
2|¿Es cierto que el corazón puede seguir latiendo fuera del cuerpo un tiempo?|Sí, tiene su propio sistema eléctrico|No, se detiene al instante|Solo en los gatos|Solo con música
2|¿Es verdad que la lengua tiene una huella única como los dedos?|Sí, su forma y textura son únicas|No, todas son iguales|Solo los gemelos|Solo la de los perros
2|¿Es cierto que el cuerpo humano brilla un poquito, aunque no lo veamos?|Sí, emite una luz débil invisible a simple vista|No, nunca|Brilla como una lámpara|Solo de día
2|¿Es verdad que los pulpos tienen la sangre azul?|Sí, por la hemocianina con cobre|No, roja|Verde|Transparente
2|¿Es cierto que el koala tiene huellas digitales casi iguales a las humanas?|Sí, es verdad|No, no tiene huellas|Son de forma de estrella|Solo en una pata
2|¿Es verdad que la miel puede conservarse miles de años?|Sí, si se guarda bien|No, vence en un mes|Se vuelve vinagre|Se evapora
2|¿Es cierto que una persona puede vivir más tiempo sin comida que sin dormir?|Sí, la falta de sueño afecta antes|No, es al revés|Es igual|No se puede vivir sin comer un día
2|¿Es verdad que el Océano Pacífico es más grande que toda la tierra firme junta?|Sí, es verdad|No, es más chico|Es igual|Es la mitad
2|¿Es cierto que en Rusia hay más de diez husos horarios?|Sí, 11|No, 1|3|24
2|¿Es verdad que Canadá tiene más lagos que el resto del mundo junto?|Es una afirmación muy citada|No, no tiene lagos|Tiene tres lagos|Todos sus lagos son salados
2|¿Es cierto que en Islandia casi no hay apellidos familiares tradicionales?|Sí, se usan patronímicos como "hijo de"|No, todos se llaman igual|Usan números|Usan el nombre del pueblo
2|¿Es verdad que la Estatua de la Libertad era de color cobre brillante al principio?|Sí, se puso verde por oxidación|No, siempre fue verde|Era dorada con oro|Era blanca
2|¿Es cierto que la Torre Eiffel se pinta cada siete años aproximadamente?|Sí, con decenas de toneladas de pintura|No, nunca|Cada día|Una vez por siglo
2|¿Es verdad que el Big Ben es el nombre de la campana y no de la torre?|Sí, la torre se llama Elizabeth Tower|No, es el reloj|Es el puente|Es el palacio
2|¿Es cierto que la Gran Pirámide fue la construcción más alta del mundo por casi 4.000 años?|Sí, hasta la catedral de Lincoln|No, solo 10 años|Nunca fue la más alta|Por un siglo
3|¿Es verdad que en el planeta hay más gallinas que personas?|Sí, varias veces más|No, muchas menos|Igual|No hay gallinas en Asia
3|¿Es cierto que la Luna es lentamente alejada por las mareas que genera?|Sí, se aleja unos centímetros por año|No, se acerca|Está quieta|Se aleja kilómetros por día
3|¿Es verdad que Plutón es más chico que la Luna?|Sí, bastante más chico|No, es más grande|Son iguales|Es como Júpiter
3|¿Es cierto que en Venus un día dura más que un año?|Sí, gira muy lentamente|No, al revés|Son iguales|Venus no gira
3|¿Es verdad que una cucharada de miel es el trabajo de vida de doce abejas, aproximadamente?|Sí, una abeja produce poquísimo|No, de una sola abeja en un día|De mil abejas|Las abejas no hacen miel
3|¿Es cierto que las secuoyas pueden superar los 100 metros de altura?|Sí, la más alta mide unos 115 m|No, llegan a 20 m|Miden 1.000 m|Son arbustos
3|¿Es verdad que la Gran Barrera de Coral se ve desde el espacio?|Sí, es visible desde la órbita|No, es invisible|Solo con microscopio|Está bajo tierra
3|¿Es cierto que los relojes de los satélites GPS deben corregirse por la relatividad?|Sí, si no se desviarían kilómetros por día|No, nunca|Solo los domingos|No usan relojes
3|¿Es verdad que en el sistema solar hay un volcán activo más grande que muchos países, en la luna Ío?|Sí, Ío tiene volcanes enormes|No, no hay volcanes fuera de la Tierra|Solo en Marte y apagados|Solo en el Sol
3|¿Es cierto que la Vía Láctea y Andrómeda van a chocar?|Sí, en unos 4.500 millones de años|No, se alejan|Ya chocaron ayer|Nunca se mueven
3|¿Es verdad que los átomos de tu cuerpo se formaron en estrellas?|Sí, la mayoría de los elementos pesados|No, se formaron en la Tierra|Los hicieron las plantas|Nacieron en el océano
3|¿Es cierto que la Tierra no es el planeta más denso por casualidad sino por su núcleo de hierro?|Sí, es el más denso del sistema solar|No, Saturno es el más denso|Júpiter es el más denso|Todos tienen la misma densidad
3|¿Es verdad que existe un animal casi indestructible llamado tardígrado?|Sí, resiste el vacío del espacio y el congelamiento|No, es un mito|Es un dinosaurio|Es un robot
3|¿Es cierto que hay árboles que se comunican a través de hongos en sus raíces?|Sí, las redes de micorrizas|No, nunca|Solo con el viento|Solo con pájaros
3|¿Es verdad que el sonido de la erupción del Krakatoa en 1883 se oyó a 4.800 km?|Sí, es el sonido más fuerte registrado|No, nadie lo escuchó|Se oyó a 1 km|Fue silenciosa
3|¿Es cierto que una persona puede tener células de su madre de por vida?|Sí, se llama microquimerismo|No, imposible|Solo los gemelos|Solo hasta los 2 años
1|¿Es verdad que las jirafas tienen la lengua de color violeta oscuro?|Sí, y la protege del sol|No, es rosada|Es verde|No tienen lengua
1|¿Es cierto que los colibríes baten las alas más de 50 veces por segundo?|Sí, algunas especies incluso más|No, 2 veces|No baten las alas|Una vez por minuto
1|¿Es verdad que el ornitorrinco brilla bajo luz ultravioleta?|Sí, su pelaje es fluorescente|No, es oscuro siempre|Solo de día|Es un mito de internet
1|¿Es cierto que los murciélagos son los únicos mamíferos que vuelan de verdad?|Sí, las ardillas "voladoras" solo planean|No, los gatos también|Las ballenas vuelan|Ninguno vuela
1|¿Es verdad que los perros tienen huellas únicas en la nariz?|Sí, como nuestras huellas digitales|No, todas iguales|Solo en las patas|Solo los cachorros
1|¿Es cierto que algunas tortugas respiran por la cola?|Sí, absorben oxígeno por la cloaca|No, nunca|Por las patas|Por el caparazón
1|¿Es verdad que las hormigas pueden cargar muchas veces su propio peso?|Sí, decenas de veces|No, menos que su peso|Lo mismo que pesan|Nada
1|¿Es cierto que los caracoles pueden dormir durante meses?|Sí, en épocas secas|No, nunca duermen|Solo una hora|Solo en invierno un minuto
1|¿Es verdad que el pez espada calienta sus ojos para ver mejor?|Sí, tiene un órgano que los calienta|No, es un mito|Usa anteojos|No tiene ojos
1|¿Es cierto que las cabras tienen pupilas rectangulares?|Sí, les da visión amplia|No, redondas|Triangulares|No tienen pupilas
2|¿Es verdad que la Torre Eiffel fue considerada fea por muchos artistas al construirse?|Sí, hubo protestas de artistas|No, todos la amaron|Nadie opinó|La hicieron en secreto
2|¿Es cierto que Albert Einstein rechazó la presidencia de Israel?|Sí, en 1952|No, fue presidente|Nunca se lo ofrecieron|Fue rey
2|¿Es verdad que Mozart compuso sus primeras obras a los 5 años?|Sí, de muy chico|No, a los 40|A los 20|No componía
2|¿Es cierto que Leonardo da Vinci escribía al revés, en espejo?|Sí, en muchos de sus cuadernos|No, nunca|Escribía en chino|No sabía escribir
2|¿Es verdad que Abraham Lincoln era luchador y está en el salón de la fama de lucha?|Sí, es verdad|No, era boxeador|No hizo deportes|Era jinete
2|¿Es cierto que la primera fotografía tardó horas en exponerse?|Sí, unas ocho horas o más|No, un segundo|Un minuto|Un día entero de 24 h exactas
2|¿Es verdad que la primera computadora electrónica pesaba unas 27 toneladas?|Sí, la ENIAC|No, un kilo|Lo que un celular|Nada, era de papel
2|¿Es cierto que el primer mensaje de texto decía "Merry Christmas"?|Sí, en 1992|No, decía "Hola"|Era un emoji|No tenía texto
2|¿Es verdad que el primer video subido a YouTube fue en un zoológico?|Sí, "Me at the zoo" de 2005|No, era un gato|Era un tráiler|Era una canción
2|¿Es cierto que la palabra "robot" se usó por primera vez en una obra de teatro?|Sí, R.U.R. de Karel Čapek, 1920|No, en una película de 1980|En un videojuego|En la NASA
2|¿Es verdad que Argentina tiene el río más ancho del mundo, el de la Plata?|Sí, se lo suele considerar así|No, es el más angosto|No es un río|Está en Chile
2|¿Es cierto que en la Antártida argentina nacieron personas?|Sí, en la base Esperanza|No, nunca|Solo pingüinos|Solo en barcos
2|¿Es verdad que Buenos Aires tuvo el primer subte de Latinoamérica?|Sí, en 1913|No, fue México|Fue Santiago|No tiene subte
2|¿Es cierto que la avenida 9 de Julio tiene unos 140 metros de ancho?|Sí, es de las más anchas del mundo|No, 10 metros|1 kilómetro|30 metros
2|¿Es verdad que el dulce de leche tiene un "día nacional" en Argentina?|Sí, el 11 de octubre|No, nunca|Es el 25 de mayo|Es el 1 de enero
2|¿Es cierto que en Ushuaia hay días de invierno con menos de 8 horas de luz?|Sí, en junio|No, siempre hay 12 horas|Hay sol las 24 horas|No hay noche
2|¿Es verdad que el Aconcagua es la montaña más alta fuera de Asia?|Sí, es verdad|No, es el Kilimanjaro|Es el Mont Blanc|Es el Denali
2|¿Es cierto que en Argentina se encontraron algunos de los dinosaurios más grandes?|Sí, como el Argentinosaurus|No, ninguno|Solo de juguete|Solo pequeños
2|¿Es verdad que las Cataratas del Iguazú tienen unos 275 saltos?|Sí, aproximadamente|No, una sola cascada|Dos saltos|Mil saltos
2|¿Es cierto que el Glaciar Perito Moreno tiene paredes de unos 60 metros sobre el agua?|Sí, en promedio|No, un metro|Un kilómetro|No tiene paredes
3|¿Es verdad que una persona respira unas 20.000 veces por día?|Sí, aproximadamente|No, 100|Dos millones|Mil
3|¿Es cierto que el intestino tiene más neuronas que la médula espinal?|Sí, se lo llama "segundo cerebro"|No, no tiene ninguna|Tiene una sola|Tiene más que el cerebro
3|¿Es verdad que un estornudo puede salir a más de 100 km/h?|Sí, según algunas mediciones|No, a 1 km/h|A la velocidad de la luz|No sale aire
3|¿Es cierto que los huesos son más fuertes que el acero en proporción a su peso?|Sí, en ciertas cargas|No, son como papel|Igual que el vidrio|No tienen fuerza
3|¿Es verdad que el ADN de una célula estirado mediría unos 2 metros?|Sí, aproximadamente|No, un milímetro|Un kilómetro|Nada
3|¿Es cierto que en el cuerpo hay más células de bacterias que propias, o casi la misma cantidad?|Sí, el número es parecido|No, ninguna bacteria|Mil veces más propias|Solo hay bacterias
3|¿Es verdad que el cerebro no siente dolor por sí mismo?|Sí, no tiene receptores de dolor|No, duele mucho|Solo de noche|Duele al pensar
3|¿Es cierto que los ojos de un bebé al nacer casi no ven colores?|Sí, la visión de colores se desarrolla después|No, ven todo perfecto|Ven solo rojo|No ven nada nunca
3|¿Es verdad que el Sol tarda unos 230 millones de años en dar una vuelta a la galaxia?|Sí, el "año galáctico"|No, un año|Mil años|No se mueve
3|¿Es cierto que hay estrellas tan grandes que el Sol entraría millones de veces en ellas?|Sí, como UY Scuti o Betelgeuse|No, el Sol es la más grande|Todas son iguales|Las estrellas son chicas
3|¿Es verdad que la luz del Sol que vemos salió de su núcleo hace miles de años?|Sí, tarda mucho en salir del interior|No, sale al instante|Sale ayer|No sale nunca
3|¿Es cierto que el Everest no es el punto más lejano del centro de la Tierra?|Sí, lo es el Chimborazo|No, es el Everest|Es el Aconcagua|Es el Polo Norte
3|¿Es verdad que en Marte el atardecer se ve azul?|Sí, por el polvo marciano|No, rojo intenso|Verde|No hay atardecer
3|¿Es cierto que hay un lago en Tanzania que puede "petrificar" animales?|Sí, el lago Natron, muy alcalino|No, es un mito|Es en Brasil|Es de agua dulce
3|¿Es verdad que la isla de Pascua tiene casi mil estatuas moái?|Sí, alrededor de 900|No, una sola|Diez|Ninguna
3|¿Es cierto que Rusia y Estados Unidos están a menos de 4 km en el estrecho de Bering?|Sí, entre las islas Diómedes|No, a mil km|Están pegados|A 400 km
3|¿Es verdad que Francia tiene más husos horarios que ningún otro país?|Sí, por sus territorios de ultramar|No, Rusia tiene más|China tiene más|Todos tienen uno
3|¿Es cierto que hay un país sin aeropuerto propio, como Mónaco?|Sí, Mónaco no tiene aeropuerto|No, todos tienen|Mónaco tiene diez|Solo Andorra lo tiene
3|¿Es verdad que en Japón hay una isla habitada sobre todo por conejos?|Sí, Ōkunoshima|No, es un mito|Es en Chile|Es de gatos solamente
3|¿Es cierto que existe un pueblo en Noruega llamado Hell, que significa "suerte" en noruego?|Sí, es verdad|No, no existe|Está en Suecia|Significa infierno
3|¿Es verdad que en Gales hay un pueblo con un nombre de 58 letras?|Sí, Llanfairpwllgwyngyll... y sigue|No, no existe|Está en Escocia|Tiene 10 letras
2|¿Es cierto que las bananas son bayas y las frutillas no?|Sí, según la botánica|No, es al revés|Las dos son bayas|Ninguna es una fruta
1|¿Es verdad que el tomate es una fruta?|Sí, para la botánica|No, es una raíz|Es una semilla|Es un hongo
2|¿Es cierto que el maní no es un fruto seco sino una legumbre?|Sí, es pariente de los porotos|No, es una nuez|Es un cereal|Es una raíz
1|¿Es verdad que existen mamíferos que ponen huevos?|Sí, el ornitorrinco y los equidnas|No, ninguno|Solo el murciélago|Solo la ballena
2|¿Es cierto que los wombats hacen caca en forma de cubo?|Sí, de verdad es cúbica|No, es un mito|Es esférica|No tienen intestino
3|¿Es verdad que el ojo humano no crece desde que nacemos?|No, crece bastante hasta la adultez|Sí, nunca crece|Se achica con los años|Crece solo en la vejez
2|¿Es cierto que el pelo y las uñas siguen creciendo después de morir?|No, la piel se retrae y lo parece|Sí, durante años|Solo el pelo|Solo las uñas
1|¿Es verdad que usamos solo el 10 % del cerebro?|No, es un mito: usamos todo|Sí, el resto duerme|Usamos la mitad|Usamos el 1 %
2|¿Es cierto que a los toros los enfurece el color rojo?|No, los irrita el movimiento de la capa|Sí, odian el rojo|Solo de noche|Solo el verde
1|¿Es verdad que los murciélagos son ciegos?|No, ven y además usan ecolocación|Sí, todos|Solo de día|No tienen ojos
2|¿Es cierto que los peces de colores tienen memoria de 3 segundos?|No, pueden recordar durante meses|Sí, solo 3 segundos|No tienen memoria|Solo recuerdan un minuto
3|¿Es verdad que los camaleones cambian de color sobre todo para camuflarse?|No, cambian más por temperatura y estado de ánimo|Sí, copian cualquier fondo|No cambian de color|Solo cambian de noche
2|¿Es cierto que Einstein reprobó matemática en la escuela?|No, era muy bueno en matemática|Sí, la reprobó|No sabía sumar|Solo aprobó dibujo
2|¿Es verdad que Colón quería demostrar que la Tierra era redonda?|No, eso ya se sabía; discutían su tamaño|Sí, nadie lo creía|Creía que era plana|Quería probar que era cuadrada
3|¿Es cierto que en la Edad Media se creía que la Tierra era plana?|No, la gente culta sabía que era esférica|Sí, todos lo creían|Creían que era un cubo|Nadie pensaba en eso
2|¿Es verdad que la Antártida guarda cerca del 70 % del agua dulce del planeta?|Sí, en forma de hielo|No, apenas el 5 %|No tiene agua dulce|Tiene el 100 %
2|¿Es cierto que el Polo Sur es más frío que el Polo Norte?|Sí, bastante más frío|No, son iguales|El norte es más frío|Ninguno es frío
3|¿Es verdad que hay volcanes debajo del hielo de la Antártida?|Sí, decenas|No, ninguno|Solo en el Ártico|Son volcanes de hielo
2|¿Es cierto que la orilla del mar Muerto está a más de 400 metros bajo el nivel del mar?|Sí, es lo más bajo en tierra firme|No, está a nivel del mar|Está a 4.000 m de altura|Está a 10 m bajo el mar
2|¿Es verdad que hay países completamente rodeados por otro país?|Sí, como Lesoto dentro de Sudáfrica|No, no existe ninguno|Solo en islas|Solo en Asia
1|¿Es cierto que el Vaticano es el país más chico del mundo?|Sí, mide menos de medio km²|No, es Mónaco|Es Luxemburgo|Es Andorra
3|¿Es verdad que Australia es más ancha que la Luna?|Sí, Australia mide unos 4.000 km y la Luna unos 3.400|No, la Luna es mucho más ancha|Son iguales|La Luna es diez veces más ancha
1|¿Es cierto que el Sol es una estrella común, una «enana amarilla»?|Sí, es una estrella mediana|No, es la más grande|Es la más chica|No es una estrella
1|¿Es verdad que la luz del Sol tarda unos 8 minutos en llegar a la Tierra?|Sí, unos 8 minutos y 20 segundos|No, llega al instante|Tarda un día|Tarda un año
3|¿Es cierto que los astronautas dicen que el espacio tiene olor?|Sí, a metal caliente o carne asada|No, no huele a nada|Huele a flores|Huele a mar
3|¿Es verdad que en el espacio cuesta mucho eructar?|Sí, sin gravedad los gases no se separan de la comida|No, es igual|Se eructa más|Está prohibido
2|¿Es cierto que Venus es más caliente que Mercurio aunque está más lejos del Sol?|Sí, por su enorme efecto invernadero|No, Mercurio es el más caliente|Marte es el más caliente|Venus es helado
1|¿Es verdad que en Júpiter hay una tormenta más grande que la Tierra que dura siglos?|Sí, la Gran Mancha Roja|No, es un mito|Está en Marte|Dura una semana
3|¿Es cierto que en Urano cada estación dura unos 21 años?|Sí, porque gira «acostado» y tarda 84 años en dar la vuelta al Sol|No, duran 3 meses|No tiene estaciones|Duran un día
2|¿Es verdad que los gemelos idénticos tienen huellas digitales distintas?|Sí, siempre son distintas|No, son iguales|Solo cambian con la edad|No tienen huellas
1|¿Es cierto que el hueso más chico del cuerpo está en el oído?|Sí, el estribo|No, está en el pie|Está en la mano|Está en la nariz
3|¿Es verdad que tenemos casi tantos pelos por centímetro de piel como un chimpancé?|Sí, pero los nuestros son finos y cortos|No, tenemos cien veces menos|Tenemos el doble|No tenemos pelos en el cuerpo
3|¿Es cierto que la capa interna del estómago se renueva cada pocos días?|Sí, así no se digiere a sí mismo|No, nunca se renueva|Cada diez años|No tiene capa interna
2|¿Es verdad que un bebé nace con unos 300 huesos?|Sí, después se unen hasta quedar 206|No, nace con 206|Nace con 100|Nace con 500
1|¿Es cierto que la sangre es azul dentro de las venas?|No, siempre es roja; se ve azulada por la piel|Sí, hasta que toca el aire|Es verde|Es transparente
1|¿Es verdad que un chicle tragado queda 7 años en el estómago?|No, se elimina en pocos días|Sí, 7 años|Para siempre|Un mes exacto
2|¿Es cierto que leer con poca luz arruina la vista para siempre?|No, cansa la vista pero no la daña|Sí, deja ciego|La mejora|Solo a los chicos
3|¿Es verdad que el azúcar pone hiperactivos a los chicos?|No, los estudios no encontraron ese efecto|Sí, siempre|Solo el chocolate|Los hace dormir
1|¿Es cierto que afeitarse hace crecer el pelo más grueso?|No, es un mito|Sí, el doble de grueso|Le cambia el color|Hace que deje de crecer
2|¿Es verdad que los elefantes les tienen miedo a los ratones?|No hay pruebas: es un mito|Sí, les tienen pánico|Se los comen|Los adoran
1|¿Es cierto que una tortuga puede salir de su caparazón?|No, el caparazón es parte de su esqueleto|Sí, como un caracol|Solo de noche|Lo cambia cada año
2|¿Es verdad que las serpientes «huelen» con la lengua?|Sí, llevan olores a un órgano del paladar|No, la usan para comer|Oyen con la lengua|Ven con la lengua
3|¿Es cierto que los cocodrilos lagrimean mientras comen?|Sí, de ahí las «lágrimas de cocodrilo»|No, nunca lloran|Lloran de tristeza|No tienen lagrimales
2|¿Es verdad que los búhos no pueden mover los ojos?|Sí, por eso giran tanto la cabeza|No, los mueven mucho|Tienen cuatro ojos|Ven para atrás
2|¿Es cierto que un búho puede girar la cabeza unos 270 grados?|Sí, unos 270 grados|No, solo 90|Gira 360 completos|No la puede girar
1|¿Es verdad que los colibríes pueden volar hacia atrás?|Sí|No|Solo hacia abajo|Solo planeando
2|¿Es cierto que una abeja obrera muere si pica a una persona?|Sí, el aguijón queda clavado|No, nunca|Mueren todas las abejas al picar|Solo la reina muere
1|¿Es verdad que solo las hembras de mosquito pican?|Sí, necesitan sangre para los huevos|No, solo los machos|Pican los dos|Ninguno pica
2|¿Es cierto que una cucaracha puede vivir un tiempo sin cabeza?|Sí, más de una semana|No, muere al instante|Un segundo|Para siempre
3|¿Es verdad que el ajolote puede regenerar patas y hasta partes del corazón?|Sí, regenera muchos órganos|No, nada|Solo la cola|Solo la piel
2|¿Es cierto que la orca es un delfín?|Sí, es el delfín más grande|No, es una ballena|Es un tiburón|Es una foca
1|¿Es verdad que la ballena azul es el animal más grande que existió?|Sí, más que cualquier dinosaurio conocido|No, fue el T. rex|Fue el megalodón|Es el elefante
3|¿Es cierto que los pandas tienen una especie de «sexto dedo»?|Sí, un hueso de la muñeca para agarrar bambú|No|Tienen tres dedos|Tienen diez dedos por pata
2|¿Es verdad que los osos polares tienen la piel negra?|Sí, y el pelo es transparente|No, es blanca|Es rosada|Es verde
3|¿Es cierto que los hipopótamos sueltan un «sudor» rojizo?|Sí, una secreción que los protege del sol|No|Sudan azul|No sudan nada
3|¿Es verdad que las ovejas pueden reconocer caras?|Sí, recuerdan decenas de caras|No|Solo caras de ovejas|Solo colores
2|¿Es cierto que los caballos no pueden vomitar?|Sí, por cómo es su estómago|No, vomitan seguido|Solo los potrillos|Solo de noche
3|¿Es verdad que las ratas tampoco pueden vomitar?|Sí|No, vomitan mucho|Solo las blancas|Solo cuando duermen
3|¿Es cierto que la lengua de una ballena azul pesa como un elefante?|Sí, unas 2,7 toneladas|No, pesa un kilo|Pesa 100 toneladas|No tiene lengua
2|¿Es verdad que algunos tiburones viven más de 250 años?|Sí, el tiburón de Groenlandia|No, viven 30 años|El blanco vive mil años|Ninguno pasa los 10 años
2|¿Es cierto que hay un pez que caza insectos escupiéndoles agua?|Sí, el pez arquero|No|Usa una red|Escupe fuego
3|¿Es verdad que la «anguila eléctrica» no es una anguila?|Sí, es pariente de los peces cuchillo|No, es una anguila|Es una serpiente|Es un pulpo
2|¿Es cierto que las medusas no tienen cerebro ni corazón?|Sí|No|Tienen tres corazones|Tienen dos cerebros
2|¿Es verdad que algunos bambúes crecen casi un metro en un día?|Sí, cerca de 90 cm|No, 1 cm por año|Crecen 10 metros|No crecen
1|¿Es cierto que hay plantas que comen insectos?|Sí, como la atrapamoscas|No|Solo en los cuentos|Comen pájaros
3|¿Es verdad que la flor más grande del mundo huele a carne podrida?|Sí, la rafflesia|No, huele a rosas|No tiene olor|Huele a menta
2|¿Es cierto que las manzanas flotan en el agua?|Sí, una cuarta parte es aire|No, se hunden|Solo las verdes|Se disuelven
2|¿Es verdad que la vainilla sale de una orquídea?|Sí, de sus vainas|No, de un árbol|De una raíz|Siempre es artificial
3|¿Es cierto que el ananá tiene una enzima que «ataca» proteínas?|Sí, la bromelina; por eso pica en la lengua|No|Tiene alcohol|Tiene ácido sulfúrico
3|¿Es verdad que los pistachos amontonados pueden prenderse fuego solos?|Sí, en grandes cantidades pueden autoinflamarse|No|Solo con nafta|Explotan con agua
2|¿Es cierto que antes las zanahorias eran violetas o amarillas?|Sí, las naranjas se popularizaron después|No, siempre fueron naranjas|Eran azules|Eran negras
3|¿Es verdad que el kétchup se vendió como remedio en el siglo XIX?|Sí, en Estados Unidos|No, nunca|Era veneno|Era pintura
2|¿Es cierto que la primera Coca-Cola tenía algo de hoja de coca?|Sí, al principio|No, nunca|Tenía solo alcohol|Tenía solo café
1|¿Es verdad que la sandía es más del 90 % agua?|Sí, cerca del 92 %|No, el 20 %|La mitad|No tiene agua
3|¿Es cierto que la guerra más corta de la historia duró menos de una hora?|Sí, la anglo-zanzibariana de 1896|No, la más corta duró un año|Duró un día|Duró una semana
3|¿Es verdad que los antiguos egipcios usaban «almohadas» de piedra o madera?|Sí, reposacabezas duros|No|Eran de plumas|Eran de paja
3|¿Es cierto que el francés fue el idioma de la corte inglesa durante siglos?|Sí, después de la conquista normanda de 1066|No|Era el alemán|Siempre fue el inglés
2|¿Es verdad que los romanos usaban orina para lavar la ropa?|Sí, por el amoníaco|No|Usaban leche|Usaban vino
3|¿Es cierto que todavía había mamuts cuando se construyeron las pirámides de Egipto?|Sí, en la isla de Wrangel|No, se extinguieron mucho antes|Siguen vivos|Nunca existieron
2|¿Es verdad que Nintendo se fundó en el siglo XIX?|Sí, en 1889, haciendo naipes|No, en 1980|En el año 2000|En 1950, fabricando autos
3|¿Es cierto que uno de los primeros despertadores solo sonaba a las 4 de la mañana?|Sí, el de Levi Hutchins en 1787|No|Sonaba a mediodía|Nunca sonaba
2|¿Es verdad que la llama olímpica se enciende con la luz del Sol?|Sí, con un espejo curvo en Olimpia|No, con un fósforo|Con un rayo|Con un encendedor eléctrico
2|¿Es cierto que en la antigua Roma el púrpura era el color de los emperadores?|Sí, el tinte era carísimo|No|Era de los esclavos|Estaba prohibido para todos
2|¿Es verdad que los vikingos llegaron a América antes que Colón?|Sí, a Terranova hacia el año 1000|No|Llegaron en 1800|Nunca navegaron tan lejos
2|¿Es cierto que a Shakespeare se le atribuyen cientos de palabras inglesas?|Sí, inventó o popularizó muchas|No, ninguna|Escribía en latín|Solo inventó nombres
2|¿Es verdad que la Mona Lisa casi no tiene cejas?|Sí, casi no se ven|No, tiene cejas gruesas|Tiene bigote|Tiene anteojos
2|¿Es cierto que robaron la Mona Lisa del Louvre en 1911?|Sí, y apareció dos años después|No, nunca|Fue en 2001|Fue en Italia en 1990
1|¿Es verdad que Beethoven siguió componiendo estando sordo?|Sí, por ejemplo la Novena Sinfonía|No, dejó de componer|Era ciego|Nunca fue sordo
2|¿Es cierto que el tango es Patrimonio Cultural Inmaterial de la Humanidad?|Sí, desde 2009, junto con Uruguay|No|Solo el folclore|Desde 1910
2|¿Es verdad que la birome se patentó en Argentina?|Sí, Ladislao Biro la patentó en 1943|No, en Japón|En Francia|Nunca se patentó
2|¿Es cierto que en Argentina hay un pueblo que estuvo 25 años bajo el agua?|Sí, Villa Epecuén|No|Está en Chile|Estuvo bajo arena
3|¿Es verdad que Ushuaia es la ciudad más austral del mundo?|Se la llama así, aunque Puerto Williams (Chile) está más al sur|Sí, sin discusión|No, es Río Gallegos|No, es Punta Arenas
2|¿Es cierto que Argentina fue pionera en identificar personas por sus huellas digitales?|Sí, gracias a Juan Vucetich en 1891|No, fue Inglaterra|Fue Estados Unidos|Fue Japón
2|¿Es verdad que el primer largometraje animado del mundo fue argentino?|Sí, «El Apóstol» (1917) de Quirino Cristiani|No, fue Blancanieves|Fue japonés|Fue francés
2|¿Es cierto que en 1920 unos jóvenes transmitieron una ópera por radio desde una azotea porteña?|Sí, «los locos de la azotea»|No|Fue por televisión|Fue en 1980
1|¿Es verdad que hay un bosque petrificado en la Patagonia?|Sí, en Chubut y Santa Cruz|No|Solo en Brasil|Es de plástico
2|¿Es cierto que en Mercurio un año dura solo 88 días terrestres?|Sí|No, 365 días|1.000 días|10 días
3|¿Es verdad que el vidrio es un líquido que fluye muy despacio?|No, es un sólido; los vitrales viejos no «chorrearon»|Sí, fluye|Es un gas|Es un metal
3|¿Es cierto que el agua puede hervir y congelarse a la vez?|Sí, en su «punto triple»|No, nunca|Solo en la Luna|Solo con sal
2|¿Es verdad que el helio hace la voz más aguda porque el sonido viaja más rápido en él?|Sí|No, daña las cuerdas vocales|Es un mito|La vuelve más grave
2|¿Es cierto que el oro se puede comer?|Sí, en láminas finas se usa en postres|No, es tóxico|Solo derretido|Solo el oro blanco
2|¿Es verdad que un diamante y la mina de un lápiz son del mismo elemento?|Sí, carbono|No|El diamante es silicio|La mina es plomo
1|¿Es cierto que los lápices «de plomo» tienen plomo?|No, tienen grafito|Sí|Tienen estaño|Tienen plomo y carbón
2|¿Es verdad que hay más estrellas en el universo que granos de arena en todas las playas?|Sí, según las estimaciones|No|Hay muchas menos|Son exactamente iguales
3|¿Es cierto que doblar un papel 42 veces daría un grosor mayor que la distancia a la Luna?|Sí, en teoría|No|Haría falta doblarlo mil veces|Llegaría a Marte
3|¿Es verdad que entre 23 personas es más probable que no que dos cumplan años el mismo día?|Sí, la probabilidad supera el 50 %|No, es casi imposible|Hacen falta 365 personas|Hacen falta 100 personas
3|¿Es cierto que 0,999… (con nueves infinitos) es igual a 1?|Sí, son el mismo número|No, es menor|Es mayor|Ese número no existe
3|¿Es verdad que hay infinitos más grandes que otros?|Sí, lo demostró Georg Cantor|No, hay uno solo|El infinito no existe|Solo en filosofía
2|¿Es cierto que Canadá es el país con la costa más larga del mundo?|Sí|No, es Chile|Es Australia|Es Rusia
2|¿Es verdad que en algunas zonas del desierto de Atacama casi nunca llovió en la historia registrada?|Sí|No, llueve mucho|Está en Bolivia|Es un desierto de hielo
1|¿Es cierto que Estambul está en dos continentes?|Sí, en Europa y en Asia|No|Solo en Asia|Solo en Europa
2|¿Es verdad que la bandera de Nepal no es rectangular?|Sí, son dos triángulos|No|Es redonda|Nepal no tiene bandera
2|¿Es cierto que la bandera de Paraguay es distinta de cada lado?|Sí, el escudo cambia de una cara a la otra|No, es igual|Es la de Uruguay|No tiene escudo
1|¿Es verdad que el salar de Uyuni se vuelve un espejo gigante cuando llueve?|Sí|No|Está en Chile|Es un lago de agua dulce
1|¿Es cierto que en el norte de Noruega hay días de verano en que el sol no se pone?|Sí, el «sol de medianoche»|No|Solo en invierno|Pasa en Brasil
3|¿Es verdad que el lago Baikal tiene cerca de un quinto del agua dulce superficial del mundo?|Sí, alrededor del 20 %|No, el 1 %|El 90 %|No es de agua dulce
2|¿Es cierto que el primer mouse de computadora era de madera?|Sí, el de Douglas Engelbart|No, de plástico|De metal|De vidrio
3|¿Es verdad que el código QR se inventó para la industria automotriz?|Sí, en Japón, en 1994|No, para supermercados|Para bancos|Para museos
3|¿Es cierto que el primer sitio web de la historia todavía se puede visitar?|Sí, el CERN lo restauró|No, se perdió|Era de la NASA|Nunca existió
3|¿Es verdad que la primera foto de una persona fue casi por accidente?|Sí, un señor que se lustraba los zapatos en París en 1838|No, fue un retrato posado|Fue en 1950|Fue de un astronauta
2|¿Es cierto que en la Luna hay «lunamotos»?|Sí, temblores lunares|No|Solo en Marte|Solo de noche
3|¿Es verdad que en la Luna quedaron espejos que todavía se usan?|Sí, para medir la distancia con láser|No|Se rompieron|Están en Marte
2|¿Es cierto que el corazón de un colibrí puede latir más de 1.000 veces por minuto?|Sí, hasta unas 1.200|No, 60 veces|10 veces|No tiene corazón
3|¿Es verdad que un gato tiene más de 30 músculos en cada oreja?|Sí, unos 32|No, 2|Ninguno|300
3|¿Es cierto que la nariz de un perro tiene cientos de millones de receptores de olor?|Sí, cerca de 300 millones|No, menos que la humana|Unos 100|No tiene receptores
1|¿Es verdad que las arañas no son insectos?|Sí, son arácnidos|No, son insectos|Son crustáceos|Son reptiles
2|¿Es cierto que los escorpiones brillan con luz ultravioleta?|Sí, se ven verde azulados|No|Se vuelven invisibles|Se ponen rojos
2|¿Es verdad que la seda de araña es más resistente que el acero del mismo grosor?|Sí, en proporción|No, es más frágil que el papel|Es de metal|Es igual que el algodón
2|¿Es cierto que algunos loros pueden vivir más de 60 años?|Sí, como guacamayos y cacatúas|No, viven 2 años|Viven 10 años|Viven 300 años
2|¿Es verdad que algunos cuervos fabrican y usan herramientas?|Sí, ramitas para sacar insectos|No|Solo los loros|Usan martillos
3|¿Es cierto que el guepardo no puede rugir?|Sí, maúlla y ronronea|No, ruge fuerte|Ladra|Es mudo
2|¿Es verdad que en una manada de leones cazan sobre todo las leonas?|Sí|No, los machos|Los cachorros|Otros animales cazan para ellos
3|¿Es cierto que reímos mucho más acompañados que solos?|Sí, hasta unas 30 veces más|No, igual|Solos reímos más|Nunca reímos solos
1|¿Es verdad que el esmalte de los dientes es lo más duro del cuerpo?|Sí|No, el hueso|Las uñas|El pelo
2|¿Es cierto que el esmalte de los dientes no se regenera?|Sí, por eso hay que cuidarlo|No, se regenera cada año|Crece como las uñas|Se cambia con los dientes de leche siempre
3|¿Es verdad que la Gran Muralla China no es una sola muralla?|Sí, son muchos tramos de distintas épocas|No, es una sola pared continua|Es de madera|Es un solo muro de 100 km
2|¿Es cierto que el Everest tiene conexión a internet en su campamento base?|Sí, hay señal de celular y wifi|No, nunca|Solo radio|Solo en la cima
3|¿Es verdad que en la ciudad japonesa de Nara hay ciervos que hacen reverencias?|Sí, «se inclinan» para pedir galletas|No, es un mito|Son monos, no ciervos|Está en China
3|¿Es verdad que el sonido de los dinosaurios en las películas no es real?|Sí, se inventa mezclando sonidos de animales actuales|No, se grabaron fósiles|Se sabe exactamente|Son voces humanas
## acertijos
1|Blanco por dentro, verde por fuera; si quieres que te lo diga, espera.|La pera|La palta|La sandía|El limón
1|Tiene dientes y no come, tiene cabeza y no es hombre. ¿Qué es?|El ajo|El peine|La sierra|El serrucho
1|Oro parece, plata no es. ¿Qué es?|El plátano|El limón|La naranja|El oro falso
1|Vuela sin alas, silba sin boca, pega sin manos y no se ve.|El viento|El pájaro|El avión|La pelota
1|Cuanto más le quitas, más grande es. ¿Qué es?|Un agujero|Una montaña|Un globo|Una torta
1|Tiene agujas y no cose, tiene números y no es calculadora.|El reloj|El cactus|El teléfono|El libro
1|Me rompo si me nombras. ¿Quién soy?|El silencio|El vidrio|El secreto|El hielo
1|Tiene ojos y no ve, tiene agua y no la bebe, tiene carne y no la come.|El coco|La papa|El pez|La ostra
1|Sube y baja, pero no se mueve. ¿Qué es?|La escalera|El ascensor|El columpio|La pelota
1|Tengo hojas y no soy árbol, tengo lomo y no soy caballo.|El libro|La lechuga|La planta|La silla
1|Una vieja con un diente que llama a toda la gente.|La campana|La abuela|La radio|El timbre
1|Lana sube, lana baja. ¿Qué es?|La navaja|La oveja|El ovillo|La bufanda
1|¿Qué cosa cuanto más se seca más se moja?|La toalla|La ropa|El paraguas|La esponja
2|¿Cuántos meses tienen 28 días?|Todos|Uno|Dos|Ninguno
2|Si hay 3 manzanas y sacás 2, ¿cuántas tenés vos?|2|1|3|0
2|El papá de Juan tiene tres hijos: Pedro, Pablo y... ¿quién?|Juan|Pepe|Paco|Pancho
2|¿Qué pesa más, un kilo de plumas o un kilo de hierro?|Pesan lo mismo|El hierro|Las plumas|Depende del viento
2|Un granjero tiene 17 ovejas y se le mueren todas menos 9. ¿Cuántas quedan?|9|8|17|0
2|Si un avión se estrella justo en la frontera, ¿dónde entierran a los sobrevivientes?|A los sobrevivientes no se los entierra|En el país de origen|En el país de destino|En la frontera
2|¿Qué tiene un cuello pero no cabeza?|Una botella|Un pato|Una jirafa|Un abrigo sin capucha
2|Si me tenés, querés compartirme; si me compartís, ya no me tenés. ¿Qué soy?|Un secreto|Un caramelo|Una idea|Un abrazo
2|¿Qué se puede atrapar pero nunca lanzar?|Un resfrío|Una pelota|Un pez|Una piedra
2|Un hombre empuja su auto hasta un hotel y dice que está en bancarrota. ¿Qué está haciendo?|Jugando al Monopoly|Vendiendo el auto|Pidiendo ayuda|Mudándose
2|En una carrera pasás al que va segundo. ¿En qué puesto quedás?|Segundo|Primero|Tercero|Último
2|¿Qué número sigue? 2, 4, 8, 16, ...|32|24|20|18
2|¿Qué número sigue? 1, 1, 2, 3, 5, 8, ...|13|11|12|16
2|¿Qué número sigue? 1, 4, 9, 16, 25, ...|36|30|35|49
2|¿Qué letra sigue? A, C, E, G, ...|I|H|J|K
2|¿Qué letra sigue? E, F, M, A, M, J, J, ... (meses)|A|S|O|D
2|Si 5 máquinas hacen 5 piezas en 5 minutos, ¿cuánto tardan 100 máquinas en hacer 100 piezas?|5 minutos|100 minutos|20 minutos|1 minuto
2|Un ladrillo pesa 1 kilo más medio ladrillo. ¿Cuánto pesa el ladrillo?|2 kilos|1,5 kilos|1 kilo|3 kilos
2|¿Qué tiene ciudades pero no casas, ríos pero no agua y bosques pero no árboles?|Un mapa|Un libro|Una pintura|Un sueño
2|¿Qué sube cuando la lluvia baja?|El paraguas|El río|La temperatura|El barro
2|Si lo das vuelta, sigue siendo igual: ¿qué número de tres cifras entre estos es capicúa?|121|123|210|132
2|¿Cuál es el número que multiplicado por cualquier otro da siempre el mismo resultado?|0|1|10|100
3|Un bate y una pelota cuestan $110 en total. El bate cuesta $100 más que la pelota. ¿Cuánto cuesta la pelota?|$5|$10|$1|$15
3|Si un nenúfar duplica su tamaño cada día y tarda 48 días en cubrir el lago, ¿cuándo cubre la mitad?|El día 47|El día 24|El día 12|El día 46
3|¿Cuántos animales de cada especie llevó Moisés en el arca?|Ninguno: fue Noé|Dos|Siete|Uno
3|Tenés un fósforo y entrás a un cuarto oscuro con una vela, una lámpara de aceite y una estufa. ¿Qué encendés primero?|El fósforo|La vela|La lámpara|La estufa
3|Una madre tiene 4 hijas y cada hija tiene un hermano. ¿Cuántos hijos tiene en total?|5|8|4|6
3|Si 3 gatos cazan 3 ratones en 3 minutos, ¿cuántos gatos cazan 100 ratones en 100 minutos?|3|100|33|300
3|¿Qué número sigue? 3, 6, 11, 18, 27, ...|38|36|35|40
3|¿Qué número sigue? 1, 2, 6, 24, 120, ...|720|240|600|144
3|¿Qué número sigue? 2, 3, 5, 7, 11, 13, ...|17|15|14|19
3|Un reloj marca las 3:15. ¿Qué ángulo forman las agujas, aproximadamente?|7,5 grados|0 grados|15 grados|90 grados
3|¿Cuántas veces aparece el dígito 9 entre el 1 y el 100?|20|10|11|19
3|Si un huevo tarda 10 minutos en hervir, ¿cuánto tardan 5 huevos juntos en la misma olla?|10 minutos|50 minutos|5 minutos|25 minutos
3|Un caracol sube 3 metros de día y resbala 2 de noche en un pozo de 10 metros. ¿En cuántos días sale?|8|10|7|5
3|Un tren eléctrico va hacia el norte y el viento sopla hacia el sur. ¿Hacia dónde va el humo?|Ninguno: es eléctrico|Al sur|Al norte|Hacia arriba
3|Juan tiene el doble de edad que Ana. Si Ana tiene 10, ¿qué edad tendrá Juan cuando Ana tenga 20?|30|40|20|25
1|Lleva su casa a cuestas y deja un camino de baba. ¿Quién es?|El caracol|La tortuga|La babosa|El cangrejo
1|Redondo, redondo, barril sin fondo. ¿Qué es?|El anillo|La rueda|El balde|La pelota
1|Soy alta y delgada, tengo un ojo y hago vestidos. ¿Qué soy?|La aguja|La tijera|El dedal|La máquina
1|Agua pasa por mi casa, cate de mi corazón...|El aguacate|El agua|El río|La casa
1|Tiene patas y no camina, tiene respaldo y no es cama.|La silla|La mesa|El sillón de jardín|La escalera
1|Vuela de noche, duerme de día y nunca verás plumas en ala mía.|El murciélago|La lechuza|El búho|La polilla
1|Cuanto más caliente, más fresco y crujiente. ¿Qué es?|El pan|El helado|La sopa|El hielo
1|Muchas lamparitas muy bien colgaditas, siempre encendidas y nadie las quita.|Las estrellas|Las luces de Navidad|Los faroles|Las velas
1|Dos hermanos muy unidos, que van siempre al mismo paso, uno delante del otro.|Los pies|Los ojos|Las orejas|Las manos
2|¿Qué palabra se escribe mal en todos los diccionarios?|"Mal"|"Error"|"Incorrecto"|"Ortografía"
2|Si me das vuelta, valgo menos. ¿Qué número soy?|9|6|8|0
2|¿Qué se rompe sin tocarlo?|Una promesa|Un vaso|Un plato|Una ventana
2|¿Qué es lo que tiene muchas llaves pero no abre ninguna puerta?|Un piano|Un llavero|Un portero|Un cerrajero
2|¿Qué va hacia arriba y hacia abajo sin moverse?|La temperatura|El ascensor|El yo-yo|El avión
2|Tiene un ojo y no ve, vive en el mar y gira. ¿Qué es?|Un huracán|Un pez|Un submarino|Una ola
2|¿Qué número sigue? 10, 20, 40, 80, ...|160|100|120|180
2|¿Qué número sigue? 100, 90, 81, 73, ...|66|64|65|70
2|¿Qué número sigue? 1, 3, 6, 10, 15, ...|21|20|25|18
2|¿Qué número sigue? 5, 10, 20, 35, ...|55|50|45|60
2|¿Qué número falta? 2, 4, _, 8, 10|6|5|7|9
2|Si ayer fue lunes, ¿qué día será pasado mañana?|Jueves|Miércoles|Viernes|Martes
2|Si hoy es sábado, ¿qué día fue anteayer?|Jueves|Viernes|Miércoles|Domingo
2|Un padre y su hijo tienen juntos 36 años. El padre tiene 30 más. ¿Cuántos tiene el hijo?|3|6|5|4
2|¿Cuántos cumpleaños tiene una persona promedio?|Uno solo; lo demás son aniversarios|Uno por año|Ninguno|Dos
2|Tengo 10 peces y se ahogan 4. ¿Cuántos quedan?|10, los peces no se ahogan|6|4|0
2|En una pecera hay 5 peces. Uno se muere. ¿Cuántos peces hay en la pecera?|5|4|6|0
2|Un gallo pone un huevo en el techo. ¿Hacia qué lado cae?|Los gallos no ponen huevos|A la derecha|A la izquierda|Al medio
3|Tres amigos pagan $30 por un cuarto. Devuelven $5, ellos se quedan $3 y dan $2 de propina. ¿Dónde está el peso "perdido"?|No falta nada: la cuenta está mal planteada|Lo tiene el hotel|Lo tiene el botones|Se perdió en el cambio
3|¿Cuántas veces se puede restar 5 de 25?|Una: después ya es 20|Cinco|Cuatro|Infinitas
3|Si un ladrillo pesa 2 kilos y medio ladrillo, ¿cuánto pesa un ladrillo y medio?|6 kilos|3 kilos|4,5 kilos|5 kilos
3|Un hombre mira un retrato y dice: "No tengo hermanos, pero el padre de ese hombre es hijo de mi padre". ¿Quién es?|Su hijo|Él mismo|Su padre|Su sobrino
3|¿Qué número sigue? 1, 11, 21, 1211, 111221, ...|312211|122111|112211|1112221
3|¿Qué número sigue? 2, 6, 12, 20, 30, ...|42|40|36|44
3|¿Qué número sigue? 1, 8, 27, 64, ...|125|100|81|216
3|¿Qué número sigue? 0, 1, 3, 7, 15, ...|31|30|23|29
3|¿Qué número sigue? 4, 9, 16, 25, 36, ...|49|45|42|64
3|¿Cuántos cuadrados hay en un tablero de 2 por 2 casillas, contando todos los tamaños?|5|4|6|8
3|¿Cuántos triángulos ves en un triángulo dividido por una línea desde un vértice al lado opuesto?|3|2|4|1
3|Una tela de 10 metros se corta en trozos de 1 metro, un corte por día. ¿Cuántos días tarda?|9|10|11|5
3|Hay 3 cajas: una con manzanas, otra con naranjas y otra mezclada, todas mal etiquetadas. ¿De cuál sacás una fruta para acomodar todas?|De la etiquetada "mezcla"|De la de manzanas|De la de naranjas|Hay que abrir las tres
3|Si 2 personas tardan 2 horas en cavar 2 pozos, ¿cuántas personas cavan 4 pozos en 2 horas?|4|2|8|6
3|Un estanque se llena con una canilla en 3 horas y con otra en 6. ¿Cuánto tardan juntas?|2 horas|4,5 horas|1 hora|3 horas
3|Un auto recorre 60 km a 60 km/h y vuelve a 30 km/h. ¿Cuál fue la velocidad promedio?|40 km/h|45 km/h|50 km/h|35 km/h
3|¿Cuántos meses tienen 31 días?|7|6|5|8
3|¿Qué hora es 100 horas después de las 10 de la mañana de hoy?|Las 2 de la tarde|Las 10 de la noche|Las 4 de la tarde|Las 6 de la mañana
3|Si el lunes es el día 1 de un mes de 30 días, ¿qué día de la semana es el 30?|Martes|Lunes|Miércoles|Domingo
3|Tenés que cruzar un río con un lobo, una cabra y una lechuga. ¿Qué cruzás primero?|La cabra|El lobo|La lechuga|Los tres juntos
## provincias
1|¿En qué provincia está Mar del Plata?|Buenos Aires|Río Negro|Chubut|Entre Ríos
1|¿En qué provincia está Ushuaia?|Tierra del Fuego|Santa Cruz|Chubut|Río Negro
1|¿En qué provincia está Villa Carlos Paz?|Córdoba|San Luis|Santa Fe|La Rioja
1|¿En qué provincia está Rosario?|Santa Fe|Buenos Aires|Entre Ríos|Córdoba
2|¿En qué provincia está El Calafate?|Santa Cruz|Chubut|Tierra del Fuego|Neuquén
2|¿En qué provincia está Puerto Madryn?|Chubut|Río Negro|Santa Cruz|Buenos Aires
2|¿En qué provincia está San Martín de los Andes?|Neuquén|Río Negro|Chubut|Mendoza
2|¿En qué provincia está Cafayate, famosa por el vino torrontés?|Salta|Tucumán|Jujuy|Catamarca
2|¿En qué provincia está Purmamarca?|Jujuy|Salta|Catamarca|Tucumán
2|¿En qué provincia está Talampaya?|La Rioja|San Juan|Catamarca|Mendoza
2|¿En qué provincia está Ischigualasto?|San Juan|La Rioja|Mendoza|San Luis
2|¿En qué provincia están los Esteros del Iberá?|Corrientes|Misiones|Chaco|Entre Ríos
2|¿En qué provincia está Termas de Río Hondo?|Santiago del Estero|Tucumán|Salta|Catamarca
2|¿En qué provincia está Colón, a orillas del río Uruguay?|Entre Ríos|Corrientes|Buenos Aires|Misiones
2|¿En qué provincia está Las Leñas?|Mendoza|Neuquén|San Juan|Río Negro
2|¿En qué provincia está Tafí del Valle?|Tucumán|Salta|Catamarca|Jujuy
2|¿En qué provincia está Merlo, conocida por su microclima?|San Luis|Córdoba|San Juan|La Rioja
2|¿Qué provincia limita con Chile, Bolivia y Paraguay a la vez?|Salta|Jujuy|Formosa|Catamarca
2|¿Qué provincia es la más austral del continente americano?|Tierra del Fuego|Santa Cruz|Chubut|Río Negro
3|¿Qué provincia tiene el Parque Nacional El Impenetrable?|Chaco|Formosa|Santiago del Estero|Salta
3|¿En qué provincia está el Bañado La Estrella?|Formosa|Chaco|Corrientes|Santa Fe
3|¿En qué provincia está la reserva Laguna Llancanelo?|Mendoza|San Juan|Neuquén|La Pampa
3|¿En qué provincia está el Parque Nacional Lihué Calel?|La Pampa|Río Negro|San Luis|Buenos Aires
3|¿En qué provincia está la ciudad de Tandil?|Buenos Aires|Córdoba|La Pampa|Santa Fe
3|¿En qué provincia está Trelew?|Chubut|Río Negro|Santa Cruz|Neuquén
3|¿En qué provincia está Cipolletti?|Río Negro|Neuquén|La Pampa|Chubut
3|¿En qué provincia está la ciudad de Río Cuarto?|Córdoba|San Luis|Santa Fe|La Pampa
3|¿Qué provincia tiene costa sobre el río de la Plata y el mar?|Buenos Aires|Entre Ríos|Río Negro|Santa Fe
3|¿En qué provincia está Fiambalá, con médanos y termas?|Catamarca|La Rioja|Salta|Tucumán
3|¿En qué provincia está Caleta Olivia?|Santa Cruz|Chubut|Tierra del Fuego|Río Negro
3|¿En qué provincia está el volcán Lanín?|Neuquén|Río Negro|Mendoza|Chubut
1|¿En qué provincia está la ciudad de Córdoba?|Córdoba|Santa Fe|San Luis|Mendoza
1|¿En qué provincia está San Rafael?|Mendoza|San Juan|San Luis|Neuquén
1|¿En qué provincia está Villa Gesell?|Buenos Aires|Entre Ríos|Río Negro|La Pampa
1|¿En qué provincia está Gualeguaychú?|Entre Ríos|Corrientes|Santa Fe|Misiones
1|¿En qué provincia está Puerto Iguazú?|Misiones|Corrientes|Formosa|Chaco
1|¿En qué provincia está El Bolsón?|Río Negro|Chubut|Neuquén|Santa Cruz
1|¿En qué provincia está Necochea?|Buenos Aires|Río Negro|La Pampa|Chubut
2|¿En qué provincia está Esquel?|Chubut|Río Negro|Neuquén|Santa Cruz
2|¿En qué provincia está Comodoro Rivadavia?|Chubut|Santa Cruz|Río Negro|Tierra del Fuego
2|¿En qué provincia está Villa La Angostura?|Neuquén|Río Negro|Chubut|Mendoza
2|¿En qué provincia está El Chaltén?|Santa Cruz|Chubut|Tierra del Fuego|Neuquén
2|¿En qué provincia está Río Grande?|Tierra del Fuego|Santa Cruz|Chubut|Río Negro
2|¿En qué provincia está Bahía Blanca?|Buenos Aires|La Pampa|Río Negro|Chubut
2|¿En qué provincia está Concordia?|Entre Ríos|Corrientes|Santa Fe|Buenos Aires
2|¿En qué provincia está Reconquista?|Santa Fe|Chaco|Corrientes|Entre Ríos
2|¿En qué provincia está Rafaela?|Santa Fe|Córdoba|Santiago del Estero|Entre Ríos
2|¿En qué provincia está Villa María?|Córdoba|Santa Fe|San Luis|La Pampa
2|¿En qué provincia está Alta Gracia, con la casa de la infancia del Che?|Córdoba|San Luis|Tucumán|Santa Fe
2|¿En qué provincia está Tilcara?|Jujuy|Salta|Catamarca|Tucumán
2|¿En qué provincia está Humahuaca?|Jujuy|Salta|Tucumán|Catamarca
2|¿En qué provincia está San Antonio de los Cobres?|Salta|Jujuy|Catamarca|La Rioja
2|¿En qué provincia está Chilecito?|La Rioja|Catamarca|San Juan|Mendoza
2|¿En qué provincia está Belén, la "cuna del poncho"?|Catamarca|La Rioja|Salta|Tucumán
2|¿En qué provincia está Goya?|Corrientes|Entre Ríos|Chaco|Misiones
2|¿En qué provincia está Oberá?|Misiones|Corrientes|Chaco|Formosa
2|¿En qué provincia está Presidencia Roque Sáenz Peña?|Chaco|Formosa|Santiago del Estero|Santa Fe
2|¿En qué provincia está General Pico?|La Pampa|Buenos Aires|Córdoba|San Luis
2|¿En qué provincia está Villa Mercedes?|San Luis|Córdoba|Mendoza|San Juan
2|¿En qué provincia está Malargüe?|Mendoza|Neuquén|San Juan|La Pampa
2|¿En qué provincia está Valle Fértil?|San Juan|La Rioja|San Luis|Catamarca
3|¿Qué provincia tiene como capital a Viedma, frente a Carmen de Patagones?|Río Negro|Buenos Aires|Chubut|La Pampa
3|¿Qué provincia argentina fue la última en convertirse en provincia, en 1990?|Tierra del Fuego|Santa Cruz|Neuquén|Misiones
3|¿Qué provincia llama "partidos" a sus divisiones?|Buenos Aires|Córdoba|Santa Fe|Entre Ríos
3|¿Qué provincia limita con más provincias argentinas?|Córdoba|Buenos Aires|Santiago del Estero|La Pampa
3|¿Qué provincia es atravesada por el río Dulce?|Santiago del Estero|Tucumán|Catamarca|Córdoba
3|¿Qué provincia tiene la represa de El Chocón?|Neuquén, en el límite con Río Negro|Mendoza|San Juan|Chubut
3|¿Qué provincia tiene la represa de Yacyretá en su costa?|Corrientes|Misiones|Entre Ríos|Formosa
3|¿Qué provincia es la más pequeña del país?|Tucumán|Misiones|Jujuy|Catamarca
3|¿Qué provincia es conocida como "el jardín de la República"?|Tucumán|Mendoza|Misiones|Entre Ríos
3|¿Qué provincia es conocida como "la Madre de Ciudades"?|Santiago del Estero|Córdoba|Tucumán|Salta
3|¿Qué provincia es llamada "la Linda"?|Salta|Jujuy|Mendoza|San Luis
3|¿Qué provincia es conocida por la "Fiesta Nacional del Sol"?|San Juan|Mendoza|La Rioja|Catamarca
3|¿Qué provincia es famosa por la Fiesta del Inmigrante en Oberá?|Misiones|Entre Ríos|Corrientes|Chaco
3|¿Qué provincia tiene el lago Nahuel Huapi compartido?|Río Negro y Neuquén|Chubut y Río Negro|Mendoza y Neuquén|Santa Cruz y Chubut
3|¿Qué provincia patagónica tiene como capital a Rawson aunque Trelew es más grande?|Chubut|Santa Cruz|Río Negro|Neuquén
3|¿Qué provincia tiene la ciudad de Pinamar?|Buenos Aires|Río Negro|Entre Ríos|Chubut
3|¿En qué provincia está la ciudad de Zapala?|Neuquén|Río Negro|Mendoza|Chubut
3|¿En qué provincia está Sierra de la Ventana?|Buenos Aires|La Pampa|Córdoba|San Luis
3|¿En qué provincia está La Cumbrecita, pueblo peatonal?|Córdoba|San Luis|Tucumán|Mendoza
## historietas
1|¿Qué niña argentina de historieta odia la sopa?|Mafalda|Clemente|Patoruzito|Isidorito
1|¿Qué personaje de Caloi era un pájaro sin brazos fanático del fútbol?|Clemente|Patoruzú|Inodoro Pereyra|Boogie
1|¿Qué ratón de dibujos animados tiene orejas redondas y es símbolo de Disney?|Mickey Mouse|Jerry|Speedy González|Stuart Little
1|¿Qué gato y ratón se persiguen en dibujos clásicos de MGM?|Tom y Jerry|Silvestre y Tweety|Garfield y Odie|Félix y Mickey
1|¿Qué conejo dice "¿Qué hay de nuevo, viejo?"|Bugs Bunny|Pato Lucas|Porky|Roger Rabbit
1|¿Qué familia prehistórica animada vive en Piedradura?|Los Picapiedra|Los Simpson|Los Supersónicos|Los Pitufos
1|¿Qué familia animada vive en el futuro con autos voladores?|Los Supersónicos|Los Picapiedra|Los Simpson|Los Increíbles
1|¿Qué seres azules de dibujos viven en hongos?|Los Pitufos|Los Minions|Los Fraggle|Los Teletubbies
1|¿Qué perro de historieta duerme sobre su casita y tiene un amigo pájaro llamado Emilio?|Snoopy|Pluto|Odie|Scooby-Doo
1|¿Qué perro de dibujos resuelve misterios con Shaggy?|Scooby-Doo|Snoopy|Pluto|Goofy
1|¿Qué gato naranja de historieta ama la lasaña y odia los lunes?|Garfield|Silvestre|Tom|Félix
1|¿Qué esponja vive en una piña bajo el mar?|Bob Esponja|Patricio|Calamardo|Plankton
1|¿Qué superhéroe usa capa roja y una S en el pecho?|Superman|Batman|Flash|Linterna Verde
2|¿Qué indio de historieta argentina creó Dante Quinterno?|Patoruzú|Isidoro Cañones|Upa|Clemente
2|¿Cómo se llama el padrino porteño y vividor de Patoruzú?|Isidoro Cañones|Upa|Chacha|Ñancul
2|¿Qué amiga de Mafalda solo piensa en casarse y tener hijos?|Susanita|Libertad|Guille|Miguelito
2|¿Cómo se llama el hermanito menor de Mafalda?|Guille|Felipe|Manolito|Miguelito
2|¿Qué amigo de Mafalda es hijo de un almacenero y ama el dinero?|Manolito|Felipe|Miguelito|Guille
2|¿Qué gaucho de historieta creó Roberto Fontanarrosa con su perro Mendieta?|Inodoro Pereyra|Martín Fierro|Patoruzú|Juan Moreira
2|¿Qué historieta argentina de ciencia ficción trata de una nevada mortal en Buenos Aires?|El Eternauta|Mort Cinder|Nippur de Lagash|Sargento Kirk
2|¿Qué revista argentina de humor gráfico fue fundada en 1904 y publicó dibujos de época?|Caras y Caretas|Hum®|Billiken|Tía Vicenta
2|¿Qué revista infantil argentina existe desde 1919?|Billiken|Anteojito|Genios|Patoruzito
2|¿Qué personaje de García Ferré era un niño con anteojos gigantes?|Anteojito|Hijitus|Petete|Larguirucho
2|¿Qué superhéroe de García Ferré se transforma en Super Hijitus?|Hijitus|Anteojito|Neurus|Pucho
2|¿Qué villano de Hijitus tiene un cerebro grande?|El Profesor Neurus|Larguirucho|Pucho|Boogie
2|¿Qué personaje enseñaba con "El libro gordo"?|Petete|Anteojito|Hijitus|Calculín
2|¿Qué superhéroe es Bruce Wayne?|Batman|Superman|Iron Man|Green Arrow
2|¿Qué superhéroe es Peter Parker?|Spider-Man|Daredevil|Ant-Man|Flash
2|¿Qué superhéroe es Clark Kent?|Superman|Batman|Shazam|Aquaman
2|¿Qué superhéroe es Tony Stark?|Iron Man|Capitán América|Hulk|Thor
2|¿Qué superheroína es princesa amazona?|La Mujer Maravilla|Batichica|Supergirl|Viuda Negra
2|¿Qué material debilita a Superman?|La kryptonita|El oro|El vibranium|El adamantium
2|¿De qué metal es el escudo del Capitán América?|Vibranium|Adamantium|Kryptonita|Titanio
2|¿Qué mutante tiene garras de adamantium?|Wolverine|Cíclope|Magneto|Tormenta
2|¿Qué editorial publica a Spider-Man y los X-Men?|Marvel|DC|Image|Dark Horse
2|¿Qué editorial publica a Batman y Superman?|DC|Marvel|Image|Archie
2|¿Qué galo de historieta tiene un amigo gordo que cayó en la poción mágica?|Astérix|Tintín|Lucky Luke|Spirou
2|¿Qué reportero belga de historieta tiene un perro llamado Milú?|Tintín|Astérix|Spirou|Lucky Luke
2|¿Qué vaquero de historieta dispara más rápido que su sombra?|Lucky Luke|El Llanero Solitario|Tex|Blueberry
2|¿Qué marinero come espinaca para hacerse fuerte?|Popeye|Brutus|Pafnuto|Olivia
2|¿Qué personaje de dibujos dice "¡Bip bip!" y escapa de un coyote?|El Correcaminos|Speedy González|Tweety|El Pájaro Loco
2|¿Qué pato de Disney es famoso por su mal humor y su habla rara?|El Pato Donald|El Pato Lucas|Rico McPato|Darkwing Duck
2|¿Qué pato millonario de Disney nada en monedas?|Rico McPato|Donald|Daisy|Lucas
3|¿Qué dibujante argentino creó Nippur de Lagash con Robin Wood?|Lucho Olivera|Alberto Breccia|Solano López|Carlos Trillo
3|¿Qué dibujante argentino ilustró Mort Cinder con guion de Oesterheld?|Alberto Breccia|Francisco Solano López|Hugo Pratt|José Muñoz
3|¿Qué dibujante italiano que vivió en Argentina creó a Corto Maltés?|Hugo Pratt|Milo Manara|Guido Crepax|Sergio Toppi
3|¿Qué historieta de Divito mostraba "chicas" de figura exagerada?|Las chicas de Divito|Mafalda|Boogie|Clemente
3|¿Qué revista de humor argentina de los años 50 y 60 dirigía Landrú?|Tía Vicenta|Rico Tipo|Hum®|Satiricón
3|¿Qué dibujante argentino creó a Boogie el aceitoso, un matón cínico?|Roberto Fontanarrosa|Quino|Caloi|Crist
3|¿En qué año apareció Mafalda por primera vez en la prensa?|1964|1950|1973|1982
3|¿En qué año se dejó de publicar Mafalda como tira regular?|1973|1964|1983|1990
3|¿En qué ciudad nació Quino?|Mendoza|Buenos Aires|Rosario|Córdoba
3|¿En qué ciudad nació Roberto Fontanarrosa?|Rosario|Buenos Aires|Córdoba|Santa Fe
3|¿Qué película argentina de animación de 1917 fue el primer largometraje animado del mundo?|El Apóstol|Upa en apuros|Peludópolis|Mafalda
3|¿Qué historietista estadounidense creó a Charlie Brown?|Charles M. Schulz|Jim Davis|Bill Watterson|Stan Lee
3|¿Qué historieta tiene a un niño, Calvin, y su tigre de peluche?|Calvin y Hobbes|Peanuts|Garfield|Dennis
3|¿Qué guionista de Marvel creó a Spider-Man junto a Steve Ditko?|Stan Lee|Jack Kirby|Bob Kane|Frank Miller
3|¿Qué dibujante creó a Batman junto a Bill Finger?|Bob Kane|Stan Lee|Jerry Siegel|Will Eisner
3|¿En qué año apareció Superman por primera vez?|1938|1950|1962|1925
3|¿Qué manga y anime tiene a Goku como protagonista?|Dragon Ball|Naruto|One Piece|Pokémon
3|¿Qué ninja de anime quiere ser Hokage?|Naruto|Goku|Luffy|Ichigo
3|¿Qué pirata de anime tiene un cuerpo de goma?|Luffy|Naruto|Zoro|Goku
3|¿Qué estudio japonés hizo Mi vecino Totoro?|Studio Ghibli|Toei|Madhouse|Pixar
3|¿Qué historieta argentina protagoniza un guerrero sumerio en la antigua Mesopotamia?|Nippur de Lagash|El Eternauta|Dago|Gilgamesh el inmortal
3|¿Qué personaje argentino de Lucho Olivera es inmortal y viaja por la historia?|Gilgamesh el inmortal|Nippur|Dago|Mort Cinder
1|¿Qué ratona es la novia de Mickey?|Minnie|Daisy|Clarabella|Jerry
1|¿Qué perro de Disney es la mascota de Mickey?|Pluto|Goofy|Odie|Snoopy
1|¿Qué perro amigo de Mickey es alto y torpe?|Goofy|Pluto|Scooby|Droopy
1|¿Qué gato persigue a Tweety?|Silvestre|Tom|Garfield|Félix
1|¿Qué ratón mexicano es "el más rápido de todo México"?|Speedy González|Jerry|Mickey|Pinky
1|¿Qué pájaro carpintero ríe de forma muy particular?|El Pájaro Loco|El Correcaminos|Tweety|Woodstock
1|¿Qué pajarito amarillo es amigo de Snoopy?|Woodstock|Tweety|Piolín Grande|Zazú
1|¿Qué niño de los Simpson anda en patineta?|Bart|Lisa|Maggie|Milhouse
1|¿Qué personaje de los Simpson toca el saxofón?|Lisa|Bart|Marge|Homero
2|¿Qué dibujante argentino creó Patoruzú en 1928?|Dante Quinterno|Quino|Divito|Lino Palacio
2|¿Qué personaje de Lino Palacio era "el hombre que no tuvo infancia"?|Don Fulgencio|Avivato|Ramona|Tijerita
2|¿Qué personaje de Lino Palacio era una empleada doméstica?|Ramona|Mafalda|Susanita|Chacha
2|¿Qué amiga de Mafalda es muy chiquita y revolucionaria?|Libertad|Susanita|Guille|Manolito
2|¿Qué amigo de Mafalda es soñador y temeroso?|Felipe|Manolito|Miguelito|Guille
2|¿Qué personaje de las tiras de Fontanarrosa es un matón a sueldo?|Boogie|Inodoro|Mendieta|Clemente
2|¿Qué personaje de Caloi pedía "papelitos" en el Mundial 78?|Clemente|Patoruzú|Isidoro|Boogie
2|¿Qué superhéroe verde aumenta de tamaño cuando se enoja?|Hulk|Thor|La Cosa|Gorila Grodd
2|¿Qué superhéroe usa un martillo y es dios del trueno?|Thor|Hulk|Loki|Odín
2|¿Qué superhéroe es el más rápido de DC?|Flash|Superman|Quicksilver|Linterna Verde
2|¿Qué equipo de superhéroes forman Batman, Superman y la Mujer Maravilla?|La Liga de la Justicia|Los Vengadores|Los X-Men|Los 4 Fantásticos
2|¿Qué equipo de Marvel forman Iron Man, Thor y el Capitán América?|Los Vengadores|La Liga de la Justicia|Los Jóvenes Titanes|La Patrulla X
2|¿Cómo se llama el mayordomo de Batman?|Alfred|Jarvis|Robin|Gordon
2|¿Cómo se llama el villano payaso de Batman?|El Guasón|El Pingüino|Dos Caras|El Acertijo
2|¿Cómo se llama la ciudad de Superman?|Metrópolis|Ciudad Gótica|Central City|Star City
2|¿Qué personaje de los Picapiedra es el mejor amigo de Pedro?|Pablo Mármol|Dino|Betty|Bam-Bam
3|¿Qué revista argentina de historietas publicó El Eternauta en 1957?|Hora Cero Semanal|Billiken|Patoruzito|Skorpio
3|¿Qué revista argentina de historietas de editorial Columba publicó Nippur?|D'Artagnan|Skorpio|Fierro|Hora Cero
3|¿Qué revista argentina de historietas para adultos se publicó en los 80 y volvió en 2006?|Fierro|Billiken|Anteojito|Patoruzú
3|¿Qué dibujante argentino creó a Clemente?|Caloi|Quino|Fontanarrosa|Crist
3|¿Qué humorista gráfico argentino creó a Ramona y Don Fulgencio?|Lino Palacio|Divito|Landrú|Ianiro
3|¿Qué dibujante argentino creó a Isidoro Cañones como personaje secundario de Patoruzú?|Dante Quinterno|Lino Palacio|Divito|Breccia
3|¿Qué estudio de animación creó al Pájaro Loco?|Walter Lantz|Disney|Warner Bros.|Hanna-Barbera
3|¿Qué estudio creó a los Picapiedra y a Scooby-Doo?|Hanna-Barbera|Disney|Warner Bros.|Pixar
3|¿Qué estudio creó a Bugs Bunny y al Pato Lucas?|Warner Bros.|Disney|MGM|Hanna-Barbera
3|¿Qué creador de manga es el autor de Dragon Ball?|Akira Toriyama|Eiichirō Oda|Masashi Kishimoto|Osamu Tezuka
3|¿Qué dibujante japonés creó Astro Boy y es llamado "el dios del manga"?|Osamu Tezuka|Akira Toriyama|Hayao Miyazaki|Leiji Matsumoto
3|¿Qué serie animada argentina tuvo a "Pucho" y "Neurus"?|Las aventuras de Hijitus|Patoruzito|Petete|Calculín
## autos
1|¿Cuántas ruedas tiene un auto común?|4|3|6|2
1|¿Qué pedal se usa para frenar?|El freno|El acelerador|El embrague|El de la bocina
1|¿Qué combustible usan la mayoría de los autos tradicionales?|Nafta o gasoil|Agua|Aceite de cocina|Alcohol puro
1|¿Qué parte del auto se usa para girar?|El volante|La palanca de cambios|El freno de mano|El espejo
1|¿Qué luces se usan de noche para ver la ruta?|Los faros delanteros|Las luces de giro|Las de freno|Las de patente
1|¿Qué se pone en el auto para proteger al chofer en un choque?|Cinturón de seguridad y airbag|Una radio|El aire acondicionado|El estéreo
1|¿Qué vehículo tiene dos ruedas y motor?|La moto|La bicicleta|El triciclo|El monopatín
1|¿Qué vehículo grande lleva mercadería por la ruta?|El camión|El colectivo|El auto deportivo|La moto
1|¿Qué vehículo público lleva pasajeros en la ciudad argentina?|El colectivo|El camión|La grúa|El tractor
1|¿Qué vehículo se usa en el campo para arar?|El tractor|La moto|El taxi|El subte
2|¿Qué hace el embrague en un auto manual?|Desconecta el motor de la caja para cambiar marcha|Frena las ruedas|Acelera|Enciende las luces
2|¿Qué mide el velocímetro?|La velocidad|El combustible|La temperatura|Los kilómetros totales
2|¿Qué mide el cuentakilómetros u odómetro?|La distancia recorrida|La velocidad|Las revoluciones|El aceite
2|¿Qué mide el tacómetro?|Las revoluciones del motor|La velocidad del auto|La presión de cubiertas|La batería
2|¿Qué fluido lubrica el motor?|El aceite|El agua destilada|El líquido de frenos|La nafta
2|¿Para qué sirve el radiador?|Para enfriar el motor|Para calentar la cabina|Para guardar nafta|Para frenar
2|¿Qué parte enciende la mezcla en un motor naftero?|La bujía|El carburador|El radiador|El alternador
2|¿Qué parte recarga la batería mientras el motor funciona?|El alternador|El burro de arranque|El radiador|La bujía
2|¿Qué es el ABS en un auto?|Un sistema que evita que se bloqueen las ruedas al frenar|Un tipo de motor|Un estéreo|Un aire acondicionado
2|¿Qué significa que un auto sea 4x4?|Tracción en las cuatro ruedas|Cuatro puertas y cuatro asientos|Cuatro cambios|Cuatro cilindros
2|¿Qué es un auto híbrido?|Combina motor a combustión y eléctrico|Solo usa gas|Funciona a pedal|No tiene motor
2|¿Qué color de semáforo indica precaución?|Amarillo|Rojo|Verde|Azul
2|¿Qué se usa para cambiar una rueda pinchada?|Un gato y una llave|Un martillo|Una pinza|Un destornillador
2|¿Qué marca alemana fabricó el "Escarabajo"?|Volkswagen|BMW|Mercedes-Benz|Audi
2|¿De qué país es la marca Ferrari?|Italia|Alemania|Francia|España
2|¿De qué país es la marca Toyota?|Japón|Corea del Sur|China|Estados Unidos
2|¿De qué país es la marca Renault?|Francia|Italia|Alemania|España
2|¿De qué país es la marca Volvo?|Suecia|Noruega|Alemania|Dinamarca
2|¿De qué país es la marca Hyundai?|Corea del Sur|Japón|China|Taiwán
2|¿De qué país es la marca Fiat?|Italia|Francia|España|Brasil
2|¿Qué empresa produjo el Ford T a partir de 1908?|Ford|General Motors|Chrysler|Dodge
2|¿Qué marca estadounidense fabrica autos eléctricos fundada en 2003?|Tesla|Rivian|Lucid|Fisker
2|¿Qué escudería tiene un caballo rampante en su logo?|Ferrari|Porsche|Lamborghini|Maserati
2|¿Qué marca tiene un toro en su logo?|Lamborghini|Ferrari|Maserati|Alfa Romeo
3|¿Qué auto argentino de IKA fue muy popular en los 60 y 70?|El Torino|El Falcon|El Fiat 600|El Rastrojero
3|¿Qué pickup argentina fabricada por el Estado fue un clásico rural?|El Rastrojero|El Torino|La Ranchera|La F-100
3|¿Qué auto de Ford fue muy popular en Argentina entre 1962 y 1991?|El Falcon|El Fairlane|El Mustang|El Taunus
3|¿Qué pequeño auto italiano era llamado "Fitito" en Argentina?|El Fiat 600|El Fiat 128|El Fiat 147|El Fiat Uno
3|¿Qué categoría de automovilismo argentino tiene autos Ford, Chevrolet, Torino y Dodge?|Turismo Carretera|Fórmula 1|Rally Dakar|Top Race únicamente
3|¿Qué categoría argentina es la más antigua del mundo en actividad?|Turismo Carretera|TC2000|Top Race|Fórmula Renault
3|¿Qué piloto argentino ganó la Fórmula 1 en 1951, 1954, 1955, 1956 y 1957?|Juan Manuel Fangio|Carlos Reutemann|José Froilán González|Oscar Gálvez
3|¿Qué piloto santafesino fue subcampeón de Fórmula 1 en 1981 y luego gobernador?|Carlos Reutemann|Juan María Traverso|Oscar Larrauri|Norberto Fontana
3|¿Qué piloto argentino debutó en Fórmula 1 en 2024 con Williams?|Franco Colapinto|Esteban Guerrieri|José María López|Agustín Canapino
3|¿Qué piloto argentino ganó tres veces el campeonato mundial de turismos WTCC?|José María "Pechito" López|Franco Colapinto|Matías Rossi|Guillermo Ortelli
3|¿Qué piloto alemán ganó siete títulos de Fórmula 1 con Benetton y Ferrari?|Michael Schumacher|Sebastian Vettel|Nico Rosberg|Niki Lauda
3|¿Qué piloto británico igualó los siete títulos de Schumacher?|Lewis Hamilton|Jenson Button|Nigel Mansell|Damon Hill
3|¿Qué piloto brasileño ganó tres títulos y murió en Imola en 1994?|Ayrton Senna|Nelson Piquet|Emerson Fittipaldi|Rubens Barrichello
3|¿Qué carrera de resistencia francesa dura 24 horas?|Le Mans|Mónaco|Indianápolis|Daytona 500
3|¿En qué ciudad se corre un Gran Premio de F1 por calles junto al puerto, famoso por el glamour?|Mónaco|Singapur|Bakú|Miami
3|¿Qué rally se corrió en Sudamérica entre 2009 y 2019?|El Dakar|El Rally de Montecarlo|El Safari|El Paris-Pekín
3|¿Qué inventor creó el primer automóvil práctico a nafta en 1886?|Karl Benz|Henry Ford|Gottlieb Daimler|Rudolf Diesel
3|¿Qué significa "cilindrada" en un motor?|El volumen total de sus cilindros|La cantidad de ruedas|La velocidad máxima|El peso del auto
3|¿Cuántos tiempos tiene el ciclo de un motor de nafta común?|4|2|6|8
3|¿Qué gas tóxico e incoloro emite un motor encendido en un lugar cerrado?|Monóxido de carbono|Oxígeno|Helio|Nitrógeno
3|¿Qué pieza reduce gases contaminantes en el escape?|El catalizador|El silenciador únicamente|El turbo|El intercooler
3|¿Qué hace un turbo en un motor?|Comprime el aire de entrada para dar más potencia|Enfría el aceite|Frena|Ilumina
3|¿Qué es el "GNC" en Argentina?|Gas natural comprimido como combustible|Una marca de autos|Un seguro|Un peaje
1|¿Qué pieza del auto ayuda a ver hacia atrás?|El espejo retrovisor|El volante|El parabrisas|El capó
1|¿Cómo se llama el vidrio delantero del auto?|Parabrisas|Luneta|Ventanilla|Espejo
1|¿Qué parte del auto cubre el motor adelante?|El capó|El baúl|El techo|El paragolpes
1|¿Dónde se guardan las valijas en un auto?|En el baúl|En el capó|En la guantera|Bajo el asiento
1|¿Qué se infla con aire y va en las ruedas?|Las cubiertas o neumáticos|El volante|El asiento|El tanque
1|¿Qué tipo de vehículo es una ambulancia?|De emergencia|De carga pesada|De carreras|Agrícola
2|¿Qué se usa para limpiar el parabrisas cuando llueve?|Los limpiaparabrisas|Las balizas|El burro|La bocina
2|¿Qué se usa para avisar que vas a doblar?|La luz de giro|La bocina|Las balizas|Los faros altos
2|¿Qué se encienden cuando el auto está detenido en una emergencia en la ruta?|Las balizas|Los faros antiniebla|La luz de patente|Las luces de giro de un solo lado
2|¿Qué documento habilita a manejar?|La licencia de conducir|El DNI únicamente|El pasaporte|La partida de nacimiento
2|¿Qué es la VTV en Argentina?|La verificación técnica vehicular|Un seguro|Una multa|Una autopista
2|¿Qué es un auto eléctrico?|Uno que funciona con baterías y motor eléctrico|Uno que usa gasoil|Uno a vapor|Uno sin ruedas
2|¿Qué marca japonesa fabrica el Corolla?|Toyota|Honda|Nissan|Mazda
2|¿Qué marca fabrica el Mustang?|Ford|Chevrolet|Dodge|Pontiac
2|¿Qué marca fabrica el Camaro?|Chevrolet|Ford|Dodge|Chrysler
2|¿Qué marca alemana tiene cuatro aros en su logo?|Audi|BMW|Opel|Volkswagen
2|¿Qué marca alemana tiene una estrella de tres puntas?|Mercedes-Benz|BMW|Audi|Porsche
2|¿Qué marca francesa tiene un león en su logo?|Peugeot|Renault|Citroën|Bugatti
2|¿Qué marca francesa tiene dos "chevrones" en su logo?|Citroën|Peugeot|Renault|Alpine
2|¿Qué marca japonesa tiene un logo de tres diamantes?|Mitsubishi|Subaru|Mazda|Suzuki
2|¿Qué marca japonesa tiene estrellas de las Pléyades en su logo?|Subaru|Mitsubishi|Nissan|Toyota
3|¿Qué auto deportivo italiano es el "Testarossa"?|Ferrari|Lamborghini|Maserati|Alfa Romeo
3|¿Qué marca británica fabrica los autos de James Bond más famosos?|Aston Martin|Jaguar|Bentley|Lotus
3|¿Qué marca de lujo británica tiene una estatuilla alada en el capó?|Rolls-Royce|Bentley|Jaguar|Aston Martin
3|¿Qué fábrica estatal argentina produjo el Rastrojero en Córdoba?|IAME|IKA|Fiat Concord|Siam Di Tella
3|¿Qué empresa argentina fabricó el Siam Di Tella 1500 en los 60?|Siam Di Tella|IKA|IAME|Zanella
3|¿Qué marca argentina fabrica motos desde 1948?|Zanella|Gilera|Motomel|Corven
3|¿Qué piloto argentino ganó el Rally Dakar en cuatriciclos varias veces junto a su hermano?|Marcos Patronelli|Franco Colapinto|Kevin Benavides|Luciano Benavides
3|¿Qué piloto argentino ganó el Dakar en motos en 2021 y 2023?|Kevin Benavides|Marcos Patronelli|Luciano Benavides|Alejandro Patronelli
3|¿Qué circuito porteño tiene el nombre de "Oscar y Juan Gálvez"?|El Autódromo de Buenos Aires|El autódromo de Termas|El de Rafaela|El de Potrero de los Funes
3|¿Qué ciudad santiagueña recibió el Mundial de MotoGP en Argentina?|Termas de Río Hondo|La Banda|Santiago del Estero|Frías
3|¿Qué carrera de Estados Unidos se corre en un óvalo y se llama "las 500 millas"?|Indianápolis|Daytona|Le Mans|Monza
3|¿Qué es el "pit stop" en carreras?|La parada en boxes|La largada|La bandera a cuadros|La vuelta rápida
3|¿Qué bandera indica el fin de una carrera?|La de cuadros|La roja|La amarilla|La azul
3|¿Qué bandera indica peligro y prohibido adelantar?|La amarilla|La verde|La de cuadros|La blanca
## naturaleza
1|¿Qué estación tiene hojas que caen de los árboles?|Otoño|Verano|Primavera|Invierno
1|¿Qué estación es la más fría?|Invierno|Otoño|Verano|Primavera
1|¿Qué estación tiene muchas flores?|Primavera|Invierno|Otoño|Verano
1|¿Qué fenómeno trae colores en el cielo después de la lluvia?|El arcoíris|El relámpago|La aurora|El granizo
1|¿Qué cae del cielo en forma de hielo en las tormentas?|Granizo|Niebla|Rocío|Polen
1|¿Qué ruido acompaña al relámpago?|El trueno|El viento|El eco|El zumbido
1|¿Qué es un volcán?|Una montaña por donde sale lava|Un lago|Un árbol gigante|Un río subterráneo
1|¿Cómo se llama el agua salada que cubre gran parte del planeta?|El mar|El lago|El río|La laguna
1|¿Qué produce una semilla al crecer?|Una planta|Un fruto directamente|Un bulbo|Una flor sin tallo
1|¿Qué insecto ayuda a polinizar las flores?|La abeja|La cucaracha|La pulga|La garrapata
2|¿Qué tipo de nube es esponjosa y blanca, como algodón?|Cúmulo|Estrato|Cirro|Nimbo
2|¿Qué nubes altas y finas parecen plumas?|Cirros|Cúmulos|Estratos|Nimbos
2|¿Qué nube enorme produce tormentas eléctricas?|Cumulonimbo|Cirro|Estrato|Altocúmulo
2|¿Qué es el rocío?|Gotitas de agua que se forman de noche sobre superficies frías|Lluvia muy fina|Nieve derretida|Vapor de volcán
2|¿Qué es la niebla?|Una nube a ras del suelo|Humo|Lluvia fuerte|Polvo
2|¿Qué es un tornado?|Una columna de aire que gira violentamente|Un terremoto|Un tsunami|Una ola grande
2|¿Qué es un tsunami?|Una ola gigante causada por un terremoto o deslizamiento submarino|Un viento fuerte|Una lluvia intensa|Una erupción en la playa
2|¿Qué instrumento mide la lluvia caída?|Pluviómetro|Barómetro|Anemómetro|Higrómetro
2|¿Qué instrumento mide la velocidad del viento?|Anemómetro|Pluviómetro|Termómetro|Sismógrafo
2|¿Qué instrumento mide la humedad del aire?|Higrómetro|Barómetro|Pluviómetro|Cronómetro
2|¿Qué viento cálido y seco sopla en Mendoza y San Juan?|El zonda|El pampero|La sudestada|El mistral
2|¿Qué viento frío del sudoeste limpia el cielo en la pampa?|El pampero|El zonda|La sudestada|El siroco
2|¿Qué viento del sudeste trae lluvia y crecidas al Río de la Plata?|La sudestada|El pampero|El zonda|El chinook
2|¿Qué árbol argentino gigante de las pampas no es técnicamente un árbol sino una hierba gigante?|El ombú|El ceibo|El algarrobo|El quebracho
2|¿Qué árbol es típico de la Patagonia andina y tiene piñones comestibles?|La araucaria o pehuén|El alerce|La lenga|El coihue
2|¿Qué árbol patagónico puede vivir más de 3.000 años?|El alerce|El arrayán|La lenga|El ciprés
2|¿Qué árbol de corteza color canela forma bosques en Villa La Angostura?|El arrayán|El alerce|El pehuén|El ñire
2|¿Qué planta del desierto almacena agua y tiene espinas?|El cactus|El helecho|El musgo|El junco
2|¿Qué planta carnívora atrapa insectos cerrando sus hojas?|La venus atrapamoscas|El girasol|El cardo|La ortiga
2|¿Qué flor sigue al Sol durante su crecimiento?|El girasol|La rosa|El clavel|El tulipán
2|¿Qué es la fotosíntesis?|El proceso por el que las plantas usan luz para fabricar alimento|La respiración animal|La caída de hojas|La formación de nubes
2|¿Qué bioma es una llanura de pastos sin árboles en Argentina?|El pastizal pampeano|La selva paranaense|El bosque andino|La yunga
2|¿Qué selva argentina de montaña está en Salta, Jujuy y Tucumán?|La yunga|La selva paranaense|El monte|El espinal
2|¿Qué selva subtropical argentina está en Misiones?|La selva paranaense|La yunga|El chaco seco|El monte
3|¿Qué humedal argentino es uno de los más grandes de Sudamérica?|Los Esteros del Iberá|La laguna de Mar Chiquita|El delta del Tigre|Los bañados del Atuel
3|¿Qué capa de la Tierra produce los terremotos al moverse?|Las placas tectónicas|El núcleo interno|La atmósfera|El manto inferior fijo
3|¿Qué escala mide la intensidad de un sismo según sus efectos?|Escala de Mercalli|Escala de Beaufort|Escala de Fujita|Escala de Mohs
3|¿Qué escala mide la fuerza del viento por sus efectos?|Escala de Beaufort|Escala de Richter|Escala de Mercalli|Escala de Kelvin
3|¿Qué escala clasifica los tornados?|Escala Fujita|Escala Saffir-Simpson|Escala Beaufort|Escala Richter
3|¿Qué escala clasifica los huracanes?|Escala Saffir-Simpson|Escala Fujita|Escala Mercalli|Escala Mohs
3|¿Qué fenómeno de calentamiento del Pacífico altera el clima mundial?|El Niño|La Niña fría|La sudestada|El monzón
3|¿Qué fenómeno trae lluvias intensas estacionales en India?|El monzón|El Niño|El zonda|El siroco
3|¿Qué gas es el principal responsable del efecto invernadero causado por el ser humano?|Dióxido de carbono|Oxígeno|Nitrógeno|Helio
3|¿Qué es la deforestación?|La tala o pérdida de bosques|La plantación de árboles|La sequía|La erosión del mar
3|¿Qué es una especie endémica?|La que vive solo en una región|La que está en todo el mundo|La que es invasora|La que está extinta
3|¿Qué es una especie invasora?|Una especie introducida que se expande y daña el ecosistema|Una especie autóctona|Una especie extinta|Una especie domesticada siempre
3|¿Qué especie introducida en Tierra del Fuego construye diques y daña bosques?|El castor|El conejo|El ciervo colorado|La liebre
3|¿Qué fenómeno de luces se ve cerca de los polos?|Las auroras|Los eclipses|Las estrellas fugaces|Los arcoíris
3|¿Qué capa del suelo es la más fértil?|El humus o capa superficial|La roca madre|La arcilla profunda|La arena del subsuelo
3|¿Qué es un glaciar?|Una gran masa de hielo que se mueve lentamente|Un lago congelado|Un iceberg|Una montaña nevada
3|¿Qué es un iceberg?|Un trozo de glaciar que flota en el mar|Una nube de hielo|Un volcán helado|Un lago salado
3|¿Qué parte de un iceberg queda bajo el agua, aproximadamente?|Alrededor del 90 %|10 %|50 %|Nada
3|¿Qué glaciar argentino es famoso por sus rupturas espectaculares?|Perito Moreno|Upsala|Viedma|Spegazzini
3|¿Qué campo de hielo comparten Argentina y Chile?|El Campo de Hielo Patagónico Sur|El Campo de Hielo de Groenlandia|La Antártida Oriental|El Campo de Hielo Norte argentino
1|¿Qué necesitan las plantas para vivir, además de luz?|Agua|Oscuridad total|Sal|Oxígeno solamente
1|¿Qué animal convierte la flor en fruto al llevar polen?|Los polinizadores como abejas|Los peces|Los gusanos|Las piedras
1|¿Qué parte del árbol lo sostiene y lleva agua a las hojas?|El tronco|La flor|El fruto|La semilla
1|¿Dónde viven los peces de agua dulce?|En ríos y lagos|En el mar abierto|En el desierto|En los árboles
1|¿Qué es un bosque?|Un lugar con muchos árboles|Un desierto|Un lago|Una montaña sin plantas
1|¿Qué es un desierto?|Una región con muy pocas lluvias|Un bosque húmedo|Un lago salado|Una selva fría
1|¿Qué fenómeno ilumina el cielo en una tormenta?|El relámpago|El trueno|El arcoíris|La aurora
1|¿Qué es la nieve?|Agua congelada en cristales que cae del cielo|Lluvia caliente|Granizo grande|Niebla
2|¿Qué parte de la flor produce el polen?|Los estambres|Los pétalos|El tallo|La raíz
2|¿Qué parte de la flor se convierte en fruto?|El ovario|El pétalo|El estambre|La hoja
2|¿Qué plantas no tienen flores y se reproducen por esporas?|Los helechos|Los rosales|Los manzanos|Los girasoles
2|¿Qué organismo es una alianza de un hongo y un alga?|El liquen|El musgo|El helecho|La seta
2|¿Qué árboles pierden sus hojas en otoño?|Los caducifolios|Los perennes|Los pinos|Las palmeras
2|¿Qué tipo de árbol mantiene sus hojas todo el año?|Perenne|Caducifolio|Seco|Estacional
2|¿Qué río argentino forma un delta cerca de Buenos Aires?|El Paraná|El Uruguay|El Colorado|El Negro
2|¿Qué planta acuática flotante cubre lagunas del litoral argentino?|El camalote|El junco|El helecho|El sauce
2|¿Qué árbol del norte argentino da vainas dulces usadas para hacer patay y aloja?|El algarrobo|El quebracho|El lapacho|El palo borracho
2|¿Qué árbol del norte argentino florece de rosa intenso en invierno?|El lapacho|El jacarandá|El ceibo|El tarco
2|¿Qué árbol porteño florece de violeta en noviembre?|El jacarandá|El lapacho|El tilo|El plátano
2|¿Qué árbol tiene un tronco abultado y espinas, típico del norte?|El palo borracho|El ombú|El sauce|El eucalipto
2|¿Qué árbol australiano se plantó mucho en la pampa para dar sombra?|El eucalipto|El ombú|El quebracho|El algarrobo
3|¿Qué capa de la atmósfera es donde ocurre el clima?|La troposfera|La estratosfera|La mesosfera|La termosfera
3|¿Qué parque nacional de Entre Ríos protege palmeras yatay?|El Palmar|Iguazú|Calilegua|Lihué Calel
3|¿Qué parque nacional de Jujuy protege yungas?|Calilegua|Los Cardones|El Rey|Baritú
3|¿Qué parque nacional salteño tiene cardones gigantes?|Los Cardones|Calilegua|Talampaya|El Leoncito
3|¿Qué parque nacional es el primero creado en Argentina, en 1934?|Nahuel Huapi|Iguazú|Los Glaciares|Lanín
3|¿Qué felino fue reintroducido en el Iberá en los últimos años?|El yaguareté|El puma|El gato montés|El ocelote
3|¿Qué tipo de bosque cubre la zona de El Bolsón y Bariloche?|Bosque andino patagónico|Selva paranaense|Yunga|Monte chaqueño
3|¿Qué volcán chileno-argentino entró en erupción en 2011 y cubrió de ceniza Villa La Angostura?|Puyehue-Cordón Caulle|Lanín|Copahue|Llaima
3|¿Qué volcán activo está junto a las termas de Neuquén?|Copahue|Lanín|Tronador|Domuyo
3|¿Qué montaña es la más alta de la Patagonia argentina?|Domuyo|Lanín|Tronador|Fitz Roy
3|¿Qué cerro emblemático de El Chaltén es símbolo de escaladores?|El Fitz Roy|El Tronador|El Lanín|El Catedral
## futbol
1|¿Qué club juega de local en la Bombonera?|Boca Juniors|River Plate|Racing|San Lorenzo
1|¿Qué club juega de local en el Monumental?|River Plate|Boca Juniors|Independiente|Vélez
1|¿Cómo se llama el partido entre Boca y River?|Superclásico|Clásico de Avellaneda|Clásico rosarino|Clásico platense
1|¿Qué clubes juegan el Clásico de Avellaneda?|Racing e Independiente|Boca y River|Lanús y Banfield|Huracán y San Lorenzo
1|¿Qué clubes juegan el clásico rosarino?|Newell's y Rosario Central|Colón y Unión|Talleres y Belgrano|Gimnasia y Estudiantes
1|¿Qué clubes juegan el clásico platense?|Estudiantes y Gimnasia|Quilmes y Arsenal|Lanús y Banfield|Talleres y Belgrano
1|¿Qué clubes juegan el clásico santafesino?|Colón y Unión|Newell's y Central|Atlético Rafaela y Unión|Patronato y Colón
1|¿Qué colores tiene la camiseta de Boca Juniors?|Azul y amarillo|Rojo y blanco|Celeste y blanco|Rojo y negro
1|¿Qué colores tiene la camiseta de River Plate?|Blanca con banda roja|Azul y oro|Celeste|Roja
1|¿Con qué apodo se conoce a la selección argentina de fútbol?|La Albiceleste|La Roja|La Verdeamarela|La Celeste
2|¿Qué club se conoce como "el Rojo"?|Independiente|Huracán|River|Argentinos Juniors
2|¿Qué club se conoce como "la Academia"?|Racing Club|Independiente|Estudiantes|Rosario Central
2|¿Qué club se conoce como "el Ciclón"?|San Lorenzo|Huracán|Boca|Vélez
2|¿Qué club se conoce como "el Globo"?|Huracán|San Lorenzo|Ferro|Platense
2|¿Qué club se conoce como "el Fortín"?|Vélez Sarsfield|Ferro|All Boys|Chacarita
2|¿Qué club se conoce como "el Bicho"?|Argentinos Juniors|Atlanta|Platense|Tigre
2|¿Qué club se conoce como "el Pincha"?|Estudiantes de La Plata|Gimnasia|Banfield|Quilmes
2|¿Qué club se conoce como "el Lobo" de La Plata?|Gimnasia y Esgrima La Plata|Estudiantes|Arsenal|Defensa y Justicia
2|¿Qué club se conoce como "la Lepra"?|Newell's Old Boys|Rosario Central|Talleres|Colón
2|¿Qué club se conoce como "el Canalla"?|Rosario Central|Newell's|Unión|Belgrano
2|¿Qué club se conoce como "el Granate"?|Lanús|Banfield|Arsenal|Lanús y Banfield
2|¿Qué club se conoce como "el Taladro"?|Banfield|Lanús|Temperley|Los Andes
2|¿Qué club se conoce como "el Pirata"?|Belgrano de Córdoba|Talleres|Instituto|Racing de Córdoba
2|¿Qué club se conoce como "la T"?|Talleres de Córdoba|Tigre|Temperley|Tristán Suárez
2|¿Qué club se conoce como "el Halcón" de Varela?|Defensa y Justicia|Quilmes|Arsenal|Banfield
2|¿En qué barrio porteño está el estadio de Boca?|La Boca|Núñez|Boedo|Liniers
2|¿En qué barrio porteño está el Monumental de River?|Núñez/Belgrano|La Boca|Parque Patricios|Flores
2|¿En qué barrio está el estadio de Vélez?|Liniers|Flores|Caballito|Villa Crespo
2|¿Qué club tiene su estadio en Parque Patricios?|Huracán|San Lorenzo|Boca|Atlanta
2|¿Qué jugador es el máximo goleador histórico de la selección argentina?|Lionel Messi|Gabriel Batistuta|Sergio Agüero|Hernán Crespo
2|¿Qué jugador argentino fue llamado "el Pibe de Oro"?|Diego Maradona|Lionel Messi|Ariel Ortega|Juan Román Riquelme
2|¿Qué jugador de Boca fue famoso por sus pases y el apodo "Román"?|Juan Román Riquelme|Martín Palermo|Carlos Tevez|Guillermo Barros Schelotto
2|¿Qué goleador de Boca es el máximo anotador histórico del club?|Martín Palermo|Roberto Cherro|Francisco Varallo|Carlos Tevez
2|¿Qué jugador de River fue llamado "el Burrito"?|Ariel Ortega|Marcelo Gallardo|Enzo Francescoli|Pablo Aimar
2|¿Qué uruguayo fue ídolo de River y apodado "el Príncipe"?|Enzo Francescoli|Rubén Sosa|Álvaro Recoba|Diego Forlán
2|¿Qué técnico de River ganó dos Libertadores en 2015 y 2018?|Marcelo Gallardo|Ramón Díaz|Daniel Passarella|Matías Almeyda
2|¿Contra quién ganó River la final de la Libertadores 2018 en Madrid?|Boca Juniors|Gremio|Palmeiras|Flamengo
2|¿Qué técnico de Boca ganó la Libertadores 2000, 2001 y 2003?|Carlos Bianchi|Miguel Ángel Russo|Alfio Basile|Guillermo Barros Schelotto
3|¿Qué club ganó la primera Copa Intercontinental argentina en 1967?|Racing Club|Estudiantes|Independiente|Boca Juniors
3|¿Qué club argentino ganó tres Libertadores seguidas entre 1968 y 1970?|Estudiantes de La Plata|Independiente|Boca|River
3|¿Qué club argentino ganó cuatro Libertadores seguidas entre 1972 y 1975?|Independiente|Boca|Estudiantes|River
3|¿Qué club ganó la Libertadores 1986 por primera vez?|River Plate|Argentinos Juniors|Boca|Vélez
3|¿Qué club ganó la Libertadores 1985 con Borghi y Batista?|Argentinos Juniors|River|Vélez|Racing
3|¿Qué club ganó la Libertadores 1994 y la Intercontinental ante Milan?|Vélez Sarsfield|Boca|River|Independiente
3|¿Qué club ganó la Copa Libertadores 2014 por primera vez?|San Lorenzo|Lanús|Racing|Huracán
3|¿Qué club ganó la Copa Sudamericana 2013?|Lanús|Arsenal|Independiente|River
3|¿Qué club argentino ganó la Copa Sudamericana 2007?|Arsenal de Sarandí|Boca|Lanús|San Lorenzo
3|¿En qué año se profesionalizó el fútbol argentino?|1931|1901|1950|1912
3|¿Qué club inglés-argentino dominó el fútbol amateur a principios del siglo XX?|Alumni|Lomas|Belgrano Athletic|Quilmes
3|¿Quién es considerado el padre del fútbol argentino?|Alejandro Watson Hutton|Isaac Newell|Carlos Bianchi|Jules Rimet
3|¿Qué maestro inglés fundó el colegio que dio origen a Newell's Old Boys?|Isaac Newell|Alejandro Watson Hutton|Thomas Hogg|Charles Miller
3|¿Qué arquero argentino fue apodado "el Loco" y jugaba adelantado?|Hugo Gatti|Ubaldo Fillol|Nery Pumpido|Germán Burgos
3|¿Qué arquero era llamado "el Pato" y atajó en el Mundial 1978?|Ubaldo Fillol|Hugo Gatti|Héctor Baley|Sergio Goycochea
3|¿Qué ídolo de Independiente era llamado "el Bocha"?|Ricardo Bochini|Daniel Bertoni|Jorge Burruchaga|Ricardo Pavoni
3|¿Qué técnico de Vélez ganó la Libertadores 1994?|Carlos Bianchi|Marcelo Bielsa|Ricardo Gareca|Miguel Russo
3|¿Qué técnico argentino dirigió a Chile y fue llamado "el Loco"?|Marcelo Bielsa|Jorge Sampaoli|Gerardo Martino|Ricardo Gareca
3|¿Qué técnico argentino dirigió a Perú al Mundial 2018?|Ricardo Gareca|Jorge Sampaoli|Marcelo Bielsa|José Pékerman
3|¿Qué técnico ganó la Copa América 2015 con Chile?|Jorge Sampaoli|Juan Antonio Pizzi|Marcelo Bielsa|Gerardo Martino
3|¿Quién hizo el gol del triunfo argentino en la final del Mundial 1986?|Jorge Burruchaga|Jorge Valdano|Diego Maradona|José Luis Brown
3|¿Quién hizo el primer gol argentino en la final de 1986?|José Luis Brown|Jorge Valdano|Jorge Burruchaga|Maradona
3|¿Contra qué selección fue "el gol del siglo" de Maradona?|Inglaterra|Bélgica|Alemania|Italia
3|¿Cuántos goles hizo Messi en la final del Mundial 2022?|2|1|3|0
3|¿Quién convirtió el penal final en Catar 2022?|Gonzalo Montiel|Leandro Paredes|Paulo Dybala|Lionel Messi
3|¿Qué jugador argentino hizo un gol en la final del Mundial 2022 tras una gran contra?|Ángel Di María|Julián Álvarez|Enzo Fernández|Alexis Mac Allister
3|¿Qué joven argentino ganó el premio al mejor jugador joven del Mundial 2022?|Enzo Fernández|Julián Álvarez|Alexis Mac Allister|Thiago Almada
3|¿En qué país se jugó el Mundial donde Argentina fue subcampeón en 2014?|Brasil|Sudáfrica|Rusia|Alemania
3|¿Contra quién perdió Argentina la final de 1990?|Alemania Federal|Italia|Brasil|Camerún
3|¿Qué selección africana le ganó a Argentina en el debut del Mundial 1990?|Camerún|Nigeria|Senegal|Ghana
3|¿Qué selección le ganó a Argentina en el debut del Mundial 2022?|Arabia Saudita|México|Polonia|Australia
1|¿Qué colores tiene la camiseta de Racing Club?|Celeste y blanco a bastones|Rojo|Azul y oro|Blanco y negro
1|¿Qué colores tiene la camiseta de San Lorenzo?|Azulgrana|Rojo y blanco|Verde y blanco|Celeste
1|¿Qué colores tiene la camiseta de Independiente?|Rojo|Azul|Celeste y blanco|Negro
1|¿Qué colores tiene la camiseta de Newell's?|Rojo y negro|Azul y amarillo|Blanco y negro|Verde
1|¿Qué colores tiene la camiseta de Rosario Central?|Azul y amarillo|Rojo y negro|Celeste y blanco|Blanco
1|¿Qué colores tiene la camiseta de Estudiantes de La Plata?|Rojo y blanco a rayas|Azul y blanco|Verde|Celeste
2|¿Qué club se conoce como "el Tomba"?|Godoy Cruz|Independiente Rivadavia|Gimnasia de Mendoza|San Martín de San Juan
2|¿Qué club se conoce como "el Sabalero"?|Colón|Unión|Patronato|Atlético Rafaela
2|¿Qué club se conoce como "el Tatengue"?|Unión de Santa Fe|Colón|Patronato|Central Córdoba
2|¿Qué club se conoce como "la Gloria"?|Instituto de Córdoba|Talleres|Belgrano|Racing de Córdoba
2|¿Qué club se conoce como "el Calamar"?|Platense|Tigre|Chacarita|Atlanta
2|¿Qué club se conoce como "el Funebrero"?|Chacarita Juniors|Atlanta|Platense|Ferro
2|¿Qué club se conoce como "el Matador"?|Tigre|Banfield|Lanús|Arsenal
2|¿Qué club se conoce como "el Decano" del fútbol de Tucumán?|Atlético Tucumán|San Martín de Tucumán|Central Norte|Gimnasia de Jujuy
2|¿Qué club se conoce como "el Lobo" jujeño?|Gimnasia y Esgrima de Jujuy|Atlético Tucumán|Talleres|Altos Hornos Zapla
2|¿Qué club se conoce como "el Cervecero"?|Quilmes|Arsenal|Banfield|Lanús
2|¿Qué club se conoce como "el Bohemio"?|Atlanta|Chacarita|Ferro|All Boys
2|¿Qué club se conoce como "el Verdolaga" de Caballito?|Ferro Carril Oeste|Banfield|Sarmiento|Atlanta
3|¿Qué jugador argentino es el que más títulos oficiales ganó en la historia?|Lionel Messi|Diego Maradona|Javier Zanetti|Carlos Tevez
3|¿Qué club europeo tuvo a Maradona como ídolo absoluto en los 80?|Napoli|Barcelona|Sevilla|Juventus
3|¿En qué club se formó Lionel Messi en Rosario?|Newell's Old Boys|Rosario Central|Argentino de Rosario|Tiro Federal
3|¿En qué club debutó Maradona en primera?|Argentinos Juniors|Boca Juniors|River|Huracán
3|¿Qué técnico ganó el Mundial 1978 con Argentina?|César Luis Menotti|Carlos Bilardo|Juan Carlos Lorenzo|Alfio Basile
## monedas
2|¿Qué país fue el primero en usar billetes de papel?|China|Suecia|Italia|Inglaterra
3|¿Cómo se llama la moneda común de varios países de África occidental y central?|Franco CFA|Rand|Naira|Cedi
2|¿Qué moneda dejó de usar Ecuador en el año 2000 al adoptar el dólar?|El sucre|El bolívar|El colón|El inti
3|¿Qué moneda tuvo Perú entre 1985 y 1991?|El inti|El sol|El austral|El sucre
1|¿Qué criptomoneda creó alguien llamado Satoshi Nakamoto?|Bitcoin|Ethereum|Dogecoin|Litecoin
2|¿En qué año empezaron a circular los billetes y monedas de euro?|2002|1999|1995|2005
2|¿Qué país centroamericano hizo del bitcoin una moneda de curso legal en 2021?|El Salvador|Honduras|Panamá|Guatemala
2|¿Qué ave da nombre a la moneda de Guatemala?|El quetzal|El cóndor|El colibrí|El tucán
1|¿Qué libertador da nombre a la moneda de Venezuela?|Simón Bolívar|José de San Martín|Francisco de Miranda|Antonio José de Sucre
2|¿A quién homenajea el nombre del colón de Costa Rica?|Cristóbal Colón|Simón Bolívar|Juan Santamaría|Vasco Núñez de Balboa
2|¿A qué explorador homenajea el balboa de Panamá?|Vasco Núñez de Balboa|Hernán Cortés|Francisco Pizarro|Pedro de Alvarado
3|¿A qué cacique indígena homenajea la moneda de Honduras?|Lempira|Caupolicán|Túpac Amaru|Atahualpa
3|¿De qué antigua moneda deriva la palabra «dólar»?|Del tálero (thaler) de Bohemia|Del florín holandés|Del ducado veneciano|Del doblón español
3|¿De qué metal era la «libra esterlina» en su origen?|Plata|Oro|Cobre|Bronce
2|¿Cómo se llama el banco central de Estados Unidos?|La Reserva Federal|El Tesoro Nacional|El Banco Mundial|Wall Street
1|¿Cuál es el banco central de Argentina?|El Banco Central de la República Argentina|El Banco de la Nación Argentina|El Banco Provincia|La Casa de Moneda
2|¿Qué institución imprime los billetes en Argentina?|La Casa de Moneda|El Banco Nación|La AFIP|El Ministerio de Economía
1|¿Qué significa la sigla FMI?|Fondo Monetario Internacional|Fondo Mundial de Inversiones|Foro Monetario Interamericano|Fondo Mutual Internacional
2|¿Qué otro país usa el franco suizo como moneda propia?|Liechtenstein|Austria|Mónaco|Luxemburgo
3|¿Cuál de estos países usa el euro sin ser parte de la Unión Europea?|Montenegro|Suiza|Noruega|Islandia
2|¿Qué fue el «corralito» de 2001 en Argentina?|Un límite para sacar dinero de los bancos|Un impuesto a los dólares|Un plan de cuotas|Una moneda nueva
2|¿Qué eran el Patacón y el Lecop?|Bonos que circulaban como si fueran dinero|Monedas de oro coloniales|Billetes uruguayos|Tarjetas de crédito
3|¿Qué provincia emitió el Patacón en 2001?|Buenos Aires|Córdoba|Santa Fe|Mendoza
2|¿En qué año empezó la Convertibilidad, «un peso, un dólar»?|1991|1985|1995|2001
2|¿Qué ministro de Economía impulsó la Convertibilidad?|Domingo Cavallo|José Alfredo Martínez de Hoz|Roberto Lavagna|Juan Vital Sourrouille
3|¿Quiénes aparecen en el billete argentino de 2000 pesos?|Ramón Carrillo y Cecilia Grierson|Manuel Belgrano y Remedios del Valle|Sarmiento y Juana Manso|San Martín y Remedios de Escalada
3|¿Quién aparece en el billete argentino de 20.000 pesos?|Juan Bautista Alberdi|Manuel Belgrano|José de San Martín|Bernardino Rivadavia
2|¿Cómo se le dice en Argentina a la cotización del dólar en el mercado ilegal?|Dólar blue|Dólar verde|Dólar tarjeta|Dólar oficial
1|¿Qué significa «inflación»?|Que los precios suben de forma general|Que los precios bajan|Que no hay billetes|Que se cambia de moneda
2|¿Cómo se llama la baja general y sostenida de los precios?|Deflación|Devaluación|Inflación|Recesión
2|¿Qué es una «devaluación»?|Que la moneda propia pierde valor frente a otras|Que suben los sueldos|Que se imprime una moneda nueva|Que bajan los impuestos
2|¿Cómo se llama la moneda de Brasil?|Real|Cruzeiro|Peso|Escudo
3|¿Qué moneda tenía Brasil antes del real?|El cruzeiro real|El escudo|El peso brasileño|El austral
2|¿Qué metal precioso respaldaba antes muchas monedas en el «patrón oro»?|El oro|La plata|El cobre|El platino
3|¿En qué país circula el rand?|Sudáfrica|Australia|India|Indonesia''';

  // inglés | español | dificultad
  static const _englishData = r'''dog|perro|1
cat|gato|1
house|casa|1
water|agua|1
book|libro|1
apple|manzana|1
red|rojo|1
blue|azul|1
green|verde|1
yellow|amarillo|1
black|negro|1
white|blanco|1
sun|sol|1
moon|luna|1
star|estrella|1
tree|árbol|1
flower|flor|1
car|auto|1
bird|pájaro|1
fish|pez|1
milk|leche|1
bread|pan|1
cheese|queso|1
chair|silla|1
table|mesa|1
door|puerta|1
window|ventana|1
friend|amigo|1
mother|madre|1
father|padre|1
brother|hermano|1
sister|hermana|1
school|escuela|1
teacher|maestro|1
day|día|1
night|noche|1
hot|caliente|1
cold|frío|1
big|grande|1
small|pequeño|1
happy|feliz|1
sad|triste|1
one|uno|1
two|dos|1
three|tres|1
hand|mano|1
head|cabeza|1
eye|ojo|1
horse|caballo|1
cow|vaca|1
kitchen|cocina|2
bedroom|dormitorio|2
garden|jardín|2
river|río|2
mountain|montaña|2
beach|playa|2
city|ciudad|2
country|país|2
street|calle|2
bridge|puente|2
church|iglesia|2
hospital|hospital|2
library|biblioteca|2
shoe|zapato|2
shirt|camisa|2
hat|sombrero|2
clock|reloj|2
key|llave|2
money|dinero|2
work|trabajo|2
weather|clima|2
rain|lluvia|2
snow|nieve|2
wind|viento|2
cloud|nube|2
spring|primavera|2
summer|verano|2
autumn|otoño|2
winter|invierno|2
morning|mañana|2
afternoon|tarde|2
yesterday|ayer|2
always|siempre|2
never|nunca|2
fast|rápido|2
slow|lento|2
strong|fuerte|2
weak|débil|2
tall|alto|2
short|bajo|2
rich|rico|2
poor|pobre|2
beautiful|hermoso|2
ugly|feo|2
easy|fácil|2
difficult|difícil|2
cheap|barato|2
expensive|caro|2
empty|vacío|2
full|lleno|2
old|viejo|2
young|joven|2
new|nuevo|2
to run|correr|2
to eat|comer|2
to drink|beber|2
to sleep|dormir|2
to read|leer|2
to write|escribir|2
to sing|cantar|2
to dance|bailar|2
to swim|nadar|2
to fly|volar|2
to buy|comprar|2
to sell|vender|2
to open|abrir|2
to close|cerrar|2
to learn|aprender|2
to teach|enseñar|2
to listen|escuchar|2
to speak|hablar|2
to walk|caminar|2
to cook|cocinar|2
butterfly|mariposa|3
bee|abeja|3
spider|araña|3
turtle|tortuga|3
rabbit|conejo|3
sheep|oveja|3
goat|cabra|3
pig|cerdo|3
chicken|pollo|3
duck|pato|3
owl|búho|3
whale|ballena|3
shark|tiburón|3
squirrel|ardilla|3
frog|rana|3
knife|cuchillo|3
fork|tenedor|3
spoon|cuchara|3
pillow|almohada|3
blanket|manta|3
mirror|espejo|3
ladder|escalera|3
hammer|martillo|3
nail|clavo|3
scissors|tijera|3
wheel|rueda|3
grape|uva|3
pear|pera|3
peach|durazno|3
strawberry|frutilla|3
lemon|limón|3
garlic|ajo|3
onion|cebolla|3
carrot|zanahoria|3
pumpkin|calabaza|3
cherry|cereza|3
honey|miel|3
flour|harina|3
sugar|azúcar|3
salt|sal|3
pepper|pimienta|3
knee|rodilla|3
elbow|codo|3
shoulder|hombro|3
tooth|diente|3
tongue|lengua|3
neck|cuello|3
heart|corazón|3
blood|sangre|3
bone|hueso|3
wedding|boda|3
birthday|cumpleaños|3
gift|regalo|3
dream|sueño|3
fear|miedo|3
lightning|relámpago|3
thunder|trueno|3
island|isla|3
lake|lago|3
forest|bosque|3
desert|desierto|3
cave|cueva|3
sky|cielo|3
earth|tierra|3
to borrow|pedir prestado|3
to forget|olvidar|3
to remember|recordar|3
to choose|elegir|3
to win|ganar|3
to lose|perder|3
to break|romper|3
to throw|lanzar|3
to catch|atrapar|3
to grow|crecer|3
to understand|entender|2
to believe|creer|2
to need|necesitar|1
to want|querer|1
to find|encontrar|2
to give|dar|1
to take|tomar|1
to bring|traer|2
to send|enviar|2
to build|construir|2
to wait|esperar|2
to try|intentar|2
to begin|empezar|2
to finish|terminar|2
to laugh|reír|2
to cry|llorar|2
to cut|cortar|2
to pull|tirar de|3
to push|empujar|2
to hide|esconder|3
to fight|pelear|2
to kill|matar|2
to die|morir|2
to live|vivir|1
to travel|viajar|1
to pay|pagar|1
to clean|limpiar|2
to wash|lavar|2
to drive|manejar|2
to ride|montar|3
to climb|trepar|3
to fall|caer|2
to jump|saltar|2
to shout|gritar|3
to whisper|susurrar|3
to smell|oler|3
to taste|probar el sabor|3
to touch|tocar|2
to hear|oír|2
to watch|mirar|2
to answer|responder|2
to ask|preguntar|2
to explain|explicar|2
to agree|estar de acuerdo|3
to complain|quejarse|3
to forgive|perdonar|3
to hurt|lastimar|3
to wear|llevar puesto|3
to share|compartir|2
to save|ahorrar|3
to spend|gastar|3
to look for|buscar|2
to wake up|despertarse|2
to get up|levantarse|2
to turn off|apagar|3
to turn on|encender|3
plate|plato|1
cup|taza|1
glass|vaso|1
bottle|botella|1
towel|toalla|2
soap|jabón|2
umbrella|paraguas|2
wallet|billetera|2
glasses|anteojos|2
ring|anillo|2
necklace|collar|3
jacket|campera|2
trousers|pantalón|2
skirt|pollera|2
socks|medias|2
gloves|guantes|2
scarf|bufanda|3
boots|botas|2
belt|cinturón|3
pocket|bolsillo|3
button|botón|2
roof|techo|2
floor|piso|2
wall|pared|2
stairs|escaleras|2
ceiling|cielorraso|3
neighbor|vecino|2
uncle|tío|1
aunt|tía|1
cousin|primo|2
grandfather|abuelo|1
grandmother|abuela|1
husband|esposo|2
wife|esposa|2
daughter|hija|1
son|hijo|1
nephew|sobrino|3
niece|sobrina|3
farmer|granjero|2
nurse|enfermera|2
lawyer|abogado|3
firefighter|bombero|2
baker|panadero|2
butcher|carnicero|3
plumber|plomero|3
truck|camión|2
ship|barco|1
train|tren|1
plane|avión|1
bike|bicicleta|1
airport|aeropuerto|2
station|estación|2
ticket|boleto|2
map|mapa|1
journey|viaje|3
hungry|hambriento|2
thirsty|sediento|3
tired|cansado|2
angry|enojado|2
scared|asustado|2
proud|orgulloso|3
brave|valiente|3
lazy|perezoso|2
busy|ocupado|2
quiet|silencioso|2
loud|ruidoso|3
dirty|sucio|2
clean|limpio|2
wet|mojado|2
dry|seco|2
heavy|pesado|2
light (weight)|liviano|3
dark|oscuro|2
bright|brillante|3
deep|profundo|3
wide|ancho|3
narrow|angosto|3
soft|suave|2
hard|duro|2
sweet|dulce|1
sour|ácido|3
bitter|amargo|3
early|temprano|2
soon|pronto|2
today|hoy|1
tonight|esta noche|2
week|semana|1
month|mes|1
year|año|1
century|siglo|2
holiday|feriado o vacaciones|3
countryside|campo|3
wheat|trigo|3
corn|maíz|2
rice|arroz|1
meat|carne|1
egg|huevo|1
butter|manteca|2
soup|sopa|1
cake|torta|1
cookie|galletita|2
juice|jugo|1''';

  // símbolo | nombre | número atómico | dificultad
  static const _elementData = r'''H|Hidrógeno|1|1
He|Helio|2|1
Li|Litio|3|2
Be|Berilio|4|3
B|Boro|5|3
C|Carbono|6|1
N|Nitrógeno|7|1
O|Oxígeno|8|1
F|Flúor|9|2
Ne|Neón|10|2
Na|Sodio|11|2
Mg|Magnesio|12|2
Al|Aluminio|13|2
Si|Silicio|14|2
P|Fósforo|15|2
S|Azufre|16|2
Cl|Cloro|17|2
Ar|Argón|18|3
K|Potasio|19|2
Ca|Calcio|20|2
Ti|Titanio|22|3
Cr|Cromo|24|3
Mn|Manganeso|25|3
Fe|Hierro|26|1
Co|Cobalto|27|3
Ni|Níquel|28|2
Cu|Cobre|29|2
Zn|Cinc|30|2
As|Arsénico|33|3
Br|Bromo|35|3
Kr|Kriptón|36|3
Sr|Estroncio|38|3
Ag|Plata|47|2
Sn|Estaño|50|2
I|Yodo|53|2
Xe|Xenón|54|3
Cs|Cesio|55|3
Ba|Bario|56|3
W|Wolframio|74|3
Pt|Platino|78|2
Au|Oro|79|1
Hg|Mercurio|80|2
Pb|Plomo|82|2
Rn|Radón|86|3
Ra|Radio|88|3
U|Uranio|92|2
Pu|Plutonio|94|3
Sc|Escandio|21|3
V|Vanadio|23|3
Ga|Galio|31|3
Ge|Germanio|32|3
Se|Selenio|34|3
Rb|Rubidio|37|3
Y|Itrio|39|3
Zr|Circonio|40|3
Nb|Niobio|41|3
Mo|Molibdeno|42|3
Tc|Tecnecio|43|3
Ru|Rutenio|44|3
Rh|Rodio|45|3
Pd|Paladio|46|3
Cd|Cadmio|48|3
In|Indio|49|3
Sb|Antimonio|51|3
Te|Telurio|52|3
La|Lantano|57|3
Ce|Cerio|58|3
Nd|Neodimio|60|3
Gd|Gadolinio|64|3
Hf|Hafnio|72|3
Ta|Tantalio|73|3
Re|Renio|75|3
Os|Osmio|76|3
Ir|Iridio|77|3
Tl|Talio|81|3
Bi|Bismuto|83|3
Po|Polonio|84|3
Fr|Francio|87|3
Ac|Actinio|89|3
Th|Torio|90|3
Np|Neptunio|93|3
Am|Americio|95|3
Cm|Curio|96|3
Es|Einstenio|99|3
Fm|Fermio|100|3
Md|Mendelevio|101|3
No|Nobelio|102|3
Og|Oganesón|118|3
Pr|Praseodimio|59|3
Pm|Prometio|61|3
Sm|Samario|62|3
Eu|Europio|63|3
Tb|Terbio|65|3
Dy|Disprosio|66|3
Ho|Holmio|67|3
Er|Erbio|68|3
Tm|Tulio|69|3
Yb|Iterbio|70|3
Lu|Lutecio|71|3
At|Astato|85|3
Pa|Protactinio|91|3
Bk|Berkelio|97|3
Cf|Californio|98|3
Lr|Lawrencio|103|3
Rf|Rutherfordio|104|3
Db|Dubnio|105|3
Sg|Seaborgio|106|3
Bh|Bohrio|107|3
Hs|Hasio|108|3
Mt|Meitnerio|109|3
Ds|Darmstatio|110|3
Rg|Roentgenio|111|3
Cn|Copernicio|112|3
Nh|Nihonio|113|3
Fl|Flerovio|114|3
Mc|Moscovio|115|3
Lv|Livermorio|116|3
Ts|Teneso|117|3''';
}
