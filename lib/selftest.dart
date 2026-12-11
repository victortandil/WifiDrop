import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'main.dart';
import 'pending.dart';
import 'schedule.dart';
import 'security.dart';
import 'state.dart';

/// Prueba automática (solo en la compilación): la app se conecta a sí misma como si fuera
/// un celular emparejado y manda fotos para la presentación. Anota todo en un archivo.
Future<void> runSelfTest(String mode) async {
  final log = File('${Directory.systemTemp.path}${Platform.pathSeparator}wifidrop_selftest.log');
  void w(String m) {
    final line = '${DateTime.now().toIso8601String().substring(11, 23)} $m\n';
    log.writeAsStringSync(line, mode: FileMode.append);
  }

  w('inicio modo=$mode tls=${server.tlsReady} tlsPort=${appState.me.tlsPort}');
  await Future<void>.delayed(const Duration(seconds: 4));
  final self = Peer.fromJson({
    ...appState.me.toJson(),
    'id': 'prueba-celu',
    'name': 'Celular de prueba',
    'type': 'phone',
  }, ip: '127.0.0.1');
  self.fp = Security.fingerprint;
  // emparejado solo en memoria, con la propia huella
  appState.paired['prueba-celu'] = {'fp': Security.fingerprint, 'key': 'clave-de-prueba', 'name': 'Celular de prueba'};
  appState.peers['prueba-celu'] = self;
  final realMe = appState.me;
  w('secure=${self.secure} has(show)=${self.has('show')}');
  if (mode == 'sched') {
    Scheduled.debug = (m) => w('[programado] $m');
    final at = DateTime.now().add(const Duration(seconds: 25));
    Scheduled.add(to: [self], at: at, text: 'Mensaje programado de prueba');
    w('programado para ${at.toIso8601String().substring(11, 19)} · en lista: ${Scheduled.items.length}');
    for (var i = 0; i < 8; i++) {
      await Future<void>.delayed(const Duration(seconds: 8));
      w('pendientes en lista: ${Scheduled.items.length} · pendientes de entrega: ${Pending.items.length}');
    }
    return;
  }
  // el servidor reconoce al que se conecta por su id: hacerse pasar por "prueba-celu"
  appState.me = Peer.fromJson({...realMe.toJson(), 'id': 'prueba-celu'}, ip: realMe.ip);
  final ws = await client.slideshow(self);
  appState.me = realMe;
  if (ws == null) {
    w('ERROR: no se pudo conectar el WebSocket');
    return;
  }
  w('conectado');
  var acks = 0;
  ws.listen((m) {
    acks++;
    w('respuesta de la PC: $m');
  }, onDone: () => w('CERRADO code=${ws.closeCode} reason=${ws.closeReason}'), onError: (e) => w('ERROR ws: $e'));
  final colors = [(220, 40, 60), (40, 160, 90), (40, 90, 220), (240, 180, 30)];
  for (var i = 0; i < 8; i++) {
    final c = colors[i % colors.length];
    final im = img.Image(width: 1600, height: 1000);
    img.fill(im, color: img.ColorRgb8(c.$1, c.$2, c.$3));
    img.fillRect(im, x1: 100 + i * 120, y1: 300, x2: 300 + i * 120, y2: 700, color: img.ColorRgb8(255, 255, 255));
    final jpg = Uint8List.fromList(img.encodeJpg(im, quality: 85));
    try {
      ws.add(jpg);
      w('foto $i enviada (${jpg.length} bytes) · cuadro en PC: ${_frameInfo()}');
    } catch (e) {
      w('ERROR al enviar foto $i: $e');
    }
    await Future<void>.delayed(const Duration(seconds: 4));
  }
  w('fin: $acks respuestas');
}

String Function() _frameInfo = () => '?';
void setFrameInfo(String Function() f) => _frameInfo = f;
