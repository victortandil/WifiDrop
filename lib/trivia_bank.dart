import 'dart:math';


/// Una pregunta de Sabelotodo: texto, 4 opciones (la correcta es [c]) y dificultad 1 a 3.
class TQ {
  final String cat, q;
  final List<String> o;
  final int c, d;
  const TQ(this.cat, this.q, this.o, this.c, this.d);

  Map<String, dynamic> toJson() => {'k': cat, 'q': q, 'o': o, 'c': c, 'd': d};
  factory TQ.fromJson(Map j) => TQ('${j['k']}', '${j['q']}', [for (final x in j['o'] as List) '$x'], (j['c'] as num?)?.toInt() ?? -1, (j['d'] as num).toInt());

  /// La misma pregunta sin decir cuál es la correcta (para mandarla a los jugadores).
  Map<String, dynamic> toPublic() => {'k': cat, 'q': q, 'o': o, 'd': d};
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
    TCat('espectaculos', 'Espectáculos', '🎭', 0xFFBE185D),
    TCat('curiosos', 'Datos curiosos', '🤓', 0xFF0F766E),
    TCat('increible', 'Aunque no lo crea', '😲', 0xFFA21CAF),
    TCat('acertijos', 'Adivinanzas y acertijos', '🧩', 0xFF15803D),
    TCat('deportes', 'Deportes', '⚽', 0xFF22C55E),
    TCat('tecnologia', 'Tecnología', '💻', 0xFF64748B),
    TCat('inventos', 'Inventos', '💡', 0xFFFACC15),
    TCat('comida', 'Comida', '🍝', 0xFFF97316),
    TCat('mitologia', 'Mitología', '⚡', 0xFF6366F1),
  ];

  static TCat cat(String id) => cats.firstWhere((c) => c.id == id, orElse: () => cats.first);

  /// Tope de preguntas por categoría, para que estén niveladas.
  static const maxPerCat = 90;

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

  // ids de preguntas ya salidas en esta sesión (para no repetir)
  static final _seen = <String>{};

  /// [n] preguntas al azar de [catIds] (vacío = todas), con las opciones mezcladas,
  /// alternando categorías y sin repetir las que ya salieron (mientras haya).
  static List<TQ> pick(Set<String> catIds, int n, Random r) {
    final pool = all().where((q) => catIds.isEmpty || catIds.contains(q.cat)).toList();
    var fresh = pool.where((q) => !_seen.contains(q.q + q.o[q.c])).toList();
    if (fresh.length < n) {
      _seen.removeWhere((k) => pool.any((q) => q.q + q.o[q.c] == k));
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
      _seen.add(q.q + q.o[q.c]);
    }
    return [for (final q in out) shuffled(q, r)];
  }

  /// Mezcla las opciones manteniendo cuál es la correcta.
  static TQ shuffled(TQ q, Random r) {
    final idx = [0, 1, 2, 3]..shuffle(r);
    return TQ(q.cat, q.q, [for (final i in idx) q.o[i]], idx.indexOf(q.c), q.d);
  }

  // ---------------- armado ----------------
  static List<TQ> _build() {
    final out = <TQ>[];
    final r = Random(20261212);
    _curated(out);
    _countries(out, r);
    _provinces(out, r);
    _elements(out, r);
    _english(out, r);
    _math(out, Random(7));
    _roman(out, Random(11));
    _units(out, Random(13));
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

  static void _curated(List<TQ> out) {
    String cat = 'cultura';
    for (final ln in _curatedData.split('\n')) {
      if (ln.startsWith('## ')) {
        cat = ln.substring(3).split('|').first;
        continue;
      }
      final p = ln.split('|');
      if (p.length != 6) continue;
      out.add(TQ(cat, p[1], p.sublist(2), 0, int.parse(p[0])));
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
      }
      if (cur != '-') {
        final curs = {for (final o in rows) if (o[3] != '-' && o[3] != 'euro') o[3]}.toList();
        out.add(TQ('monedas', '¿Cuál es la moneda de $name?', [cur, ..._wrong(cur, cur == 'euro' ? ['libra esterlina', 'franco suizo', 'corona sueca'] : [], [...curs, 'euro'], r)], 0, min(3, tier + (cur == 'euro' ? 0 : 1))));
      }
      if (lang != '-') {
        final langs = {for (final o in rows) if (o[4] != '-') o[4]}.toList();
        out.add(TQ('idiomas', '¿Qué idioma se habla principalmente en $name?', [lang, ..._wrong(lang, const [], langs, r)], 0, tier));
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
      out.add(TQ('ingles', '¿Qué significa "${w[0]}"?', [w[1], ..._wrong(w[1], sameKindEs, es, r)], 0, d));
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
    for (var i = 0; i < 600; i++) {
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
    for (var i = 0; i < 260; i++) {
      final n = i < 60 ? 1 + r.nextInt(40) : (i < 160 ? 41 + r.nextInt(460) : 500 + r.nextInt(2500));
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
    ];
    for (var i = 0; i < 160; i++) {
      final (from, to, f, d) = conv[i % conv.length];
      final n = 2 + r.nextInt(i < 80 ? 8 : 40);
      final v = n * f;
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
Samoa|Apia|Oceanía|-|-|3''';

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
1|¿Qué necesitan las plantas para hacer la fotosíntesis?|Luz solar|Oscuridad|Sal|Arena
1|¿Qué instrumento sirve para ver cosas muy pequeñas?|Microscopio|Telescopio|Periscopio|Estetoscopio
1|¿Qué instrumento mide la temperatura?|Termómetro|Barómetro|Velocímetro|Balanza
1|¿Qué atrae un imán?|El hierro|La madera|El plástico|El vidrio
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
1|¿Qué herramienta usa un pintor para mezclar colores?|La paleta|El cincel|El torno|La tijera
1|¿Qué hace un escultor?|Esculturas|Canciones|Libros|Películas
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
1|¿Qué significa "wifi" en la práctica?|Internet inalámbrico|Un cable de red|Un tipo de pantalla|Un antivirus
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
2|¿Qué es un "bug" en informática?|Un error en un programa|Un virus físico|Un cable roto|Un tipo de teclado
2|¿Qué significa USB?|Bus serie universal|Unidad de sistema básico|Usuario sin bloqueo|Unidad de soporte binario
2|¿Qué unidad es más grande?|Terabyte|Gigabyte|Megabyte|Kilobyte
2|¿Cuántos megabytes tiene aproximadamente un gigabyte?|1.000|100|10|1.000.000
2|¿Qué tecnología inalámbrica conecta auriculares de corto alcance?|Bluetooth|GPS|Wifi 6E|NFC
2|¿Qué sistema usa satélites para saber tu ubicación?|GPS|Bluetooth|USB|HDMI
2|¿Qué es un "router"?|Un aparato que reparte la conexión de red|Un tipo de mouse|Un programa de dibujo|Un disco rígido
2|¿Qué lenguaje se usa para estructurar páginas web?|HTML|Python|C|SQL
2|¿Qué es el "phishing"?|Engaños para robar datos haciéndose pasar por otro|Un juego de pesca|Un tipo de cable|Una red social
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
3|¿Qué es el código abierto?|Software cuyo código puede ver y modificar cualquiera|Un programa gratis sin código|Una contraseña pública|Un virus
3|¿Qué es una dirección IP?|Un número que identifica a un dispositivo en una red|Una contraseña|Un correo|Un tipo de cable
3|¿Qué tecnología permite pagar acercando el celular?|NFC|Bluetooth clásico|Infrarrojo|GPS
3|¿Qué sigla identifica a la red móvil de quinta generación?|5G|4K|LTE|Wi-Fi 5
3|¿En qué año se lanzó el primer iPhone?|2007|2004|2010|2001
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
1|¿Qué se usa para hacer pan?|Harina|Arroz|Azúcar|Sal sola
1|¿De qué está hecho el chocolate?|Cacao|Café|Vainilla|Maní
1|¿Qué fruta es amarilla, larga y se pela?|Banana|Manzana|Pera|Ciruela
1|¿Qué animal produce los huevos que comemos habitualmente?|La gallina|El pato|La codorniz|El avestruz
1|¿Qué comida argentina es una masa rellena y horneada o frita?|Empanada|Locro|Milanesa|Choripán
1|¿Qué es un choripán?|Chorizo en pan|Pan con queso|Pollo frito|Una ensalada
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
1|¿Qué se aplaude al final de una función?|La actuación de los artistas|El precio de la entrada|La comida|El estacionamiento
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
3|¿En qué provincia está el volcán Lanín?|Neuquén|Río Negro|Mendoza|Chubut''';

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
to grow|crecer|3''';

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
Pu|Plutonio|94|3''';
}
