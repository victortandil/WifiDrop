import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import 'live_room.dart';
import 'main.dart';
import 'notifier.dart';
import 'state.dart';

/// Pedirle la ubicación a otro equipo. El otro SIEMPRE tiene que aceptar en el momento:
/// nunca se manda la ubicación sin que la persona lo vea y diga que sí.
class Locate {
  static const _ch = MethodChannel('wifidrop/net');
  static bool _asking = false;

  /// Llega un pedido: pregunta y, si acepta, busca la ubicación.
  static Future<Map<String, dynamic>> onRequest(Peer from) async {
    if (_asking) return {'error': 'busy'};
    final ctx = LiveAlerts.navKey.currentContext;
    if (ctx == null) return {'error': 'closed'};
    _asking = true;
    try {
      Notifier.showAlways('📍 ${from.name} pide tu ubicación', 'Abrí WiFiDrop para decidir si se la mandás');
      final ok = await showDialog<bool>(
        context: ctx,
        barrierDismissible: false,
        builder: (c) => AlertDialog(
          icon: const Icon(Icons.location_on_rounded, size: 40),
          title: Text('${from.name} pide tu ubicación'),
          content: const Text('Si aceptás, se le manda dónde está este equipo ahora, una sola vez.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('No')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Mandar mi ubicación')),
          ],
        ),
      ).timeout(const Duration(seconds: 45), onTimeout: () {
        LiveAlerts.navKey.currentState?.maybePop();
        return null;
      });
      if (ok != true) return {'denied': true};
      final loc = await mine();
      return loc ?? {'error': 'none'};
    } finally {
      _asking = false;
    }
  }

  /// La ubicación de este equipo: GPS o red del sistema; si no hay, aproximada por internet.
  static Future<Map<String, dynamic>?> mine() async {
    try {
      if (Platform.isAndroid) {
        final m = await _ch.invokeMethod<Map>('location').timeout(const Duration(seconds: 40));
        if (m != null && m['denied'] != true && m['lat'] is num) return Map<String, dynamic>.from(m);
      } else if (Platform.isWindows) {
        final w = await _windows();
        if (w != null) return w;
      }
    } catch (_) {}
    return _byInternet();
  }

  /// Windows: el servicio de ubicación del sistema (suele ubicar por las redes WiFi cercanas).
  static Future<Map<String, dynamic>?> _windows() async {
    const script = r"Add-Type -AssemblyName System.Device; $w = New-Object System.Device.Location.GeoCoordinateWatcher([System.Device.Location.GeoPositionAccuracy]::High); "
        r"[void]$w.TryStart($false, [TimeSpan]::FromSeconds(8)); $n = 0; while (($w.Position.Location.IsUnknown) -and ($n -lt 40)) { Start-Sleep -Milliseconds 250; $n++ }; "
        r"$l = $w.Position.Location; if (-not $l.IsUnknown) { $c = [System.Globalization.CultureInfo]::InvariantCulture; "
        r"Write-Output ($l.Latitude.ToString($c) + ';' + $l.Longitude.ToString($c) + ';' + $l.HorizontalAccuracy.ToString($c)) }";
    final r = await Process.run('powershell', ['-NoProfile', '-NonInteractive', '-Command', script]).timeout(const Duration(seconds: 25));
    final parts = '${r.stdout}'.trim().split(';');
    if (parts.length < 3) return null;
    final lat = double.tryParse(parts[0]), lon = double.tryParse(parts[1]);
    if (lat == null || lon == null || lat.isNaN || lon.isNaN) return null;
    return {'lat': lat, 'lon': lon, 'acc': double.tryParse(parts[2]) ?? -1, 'src': 'red'};
  }

  /// Aproximada (ciudad o zona) según la conexión a internet.
  static Future<Map<String, dynamic>?> _byInternet() async {
    final http = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final req = await http.getUrl(Uri.parse('https://ipwho.is/'));
      final res = await req.close().timeout(const Duration(seconds: 10));
      final j = jsonDecode(await utf8.decoder.bind(res).join()) as Map;
      if (j['latitude'] is! num || j['longitude'] is! num) return null;
      return {
        'lat': (j['latitude'] as num).toDouble(),
        'lon': (j['longitude'] as num).toDouble(),
        'acc': -1,
        'src': 'internet',
        'place': [j['city'], j['region'], j['country']].where((x) => x is String && x.isNotEmpty).join(', '),
      };
    } catch (_) {
      return null;
    } finally {
      http.close(force: true);
    }
  }

  static Uri mapUri(double lat, double lon) => Uri.parse('https://www.google.com/maps/search/?api=1&query=$lat,$lon');

  /// Pide la ubicación de [p] y muestra el resultado.
  static Future<void> ask(BuildContext context, Peer p) async {
    final fut = client.locate(p);
    await showDialog<void>(
      context: context,
      builder: (c) => FutureBuilder<Map<String, dynamic>?>(
        future: fut,
        builder: (c, snap) {
          final m = snap.data;
          Widget body;
          final actions = <Widget>[TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cerrar'))];
          if (snap.connectionState != ConnectionState.done) {
            body = Column(mainAxisSize: MainAxisSize.min, children: [
              const CircularProgressIndicator(),
              const SizedBox(height: 14),
              Text('Esperando que ${p.name} acepte…', textAlign: TextAlign.center),
            ]);
          } else if (m == null) {
            body = Text('${p.name} no respondió.');
          } else if (m['denied'] == true) {
            body = Text('${p.name} prefirió no mandar su ubicación.');
          } else if (m['lat'] is! num || m['lon'] is! num) {
            body = Text(m['error'] == 'closed' || m['error'] == 'busy' ? '${p.name} no pudo responder ahora.' : 'No se pudo obtener la ubicación de ${p.name}.');
          } else {
            final lat = (m['lat'] as num).toDouble(), lon = (m['lon'] as num).toDouble();
            final acc = (m['acc'] as num?)?.toDouble() ?? -1;
            final how = switch ('${m['src']}') {
              'gps' => 'Por GPS',
              'red' => 'Por las redes cercanas',
              _ => 'Aproximada, por su conexión a internet (puede errar por varios kilómetros)',
            };
            body = Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              if ('${m['place'] ?? ''}'.isNotEmpty) Text('${m['place']}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
              SelectableText('${lat.toStringAsFixed(5)}, ${lon.toStringAsFixed(5)}'),
              const SizedBox(height: 6),
              Text(acc > 0 ? '$how · precisión de unos ${acc.round()} m' : how, style: const TextStyle(fontSize: 13)),
            ]);
            actions.insert(
              0,
              FilledButton.icon(
                onPressed: () => launchUrl(mapUri(lat, lon), mode: LaunchMode.externalApplication),
                icon: const Icon(Icons.map_rounded),
                label: const Text('Ver en Google Maps'),
              ),
            );
          }
          return AlertDialog(title: Text('📍 Ubicación de ${p.name}'), content: body, actions: actions);
        },
      ),
    );
  }
}
