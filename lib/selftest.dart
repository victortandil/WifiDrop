import 'version.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:math';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:ffi/ffi.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart';

import 'device_status.dart';
import 'games.dart';
import 'groups.dart';
import 'update_check.dart';
import 'main.dart';
import 'mirror.dart';
import 'stats.dart';
import 'transfer.dart';
import 'win_screen.dart';
import 'pending.dart';
import 'schedule.dart';
import 'security.dart';
import 'state.dart';

/// Prueba automática (solo en la compilación): la app se conecta a sí misma como si fuera
/// un celular emparejado y manda fotos para la presentación. Anota todo en un archivo.
Future<void> runSelfTest(String mode) async {
  final log = File(selfTestLogPath);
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
  if (mode == 'update') {
    // la copia ya instalada (reabierta por el instalador) sólo avisa que arrancó
    if (Platform.resolvedExecutable.toLowerCase().contains('program files')) {
      w('ACTUALIZACION: la versión instalada abrió bien');
      return;
    }
    // la copia recién actualizada (reabierta por el ayudante) solo avisa que arrancó
    final flag = File('${Directory.systemTemp.path}\\wifidrop_update\\recien_actualizado.txt');
    if (flag.existsSync()) {
      flag.deleteSync();
      w('ACTUALIZACION: se reabrió sola después de actualizar (versión $appVersion)');
      return;
    }
    appState.me = realMe;
    await UpdateCheck.run(appState);
    w('buscando actualización: última publicada ${appState.latestVersion ?? '(igual o más vieja que esta)'}');
    w('carpeta escribible sin administrador: ${UpdateCheck.windowsNoAdmin}');
    final err = await UpdateCheck.install();
    w(err == null ? 'ACTUALIZACION: lanzada' : 'ACTUALIZACION FALLA: $err');
    return;
  }
  if (mode == 'all') {
    await _all(self, realMe, w);
    return;
  }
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


/// Prueba integral: casi todas las funciones contra la propia app, como si fuera un celular emparejado.
Future<void> _all(Peer self, Peer realMe, void Function(String) w) async {
  var ok = 0, bad = 0;
  final dir = Directory.systemTemp.createTempSync('wd_prueba');
  Future<void> check(String name, Future<String?> Function() f) async {
    appState.peers['prueba-celu'] = self; // el descubrimiento lo borra si no se anuncia
    appState.me = Peer.fromJson({...realMe.toJson(), 'id': 'prueba-celu'}, ip: realMe.ip);
    try {
      final err = await f().timeout(const Duration(seconds: 45));
      if (err == null) {
        ok++;
        w('OK     $name');
      } else {
        bad++;
        w('FALLA  $name: $err');
      }
    } catch (e) {
      bad++;
      w('FALLA  $name: excepción $e');
    }
  }

  appState.autoAccept = true;
  appState.allowRemote = true;

  await check('responde (ping)', () async => await client.pingMs(self) == null ? 'sin respuesta' : null);

  await check('mensaje de texto', () async {
    if (!await client.sendText(self, 'Hola desde la prueba ñ 👍')) return 'no se envió';
    await Future<void>.delayed(const Duration(milliseconds: 500));
    return appState.chatWith('prueba-celu').any((m) => m.text.contains('Hola desde la prueba')) ? null : 'no llegó al chat';
  });

  await check('enviar archivos (3, con ñ y 6 MB)', () async {
    final rnd = Random(7);
    final files = <OutFile>[];
    for (final (name, size) in [('nota ñandú.txt', 2000), ('grande de prueba.bin', 6 * 1024 * 1024), ('foto.jpg', 300000)]) {
      final f = File('${dir.path}${Platform.pathSeparator}$name')
        ..writeAsBytesSync(List.generate(size, (_) => rnd.nextInt(256)));
      files.add(OutFile(f.path, name, size));
    }
    final r = await client.sendFiles(self, files);
    if (r != SendResult.ok) return 'resultado ${r.name}';
    for (final f in files) {
      final got = File('${appState.saveDir.path}${Platform.pathSeparator}${f.name}');
      if (!got.existsSync()) return 'no está ${f.name}';
      if (sha1.convert(got.readAsBytesSync()) != sha1.convert(File(f.path).readAsBytesSync())) return '${f.name} llegó distinto';
    }
    return null;
  });

  await check('portapapeles automático', () async {
    appState.autoClip = true;
    if (!await client.sendClipboard(self, 'texto copiado de prueba', auto: true)) return 'no se envió';
    await Future<void>.delayed(const Duration(milliseconds: 500));
    final c = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
    return c == 'texto copiado de prueba' ? null : 'portapapeles: $c';
  });

  // carpeta compartida con fotos, subcarpeta y permiso de escritura
  final share = Directory('${dir.path}${Platform.pathSeparator}compartida')..createSync();
  for (var i = 0; i < 3; i++) {
    final im = img.Image(width: 800, height: 600);
    img.fill(im, color: img.ColorRgb8(50 * i, 120, 200));
    File('${share.path}${Platform.pathSeparator}foto $i.jpg').writeAsBytesSync(img.encodeJpg(im));
  }
  Directory('${share.path}${Platform.pathSeparator}sub').createSync();
  File('${share.path}${Platform.pathSeparator}sub${Platform.pathSeparator}doc.txt').writeAsStringSync('hola');
  await appState.addShare(share.path, name: 'Prueba');
  final shareId = appState.shares.firstWhere((s) => s['path'] == share.path)['id']!;
  await appState.setShareWritable(shareId, true);

  await check('ver carpetas compartidas', () async {
    final l = await client.listShares(self);
    return l != null && l.any((s) => s['id'] == shareId) ? null : 'no aparece la carpeta';
  });
  await check('explorar carpeta remota', () async {
    final l = await client.browse(self, shareId, '');
    return l != null && l.length == 4 ? null : 'esperaba 4 elementos, hay ${l?.length}';
  });
  await check('miniatura remota', () async {
    final t = await client.remoteThumb(self, shareId, 'foto 1.jpg');
    return t != null && t.length > 500 ? null : 'sin miniatura';
  });
  await check('leer parte de un archivo (para reproducir)', () async {
    final res = await client.openRemote(self, shareId, 'foto 0.jpg', range: 'bytes=0-99');
    final b = await res.fold<List<int>>([], (a, c) => a..addAll(c));
    return res.statusCode == 206 && b.length == 100 ? null : 'código ${res.statusCode}, ${b.length} bytes';
  });
  await check('listar todo (galería/sincronizar)', () async {
    final t = await client.listRemoteTree(self, shareId, '');
    return t != null && t.length == 4 ? null : 'esperaba 4 archivos, hay ${t?.length}';
  });
  await check('administrar remoto: crear, subir, renombrar, borrar', () async {
    var e = await client.remoteOp(self, 'mkdir', shareId, 'nueva');
    if (e != null) return 'crear carpeta: $e';
    final src = File('${dir.path}${Platform.pathSeparator}subir.txt')..writeAsStringSync('contenido');
    e = await client.remoteUpload(self, shareId, 'nueva', OutFile(src.path, 'subir.txt', src.lengthSync()));
    if (e != null) return 'subir: $e';
    final up = File('${share.path}${Platform.pathSeparator}nueva${Platform.pathSeparator}subir.txt');
    if (!up.existsSync()) return 'no quedó el archivo subido';
    e = await client.remoteOp(self, 'rename', shareId, 'nueva/subir.txt', {'name': 'renombrado.txt'});
    if (e != null) return 'renombrar: $e';
    e = await client.remoteOp(self, 'delete', shareId, 'nueva/renombrado.txt');
    if (e != null) return 'borrar: $e';
    return File('${share.path}${Platform.pathSeparator}nueva${Platform.pathSeparator}renombrado.txt').existsSync()
        ? 'no se borró'
        : null;
  });

  await check('batería del celular en la PC', () async {
    await client.sendStatus(self, {'level': 77, 'charging': true, 'free': 5000000000, 'total': 64000000000});
    await Future<void>.delayed(const Duration(milliseconds: 300));
    return DeviceStatus.of('prueba-celu')?['level'] == 77 ? null : 'no se registró';
  });

  await check('medir velocidad', () async {
    final v = await client.speedTest(self, mb: 5);
    if (v == null || v <= 0) return 'no se pudo medir';
    w('       velocidad local: ${v.toStringAsFixed(0)} Mbit/s');
    return null;
  });

  if (Platform.isWindows) await check('control remoto: mover el puntero', () async {
    final (ws, err) = await client.remoteControl(self);
    if (ws == null) return err;
    ws.add(jsonEncode({'t': 'at', 'x': 0.25, 'y': 0.5}));
    await Future<void>.delayed(const Duration(milliseconds: 500));
    final (sw, sh) = WinScreen.size();
    final (cx, cy) = _cursor();
    // pedir una imagen de la pantalla
    final frame = Completer<List<int>>();
    ws.listen((d) {
      if (d is List<int> && !frame.isCompleted) frame.complete(d);
    });
    ws.add(jsonEncode({'t': 'scr', 'w': 800}));
    final jpg = await frame.future.timeout(const Duration(seconds: 15));
    await ws.close();
    if ((cx - sw * 0.25).abs() > 3 || (cy - sh * 0.5).abs() > 3) return 'puntero en $cx,$cy (pantalla ${sw}x$sh)';
    final im = img.decodeJpg(Uint8List.fromList(jpg));
    if (im == null) return 'la imagen de la pantalla no se pudo leer';
    var white = 0;
    for (final p in im) {
      if (p.r > 250 && p.g > 250 && p.b > 250) white++;
    }
    return white > im.width * im.height * 0.95 ? 'la imagen de la pantalla salió en blanco' : null;
  });

  await check('walkie-talkie (1 s de voz)', () async {
    final ws = await client.talk(self);
    if (ws == null) return 'no conectó';
    ws.add(jsonEncode({'t': 'start', 'rate': 16000}));
    final pcm = ByteData(32000);
    for (var i = 0; i < 16000; i++) {
      pcm.setInt16(i * 2, (sin(i * 2 * pi * 440 / 16000) * 8000).round(), Endian.little);
    }
    final bytes = pcm.buffer.asUint8List();
    for (var o = 0; o < bytes.length; o += 3200) {
      ws.add(bytes.sublist(o, min(o + 3200, bytes.length)));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    ws.add(jsonEncode({'t': 'stop'}));
    await Future<void>.delayed(const Duration(seconds: 2));
    await ws.close();
    return null;
  });

  if (Platform.isWindows) await check('espejo del celular (recibir en la PC)', () async {
    final ws = await client.mirror(self);
    if (ws == null) return 'no conectó';
    final im = img.Image(width: 360, height: 780);
    img.fill(im, color: img.ColorRgb8(30, 200, 120));
    final got = Completer<void>();
    ws.listen((_) {
      if (!got.isCompleted) got.complete();
    });
    ws.add(Uint8List.fromList(img.encodeJpg(im)));
    await got.future.timeout(const Duration(seconds: 10));
    final f = Mirror.frame.value;
    await ws.close();
    return f != null && f.isNotEmpty ? null : 'la PC no guardó la imagen';
  });

  if (Platform.isWindows) await check('abrir en la PC: un programa NO se ejecuta', () async {
    final bat = File('${dir.path}${Platform.pathSeparator}peligro.bat')..writeAsStringSync('echo hola > "%TEMP%\\wd_ejecutado.txt"');
    final r = await client.openFileOn(self, bat.path, 'peligro.bat');
    await Future<void>.delayed(const Duration(seconds: 2));
    if (File('${Directory.systemTemp.path}\\wd_ejecutado.txt').existsSync()) return '¡SE EJECUTÓ!';
    return r != null && r.contains('no se abrió') ? null : 'respuesta inesperada: $r';
  });

  if (Platform.isWindows) await check('impresoras de la PC', () async {
    final l = await client.printers(self);
    if (l == null) return 'no respondió';
    w('       impresoras: ${l.$1.join(', ')}');
    return null;
  });

  await check('limpieza a distancia: buscar y limpiar', () async {
    // un temporal viejo de WiFiDrop para que haya algo seguro que borrar
    final base = Platform.isWindows
        ? (Directory('${Directory.systemTemp.path}\\wifidrop_prueba')..createSync(recursive: true)).path
        : (await getTemporaryDirectory()).path;
    final tmp = File('$base${Platform.pathSeparator}viejo_de_prueba.tmp')..writeAsBytesSync(List.filled(50000, 1));
    tmp.setLastModifiedSync(DateTime.now().subtract(const Duration(days: 2)));
    final j = await client.remoteCleanScan(self);
    if (j == null || j['_error'] != null) return 'buscar: ${j?['_error']}';
    final cats = j['cats'] as List;
    final own = cats.firstWhere((c) => c['id'] == 'own', orElse: () => null);
    if (own == null || (own['size'] as num) < 50000) return 'no encontró la caché (${own?['size']})';
    if (Platform.isWindows && (own['size'] as num) > 50 * 1024 * 1024) return 'la caché propia incluye temporales ajenos (${own['size']})';
    final r = await client.remoteCleanRun(self, '${j['token']}', ['own']);
    if (r['_error'] != null) return 'limpiar: ${r['_error']}';
    w('       liberado a distancia: ${r['freed']} bytes, en uso ${r['busy']}');
    return tmp.existsSync() ? 'el temporal sigue ahí' : null;
  });

  if (Platform.isWindows) await check('energía: permiso, volumen y apagado programado (cancelado)', () async {
    final before = appState.allowPower;
    try {
      appState.allowPower = false;
      final off = await client.power(self, 'status');
      if (off['off'] != true) return 'sin permiso debería avisar que no se puede (${off['_error']})';
      appState.allowPower = true;
      final st = await client.power(self, 'status');
      if (st['_error'] != null) return 'estado: ${st['_error']}';
      for (final a in ['volup', 'voldown']) {
        final r = await client.power(self, a);
        if (r['_error'] != null) return '$a: ${r['_error']}';
      }
      final sch = await client.power(self, 'shutdown', minutes: 60);
      if (sch['_error'] != null) return 'programar: ${sch['_error']}';
      if (sch['at'] == null) return 'no devolvió la hora del apagado';
      final can = await client.power(self, 'cancel');
      if (can['_error'] != null) return 'cancelar: ${can['_error']}';
      if (can['at'] != null) return 'quedó programado después de cancelar';
      return null;
    } finally {
      appState.allowPower = before;
      await Process.run('shutdown', ['/a']); // por las dudas
    }
  });

  await check('chat grupal: recibir y sumarse al grupo', () async {
    final wire = {
      'id': 'grupo-prueba',
      'name': 'Familia de prueba',
      'members': [
        {'id': 'prueba-celu', 'name': 'Celular de prueba'},
        {'id': realMe.id, 'name': realMe.name},
        {'id': 'otro', 'name': 'Tablet'},
      ],
    };
    if (!await client.sendText(self, 'Hola grupo', group: wire)) return 'no se envió';
    await Future<void>.delayed(const Duration(milliseconds: 400));
    final msgs = appState.chatWith('g:grupo-prueba');
    if (msgs.isEmpty || msgs.last.text != 'Hola grupo') return 'no llegó al chat del grupo';
    final g = Groups.byId('grupo-prueba');
    if (g == null) return 'no se creó el grupo';
    final m = Groups.members(g);
    // (en la prueba "este equipo" se hace pasar por prueba-celu: no debe figurar como miembro de sí mismo)
    return m.contains('prueba-celu') ? 'se incluyó a sí mismo' : (m.length == 2 ? null : 'miembros: $m');
  });

  await check('responder citando y reaccionar', () async {
    if (!await client.sendText(self, 'Sí, dale', mid: 'msg-prueba-1', reply: {'id': 'x1', 'text': '¿Vamos mañana?', 'from': 'Ana'})) {
      return 'no se envió';
    }
    await Future<void>.delayed(const Duration(milliseconds: 300));
    final m = appState.chatWith('prueba-celu').where((x) => x.id == 'msg-prueba-1').firstOrNull;
    if (m == null) return 'no llegó con su identificador';
    if (m.replyTo?['text'] != '¿Vamos mañana?') return 'llegó sin la cita';
    await client.sendReaction(self, 'msg-prueba-1', '👍');
    await Future<void>.delayed(const Duration(milliseconds: 300));
    return m.reactions.values.contains('👍') ? null : 'la reacción no se registró';
  });

  await check('chat grupal: archivo y nota de voz', () async {
    final wire = {
      'id': 'grupo-prueba',
      'name': 'Familia de prueba',
      'members': [
        {'id': 'prueba-celu', 'name': 'Celular de prueba'},
        {'id': realMe.id, 'name': realMe.name},
      ],
    };
    final doc = File('${dir.path}${Platform.pathSeparator}lista.txt')..writeAsStringSync('pan, leche');
    if (await client.sendFiles(self, [OutFile(doc.path, 'lista.txt', doc.lengthSync())], group: wire) != SendResult.ok) {
      return 'el archivo no se envió';
    }
    final voice = File('${dir.path}${Platform.pathSeparator}nota.m4a')..writeAsBytesSync(List.filled(4000, 3));
    if (await client.sendFiles(self, [OutFile(voice.path, 'Nota de voz.m4a', 4000)], voiceMs: 1500, group: wire) !=
        SendResult.ok) {
      return 'la nota de voz no se envió';
    }
    await Future<void>.delayed(const Duration(milliseconds: 500));
    final msgs = appState.chatWith('g:grupo-prueba');
    if (!msgs.any((x) => x.text.contains('lista.txt'))) return 'no se avisó el archivo en el chat del grupo';
    return msgs.any((x) => x.isVoice && x.ms == 1500) ? null : 'la nota de voz no está en el chat del grupo';
  });

  await check('juegos: partida y jugadas por la red', () async {
    final g = Game(type: 'ttt', a: 'prueba-celu', b: realMe.id, aName: 'Celular de prueba', bName: realMe.name);
    if (!await client.sendGame(self, 'juego-1', g.toJson())) return 'no se envió la partida';
    g.play('prueba-celu', 4);
    await client.sendGame(self, 'juego-1', g.toJson());
    g.board[0] = 'X'; // una jugada vieja repetida (seq menor) no debe pisar la buena
    await client.sendGame(self, 'juego-1', (Game.fromJson(g.toJson())..seq = 0).toJson());
    await Future<void>.delayed(const Duration(milliseconds: 300));
    final m = appState.chatWith('prueba-celu').where((x) => x.id == 'juego-1').firstOrNull;
    if (m?.game == null) return 'no llegó la partida';
    final got = Game.fromJson(m!.game!);
    if (got.board[4] != 'X') return 'no llegó la jugada';
    if (got.board[0].isNotEmpty) return 'una jugada vieja pisó a la nueva';
    // piedra-papel-tijera: los dos eligen a la vez
    final p1 = Game(type: 'ppt', a: 'prueba-celu', b: realMe.id, aName: 'A', bName: 'B');
    await client.sendGame(self, 'ppt-1', p1.toJson());
    final mine = Game.fromJson(p1.toJson())..play(realMe.id, 1); // yo: papel
    final local = appState.chatWith('prueba-celu').where((x) => x.id == 'ppt-1').first;
    appState.updateGame(local, mine.toJson());
    p1.play('prueba-celu', 0); // el otro: piedra, al mismo tiempo
    await client.sendGame(self, 'ppt-1', p1.toJson());
    await Future<void>.delayed(const Duration(milliseconds: 300));
    final res = Game.fromJson(local.game!);
    return res.winner == realMe.id ? null : 'piedra-papel-tijera: ganador ${res.winner} (${res.board})';
  });

  await check('estadísticas registradas', () async {
    final t = UsageStats.totals(null);
    return t['sb']! > 0 && t['rb']! > 0 ? null : 'enviado ${t['sb']} recibido ${t['rb']}';
  });

  if (Platform.isAndroid) {
    const ch = MethodChannel('wifidrop/net');
    await check('Android: batería y espacio', () async {
      final m = await ch.invokeMethod<Map>('deviceStatus');
      w('       ${m?['level']}% · ${((m?['free'] as num?) ?? 0) ~/ 1048576} MB libres');
      return m != null && (m['total'] as num) > 0 ? null : 'sin datos';
    });
    await check('Android: miniatura con el decodificador del sistema', () async {
      final f = File('${dir.path}/grande.jpg')..writeAsBytesSync(img.encodeJpg(img.Image(width: 3000, height: 2000)));
      final t = await ch.invokeMethod<Uint8List>('thumb', {'path': f.path, 'size': 240});
      if (t == null) return 'sin miniatura';
      final d = img.decodeJpg(t);
      return d != null && d.width == 240 && d.height == 160 ? null : 'tamaño ${d?.width}x${d?.height}';
    });
    await check('Android: PDF a páginas para imprimir', () async {
      final pdf = File('${dir.path}/doc.pdf')..writeAsStringSync(_miniPdf);
      final pages = await ch.invokeMethod<List>('printPages', {'paths': [pdf.path]});
      return pages != null && pages.length == 2 ? null : 'páginas: ${pages?.length}';
    });
    await check('Android: estado de limpieza', () async {
      final m = await ch.invokeMethod<Map>('cleanerStatus');
      w('       acceso a archivos: ${m?['allFiles']} · acceso a uso: ${m?['usage']} · SDK ${m?['sdk']}');
      return m == null ? 'sin datos' : null;
    });
    await check('Android: alarma para programados', () async {
      await ch.invokeMethod('scheduleAlarm', {'at': DateTime.now().add(const Duration(minutes: 5)).millisecondsSinceEpoch});
      await ch.invokeMethod('scheduleAlarm', {'at': 0});
      return null;
    });
  }

  w('RESUMEN: $ok bien, $bad con fallas');
  appState.me = realMe;
  try {
    dir.deleteSync(recursive: true);
  } catch (_) {}
}

(int, int) _cursor() {
  final p = calloc<Int32>(2);
  try {
    DynamicLibrary.open('user32.dll')
        .lookupFunction<Int32 Function(Pointer<Int32>), int Function(Pointer<Int32>)>('GetCursorPos')(p);
    return (p[0], p[1]);
  } finally {
    calloc.free(p);
  }
}

// PDF mínimo de 2 páginas (para probar la conversión a imágenes)
const _miniPdf = """%PDF-1.4
1 0 obj<</Type/Catalog/Pages 2 0 R>>endobj
2 0 obj<</Type/Pages/Kids[3 0 R 4 0 R]/Count 2>>endobj
3 0 obj<</Type/Page/Parent 2 0 R/MediaBox[0 0 595 842]>>endobj
4 0 obj<</Type/Page/Parent 2 0 R/MediaBox[0 0 842 595]>>endobj
trailer<</Root 1 0 R>>
%%EOF
""";

/// Dónde queda el registro (en Android, en la caché de la app para poder leerlo con adb).
String get selfTestLogPath => Platform.isAndroid
    ? '/data/data/com.victortandil.wifidrop/cache/wifidrop_selftest.log'
    : '${Directory.systemTemp.path}${Platform.pathSeparator}wifidrop_selftest.log';
