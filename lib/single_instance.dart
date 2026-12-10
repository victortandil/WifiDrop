import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'state.dart';

/// Windows: una sola instancia de WiFiDrop.
/// Si ya hay una abierta, le pasa los archivos (clic derecho / "Enviar a") y esta se cierra.
class SingleInstance {
  // ignore: unused_field
  static ServerSocket? _lock; // se mantiene abierto mientras viva la instancia principal
  static const _lockPort = 53319;

  static Future<bool> _forward(List<String> paths) async {
    final http = HttpClient()..connectionTimeout = const Duration(milliseconds: 700);
    try {
      final req = await http.postUrl(Uri.parse('http://127.0.0.1:${AppState.httpPort}/api/local/open'));
      req.headers.contentType = ContentType.json;
      req.add(utf8.encode(jsonEncode({'paths': paths})));
      final res = await req.close().timeout(const Duration(seconds: 2));
      final body = await utf8.decoder.bind(res).join();
      return res.statusCode == 200 && body.contains('wifidrop');
    } catch (_) {
      return false;
    } finally {
      http.close(force: true);
    }
  }

  /// Devuelve true si otra instancia ya se hizo cargo (esta debe cerrarse).
  static Future<bool> handOff(List<String> paths) async {
    if (!Platform.isWindows) return false;
    if (await _forward(paths)) return true;
    try {
      // Nadie respondió: intentamos ser la instancia principal.
      _lock = await ServerSocket.bind(InternetAddress.loopbackIPv4, _lockPort);
      return false;
    } catch (_) {
      // Otra instancia está arrancando en este momento (varios archivos con clic derecho): esperarla.
      for (var i = 0; i < 40; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 250));
        if (await _forward(paths)) return true;
      }
      return false;
    }
  }
}
