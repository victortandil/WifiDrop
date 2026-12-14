import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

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
  static Future<void> start(BuildContext context, List<Peer> to, {required bool video}) async {
    if (current != null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Ya estás en una llamada')));
      return;
    }
    final s = CallSession(
      id: '${DateTime.now().microsecondsSinceEpoch}',
      host: appState.me.id,
      video: video,
      outgoing: true,
    );
    for (final p in to) {
      s.names[p.id] = p.name;
      s.invited.add(p.id);
    }
    current = s;
    if (!await s.openMedia()) {
      current = null;
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(video ? 'No se pudo usar la cámara o el micrófono' : 'No se pudo usar el micrófono')));
      }
      return;
    }
    if (context.mounted) Navigator.of(context).push(MaterialPageRoute(builder: (_) => CallPage(session: s)));
    final members = [appState.me.id, ...to.map((p) => p.id)];
    final names = {appState.me.id: appState.me.name, for (final p in to) p.id: p.name};
    for (final p in to) {
      unawaited(_send(p, {'t': 'ring', 'call': s.id, 'video': video, 'host': s.host, 'members': members, 'names': names}));
    }
    // si nadie atiende en 45 segundos, se corta sola
    Future.delayed(const Duration(seconds: 45), () {
      if (current == s && s.pcs.isEmpty) s.hangup(reason: 'Nadie atendió');
    });
  }

  static Future<bool> _send(Peer p, Map<String, dynamic> m) => client.sendCall(p, m);

  static Peer? _peer(String id) => appState.peers[id];

  /// Llega una señal de otro equipo.
  static Future<void> onSignal(Peer from, Map<String, dynamic> m) async {
    final t = '${m['t']}';
    final id = '${m['call']}';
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
        if (s != null && s.id == id && s.ringing) s.close('${from.name} cortó');
      case 'accept':
        // un invitado atendió: el que llamó le pasa quiénes ya están, y el nuevo los llama a todos
        if (s == null || s.id != id) return;
        s.joined.add(from.id);
        final already = [for (final x in s.pcs.keys) if (x != from.id) x];
        await _send(from, {'t': 'peers', 'call': id, 'peers': already});
        await s.connectTo(from.id);
        s.touch();
      case 'peers':
        if (s == null || s.id != id) return;
        for (final x in (m['peers'] as List? ?? const [])) {
          if ('$x' != appState.me.id) await s.connectTo('$x');
        }
      case 'offer':
        if (s == null || s.id != id) return;
        await s.onOffer(from.id, m);
      case 'answer':
        if (s == null || s.id != id) return;
        await s.onAnswer(from.id, m);
      case 'decline':
      case 'busy':
        if (s == null || s.id != id) return;
        s.declined[from.id] = t == 'busy' ? 'está en otra llamada' : 'no atendió';
        s.touch();
        if (s.outgoing && s.pcs.isEmpty && s.invited.every((x) => s.declined.containsKey(x))) {
          s.hangup(reason: s.invited.length == 1 ? '${from.name} ${s.declined[from.id]}' : 'Nadie atendió');
        }
      case 'bye':
        if (s == null || s.id != id) return;
        s.drop(from.id);
    }
  }

  static Timer? _ringTimer;

  static void _ring(CallSession s, Peer from) {
    final what = s.video ? 'videollamada' : 'llamada';
    final group = s.invited.length > 1 ? ' (grupo de ${s.invited.length + 1})' : '';
    Notifier.showAlways('📞 ${from.name} te está llamando', 'Toca para atender la $what$group');
    _ringTimer?.cancel();
    _ringTimer = Timer.periodic(const Duration(milliseconds: 1500), (t) {
      if (current != s || !s.ringing) return t.cancel();
      HapticFeedback.vibrate();
      SystemSound.play(SystemSoundType.alert);
    });
    // si no atiende en 45 segundos, se da por no atendida
    Future.delayed(const Duration(seconds: 45), () {
      if (current == s && s.ringing) s.decline();
    });
    LiveAlerts.navKey.currentState?.push(MaterialPageRoute(builder: (_) => CallPage(session: s)));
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
  MediaStream? local;
  final RTCVideoRenderer localRenderer = RTCVideoRenderer();
  final ValueNotifier<int> changed = ValueNotifier(0);

  CallSession({required this.id, required this.host, required this.video, required this.outgoing});

  void touch() {
    changed.value++;
    Calls.changed.value++;
  }

  String name(String id) => names[id] ?? appState.peers[id]?.name ?? 'Alguien';

  Future<bool> openMedia() async {
    try {
      local = await navigator.mediaDevices.getUserMedia({
        'audio': {'echoCancellation': true, 'noiseSuppression': true, 'autoGainControl': true},
        'video': video ? {'facingMode': 'user', 'width': 640, 'height': 480, 'frameRate': 24} : false,
      });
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
      await pc.addTrack(t, local!);
    }
    pc.onTrack = (e) async {
      if (e.streams.isEmpty) return;
      var r = renderers[peerId];
      if (r == null) {
        r = RTCVideoRenderer();
        await r.initialize();
        renderers[peerId] = r;
      }
      r.srcObject = e.streams.first;
      started ??= DateTime.now();
      touch();
    };
    pc.onConnectionState = (st) {
      if (st == RTCPeerConnectionState.RTCPeerConnectionStateFailed) drop(peerId);
      touch();
    };
    return pc;
  }

  static Future<RTCSessionDescription?> _gather(RTCPeerConnection pc) => RemoteSessions.gathered(pc);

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
    joined.add(peerId);
    touch();
  }

  /// Atender.
  Future<void> accept() async {
    ringing = false;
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
    await client.sendCall(h, {'t': 'accept', 'call': id});
  }

  Future<void> decline() async {
    ringing = false;
    final h = appState.peers[host];
    if (h != null) await client.sendCall(h, {'t': 'decline', 'call': id});
    await close(null);
  }

  /// Corta: avisa a todos.
  Future<void> hangup({String? reason}) async {
    for (final x in {...pcs.keys, if (outgoing) ...invited}) {
      final p = appState.peers[x];
      if (p != null) unawaited(client.sendCall(p, {'t': pcs.containsKey(x) ? 'bye' : 'cancel', 'call': id}));
    }
    await close(reason);
  }

  /// Alguien se fue de la llamada.
  Future<void> drop(String peerId) async {
    final pc = pcs.remove(peerId);
    await pc?.close();
    final r = renderers.remove(peerId);
    r?.srcObject = null;
    await r?.dispose();
    joined.remove(peerId);
    declined[peerId] = 'se fue';
    touch();
    if (pcs.isEmpty && started != null) await close('${name(peerId)} cortó');
  }

  Future<void> close(String? reason) async {
    if (endedReason != null) return;
    endedReason = reason ?? '';
    for (final pc in pcs.values) {
      await pc.close();
    }
    pcs.clear();
    for (final r in renderers.values) {
      r.srcObject = null;
      await r.dispose();
    }
    renderers.clear();
    for (final t in local?.getTracks() ?? <MediaStreamTrack>[]) {
      await t.stop();
    }
    await local?.dispose();
    localRenderer.srcObject = null;
    if (Calls.current == this) Calls.current = null;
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
    // si se sale de la pantalla sin cortar, se corta
    if (s.endedReason == null) s.ringing ? s.decline() : s.hangup();
    super.dispose();
  }

  String get _status {
    if (s.ringing) return '${s.video ? 'Videollamada' : 'Llamada'} entrante…';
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
          RTCVideoView(r, objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover)
        else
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
            const SizedBox(height: 14),
            Text(title, style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w900)),
            Text(_status, style: const TextStyle(color: Colors.white70, fontSize: 15)),
            if (waiting.isNotEmpty && !s.ringing && s.started != null)
              Text('Esperando a ${waiting.map(s.name).join(', ')}', style: const TextStyle(color: Colors.white54, fontSize: 12.5)),
            const SizedBox(height: 10),
            Expanded(
              child: Stack(children: [
                if (people.isEmpty)
                  Center(
                    child: CircleAvatar(
                      radius: 64,
                      backgroundColor: kAccent.withValues(alpha: .3),
                      child: Icon(s.video ? Icons.videocam_rounded : Icons.call_rounded, size: 56, color: Colors.white),
                    ),
                  )
                else
                  LayoutBuilder(builder: (context, box) {
                    final n = people.length;
                    final cols = n == 1 ? 1 : 2;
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
                      child: RTCVideoView(s.localRenderer, mirror: true, objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover),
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
                      if (s.video && Platform.isAndroid) _round(Icons.cameraswitch_rounded, const Color(0xFF334155), s.switchCam, tip: 'Cambiar cámara'),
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
