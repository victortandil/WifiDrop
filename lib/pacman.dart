import 'dart:math';

/// Pac-Man (lógica pura): laberinto, puntitos, pastillas de poder, 4 fantasmas con
/// personalidad (persigue, embosca, flanquea, tímido), vidas, niveles y frutita.
class Pacman {
  static const maze = [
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
  ];
  static final int w = maze[0].length, h = maze.length;
  static const door = (9, 8), exitTile = (9, 7);
  static const dirs = [(0, -1), (-1, 0), (0, 1), (1, 0)]; // arriba, izquierda, abajo, derecha

  /// 0 nada, 1 puntito, 2 pastilla de poder.
  late List<int> food;
  final Random _rnd;

  late Actor pac;
  late List<Ghost> ghosts;
  (int, int)? wanted; // dirección que pidió el jugador

  int score = 0, lives = 3, level = 1;
  int ghostsEaten = 0; // total (para el modo de a dos)
  int _chain = 0; // fantasmas comidos con la misma pastilla
  double time = 0, _since = 0, _modeT = 0, frightT = 0, deathT = 0, readyT = 1.6, attackT = 0;
  bool over = false;
  bool get dying => deathT > 0;
  int _eatenThisLevel = 0;

  // frutita
  (int, int)? fruit;
  double fruitT = 0;

  /// Lo que pasó en el último [update] (para sonidos y efectos).
  final List<String> events = [];
  final List<(double, double, int)> popups = []; // x, y, puntos

  Pacman({int? seed}) : _rnd = Random(seed) {
    _newLevel();
  }

  static bool isWall(int x, int y) {
    if (y < 0 || y >= h) return true;
    final c = maze[y][x % w];
    return c == '#' || c == '_' || c == '-' || c == 'G';
  }

  int get pelletsLeft => food.where((f) => f > 0).length;

  void _newLevel() {
    food = [
      for (var y = 0; y < h; y++)
        for (var x = 0; x < w; x++) maze[y][x] == '.' ? 1 : (maze[y][x] == 'o' ? 2 : 0)
    ];
    _eatenThisLevel = 0;
    fruit = null;
    _resetActors();
  }

  void _resetActors() {
    pac = Actor(9, 15, (-1, 0));
    wanted = null;
    ghosts = [
      Ghost('blinky', 9, 7, release: 0),
      Ghost('pinky', 9, 9, release: 1.5),
      Ghost('inky', 8, 9, release: 5),
      Ghost('clyde', 10, 9, release: 9),
    ];
    ghosts[0].state = 'out';
    _modeT = 0;
    _since = 0;
    frightT = 0;
    readyT = 1.6;
  }

  double get _pacSpeed => 7.2 + .35 * min(level - 1, 6);
  double get _ghostSpeed => (6.6 + .4 * min(level - 1, 6)) * (attackT > 0 ? 1.28 : 1);
  double get _frightLength => max(2.0, 7.0 - level * .8);

  /// Persecución o dispersión según el tiempo del nivel.
  bool get _chase {
    const plan = [7.0, 20.0, 7.0, 20.0, 5.0];
    var t = _modeT;
    for (var k = 0; k < plan.length; k++) {
      if (t < plan[k]) return k.isOdd;
      t -= plan[k];
    }
    return true;
  }

  /// El jugador pide ir para un lado (se aplica en la próxima esquina que se pueda).
  void steer((int, int) d) {
    wanted = d;
    // darse vuelta es inmediato
    if (d.$1 == -pac.dir.$1 && d.$2 == -pac.dir.$2 && pac.prog > 0) {
      pac.reverse();
    }
  }

  /// Le mandan un ataque: los fantasmas van más rápido un rato.
  void attack([double secs = 6]) {
    attackT = max(attackT, secs);
    events.add('attack');
  }

  void update(double dt) {
    events.clear();
    if (over) return;
    time += dt;
    attackT = max(0, attackT - dt);
    if (readyT > 0) {
      readyT -= dt;
      return;
    }
    _since += dt;
    if (dying) {
      deathT -= dt;
      if (deathT <= 0) {
        deathT = 0;
        if (lives <= 0) {
          over = true;
          events.add('over');
        } else {
          _resetActors();
        }
      }
      return;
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

    _movePac(dt);
    for (final g in ghosts) {
      _moveGhost(g, dt);
    }
    _collide();
    if (pelletsLeft == 0) {
      level++;
      events.add('level');
      _newLevel();
    }
  }

  // ---------------- pac ----------------
  void _movePac(double dt) {
    var move = _pacSpeed * dt;
    while (move > 0) {
      if (pac.prog == 0) {
        _eat(pac.x, pac.y);
        final want = wanted;
        if (want != null && _open(pac.x, pac.y, want)) {
          pac.dir = want;
        } else if (!_open(pac.x, pac.y, pac.dir)) {
          pac.moving = false;
          return;
        }
        pac.moving = true;
      }
      final step = min(1 - pac.prog, move);
      pac.prog += step;
      move -= step;
      if (pac.prog >= 1 - 1e-9) pac.advance();
    }
  }

  bool _open(int x, int y, (int, int) d) => !isWall((x + d.$1) % w, y + d.$2);

  void _eat(int x, int y) {
    final i = y * w + (x % w);
    final f = food[i];
    if (f == 1) {
      food[i] = 0;
      score += 10;
      _eatenThisLevel++;
      events.add('pellet');
    } else if (f == 2) {
      food[i] = 0;
      score += 50;
      _eatenThisLevel++;
      frightT = _frightLength;
      _chain = 0;
      for (final g in ghosts) {
        if (g.state == 'out') {
          g.scared = true;
          g.reverse();
        }
      }
      events.add('power');
    }
    if ((_eatenThisLevel == 60 || _eatenThisLevel == 120) && fruit == null) {
      fruit = (9, 11);
      fruitT = 9;
    }
    if (fruit != null && fruit == (x % w, y)) {
      final pts = 100 * level + 200;
      score += pts;
      popups.add((x.toDouble(), y.toDouble(), pts));
      fruit = null;
      events.add('fruit');
    }
  }

  // ---------------- fantasmas ----------------
  (int, int) _target(Ghost g) {
    if (g.state == 'eaten') return exitTile;
    if (!_chase) {
      return switch (g.name) { 'blinky' => (w - 2, -2), 'pinky' => (1, -2), 'inky' => (w - 1, h + 1), _ => (0, h + 1) };
    }
    final px = pac.x, py = pac.y, d = pac.dir;
    switch (g.name) {
      case 'pinky':
        return (px + d.$1 * 4, py + d.$2 * 4);
      case 'inky':
        final b = ghosts[0];
        final ax = px + d.$1 * 2, ay = py + d.$2 * 2;
        return (ax * 2 - b.x, ay * 2 - b.y);
      case 'clyde':
        final dist = (g.x - px) * (g.x - px) + (g.y - py) * (g.y - py);
        return dist > 64 ? (px, py) : (0, h + 1);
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
    var speed = g.state == 'eaten' ? 15.0 : (g.scared ? 4.2 : _ghostSpeed);
    if (tunnel && g.state != 'eaten') speed *= .55;
    var move = speed * dt;
    while (move > 0) {
      if (g.prog == 0) {
        if (g.state == 'eaten' && (g.x, g.y) == exitTile) {
          // llegó a la casa: revive al ratito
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
    options.sort((a, b) {
      double dist((int, int) d) {
        final nx = g.x + d.$1, ny = g.y + d.$2;
        return ((nx - t.$1) * (nx - t.$1) + (ny - t.$2) * (ny - t.$2)).toDouble();
      }

      return dist(a).compareTo(dist(b));
    });
    return options.first;
  }

  void _collide() {
    final (px, py) = pac.pos;
    for (final g in ghosts) {
      if (g.state != 'out') continue;
      final (gx, gy) = g.pos;
      var dx = (gx - px).abs();
      if (dx > w / 2) dx = w - dx; // túnel
      if (dx < .6 && (gy - py).abs() < .6) {
        if (g.scared) {
          _chain++;
          final pts = 100 * pow(2, _chain).toInt(); // 200, 400, 800, 1600
          score += pts;
          ghostsEaten++;
          popups.add((gx, gy, pts));
          g.state = 'eaten';
          g.scared = false;
          events.add('ghost');
        } else {
          lives--;
          deathT = 1.5;
          events.add('die');
          return;
        }
      }
    }
  }

  /// Foto liviana para el otro equipo: comida en texto + posiciones.
  Map<String, dynamic> snapshot() => {
        'f': food.map((f) => '$f').join(),
        'p': [pac.pos.$1, pac.pos.$2],
        'g': [for (final g in ghosts) [g.pos.$1, g.pos.$2, g.scared ? 1 : (g.state == 'eaten' ? 2 : 0)]],
      };
}

/// Algo que camina por el laberinto de casilla en casilla.
class Actor {
  int x, y;
  (int, int) dir;
  double prog = 0; // 0 a 1 hacia la casilla siguiente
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

  /// Posición continua (en casillas).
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
  String state = 'house'; // house · out · eaten
  bool scared = false;
  double wait = 0, bob = 0;
  Ghost(this.name, int x, int y, {required this.release}) : super(x, y, (0, -1));
}
