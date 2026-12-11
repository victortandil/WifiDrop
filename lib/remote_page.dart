import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import 'main.dart';
import 'state.dart';
import 'widgets.dart';

/// El celular como mouse, teclado y control de presentaciones de una PC emparejada.
class RemotePage extends StatefulWidget {
  final Peer peer;
  const RemotePage({super.key, required this.peer});

  @override
  State<RemotePage> createState() => _RemotePageState();
}

class _RemotePageState extends State<RemotePage> with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 4, vsync: this)..addListener(_onTab);
  WebSocket? _ws;
  String? _error;
  bool _connecting = true;

  // Movimiento acumulado y enviado ~60 veces por segundo
  double _mx = 0, _my = 0, _sy = 0, _sx = 0;
  Timer? _flush;

  bool _dragging = false; // botón izquierdo apretado (arrastrar / seleccionar)
  bool _retried = false;

  // ---- Pantalla de la PC ----
  Uint8List? _frame;
  bool _screenOn = false;
  int _frames = 0;
  DateTime _fpsFrom = DateTime.now();
  double _fps = 0;

  void _onTab() {
    final on = _tabs.index == 3;
    if (on == _screenOn) return;
    _screenOn = on;
    if (on) _askFrame();
  }

  void _askFrame() {
    if (!_screenOn) return;
    final w = MediaQuery.maybeOf(context)?.size;
    final dpr = MediaQuery.maybeOf(context)?.devicePixelRatio ?? 2;
    // la imagen se ve acostada: su ancho es el alto del celular (con tope para no saturar la WiFi)
    final want = w == null ? 1024 : (w.longestSide * dpr).clamp(640, 1280).round();
    _send({'t': 'scr', 'w': want});
  }

  void _onData(dynamic data) {
    if (data is List<int>) {
      _frames++;
      final now = DateTime.now();
      final secs = now.difference(_fpsFrom).inMilliseconds / 1000;
      if (secs >= 2) {
        _fps = _frames / secs;
        _frames = 0;
        _fpsFrom = now;
      }
      if (mounted) setState(() => _frame = Uint8List.fromList(data));
      _askFrame(); // pedir la siguiente apenas llega una (se adapta solo a la velocidad de la WiFi)
    }
  }

  @override
  void initState() {
    super.initState();
    keepScreenOn(true);
    _connect();
  }

  void _setDrag(bool on) {
    if (_dragging == on) return;
    _dragging = on;
    HapticFeedback.mediumImpact();
    _send({'t': 'c', 'b': 'l', 'd': on});
    if (mounted) setState(() {});
  }

  Future<void> _connect() async {
    setState(() {
      _connecting = true;
      _error = null;
    });
    final (ws, err) = await client.remoteControl(widget.peer);
    if (!mounted) {
      await ws?.close();
      return;
    }
    setState(() {
      _ws = ws;
      _error = err;
      _connecting = false;
    });
    if (ws != null) _retried = false;
    ws?.listen(_onData, onError: (_) {}, cancelOnError: false);
    if (ws != null && _screenOn) Future<void>.delayed(const Duration(milliseconds: 200), _askFrame);
    ws?.done.then((_) {
      if (!mounted || _ws != ws) return;
      _dragging = false;
      if (!_retried) {
        _retried = true;
        _connect(); // un corte breve (pantalla, WiFi): reconectar solo
      } else {
        setState(() => _error = 'Se cortó la conexión con ${widget.peer.name}');
      }
    });
    _flush?.cancel();
    _flush = Timer.periodic(const Duration(milliseconds: 16), (_) => _sendPending());
  }

  void _send(Map<String, dynamic> m) {
    try {
      _ws?.add(jsonEncode(m));
    } catch (_) {}
  }

  void _sendPending() {
    if (_mx.abs() >= 1 || _my.abs() >= 1) {
      final x = _mx.truncate(), y = _my.truncate();
      _mx -= x;
      _my -= y;
      _send({'t': 'm', 'x': x, 'y': y});
    }
    if (_sy.abs() >= 1 || _sx.abs() >= 1) {
      final y = _sy.truncate(), x = _sx.truncate();
      _sy -= y;
      _sx -= x;
      _send({'t': 'w', 'y': y, 'x': x});
    }
  }

  void _key(String k) {
    HapticFeedback.selectionClick();
    _send({'t': 'k', 'k': k});
  }

  void _click(String b) {
    HapticFeedback.lightImpact();
    _send({'t': 'c', 'b': b});
  }

  @override
  void dispose() {
    keepScreenOn(false);
    _holdTimer?.cancel();
    if (_dragging) _send({'t': 'c', 'b': 'l', 'd': false});
    _flush?.cancel();
    _ws?.close();
    _tabs.dispose();
    if (_full) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      SystemChrome.setPreferredOrientations([]);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_full,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _full) _setFull(false); // atrás: salir de pantalla completa
      },
      child: _full && _error == null && !_connecting ? _fullScreen() : _normal(),
    );
  }

  Widget _normal() {
    return Scaffold(
        appBar: AppBar(
          title: Text('Controlar ${widget.peer.name}'),
          actions: [
            IconButton(
              tooltip: 'Ajustes del touchpad',
              icon: const Icon(Icons.tune_rounded),
              onPressed: _settings,
            ),
          ],
          bottom: TabBar(controller: _tabs, tabs: const [
            Tab(icon: Icon(Icons.mouse_rounded), text: 'Mouse'),
            Tab(icon: Icon(Icons.keyboard_rounded), text: 'Teclado'),
            Tab(icon: Icon(Icons.slideshow_rounded), text: 'Controles'),
            Tab(icon: Icon(Icons.desktop_windows_rounded), text: 'Pantalla'),
          ]),
        ),
        body: _connecting
            ? const Center(child: CircularProgressIndicator())
            : _error != null
                ? _errorView()
                : TabBarView(
                    controller: _tabs,
                    physics: const NeverScrollableScrollPhysics(), // el deslizamiento es del touchpad
                    children: [_mouseTab(), _keyboardTab(), _controlsTab(), _screenTab()],
                  ),
    );
  }

  Widget _errorView() => Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.desktop_access_disabled_rounded, size: 72, color: kMuted),
            const SizedBox(height: 16),
            Text(_error!, textAlign: TextAlign.center, style: const TextStyle(fontSize: 16)),
            const SizedBox(height: 20),
            FilledButton.icon(onPressed: _connect, icon: const Icon(Icons.refresh_rounded), label: const Text('Reintentar')),
          ]),
        ),
      );

  // ---------------- Mouse ----------------
  final Map<int, Offset> _pointers = {};
  Offset _downAt = Offset.zero;
  DateTime _downTime = DateTime.now();
  int _maxPointers = 0;
  double _moved = 0;
  Timer? _holdTimer;
  bool _holdDrag = false; // el arrastre empezó por mantener presionado

  void _pointerDown(PointerDownEvent e) {
    if (_pointers.isEmpty) {
      _downAt = e.position;
      _downTime = DateTime.now();
      _maxPointers = 0;
      _moved = 0;
      // Mantener el dedo quieto medio segundo = agarrar (arrastrar ventanas, seleccionar)
      _holdTimer?.cancel();
      _holdTimer = Timer(const Duration(milliseconds: 450), () {
        if (_pointers.length == 1 && _moved < 10 && !_dragging) {
          _holdDrag = true;
          _setDrag(true);
        }
      });
    } else {
      _holdTimer?.cancel();
    }
    _pointers[e.pointer] = e.position;
    if (_pointers.length > _maxPointers) _maxPointers = _pointers.length;
  }

  void _pointerMove(PointerMoveEvent e) {
    final last = _pointers[e.pointer];
    if (last == null) return;
    final d = e.position - last;
    _pointers[e.pointer] = e.position;
    _moved += d.distance;
    if (_moved > 10) _holdTimer?.cancel();
    if (_pointers.length >= 2) {
      // dos dedos: desplazar (se toma un solo dedo para no duplicar)
      if (e.pointer == _pointers.keys.first) {
        final k = 4 * appState.remoteScroll * (appState.remoteInvert ? -1 : 1);
        _sy -= d.dy * k;
        _sx += d.dx * k;
      }
    } else {
      // aceleración: lento = preciso, rápido = cruza la pantalla
      final v = d.distance;
      final accel = v < 2 ? 0.7 : (1 + ((v - 2) / 10).clamp(0.0, 2.2));
      final f = appState.remoteSpeed * accel;
      _mx += d.dx * f;
      _my += d.dy * f;
    }
  }

  void _pointerUp(PointerEvent e) {
    _pointers.remove(e.pointer);
    if (_pointers.isNotEmpty) return;
    _holdTimer?.cancel();
    if (_holdDrag) {
      _holdDrag = false;
      _setDrag(false); // al levantar el dedo se suelta lo agarrado
      return;
    }
    if (e is PointerCancelEvent) return;
    final quick = DateTime.now().difference(_downTime) < const Duration(milliseconds: 280);
    if (quick && _moved < 12 && (e.position - _downAt).distance < 20) {
      if (_dragging) {
        _setDrag(false); // con "Arrastrar" fijo, un toque suelta
      } else {
        _click(_maxPointers >= 2 ? 'r' : 'l'); // toque = clic; con dos dedos = clic derecho
      }
    }
  }

  Widget _mouseTab() => Column(children: [
        Expanded(
          child: Row(children: [
            Expanded(
              child: Listener(
                onPointerDown: _pointerDown,
                onPointerMove: _pointerMove,
                onPointerUp: _pointerUp,
                onPointerCancel: _pointerUp,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  margin: const EdgeInsets.fromLTRB(12, 12, 6, 6),
                  decoration: BoxDecoration(
                    color: kCard,
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(
                      color: _dragging ? const Color(0xFF22D3EE) : kMuted.withValues(alpha: 0.25),
                      width: _dragging ? 3 : 1,
                    ),
                  ),
                  child: Center(
                    child: Text(
                        _dragging
                            ? 'Agarrado: mové el dedo para arrastrar\nLevantá el dedo (o tocá) para soltar'
                            : 'Deslizá para mover · Toque = clic\nDos dedos = desplazar · Toque con dos dedos = clic derecho\nMantené quieto el dedo = agarrar y arrastrar',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: _dragging ? const Color(0xFF22D3EE) : kMuted)),
                  ),
                ),
              ),
            ),
            // Barra de desplazamiento
            GestureDetector(
              onVerticalDragUpdate: (d) => _sy -= d.delta.dy * 5 * appState.remoteScroll * (appState.remoteInvert ? -1 : 1),
              child: Container(
                width: 54,
                margin: const EdgeInsets.fromLTRB(0, 12, 12, 6),
                decoration: BoxDecoration(color: kCard, borderRadius: BorderRadius.circular(24)),
                child: Column(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                  const Padding(padding: EdgeInsets.all(10), child: Icon(Icons.keyboard_arrow_up_rounded)),
                  Icon(Icons.unfold_more_rounded, color: kMuted),
                  const Padding(padding: EdgeInsets.all(10), child: Icon(Icons.keyboard_arrow_down_rounded)),
                ]),
              ),
            ),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 14),
          child: Row(children: [
            Expanded(child: _bigButton('Clic', Icons.touch_app_rounded, () => _click('l'))),
            const SizedBox(width: 8),
            Expanded(
              child: _bigButton(_dragging ? 'Soltar' : 'Arrastrar', Icons.pan_tool_rounded, () => _setDrag(!_dragging),
                  active: _dragging),
            ),
            const SizedBox(width: 8),
            Expanded(child: _bigButton('Derecho', Icons.more_horiz_rounded, () => _click('r'))),
          ]),
        ),
      ]);

  Future<void> _settings() => showModalBottomSheet<void>(
        context: context,
        backgroundColor: kCard,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, set) => Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Ajustes del touchpad', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              const SizedBox(height: 12),
              Text('Velocidad del puntero', style: TextStyle(color: kMuted)),
              Slider(
                value: appState.remoteSpeed,
                min: 0.5,
                max: 4,
                divisions: 14,
                label: appState.remoteSpeed.toStringAsFixed(1),
                onChanged: (v) => set(() => appState.setRemoteTouchpad(speed: v)),
              ),
              Text('Velocidad del desplazamiento', style: TextStyle(color: kMuted)),
              Slider(
                value: appState.remoteScroll,
                min: 0.3,
                max: 3,
                divisions: 9,
                label: appState.remoteScroll.toStringAsFixed(1),
                onChanged: (v) => set(() => appState.setRemoteTouchpad(scroll: v)),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Invertir desplazamiento'),
                subtitle: Text('Como en los celulares: la página sigue al dedo', style: TextStyle(color: kMuted)),
                value: appState.remoteInvert,
                onChanged: (v) => set(() => appState.setRemoteTouchpad(invert: v)),
              ),
            ]),
          ),
        ),
      );

  Widget _bigButton(String label, IconData icon, VoidCallback onTap, {bool active = false}) => SizedBox(
        height: 64,
        child: FilledButton.tonalIcon(
          style: FilledButton.styleFrom(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            padding: const EdgeInsets.symmetric(horizontal: 8),
            backgroundColor: active ? const Color(0xFF22D3EE) : null,
            foregroundColor: active ? Colors.black : null,
          ),
          onPressed: onTap,
          icon: Icon(icon, size: 26),
          label: FittedBox(child: Text(label, style: const TextStyle(fontSize: 16))),
        ),
      );

  // ---------------- Teclado ----------------
  final _text = TextEditingController();
  String _prev = '';

  void _onTyped(String v) {
    if (v.startsWith(_prev)) {
      final add = v.substring(_prev.length);
      if (add.isNotEmpty) _send({'t': 'txt', 's': add});
    } else if (_prev.startsWith(v)) {
      for (var i = 0; i < _prev.length - v.length; i++) {
        _send({'t': 'k', 'k': 'back'});
      }
    } else {
      // el corrector cambió una palabra: borrar la diferencia y escribir lo nuevo
      var common = 0;
      while (common < v.length && common < _prev.length && v[common] == _prev[common]) {
        common++;
      }
      for (var i = 0; i < _prev.length - common; i++) {
        _send({'t': 'k', 'k': 'back'});
      }
      _send({'t': 'txt', 's': v.substring(common)});
    }
    _prev = v;
    if (v.length > 300) {
      _text.clear();
      _prev = '';
    }
  }

  Widget _keyboardTab() => ListView(padding: const EdgeInsets.all(16), children: [
        TextField(
          controller: _text,
          autofocus: true,
          minLines: 2,
          maxLines: 4,
          textInputAction: TextInputAction.send,
          decoration: const InputDecoration(
            hintText: 'Lo que escribas aparece en la PC',
            border: OutlineInputBorder(),
          ),
          onChanged: _onTyped,
          onSubmitted: (_) {
            _key('enter');
            _text.clear();
            _prev = '';
          },
        ),
        const SizedBox(height: 16),
        Wrap(spacing: 10, runSpacing: 10, children: [
          for (final (label, k) in [
            ('Enter', 'enter'),
            ('⌫ Borrar', 'back'),
            ('Supr', 'del'),
            ('Tab', 'tab'),
            ('Esc', 'esc'),
            ('←', 'left'),
            ('→', 'right'),
            ('↑', 'up'),
            ('↓', 'down'),
            ('Inicio', 'home'),
            ('Fin', 'end'),
            ('Copiar', 'ctrl+c'),
            ('Pegar', 'ctrl+v'),
            ('Deshacer', 'ctrl+z'),
            ('Todo', 'ctrl+a'),
            ('Cambiar ventana', 'alt+tab'),
            ('Escritorio', 'win+d'),
            ('Menú inicio', 'win'),
          ])
            ActionChip(
              label: Padding(padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4), child: Text(label)),
              onPressed: () => _key(k),
            ),
        ]),
      ]);

  // ---------------- Ver la pantalla de la PC ----------------
  final _zoom = TransformationController();
  Size _imgSize = Size.zero;

  void _tapAt(Offset local, String? button) {
    if (_imgSize.isEmpty) return;
    HapticFeedback.lightImpact();
    _send({'t': 'at', 'x': local.dx / _imgSize.width, 'y': local.dy / _imgSize.height, 'b': button});
  }

  Widget _screenTab() {
    if (!widget.peer.has('screen')) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Text('Para ver la pantalla, actualizá WiFiDrop en ${widget.peer.name} (versión 2.6.0 o más nueva).',
              textAlign: TextAlign.center, style: const TextStyle(fontSize: 16)),
        ),
      );
    }
    final f = _frame;
    if (f == null) {
      return Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const CircularProgressIndicator(),
          const SizedBox(height: 16),
          Text('Trayendo la pantalla de ${widget.peer.name}…', style: TextStyle(color: kMuted)),
        ]),
      );
    }
    return Column(children: [
      Expanded(
        child: RotatedBox(
          // acostada aprovecha mejor el celular
          quarterTurns: MediaQuery.of(context).orientation == Orientation.portrait ? 1 : 0,
          child: _screenView(f),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 2, 12, 6),
        child: Row(children: [
          Expanded(
            child: Text('Tocá = clic ahí · Mantené = clic derecho · Pellizcá = zoom  (${_fps.toStringAsFixed(1)} img/s)',
                style: TextStyle(color: kMuted, fontSize: 12)),
          ),
          FilledButton.icon(
            onPressed: () => _setFull(true),
            icon: const Icon(Icons.fullscreen_rounded),
            label: const Text('Pantalla completa'),
          ),
        ]),
      ),
    ]);
  }

  Widget _screenView(Uint8List f) => InteractiveViewer(
        transformationController: _zoom,
        maxScale: 5,
        child: Center(
          child: GestureDetector(
            onTapUp: (d) => _tapAt(d.localPosition, 'l'),
            onLongPressStart: (d) => _tapAt(d.localPosition, 'r'),
            child: _SizeReporter(
              onSize: (s) => _imgSize = s,
              child: Image.memory(f, gaplessPlayback: true, fit: BoxFit.contain),
            ),
          ),
        ),
      );

  // ---------------- Pantalla completa ----------------
  bool _full = false;

  Future<void> _setFull(bool on) async {
    setState(() => _full = on);
    _zoom.value = Matrix4.identity();
    if (on) {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
      await SystemChrome.setPreferredOrientations([DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
    } else {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      await SystemChrome.setPreferredOrientations([]);
    }
  }

  Widget _fullScreen() {
    final f = _frame;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(children: [
        Positioned.fill(child: f == null ? const Center(child: CircularProgressIndicator()) : _screenView(f)),
        // botones chicos y semitransparentes para no tapar la pantalla
        Positioned(
          top: 8,
          right: 8,
          child: Row(children: [
            _floatBtn(Icons.keyboard_rounded, 'Teclado', () async {
              await _setFull(false);
              _tabs.index = 1;
            }),
            const SizedBox(width: 8),
            _floatBtn(Icons.fullscreen_exit_rounded, 'Salir', () => _setFull(false)),
          ]),
        ),
      ]),
    );
  }

  Widget _floatBtn(IconData icon, String tip, VoidCallback onTap) => Material(
        color: Colors.black.withValues(alpha: 0.45),
        shape: const CircleBorder(),
        child: IconButton(tooltip: tip, onPressed: onTap, icon: Icon(icon, color: Colors.white70)),
      );

  // ---------------- Presentaciones y multimedia ----------------
  Widget _controlsTab() => ListView(padding: const EdgeInsets.all(16), children: [
        Text('Presentación', style: TextStyle(color: kMuted, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(child: _pad(Icons.arrow_back_ios_new_rounded, 'Anterior', () => _key('left'), tall: true)),
          const SizedBox(width: 12),
          Expanded(child: _pad(Icons.arrow_forward_ios_rounded, 'Siguiente', () => _key('right'), tall: true)),
        ]),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(child: _pad(Icons.play_arrow_rounded, 'Empezar (F5)', () => _key('f5'))),
          const SizedBox(width: 12),
          Expanded(child: _pad(Icons.stop_rounded, 'Salir (Esc)', () => _key('esc'))),
          const SizedBox(width: 12),
          Expanded(child: _pad(Icons.fullscreen_rounded, 'Pantalla completa', () => _key('f11'))),
        ]),
        const SizedBox(height: 24),
        Text('Multimedia', style: TextStyle(color: kMuted, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(child: _pad(Icons.skip_previous_rounded, 'Anterior', () => _key('prev'))),
          const SizedBox(width: 12),
          Expanded(child: _pad(Icons.play_circle_rounded, 'Play / Pausa', () => _key('play'))),
          const SizedBox(width: 12),
          Expanded(child: _pad(Icons.skip_next_rounded, 'Siguiente', () => _key('next'))),
        ]),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(child: _pad(Icons.volume_down_rounded, 'Bajar', () => _key('voldown'))),
          const SizedBox(width: 12),
          Expanded(child: _pad(Icons.volume_off_rounded, 'Silencio', () => _key('mute'))),
          const SizedBox(width: 12),
          Expanded(child: _pad(Icons.volume_up_rounded, 'Subir', () => _key('volup'))),
        ]),
      ]);

  Widget _pad(IconData icon, String label, VoidCallback onTap, {bool tall = false}) => Material(
        color: kCard,
        borderRadius: BorderRadius.circular(22),
        child: InkWell(
          borderRadius: BorderRadius.circular(22),
          onTap: onTap,
          child: SizedBox(
            height: tall ? 150 : 96,
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              GradientIcon(icon, size: tall ? 56 : 36),
              const SizedBox(height: 6),
              Text(label, textAlign: TextAlign.center, style: const TextStyle(fontSize: 13)),
            ]),
          ),
        ),
      );
}

/// Informa el tamaño en pantalla de la imagen (para convertir un toque en una posición de la PC).
class _SizeReporter extends SingleChildRenderObjectWidget {
  final void Function(Size) onSize;
  const _SizeReporter({required this.onSize, super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderSizeReporter(onSize);

  @override
  void updateRenderObject(BuildContext context, _RenderSizeReporter r) => r.onSize = onSize;
}

class _RenderSizeReporter extends RenderProxyBox {
  void Function(Size) onSize;
  _RenderSizeReporter(this.onSize);

  @override
  void performLayout() {
    super.performLayout();
    onSize(size);
  }
}
