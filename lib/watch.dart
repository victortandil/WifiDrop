import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'package:url_launcher/url_launcher.dart';

import 'main.dart';
import 'state.dart';

/// Ver juntos: alguien comparte un video de YouTube y se abre en una ventanita en este equipo
/// (con el reproductor oficial incrustado), que se puede pasar a pantalla completa.
class Watch {
  static final ValueNotifier<int> changed = ValueNotifier(0);

  /// Ofertas sin contestar: (de quién, id del video, segundo de arranque).
  static final List<(String, String, int)> offers = [];

  /// Lo que se está viendo: (de quién, id del video, segundo de arranque).
  static (String, String, int)? now;
  static bool full = false;

  static final _idRe = RegExp(r'^[A-Za-z0-9_-]{6,20}$');

  /// Saca el id de un enlace de YouTube que venga en un texto (null si no hay).
  static (String, int)? parse(String text) {
    for (final m in RegExp(r'https?://[^\s]+').allMatches(text)) {
      final u = Uri.tryParse(m.group(0)!);
      if (u == null) continue;
      final host = u.host.toLowerCase().replaceFirst(RegExp(r'^(www\.|m\.|music\.)'), '');
      String? id;
      if (host == 'youtu.be' && u.pathSegments.isNotEmpty) id = u.pathSegments.first;
      if (host == 'youtube.com' || host == 'youtube-nocookie.com') {
        if (u.path == '/watch') id = u.queryParameters['v'];
        if (u.pathSegments.length >= 2 && const {'shorts', 'live', 'embed', 'v'}.contains(u.pathSegments.first)) id = u.pathSegments[1];
      }
      if (id == null || !_idRe.hasMatch(id)) continue;
      final t = (u.queryParameters['t'] ?? u.queryParameters['start'] ?? '').replaceAll(RegExp(r'[^0-9]'), '');
      return (id, int.tryParse(t) ?? 0);
    }
    return null;
  }

  static bool validId(String id) => _idRe.hasMatch(id);

  /// La página (la sirve esta misma app) con el reproductor incrustado ocupando todo.
  static String page(String id, int start) => '<!doctype html><html><head><meta name="viewport" content="width=device-width,initial-scale=1">'
      '<style>html,body{margin:0;height:100%;background:#000;overflow:hidden}iframe{position:fixed;top:0;left:0;width:100%;height:100%;border:0}</style></head><body>'
      '<iframe src="https://www.youtube.com/embed/$id?autoplay=1&playsinline=1&rel=0${start > 0 ? '&start=$start' : ''}" '
      'allow="autoplay; encrypted-media; fullscreen; picture-in-picture" allowfullscreen referrerpolicy="strict-origin-when-cross-origin"></iframe></body></html>';

  static void onSignal(Peer from, Map<String, dynamic> m) {
    final id = '${m['v'] ?? ''}';
    if (!validId(id)) return;
    offers.removeWhere((o) => o.$1 == from.id);
    offers.add((from.id, id, (m['t'] as num?)?.toInt() ?? 0));
    changed.value++;
  }

  /// Aviso corto después de abrirlo en una ventana aparte (PC).
  static String? notice;

  static void accept((String, String, int) o) {
    offers.remove(o);
    if (Platform.isWindows) {
      // En la PC se abre en una ventanita propia del navegador del sistema: ahí el video se ve bien
      // y tiene su propio botón de pantalla completa.
      _openWindow(o.$2, o.$3);
      changed.value++;
      return;
    }
    now = o;
    full = false;
    changed.value++;
  }

  static Future<void> _openWindow(String id, int start) async {
    // sin «&» en la dirección: la consola de Windows lo tomaría como otro comando
    final page = 'http://127.0.0.1:${appState.me.port}/api/watchpage?v=$id~$start';
    try {
      // Edge en modo «aplicación»: una ventana chica, sin pestañas ni barra de direcciones
      await Process.start('cmd', ['/c', 'start', '', 'msedge', '--app=$page', '--window-size=640,400', '--autoplay-policy=no-user-gesture-required'], mode: ProcessStartMode.detached);
      notice = 'El video se abrió en una ventana aparte. Para pantalla completa, usá el botón del reproductor.';
    } catch (_) {
      // sin Edge: el navegador que haya, en YouTube directamente
      final ok = await launchUrl(Uri.parse('https://www.youtube.com/watch?v=$id${start > 0 ? '&t=${start}s' : ''}'), mode: LaunchMode.externalApplication).catchError((_) => false);
      notice = ok ? 'El video se abrió en el navegador.' : 'No se pudo abrir el video en esta PC.';
    }
    changed.value++;
    Future.delayed(const Duration(seconds: 6), () {
      notice = null;
      changed.value++;
    });
  }

  static void decline((String, String, int) o) {
    offers.remove(o);
    changed.value++;
  }

  static void close() {
    now = null;
    if (full) _leaveFull();
    full = false;
    changed.value++;
  }

  static void toggleFull() {
    full = !full;
    if (full) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    } else {
      _leaveFull();
    }
    changed.value++;
  }

  static void _leaveFull() => SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
}

/// La ventanita flotante del video (y el cartel de la oferta).
class WatchWindow extends StatefulWidget {
  const WatchWindow({super.key});
  @override
  State<WatchWindow> createState() => _WatchWindowState();
}

class _WatchWindowState extends State<WatchWindow> {
  Offset? _pos;
  String? _loaded; // id del video cargado
  WebViewController? _android;
  String? _error;

  @override
  void initState() {
    super.initState();
    Watch.changed.addListener(_sync);
  }

  @override
  void dispose() {
    Watch.changed.removeListener(_sync);
    super.dispose();
  }

  Future<void> _sync() async {
    final n = Watch.now;
    if (n == null) {
      // se cerró: cortar el video
      if (_loaded != null) {
        _loaded = null;
        try {
          await _android?.loadHtmlString('<html><body style="background:#000"></body></html>');
        } catch (_) {}
      }
      if (mounted) setState(() {});
      return;
    }
    final key = '${n.$2}@${n.$3}';
    if (_loaded != key) {
      _loaded = key;
      _error = null;
      final url = 'http://127.0.0.1:${appState.me.port}/api/watchpage?v=${n.$2}&t=${n.$3}';
      try {
        if (Platform.isAndroid) {
          final c = _android ??= WebViewController()
            ..setJavaScriptMode(JavaScriptMode.unrestricted)
            ..setBackgroundColor(Colors.black);
          final p = c.platform;
          if (p is AndroidWebViewController) await p.setMediaPlaybackRequiresUserGesture(false);
          await c.loadRequest(Uri.parse(url));
        } else {
          _error = 'En este equipo no se puede mostrar el video';
        }
      } catch (_) {
        _error = 'No se pudo abrir el reproductor';
      }
    }
    if (mounted) setState(() {});
  }

  Widget _player() {
    if (_error != null) {
      return Center(child: Padding(padding: const EdgeInsets.all(12), child: Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70))));
    }
    if (Platform.isAndroid && _android != null) return WebViewWidget(controller: _android!);
    return const Center(child: CircularProgressIndicator());
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size, pad = MediaQuery.of(context).padding;
    final n = Watch.now;
    final offer = Watch.offers.firstOrNull;
    return Stack(children: [
      if (offer != null && appState.peers[offer.$1] != null)
        Positioned(
          left: 12,
          right: 12,
          bottom: pad.bottom + 12,
          child: Center(
            child: Material(
              color: Colors.transparent,
              child: Container(
                constraints: const BoxConstraints(maxWidth: 460),
                padding: const EdgeInsets.fromLTRB(12, 8, 8, 6),
                decoration: BoxDecoration(
                  color: const Color(0xF20F172A),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: const Color(0xFFEF4444), width: 1.5),
                  boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 14)],
                ),
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [
                    const Icon(Icons.smart_display_rounded, color: Color(0xFFEF4444), size: 30),
                    const SizedBox(width: 10),
                    Expanded(child: Text('${appState.chatName(offer.$1)} te comparte un video de YouTube', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800))),
                  ]),
                  Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                    TextButton(onPressed: () => Watch.decline(offer), child: const Text('No', style: TextStyle(color: Colors.white70))),
                    FilledButton.icon(onPressed: () => Watch.accept(offer), icon: const Icon(Icons.play_arrow_rounded), label: const Text('Ver')),
                  ]),
                ]),
              ),
            ),
          ),
        ),
      if (Watch.notice != null)
        Positioned(
          left: 12,
          right: 12,
          bottom: pad.bottom + 12,
          child: Center(
            child: Material(
              color: const Color(0xF20F172A),
              borderRadius: BorderRadius.circular(14),
              child: Padding(padding: const EdgeInsets.all(12), child: Text(Watch.notice!, style: const TextStyle(color: Colors.white))),
            ),
          ),
        ),
      if (n != null)
        () {
          // ventanita 16:9 que se arrastra; en pantalla completa ocupa todo
          final w = Watch.full ? size.width : (size.width * .62).clamp(240.0, 440.0);
          final h = Watch.full ? size.height : w * 9 / 16 + 36;
          final pos = _pos ?? Offset(size.width - w - 10, pad.top + 70);
          final left = Watch.full ? 0.0 : pos.dx.clamp(0.0, size.width - w), top = Watch.full ? 0.0 : pos.dy.clamp(pad.top, size.height - h - pad.bottom);
          return Positioned(
            left: left,
            top: top,
            width: w,
            height: h,
            child: Material(
              color: Colors.black,
              elevation: 12,
              borderRadius: BorderRadius.circular(Watch.full ? 0 : 14),
              clipBehavior: Clip.antiAlias,
              child: Column(children: [
                // barra para arrastrar, agrandar y cerrar
                GestureDetector(
                  onPanUpdate: Watch.full ? null : (d) => setState(() => _pos = Offset(left, top) + d.delta),
                  child: Container(
                    height: 36,
                    color: const Color(0xFF111827),
                    padding: EdgeInsets.only(left: 10, top: Watch.full ? 0 : 0),
                    child: Row(children: [
                      const Icon(Icons.smart_display_rounded, color: Color(0xFFEF4444), size: 18),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text('De ${appState.chatName(n.$1)}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w700)),
                      ),
                      InkWell(onTap: Watch.toggleFull, child: Padding(padding: const EdgeInsets.all(6), child: Icon(Watch.full ? Icons.fullscreen_exit_rounded : Icons.fullscreen_rounded, color: Colors.white, size: 22))),
                      InkWell(onTap: Watch.close, child: const Padding(padding: EdgeInsets.all(6), child: Icon(Icons.close_rounded, color: Colors.white, size: 22))),
                    ]),
                  ),
                ),
                Expanded(child: ColoredBox(color: Colors.black, child: _player())),
              ]),
            ),
          );
        }(),
    ]);
  }
}
