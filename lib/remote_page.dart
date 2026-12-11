import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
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

class _RemotePageState extends State<RemotePage> {
  WebSocket? _ws;
  String? _error;
  bool _connecting = true;
  double _speed = 1.8;

  // Movimiento acumulado y enviado ~60 veces por segundo
  double _mx = 0, _my = 0, _sy = 0, _sx = 0;
  Timer? _flush;

  @override
  void initState() {
    super.initState();
    _connect();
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
    ws?.done.then((_) {
      if (mounted && _ws == ws) setState(() => _error = 'Se cortó la conexión con ${widget.peer.name}');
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
    _flush?.cancel();
    _ws?.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: Text('Controlar ${widget.peer.name}'),
          bottom: const TabBar(tabs: [
            Tab(icon: Icon(Icons.mouse_rounded), text: 'Mouse'),
            Tab(icon: Icon(Icons.keyboard_rounded), text: 'Teclado'),
            Tab(icon: Icon(Icons.slideshow_rounded), text: 'Controles'),
          ]),
        ),
        body: _connecting
            ? const Center(child: CircularProgressIndicator())
            : _error != null
                ? _errorView()
                : TabBarView(
                    physics: const NeverScrollableScrollPhysics(), // el deslizamiento es del touchpad
                    children: [_mouseTab(), _keyboardTab(), _controlsTab()],
                  ),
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

  Widget _mouseTab() => Column(children: [
        Expanded(
          child: Row(children: [
            Expanded(
              child: Listener(
                onPointerDown: (e) {
                  if (_pointers.isEmpty) {
                    _downAt = e.position;
                    _downTime = DateTime.now();
                    _maxPointers = 0;
                    _moved = 0;
                  }
                  _pointers[e.pointer] = e.position;
                  if (_pointers.length > _maxPointers) _maxPointers = _pointers.length;
                },
                onPointerMove: (e) {
                  final last = _pointers[e.pointer];
                  if (last == null) return;
                  final d = e.position - last;
                  _pointers[e.pointer] = e.position;
                  _moved += d.distance;
                  if (_pointers.length >= 2) {
                    // dos dedos: desplazar (solo cuenta un dedo para no duplicar)
                    if (e.pointer == _pointers.keys.first) {
                      _sy -= d.dy * 4;
                      _sx += d.dx * 4;
                    }
                  } else {
                    // aceleración suave: más rápido el dedo, más lejos llega
                    final f = _speed * (1 + (d.distance / 12).clamp(0, 2));
                    _mx += d.dx * f;
                    _my += d.dy * f;
                  }
                },
                onPointerUp: (e) {
                  _pointers.remove(e.pointer);
                  if (_pointers.isNotEmpty) return;
                  final quick = DateTime.now().difference(_downTime) < const Duration(milliseconds: 280);
                  if (quick && _moved < 12 && (e.position - _downAt).distance < 20) {
                    _click(_maxPointers >= 2 ? 'r' : 'l'); // toque = clic; toque con dos dedos = clic derecho
                  }
                },
                onPointerCancel: (e) => _pointers.remove(e.pointer),
                child: Container(
                  margin: const EdgeInsets.fromLTRB(12, 12, 6, 6),
                  decoration: BoxDecoration(
                    color: kCard,
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: kMuted.withValues(alpha: 0.25)),
                  ),
                  child: Center(
                    child: Text('Deslizá para mover\nToque = clic · Dos dedos = desplazar\nToque con dos dedos = clic derecho',
                        textAlign: TextAlign.center, style: TextStyle(color: kMuted)),
                  ),
                ),
              ),
            ),
            // Barra de desplazamiento
            GestureDetector(
              onVerticalDragUpdate: (d) => _sy -= d.delta.dy * 5,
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
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
          child: Row(children: [
            Expanded(child: _bigButton('Clic', Icons.touch_app_rounded, () => _click('l'))),
            const SizedBox(width: 10),
            Expanded(child: _bigButton('Clic derecho', Icons.more_horiz_rounded, () => _click('r'))),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Row(children: [
            Icon(Icons.speed_rounded, color: kMuted),
            Expanded(
              child: Slider(value: _speed, min: 0.6, max: 4, onChanged: (v) => setState(() => _speed = v)),
            ),
          ]),
        ),
      ]);

  Widget _bigButton(String label, IconData icon, VoidCallback onTap) => SizedBox(
        height: 64,
        child: FilledButton.tonalIcon(
          style: FilledButton.styleFrom(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20))),
          onPressed: onTap,
          icon: Icon(icon, size: 26),
          label: Text(label, style: const TextStyle(fontSize: 16)),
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
