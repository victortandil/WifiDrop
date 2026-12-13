import 'dart:math';

import 'package:flutter/material.dart';

class _Flight {
  final int id, card, seat;
  final Offset from, to;
  _Flight(this.id, this.card, this.seat, this.from, this.to);
}

/// Cartas que vuelan del mazo a la mano de cada jugador (al repartir, al robar, al cambiar).
/// La pantalla marca su Stack con [flightRootKey], esconde las cartas de [inFlight] hasta que
/// llegan y dibuja [flightLayer] arriba de todo.
mixin CardFlights<T extends StatefulWidget> on State<T> {
  final flightRootKey = GlobalKey();
  final Set<int> inFlight = {};
  final List<_Flight> _flights = [];
  List<Set<int>>? _known;
  int _fid = 0;

  Offset? centerOf(GlobalKey k) {
    final box = k.currentContext?.findRenderObject() as RenderBox?;
    final root = flightRootKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || root == null || !box.attached || !root.attached) return null;
    return box.localToGlobal(box.size.center(Offset.zero), ancestor: root);
  }

  /// Toma las manos como ya vistas (al retomar una partida, sin animar).
  void syncHands(List<List<int>> hands) => _known = [for (final h in hands) h.toSet()];

  /// La próxima vez se anima todo lo que haya en las manos (un reparto nuevo).
  void dealFromScratch(int players) {
    _flights.clear();
    inFlight.clear();
    _known = List.generate(players, (_) => <int>{});
  }

  /// Las cartas que aparecieron en cada mano desde la última vez vuelan desde [from],
  /// repartidas de a una y en ronda (como se reparte en la mesa).
  void flyNewCards(List<List<int>> hands, {required GlobalKey from, required GlobalKey? Function(int seat) to, int stepMs = 120, int firstSeat = 0, int startMs = 0, VoidCallback? onEach}) {
    final known = _known;
    _known = [for (final h in hands) h.toSet()];
    if (known == null || known.length != hands.length) return;
    final news = [for (var s = 0; s < hands.length; s++) [for (final c in hands[s]) if (!known[s].contains(c)) c]];
    if (news.every((l) => l.isEmpty)) return;
    for (final l in news) {
      inFlight.addAll(l);
    }
    // se calcula cuando la mesa ya está dibujada (al pasar de mano, el resumen tarda un cuadro en irse)
    var tries = 0;
    void attempt(Duration _) {
      if (!mounted) return;
      final ready = centerOf(from) != null && [for (var s = 0; s < hands.length; s++) if (news[s].isNotEmpty) to(s)].every((k) => k != null && centerOf(k) != null);
      if (!ready && tries++ < 12) {
        setState(() {});
        WidgetsBinding.instance.addPostFrameCallback(attempt);
        return;
      }
      _launch(hands, news, from, to, stepMs, firstSeat, startMs, onEach);
    }

    setState(() {});
    WidgetsBinding.instance.addPostFrameCallback(attempt);
  }

  void _launch(List<List<int>> hands, List<List<int>> news, GlobalKey from, GlobalKey? Function(int) to, int stepMs, int firstSeat, int startMs, VoidCallback? onEach) {
    {
      final src = centerOf(from);
      var order = 0;
      final most = news.fold<int>(0, (a, l) => max(a, l.length));
      for (var k = 0; k < most; k++) {
        for (var j = 0; j < hands.length; j++) {
          final s = (firstSeat + j) % hands.length;
          if (k >= news[s].length) continue;
          final c = news[s][k];
          final key = to(s);
          final dst = key == null ? null : centerOf(key);
          if (src == null || dst == null) {
            inFlight.remove(c);
            continue;
          }
          Future.delayed(Duration(milliseconds: startMs + order++ * stepMs), () {
            if (!mounted) return;
            setState(() => _flights.add(_Flight(_fid++, c, s, src, dst)));
            onEach?.call();
          });
        }
      }
      setState(() {});
    }
  }

  /// [build] dibuja la carta en vuelo; v va de 0 a 1.
  List<Widget> flightLayer(Widget Function(int card, int seat, double v) build, {int ms = 560}) => [
        for (final f in List.of(_flights))
          TweenAnimationBuilder<double>(
            key: ValueKey('cf${f.id}'),
            tween: Tween(begin: 0, end: 1),
            duration: Duration(milliseconds: ms),
            curve: Curves.easeOutCubic,
            onEnd: () {
              if (!mounted) return;
              setState(() {
                _flights.removeWhere((x) => x.id == f.id);
                if (!_flights.any((x) => x.card == f.card)) inFlight.remove(f.card);
              });
            },
            builder: (_, v, __) {
              final p = Offset.lerp(f.from, f.to, v)! - Offset(0, sin(v * pi) * 40);
              return Positioned(
                left: p.dx,
                top: p.dy,
                child: IgnorePointer(
                  child: FractionalTranslation(
                    translation: const Offset(-.5, -.5),
                    child: Transform.rotate(angle: (1 - v) * 2.4 * (f.seat.isEven ? 1 : -1), child: build(f.card, f.seat, v)),
                  ),
                ),
              );
            },
          ),
      ];
}
