import 'dart:math';

import 'personas.dart';
import 'spanish_deck.dart';

/// Truco argentino con la baraja de 40. De 2 (uno contra uno) o de 4 (parejas: 0 y 2 contra 1 y 3).
///
/// Jugadas:
/// · [0, carta] tirar una carta
/// · [1, canto] cantar: 1 envido, 2 real envido, 3 falta envido, 4 truco, 5 retruco, 6 vale cuatro
/// · [2] quiero · [3] no quiero · [4] me voy al mazo · [-1] siguiente mano
class Truco {
  static const envido = 1, realEnvido = 2, faltaEnvido = 3, truco = 4, retruco = 5, vale4 = 6;
  static const callNames = ['', 'Envido', 'Real envido', 'Falta envido', 'Truco', 'Retruco', 'Vale cuatro'];

  final int players, seed, target;
  final bool flor;
  List<int> score = [0, 0]; // por equipo (0: asientos pares, 1: impares)
  // ---- lo que se aprende mirando jugar a cada uno (todo a la vista, se rearma igual) ----
  /// Cantos de truco que se pudieron juzgar (se vieron sus tres cartas) y cuántos fueron mentira.
  late List<int> trucoSeen = List.filled(players, 0), trucoLies = List.filled(players, 0);
  /// Lo mismo con el envido (se supo su tanto).
  late List<int> envSeen = List.filled(players, 0), envLies = List.filled(players, 0);
  /// Cuántas veces le cantaron y cuántas dijo «no quiero».
  late List<int> faced = List.filled(players, 0), folds = List.filled(players, 0);
  /// Lo que ya se sabía de cada uno por partidas anteriores (lo pone la pantalla, no se rearma):
  /// [truco juzgados, truco mentidos, envido juzgados, envido mentidos, le cantaron, no quiso].
  late List<List<int>> prior = List.generate(players, (_) => List.filled(6, 0));
  List<int> profileOf(int s) => [trucoSeen[s], trucoLies[s], envSeen[s], envLies[s], faced[s], folds[s]];
  final List<(int, bool)> _callsHand = []; // (asiento, ¿envido?) cantados en esta mano
  int handNo = -1, dealer = -1;
  List<List<int>> hands = [];
  List<List<int>> played = []; // por asiento: cartas tiradas, en orden
  List<List<(int, int)>> tricks = []; // cada baza: (asiento, carta)
  List<int> trickWinner = []; // equipo que ganó cada baza, o -1 parda
  int turn = 0, mano = 0, lead = 0;
  // cantos
  List<int> envCalls = []; // cadena de envido
  int envTeam = -1; // quién cantó el último envido
  bool envDone = false; // ya se cantó/jugó el envido
  int trucoLevel = 1; // puntos que vale la mano ahora (1, 2, 3, 4)
  int trucoOwner = -1; // equipo que puede subir el truco (-1: cualquiera)
  int pending = 0; // canto esperando respuesta (1..6) o 0
  int pendingFrom = -1; // asiento que cantó
  int responder = -1; // asiento que tiene que responder
  int resumeTurn = 0; // a quién le toca tirar después de responder
  (int, int, int)? _suspended; // truco que quedó esperando porque «el envido está primero»
  bool handOver = false;
  int? winner; // equipo ganador de la partida
  String lastEvent = '';
  List<String> events = []; // lo que pasó en la mano (para mostrar)
  List<int> envValues = []; // envido de cada asiento (se muestra al querer)
  /// Último envido resuelto: quién ganó (-1 si no se quiso), puntos, equipo que se los llevó
  /// y el número de jugada en que se resolvió (para mostrarlo en pantalla).
  int envWinner = -1, envPts = 0, envTeamWon = -1, envAt = -1;
  List<int> florPts = [0, 0];
  // ---- duelo de flor: las dos parejas tienen flor ----
  /// 0: nada · 1: el segundo decide (achico / contraflor / al resto) · 7: contraflor · 8: contraflor al resto.
  int florPending = 0;
  /// Quiénes ya cantaron su flor, y quiénes la perdieron por tirar sin cantarla.
  Set<int> florSung = {}, florLost = {};
  bool hasFlorNow(int s) => flor && hasFlor(allCards(s));

  /// ¿Puede cantar flor ahora? En su turno antes de tirar la primera carta, o al responder un envido
  /// (la flor lo anula) o el primer truco.
  bool canFlor(int seat) {
    if (!flor || handOver || florPending != 0 || !hasFlorNow(seat)) return false;
    if (florSung.contains(seat) || florLost.contains(seat) || played[seat].isNotEmpty) return false;
    if (pending == 0) return turn == seat;
    return responder == seat && (pending <= faltaEnvido || (pending == truco && trucoLevel == 1));
  }
  int florResponder = -1, florFrom = -1, florFirst = -1;
  bool _florWasContra = false;
  static const florAchico = 0, florContra = 1, florResto = 2, florQuiero = 3, florNoQuiero = 4;
  /// Flor de cada asiento (20 + las tres cartas), para mostrar al final del duelo.
  int florValue(int s) => 20 + allCards(s).fold(0, (a, c) => a + _envVal(c));
  /// Qué puede responder [seat] en el duelo de flor.
  List<int> florOptions(int seat) {
    if (florPending == 0 || seat != florResponder || handOver) return const [];
    if (florPending == 1) return const [florAchico, florContra, florResto];
    if (florPending == 7) return const [florQuiero, florNoQuiero, florResto];
    return const [florQuiero, florNoQuiero];
  }
  final List<List<int>> history = [];
  final List<int> movers = [];

  Truco(this.players, this.seed, {this.target = 30, this.flor = false}) {
    _newHand();
  }

  bool get over => winner != null;
  int team(int seat) => seat % 2;
  int next(int seat) => (seat + 1) % players;

  /// Poder de la carta en el truco (más alto gana).
  static int power(int c) {
    final n = esNumber(c), s = esSuit(c);
    if (n == 1 && s == 0) return 14;
    if (n == 1 && s == 1) return 13;
    if (n == 7 && s == 0) return 12;
    if (n == 7 && s == 2) return 11;
    return switch (n) { 3 => 10, 2 => 9, 1 => 8, 12 => 7, 11 => 6, 10 => 5, 7 => 4, 6 => 3, 5 => 2, _ => 1 };
  }

  static int _envVal(int c) => esNumber(c) >= 10 ? 0 : esNumber(c);

  /// Envido de unas cartas: dos del mismo palo = 20 + sus valores; si no, la más alta.
  static int envidoOf(List<int> cards) {
    var best = 0;
    for (var a = 0; a < cards.length; a++) {
      best = max(best, _envVal(cards[a]));
      for (var b = a + 1; b < cards.length; b++) {
        if (esSuit(cards[a]) == esSuit(cards[b])) best = max(best, 20 + _envVal(cards[a]) + _envVal(cards[b]));
      }
    }
    return best;
  }

  /// Las cartas que forman el envido (las que se muestran al final de la mano).
  static List<int> envidoCards(List<int> cards) {
    var best = -1;
    var pick = <int>[];
    for (var a = 0; a < cards.length; a++) {
      if (_envVal(cards[a]) > best) {
        best = _envVal(cards[a]);
        pick = [cards[a]];
      }
    }
    for (var a = 0; a < cards.length; a++) {
      for (var b = a + 1; b < cards.length; b++) {
        if (esSuit(cards[a]) == esSuit(cards[b]) && 20 + _envVal(cards[a]) + _envVal(cards[b]) > best) {
          best = 20 + _envVal(cards[a]) + _envVal(cards[b]);
          pick = [cards[a], cards[b]];
        }
      }
    }
    return pick;
  }

  static bool hasFlor(List<int> cards) => cards.length == 3 && cards.every((c) => esSuit(c) == esSuit(cards.first));

  List<int> allCards(int seat) => [...hands[seat], ...played[seat]];

  void _newHand() {
    handNo++;
    dealer = (dealer + 1) % players;
    final deck = spanishDeck40()..shuffle(Random(seed * 7919 + handNo * 977));
    hands = List.generate(players, (_) => <int>[]);
    played = List.generate(players, (_) => <int>[]);
    var k = 0;
    for (var r = 0; r < 3; r++) {
      for (var j = 1; j <= players; j++) {
        hands[(dealer + j) % players].add(deck[k++]);
      }
    }
    mano = next(dealer);
    turn = mano;
    lead = mano;
    tricks = [[]];
    trickWinner = [];
    envCalls = [];
    envWinner = -1;
    envAt = -1;
    envPts = 0;
    envTeamWon = -1;
    envTeam = -1;
    envDone = false;
    trucoLevel = 1;
    trucoOwner = -1;
    _suspended = null;
    pending = 0;
    pendingFrom = -1;
    responder = -1;
    handOver = false;
    events = [];
    _callsHand.clear();
    lastEvent = '';
    envValues = [for (var s = 0; s < players; s++) envidoOf(hands[s])];
    florPts = [0, 0];
    florPending = 0;
    florResponder = -1;
    florFrom = -1;
    florFirst = -1;
    _florWasContra = false;
    // la flor la canta cada uno en su turno (antes de tirar su primera carta)
    florSung = {};
    florLost = {};
  }

  int _dist(int s) => (s - mano + players) % players; // qué tan cerca de la mano
  String _who(int s) => 'J${s + 1}';

  bool _checkWin() {
    for (var t = 0; t < 2; t++) {
      if (score[t] >= target) {
        score[t] = min(score[t], target);
        winner = t;
        handOver = true;
        return true;
      }
    }
    return false;
  }

  // ---------------- qué se puede hacer ----------------
  bool get firstTrick => trickWinner.isEmpty;

  /// ¿[seat] puede cantar envido ahora? (en la primera baza, antes de tirar su carta)
  bool canEnvido(int seat) {
    if (handOver || envDone || !firstTrick || florPending != 0) return false;
    if (hasFlorNow(seat) && !florLost.contains(seat)) return false; // con flor se canta flor
    // subir un envido que me cantaron: se puede aunque yo ya haya tirado mi carta
    if (pending >= envido && pending <= faltaEnvido && responder == seat) return true;
    if (played[seat].isNotEmpty) return false;
    if (pending == 0) return turn == seat && trucoLevel == 1; // con el truco querido ya no hay envido
    // "el envido está primero": al responder un truco (solo el primer truco) se puede cantar envido
    if (pending == truco && responder == seat && envCalls.isEmpty) return true;
    // subir un envido cantado
    if (pending >= envido && pending <= faltaEnvido && responder == seat) return true;
    return false;
  }

  List<int> envidoOptions(int seat) {
    if (!canEnvido(seat)) return const [];
    if (pending >= envido && pending <= faltaEnvido) {
      final last = envCalls.last;
      final nEnv = envCalls.where((c) => c == envido).length;
      return [if (last == envido && nEnv < 2) envido, if (last < realEnvido) realEnvido, if (last < faltaEnvido) faltaEnvido];
    }
    return const [envido, realEnvido, faltaEnvido];
  }

  /// Próximo canto de truco que puede hacer [seat], o 0.
  int trucoOption(int seat) {
    if (handOver || trucoLevel >= 4 || florPending != 0) return 0;
    if (pending >= envido && pending <= faltaEnvido) return 0;
    if (trucoOwner >= 0 && trucoOwner != team(seat)) return 0;
    if (pending >= truco) {
      // subir mientras responde
      if (responder != seat || pending >= vale4) return 0;
      return pending + 1;
    }
    if (turn != seat) return 0;
    return [truco, truco, retruco, vale4][trucoLevel];
  }

  bool canPlay(int seat) => !handOver && pending == 0 && florPending == 0 && turn == seat;

  // ---------------- jugar ----------------
  bool apply(int seat, List<int> m) {
    if (over || m.isEmpty || seat < 0 || seat >= players) return false;
    if (m[0] == -1) {
      if (!handOver) return false;
      _rec(seat, m);
      _newHand();
      return true;
    }
    if (handOver) return false;
    if (florPending != 0) {
      // mientras se define la flor, solo se responde eso
      if (m[0] != 6 || m.length < 2 || !florOptions(seat).contains(m[1])) return false;
      _rec(seat, m);
      _florAnswer(seat, m[1]);
      return true;
    }
    switch (m[0]) {
      case 7:
        if (!canFlor(seat)) return false;
        _rec(seat, m);
        _singFlor(seat);
        return true;
      case 0:
        if (!canPlay(seat) || m.length < 2 || !hands[seat].contains(m[1])) return false;
        _rec(seat, m);
        if (hasFlorNow(seat) && played[seat].isEmpty && !florSung.contains(seat) && !florLost.contains(seat)) {
          florLost.add(seat);
          events.add('${_who(seat)} se olvidó de cantar la flor');
        }
        _play(seat, m[1]);
        return true;
      case 1:
        if (m.length < 2) return false;
        final c = m[1];
        if (c <= faltaEnvido) {
          if (!envidoOptions(seat).contains(c)) return false;
          if (pending == truco) {
            // el envido está primero: el truco queda en espera hasta resolver el envido
            _suspended = (pending, pendingFrom, responder);
            events.add('${_who(seat)}: el envido está primero');
          } else if (pending == 0) {
            resumeTurn = turn;
          }
          envCalls.add(c);
          envTeam = team(seat);
        } else {
          if (trucoOption(seat) != c) return false;
          if (pending >= truco) {
            // sube: se da por querido lo anterior
            trucoLevel = pending - 2; // truco=4→2, retruco=5→3
          } else {
            resumeTurn = turn;
          }
        }
        _rec(seat, m);
        _callsHand.add((seat, c <= faltaEnvido));
        pending = c;
        pendingFrom = seat;
        responder = _firstOpponent(seat);
        events.add('${_who(seat)}: ¡${callNames[c]}!');
        lastEvent = callNames[c];
        return true;
      case 2:
      case 3:
        if (pending == 0 || responder != seat) return false;
        _rec(seat, m);
        final yes = m[0] == 2;
        faced[seat]++;
        if (!yes) folds[seat]++;
        events.add('${_who(seat)}: ${yes ? 'Quiero' : 'No quiero'}');
        lastEvent = yes ? 'Quiero' : 'No quiero';
        if (pending <= faltaEnvido) {
          _resolveEnvido(yes);
        } else {
          _resolveTruco(yes, seat);
        }
        return true;
      case 4:
        if (!(turn == seat || responder == seat)) return false;
        _rec(seat, m);
        events.add('${_who(seat)}: Me voy al mazo');
        lastEvent = 'Me voy al mazo';
        final other = 1 - team(seat);
        var pts = pending >= truco ? max(1, trucoLevel) : trucoLevel;
        _suspended = null;
        if (pending >= envido && pending <= faltaEnvido) {
          // irse con un envido cantado = no quererlo
          score[other] += _envRejected();
          envDone = true;
          pending = 0;
        }
        // en la primera baza, sin envido jugado, el rival suma un punto más
        if (firstTrick && !envDone && played[seat].isEmpty) pts += 1;
        _endHand(other, pts);
        return true;
    }
    return false;
  }

  void _rec(int seat, List<int> m) {
    history.add(List.of(m));
    movers.add(seat);
  }

  int _firstOpponent(int seat) {
    var s = next(seat);
    while (team(s) == team(seat)) {
      s = next(s);
    }
    return s;
  }

  /// Canta flor: anula el envido; si la otra pareja también tiene, empieza el duelo; si no, +3.
  void _singFlor(int seat) {
    florSung.add(seat);
    events.add('${_who(seat)}: ¡Flor!');
    lastEvent = 'Flor';
    envDone = true;
    if (pending >= envido && pending <= faltaEnvido) {
      // la flor tapa el envido que estaba cantado
      envCalls = [];
      envTeam = -1;
      final sus = _suspended;
      _suspended = null;
      if (sus != null) {
        pending = sus.$1;
        pendingFrom = sus.$2;
        responder = sus.$3;
      } else {
        pending = 0;
        responder = -1;
        turn = resumeTurn;
      }
    }
    final rivals = [
      for (var k = 1; k < players; k++)
        if (team((seat + k) % players) != team(seat) && hasFlorNow((seat + k) % players) && !florLost.contains((seat + k) % players)) (seat + k) % players
    ];
    if (rivals.isNotEmpty) {
      florFirst = seat;
      florFrom = seat;
      florResponder = rivals.first;
      florPending = 1;
      return;
    }
    florPts[team(seat)] += 3;
    score[team(seat)] += 3;
    _checkWin();
  }

  static const florNames = ['Flor y flor (3 cada uno)', 'Contraflor', 'Contraflor al resto', 'Quiero', 'No quiero'];

  void _florAnswer(int seat, int a) {
    events.add('${_who(seat)}: ${florNames[a]}');
    lastEvent = florNames[a];
    int best() {
      final fs = [for (var s = 0; s < players; s++) if (hasFlor(allCards(s))) s];
      return fs.reduce((x, y) => florValue(x) > florValue(y) || (florValue(x) == florValue(y) && _dist(x) < _dist(y)) ? x : y);
    }

    void award(int t, int pts) {
      florPts[t] += pts;
      score[t] += pts;
      florPending = 0;
      florResponder = -1;
      for (var s = 0; s < players; s++) {
        if (hasFlorNow(s)) florSung.add(s);
      }
      _checkWin();
    }

    switch (a) {
      case florAchico:
        // las dos cantaron flor y nadie subió con contraflor: 3 para cada uno
        florPts[team(florFirst)] += 3;
        score[team(florFirst)] += 3;
        award(team(seat), 3);
      case florContra:
        florPending = 7;
        florFrom = seat;
        florResponder = florFirst;
        _florWasContra = true;
      case florResto:
        florPending = 8;
        final other = florResponder == florFirst ? florFrom : florFirst;
        florFrom = seat;
        florResponder = other;
      case florQuiero:
        final b = best();
        events.add('Flor: ${[for (var s = 0; s < players; s++) if (hasFlor(allCards(s))) '${_who(s)} ${florValue(s)}'].join(' · ')}');
        // al resto: lo que le falta al otro (al que pierde) para ganar
        award(team(b), florPending == 7 ? 6 : max(1, target - score[1 - team(b)]));
      case florNoQuiero:
        award(team(florFrom), florPending == 8 && _florWasContra ? 6 : 4);
    }
  }

  int _envAccepted() {
    if (envCalls.contains(faltaEnvido)) {
      final lead = max(score[0], score[1]);
      return max(1, target - lead);
    }
    return envCalls.fold(0, (a, c) => a + (c == envido ? 2 : 3));
  }

  int _envRejected() {
    if (envCalls.length <= 1) return 1;
    final prev = envCalls.sublist(0, envCalls.length - 1);
    if (prev.contains(faltaEnvido)) return 1;
    return prev.fold(0, (a, c) => a + (c == envido ? 2 : 3));
  }

  void _resolveEnvido(bool yes) {
    envDone = true;
    final caller = envTeam;
    if (!yes) {
      envWinner = -1;
      envPts = _envRejected();
      envTeamWon = caller;
      envAt = history.length;
      score[caller] += _envRejected();
      events.add('No quiso: +${_envRejected()} para ${caller == 0 ? 'Nosotros' : 'Ellos'}');
    } else {
      // gana el mejor envido; si empatan, la pareja de quien es más mano
      var best = -1;
      for (var s = 0; s < players; s++) {
        if (best < 0 || envValues[s] > envValues[best] || (envValues[s] == envValues[best] && _dist(s) < _dist(best))) best = s;
      }
      final pts = _envAccepted();
      score[team(best)] += pts;
      envWinner = best;
      envPts = pts;
      envTeamWon = team(best);
      envAt = history.length;
      events.add('Envido: ${[for (var s = 0; s < players; s++) '${_who(s)} ${envValues[s]}'].join(' · ')} → +$pts');
      lastEvent = 'Envido: gana ${_who(best)} con ${envValues[best]}';
    }
    final sus = _suspended;
    _suspended = null;
    if (sus != null && !_checkWin()) {
      // vuelve el truco que estaba esperando respuesta
      pending = sus.$1;
      pendingFrom = sus.$2;
      responder = sus.$3;
      return;
    }
    pending = 0;
    responder = -1;
    turn = resumeTurn;
    _checkWin();
  }

  void _resolveTruco(bool yes, int seat) {
    if (!yes) {
      // no quiso: gana la mano quien cantó, con lo que valía antes
      final pts = pending - 3 - 0; // truco→1, retruco→2, vale4→3
      pending = 0;
      _endHand(team(pendingFrom), max(1, pts));
      return;
    }
    trucoLevel = pending - 2; // truco 2, retruco 3, vale cuatro 4
    trucoOwner = team(seat); // ahora puede subir quien aceptó
    pending = 0;
    responder = -1;
    turn = resumeTurn;
  }

  void _play(int seat, int card) {
    hands[seat].remove(card);
    played[seat].add(card);
    tricks.last.add((seat, card));
    lastEvent = '';
    if (tricks.last.length < players) {
      // ¿la mano ya está decidida a la vista de todos? Solo si la carta de la mesa no puede ser
      // superada ni empatada por NINGUNA carta que todavía no apareció (el as de espadas, o el
      // de bastos si el de espadas ya salió...). Lo que tiene cada uno en la mano no se mira:
      // mientras haya una chance, se puede seguir cantando y mintiendo.
      final t = tricks.last;
      final top = t.map((e) => power(e.$2)).reduce(max);
      final topTeams = t.where((e) => power(e.$2) == top).map((e) => team(e.$1)).toSet();
      if (topTeams.length == 1) {
        final tt = topTeams.first;
        final seen = {for (var p = 0; p < players; p++) ...played[p]};
        final unseenMax = [for (var i = 0; i < 48; i++) if (esNumber(i) != 8 && esNumber(i) != 9 && !seen.contains(i)) power(i)].fold<int>(0, max);
        if (top > unseenMax) {
          trickWinner.add(tt);
          final result = _decided();
          if (result >= 0) {
            events.add('La mano ya estaba decidida');
            _endHand(result, trucoLevel);
            return;
          }
          trickWinner.removeLast();
        }
      }
      turn = next(seat);
      resumeTurn = turn;
      return;
    }
    // se completó la baza
    final t = tricks.last;
    final top = t.map((e) => power(e.$2)).reduce(max);
    final best = t.where((e) => power(e.$2) == top).toList();
    final teams = best.map((e) => team(e.$1)).toSet();
    final w = teams.length == 1 ? teams.first : -1;
    trickWinner.add(w);
    final result = _decided();
    if (result >= 0) {
      _endHand(result, trucoLevel);
      return;
    }
    // la próxima baza la empieza quien ganó (en parda, el mismo que empezó)
    lead = w >= 0 ? best.firstWhere((e) => team(e.$1) == w).$1 : lead;
    tricks.add([]);
    turn = lead;
    resumeTurn = turn;
  }

  /// Equipo que ya ganó la mano por bazas, o -1 si sigue.
  int _decided() => _decidedOf(trickWinner);

  int _decidedOf(List<int> tw) {
    int wins(int t) => tw.where((x) => x == t).length;
    final manoTeam = team(mano);
    for (var t = 0; t < 2; t++) {
      if (wins(t) >= 2) return t;
    }
    if (tw.length >= 2) {
      // parda en la primera: gana quien gana la segunda
      if (tw[0] == -1 && tw[1] >= 0) return tw[1];
      // gana la primera y empata la segunda
      if (tw[0] >= 0 && tw[1] == -1) return tw[0];
    }
    if (tw.length == 3) {
      if (tw[2] == -1) return tw[0] >= 0 ? tw[0] : (tw[1] >= 0 ? tw[1] : manoTeam);
      return tw[2];
    }
    return -1;
  }

  /// Al terminar la mano, con lo que quedó a la vista: ¿los que cantaron tenían con qué?
  void _judgeCalls(int winnerTeam) {
    final (said, _) = envSung();
    final doneT = <int>{}, doneE = <int>{};
    for (final (s, isEnv) in _callsHand) {
      if (isEnv) {
        if (doneE.contains(s)) continue;
        final v = said[s] ?? (played[s].length == 3 ? envidoOf(played[s]) : -1);
        if (v < 0) continue;
        doneE.add(s);
        envSeen[s]++;
        if (v < 25) {
          envLies[s]++;
          events.add('${_who(s)} cantó envido con $v');
        }
      } else {
        // con las tres a la vista se sabe; con dos, solo si perdió (si tenía una buena, la habría jugado)
        final n = played[s].length;
        if (doneT.contains(s) || n < 2 || (n == 2 && team(s) == winnerTeam)) continue;
        doneT.add(s);
        trucoSeen[s]++;
        final p = played[s].map(power).toList()..sort((a, b) => b - a);
        final strong = p[0] >= 11 || p[0] + p[1] >= 17;
        if (!strong && p[0] < 9) {
          trucoLies[s]++;
          events.add('${_who(s)} cantó truco sin nada');
        }
      }
    }
    _callsHand.clear();
  }

  /// Qué tan seguido miente [s] (0..1), con una idea previa de 1 de cada 4 mientras no hay datos.
  double lieRate(int s, {bool envido = false}) =>
      envido ? (envLies[s] + prior[s][3] + 1) / (envSeen[s] + prior[s][2] + 4) : (trucoLies[s] + prior[s][1] + 1) / (trucoSeen[s] + prior[s][0] + 4);

  /// Cuántos cantos de [s] ya se pudieron juzgar (esta partida y las anteriores).
  int judged(int s, {bool envido = false}) => envido ? envSeen[s] + prior[s][2] : trucoSeen[s] + prior[s][0];

  /// Qué tan seguido se achica el equipo contrario de [seat] cuando le cantan.
  double foldRate(int seat) {
    var f = 1, n = 3;
    for (var s = 0; s < players; s++) {
      if (team(s) == team(seat)) continue;
      f += folds[s] + prior[s][5];
      n += faced[s] + prior[s][4];
    }
    return f / n;
  }

  int lastHandTeam = -1, lastHandPts = 0;

  void _endHand(int t, int pts) {
    _judgeCalls(t);
    score[t] += pts;
    lastHandTeam = t;
    lastHandPts = pts;
    events.add('${t == 0 ? 'Nosotros' : 'Ellos'} +$pts');
    handOver = true;
    pending = 0;
    responder = -1;
    _checkWin();
  }

  static Truco replay(int players, int seed, int target, bool flor, List moves) {
    final g = Truco(players, seed, target: target, flor: flor);
    for (var i = 0; i < moves.length; i++) {
      final l = [for (final x in moves[i] as List) (x as num).toInt()];
      final s = g._whoActs(l);
      if (s < 0 || !g.apply(s, l)) break;
    }
    return g;
  }

  /// Para rearmar: quién hace esta jugada (responde, o le toca).
  int _whoActs(List<int> m) {
    if (m[0] == -1) return 0;
    if (m[0] == 6) return florResponder;
    if (m[0] == 7) return pending != 0 ? responder : turn;
    if (m[0] == 2 || m[0] == 3) return responder;
    if (m[0] == 1 && pending != 0) return responder;
    if (m[0] == 4 && responder >= 0 && pending != 0) return responder;
    return turn;
  }

  /// Quién tiene que hacer algo ahora (tirar o responder).
  int get actor => florPending != 0 ? florResponder : (pending != 0 ? responder : turn);

  // ---------------- la compu ----------------

  // ---------------- memoria y deducciones (lo que haría una persona) ----------------
  /// Lo que se escuchó en el envido querido, cantando desde la mano: asiento → tanto dicho,
  /// y los que dijeron «son buenas» (tienen como mucho el tanto que estaba ganando).
  (Map<int, int>, Map<int, int>) envSung() {
    final said = <int, int>{}, upper = <int, int>{};
    if (envWinner < 0) return (said, upper);
    var best = -1, bestSeat = -1;
    for (var k = 0; k < players; k++) {
      final s = (mano + k) % players;
      final v = envValues[s];
      if (bestSeat < 0) {
        said[s] = v;
        best = v;
        bestSeat = s;
      } else if (team(s) == team(bestSeat)) {
        continue;
      } else if (v > best) {
        said[s] = v;
        best = v;
        bestSeat = s;
      } else {
        upper[s] = best;
      }
    }
    return (said, upper);
  }

  static final List<int> _deck40 = [for (var i = 0; i < 48; i++) if (esNumber(i) != 8 && esNumber(i) != 9) i];

  /// Todas las combinaciones de [n] cartas de [pool].
  static List<List<int>> _combos(List<int> pool, int n) {
    final out = <List<int>>[];
    void go(int from, List<int> cur) {
      if (cur.length == n) {
        out.add(List.of(cur));
        return;
      }
      for (var i = from; i < pool.length; i++) {
        cur.add(pool[i]);
        go(i + 1, cur);
        cur.removeLast();
      }
    }

    go(0, []);
    return out;
  }

  /// Arma [n] manos posibles de los demás con lo que este jugador sabe: sus cartas, las que ya
  /// salieron (esas ya no las tiene nadie) y lo que cantaron en el envido (si alguien dijo 33
  /// y tiró un 6 de copas, casi seguro le queda el 7 de copas).
  List<List<List<int>>> guessHands(int seat, Random r, int n) {
    final seen = {...hands[seat], for (var p = 0; p < players; p++) ...played[p]};
    final pool = [for (final c in _deck40) if (!seen.contains(c)) c];
    final (said, upper) = envSung();
    // para los que dieron pistas, las combinaciones que encajan con lo que dijeron y tiraron
    final fits = <int, List<List<int>>>{};
    for (var s = 0; s < players; s++) {
      if (s == seat || (!said.containsKey(s) && !upper.containsKey(s))) continue;
      final ok = [
        for (final c in _combos(pool, hands[s].length))
          if (said.containsKey(s) ? envidoOf([...c, ...played[s]]) == said[s] : envidoOf([...c, ...played[s]]) <= upper[s]!) c
      ];
      if (ok.isNotEmpty) fits[s] = ok;
    }
    final out = <List<List<int>>>[];
    for (var k = 0; k < n; k++) {
      List<List<int>>? deal;
      for (var tries = 0; tries < 12 && deal == null; tries++) {
        final used = <int>{};
        final h = List<List<int>>.generate(players, (_) => []);
        var clash = false;
        for (final e in fits.entries) {
          final c = e.value[r.nextInt(e.value.length)];
          if (c.any(used.contains)) {
            clash = true;
            break;
          }
          used.addAll(c);
          h[e.key] = List.of(c);
        }
        if (clash) continue;
        final rest = [for (final c in pool) if (!used.contains(c)) c]..shuffle(r);
        var i = 0;
        for (var s = 0; s < players; s++) {
          if (s == seat) {
            h[s] = List.of(hands[s]);
          } else if (!fits.containsKey(s)) {
            h[s] = rest.sublist(i, i + hands[s].length);
            i += hands[s].length;
          }
        }
        deal = h;
      }
      if (deal == null) {
        final rest = List.of(pool)..shuffle(r);
        var i = 0;
        deal = [
          for (var s = 0; s < players; s++) s == seat ? List.of(hands[s]) : rest.sublist(i, i += hands[s].length)
        ];
      }
      out.add(deal);
    }
    return out;
  }

  /// Juega el resto de la mano con esas cartas (cada uno con una regla simple) y dice qué equipo gana.
  /// Si [first] no es -1, [seat] tira esa carta primero.
  int _playout(List<List<int>> h, int seat, int first) {
    final tw = List.of(trickWinner);
    var cur = List.of(tricks.last);
    var s = pending != 0 ? resumeTurn : turn;
    var ld = lead;
    var firstCard = first;
    while (true) {
      while (cur.length < players) {
        final hand = h[s];
        if (hand.isEmpty) return _decidedOf(tw) >= 0 ? _decidedOf(tw) : team(mano);
        int c;
        if (s == seat && firstCard >= 0) {
          c = firstCard;
          firstCard = -1;
        } else if (cur.isEmpty) {
          c = hand.reduce((a, b) => power(a) >= power(b) ? a : b);
        } else {
          final top = cur.map((e) => power(e.$2)).reduce(max);
          final mine = cur.where((e) => power(e.$2) == top).any((e) => team(e.$1) == team(s));
          final low = hand.reduce((a, b) => power(a) <= power(b) ? a : b);
          if (mine) {
            c = low;
          } else {
            final beat = hand.where((x) => power(x) > top).toList();
            c = beat.isEmpty ? low : beat.reduce((a, b) => power(a) <= power(b) ? a : b);
          }
        }
        hand.remove(c);
        cur.add((s, c));
        s = next(s);
      }
      final top = cur.map((e) => power(e.$2)).reduce(max);
      final best = cur.where((e) => power(e.$2) == top).toList();
      final teams = best.map((e) => team(e.$1)).toSet();
      final w = teams.length == 1 ? teams.first : -1;
      tw.add(w);
      final res = _decidedOf(tw);
      if (res >= 0) return res;
      ld = w >= 0 ? best.firstWhere((e) => team(e.$1) == w).$1 : ld;
      cur = [];
      s = ld;
    }
  }

  /// Probabilidad (0..1) de que el equipo de [seat] gane la mano, imaginando muchas veces
  /// lo que pueden tener los demás. Con [first], si tira esa carta ahora.
  double winChance(int seat, Random r, {int samples = 80, int first = -1, List<List<List<int>>>? deals}) {
    final ds = deals ?? guessHands(seat, r, samples);
    var w = 0;
    for (final d in ds) {
      if (_playout([for (final x in d) List.of(x)], seat, first) == team(seat)) w++;
    }
    return w / ds.length;
  }

  /// Probabilidad de ganar el envido con [mine] puntos (de mi pareja), según lo que se vio en la mesa.
  double envChance(int seat, int mine, Random r, {int samples = 80}) {
    var w = 0.0;
    for (final d in guessHands(seat, r, samples)) {
      var oppBest = -1, oppSeat = -1;
      for (var s = 0; s < players; s++) {
        if (team(s) == team(seat)) continue;
        final v = envidoOf([...d[s], ...played[s]]);
        if (v > oppBest || (v == oppBest && _dist(s) < _dist(oppSeat))) {
          oppBest = v;
          oppSeat = s;
        }
      }
      var myBest = mine, mySeat = seat;
      for (var s = 0; s < players; s++) {
        if (team(s) != team(seat) || s == seat) continue;
        final v = envidoOf([...d[s], ...played[s]]);
        if (v > myBest || (v == myBest && _dist(s) < _dist(mySeat))) {
          myBest = v;
          mySeat = s;
        }
      }
      if (myBest > oppBest || (myBest == oppBest && _dist(mySeat) < _dist(oppSeat))) w++;
    }
    return w / samples;
  }

  double _strength(int seat) {
    // fuerza de lo que le queda + bazas ganadas
    final rem = hands[seat].map(power).toList()..sort((a, b) => b - a);
    var s = 0.0;
    for (var k = 0; k < rem.length; k++) {
      s += rem[k] / 14 * (k == 0 ? 1 : .6);
    }
    final won = trickWinner.where((x) => x == team(seat)).length;
    final lost = trickWinner.where((x) => x == 1 - team(seat)).length;
    return s / 1.6 + won * .35 - lost * .35;
  }

  /// La compu decide. [partnerEnv] y [partnerTruco]: lo que le contestó su compañero
  /// («¿tenés envido?», «¿tenés para el truco?»); null si no preguntó.
  double strengthOf(int seat) => _strength(seat);

  /// [style]: 0 prudente, 1 normal, 2 mentirosa.
  List<int> cpu(int seat, Random r, {int level = 1, int style = 1, Persona persona = Persona.normal, bool? partnerEnv, bool? partnerTruco}) {
    if (handOver) return [-1]; // la mano terminó: lo único que queda es pedir la siguiente
    // con flor, lo primero es cantarla
    if (canFlor(seat)) return [7];
    final own = envidoOf(allCards(seat));
    // si el compañero dice que tiene, la pareja juega con eso (cuenta como un envido de 29)
    final env = partnerEnv == true ? max(own, 29) : (partnerEnv == false ? own - 1 : own);
    final str = _strength(seat) + (partnerTruco == true ? .3 : (partnerTruco == false ? -.15 : 0));
    // cuánto miente: según el nivel y el estilo; en difícil, además, más si el rival se achica seguido
    // cuánto miente: nivel, estilo y el personaje (La Tana miente mucho; Abuelo Tito, nunca)
    var bluffP = [.06, .16, .22][level] * const [.35, 1.0, 1.9][style] * persona.bluffMul / Persona.normal.bluffMul;
    if (level == 2) bluffP *= .5 + 1.5 * foldRate(seat);
    final bluff = r.nextDouble() < bluffP;
    // el cuidadoso pide más para cantar o querer; el agresivo, menos
    final shift = const [.05, 0.0, -.04][style] + (persona.care - .5) * .12 - (persona.aggr - .5) * .1;
    // en normal y difícil piensa como una persona: recuerda lo que salió y lo que se cantó,
    // imagina lo que pueden tener los demás y calcula sus chances
    final smart = level > 0;
    final deals = smart && !handOver ? guessHands(seat, r, level == 2 ? 120 : 60) : null;
    final win = deals == null ? 0.0 : (winChance(seat, r, deals: deals) + (partnerTruco == true ? .1 : (partnerTruco == false ? -.05 : 0))).clamp(0.0, 1.0);
    double envQ() => envChance(seat, env, r, samples: level == 2 ? 120 : 60);
    // duelo de flor
    if (florPending != 0) {
      if (florResponder != seat) return [0, -1];
      final v = florValue(seat);
      final opp = 1 - team(seat);
      final lose = florPending == 1 ? 4 : (florPending == 8 && _florWasContra ? 6 : 4);
      // si achicarse o no querer le da la partida al otro: perdido por perdido
      final desperate = score[opp] + lose >= target;
      final brave = bluff ? 3 : 0;
      if (florPending == 1) {
        if (v + brave >= 35 && level > 0) return [6, florResto];
        if (v + brave >= 31 || desperate) return [6, florContra];
        return [6, florAchico];
      }
      if (florPending == 7) {
        if (v + brave >= 35 && level > 0) return [6, florResto];
        return [6, v + brave >= 30 || desperate ? florQuiero : florNoQuiero];
      }
      return [6, v + brave >= 33 || desperate ? florQuiero : florNoQuiero];
    }
    // responder un canto
    if (pending != 0 && responder == seat) {
      final opp = 1 - team(seat);
      if (pending <= faltaEnvido) {
        // si el «no quiero» le da la partida al otro, perdido por perdido: quiero
        if (score[opp] + _envRejected() >= target) return [2];
        final opts = envidoOptions(seat);
        if (own >= 31 && opts.contains(faltaEnvido) && level > 0 && score[opp] >= target - 6) return [1, faltaEnvido];
        if (smart) {
          final q = envQ();
          if (q > .8 && opts.isNotEmpty && r.nextBool()) return [1, opts.contains(realEnvido) ? realEnvido : opts.first];
          // si el que cantó suele mentir en el envido, se le cree menos
          final liar = lieRate(pendingFrom, envido: true) - .25;
          final needQ = (pending == faltaEnvido ? .6 : (envCalls.length > 1 ? .52 : .42)) + shift - liar * (level == 2 ? .35 : .2);
          return [q >= needQ || (bluff && pending == envido && q > .25) ? 2 : 3];
        }
        if (env >= 31 && opts.isNotEmpty && level > 0 && r.nextBool()) return [1, opts.contains(realEnvido) ? realEnvido : opts.first];
        final need = pending == faltaEnvido ? 30 : (envCalls.length > 1 ? 28 : 25);
        return [env >= need - (level == 0 ? 2 : 0) || (bluff && pending == envido) ? 2 : 3];
      }
      // truco: si el «no quiero» le da la partida al otro, perdido por perdido: quiero (o subo)
      if (score[opp] + (pending - 3) >= target) {
        if (trucoOption(seat) > 0 && level > 0 && (bluff || str > .55)) return [1, trucoOption(seat)];
        return [2];
      }
      // si la mano ya es nuestra seguro, nunca «no quiero»: quiero y si se puede, subo
      if (_sureWin(seat)) return trucoOption(seat) > 0 ? [1, trucoOption(seat)] : [2];
      // truco: "el envido está primero"
      if (pending == truco && canEnvido(seat) && env >= 27) return [1, env >= 30 ? realEnvido : envido];
      if (smart) {
        // si cantó, algo tendrá (aunque puede estar mintiendo)
        // ...y lo que se sabe de quien cantó: al mentiroso se le cree menos, al serio más
        final p = win - (level == 2 ? .2 : .14) * (.5 - lieRate(pendingFrom));
        final needP = [0, 0, 0, 0, .33, .4, .45][pending] + shift;
        if (trucoOption(seat) > 0 && (p > .74 || (bluff && r.nextDouble() < .3))) return [1, trucoOption(seat)];
        return [p >= needP || (bluff && p > needP - .12) ? 2 : 3];
      }
      final need = [0, 0, 0, 0, .55, .7, .85][pending];
      // subir: con buenas cartas, o de mentira para que el otro se asuste
      if (trucoOption(seat) > 0 && level > 0 && (str > need + .25 || (bluff && r.nextDouble() < .35))) return [1, trucoOption(seat)];
      return [str >= need || bluff ? 2 : 3];
    }
    // mano segura: a sacarle más puntos (truco o subir)
    if (pending == 0 && level > 0 && trucoOption(seat) > 0 && _sureWin(seat)) return [1, trucoOption(seat)];
    // falta envido con buenos tantos si el otro está cerca de ganar
    if (canEnvido(seat) && envCalls.isEmpty && own >= 31 && level > 0 && score[1 - team(seat)] >= target - 6 && envidoOptions(seat).contains(faltaEnvido)) {
      return [1, faltaEnvido];
    }
    // mi turno de tirar: ¿canto algo antes?
    if (canEnvido(seat) && envCalls.isEmpty && smart) {
      final q = envQ();
      if (q > .58 + shift || (bluff && env >= 20)) return [1, q > .85 ? realEnvido : (bluff && level == 2 && r.nextBool() ? realEnvido : envido)];
    } else if (canEnvido(seat) && envCalls.isEmpty && (env >= 27 || (bluff && env >= 20))) return [1, env >= 31 ? realEnvido : (bluff && level == 2 && r.nextBool() ? realEnvido : envido)];
    final to = trucoOption(seat);
    // cantar truco con buenas cartas, o mentir (sobre todo al final, cuando quedan pocas cartas)
    final lateHand = !firstTrick;
    if (smart && to > 0 && pending == 0 && (win > [0, 0, 0, 0, .62, .7, .78][to] + shift || (bluff && (to == truco || level == 2)) || (lateHand && r.nextDouble() < .08))) return [1, to];
    if (!smart && to > 0 && pending == 0 && (str > [0, 0, 0, 0, .75, .9, 1.05][to] || (bluff && (to == truco || level == 2)) || (lateHand && level > 0 && r.nextDouble() < .08))) return [1, to];
    final pick = _pickCard(seat, level, r);
    if (deals == null || hands[seat].length < 2) return [0, pick];
    // qué carta tirar: la que más chances da (a igualdad, la que diría la costumbre o la más baja)
    var bestC = pick;
    var bestV = -1.0;
    for (final c in hands[seat]) {
      final v = winChance(seat, r, first: c, deals: deals) + (c == pick ? .03 : 0) - power(c) * .002;
      if (v > bestV) {
        bestV = v;
        bestC = c;
      }
    }
    return [0, bestC];
  }

  /// Desde lo que sabe este jugador (sus cartas y las tiradas): ¿su equipo ya tiene la mano ganada?
  bool _sureWin(int seat) {
    final my = team(seat);
    if (!trickWinner.contains(my)) return false;
    final t = tricks.last;
    // la carta más alta que todavía podría aparecer
    final seen = {for (var p = 0; p < players; p++) ...played[p], ...hands[seat]};
    final deck = [for (var i = 0; i < 48; i++) if (esNumber(i) != 8 && esNumber(i) != 9) i];
    final unseenMax = deck.where((c) => !seen.contains(c)).map(power).fold<int>(0, max);
    // me toca salir y tengo una que nadie puede superar
    if (t.isEmpty) return turn == seat && hands[seat].any((c) => power(c) > unseenMax);
    final top = t.map((e) => power(e.$2)).reduce(max);
    if (t.where((e) => power(e.$2) == top).any((e) => team(e.$1) != my)) return false;
    return top > unseenMax;
  }

  int _pickCard(int seat, int level, Random r) {
    final hand = [...hands[seat]]..sort((a, b) => power(a) - power(b));
    final t = tricks.last;
    final my = team(seat);
    final won = trickWinner.where((x) => x == my).length;
    final lost = trickWinner.where((x) => x == 1 - my).length;
    final parda = trickWinner.contains(-1);
    if (t.isEmpty) {
      if (firstTrick && hand.length == 3) {
        final best = power(hand[2]), mid = power(hand[1]);
        // con dos buenas, salgo con la segunda y me guardo la mejor; con mano floja, con la más baja
        if (level > 0 && best >= 12 && mid >= 8) return hand[1];
        if (best < 8) return hand[0];
        return hand[1];
      }
      // después de una parda o si ya perdí una, esta baza hay que ganarla: la mejor
      if (parda || lost > 0) return hand.last;
      // si ya gané una: la mejor para cerrar (en fácil, a veces regala la baja)
      if (won > 0) return level == 0 && r.nextBool() ? hand.first : hand.last;
      return hand.last;
    }
    final top = t.map((e) => power(e.$2)).reduce(max);
    final topIsMine = t.where((e) => power(e.$2) == top).any((e) => team(e.$1) == my);
    if (topIsMine) return hand.first; // ya gana mi compañero: tiro la más baja
    final beat = hand.where((c) => power(c) > top).toList();
    if (beat.isNotEmpty) return beat.first; // la más baja que gana
    final tie = hand.where((c) => power(c) == top).toList();
    if (tie.isNotEmpty && level > 0) {
      // empatar (parda) conviene si me queda una buena para la próxima, o si ya no es la primera
      final rest = hand.where((c) => c != tie.first);
      if (!firstTrick || rest.any((c) => power(c) >= 10)) return tie.first;
    }
    return hand.first; // no le gano: tiro la más baja
  }

}
