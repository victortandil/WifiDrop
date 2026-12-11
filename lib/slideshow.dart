import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:window_manager/window_manager.dart';

import 'main.dart';
import 'notifier.dart';
import 'state.dart';
import 'widgets.dart';

/// Lado PC: estado de la presentación que maneja un celular.
class SlideShow {
  static final frame = ValueNotifier<Uint8List?>(null);
  static final active = ValueNotifier<bool>(false);
  static String from = '';
  static void Function(String)? debug;

  static void begin(String who) {
    debug?.call('begin $who');
    from = who;
    frame.value = null;
    active.value = true;
  }

  static void end() {
    debug?.call('end');
    active.value = false;
    frame.value = null;
  }
}

/// Lado PC: pantalla completa negra con la foto actual.
class SlideShowPage extends StatefulWidget {
  const SlideShowPage({super.key});
  @override
  State<SlideShowPage> createState() => _SlideShowPageState();
}

class _SlideShowPageState extends State<SlideShowPage> {
  @override
  void initState() {
    super.initState();
    SlideShow.active.addListener(_onActive);
    SlideShow.debug?.call('pantalla abierta');
    if (Platform.isWindows) _enterFull();
  }

  /// Modo de pantalla completa (prueba de compilación: WIFIDROP_FULLMODE=a|b|c).
  Future<void> _enterFull() async {
    await Notifier.bringToFront();
    final mode = Platform.environment['WIFIDROP_FULLMODE'] ?? 'a';
    SlideShow.debug?.call('modo pantalla completa: $mode');
    if (mode == 'a') {
      await windowManager.setFullScreen(true);
    } else if (mode == 'b') {
      // pantalla completa y después un "empujón" de tamaño para que Flutter vuelva a dibujar
      await windowManager.setFullScreen(true);
      await Future<void>.delayed(const Duration(milliseconds: 300));
      final s = await windowManager.getSize();
      await windowManager.setSize(Size(s.width + 1, s.height));
      await windowManager.setSize(s);
    } else {
      await windowManager.maximize();
    }
  }

  void _onActive() {
    if (!SlideShow.active.value && mounted) Navigator.of(context).maybePop();
  }

  @override
  void dispose() {
    SlideShow.active.removeListener(_onActive);
    if (Platform.isWindows) windowManager.setFullScreen(false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Esc cierra. (Antes el detector de teclas estaba dentro del Stack y lo dejaba de tamaño cero:
    // por eso la PC mostraba todo negro.)
    return Focus(
      autofocus: true,
      onKeyEvent: (_, e) {
        if (e is KeyDownEvent && e.logicalKey == LogicalKeyboardKey.escape) {
          Navigator.of(context).maybePop();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(fit: StackFit.expand, children: [
          ValueListenableBuilder<Uint8List?>(
            valueListenable: SlideShow.frame,
            builder: (_, f, __) => f == null
                ? Center(
                    child: Text('${SlideShow.from} va a mostrar fotos…',
                        style: const TextStyle(color: Colors.white70, fontSize: 22)))
                : AnimatedSwitcher(
                    duration: const Duration(milliseconds: 350),
                    child: SizedBox.expand(
                      key: ValueKey(f.hashCode),
                      child: Image.memory(f, fit: BoxFit.contain, gaplessPlayback: true,
                          frameBuilder: (_, child, frame, __) {
                        if (frame != null) SlideShow.debug?.call('imagen dibujada (${f.length} bytes)');
                        return child;
                      }, errorBuilder: (_, e, __) {
                        SlideShow.debug?.call('ERROR al dibujar: $e');
                        return const Center(child: Icon(Icons.broken_image_rounded, color: Colors.white54, size: 64));
                      }),
                    ),
                  ),
          ),
          Positioned(
            top: 12,
            right: 12,
            child: Opacity(
              opacity: .6,
              child: IconButton(
                tooltip: 'Cerrar (Esc)',
                icon: const Icon(Icons.close_rounded, color: Colors.white, size: 30),
                onPressed: () => Navigator.of(context).maybePop(),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

/// Lado celular: elegir fotos y pasarlas en la PC, como un control remoto.
class SlideShowSenderPage extends StatefulWidget {
  final Peer peer;
  final List<String> photos;
  const SlideShowSenderPage({super.key, required this.peer, required this.photos});
  @override
  State<SlideShowSenderPage> createState() => _SlideShowSenderPageState();
}

class _SlideShowSenderPageState extends State<SlideShowSenderPage> {
  static const _ch = MethodChannel('wifidrop/net');
  WebSocket? _ws;
  bool _connecting = true;
  String? _error;
  int _i = 0;
  bool _auto = false;
  Timer? _timer;
  final Map<int, Uint8List> _ready = {};

  @override
  void initState() {
    super.initState();
    keepScreenOn(true);
    _connect();
  }

  Future<void> _connect() async {
    setState(() {
      _connecting = true;
      _error = null;
    });
    final ws = await client.slideshow(widget.peer);
    if (!mounted) {
      await ws?.close();
      return;
    }
    setState(() {
      _ws = ws;
      _connecting = false;
      _error = ws == null ? 'No se pudo conectar. Tienen que estar emparejados y la PC con WiFiDrop abierto.' : null;
    });
    ws?.listen((_) {}, onDone: () {
      if (mounted && _ws == ws) setState(() => _error = 'Se cortó la conexión con ${widget.peer.name}');
    });
    if (ws != null) _show(_i); // al reconectar sigue desde la misma foto
  }

  /// Foto lista para mandar: reducida a pantalla grande (para que viaje rápido).
  Future<Uint8List?> _prepare(int i) async {
    final hit = _ready[i];
    if (hit != null) return hit;
    final path = widget.photos[i];
    Uint8List? b;
    if (Platform.isAndroid) {
      try {
        b = await _ch.invokeMethod<Uint8List>('thumb', {'path': path, 'size': 1920});
      } catch (_) {}
    }
    b ??= await File(path).readAsBytes();
    if (_ready.length > 6) _ready.remove(_ready.keys.first);
    _ready[i] = b;
    return b;
  }

  Future<void> _show(int i) async {
    if (i < 0 || i >= widget.photos.length) return;
    setState(() => _i = i);
    final b = await _prepare(i);
    if (b == null || _i != i) return;
    try {
      _ws?.add(b);
    } catch (_) {}
    if (i + 1 < widget.photos.length) _prepare(i + 1); // adelantar la siguiente
  }

  void _toggleAuto() {
    setState(() => _auto = !_auto);
    _timer?.cancel();
    if (_auto) {
      _timer = Timer.periodic(const Duration(seconds: 5), (_) {
        _show(_i + 1 < widget.photos.length ? _i + 1 : 0);
      });
    }
  }

  @override
  void dispose() {
    keepScreenOn(false);
    _timer?.cancel();
    try {
      _ws?.add('{"t":"end"}');
    } catch (_) {}
    _ws?.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('Mostrando en ${widget.peer.name}')),
      body: _connecting
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Text(_error!, textAlign: TextAlign.center, style: TextStyle(color: kDanger, fontSize: 16)),
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        onPressed: _connect,
                        icon: const Icon(Icons.refresh_rounded),
                        label: const Text('Reconectar'),
                      ),
                    ]),
                  ),
                )
              : Column(children: [
                  Expanded(
                    child: GestureDetector(
                      onHorizontalDragEnd: (d) {
                        final v = d.primaryVelocity ?? 0;
                        if (v < -200) _show(_i + 1);
                        if (v > 200) _show(_i - 1);
                      },
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(18),
                          child: Image.file(File(widget.photos[_i]),
                              fit: BoxFit.contain, cacheWidth: 900, gaplessPlayback: true),
                        ),
                      ),
                    ),
                  ),
                  Text('${_i + 1} de ${widget.photos.length}', style: TextStyle(color: kMuted)),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                    child: Row(children: [
                      Expanded(child: BigAction(icon: Icons.arrow_back_rounded, label: 'Anterior', onTap: () => _show(_i - 1))),
                      const SizedBox(width: 10),
                      Expanded(
                        child: BigAction(
                          icon: _auto ? Icons.pause_rounded : Icons.play_arrow_rounded,
                          label: _auto ? 'Pausa' : 'Automático',
                          onTap: _toggleAuto,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(child: BigAction(icon: Icons.arrow_forward_rounded, label: 'Siguiente', onTap: () => _show(_i + 1))),
                    ]),
                  ),
                ]),
    );
  }
}
