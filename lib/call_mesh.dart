/// Las decisiones de una llamada en grupo, sin nada de audio ni video (así se pueden probar).
///
/// Todos se conectan con todos. Para que cada par se conecte UNA sola vez:
/// el que llamó le ofrece conexión a cada uno que atiende, y el que atiende se la ofrece
/// a los que ya estaban (la lista se la pasa el que llamó en el mismo momento en que lo suma).
class CallStep {
  final String kind; // 'peers' (mandar la lista), 'offer' (ofrecer conexión), 'answer', 'end'
  final String to;
  final List<String> peers;
  final String reason;
  const CallStep(this.kind, this.to, {this.peers = const [], this.reason = ''});
  @override
  String toString() => '$kind→$to${peers.isEmpty ? '' : peers}';
}

class CallMesh {
  final String me, host;
  final bool outgoing;
  final Set<String> invited;
  /// Los demás que están (o se están conectando) en la llamada.
  final Set<String> inCall = {};
  final Map<String, String> declined = {};
  /// A quiénes ya les ofrecí conexión (para no ofrecer dos veces).
  final Set<String> offered = {};
  bool started = false, ended = false;
  String endReason = '';

  CallMesh({required this.me, required this.host, required Iterable<String> invited, required this.outgoing}) : invited = {...invited}..remove(me);

  bool get isHost => me == host;

  /// Los que sumé yo con la llamada ya empezada: para ellos hago de «el que llamó».
  final Set<String> added = {};

  /// Sumar a alguien a la llamada en curso. Devuelve false si ya está.
  bool invite(String id) {
    if (ended || id == me || inCall.contains(id)) return false;
    added.add(id);
    invited.add(id);
    declined.remove(id);
    return true;
  }

  List<CallStep> _end(String why) {
    if (ended) return const [];
    ended = true;
    endReason = why;
    return [CallStep('end', '', reason: why)];
  }

  /// (el que llamó) [from] atendió.
  List<CallStep> accept(String from) {
    if ((!isHost && !added.contains(from)) || ended || from == me || inCall.contains(from)) return const [];
    // la lista se arma y se suma al nuevo en el mismo paso: dos que atienden juntos igual se ven
    final before = [for (final x in inCall) x];
    inCall.add(from);
    declined.remove(from);
    offered.add(from);
    return [CallStep('peers', from, peers: before), CallStep('offer', from)];
  }

  /// (el que atendió) quiénes ya estaban: les ofrece conexión a cada uno.
  List<CallStep> peers(Iterable<String> ids) {
    if (ended) return const [];
    final out = <CallStep>[];
    for (final x in ids) {
      if (x == me || x == host || offered.contains(x) || inCall.contains(x)) continue;
      inCall.add(x);
      offered.add(x);
      out.add(CallStep('offer', x));
    }
    return out;
  }

  /// Llega una oferta de conexión.
  List<CallStep> offer(String from) {
    if (ended || from == me) return const [];
    // si los dos se ofrecieron a la vez (no debería pasar), gana el de id menor
    if (offered.contains(from) && me.compareTo(from) < 0) return const [];
    inCall.add(from);
    return [CallStep('answer', from)];
  }

  void connected(String from) {
    started = true;
    inCall.add(from);
  }

  /// [from] no atendió o está ocupado.
  List<CallStep> decline(String from, {bool busy = false}) {
    if (ended) return const [];
    declined[from] = busy ? 'está en otra llamada' : 'no atendió';
    if (outgoing && inCall.isEmpty && invited.every(declined.containsKey)) {
      return _end(invited.length == 1 ? 'no atendió' : 'Nadie atendió');
    }
    return const [];
  }

  /// [from] cortó.
  List<CallStep> bye(String from) {
    if (ended) return const [];
    inCall.remove(from);
    offered.remove(from);
    declined[from] = 'se fue';
    final someoneLeft = inCall.isNotEmpty;
    final stillRinging = outgoing && invited.any((x) => !declined.containsKey(x) && !inCall.contains(x));
    if (!someoneLeft && !stillRinging) return _end('cortó');
    return const [];
  }

  /// Quien llamó cortó antes de que atendiera.
  List<CallStep> cancel() => _end('cortó');

  /// Nadie atendió a tiempo.
  List<CallStep> timeout() => inCall.isEmpty ? _end('Nadie atendió') : const [];
}
