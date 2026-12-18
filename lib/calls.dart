import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import 'aliases.dart';
import 'call_mesh.dart';
import 'far_trust.dart';
import 'games_page.dart';
import 'live_room.dart';
import 'main.dart';
import 'notifier.dart';
import 'remote_link.dart';
import 'state.dart';
import 'widgets.dart';

/// Llamadas de voz y video entre equipos (también los de lejos y los grupos).
///
/// Todos se conectan con todos (malla): sirve bien hasta 4 o 5 personas.
/// Las señales viajan por WiFiDrop (POST /api/call), solo entre equipos emparejados.
class Calls {
  static CallSession? current;
  static final ValueNotifier<int> changed = ValueNotifier(0);

  /// Llamar a uno o varios equipos.
  /// [shareSound] (PC): apenas conecte, manda el sonido de la PC en vez del micrófono.
  static Future<void> start(BuildContext context, List<Peer> to, {required bool video, bool shareSound = false}) async {
    if (current?.endedReason != null) current = null; // una llamada que ya terminó no bloquea
    if (current != null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Ya estás en una llamada')));
      return;
    }
    final s = CallSession(
      id: '${DateTime.now().microsecondsSinceEpoch}',
      host: appState.me.id,
      video: video,
      outgoing: true,
    )..wantSound = shareSound;
    for (final p in to) {
      s.names[p.id] = p.name;
      s.invited.add(p.id);
    }
    current = s;
    await _askFullScreenOnce(context);
    if (!await s.openMedia()) {
      current = null;
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(video ? 'No se pudo usar la cámara o el micrófono' : 'No se pudo usar el micrófono')));
      }
      return;
    }
    if (context.mounted) Navigator.of(context).push(_route(s));
    final members = [appState.me.id, ...to.map((p) => p.id)];
    final names = {appState.me.id: appState.me.name, for (final p in to) p.id: p.realName};
    for (final p in to) {
      unawaited(_send(p, {'t': 'ring', 'call': s.id, 'video': video, 'host': s.host, 'members': members, 'names': names}));
    }
    toneRing();
    // si nadie atiende en 45 segundos, se corta sola
    Future.delayed(const Duration(seconds: 45), () {
      if (current == s && s.mesh.timeout().isNotEmpty) s.hangup(reason: 'Nadie atendió');
    });
  }

  static Future<bool> _send(Peer p, Map<String, dynamic> m) => client.sendCall(p, m);

  static Peer? _peer(String id) => appState.peers[id];

  /// Llega una señal de otro equipo.
  static Future<void> onSignal(Peer from, Map<String, dynamic> m) async {
    final t = '${m['t']}';
    final id = '${m['call']}';
    if (current?.endedReason != null) current = null;
    final s = current;
    switch (t) {
      case 'ring':
        if (s != null && s.id != id) {
          await _send(from, {'t': 'busy', 'call': id});
          return;
        }
        if (s != null) return;
        final ns = CallSession(id: id, host: '${m['host']}', video: m['video'] == true, outgoing: false);
        final names = m['names'];
        if (names is Map) {
          for (final e in names.entries) {
            ns.names['${e.key}'] = '${e.value}';
          }
        }
        ns.names[from.id] = from.name;
        for (final x in (m['members'] as List? ?? const [])) {
          if ('$x' != appState.me.id) ns.invited.add('$x');
        }
        ns.ringing = true;
        current = ns;
        changed.value++;
        _ring(ns, from);
      case 'cancel':
        if (s != null && s.id == id && s.ringing) {
          s.mesh.cancel();
          s.close('${from.name} cortó');
        }
      case 'accept':
        // un invitado atendió: el que llamó le pasa quiénes ya están, y el nuevo los llama a todos
        if (s == null || s.id != id) return;
        await s.run(s.mesh.accept(from.id));
      case 'peers':
        if (s == null || s.id != id) return;
        await s.run(s.mesh.peers([for (final x in (m['peers'] as List? ?? const [])) '$x']));
      case 'offer':
        if (s == null || s.id != id) return;
        if (s.mesh.offer(from.id).isEmpty) return;
        await s.onOffer(from.id, m);
      case 'answer':
        if (s == null || s.id != id) return;
        await s.onAnswer(from.id, m);
      case 'reoffer':
        if (s == null || s.id != id) return;
        await s.onReoffer(from.id, m);
      case 'reanswer':
        if (s == null || s.id != id) return;
        await s.onReanswer(from.id, m);
      case 'decline':
      case 'busy':
        if (s == null || s.id != id) return;
        s.declined[from.id] = t == 'busy' ? 'está en otra llamada' : 'no atendió';
        final steps = s.mesh.decline(from.id, busy: t == 'busy');
        await s.run([
          for (final st in steps)
            st.kind == 'end' ? CallStep('end', '', reason: s.invited.length == 1 ? '${from.name} ${s.declined[from.id]}' : st.reason) : st
        ]);
      case 'bye':
        if (s == null || s.id != id) return;
        await s.drop(from.id);
      case 'screen':
        if (s == null || s.id != id) return;
        m['on'] == true ? s.sharingPeers.add(from.id) : s.sharingPeers.remove(from.id);
        s.touch();
    }
  }

  /// Cómo se acomodan los videos de un grupo: 0 cuadrícula, 1 vertical, 2 horizontal, 3 collage.
  static int layout = 0;

  /// Android: la app está en la ventanita flotante (picture-in-picture).
  static final ValueNotifier<bool> inPip = ValueNotifier(false);

  /// Avisa a Android que hay una llamada en curso: así el micrófono (y la cámara) siguen andando
  /// si se cambia de app, y en las videollamadas la app queda en una ventanita al salir.
  static void native(bool on, bool video) {
    if (!Platform.isAndroid) return;
    _ch.invokeMethod('callActive', {'on': on, 'video': video}).catchError((_) => null);
  }

  /// Cuántas pantallas de llamada hay abiertas (0 = la llamada está achicada).
  static final ValueNotifier<int> pageOpen = ValueNotifier(0);

  /// Abre la pantalla de la llamada en curso (desde el botón flotante).
  static void reopen() {
    final s = current;
    final nav = LiveAlerts.navKey.currentState;
    if (s == null || nav == null || callOnTop.value) return;
    // si la pantalla de la llamada quedó tapada (por ejemplo, por un juego), se saca de abajo y se pone arriba
    final old = _open;
    if (old != null && old.isActive) nav.removeRoute(old);
    nav.push(_route(s));
  }

  static Route<void>? _open;
  static Route<void> _route(CallSession s) => _open = MaterialPageRoute(settings: const RouteSettings(name: 'llamada'), builder: (_) => CallPage(session: s));

  /// ¿La pantalla de la llamada es la que se ve? (si no, aparece la ventanita flotante)
  static final ValueNotifier<bool> callOnTop = ValueNotifier(false);
  static final NavigatorObserver observer = _CallObserver();

  /// Equipos a los que se puede llamar entre estos ids (conectados y con la app que sabe llamar).
  static List<Peer> callable(Iterable<String> ids) => [
        for (final x in ids)
          if (x != appState.me.id && (appState.peers[x]?.has('call') ?? false)) appState.peers[x]!,
      ];

  /// Elegir voz o video y llamar.
  static Future<void> offer(BuildContext context, List<Peer> to) async {
    if (to.isEmpty) return;
    final video = await showModalBottomSheet<bool>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(
            padding: const EdgeInsets.all(14),
            child: Text(to.length == 1 ? 'Llamar a ${to.first.name}' : 'Llamar a ${to.length}: ${to.map((p) => p.name).join(', ')}',
                textAlign: TextAlign.center, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
          ),
          ListTile(leading: const Icon(Icons.call_rounded, size: 30), title: const Text('Llamada de voz'), onTap: () => Navigator.pop(c, false)),
          ListTile(leading: const Icon(Icons.videocam_rounded, size: 30), title: const Text('Videollamada'), onTap: () => Navigator.pop(c, true)),
          const SizedBox(height: 8),
        ]),
      ),
    );
    if (video == null || !context.mounted) return;
    await start(context, to, video: video);
  }

  // ---- Tonos del que llama: «llamando», ocupado y corte ----
  static AudioPlayer? _tone;
  static Future<void> _play(String name, {bool loop = false}) async {
    try {
      final p = _tone ??= AudioPlayer();
      await p.stop();
      await p.setReleaseMode(loop ? ReleaseMode.loop : ReleaseMode.stop);
      await p.play(AssetSource('sfx/$name.wav'), volume: .9);
    } catch (_) {}
  }

  /// El tono de espera mientras suena del otro lado.
  static void toneRing() => unawaited(_play('call_ring', loop: true));
  static void toneStop() {
    try {
      unawaited(_tone?.stop());
    } catch (_) {}
  }

  /// Al terminar: ocupado, o el tono de corte.
  static void toneEnd({bool busy = false}) => unawaited(_play(busy ? 'call_busy' : 'call_end'));

  static Timer? _ringTimer;
  static const _ch = MethodChannel('wifidrop/net');

  /// Deja de sonar (al atender, rechazar o cortar).
  static void stopRinging() {
    _ringTimer?.cancel();
    if (Platform.isAndroid) _ch.invokeMethod('callStop').catchError((_) => null);
  }

  static bool _askedFs = false;
  static Future<void> _askFullScreenOnce(BuildContext context) async {
    if (_askedFs || !Platform.isAndroid) return;
    _askedFs = true;
    await checkFullScreen(context);
  }

  /// Android 14+: para que la llamada aparezca con el celular bloqueado hace falta un permiso.
  static Future<void> checkFullScreen(BuildContext context) async {
    if (!Platform.isAndroid) return;
    final ok = await _ch.invokeMethod<bool>('canFullScreen').catchError((_) => true) ?? true;
    if (ok || !context.mounted) return;
    final go = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Para que las llamadas suenen con el celular bloqueado'),
        content: const Text('Android pide un permiso: «Mostrar notificaciones a pantalla completa». Te llevo a activarlo.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Ahora no')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Activar')),
        ],
      ),
    );
    if (go == true) await _ch.invokeMethod('openFullScreenSettings').catchError((_) => null);
  }

  static void _ring(CallSession s, Peer from) {
    final what = s.video ? 'videollamada' : 'llamada';
    final group = s.invited.length > 1 ? ' (grupo de ${s.invited.length + 1})' : '';
    _ringTimer?.cancel();
    if (Platform.isAndroid) {
      // tono de llamada, vibración y pantalla completa, aunque el celular esté bloqueado
      _ch.invokeMethod('callIncoming', {'name': '${from.name}$group', 'video': s.video}).catchError((_) => null);
    } else {
      Notifier.showAlways('📞 ${from.name} te está llamando', 'Atendé la $what$group en WiFiDrop');
      Notifier.bringToFront();
      _ringTimer = Timer.periodic(const Duration(milliseconds: 1500), (t) {
        if (current != s || !s.ringing) return t.cancel();
        SystemSound.play(SystemSoundType.alert);
      });
    }
    // si no atiende en 45 segundos, se da por no atendida
    Future.delayed(const Duration(seconds: 45), () {
      if (current == s && s.ringing) s.decline();
    });
    LiveAlerts.navKey.currentState?.push(_route(s));
  }
}

class CallSession {
  final String id, host;
  final bool video, outgoing;
  bool ringing = false, muted = false, camOff = false, speaker = true;
  DateTime? started;
  String? endedReason;
  final Map<String, String> names = {};
  final Set<String> invited = {}, joined = {};
  final Map<String, String> declined = {};
  final Map<String, RTCPeerConnection> pcs = {};
  final Map<String, RTCVideoRenderer> renderers = {};
  final Map<String, Future<RTCVideoRenderer>> _rend = {};
  MediaStream? local;
  final RTCVideoRenderer localRenderer = RTCVideoRenderer();
  final ValueNotifier<int> changed = ValueNotifier(0);

  CallSession({required this.id, required this.host, required this.video, required this.outgoing});

  /// Las decisiones (quién se conecta con quién, cuándo se corta), probadas aparte.
  late final CallMesh mesh = CallMesh(me: appState.me.id, host: host, invited: invited, outgoing: outgoing);

  /// Suma participantes a la llamada en curso: les suena, y al atender se conectan con todos.
  Future<void> addPeople(List<Peer> who) async {
    final me = appState.me;
    for (final p in who) {
      if (!mesh.invite(p.id)) continue;
      names[p.id] = p.name;
      invited.add(p.id);
      declined.remove(p.id);
      final members = {me.id, ...mesh.inCall, p.id}.toList();
      unawaited(client.sendCall(p, {
        't': 'ring',
        'call': id,
        'video': video,
        'host': me.id, // para el nuevo, «el que llamó» soy yo
        'members': members,
        'names': {me.id: me.name, for (final x in members) if (appState.peers[x] != null) x: appState.peers[x]!.realName},
      }));
      // si no atiende en 45 segundos, se anota como no atendida
      Future.delayed(const Duration(seconds: 45), () {
        if (endedReason == null && !mesh.inCall.contains(p.id) && !declined.containsKey(p.id)) {
          declined[p.id] = 'no atendió';
          mesh.decline(p.id);
          unawaited(client.sendCall(p, {'t': 'cancel', 'call': id}));
          touch();
        }
      });
    }
    touch();
  }

  /// A quiénes se puede sumar ahora.
  List<Peer> get addable => [
        for (final p in appState.peers.values)
          if (!p.web && p.has('call') && appState.isTrusted(p.id) && !appState.identityChanged(p) && !pcs.containsKey(p.id) && !mesh.inCall.contains(p.id)) p
      ];

  /// Hace lo que decidió la malla.
  Future<void> run(List<CallStep> steps) async {
    for (final st in steps) {
      final p = appState.peers[st.to];
      switch (st.kind) {
        case 'peers':
          if (p != null) await client.sendCall(p, {'t': 'peers', 'call': id, 'peers': st.peers});
        case 'offer':
          await connectTo(st.to);
        case 'end':
          await hangup(reason: st.reason);
      }
    }
    joined
      ..clear()
      ..addAll(mesh.inCall);
    touch();
  }

  void touch() {
    changed.value++;
    Calls.changed.value++;
  }

  String name(String id) => names[id] ?? appState.peers[id]?.name ?? 'Alguien';

  Future<bool> openMedia() async {
    const audio = {'echoCancellation': true, 'noiseSuppression': true, 'autoGainControl': true};
    try {
      try {
        local = await navigator.mediaDevices.getUserMedia({
          'audio': audio,
          'video': video ? {'facingMode': 'user', 'width': 640, 'height': 480, 'frameRate': 24} : false,
        });
      } catch (_) {
        // sin cámara (o sin permiso): en una videollamada igual entra con la voz
        if (!video) rethrow;
        local = await navigator.mediaDevices.getUserMedia({'audio': audio, 'video': false});
        camOff = true;
        noCamera = true;
      }
      await localRenderer.initialize();
      localRenderer.srcObject = local;
      // video: altavoz; voz: auricular (como una llamada común)
      speaker = video;
      if (Platform.isAndroid) await Helper.setSpeakerphoneOn(speaker);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<RTCPeerConnection> _pc(String peerId) async {
    final old = pcs[peerId];
    if (old != null) return old;
    final ice = await RemoteSessions.iceConfig();
    final pc = await createPeerConnection(ice);
    pcs[peerId] = pc;
    for (final t in local?.getTracks() ?? <MediaStreamTrack>[]) {
      // si estoy mostrando la pantalla, al que entra tarde también le llega la pantalla
      var st = sharing && t.kind == 'video' ? _screen?.getVideoTracks().firstOrNull : null;
      if (soundOn && t.kind == 'audio') st = _loop?.getAudioTracks().firstOrNull;
      await pc.addTrack(st ?? t, local!);
    }
    if (sharing) {
      final p = appState.peers[peerId];
      if (p != null) unawaited(client.sendCall(p, {'t': 'screen', 'call': id, 'on': true}));
    }
    pc.onTrack = (e) async {
      if (e.streams.isEmpty) return;
      final stream = e.streams.first;
      // una sola vista por persona, aunque el audio y el video lleguen a la vez
      final r = await (_rend[peerId] ??= () async {
        final x = RTCVideoRenderer();
        await x.initialize();
        return x;
      }());
      if (endedReason != null || pcs[peerId] != pc) return;
      renderers[peerId] = r;
      // la imagen se engancha cuando llega la pista de VIDEO: si se enganchaba al llegar primero
      // el audio, a veces quedaba en negro
      if (r.srcObject == null || e.track.kind == 'video') r.srcObject = stream;
      if (video) {
        // por las dudas: si a los 2 segundos sigue sin imagen, se vuelve a enganchar
        Future.delayed(const Duration(seconds: 2), () {
          if (endedReason == null && renderers[peerId] == r && r.videoWidth == 0 && stream.getVideoTracks().isNotEmpty) {
            r.srcObject = stream;
            touch();
          }
        });
      }
      if (started == null) Calls.native(true, video);
      if (wantSound && !soundOn) {
        // la llamada se pidió para compartir el sonido de la PC: se activa al conectar
        wantSound = false;
        unawaited(toggleSound());
      }
      if (started == null) Calls.toneStop();
      started ??= DateTime.now();
      mesh.connected(peerId);
      touch();
    };
    pc.onConnectionState = (st) {
      // Se cortó el camino (por ejemplo, el teléfono pasó de datos móviles al WiFi de casa):
      // antes de dar la llamada por perdida, se intenta volver a conectar por la red nueva.
      if (st == RTCPeerConnectionState.RTCPeerConnectionStateFailed) {
        unawaited(_recover(peerId, pc));
      } else if (st == RTCPeerConnectionState.RTCPeerConnectionStateDisconnected) {
        Future.delayed(const Duration(seconds: 5), () {
          if (pcs[peerId] == pc && pc.connectionState == RTCPeerConnectionState.RTCPeerConnectionStateDisconnected) unawaited(_recover(peerId, pc));
        });
      } else if (st == RTCPeerConnectionState.RTCPeerConnectionStateConnected) {
        reconnecting.remove(peerId);
      }
      touch();
    };
    return pc;
  }

  static Future<RTCSessionDescription?> _gather(RTCPeerConnection pc) => RemoteSessions.gathered(pc);

  /// Con quiénes se está intentando recuperar la conexión ahora.
  final Set<String> reconnecting = {};

  /// Vuelve a negociar el camino de la llamada con [peerId] (hasta 50 segundos); si no se puede, lo da por ido.
  /// Las señales van por dos lados a la vez: directo entre los equipos (si todavía se alcanzan) y por
  /// internet (para contactos de confianza), porque al cambiar de red el camino directo suele estar caído.
  Future<void> _recover(String peerId, RTCPeerConnection pc) async {
    if (reconnecting.contains(peerId) || endedReason != null || pcs[peerId] != pc) return;
    reconnecting.add(peerId);
    touch();
    bool ok() => pc.connectionState == RTCPeerConnectionState.RTCPeerConnectionStateConnected;
    bool alive() => endedReason == null && pcs[peerId] == pc;
    // uno solo de los dos propone el camino nuevo (el de id menor), para no pisarse
    final mine = appState.me.id.compareTo(peerId) < 0;
    final far = FarTrust.isTrusted(peerId);
    final t0 = DateTime.now().millisecondsSinceEpoch;
    var seen = t0 - 4000; // señales anteriores a esto son de otro intento
    var lastOffer = 0;
    void direct(Map<String, dynamic> m) {
      final p = appState.peers[peerId];
      if (p != null) unawaited(client.sendCall(p, m).catchError((_) => false));
    }

    Future<void> offer() async {
      try {
        await pc.setLocalDescription(await pc.createOffer({'iceRestart': true}));
        await Future<void>.delayed(const Duration(milliseconds: 300));
        final d = await _gather(pc);
        final at = DateTime.now().millisecondsSinceEpoch;
        final m = {'t': 'reoffer', 'call': id, 'sdp': d?.sdp, 'type': d?.type, 'at': at};
        direct(m);
        if (far) unawaited(FarTrust.putRe(peerId, m));
      } catch (_) {}
    }

    final until = DateTime.now().add(const Duration(seconds: 50));
    try {
      // un respiro para que el teléfono termine de engancharse a la red nueva
      await Future<void>.delayed(const Duration(seconds: 2));
      while (alive() && !ok() && DateTime.now().isBefore(until)) {
        final now = DateTime.now().millisecondsSinceEpoch;
        if (mine && now - lastOffer > 12000) {
          lastOffer = now;
          await offer();
        }
        if (far) {
          // ¿dejó algo el otro por internet?
          final m = await FarTrust.getRe(peerId);
          final at = (m?['at'] as num?)?.toInt() ?? 0;
          if (m != null && '${m['call']}' == id && at > seen && alive()) {
            seen = at;
            if (m['t'] == 'bye') {
              // cortó mientras estábamos sin camino directo
              await drop(peerId);
              return;
            }
            if (m['t'] == 'reoffer' && !mine) {
              final ans = await _answerRe(pc, m);
              if (ans != null) {
                direct(ans);
                unawaited(FarTrust.putRe(peerId, ans));
              }
            } else if (m['t'] == 'reanswer' && mine) {
              await onReanswer(peerId, m);
            }
          }
        }
        await Future<void>.delayed(const Duration(milliseconds: 1500));
      }
    } finally {
      reconnecting.remove(peerId);
    }
    if (alive() && !ok()) {
      await drop(peerId, lost: true);
    } else {
      touch();
    }
  }

  Future<Map<String, dynamic>?> _answerRe(RTCPeerConnection pc, Map<String, dynamic> m) async {
    try {
      await pc.setRemoteDescription(RTCSessionDescription('${m['sdp']}', '${m['type']}'));
      await pc.setLocalDescription(await pc.createAnswer({}));
      await Future<void>.delayed(const Duration(milliseconds: 300));
      final d = await _gather(pc);
      return {'t': 'reanswer', 'call': id, 'sdp': d?.sdp, 'type': d?.type, 'at': DateTime.now().millisecondsSinceEpoch};
    } catch (_) {
      return null;
    }
  }

  /// El otro propone un camino nuevo para la llamada en curso.
  Future<void> onReoffer(String peerId, Map<String, dynamic> m) async {
    final pc = pcs[peerId];
    final p = appState.peers[peerId];
    if (pc == null) return;
    final at = (m['at'] as num?)?.toInt() ?? 0;
    if (at != 0 && at == _reSeen[peerId]) return; // ya la contesté (llegó por los dos caminos)
    _reSeen[peerId] = at;
    final ans = await _answerRe(pc, m);
    if (ans == null) return;
    if (p != null) unawaited(client.sendCall(p, ans).catchError((_) => false));
    if (FarTrust.isTrusted(peerId)) unawaited(FarTrust.putRe(peerId, ans));
  }

  final Map<String, int> _reSeen = {};

  Future<void> onReanswer(String peerId, Map<String, dynamic> m) async {
    try {
      final pc = pcs[peerId];
      // (si llegó por los dos caminos, la segunda vez ya no hay oferta pendiente y se ignora)
      if (pc == null || pc.signalingState != RTCSignalingState.RTCSignalingStateHaveLocalOffer) return;
      await pc.setRemoteDescription(RTCSessionDescription('${m['sdp']}', '${m['type']}'));
    } catch (_) {}
  }

  /// Este equipo llama (oferta) a [peerId].
  Future<void> connectTo(String peerId) async {
    final p = appState.peers[peerId];
    if (p == null || peerId == appState.me.id) return;
    final pc = await _pc(peerId);
    await pc.setLocalDescription(await pc.createOffer({}));
    final d = await _gather(pc);
    await client.sendCall(p, {'t': 'offer', 'call': id, 'sdp': d?.sdp, 'type': d?.type});
  }

  Future<void> onOffer(String peerId, Map<String, dynamic> m) async {
    final p = appState.peers[peerId];
    if (p == null) return;
    final pc = await _pc(peerId);
    await pc.setRemoteDescription(RTCSessionDescription('${m['sdp']}', '${m['type']}'));
    await pc.setLocalDescription(await pc.createAnswer({}));
    final d = await _gather(pc);
    await client.sendCall(p, {'t': 'answer', 'call': id, 'sdp': d?.sdp, 'type': d?.type});
    joined.add(peerId);
    touch();
  }

  Future<void> onAnswer(String peerId, Map<String, dynamic> m) async {
    final pc = pcs[peerId];
    if (pc == null) return;
    await pc.setRemoteDescription(RTCSessionDescription('${m['sdp']}', '${m['type']}'));
    mesh.connected(peerId);
    joined.add(peerId);
    touch();
  }

  /// Atender.
  Future<void> accept() async {
    ringing = false;
    Calls.stopRinging();
    touch();
    if (!await openMedia()) {
      await close('No se pudo usar ${video ? 'la cámara o el micrófono' : 'el micrófono'}');
      return;
    }
    final h = appState.peers[host];
    if (h == null) {
      await close('Se perdió la conexión con quien llamó');
      return;
    }
    if (!await client.sendCall(h, {'t': 'accept', 'call': id})) {
      await close('No se pudo avisar que atendiste (${client.lastCallError})');
      return;
    }
    // si en 30 segundos no se conectó con nadie, no queda colgado en «Conectando…»
    Future.delayed(const Duration(seconds: 30), () {
      if (endedReason == null && started == null) hangup(reason: 'No se pudo conectar la llamada');
    });
  }

  Future<void> decline() async {
    // se corta enseguida; el aviso al que llamó va aparte (si tarda o falla, no deja la llamada colgada)
    final h = appState.peers[host];
    await close(null);
    if (h != null) unawaited(client.sendCall(h, {'t': 'decline', 'call': id}).catchError((_) => false));
  }

  /// Corta: avisa a todos.
  Future<void> hangup({String? reason}) async {
    for (final x in {...pcs.keys, if (outgoing) ...invited}) {
      final p = appState.peers[x];
      if (p != null) unawaited(client.sendCall(p, {'t': pcs.containsKey(x) ? 'bye' : 'cancel', 'call': id}));
      // por si el camino directo está caído (cambio de red): el corte también se deja por internet
      if (pcs.containsKey(x) && FarTrust.isTrusted(x)) {
        unawaited(FarTrust.putRe(x, {'t': 'bye', 'call': id, 'at': DateTime.now().millisecondsSinceEpoch}));
      }
    }
    await close(reason);
  }

  /// Alguien se fue de la llamada.
  Future<void> drop(String peerId, {bool lost = false}) async {
    final steps = mesh.bye(peerId);
    final pc = pcs.remove(peerId);
    await pc?.close();
    final r = renderers.remove(peerId);
    _rend.remove(peerId);
    try {
      r?.srcObject = null;
      await r?.dispose();
    } catch (_) {}
    joined.remove(peerId);
    declined[peerId] = 'se fue';
    touch();
    if (steps.any((x) => x.kind == 'end')) await close(lost ? 'Se perdió la conexión con ${name(peerId)}' : '${name(peerId)} cortó');
  }

  Future<void> close(String? reason) async {
    if (endedReason != null) return;
    endedReason = reason ?? '';
    ringing = false;
    // el tono de espera se calla; si no atendió, estaba ocupado o cortó el otro, suena el tono que corresponde
    Calls.toneStop();
    if ((reason ?? '').isNotEmpty && !reason!.startsWith('No se pudo usar')) Calls.toneEnd(busy: reason.contains('otra llamada'));
    // primero se libera la llamada: aunque algo de la limpieza falle, se puede volver a llamar
    if (Calls.current == this) Calls.current = null;
    touch();
    Future<void> safe(FutureOr<void> Function() f) async {
      try {
        await Future.sync(f).timeout(const Duration(seconds: 3));
      } catch (_) {}
    }

    await safe(Calls.stopRinging);
    Calls.native(false, video);
    if (sharing) await safe(stopShare);
    if (soundOn) await safe(toggleSound);
    for (final pc in [...pcs.values]) {
      await safe(pc.close);
    }
    pcs.clear();
    for (final r in [...renderers.values]) {
      await safe(() async {
        r.srcObject = null;
        await r.dispose();
      });
    }
    renderers.clear();
    _rend.clear();
    for (final t in local?.getTracks() ?? <MediaStreamTrack>[]) {
      await safe(t.stop);
    }
    final l = local;
    if (l != null) await safe(l.dispose);
    // la vista propia solo existe si se llegó a abrir la cámara o el micrófono
    if (l != null) await safe(() => localRenderer.srcObject = null);
    touch();
  }

  void toggleMute() {
    muted = !muted;
    for (final t in local?.getAudioTracks() ?? <MediaStreamTrack>[]) {
      t.enabled = !muted;
    }
    touch();
  }

  void toggleCam() {
    camOff = !camOff;
    for (final t in local?.getVideoTracks() ?? <MediaStreamTrack>[]) {
      t.enabled = !camOff;
    }
    touch();
  }

  // ---------------- compartir pantalla ----------------
  bool sharing = false;
  /// Entró a la videollamada sin cámara (no tenía o no dio permiso).
  bool noCamera = false;
  MediaStream? _screen;
  /// Quiénes están mostrando su pantalla (para verla entera, sin recortar).
  final Set<String> sharingPeers = {};

  /// (PC) Mandar lo que suena en la computadora en lugar del micrófono.
  bool soundOn = false, wantSound = false;
  MediaStream? _loop;

  Future<String?> toggleSound() async {
    if (!Platform.isWindows) return 'Desde el celular el sonido se comparte con «Compartir sonido», en las opciones del equipo.';
    Future<void> swap(MediaStreamTrack? t) async {
      for (final pc in pcs.values) {
        for (final sender in await pc.getSenders()) {
          if (sender.track?.kind == 'audio') await sender.replaceTrack(t);
        }
      }
    }

    try {
      if (soundOn) {
        soundOn = false;
        await swap(local?.getAudioTracks().firstOrNull);
        for (final t in _loop?.getTracks() ?? <MediaStreamTrack>[]) {
          await t.stop();
        }
        await _loop?.dispose();
        _loop = null;
        touch();
        return null;
      }
      final sources = await desktopCapturer.getSources(types: [SourceType.Screen]);
      if (sources.isEmpty) return 'No se pudo capturar el sonido de esta PC';
      // el sonido de la PC viene junto con una captura de pantalla; la imagen no se manda
      final st = await navigator.mediaDevices.getDisplayMedia({
        'video': {'deviceId': {'exact': sources.first.id}, 'mandatory': {'frameRate': 2.0}},
        'audio': true,
      });
      final at = st.getAudioTracks().firstOrNull;
      if (at == null) {
        for (final t in st.getTracks()) {
          await t.stop();
        }
        await st.dispose();
        return 'Esta PC no pudo capturar su sonido';
      }
      _loop = st;
      await swap(at);
      soundOn = true;
      touch();
      return null;
    } catch (_) {
      return 'No se pudo compartir el sonido de la PC';
    }
  }

  Future<void> _replaceVideo(MediaStreamTrack? t) async {
    for (final pc in pcs.values) {
      for (final sender in await pc.getSenders()) {
        if (sender.track?.kind == 'video') await sender.replaceTrack(t);
      }
    }
  }

  Future<void> _tellScreen(bool on) async {
    for (final x in pcs.keys) {
      final p = appState.peers[x];
      if (p != null) unawaited(client.sendCall(p, {'t': 'screen', 'call': id, 'on': on}));
    }
  }

  /// Muestra la pantalla de este equipo en lugar de la cámara. Devuelve el error, o null.
  Future<String?> startShare(BuildContext context) async {
    if (!video) return 'Se puede compartir la pantalla en las videollamadas';
    if (noCamera) return 'Para mostrar la pantalla hace falta que la cámara esté habilitada en esta llamada';
    try {
      if (Platform.isAndroid) {
        await Calls._ch.invokeMethod('pipHold', {'on': true}).catchError((_) => null);
        final ok = await Helper.requestCapturePermission().whenComplete(() => Calls._ch.invokeMethod('pipHold', {'on': false}).catchError((_) => null));
        if (!ok) return 'No diste permiso para compartir la pantalla';
        await Calls._ch.invokeMethod('shareServiceStart');
        await Future<void>.delayed(const Duration(milliseconds: 300));
        _screen = await navigator.mediaDevices.getDisplayMedia({'video': true, 'audio': false});
      } else {
        final sources = await desktopCapturer.getSources(types: [SourceType.Screen]);
        if (sources.isEmpty) return 'No se encontró ninguna pantalla';
        var src = sources.first;
        if (sources.length > 1 && context.mounted) {
          final pick = await showDialog<DesktopCapturerSource>(
            context: context,
            builder: (c) => SimpleDialog(
              title: const Text('¿Qué pantalla mostrás?'),
              children: [for (final x in sources) SimpleDialogOption(onPressed: () => Navigator.pop(c, x), child: Text(x.name))],
            ),
          );
          if (pick == null) return null;
          src = pick;
        }
        _screen = await navigator.mediaDevices.getDisplayMedia({
          'video': {'deviceId': {'exact': src.id}, 'mandatory': {'frameRate': 15.0}},
          'audio': false,
        });
      }
      final t = _screen!.getVideoTracks().firstOrNull;
      if (t == null) return 'No se pudo capturar la pantalla';
      await _replaceVideo(t);
      localRenderer.srcObject = _screen;
      sharing = true;
      await _tellScreen(true);
      touch();
      return null;
    } catch (e) {
      if (Platform.isAndroid) await Calls._ch.invokeMethod('shareServiceStop').catchError((_) => null);
      return 'No se pudo compartir la pantalla';
    }
  }

  Future<void> stopShare() async {
    if (!sharing) return;
    sharing = false;
    await _replaceVideo(local?.getVideoTracks().firstOrNull);
    for (final t in _screen?.getTracks() ?? <MediaStreamTrack>[]) {
      await t.stop();
    }
    await _screen?.dispose();
    _screen = null;
    localRenderer.srcObject = local;
    if (Platform.isAndroid) await Calls._ch.invokeMethod('shareServiceStop').catchError((_) => null);
    await _tellScreen(false);
    touch();
  }

  Future<void> switchCam() async {
    final t = local?.getVideoTracks().firstOrNull;
    if (t != null) await Helper.switchCamera(t);
  }

  Future<void> toggleSpeaker() async {
    speaker = !speaker;
    if (Platform.isAndroid) await Helper.setSpeakerphoneOn(speaker);
    touch();
  }
}

/// La pantalla de la llamada (sonando, llamando o en curso).
class CallPage extends StatefulWidget {
  final CallSession session;
  const CallPage({super.key, required this.session});
  @override
  State<CallPage> createState() => _CallPageState();
}

class _CallPageState extends State<CallPage> {
  /// En el collage, a quién se ve grande.
  String? _focus;
  Timer? _clock;
  bool _closing = false;

  CallSession get s => widget.session;

  @override
  void initState() {
    super.initState();
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
    s.changed.addListener(_onChange);
    keepScreenOn(true);
    Calls.pageOpen.value++;
  }

  void _onChange() {
    if (!mounted) return;
    if (s.endedReason != null && !_closing) {
      _closing = true;
      final why = s.endedReason!;
      if (why.isNotEmpty) ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text('📞 $why')));
      Future.delayed(const Duration(milliseconds: 600), () {
        if (mounted) Navigator.of(context).maybePop();
      });
    }
    setState(() {});
  }

  @override
  void dispose() {
    _clock?.cancel();
    s.changed.removeListener(_onChange);
    keepScreenOn(false);
    Calls.pageOpen.value--;
    // si sale mientras suena, es rechazar; si la llamada ya está en curso, sigue (queda el botón flotante)
    if (s.endedReason == null && s.ringing) s.decline();
    super.dispose();
  }

  String get _status {
    if (s.ringing) return '${s.video ? 'Videollamada' : 'Llamada'} entrante…';
    if (s.reconnecting.isNotEmpty) return 'Reconectando…';
    if (s.started == null) return s.outgoing ? 'Llamando…' : 'Conectando…';
    final d = DateTime.now().difference(s.started!);
    return '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';
  }

  Widget _round(IconData icon, Color color, VoidCallback onTap, {String? tip, bool big = false}) => Tooltip(
        message: tip ?? '',
        child: Material(
          color: color,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: Padding(padding: EdgeInsets.all(big ? 20 : 15), child: Icon(icon, color: Colors.white, size: big ? 34 : 26)),
          ),
        ),
      );

  Widget _personTile(String id) {
    final r = s.renderers[id];
    final hasVideo = s.video && r != null && r.srcObject != null && (r.srcObject!.getVideoTracks().isNotEmpty);
    return Container(
      margin: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(18)),
      clipBehavior: Clip.antiAlias,
      child: Stack(fit: StackFit.expand, children: [
        if (hasVideo)
          RTCVideoView(r,
              objectFit: s.sharingPeers.contains(id) ? RTCVideoViewObjectFit.RTCVideoViewObjectFitContain : RTCVideoViewObjectFit.RTCVideoViewObjectFitCover)
        else if (photoFor(id) != null) ...[
          Image.file(File(photoFor(id)!), fit: BoxFit.cover, errorBuilder: (c, e, st) => const SizedBox()),
          if (r == null) const Center(child: Text('Conectando…', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700, shadows: [Shadow(blurRadius: 8)]))),
        ] else
          Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              CircleAvatar(radius: 38, backgroundColor: kAccent.withValues(alpha: .35), child: Text(s.name(id).characters.first.toUpperCase(), style: const TextStyle(fontSize: 32, color: Colors.white))),
              if (r == null) const Padding(padding: EdgeInsets.only(top: 8), child: Text('Conectando…', style: TextStyle(color: Colors.white60))),
            ]),
          ),
        Positioned(
          left: 10,
          bottom: 8,
          child: Text(s.name(id), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, shadows: [Shadow(blurRadius: 6)])),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final people = [for (final x in s.pcs.keys) x];
    final waiting = [for (final x in s.invited) if (!s.pcs.containsKey(x) && !s.declined.containsKey(x)) x];
    final title = s.ringing
        ? s.name(s.host)
        : (s.invited.length > 1 ? 'Grupo (${s.joined.length + 1} de ${s.invited.length + 1})' : s.name(s.invited.firstOrNull ?? s.host));
    return PopScope(
      child: Scaffold(
        backgroundColor: const Color(0xFF0B1020),
        body: SafeArea(
          child: Column(children: [
            if (!s.ringing)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon: const Icon(Icons.keyboard_arrow_down_rounded, color: Colors.white70),
                  label: const Text('Achicar (la llamada sigue)', style: TextStyle(color: Colors.white70)),
                ),
              )
            else
              const SizedBox(height: 14),
            Text(title, style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w900)),
            Text(_status, style: const TextStyle(color: Colors.white70, fontSize: 15)),
            if (waiting.isNotEmpty && !s.ringing && s.started != null)
              Text('Esperando a ${waiting.map(s.name).join(', ')}', style: const TextStyle(color: Colors.white54, fontSize: 12.5)),
            const SizedBox(height: 10),
            Expanded(
              child: Stack(children: [
                if (people.isEmpty)
                  () {
                    // mientras suena o conecta: la foto del otro (si le puse una) de fondo
                    final who = s.ringing || !s.outgoing ? s.host : (s.invited.length == 1 ? s.invited.first : null);
                    final ph = who == null ? null : photoFor(who);
                    if (ph != null) {
                      return Positioned.fill(
                        child: Container(
                          margin: const EdgeInsets.all(6),
                          clipBehavior: Clip.antiAlias,
                          decoration: BoxDecoration(borderRadius: BorderRadius.circular(22)),
                          foregroundDecoration: const BoxDecoration(color: Color(0x33000000)),
                          child: Stack(fit: StackFit.expand, children: [
                            Image.file(File(ph), fit: BoxFit.cover, errorBuilder: (c, e, st) => const SizedBox()),
                            // el ícono de la llamada late y rebota hasta que atiendan
                            if (s.started == null)
                              Align(
                                alignment: const Alignment(0, .55),
                                child: _CallPulse(
                                  on: true,
                                  child: CircleAvatar(
                                    radius: 38,
                                    backgroundColor: const Color(0xCC16A34A),
                                    child: Icon(s.video ? Icons.videocam_rounded : Icons.call_rounded, size: 36, color: Colors.white),
                                  ),
                                ),
                              ),
                          ]),
                        ),
                      );
                    }
                    return Center(
                      child: _CallPulse(
                        on: s.started == null,
                        child: CircleAvatar(
                          radius: 64,
                          backgroundColor: kAccent.withValues(alpha: .3),
                          child: Icon(s.video ? Icons.videocam_rounded : Icons.call_rounded, size: 56, color: Colors.white),
                        ),
                      ),
                    );
                  }()
                else
                  LayoutBuilder(builder: (context, box) {
                    final n = people.length;
                    final mode = n == 1 ? 0 : Calls.layout;
                    Widget tap(String x) => GestureDetector(onTap: () => setState(() => _focus = x), child: _personTile(x));
                    if (mode == 3) {
                      // collage: uno grande (se elige tocándolo) y los demás en una tira
                      final big = people.contains(_focus) ? _focus! : people.first;
                      final rest = [for (final x in people) if (x != big) x];
                      final wide = box.maxWidth > box.maxHeight;
                      final strip = [for (final x in rest) Expanded(child: tap(x))];
                      return Flex(direction: wide ? Axis.horizontal : Axis.vertical, children: [
                        Expanded(flex: 3, child: _personTile(big)),
                        Expanded(flex: 1, child: Flex(direction: wide ? Axis.vertical : Axis.horizontal, children: strip)),
                      ]);
                    }
                    // 0: cuadrícula · 1: uno abajo del otro · 2: uno al lado del otro
                    final cols = mode == 1 ? 1 : (mode == 2 ? n : (n == 1 ? 1 : (n <= 4 ? 2 : 3)));
                    final rows = (n / cols).ceil();
                    return GridView.count(
                      crossAxisCount: cols,
                      childAspectRatio: (box.maxWidth / cols) / (box.maxHeight / rows),
                      physics: const NeverScrollableScrollPhysics(),
                      children: [for (final x in people) _personTile(x)],
                    );
                  }),
                // mi imagen, chiquita en una esquina
                if (s.video && !s.ringing && !s.camOff && s.local != null)
                  Positioned(
                    right: 12,
                    bottom: 12,
                    width: 110,
                    height: 150,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: RTCVideoView(s.localRenderer, mirror: !s.sharing, objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover),
                    ),
                  ),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 22),
              child: s.ringing
                  ? Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                      _round(Icons.call_end_rounded, const Color(0xFFDC2626), () => s.decline(), tip: 'Rechazar', big: true),
                      _round(s.video ? Icons.videocam_rounded : Icons.call_rounded, const Color(0xFF16A34A), () => s.accept(), tip: 'Atender', big: true),
                    ])
                  : Wrap(alignment: WrapAlignment.center, spacing: 14, runSpacing: 12, children: [
                      _round(s.muted ? Icons.mic_off_rounded : Icons.mic_rounded, s.muted ? const Color(0xFF64748B) : const Color(0xFF334155), s.toggleMute,
                          tip: s.muted ? 'Activar micrófono' : 'Silenciar'),
                      if (s.video)
                        _round(s.camOff ? Icons.videocam_off_rounded : Icons.videocam_rounded, s.camOff ? const Color(0xFF64748B) : const Color(0xFF334155), s.toggleCam,
                            tip: s.camOff ? 'Prender cámara' : 'Apagar cámara'),
                      if (s.video && Platform.isAndroid && !s.sharing) _round(Icons.cameraswitch_rounded, const Color(0xFF334155), s.switchCam, tip: 'Cambiar cámara'),
                      if (s.video && s.started != null)
                        _round(s.sharing ? Icons.stop_screen_share_rounded : Icons.screen_share_rounded, s.sharing ? const Color(0xFF2563EB) : const Color(0xFF334155),
                            () async {
                          if (s.sharing) {
                            await s.stopShare();
                            return;
                          }
                          final err = await s.startShare(context);
                          if (err != null && context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
                        }, tip: s.sharing ? 'Dejar de compartir' : 'Compartir pantalla'),
                      if (s.video && s.pcs.length > 1)
                        _round(const [Icons.grid_view_rounded, Icons.view_agenda_rounded, Icons.view_week_rounded, Icons.auto_awesome_mosaic_rounded][Calls.layout],
                            const Color(0xFF334155), () {
                          setState(() => Calls.layout = (Calls.layout + 1) % 4);
                          ScaffoldMessenger.of(context)
                            ..hideCurrentSnackBar()
                            ..showSnackBar(SnackBar(
                                duration: const Duration(seconds: 2),
                                content: Text(const [
                                  'Cuadrícula',
                                  'Uno abajo del otro',
                                  'Uno al lado del otro',
                                  'Collage: tocá a alguien para verlo grande'
                                ][Calls.layout])));
                        }, tip: 'Cambiar cómo se ven los videos'),
                      if (Platform.isWindows && s.started != null)
                        _round(s.soundOn ? Icons.music_note_rounded : Icons.music_off_rounded, s.soundOn ? const Color(0xFF16A34A) : const Color(0xFF334155), () async {
                          final messenger = ScaffoldMessenger.of(context);
                          final err = await s.toggleSound();
                          messenger
                            ..hideCurrentSnackBar()
                            ..showSnackBar(SnackBar(
                                content: Text(err ?? (s.soundOn ? 'El otro escucha lo que suena en esta PC (el micrófono queda en pausa)' : 'Volvió el micrófono'))));
                        }, tip: 'Sonido de la PC'),
                      if (s.started != null && s.addable.isNotEmpty)
                        _round(Icons.person_add_alt_1_rounded, const Color(0xFF334155), () async {
                          final p = await showModalBottomSheet<Peer>(
                            context: context,
                            builder: (c) => SafeArea(
                              child: ListView(shrinkWrap: true, children: [
                                const Padding(
                                  padding: EdgeInsets.all(14),
                                  child: Text('Sumar a la llamada', textAlign: TextAlign.center, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                                ),
                                for (final x in s.addable)
                                  ListTile(
                                    leading: Avatar(id: x.id, type: x.type, size: 40),
                                    title: Text(x.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                                    trailing: const Icon(Icons.add_call),
                                    onTap: () => Navigator.pop(c, x),
                                  ),
                              ]),
                            ),
                          );
                          if (p != null) await s.addPeople([p]);
                        }, tip: 'Sumar a alguien'),
                      if (s.started != null && s.pcs.isNotEmpty)
                        _round(Icons.sports_esports_rounded, const Color(0xFF7C3AED), () {
                          // se achica la llamada y se elige el juego: la llamada sigue mientras juegan
                          final nav = Navigator.of(context);
                          nav.pop();
                          nav.push(MaterialPageRoute(builder: (_) => const GamesPage()));
                        }, tip: 'Invitar a jugar'),
                      if (Platform.isAndroid)
                        _round(s.speaker ? Icons.volume_up_rounded : Icons.hearing_rounded, const Color(0xFF334155), s.toggleSpeaker,
                            tip: s.speaker ? 'Pasar al auricular' : 'Altavoz'),
                      _round(Icons.call_end_rounded, const Color(0xFFDC2626), () => s.hangup(), tip: 'Cortar', big: true),
                    ]),
            ),
          ]),
        ),
      ),
    );
  }
}


/// Botón flotante: durante una partida en vivo ofrece llamar a los otros jugadores,
/// y mientras hay una llamada achicada muestra el tiempo para volver a ella o cortar.
class CallFloat extends StatefulWidget {
  const CallFloat({super.key});
  @override
  State<CallFloat> createState() => _CallFloatState();
}

class _CallFloatState extends State<CallFloat> {
  static Offset? _pos;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && (Calls.current != null || LiveRoom.active.value != null)) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([Calls.changed, Calls.pageOpen, Calls.callOnTop, LiveRoom.active]),
      builder: (context, _) {
        final s = Calls.current;
        final room = LiveRoom.active.value;
        Widget? body;
        if (s != null && s.endedReason == null && !s.ringing && !Calls.callOnTop.value) {
          final st = s.started;
          final secs = st == null ? 0 : DateTime.now().difference(st).inSeconds;
          final t = st == null ? 'Conectando…' : '${secs ~/ 60}:${(secs % 60).toString().padLeft(2, '0')}';
          final rv = s.video ? s.renderers.values.where((r) => r.srcObject != null).firstOrNull : null;
          final pill = Material(
            color: const Color(0xF0166534),
            borderRadius: BorderRadius.circular(30),
            elevation: 6,
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              InkWell(
                borderRadius: BorderRadius.circular(30),
                onTap: Calls.reopen,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(s.video ? Icons.videocam_rounded : Icons.call_rounded, color: Colors.white, size: 20),
                    const SizedBox(width: 6),
                    Text(t, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
                  ]),
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                onPressed: s.toggleMute,
                icon: Icon(s.muted ? Icons.mic_off_rounded : Icons.mic_rounded, color: Colors.white, size: 20),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                onPressed: () => s.hangup(),
                icon: const Icon(Icons.call_end_rounded, color: Color(0xFFFCA5A5), size: 20),
              ),
            ]),
          );
          // videollamada achicada: se sigue viendo a la otra persona en una ventanita
          body = rv == null
              ? pill
              : Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  GestureDetector(
                    onTap: Calls.reopen,
                    child: Container(
                      width: 112,
                      height: 150,
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(
                        color: Colors.black,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: const Color(0xFF22C55E), width: 2),
                        boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 10)],
                      ),
                      child: RTCVideoView(rv,
                          objectFit: s.sharingPeers.isNotEmpty ? RTCVideoViewObjectFit.RTCVideoViewObjectFitContain : RTCVideoViewObjectFit.RTCVideoViewObjectFitCover),
                    ),
                  ),
                  const SizedBox(height: 6),
                  pill,
                ]);
        } else if (s == null && room != null) {
          final to = Calls.callable(room.others.where((o) => room.silence(o) < 12));
          if (to.isNotEmpty) {
            body = Material(
              color: const Color(0xCC1E293B),
              shape: const CircleBorder(),
              elevation: 6,
              child: IconButton(
                onPressed: () {
                  final c = LiveAlerts.navKey.currentContext;
                  if (c != null) Calls.offer(c, Calls.callable(room.others));
                },
                icon: const Icon(Icons.phone_in_talk_rounded, color: Colors.white),
              ),
            );
          }
        }
        if (body == null) return const SizedBox.shrink();
        final size = MediaQuery.of(context).size;
        final pos = _pos ?? Offset(8, size.height * .42);
        return Positioned(
          left: pos.dx.clamp(0, size.width - 60),
          top: pos.dy.clamp(MediaQuery.of(context).padding.top, size.height - 60),
          // se puede arrastrar para que no tape el juego
          child: GestureDetector(
            onPanUpdate: (d) => setState(() => _pos = (_pos ?? pos) + d.delta),
            child: body,
          ),
        );
      },
    );
  }
}


/// Android: cuando la app está en la ventanita flotante, se ve solo el video de la llamada.
class CallPipView extends StatelessWidget {
  const CallPipView({super.key});
  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([Calls.inPip, Calls.changed]),
      builder: (context, _) {
        final s = Calls.current;
        if (!Calls.inPip.value) return const SizedBox.shrink();
        // la llamada terminó estando en la ventanita: negro (Android la cierra enseguida), nunca la app en chiquito
        if (s == null) return Positioned.fill(child: Container(color: Colors.black));
        final rv = s.renderers.values.where((r) => r.srcObject != null).firstOrNull;
        return Positioned.fill(
          child: Container(
            color: Colors.black,
            child: Stack(children: [
              if (rv != null)
                Positioned.fill(child: RTCVideoView(rv, objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover))
              else
                Center(child: Icon(s.video ? Icons.videocam_rounded : Icons.call_rounded, color: Colors.white54, size: 48)),
              if (s.local != null && !s.camOff)
                Positioned(
                  right: 6,
                  bottom: 6,
                  width: 46,
                  height: 62,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: RTCVideoView(s.localRenderer, mirror: !s.sharing, objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover),
                  ),
                ),
            ]),
          ),
        );
      },
    );
  }
}


class _CallObserver extends NavigatorObserver {
  void _top(Route<dynamic>? r) => Calls.callOnTop.value = r?.settings.name == 'llamada';
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) => _top(route);
  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) => _top(previousRoute);
  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route.settings.name == 'llamada' && Calls.callOnTop.value && route.isCurrent) Calls.callOnTop.value = false;
    if (previousRoute != null && previousRoute.isCurrent) _top(previousRoute);
  }
  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    if (newRoute != null && newRoute.isCurrent) _top(newRoute);
  }
}

/// El ícono de la llamada mientras se espera: late (dos golpes, como un corazón) y da un saltito.
class _CallPulse extends StatefulWidget {
  final Widget child;
  final bool on;
  const _CallPulse({required this.child, required this.on});
  @override
  State<_CallPulse> createState() => _CallPulseState();
}

class _CallPulseState extends State<_CallPulse> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1300));

  @override
  void initState() {
    super.initState();
    if (widget.on) _c.repeat();
  }

  @override
  void didUpdateWidget(covariant _CallPulse old) {
    super.didUpdateWidget(old);
    if (widget.on && !_c.isAnimating) _c.repeat();
    if (!widget.on && _c.isAnimating) {
      _c.stop();
      _c.value = 0;
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        child: widget.child,
        builder: (context, child) {
          final t = _c.value;
          double bump(double at, double w) => exp(-pow((t - at) / w, 2).toDouble());
          // dos latidos seguidos y después un rebote hacia arriba que cae
          final scale = 1 + .16 * bump(.10, .055) + .11 * bump(.30, .055);
          final u = ((t - .5) / .5).clamp(0.0, 1.0);
          final hop = t < .5 ? 0.0 : -16 * sin(pi * u).abs() * (1 - u * .35);
          return Transform.translate(offset: Offset(0, hop), child: Transform.scale(scale: scale, child: child));
        },
      );
}
