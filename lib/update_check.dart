import 'dart:convert';
import 'dart:io';

import 'state.dart';
import 'version.dart';

/// Consulta en GitHub si hay una versión más nueva de WiFiDrop (si hay internet).
class UpdateCheck {
  static const _api = 'https://api.github.com/repos/victortandil/WifiDrop/releases/tags/ultima';

  static Future<void> run(AppState state) async {
    final http = HttpClient()..connectionTimeout = const Duration(seconds: 6);
    try {
      final req = await http.getUrl(Uri.parse(_api));
      req.headers
        ..set('User-Agent', 'WiFiDrop/$appVersion')
        ..set('Accept', 'application/vnd.github+json');
      final res = await req.close().timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) return;
      final j = jsonDecode(await utf8.decoder.bind(res).join()) as Map<String, dynamic>;
      final m = RegExp(r'(\d+\.\d+\.\d+)').firstMatch('${j['name']}');
      if (m == null) return;
      final latest = m.group(1)!;
      if (compareVersions(latest, appVersion) > 0) state.setLatest(latest, '${j['html_url']}');
    } catch (_) {
      // sin internet o GitHub no responde: no pasa nada
    } finally {
      http.close(force: true);
    }
  }
}
