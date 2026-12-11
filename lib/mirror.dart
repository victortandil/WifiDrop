import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:window_manager/window_manager.dart';

import 'main.dart';
import 'state.dart';
import 'widgets.dart';

/// Espejo de pantalla del celular en la PC.
class Mirror {
  static const _ch = MethodChannel('wifidrop/net');

  // ---------- Lado celular ----------
  static WebSocket? _ws;
  static Peer? target;
  static final sending = ValueNotifier<bool>(false);
  static final fps = ValueNotifier<double>(0);
  static int _frames = 0;
  static DateTime _from = DateTime.now();
  static Timer? _watchdog;

  /// Pide permiso a Android y empieza. Devuelve null si arrancó, o el error.
  static Future<String?> start(Peer p) async {
    if (!Platform.isAndroid) return 'Solo desde Android';
    await stop();
    final ws = await client.mirror(p);
    if (ws == null) return 'No se pudo conectar con ${p.name}. Tienen que estar emparejados.';
    _ws = ws;
    target = p;
    ws.listen((m) {
      // la PC recibió el cuadro: se puede mandar el siguiente
      _ch.invokeMethod('mirrorReady');
    }, onDone: () {
      if (_ws == ws) stop();
    });
    final ok = await _ch.invokeMethod<bool>('mirrorStart', {'width': 720}) ?? false;
    if (!ok) {
      await stop();
      return 'No diste permiso para compartir la pantalla';
    }
    sending.value = true;
    keepScreenOn(true); // con la pantalla apagada no hay nada que mostrar y Android corta
    // si un aviso de recibido se pierde, destrabar a los 2 segundos
    _watchdog = Timer.periodic(const Duration(seconds: 2), (_) => _ch.invokeMethod('mirrorReady'));
    return null;
  }

  static Future<void> stop() async {
    _watchdog?.cancel();
    _watchdog = null;
    final ws = _ws;
    _ws = null;
    sending.value = false;
    fps.value = 0;
    keepScreenOn(false);
    try {
      await _ch.invokeMethod('mirrorStop');
    } catch (_) {}
    await ws?.close();
  }

  /// Llega un cuadro desde Android.
  static void onFrame(Uint8List jpg) {
    final ws = _ws;
    if (ws == null) return;
    try {
      ws.add(jpg);
    } catch (_) {}
    _frames++;
    final s = DateTime.now().difference(_from).inMilliseconds / 1000;
    if (s >= 2) {
      fps.value = _frames / s;
      _frames = 0;
      _from = DateTime.now();
    }
  }

  static void onStopped() {
    if (_ws != null) stop();
  }

  // ---------- Lado PC ----------
  static final frame = ValueNotifier<Uint8List?>(null);
  static final active = ValueNotifier<bool>(false);
  static String from = '';
  static VoidCallback? closeRemote;

  static void begin(String who, VoidCallback close) {
    from = who;
    closeRemote = close;
    frame.value = null;
    active.value = true;
  }

  static void end() {
    active.value = false;
    frame.value = null;
    closeRemote = null;
  }
}

/// Lado PC: ventana con la pantalla del celular.
class MirrorViewPage extends StatefulWidget {
  const MirrorViewPage({super.key});
  @override
  State<MirrorViewPage> createState() => _MirrorViewPageState();
}

class _MirrorViewPageState extends State<MirrorViewPage> {
  bool _full = false;

  @override
  void initState() {
    super.initState();
    Mirror.active.addListener(_onActive);
  }

  void _onActive() {
    if (!Mirror.active.value && mounted) Navigator.of(context).maybePop();
  }

  @override
  void dispose() {
    Mirror.active.removeListener(_onActive);
    if (_full && Platform.isWindows) windowManager.setFullScreen(false);
    Mirror.closeRemote?.call(); // al cerrar la ventana se deja de compartir
    super.dispose();
  }

  Future<void> _toggleFull() async {
    setState(() => _full = !_full);
    if (Platform.isWindows) await windowManager.setFullScreen(_full);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: _full
          ? null
          : AppBar(
              title: Text('Pantalla de ${Mirror.from}'),
              actions: [
                IconButton(tooltip: 'Pantalla completa', icon: const Icon(Icons.fullscreen_rounded), onPressed: _toggleFull),
              ],
            ),
      body: GestureDetector(
        onDoubleTap: _toggleFull,
        child: Center(
          child: ValueListenableBuilder<Uint8List?>(
            valueListenable: Mirror.frame,
            builder: (_, f, __) => f == null
                ? Column(mainAxisSize: MainAxisSize.min, children: [
                    const CircularProgressIndicator(),
                    const SizedBox(height: 14),
                    Text('Esperando la pantalla de ${Mirror.from}…', style: const TextStyle(color: Colors.white70)),
                  ])
                : Image.memory(f, fit: BoxFit.contain, gaplessPlayback: true),
          ),
        ),
      ),
    );
  }
}

/// Lado celular: estado mientras se comparte.
class MirrorSenderPage extends StatelessWidget {
  final Peer peer;
  const MirrorSenderPage({super.key, required this.peer});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('Compartir con ${peer.name}')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: ValueListenableBuilder<bool>(
            valueListenable: Mirror.sending,
            builder: (_, on, __) => Column(mainAxisSize: MainAxisSize.min, children: [
              GradientIcon(on ? Icons.cast_connected_rounded : Icons.cast_rounded, size: 96),
              const SizedBox(height: 18),
              Text(on ? 'Tu pantalla se ve en ${peer.name}' : 'No se está compartiendo',
                  textAlign: TextAlign.center, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              if (on)
                ValueListenableBuilder<double>(
                  valueListenable: Mirror.fps,
                  builder: (_, v, __) => Text(
                      'Podés salir de WiFiDrop y usar el celular normalmente.\n${v > 0 ? '${v.toStringAsFixed(1)} imágenes por segundo' : ''}',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: kMuted)),
                ),
              const SizedBox(height: 26),
              SizedBox(
                width: 240,
                height: 60,
                child: on
                    ? FilledButton.icon(
                        style: FilledButton.styleFrom(backgroundColor: kDanger),
                        onPressed: Mirror.stop,
                        icon: const Icon(Icons.stop_circle_rounded),
                        label: const Text('Dejar de compartir', style: TextStyle(fontSize: 16)),
                      )
                    : FilledButton.icon(
                        onPressed: () async {
                          final err = await Mirror.start(peer);
                          if (err != null && context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                                behavior: SnackBarBehavior.floating, content: Text(err, style: TextStyle(color: kText))));
                          }
                        },
                        icon: const Icon(Icons.cast_rounded),
                        label: const Text('Compartir pantalla', style: TextStyle(fontSize: 16)),
                      ),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
