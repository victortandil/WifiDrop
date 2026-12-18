import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:math';

import 'package:crypto/crypto.dart' as c;
import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'calls.dart';
import 'pending.dart';
import 'error_log.dart';
import 'live_room.dart';
import 'main.dart';
import 'net_util.dart';
import 'notifier.dart';
import 'remote_link.dart';

/// Equipos de otro lugar que se recuerdan: se conectan sin código, tocándolos.
/// Cada vez que uno llama, el otro tiene que aceptar («¿Dejar entrar a…?»).
///
/// Se encuentran en Firebase en un lugar secreto que solo conocen los dos (sale de una clave
/// que se pasaron por la conexión cifrada la primera vez).
class FarTrust {
  /// [{id, name, type, secret}]
  static List<Map<String, String>> devices = [];
  static final ValueNotifier<int> changed = ValueNotifier(0);
  /// Hasta cuándo se vio a cada uno con la app abierta (para «disponible»).
  static final Map<String, DateTime> seen = {};
  static final Map<String, int> _mark = {};
  static final Map<String, bool> _shown = {};
  static Timer? _timer;
  static int _ticks = 0;
  static final Set<String> _handled = {}; // llamadas ya respondidas
  static bool _busy = false;

  static String _rid(String secret) => c.sha256.convert(utf8.encode('$secret|rv')).toString();

  static bool available(String id) => seen[id] != null && DateTime.now().difference(seen[id]!).inSeconds < 150;

  static Future<void> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      final j = jsonDecode(p.getString('farTrusted') ?? '[]') as List;
      devices = [for (final x in j) Map<String, String>.from((x as Map).map((k, v) => MapEntry('$k', '$v')))];
      blocked = (jsonDecode(p.getString('farBlocked') ?? '{}') as Map).map((k, v) => MapEntry('$k', '$v'));
      autoPaired = p.getBool('farAutoPaired') ?? true;
    } catch (_) {}
    changed.value++;
    _timer ??= Timer.periodic(const Duration(seconds: 6), (_) => _poll());
  }

  static Future<void> _save() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString('farTrusted', jsonEncode(devices));
      await p.setString('farBlocked', jsonEncode(blocked));
    } catch (_) {}
    changed.value++;
  }

  /// Se conectó recién con este contacto (para ordenar la lista por recientes).
  static Future<void> touched(String id) async {
    final d = devices.where((x) => x['id'] == id).firstOrNull;
    if (d == null) return;
    d['last'] = '${DateTime.now().millisecondsSinceEpoch}';
    await _save();
  }

  /// Los contactos ordenados: primero los conectados, después los disponibles; dentro de cada grupo, los más recientes.
  static List<Map<String, String>> get sorted {
    int rank(Map<String, String> d) => RemoteSessions.of(d['id']!) != null ? 0 : (available(d['id']!) ? 1 : 2);
    int last(Map<String, String> d) => int.tryParse(d['last'] ?? '') ?? 0;
    return [...devices]..sort((a, b) => rank(a) != rank(b) ? rank(a) - rank(b) : last(b) - last(a));
  }

  static bool isTrusted(String id) => devices.any((d) => d['id'] == id);

  static Future<void> forget(String id) async {
    devices.removeWhere((d) => d['id'] == id);
    await _save();
  }

  // ---------------- recordar (durante una conexión con código) ----------------

  /// Propone al otro que se recuerden. El otro tiene que aceptar.
  /// [auto]: es la invitación misma la que los deja como contactos (no se pregunta).
  static Future<void> propose(RemoteSession s, {bool auto = false}) async {
    final secret = base64Url.encode(List.generate(32, (_) => Random.secure().nextInt(256)));
    s.pendingSecret = secret;
    s.autoTrust = auto;
    await s.tunnel.sendControl({'trust': secret, 'name': appState.me.name, 'type': appState.me.type.name, if (auto) 'auto': true});
  }

  // ---------------- bloquear ----------------
  /// {id: nombre}
  static Map<String, String> blocked = {};
  static bool isBlocked(String id) => blocked.containsKey(id);

  // ---- Entrar sin que nadie acepte (para llegar a una computadora propia cuando no hay nadie delante) ----
  /// En una computadora: los equipos emparejados a mano entran de lejos sin preguntar (se puede apagar).
  static bool autoPaired = true;

  /// ¿Este contacto entra con conexión completa sin preguntar?
  /// Sí, si se lo marcó a mano; o, en una computadora, si además está emparejado de verdad (ya tiene
  /// acceso completo en la red local, así que es un equipo propio).
  static bool autoEnter(String id) {
    if (isBlocked(id)) return false;
    final d = devices.where((x) => x['id'] == id).firstOrNull;
    if (d == null) return false;
    if (d['auto'] == '1') return true;
    return Platform.isWindows && autoPaired && appState.isPairedForReal(id);
  }

  /// Equipo propio marcado a mano («Dejar entrar sin preguntar»): además de entrar solo, puede ver las
  /// carpetas personales de esta computadora y controlarla, aunque eso no esté abierto para los demás.
  static bool isOwn(String? id) => id != null && !isBlocked(id) && devices.any((x) => x['id'] == id && x['auto'] == '1');

  static Future<void> setAuto(String id, bool on) async {
    final d = devices.where((x) => x['id'] == id).firstOrNull;
    if (d == null) return;
    on ? d['auto'] = '1' : d.remove('auto');
    await _save();
  }

  static Future<void> setAutoPaired(bool on) async {
    autoPaired = on;
    try {
      (await SharedPreferences.getInstance()).setBool('farAutoPaired', on);
    } catch (_) {}
    changed.value++;
  }

  /// Bloquea un contacto: se corta, se olvida y no puede volver a conectarse ni a llamar.
  static Future<void> block(String id, String name) async {
    blocked[id] = name;
    devices.removeWhere((d) => d['id'] == id);
    final s = RemoteSessions.of(id);
    if (s != null) unawaited(RemoteSessions.end(s));
    await _save();
  }

  static Future<void> unblock(String id) async {
    blocked.remove(id);
    await _save();
  }

  static Future<void> onControl(RemoteSession s, Map<String, dynamic> m) async {
    if (m['trust'] is String) {
      if (isBlocked(s.peerId)) {
        await s.tunnel.sendControl({'trustOk': false});
        return;
      }
      final ctx = LiveAlerts.navKey.currentContext;
      if (m['auto'] != true && ctx == null) return;
      final ok = m['auto'] == true ? true : await showDialog<bool>(
        context: ctx!,
        builder: (c) => AlertDialog(
          title: Text('¿Recordar a ${s.peerName}?'),
          content: Text('Va a quedar como equipo de confianza: la próxima vez se conectan tocándolo, sin código. '
              'Igual, cada vez que ${s.peerName} quiera entrar, te va a preguntar.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('No')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Recordar')),
          ],
        ),
      );
      if (ok == true) {
        if (m['auto'] == true) _toast('✓ ${s.peerName} quedó como contacto: se pueden llamar cuando quieran');
        await _add(s.peerId, s.peerName, '${m['type'] ?? ''}', m['trust'] as String);
        await s.tunnel.sendControl({'trustOk': true});
      } else {
        await s.tunnel.sendControl({'trustOk': false});
      }
    }
    if (m['full'] == 'ask') {
      final auto = autoEnter(s.peerId);
      if (auto) {
        Trace.add('lejos', '${s.peerName} pasó a conexión completa sin preguntar (equipo propio)');
        Notifier.showAlways('🌐 ${s.peerName} entró', 'Conexión completa sin preguntar (lo tenés como equipo propio)');
      }
      final ok = !isBlocked(s.peerId) && (auto || await _askFull(s.peerName));
      if (ok) {
        s.limited = false;
        if (s.host) RemoteSessions.setIdle(s, 60);
        RemoteSessions.changed.value++;
      }
      await s.tunnel.sendControl({'full': ok});
    } else if (m.containsKey('full')) {
      if (m['full'] == true) {
        s.limited = false;
        if (s.host) RemoteSessions.setIdle(s, 60);
        RemoteSessions.changed.value++;
        _toast('✓ ${s.peerName} aceptó: ya pueden mandarse archivos, chatear y jugar');
      } else {
        _denied.add(s.peerId);
        _toast('${s.peerName} no aceptó la conexión completa');
      }
    }
    if (m.containsKey('trustOk')) {
      final secret = s.pendingSecret;
      s.pendingSecret = null;
      if (m['trustOk'] == true && secret != null) {
        await _add(s.peerId, s.peerName, appState.peers[s.peerId]?.type.name ?? '', secret);
        _toast(s.autoTrust ? '✓ ${s.peerName} quedó como contacto: se pueden llamar cuando quieran' : '✓ ${s.peerName} quedó como equipo de confianza');
      } else if (!s.autoTrust) {
        _toast('${s.peerName} prefirió no recordarlo');
      }
    }
  }

  static Future<void> _add(String id, String name, String type, String secret) async {
    devices.removeWhere((d) => d['id'] == id);
    devices.add({'id': id, 'name': name, 'type': type, 'secret': secret, 'last': '${DateTime.now().millisecondsSinceEpoch}'});
    await _save();
  }

  /// Para jugar (o cualquier cosa que no sea llamar) con un contacto que entró «solo para llamadas»:
  /// le pide que acepte la conexión completa y espera su respuesta. Devuelve los que NO quedaron listos.
  static Future<List<String>> ensureFull(List<String> ids) async {
    final waiting = [
      for (final id in ids)
        if (RemoteSessions.of(id)?.limited == true) id
    ];
    if (waiting.isEmpty) return const [];
    for (final id in waiting) {
      final s = RemoteSessions.of(id)!;
      _toast('Pidiéndole a ${s.peerName} que acepte la conexión para jugar…');
      unawaited(upgrade(s));
    }
    for (var i = 0; i < 80; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
      // (si dijo que no, o se cortó, no hay más que esperar)
      if (waiting.every((id) => RemoteSessions.of(id)?.limited != true) || _denied.any(waiting.contains)) break;
    }
    final bad = [
      for (final id in waiting)
        if (RemoteSessions.of(id) == null || RemoteSessions.of(id)!.limited) id
    ];
    _denied.removeAll(waiting);
    return bad;
  }

  // ---- Recuperar una llamada cuando cambia la red: las señales van por internet (no por la conexión
  // entre los dos equipos, que es justo la que se cayó) ----
  static Future<bool> putRe(String id, Map<String, dynamic> m) async {
    final d = devices.where((x) => x['id'] == id).firstOrNull;
    if (d == null) return false;
    try {
      await FireLite.signIn();
      return await FireLite.put('rv/${_rid(d['secret']!)}/re/${appState.me.id}', m);
    } catch (_) {
      return false;
    }
  }

  /// Lo último que dejó [id] para mí (o null).
  static Future<Map<String, dynamic>?> getRe(String id) async {
    final d = devices.where((x) => x['id'] == id).firstOrNull;
    if (d == null) return null;
    try {
      await FireLite.signIn();
      final v = await FireLite.get('rv/${_rid(d['secret']!)}/re/$id');
      return v is Map ? Map<String, dynamic>.from(v) : null;
    } catch (_) {
      return null;
    }
  }

  static final Set<String> _denied = {};
  static void toast(String t) => _toast(t);

  static void _toast(String t) {
    final ctx = LiveAlerts.navKey.currentContext;
    if (ctx != null) ScaffoldMessenger.maybeOf(ctx)?.showSnackBar(SnackBar(content: Text(t)));
  }

  // ---------------- estar atento a llamadas ----------------

  // Misma casa, distinta banda de WiFi: algunos routers no dejan pasar el anuncio entre 2,4 y 5 GHz,
  // y los equipos se veían solo «de lejos». Cada uno publica su dirección local a sus contactos de
  // confianza; si la del otro es de mi misma red, pruebo llegarle directo. Si responde, queda como
  // equipo de esta red (más rápido y sin gastar internet).
  static final Map<String, int> _pendDial = {};
  static final Map<String, String> _lanOf = {};
  static final Map<String, int> _lanTried = {};
  static bool _private(String ip) {
    final p = ip.split('.');
    if (p.length != 4) return false;
    final b = int.tryParse(p[1]) ?? -1;
    return ip.startsWith('192.168.') || ip.startsWith('10.') || (p[0] == '172' && b >= 16 && b <= 31);
  }

  /// Por qué un contacto de confianza no aparece como equipo de esta red (para mostrarlo y poder revisarlo).
  static final Map<String, String> lanNote = {};
  static void _note(String id, String text) {
    if (lanNote[id] == text) return;
    Trace.add('red', '${devices.where((x) => x['id'] == id).firstOrNull?['name'] ?? id}: $text');
    lanNote[id] = text;
    changed.value++;
  }

  static void _tryLan(String id) {
    final host = _lanOf[id];
    final here = appState.peers[id];
    if (here != null && here.ip != '127.0.0.1') {
      lanNote.remove(id);
      return; // ya lo veo por la red local
    }
    // un contacto que no está disponible no se busca (su dirección guardada puede ser vieja)
    if (!available(id) && RemoteSessions.of(id) == null) {
      lanNote.remove(id);
      return;
    }
    if (host == null) {
      if (available(id) && _mark[id] != null) _note(id, 'Red local: todavía no publicó su dirección (¿tiene la versión 2.113 o más nueva?)');
      return;
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now - (_lanTried[id] ?? 0) < 30000) return;
    _lanTried[id] = now;
    unawaited(() async {
      try {
        // solo si los dos estamos en la misma red (mismos dos primeros números): con datos móviles no tiene sentido
        final mine = await bestLocalIp();
        final a = (mine ?? '').split('.'), b = host.split(':').first.split('.');
        if (mine == null || !_private(mine)) {
          appState.autoHosts.remove(id);
          _note(id, 'Red local: este equipo no está en un WiFi');
          return;
        }
        if (a.length != 4 || b.length != 4 || a[0] != b[0] || a[1] != b[1]) {
          appState.autoHosts.remove(id);
          _note(id, 'Red local: está en otra red (yo $mine, él ${host.split(':').first})');
          return;
        }
        if (await client.connectHost(host, id: id)) {
          appState.autoHosts[id] = host; // la búsqueda de equipos lo mantiene a la vista
          lanNote.remove(id);
        } else {
          appState.autoHosts.remove(id);
          final why = client.lastHostError;
          final ip = host.split(':').first;
          // el motivo, en criollo (y sin los números que cambian en cada intento, para no llenar el registro)
          _note(
              id,
              why.startsWith('respondió')
                  ? 'Red local: $ip $why. Para verlo por la red local hay que emparejarlos, o desactivar «solo emparejados» en ese equipo.'
                  : why.contains('refused')
                      ? 'Red local: $ip está en la red, pero WiFiDrop no atiende ahí (app cerrada, o cambió de puerto).'
                      : why.contains('No route') || why.contains('unreachable')
                          ? 'Red local: $ip no está en esta red ahora (apagado, dormido o en otra red).'
                          : 'Red local: $ip no contesta desde acá ($mine). Si el equipo está prendido y con la app abierta, es el router (aislamiento entre equipos).');
        }
      } catch (_) {}
    }());
  }

  static int _calm = 0;
  static final Map<String, int> _putAt = {};

  static Future<void> _poll() async {
    if (_busy || devices.isEmpty || !RemoteConfig.ready) return;
    // En segundo plano y sin llamada se consulta cada 18 s en vez de cada 6 (cada consulta usa internet:
    // es de lo que más batería y datos gasta). Una llamada que entra tarda, como mucho, eso en sonar.
    if (Platform.isAndroid && !Notifier.inForeground && Calls.current == null && (_calm++ % (appState.batterySaver ? 5 : 3) != 0)) return;
    _busy = true;
    _ticks++;
    try {
      for (final d in List.of(devices)) {
        final id = d['id']!;
        // aunque falle la consulta (sin internet), lo que ya venció se muestra como no disponible
        if (_shown[id] != available(id)) {
          _shown[id] = available(id);
          changed.value++;
        }
        _tryLan(id); // ¿está en esta misma casa? Entonces, directo por la red local
        // hay mensajes esperándolo y está disponible: se lo conecta para entregárselos (cada 10 minutos como mucho)
        if (available(id) && RemoteSessions.of(id) == null && appState.peers[id] == null && Pending.forPeer(id).isNotEmpty) {
          final nowMs = DateTime.now().millisecondsSinceEpoch;
          if (nowMs - (_pendDial[id] ?? 0) > 600000) {
            _pendDial[id] = nowMs;
            Trace.add('lejos', '${d['name']} apareció y tiene mensajes en espera: conecto para entregarlos');
            unawaited(FarTrust.call(id, (_) {}).then((err) async {
              if (err != null) return;
              for (var i = 0; i < 30 && appState.peers[id] == null; i++) {
                await Future<void>.delayed(const Duration(milliseconds: 400));
              }
              Pending.kick(id);
            }));
          }
        }
        if (RemoteSessions.of(id) != null) continue;
        final rid = _rid(d['secret']!);
        // «sigo acá» cada minuto, así el otro sabe que puede llamarme
        final nowMs = DateTime.now().millisecondsSinceEpoch;
        if (nowMs - (_putAt[id] ?? 0) > 55000) {
          _putAt[id] = nowMs;
          await FireLite.put('rv/$rid/seen/${appState.me.id}', nowMs);
          // mi dirección en la red de casa, por si el otro está en la misma y no me ve por el anuncio
          final ip = await bestLocalIp();
          if (ip != null && _private(ip)) await FireLite.put('rv/$rid/lan/${appState.me.id}', '$ip:${appState.me.port}:${appState.me.tlsPort}');
        }
        final node = await FireLite.get('rv/$rid');
        if (node is! Map) continue;
        final lan = node['lan'];
        if (lan is Map && lan[id] is String) _lanOf[id] = lan[id] as String;
        final seenMap = node['seen'];
        if (seenMap is Map && seenMap[id] is num) {
          // «Disponible» = su marca cambió hace poco, medido con MI reloj (los relojes de dos equipos no coinciden).
          final mark = (seenMap[id] as num).toInt();
          final prev = _mark[id];
          if (prev == null) {
            // primera vez que lo miro: acá sí hay que fiarse de su reloj
            final at = DateTime.fromMillisecondsSinceEpoch(mark);
            if (DateTime.now().difference(at).inSeconds.abs() < 150) seen[id] = DateTime.now();
          } else if (prev != mark) {
            seen[id] = DateTime.now();
          }
          _mark[id] = mark;
        }
        // avisar a la pantalla cuando cambia (también cuando deja de estar disponible porque pasó el tiempo)
        final nowAv = available(id);
        if (_shown[id] != nowAv) {
          _shown[id] = nowAv;
          changed.value++;
        }
        final call = node['call'];
        if (call is Map && call['from'] == id && call['offer'] is Map) {
          final nonce = '${call['nonce']}';
          final age = DateTime.now().millisecondsSinceEpoch - ((call['at'] as num?)?.toInt() ?? 0);
          if (!_handled.contains(nonce) && age < 90000) {
            _handled.add(nonce);
            unawaited(_incoming(d, rid, Map<String, dynamic>.from(call)));
          }
        }
      }
    } finally {
      _busy = false;
    }
  }

  static Future<void> _incoming(Map<String, String> d, String rid, Map<String, dynamic> call) async {
    final name = d['name']!;
    if (isBlocked(d['id']!)) return;
    final nonce = '${call['nonce']}';
    Trace.add('lejos', '$name quiere conectarse${call['only'] == true ? ' (solo llamada)' : ''}');
    // para llamar, un contacto entra directo (y solo puede llamar);
    // para todo lo demás (archivos, chat, juegos) hay que aceptarlo
    final only = call['only'] == true;
    if (!only && autoEnter(d['id']!)) {
      // equipo propio: entra sin que nadie tenga que aceptar (queda avisado y anotado)
      Trace.add('lejos', '$name entra sin preguntar (equipo propio)');
      Notifier.showAlways('🌐 $name entró', 'Conexión completa sin preguntar (lo tenés como equipo propio)');
    } else if (!only) {
      Notifier.showAlways('🌐 $name quiere conectarse', 'Abrí WiFiDrop para dejarlo entrar');
      if (!await _askFull(name)) {
        await FireLite.put('rv/$rid/answer', {'nonce': nonce, 'denied': true});
        return;
      }
    }
    try {
      final pc = await createPeerConnection(await RemoteSessions.iceConfig());
      final dcReady = Completer<RTCDataChannel>();
      DataChannelLink? link;
      pc.onDataChannel = (dc) {
        link ??= DataChannelLink(dc);
        if (!dcReady.isCompleted) dcReady.complete(dc);
      };
      final offer = call['offer'] as Map;
      await pc.setRemoteDescription(RTCSessionDescription('${offer['sdp']}', '${offer['type']}'));
      await pc.setLocalDescription(await pc.createAnswer({}));
      final answer = await RemoteSessions.gathered(pc);
      await FireLite.put('rv/$rid/answer', {'nonce': nonce, 'sdp': answer?.sdp, 'type': answer?.type});
      final dc = await dcReady.future.timeout(const Duration(seconds: 40));
      await RemoteSessions.whenOpen(dc);
      await RemoteSessions.startSession(true, pc, dc, only ? 5 : 60, link: link, limited: only);
      unawaited(FireLite.delete('rv/$rid/call'));
      Trace.add('lejos', 'conexión con $name: canal abierto');
    } catch (e) {
      Trace.add('lejos', 'conexión que pidió $name: FALLÓ ($e)');
      _toast('No se pudo conectar con $name');
    }
  }

  // ---------------- llamar ----------------

  /// Llama a un equipo de confianza. Devuelve null si conectó, o el motivo si no.
  static Future<bool> _askFull(String name) async {
    final ctx = LiveAlerts.navKey.currentContext;
    if (ctx == null) return false;
    final ok = await showDialog<bool>(
      context: ctx,
      barrierDismissible: false,
      builder: (c) => AlertDialog(
        icon: const Icon(Icons.public_rounded, size: 40),
        title: Text('¿Dejar entrar a $name?'),
        content: Text('$name quiere conectarse desde otro lugar para mandar archivos, chatear y jugar.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('No')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Dejar entrar')),
        ],
      ),
    ).timeout(const Duration(seconds: 80), onTimeout: () {
      LiveAlerts.navKey.currentState?.maybePop();
      return null;
    });
    return ok == true;
  }

  /// Pasar una conexión «solo llamadas» a conexión completa: el otro tiene que aceptar.
  static Future<void> upgrade(RemoteSession s) => s.tunnel.sendControl({'full': 'ask'});

  static Future<String?> call(String id, void Function(String) onStatus, {bool callOnly = false}) async {
    final d = devices.where((x) => x['id'] == id).firstOrNull;
    if (d == null) return 'Ese equipo ya no es de confianza.';
    final rid = _rid(d['secret']!);
    final nonce = '${DateTime.now().microsecondsSinceEpoch}${Random().nextInt(1 << 20)}';
    onStatus('Llamando a ${d['name']}…');
    Trace.add('lejos', 'conectar con ${d['name']}${callOnly ? ' (solo llamada)' : ''}: empieza');
    String out(String msg) {
      Trace.add('lejos', 'conectar con ${d['name']}: $msg');
      return msg;
    }

    try {
      await FireLite.signIn();
      final pc = await createPeerConnection(await RemoteSessions.iceConfig());
      final dc = await pc.createDataChannel('wifidrop', RTCDataChannelInit()..ordered = true);
      final link = DataChannelLink(dc);
      await pc.setLocalDescription(await pc.createOffer({}));
      final offer = await RemoteSessions.gathered(pc);
      await FireLite.delete('rv/$rid/answer');
      if (!await FireLite.put('rv/$rid/call', {
        'from': appState.me.id,
        'nonce': nonce,
        'at': DateTime.now().millisecondsSinceEpoch,
        if (callOnly) 'only': true,
        'offer': {'sdp': offer?.sdp, 'type': offer?.type},
      })) {
        await pc.close();
        return out('No se pudo llamar. ¿Hay internet?');
      }
      onStatus('Buscando a ${d['name']}…');
      Map? answer;
      for (var i = 0; i < 60 && answer == null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 1500));
        final a = await FireLite.get('rv/$rid/answer');
        if (a is Map && '${a['nonce']}' == nonce) answer = a;
      }
      if (answer == null) {
        await pc.close();
        await FireLite.delete('rv/$rid/call');
        return out('${d['name']} no respondió. ¿Tiene WiFiDrop abierto?');
      }
      if (answer['denied'] == true) {
        await pc.close();
        return out('${d['name']} no aceptó la conexión.');
      }
      await pc.setRemoteDescription(RTCSessionDescription('${answer['sdp']}', '${answer['type']}'));
      onStatus('Conectando…');
      await RemoteSessions.whenOpen(dc);
      await RemoteSessions.startSession(false, pc, dc, callOnly ? 5 : 60, link: link, limited: callOnly);
      Trace.add('lejos', 'conectar con ${d['name']}: canal abierto');
      return null;
    } catch (e) {
      Trace.add('lejos', 'conectar con ${d['name']}: FALLÓ ($e)');
      return 'No se pudo conectar. Puede ser la red de alguno de los dos.';
    }
  }

  /// Llamada de voz o video a un contacto que está lejos: se conecta (si hace falta) y lo llama.
  static Future<String?> ring(BuildContext context, String id, {required bool video, required void Function(String) onStatus}) async {
    if (RemoteSessions.of(id) == null) {
      final err = await call(id, onStatus, callOnly: true);
      if (err != null) return err;
    }
    // esperar a que se presente (unos segundos) para poder llamarlo
    for (var i = 0; i < 40; i++) {
      final p = appState.peers[id];
      if (p != null && appState.isTrusted(id)) {
        if (!p.has('call')) return '${p.name} tiene una versión que no sabe recibir llamadas.';
        if (!context.mounted) return null;
        await Calls.start(context, [p], video: video);
        return null;
      }
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    Trace.add('lejos', 'llamar: el canal abrió pero el otro no se presentó a tiempo (en mi lista: ${appState.peers[id] != null ? 'sí' : 'no'}, con clave: ${appState.isTrusted(id) ? 'sí' : 'no'})');
    return 'Se conectó, pero no se pudo iniciar la llamada. Probá de nuevo.';
  }
}
