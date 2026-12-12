import 'dart:math';

import 'package:flutter/material.dart';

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
  final Color color;
  const TCat(this.id, this.name, this.emoji, this.color);
}

/// Banco de preguntas: cientos escritas a mano y miles generadas a partir de datos
/// firmes (países, química, inglés, cálculo, números romanos, unidades).
class TriviaBank {
  static const cats = <TCat>[
    TCat('cultura', 'Cultura general', '⭐', Color(0xFFF59E0B)),
    TCat('historia', 'Historia', '🏛️', Color(0xFFB45309)),
    TCat('geografia', 'Geografía', '🗺️', Color(0xFF0EA5E9)),
    TCat('capitales', 'Capitales', '🏙️', Color(0xFF2563EB)),
    TCat('continentes', 'Continentes', '🌍', Color(0xFF0D9488)),
    TCat('monedas', 'Monedas', '💰', Color(0xFFCA8A04)),
    TCat('idiomas', 'Idiomas del mundo', '🗣️', Color(0xFF7C3AED)),
    TCat('argentina', 'Argentina', '🧉', Color(0xFF38BDF8)),
    TCat('provincias', 'Provincias argentinas', '📍', Color(0xFF0284C7)),
    TCat('ciencia', 'Ciencia', '🔬', Color(0xFF16A34A)),
    TCat('quimica', 'Química', '⚗️', Color(0xFF059669)),
    TCat('cuerpo', 'Cuerpo humano', '🫀', Color(0xFFDC2626)),
    TCat('animales', 'Animales', '🐾', Color(0xFF65A30D)),
    TCat('espacio', 'Espacio', '🪐', Color(0xFF4F46E5)),
    TCat('matematica', 'Cálculo mental', '🧮', Color(0xFFDB2777)),
    TCat('romanos', 'Números romanos', '🏺', Color(0xFF9333EA)),
    TCat('unidades', 'Medidas y unidades', '📏', Color(0xFF0891B2)),
    TCat('ingles', 'Inglés', '🇬🇧', Color(0xFF1D4ED8)),
    TCat('palabras', 'Sinónimos y antónimos', '🔤', Color(0xFFC026D3)),
    TCat('ortografia', 'Ortografía', '✏️', Color(0xFFE11D48)),
    TCat('refranes', 'Refranes', '💬', Color(0xFFEA580C)),
    TCat('literatura', 'Literatura', '📚', Color(0xFF92400E)),
    TCat('arte', 'Arte', '🎨', Color(0xFFD946EF)),
    TCat('musica', 'Música', '🎵', Color(0xFF8B5CF6)),
    TCat('cine', 'Cine y TV', '🎬', Color(0xFFEF4444)),
    TCat('deportes', 'Deportes', '⚽', Color(0xFF22C55E)),
    TCat('tecnologia', 'Tecnología', '💻', Color(0xFF64748B)),
    TCat('inventos', 'Inventos', '💡', Color(0xFFFACC15)),
    TCat('comida', 'Comida', '🍝', Color(0xFFF97316)),
    TCat('mitologia', 'Mitología', '⚡', Color(0xFF6366F1)),
  ];

  static TCat cat(String id) => cats.firstWhere((c) => c.id == id, orElse: () => cats.first);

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
    return out;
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
  static const _countryData = '''Argentina|Buenos Aires|América|peso argentino|español|1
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
  static const _curatedData = '''## historia|Historia|🏛️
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
3|¿Cuál es el número que sigue en: 1, 1, 2, 3, 5, 8...?|13|11|10|16''';

  // inglés | español | dificultad
  static const _englishData = '''dog|perro|1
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
  static const _elementData = '''H|Hidrógeno|1|1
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
