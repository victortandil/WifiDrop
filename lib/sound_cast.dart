import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'main.dart';
import 'state.dart';
import 'widgets.dart';

/// Compartir lo que suena: el celular captura el sonido de las otras apps (las que lo permiten),
/// lo sirve como una radio por la red, y el otro equipo lo escucha.
class SoundCast {
  static const _ch = MethodChannel('wifidrop/net');
  static final ValueNotifier<int> changed = ValueNotifier(0);

  // ---------------- el que comparte ----------------
  static bool casting = false, _starting = false;
  static String _token = '';
  static final Set<HttpResponse> _listeners = {};
  static final Set<String> targets = {};
  static String source = '';
  static Timer? _nowTimer;
  static Completer<String?>? _started;

  static int get listeners => _listeners.length;

  /// Empieza a compartir con [p] (o lo suma si ya se estaba compartiendo). Devuelve el motivo si no se pudo.
  static Future<String?> start(Peer p) async {
    if (!Platform.isAndroid) return 'Desde la PC, el sonido se comparte dentro de una llamada (botón «Sonido de la PC»).';
    if (!casting) {
      if (_starting) return null;
      _starting = true;
      try {
        final r = await _ch.invokeMethod<String>('soundStart');
        if (r == 'old') return 'Hace falta Android 10 o más nuevo para compartir el sonido.';
        if (r == 'mic') return 'Android pide el permiso de grabar audio para copiar el sonido. Aceptalo y volvé a tocar «Compartir sonido».';
        if (r == 'denied') return 'No diste permiso para capturar.';
        if (r != 'ok') return 'No se pudo empezar a compartir el sonido.';
        // esperar a que el servicio confirme que está capturando
        final c = _started = Completer<String?>();
        final err = await c.future.timeout(const Duration(seconds: 8), onTimeout: () => 'El teléfono no empezó a capturar el sonido.');
        if (err != null) return err;
      } catch (_) {
        return 'No se pudo empezar a compartir el sonido.';
      } finally {
        _starting = false;
      }
    }
    targets.add(p.id);
    await _tell(p, true);
    changed.value++;
    return null;
  }

  static Future<void> stop() async {
    if (Platform.isAndroid) await _ch.invokeMethod('soundStop').catchError((_) => null);
    _ended();
  }

  static void _ended() {
    final was = casting;
    casting = false;
    _nowTimer?.cancel();
    for (final id in targets) {
      final p = appState.peers[id];
      if (p != null && was) unawaited(_tell(p, false));
    }
    targets.clear();
    for (final r in [..._listeners]) {
      r.close().catchError((_) => null);
    }
    _listeners.clear();
    changed.value++;
  }

  static Future<void> _tell(Peer p, bool on) =>
      client.sendCast(p, {'on': on, if (on) 'token': _token, if (on) 'src': source}).then((_) {}).catchError((_) {});

  /// Avisos del teléfono (por el canal nativo).
  static void onNative(String method, Object? args) {
    switch (method) {
      case 'soundStarted':
        casting = true;
        final r = Random.secure();
        _token = base64Url.encode(List.generate(18, (_) => r.nextInt(256)));
        _refreshSource();
        _nowTimer?.cancel();
        _nowTimer = Timer.periodic(const Duration(seconds: 6), (_) => _refreshSource());
        _started?.complete(null);
        _started = null;
        changed.value++;
      case 'soundStopped':
        if (_started != null && !_started!.isCompleted) _started!.complete(args is String ? args : 'El teléfono no dejó capturar el sonido.');
        _started = null;
        _ended();
      case 'soundData':
        if (args is! Uint8List) return;
        for (final r in [..._listeners]) {
          try {
            r.add(args);
          } catch (_) {
            _listeners.remove(r);
          }
        }
    }
  }

  /// De qué app sale el sonido y qué tema es (si el teléfono lo deja saber).
  static Future<void> _refreshSource() async {
    try {
      final m = await _ch.invokeMethod<Map>('soundNow');
      final app = '${m?['app'] ?? ''}', title = '${m?['title'] ?? ''}', artist = '${m?['artist'] ?? ''}';
      final s = [if (app.isNotEmpty) app, if (title.isNotEmpty) [title, if (artist.isNotEmpty) artist].join(' · ')].join(' — ');
      if (s == source) return;
      source = s;
      changed.value++;
      for (final id in targets) {
        final p = appState.peers[id];
        if (p != null) unawaited(_tell(p, true));
      }
    } catch (_) {}
  }

  /// El servidor: alguien pide escuchar (con la clave de esta transmisión).
  static Future<bool> serve(HttpRequest req) async {
    if (!casting || _token.isEmpty || req.uri.queryParameters['t'] != _token) return false;
    final res = req.response;
    res.bufferOutput = false;
    res.headers
      ..contentType = ContentType('audio', 'aac')
      ..set('Cache-Control', 'no-cache, no-store')
      ..set('icy-name', 'WiFiDrop');
    _listeners.add(res);
    changed.value++;
    unawaited(res.done.catchError((_) => res).whenComplete(() {
      _listeners.remove(res);
      changed.value++;
    }));
    return true;
  }

  // ---------------- el que escucha ----------------
  /// Quién me está ofreciendo su sonido: id → (clave, fuente).
  static final Map<String, (String, String)> offers = {};
  static final Set<String> _declined = {};
  static String? listeningTo;
  static AudioPlayer? _player;
  static String? error;

  static void onSignal(Peer from, Map<String, dynamic> m) {
    if (m['on'] == true && m['token'] is String) {
      offers[from.id] = ('${m['token']}', '${m['src'] ?? ''}');
    } else {
      offers.remove(from.id);
      _declined.remove(from.id);
      if (listeningTo == from.id) unawaited(leave());
    }
    changed.value++;
  }

  /// Ofertas todavía sin contestar.
  static List<String> get pending => [for (final id in offers.keys) if (id != listeningTo && !_declined.contains(id) && appState.peers[id] != null) id];

  static void decline(String id) {
    _declined.add(id);
    changed.value++;
  }

  static Future<void> listen(String id) async {
    final p = appState.peers[id], o = offers[id];
    if (p == null || o == null) return;
    await leave();
    error = null;
    listeningTo = id;
    changed.value++;
    try {
      final pl = _player = AudioPlayer();
      await pl.setReleaseMode(ReleaseMode.stop);
      pl.onPlayerComplete.listen((_) {
        // la transmisión se cortó
        if (listeningTo == id) unawaited(leave());
      });
      await pl.play(UrlSource('http://${p.ip}:${p.port}/api/listen?t=${Uri.encodeQueryComponent(o.$1)}', mimeType: 'audio/aac'));
    } catch (_) {
      error = 'Este equipo no pudo reproducir la transmisión';
      await leave(keepError: true);
    }
  }

  static Future<void> leave({bool keepError = false}) async {
    final pl = _player;
    _player = null;
    final was = listeningTo;
    listeningTo = null;
    if (was != null) _declined.add(was); // no volver a ofrecerla sola
    if (!keepError) error = null;
    changed.value++;
    try {
      await pl?.stop();
      await pl?.dispose();
    } catch (_) {}
  }
}

/// Cartelito flotante: la oferta de escuchar, lo que estoy escuchando, o que estoy compartiendo.
class SoundBanner extends StatelessWidget {
  const SoundBanner({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: SoundCast.changed,
      builder: (context, _) {
        final pending = SoundCast.pending;
        final hearing = SoundCast.listeningTo;
        Widget? body;
        if (pending.isNotEmpty) {
          final id = pending.first;
          final src = SoundCast.offers[id]!.$2;
          body = _card(
            icon: Icons.headphones_rounded,
            title: '🎵 ${appState.chatName(id)} comparte lo que escucha',
            subtitle: src,
            actions: [
              TextButton(onPressed: () => SoundCast.decline(id), child: const Text('No', style: TextStyle(color: Colors.white70))),
              FilledButton.icon(onPressed: () => SoundCast.listen(id), icon: const Icon(Icons.play_arrow_rounded), label: const Text('Escuchar')),
            ],
          );
        } else if (hearing != null) {
          body = _card(
            icon: Icons.graphic_eq_rounded,
            title: 'Escuchando a ${appState.chatName(hearing)}',
            subtitle: SoundCast.offers[hearing]?.$2 ?? '',
            actions: [FilledButton.tonalIcon(onPressed: () => SoundCast.leave(), icon: const Icon(Icons.stop_rounded), label: const Text('Dejar de escuchar'))],
          );
        } else if (SoundCast.casting) {
          body = _card(
            icon: Icons.cast_connected_rounded,
            title: 'Compartiendo lo que suena${SoundCast.listeners > 0 ? ' · ${SoundCast.listeners} escuchando' : ''}',
            subtitle: SoundCast.source,
            actions: [FilledButton.tonalIcon(onPressed: () => SoundCast.stop(), icon: const Icon(Icons.stop_rounded), label: const Text('Detener'))],
          );
        } else if (SoundCast.error != null) {
          body = _card(icon: Icons.error_outline_rounded, title: SoundCast.error!, subtitle: '', actions: [
            TextButton(
                onPressed: () {
                  SoundCast.error = null;
                  SoundCast.changed.value++;
                },
                child: const Text('Cerrar', style: TextStyle(color: Colors.white70))),
          ]);
        }
        if (body == null) return const SizedBox.shrink();
        return Positioned(left: 12, right: 12, bottom: MediaQuery.of(context).padding.bottom + 12, child: Center(child: body));
      },
    );
  }

  Widget _card({required IconData icon, required String title, required String subtitle, required List<Widget> actions}) => Material(
        color: Colors.transparent,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 460),
          padding: const EdgeInsets.fromLTRB(12, 8, 8, 6),
          decoration: BoxDecoration(
            color: const Color(0xF20F172A),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: kAccent.withValues(alpha: .7), width: 1.5),
            boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 14)],
          ),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Icon(icon, color: Colors.white, size: 26),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
                  if (subtitle.isNotEmpty) Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white70, fontSize: 12.5)),
                ]),
              ),
            ]),
            Row(mainAxisAlignment: MainAxisAlignment.end, children: actions),
          ]),
        ),
      );
}
