import 'dart:math';

/// Mordisco (lógica pura) para 1 a 4 jugadores en el mismo laberinto:
/// 5 laberintos que se sortean, puntitos, pastillas de poder, 4 fantasmas con
/// personalidad, frutita y niveles. Si dos jugadores se chocan rebotan, salvo que
/// uno tenga la pastilla: ése se come al otro.
class Pacman {
  static const mazes = <String, List<String>>{
    'original': [
      '###################',
      '#o.......#.......o#',
      '#.##.###.#.###.##.#',
      '#.................#',
      '#.##.#.#####.#.##.#',
      '#....#...#...#....#',
      '####.### # ###.####',
      '___#.#       #.#___',
      '####.# ##-## #.####',
      '    .  #GGG#  .    ',
      '####.# ##### #.####',
      '___#.#       #.#___',
      '####.# ##### #.####',
      '#........#........#',
      '#.##.###.#.###.##.#',
      '#o.#.....P.....#.o#',
      '##.#.#.#####.#.#.##',
      '#....#...#...#....#',
      '#.######.#.######.#',
      '#.................#',
      '###################',
    ],
    'clasico': [
      '###################',
      '#o.......#.......o#',
      '#.##.###.#.###.##.#',
      '#.................#',
      '#.##.#.#####.#.##.#',
      '#....#...#...#....#',
      '####.### # ###.####',
      '___#.#       #.#___',
      '####.# ##-## #.####',
      '    .  #GGG#  .    ',
      '####.# ##### #.####',
      '___#.#       #.#___',
      '####.# ##### #.####',
      '#........#........#',
      '#.##.###.#.###.##.#',
      '#o.#...........#.o#',
      '##.#.#.#####.#.#.##',
      '#....#...#...#....#',
      '#.######.#.######.#',
      '#.................#',
      '###################',
    ],
    'pasillos': [
      '###################',
      '#o...............o#',
      '#.###.###.###.###.#',
      '#.#.............#.#',
      '#.#.#.##.#.##.#.#.#',
      '#.................#',
      '####.### # ###.####',
      '___#.#       #.#___',
      '####.# ##-## #.####',
      '    .  #GGG#  .    ',
      '####.# ##### #.####',
      '___#.#       #.#___',
      '####.# ##### #.####',
      '#.................#',
      '#.##.#.##.##.#.##.#',
      '#o.#.#.......#.#.o#',
      '##...###.#.###...##',
      '#..#.....#.....#..#',
      '#.##.###.#.###.##.#',
      '#.................#',
      '###################',
    ],
    'cruces': [
      '###################',
      '#o...#.......#...o#',
      '#.#..#.##.##.#..#.#',
      '#.#.............#.#',
      '#...#.###.###.#...#',
      '#.................#',
      '####.### # ###.####',
      '___#.#       #.#___',
      '####.# ##-## #.####',
      '    .  #GGG#  .    ',
      '####.# ##### #.####',
      '___#.#       #.#___',
      '####.# ##### #.####',
      '#......#...#......#',
      '#.#.##.#.#.#.##.#.#',
      '#o#.............#o#',
      '#...#.##.#.##.#...#',
      '#.#.#....#....#.#.#',
      '#.#.#.#######.#.#.#',
      '#.................#',
      '###################',
    ],
    'abierto': [
      '###################',
      '#o...............o#',
      '#.#.#.###.###.#.#.#',
      '#.................#',
      '#.###.#.###.#.###.#',
      '#.....#.....#.....#',
      '####.### # ###.####',
      '___#.#       #.#___',
      '####.# ##-## #.####',
      '    .  #GGG#  .    ',
      '####.# ##### #.####',
      '___#.#       #.#___',
      '####.# ##### #.####',
      '#.................#',
      '#.#.###.#.#.###.#.#',
      '#o...............o#',
      '#.##.#.#.#.#.#.##.#',
      '#....#.......#....#',
      '#.##.#.##.##.#.##.#',
      '#.................#',
      '###################',
    ],
  };
  static final mazeNames = mazes.keys.toList();
  static const w = 19, h = 21;
  static const door = (9, 8), exitTile = (9, 7), fruitTile = (9, 11);
  static const spawns = [(9, 15), (1, 19), (17, 19), (9, 19)];
  static const dirs = [(0, -1), (-1, 0), (0, 1), (1, 0)]; // arriba, izquierda, abajo, derecha

  late List<String> maze;
  late int mazeIndex;

  /// 0 nada, 1 puntito, 2 pastilla de poder.
  late List<int> food;
  final Random _rnd;
  final List<PacPlayer> players;
  late List<Ghost> ghosts;

  int level = 1;
  double time = 0, _since = 0, _modeT = 0, frightT = 0, readyT = 1.6;
  bool over = false;
  int _eatenThisLevel = 0;
  (int, int)? fruit;
  double fruitT = 0;

  /// Lo que pasó en el último [update]: (evento, id del jugador o '').
  final List<(String, String)> events = [];
  final List<(double, double, int)> popups = []; // x, y, puntos

  Pacman({int? seed, List<String> ids = const ['yo'], int? maze})
      : _rnd = Random(seed),
        players = [for (var i = 0; i < ids.length && i < 4; i++) PacPlayer(ids[i], i)] {
    mazeIndex = maze ?? 0;
    _newLevel();
  }

  bool get solo => players.length == 1;
  PacPlayer? byId(String id) => players.where((p) => p.id == id).firstOrNull;

  /// Compatibilidad con el modo de un jugador.
  PacPlayer get me => players.first;
  Actor get pac => players.first.a;
  int get score => players.first.score;
  set score(int v) => players.first.score = v;
  int get lives => players.first.lives;
  bool get dying => players.first.deadT > 0;
  double get deathT => players.first.deadT;
  int get ghostsEaten => players.first.ghostsEaten;
  (int, int)? get wanted => players.first.wanted;
  set wanted((int, int)? d) => players.first.wanted = d;

  bool wall(int x, int y) {
    if (y < 0 || y >= h) return true;
    final c = maze[y][x % w];
    return c == '#' || c == '_' || c == '-' || c == 'G';
  }

  static bool wallIn(List<String> maze, int x, int y) {
    if (y < 0 || y >= h) return true;
    final c = maze[y][x % w];
    return c == '#' || c == '_' || c == '-' || c == 'G';
  }

  int get pelletsLeft => food.where((f) => f > 0).length;

  void _newLevel() {
    maze = mazes[mazeNames[mazeIndex % mazeNames.length]]!;
    food = [
      for (var y = 0; y < h; y++)
        for (var x = 0; x < w; x++) maze[y][x] == '.' ? 1 : (maze[y][x] == 'o' ? 2 : 0)
    ];
    _eatenThisLevel = 0;
    fruit = null;
    _resetActors();
  }

  void _resetActors() {
    for (final p in players) {
      _respawn(p, shield: 0);
    }
    ghosts = [
      Ghost('rojo', 9, 7, release: 0),
      Ghost('rosa', 9, 9, release: 1.5),
      Ghost('celeste', 8, 9, release: 5),
      Ghost('naranja', 10, 9, release: 9),
    ];
    ghosts[0].state = 'out';
    _modeT = 0;
    _since = 0;
    frightT = 0;
    readyT = 1.6;
  }

  void _respawn(PacPlayer p, {double shield = 2}) {
    final s = spawns[p.slot % spawns.length];
    p.a = Actor(s.$1, s.$2, p.slot.isEven ? (-1, 0) : (1, 0));
    p.wanted = null;
    p.deadT = 0;
    p.powerT = 0;
    p.shieldT = shield;
  }

  double get _pacSpeed => 7.0 + .3 * min(level - 1, 6);
  double get _ghostSpeed => 4.9 + .35 * min(level - 1, 6); // arrancan lentos y apuran por nivel
  double get _frightLength => max(2.5, 7.0 - level * .8);

  bool get _chase {
    const plan = [7.0, 20.0, 7.0, 20.0, 5.0];
    var t = _modeT;
    for (var k = 0; k < plan.length; k++) {
      if (t < plan[k]) return k.isOdd;
      t -= plan[k];
    }
    return true;
  }

  /// El jugador [id] pide ir para un lado.
  void steer((int, int) d, [String? id]) {
    final p = id == null ? players.first : byId(id);
    if (p == null || p.out) return;
    p.wanted = d;
    if (d.$1 == -p.a.dir.$1 && d.$2 == -p.a.dir.$2 && p.a.prog > 0) p.a.reverse();
  }

  void update(double dt) {
    events.clear();
    if (over) return;
    time += dt;
    if (readyT > 0) {
      readyT -= dt;
      return;
    }
    _since += dt;
    for (final p in players) {
      p.powerT = max(0, p.powerT - dt);
      p.shieldT = max(0, p.shieldT - dt);
      p.bumpT = max(0, p.bumpT - dt);
      if (p.deadT > 0) {
        p.deadT -= dt;
        if (p.deadT <= 0) {
          p.deadT = 0;
          if (p.lives <= 0) {
            p.out = true;
            events.add(('out', p.id));
          } else if (solo) {
            _resetActors();
            return;
          } else {
            _respawn(p);
          }
        }
      }
    }
    if (frightT > 0) {
      frightT -= dt;
      if (frightT <= 0) {
        for (final g in ghosts) {
          if (g.state == 'out') g.scared = false;
        }
      }
    } else {
      _modeT += dt;
    }
    if (fruit != null) {
      fruitT -= dt;
      if (fruitT <= 0) fruit = null;
    }
    for (final p in players) {
      if (p.alive) _movePac(p, dt);
    }
    for (final g in ghosts) {
      _moveGhost(g, dt);
    }
    _collideGhosts();
    _collidePlayers();
    if (pelletsLeft == 0) {
      level++;
      events.add(('level', ''));
      mazeIndex = (mazeIndex + 1 + _rnd.nextInt(mazeNames.length - 1)) % mazeNames.length; // otro laberinto
      _newLevel();
    }
    _checkOver();
  }

  void _checkOver() {
    final inGame = players.where((p) => !p.out).toList();
    if (inGame.isEmpty) {
      over = true;
    } else if (!solo && inGame.length == 1) {
      // queda uno solo: si ya va ganando, terminó
      final last = inGame.first;
      if (players.where((p) => p != last).every((p) => p.score < last.score)) over = true;
    }
    if (over) events.add(('over', ''));
  }

  // ---------------- jugadores ----------------
  void _movePac(PacPlayer p, double dt) {
    final a = p.a;
    var move = _pacSpeed * dt;
    while (move > 0) {
      if (a.prog == 0) {
        _eat(p, a.x, a.y);
        final want = p.wanted;
        if (want != null && _open(a.x, a.y, want)) {
          a.dir = want;
        } else if (!_open(a.x, a.y, a.dir)) {
          a.moving = false;
          return;
        }
        a.moving = true;
      }
      final step = min(1 - a.prog, move);
      a.prog += step;
      move -= step;
      if (a.prog >= 1 - 1e-9) a.advance();
    }
  }

  bool _open(int x, int y, (int, int) d) => !wall((x + d.$1) % w, y + d.$2);

  void _eat(PacPlayer p, int x, int y) {
    final i = y * w + (x % w);
    final f = food[i];
    if (f == 1) {
      food[i] = 0;
      p.score += 10;
      _eatenThisLevel++;
      events.add(('pellet', p.id));
    } else if (f == 2) {
      food[i] = 0;
      p.score += 50;
      _eatenThisLevel++;
      frightT = _frightLength;
      p.powerT = _frightLength;
      p.chain = 0;
      for (final g in ghosts) {
        if (g.state == 'out') {
          g.scared = true;
          g.reverse();
        }
      }
      events.add(('power', p.id));
    }
    if ((_eatenThisLevel == 60 || _eatenThisLevel == 120) && fruit == null) {
      fruit = fruitTile;
      fruitT = 9;
    }
    if (fruit != null && fruit == (x % w, y)) {
      final pts = 100 * level + 200;
      p.score += pts;
      popups.add((x.toDouble(), y.toDouble(), pts));
      fruit = null;
      events.add(('fruit', p.id));
    }
  }

  // ---------------- fantasmas ----------------
  PacPlayer? _nearest(Ghost g) {
    PacPlayer? best;
    var bd = 1e9;
    for (final p in players) {
      if (!p.alive) continue;
      final d = ((p.a.x - g.x) * (p.a.x - g.x) + (p.a.y - g.y) * (p.a.y - g.y)).toDouble();
      if (d < bd) {
        bd = d;
        best = p;
      }
    }
    return best;
  }

  (int, int) _target(Ghost g) {
    if (g.state == 'eaten') return exitTile;
    final scatter = switch (g.name) { 'rojo' => (w - 2, -2), 'rosa' => (1, -2), 'celeste' => (w - 1, h + 1), _ => (0, h + 1) };
    final p = _nearest(g);
    if (!_chase || p == null) return scatter;
    final px = p.a.x, py = p.a.y, d = p.a.dir;
    switch (g.name) {
      case 'rosa':
        return (px + d.$1 * 4, py + d.$2 * 4);
      case 'celeste':
        final b = ghosts[0];
        return ((px + d.$1 * 2) * 2 - b.x, (py + d.$2 * 2) * 2 - b.y);
      case 'naranja':
        final dist = (g.x - px) * (g.x - px) + (g.y - py) * (g.y - py);
        return dist > 64 ? (px, py) : scatter;
      default:
        return (px, py);
    }
  }

  void _moveGhost(Ghost g, double dt) {
    if (g.state == 'house') {
      g.wait -= dt;
      g.bob += dt;
      if (_since >= g.release && g.wait <= 0) {
        g.state = 'out';
        g.x = exitTile.$1;
        g.y = exitTile.$2;
        g.prog = 0;
        g.dir = _rnd.nextBool() ? (-1, 0) : (1, 0);
        g.scared = false;
      }
      return;
    }
    final tunnel = g.y == 9 && (g.x < 4 || g.x > w - 5);
    var speed = g.state == 'eaten' ? 14.0 : (g.scared ? 3.6 : _ghostSpeed);
    if (tunnel && g.state != 'eaten') speed *= .55;
    var move = speed * dt;
    while (move > 0) {
      if (g.prog == 0) {
        if (g.state == 'eaten' && (g.x, g.y) == exitTile) {
          g.state = 'house';
          g.x = door.$1;
          g.y = 9;
          g.wait = 1.2;
          g.scared = false;
          return;
        }
        g.dir = _choose(g);
      }
      final step = min(1 - g.prog, move);
      g.prog += step;
      move -= step;
      if (g.prog >= 1 - 1e-9) g.advance();
    }
  }

  (int, int) _choose(Ghost g) {
    final options = [
      for (final d in dirs)
        if (!(d.$1 == -g.dir.$1 && d.$2 == -g.dir.$2) && _open(g.x, g.y, d)) d
    ];
    if (options.isEmpty) return (-g.dir.$1, -g.dir.$2);
    if (g.scared && g.state == 'out') return options[_rnd.nextInt(options.length)];
    final t = _target(g);
    double dist((int, int) d) {
      final nx = g.x + d.$1, ny = g.y + d.$2;
      return ((nx - t.$1) * (nx - t.$1) + (ny - t.$2) * (ny - t.$2)).toDouble();
    }

    options.sort((a, b) => dist(a).compareTo(dist(b)));
    return options.first;
  }

  static bool _touch((double, double) a, (double, double) b, [double r = .6]) {
    var dx = (a.$1 - b.$1).abs();
    if (dx > w / 2) dx = w - dx; // túnel
    return dx < r && (a.$2 - b.$2).abs() < r;
  }

  void _kill(PacPlayer p) {
    p.lives--;
    p.deadT = 1.5;
    p.powerT = 0;
    events.add(('die', p.id));
  }

  void _collideGhosts() {
    for (final p in players) {
      if (!p.alive || p.shieldT > 0) continue;
      for (final g in ghosts) {
        if (g.state != 'out' || !_touch(p.a.pos, g.pos)) continue;
        if (g.scared) {
          p.chain++;
          final pts = 100 * pow(2, p.chain).toInt(); // 200, 400, 800, 1600
          p.score += pts;
          p.ghostsEaten++;
          popups.add((g.pos.$1, g.pos.$2, pts));
          g.state = 'eaten';
          g.scared = false;
          events.add(('ghost', p.id));
        } else {
          _kill(p);
          if (solo) return;
          break;
        }
      }
    }
  }

  void _collidePlayers() {
    for (var i = 0; i < players.length; i++) {
      for (var j = i + 1; j < players.length; j++) {
        final a = players[i], b = players[j];
        if (!a.alive || !b.alive || !_touch(a.a.pos, b.a.pos, .75)) continue;
        final aPow = a.powerT > 0 && b.shieldT <= 0, bPow = b.powerT > 0 && a.shieldT <= 0;
        if (aPow && !bPow) {
          _eatPlayer(a, b);
        } else if (bPow && !aPow) {
          _eatPlayer(b, a);
        } else if (a.bumpT <= 0 && b.bumpT <= 0) {
          // rebotan
          a.a.reverse();
          b.a.reverse();
          a.wanted = a.a.dir;
          b.wanted = b.a.dir;
          a.bumpT = b.bumpT = .45;
          events.add(('bump', a.id));
          events.add(('bump', b.id));
        }
      }
    }
  }

  void _eatPlayer(PacPlayer eater, PacPlayer victim) {
    eater.score += 500;
    eater.eatenPlayers++;
    popups.add((victim.a.pos.$1, victim.a.pos.$2, 500));
    events.add(('eatplayer', eater.id));
    _kill(victim);
  }

  // ---------------- red ----------------
  /// Estado completo para mandarlo a los demás jugadores.
  Map<String, dynamic> snapshot() => {
        'mi': mazeIndex,
        'lv': level,
        'f': food.map((f) => '$f').join(),
        'fr': double.parse(frightT.toStringAsFixed(2)),
        'rd': double.parse(readyT.toStringAsFixed(2)),
        if (fruit != null) 'fu': [fruit!.$1, fruit!.$2],
        'P': [
          for (final p in players)
            [
              p.id,
              double.parse(p.a.pos.$1.toStringAsFixed(2)),
              double.parse(p.a.pos.$2.toStringAsFixed(2)),
              p.a.dir.$1,
              p.a.dir.$2,
              p.a.moving ? 1 : 0,
              p.score,
              p.lives,
              p.powerT > 0 ? double.parse(p.powerT.toStringAsFixed(1)) : 0,
              p.deadT > 0 ? double.parse((1 - p.deadT / 1.5).toStringAsFixed(2)) : 0,
              p.out ? 1 : 0,
              p.shieldT > 0 ? 1 : 0,
            ]
        ],
        'G': [
          for (final g in ghosts)
            [
              g.name,
              double.parse((g.state == 'house' ? g.x.toDouble() : g.pos.$1).toStringAsFixed(2)),
              double.parse((g.state == 'house' ? g.y + sin(g.bob * 6) * .18 : g.pos.$2).toStringAsFixed(2)),
              g.state == 'eaten' ? 2 : (g.scared ? 1 : 0),
              g.dir.$1,
              g.dir.$2,
            ]
        ],
        'over': over,
      };
}

class PacPlayer {
  final String id;
  final int slot;
  late Actor a;
  int lives = 3, score = 0, chain = 0, ghostsEaten = 0, eatenPlayers = 0;
  double powerT = 0, deadT = 0, shieldT = 0, bumpT = 0;
  (int, int)? wanted;
  bool out = false;
  PacPlayer(this.id, this.slot);
  bool get alive => !out && deadT <= 0;
}

/// Algo que camina por el laberinto de casilla en casilla.
class Actor {
  int x, y;
  (int, int) dir;
  double prog = 0;
  bool moving = true;
  Actor(this.x, this.y, this.dir);

  void advance() {
    x = (x + dir.$1) % Pacman.w;
    y += dir.$2;
    prog = 0;
  }

  void reverse() {
    if (prog > 0) {
      x = (x + dir.$1) % Pacman.w;
      y += dir.$2;
      prog = 1 - prog;
    }
    dir = (-dir.$1, -dir.$2);
  }

  (double, double) get pos {
    var px = x + dir.$1 * prog;
    if (px < -.5) px += Pacman.w;
    if (px > Pacman.w - .5) px -= Pacman.w;
    return (px, y + dir.$2 * prog);
  }
}

class Ghost extends Actor {
  final String name;
  final double release;
  String state = 'house';
  bool scared = false;
  double wait = 0, bob = 0;
  Ghost(this.name, int x, int y, {required this.release}) : super(x, y, (0, -1));
}
