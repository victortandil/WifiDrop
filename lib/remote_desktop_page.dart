import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:window_manager/window_manager.dart';

import 'main.dart';
import 'state.dart';
import 'widgets.dart';

/// Escritorio remoto entre PCs: se ve la pantalla de la otra PC y el mouse y el teclado
/// de esta la manejan como si estuvieras sentado ahí.
class RemoteDesktopPage extends StatefulWidget {
  final Peer peer;
  const RemoteDesktopPage({super.key, required this.peer});

  @override
  State<RemoteDesktopPage> createState() => _RemoteDesktopPageState();
}

class _RemoteDesktopPageState extends State<RemoteDesktopPage> {
  WebSocket? _ws;
  String? _error;
  bool _connecting = true;
  Uint8List? _frame;
  bool _high = false; // calidad alta: más nítido, menos fluido
  bool _full = false;
  int _frames = 0;
  double _fps = 0;
  DateTime _since = DateTime.now();
  Size _imgSize = Size.zero;
  Offset? _pending; // última posición del mouse a mandar
  Offset? _sent;
  Timer? _moveTimer;
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _connect();
    // el mouse se manda ~30 veces por segundo como mucho
    _moveTimer = Timer.periodic(const Duration(milliseconds: 33), (_) {
      final p = _pending;
      if (p != null && p != _sent) {
        _sent = p;
        _send({'t': 'at', 'x': p.dx, 'y': p.dy});
      }
    });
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
    ws?.listen((d) {
      if (d is List<int>) {
        _frames++;
        final s = DateTime.now().difference(_since).inMilliseconds / 1000;
        if (s >= 2) {
          _fps = _frames / s;
          _frames = 0;
          _since = DateTime.now();
        }
        if (mounted) setState(() => _frame = d is Uint8List ? d : Uint8List.fromList(d));
        _ask(); // pedir la siguiente apenas llega una
      }
    }, onDone: () {
      if (mounted && _ws == ws) setState(() => _error = 'Se cortó la conexión con ${widget.peer.name}');
    });
    if (ws != null) {
      _ask();
      _focus.requestFocus();
    }
  }

  void _ask() => _send({'t': 'scr', 'w': _high ? 1920 : 1366, 'q': _high ? 80 : 60});

  void _send(Map<String, dynamic> m) {
    try {
      _ws?.add(jsonEncode(m));
    } catch (_) {}
  }

  /// Posición relativa (0..1) dentro de la imagen.
  Offset? _rel(Offset local) {
    if (_imgSize.isEmpty) return null;
    return Offset((local.dx / _imgSize.width).clamp(0, 1), (local.dy / _imgSize.height).clamp(0, 1));
  }

  String _button(int buttons) =>
      buttons & kSecondaryMouseButton != 0 ? 'r' : (buttons & kMiddleMouseButton != 0 ? 'm' : 'l');

  String? _held;

  void _down(PointerDownEvent e) {
    _focus.requestFocus();
    final p = _rel(e.localPosition);
    if (p == null) return;
    _pending = _sent = p;
    _send({'t': 'at', 'x': p.dx, 'y': p.dy}); // primero llevar el puntero ahí
    _held = _button(e.buttons);
    _send({'t': 'c', 'b': _held, 'd': true});
  }

  void _up(PointerUpEvent e) {
    final b = _held ?? 'l';
    _held = null;
    final p = _rel(e.localPosition);
    if (p != null) _send({'t': 'at', 'x': p.dx, 'y': p.dy});
    _send({'t': 'c', 'b': b, 'd': false});
  }

  // ---------- Teclado ----------
  static final _special = <LogicalKeyboardKey, String>{
    LogicalKeyboardKey.enter: 'enter',
    LogicalKeyboardKey.numpadEnter: 'enter',
    LogicalKeyboardKey.backspace: 'back',
    LogicalKeyboardKey.tab: 'tab',
    LogicalKeyboardKey.escape: 'esc',
    LogicalKeyboardKey.delete: 'del',
    LogicalKeyboardKey.insert: 'ins',
    LogicalKeyboardKey.arrowLeft: 'left',
    LogicalKeyboardKey.arrowRight: 'right',
    LogicalKeyboardKey.arrowUp: 'up',
    LogicalKeyboardKey.arrowDown: 'down',
    LogicalKeyboardKey.home: 'home',
    LogicalKeyboardKey.end: 'end',
    LogicalKeyboardKey.pageUp: 'pgup',
    LogicalKeyboardKey.pageDown: 'pgdn',
    LogicalKeyboardKey.space: 'space',
    LogicalKeyboardKey.f1: 'f1',
    LogicalKeyboardKey.f2: 'f2',
    LogicalKeyboardKey.f3: 'f3',
    LogicalKeyboardKey.f4: 'f4',
    LogicalKeyboardKey.f5: 'f5',
    LogicalKeyboardKey.f6: 'f6',
    LogicalKeyboardKey.f7: 'f7',
    LogicalKeyboardKey.f8: 'f8',
    LogicalKeyboardKey.f9: 'f9',
    LogicalKeyboardKey.f10: 'f10',
    LogicalKeyboardKey.f11: 'f11',
    LogicalKeyboardKey.f12: 'f12',
    LogicalKeyboardKey.contextMenu: 'apps',
    LogicalKeyboardKey.printScreen: 'prtsc',
    LogicalKeyboardKey.audioVolumeUp: 'volup',
    LogicalKeyboardKey.audioVolumeDown: 'voldown',
    LogicalKeyboardKey.audioVolumeMute: 'mute',
    LogicalKeyboardKey.mediaPlayPause: 'play',
  };

  /// Traduce una tecla a lo que entiende la otra PC: texto o combinación ("ctrl+c").
  static Map<String, dynamic>? keyMessage(LogicalKeyboardKey key, String? character,
      {bool ctrl = false, bool alt = false, bool shift = false, bool meta = false}) {
    final modifiers = {
      LogicalKeyboardKey.controlLeft, LogicalKeyboardKey.controlRight, LogicalKeyboardKey.altLeft,
      LogicalKeyboardKey.altRight, LogicalKeyboardKey.shiftLeft, LogicalKeyboardKey.shiftRight,
      LogicalKeyboardKey.metaLeft, LogicalKeyboardKey.metaRight,
    };
    if (modifiers.contains(key)) return null; // solas no hacen nada: van con la tecla que acompañan
    final printable = character != null && character.isNotEmpty && character.codeUnitAt(0) >= 32;
    // AltGr (teclados en español: @ # ~ etc.) llega como Ctrl+Alt: es texto, no un atajo
    if (ctrl && alt && !meta && printable) return {'t': 'txt', 's': character};
    final special = _special[key];
    String? base = special;
    if (base == null) {
      final label = key.keyLabel.toLowerCase();
      if (label.length == 1 && RegExp(r'[a-z0-9]').hasMatch(label)) base = label;
    }
    if (ctrl || alt || meta) {
      if (base == null) return null;
      final combo = [if (ctrl) 'ctrl', if (alt) 'alt', if (shift) 'shift', if (meta) 'win', base].join('+');
      return {'t': 'k', 'k': combo};
    }
    if (special != null && special != 'space') {
      return {'t': 'k', 'k': shift && (special == 'tab' || special.startsWith('f')) ? 'shift+$special' : special};
    }
    // texto común (incluye acentos, ñ, mayúsculas y símbolos según el teclado de esta PC)
    if (printable) return {'t': 'txt', 's': character};
    if (special == 'space') return {'t': 'txt', 's': ' '};
    return null;
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent e) {
    if (e is KeyUpEvent) return KeyEventResult.handled;
    final hw = HardwareKeyboard.instance;
    final m = keyMessage(e.logicalKey, e.character,
        ctrl: hw.isControlPressed, alt: hw.isAltPressed, shift: hw.isShiftPressed, meta: hw.isMetaPressed);
    if (m != null) _send(m);
    return KeyEventResult.handled; // que no actúe en esta PC
  }

  Future<void> _toggleFull() async {
    setState(() => _full = !_full);
    if (Platform.isWindows) await windowManager.setFullScreen(_full);
    _focus.requestFocus();
  }

  Future<void> _pasteClipboard() async {
    final t = (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '';
    if (t.isNotEmpty) _send({'t': 'txt', 's': t});
    _focus.requestFocus();
  }

  @override
  void dispose() {
    _moveTimer?.cancel();
    if (_held != null) _send({'t': 'c', 'b': _held, 'd': false});
    _ws?.close();
    _focus.dispose();
    if (_full && Platform.isWindows) windowManager.setFullScreen(false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final f = _frame;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: _full
          ? null
          : AppBar(
              backgroundColor: kCard.withValues(alpha: .9),
              title: Text('Escritorio de ${widget.peer.name}'),
              actions: [
                if (f != null)
                  Center(
                    child: Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: Text('${_fps.toStringAsFixed(1)} img/s', style: TextStyle(color: kMuted, fontSize: 12)),
                    ),
                  ),
                IconButton(
                  tooltip: 'Escribir allá lo que copié acá',
                  icon: const Icon(Icons.content_paste_go_rounded),
                  onPressed: _pasteClipboard,
                ),
                IconButton(
                  tooltip: _high ? 'Calidad normal (más fluido)' : 'Calidad alta (más nítido)',
                  icon: Icon(_high ? Icons.hd_rounded : Icons.sd_rounded),
                  onPressed: () => setState(() => _high = !_high),
                ),
                IconButton(tooltip: 'Pantalla completa (F11 en esta PC: botón)', icon: const Icon(Icons.fullscreen_rounded), onPressed: _toggleFull),
                const SizedBox(width: 6),
              ],
            ),
      body: _connecting
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70, fontSize: 16)),
                      const SizedBox(height: 16),
                      FilledButton.icon(onPressed: _connect, icon: const Icon(Icons.refresh_rounded), label: const Text('Reintentar')),
                    ]),
                  ),
                )
              : Focus(
                  focusNode: _focus,
                  autofocus: true,
                  onKeyEvent: _onKey,
                  child: Stack(fit: StackFit.expand, children: [
                    Center(
                      child: f == null
                          ? const CircularProgressIndicator()
                          : MouseRegion(
                              cursor: SystemMouseCursors.none, // se ve el puntero de la otra PC dentro de la imagen
                              child: Listener(
                                onPointerHover: (e) => _pending = _rel(e.localPosition) ?? _pending,
                                onPointerMove: (e) => _pending = _rel(e.localPosition) ?? _pending,
                                onPointerDown: _down,
                                onPointerUp: _up,
                                onPointerSignal: (e) {
                                  if (e is PointerScrollEvent) {
                                    _send({'t': 'w', 'y': (-e.scrollDelta.dy * 1.2).round(), 'x': (e.scrollDelta.dx * 1.2).round()});
                                  }
                                },
                                child: _SizeReporter(
                                  onSize: (s) => _imgSize = s,
                                  child: Image.memory(f, gaplessPlayback: true, fit: BoxFit.contain, filterQuality: FilterQuality.medium),
                                ),
                              ),
                            ),
                    ),
                    if (_full)
                      Positioned(
                        top: 6,
                        right: 6,
                        child: Opacity(
                          opacity: .55,
                          child: IconButton.filled(
                            tooltip: 'Salir de pantalla completa',
                            onPressed: _toggleFull,
                            icon: const Icon(Icons.fullscreen_exit_rounded),
                          ),
                        ),
                      ),
                  ]),
                ),
    );
  }
}

class _SizeReporter extends SingleChildRenderObjectWidget {
  final void Function(Size) onSize;
  const _SizeReporter({required this.onSize, super.child});
  @override
  RenderObject createRenderObject(BuildContext context) => _RenderSize(onSize);
  @override
  void updateRenderObject(BuildContext context, _RenderSize r) => r.onSize = onSize;
}

class _RenderSize extends RenderProxyBox {
  void Function(Size) onSize;
  _RenderSize(this.onSize);
  @override
  void performLayout() {
    super.performLayout();
    onSize(size);
  }
}

/// Para las pruebas automáticas del teclado.
class RemoteDesktopPageTest {
  static Map<String, dynamic>? key(LogicalKeyboardKey key, String? ch,
          {bool ctrl = false, bool alt = false, bool shift = false}) =>
      _RemoteDesktopPageState.keyMessage(key, ch, ctrl: ctrl, alt: alt, shift: shift);
}
