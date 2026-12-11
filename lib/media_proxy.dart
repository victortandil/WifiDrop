import 'dart:io';
import 'dart:math';

import 'main.dart';
import 'state.dart';

/// Intermediario local para reproducir archivos remotos sin descargarlos.
///
/// Los reproductores de video/audio no saben usar el canal cifrado con huella fijada ni
/// firmar los pedidos. Este servidor escucha SOLO en 127.0.0.1 (no se ve desde la red),
/// recibe los pedidos del reproductor (con "Range" para adelantar) y los reenvía cifrados.
class MediaProxy {
  static HttpServer? _srv;
  static final Map<String, (Peer, String, String)> _items = {};
  static final _rnd = Random.secure();

  /// Dirección local para reproducir [path] de la carpeta [share] de [peer].
  static Future<String> urlFor(Peer peer, String share, String path, String name) async {
    if (_srv == null) {
      _srv = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      _srv!.listen(_handle);
    }
    final token = List.generate(16, (_) => _rnd.nextInt(16).toRadixString(16)).join();
    _items[token] = (peer, share, path);
    if (_items.length > 50) _items.remove(_items.keys.first);
    return 'http://127.0.0.1:${_srv!.port}/m/$token/${Uri.encodeComponent(name)}';
  }

  static Future<void> _handle(HttpRequest req) async {
    try {
      final seg = req.uri.pathSegments;
      final item = seg.length >= 2 && seg[0] == 'm' ? _items[seg[1]] : null;
      if (item == null) {
        req.response.statusCode = 404;
        return await req.response.close();
      }
      final (peer, share, path) = item;
      final up = await client.openRemote(peer, share, path, range: req.headers.value('range'));
      req.response.statusCode = up.statusCode;
      for (final h in ['content-type', 'content-length', 'content-range', 'accept-ranges']) {
        final v = up.headers.value(h);
        if (v != null) req.response.headers.set(h, v);
      }
      if (req.method == 'HEAD') {
        await up.drain<void>();
        return await req.response.close();
      }
      await req.response.addStream(up);
      await req.response.close();
    } catch (_) {
      try {
        req.response.statusCode = 502;
        await req.response.close();
      } catch (_) {}
    }
  }
}
