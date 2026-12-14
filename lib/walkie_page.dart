import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:record/record.dart';

import 'main.dart';
import 'state.dart';
import 'widgets.dart';

/// Walkie-talkie: mantener apretado y hablar; se escucha al instante en el otro equipo.
class WalkiePage extends StatefulWidget {
  final Peer peer;
  const WalkiePage({super.key, required this.peer});

  @override
  State<WalkiePage> createState() => _WalkiePageState();
}

class _WalkiePageState extends State<WalkiePage> {
  static const _rate = 16000;
  WebSocket? _ws;
  bool _connecting = true;
  String? _error;
  bool _talking = false;
  bool _otherTalking = false;
  double _level = 0;
  final _rec = AudioRecorder();
  StreamSubscription<Uint8List>? _mic;
  StreamSubscription<(Peer, bool)>? _incoming;

  @override
  void initState() {
    super.initState();
    keepScreenOn(true);
    _connect();
    _incoming = appState.talkEvents.listen((e) {
      if (e.$1.id == widget.peer.id && mounted) setState(() => _otherTalking = e.$2);
    });
  }

  Future<void> _connect() async {
    setState(() {
      _connecting = true;
      _error = null;
    });
    final ws = await client.talk(widget.peer);
    if (!mounted) {
      await ws?.close();
      return;
    }
    setState(() {
      _ws = ws;
      _connecting = false;
      _error = ws == null ? 'No se pudo conectar con ${widget.peer.name}. Tienen que estar emparejados y con la app abierta.' : null;
    });
    ws?.listen((_) {}, onDone: () {
      if (mounted && _ws == ws) setState(() => _error = 'Se cortó la conexión con ${widget.peer.name}');
      _stop();
    });
  }

  Future<void> _start() async {
    if (_talking || _ws == null) return;
    if (!await _rec.hasPermission()) {
      if (mounted) setState(() => _error = 'Hace falta permiso para usar el micrófono');
      return;
    }
    HapticFeedback.mediumImpact();
    setState(() => _talking = true);
    _ws!.add(jsonEncode({'t': 'start', 'rate': _rate}));
    try {
      final stream = await _rec.startStream(const RecordConfig(
        encoder: AudioEncoder.pcm16bits,
        sampleRate: _rate,
        numChannels: 1,
        echoCancel: true,
        noiseSuppress: true,
      ));
      _mic = stream.listen((chunk) {
        try {
          _ws?.add(chunk);
        } catch (_) {}
        _meter(chunk);
      });
    } catch (e) {
      if (mounted) setState(() {
        _talking = false;
        _error = 'No se pudo usar el micrófono';
      });
      _ws?.add(jsonEncode({'t': 'stop'}));
    }
  }

  void _meter(Uint8List pcm) {
    final b = ByteData.sublistView(pcm);
    var sum = 0.0;
    final n = pcm.length ~/ 2;
    for (var i = 0; i < n; i += 4) {
      final v = b.getInt16(i * 2, Endian.little) / 32768;
      sum += v * v;
    }
    final rms = n == 0 ? 0.0 : sqrt(sum / (n / 4));
    if (mounted) setState(() => _level = (rms * 4).clamp(0, 1));
  }

  Future<void> _stop() async {
    if (!_talking) return;
    _talking = false;
    await _mic?.cancel();
    _mic = null;
    try {
      await _rec.stop();
    } catch (_) {}
    try {
      _ws?.add(jsonEncode({'t': 'stop'}));
    } catch (_) {}
    if (mounted) setState(() => _level = 0);
  }

  @override
  void dispose() {
    keepScreenOn(false);
    _stop();
    _incoming?.cancel();
    _ws?.close();
    _rec.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('Hablar con ${widget.peer.name}')),
      body: Center(
        child: _connecting
            ? const CircularProgressIndicator()
            : Column(mainAxisSize: MainAxisSize.min, children: [
                if (_error != null) ...[
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 28),
                    child: Text(_error!, textAlign: TextAlign.center, style: TextStyle(color: kDanger, fontSize: 16)),
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(onPressed: _connect, icon: const Icon(Icons.refresh_rounded), label: const Text('Reintentar')),
                  const SizedBox(height: 30),
                ],
                AnimatedOpacity(
                  duration: const Duration(milliseconds: 200),
                  opacity: _otherTalking ? 1 : 0,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 24),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      const GradientIcon(Icons.volume_up_rounded, size: 30),
                      const SizedBox(width: 10),
                      Text('${widget.peer.name} está hablando…', style: const TextStyle(fontSize: 18)),
                    ]),
                  ),
                ),
                Listener(
                  onPointerDown: (_) => _start(),
                  onPointerUp: (_) => _stop(),
                  onPointerCancel: (_) => _stop(),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 90),
                    width: 210 + _level * 50,
                    height: 210 + _level * 50,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: _ws == null ? null : kGradient,
                      color: _ws == null ? kCard : null,
                      boxShadow: _talking
                          ? [BoxShadow(color: const Color(0xFF22D3EE).withValues(alpha: .6), blurRadius: 30 + _level * 40)]
                          : null,
                    ),
                    child: Icon(_talking ? Icons.mic_rounded : Icons.mic_none_rounded, size: 96, color: Colors.white),
                  ),
                ),
                const SizedBox(height: 26),
                Text(_talking ? 'Hablando… soltá para terminar' : 'Mantené apretado para hablar',
                    style: TextStyle(fontSize: 18, color: _talking ? kText : kMuted)),
              ]),
      ),
    );
  }
}
