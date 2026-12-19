import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'aliases.dart';
import 'calls.dart';
import 'chat_page.dart';
import 'cleaner_page.dart';
import 'far_page.dart';
import 'far_trust.dart';
import 'games_page.dart';
import 'live_room.dart';
import 'looks.dart';
import 'main.dart';
import 'notes.dart';
import 'pending.dart';
import 'state.dart';
import 'transfer.dart';
import 'widgets.dart';

/// El widget de la pantalla de inicio (Android): la app le manda los colores del tema y los
/// contactos más recientes, y atiende lo que se toca en él.
class HomeWidget {
  static const _ch = MethodChannel('wifidrop/net');
  static String _last = '';
  static int _lastAt = 0;
  static Timer? _later;

  /// Contactos fijados a mano (van primero, en este orden).
  static List<String> pinned = [];
  static const maxFavs = 4;

  static bool isPinned(String id) => pinned.contains(id);

  static Future<void> togglePin(String id) async {
    if (!pinned.remove(id)) {
      if (pinned.length >= maxFavs) pinned.removeAt(0);
      pinned.add(id);
    }
    try {
      (await SharedPreferences.getInstance()).setStringList('widgetFavs', pinned);
    } catch (_) {}
    await push();
  }

  /// Todos los contactos conocidos: {id: nombre}, primero los conectados.
  static Map<String, String> known() {
    final m = <String, String>{};
    for (final p in appState.peers.values) {
      if (!p.web && p.id != appState.me.id) m[p.id] = p.name;
    }
    for (final d in FarTrust.sorted) {
      final id = d['id'] ?? '';
      if (id.isNotEmpty) m.putIfAbsent(id, () => Aliases.name(id) ?? d['name'] ?? '');
    }
    for (final p in Pending.offline) {
      m.putIfAbsent(p.id, () => p.name);
    }
    return m;
  }

  /// Pantalla para elegir cuáles van fijos en el widget.
  static Future<void> choose(BuildContext context) => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (sheet) => StatefulBuilder(builder: (sheet, setSheet) {
          final all = known();
          return SafeArea(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: MediaQuery.of(sheet).size.height * .75),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Text('Contactos del widget', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                    Text('Los que elijas (hasta $maxFavs) van primero dentro de su grupo. En el widget se ven todos, de a tandas con las flechitas: primero los conectados.', style: TextStyle(color: kMuted, fontSize: 13)),
                  ]),
                ),
                if (all.isEmpty) Padding(padding: const EdgeInsets.all(24), child: Text('Todavía no hay contactos conocidos.', style: TextStyle(color: kMuted))),
                Flexible(
                  child: ListView(shrinkWrap: true, children: [
                    for (final e in all.entries)
                      CheckboxListTile(
                        value: isPinned(e.key),
                        secondary: Avatar(id: e.key, type: appState.peers[e.key]?.type ?? DeviceType.phone, size: 40),
                        title: Text(e.value.isEmpty ? 'Contacto' : e.value),
                        subtitle: Text(appState.peers.containsKey(e.key) ? (appState.peers[e.key]!.ip == '127.0.0.1' ? 'Conectado, lejos' : 'Conectado, en esta red') : (FarTrust.available(e.key) ? 'Lejos, disponible' : 'Sin conexión'), style: TextStyle(color: kMuted)),
                        onChanged: (_) async {
                          await togglePin(e.key);
                          setSheet(() {});
                        },
                      ),
                  ]),
                ),
              ]),
            ),
          );
        }),
      );

  static void init() {
    if (!Platform.isAndroid) return;
    SharedPreferences.getInstance().then((p) {
      pinned = [...?p.getStringList('widgetFavs')];
      schedule();
    }).catchError((_) {});
    Aliases.changed.addListener(schedule);
    FarTrust.changed.addListener(schedule);
    Timer.periodic(const Duration(seconds: 45), (_) => schedule()); // los de lejos cambian sin avisar
    appState.addListener(schedule);
    schedule();
  }

  /// Avisar al widget, sin apurarse (los cambios vienen de a muchos).
  static void schedule() {
    if (!Platform.isAndroid) return;
    _later ??= Timer(const Duration(seconds: 3), () {
      _later = null;
      push();
    });
  }

  static Future<void> push() async {
    if (!Platform.isAndroid) return;
    try {
      // primero los que están ahora, después los de lejos y al final los que se vieron hace poco
      final seen = <String>{};
      final favs = <Map<String, String>>[];
      void add(String id, String name) {
        if (favs.length >= 16 || id.isEmpty || id == appState.me.id || !seen.add(id)) return;
        final p = appState.peers[id];
        // en esta red, lejos (conectado por internet o disponible para llamar) o sin conexión
        final st = p != null ? (p.ip == '127.0.0.1' ? 'far' : 'lan') : (FarTrust.available(id) ? 'far' : 'off');
        favs.add({'id': id, 'name': Aliases.name(id) ?? name, 'photo': photoFor(id) ?? '', 'st': st});
      }

      final all = known();
      for (final id in pinned) {
        if (all.containsKey(id)) add(id, all[id]!);
      }
      for (final p in appState.peers.values) {
        if (!p.web) add(p.id, p.name);
      }
      for (final d in FarTrust.sorted) {
        add(d['id'] ?? '', d['name'] ?? '');
      }
      for (final p in Pending.offline) {
        add(p.id, p.name);
      }
      // primero los conectados en esta red, después los de lejos disponibles y al final los que no están
      // (dentro de cada grupo se respeta el orden: fijos primero)
      const rank = {'lan': 0, 'far': 1, 'off': 2};
      final order = {for (var i = 0; i < favs.length; i++) favs[i]['id']!: i};
      favs.sort((a, b) {
        final d = rank[a['st']]! - rank[b['st']]!;
        return d != 0 ? d : order[a['id']]! - order[b['id']]!;
      });
      final bl = buttonLooks[appState.lookButtons] ?? buttonLooks['redondo']!;
      final map = <String, dynamic>{
        'dark': isDarkPalette,
        'colors': [for (final c in currentColors.colors) c.toARGB32()],
        'favs': favs,
        // la forma de los botones del tema elegido
        'btn': {'r': bl.radius, 'g': bl.gradient, 'b': bl.border},
      };
      final data = jsonEncode(map);
      final now = DateTime.now().millisecondsSinceEpoch;
      // si no cambió nada, igual se avisa cada tanto: el widget muestra hace cuánto es el dato
      if (data == _last && now - _lastAt < 120000) return;
      _last = data;
      _lastAt = now;
      map['at'] = now;
      await _ch.invokeMethod('widgetData', jsonEncode(map));
    } catch (_) {}
  }

  /// Tocaron algo en el widget.
  static Future<void> act(String q, AppState state) async {
    // si la app se abrió recién por este toque, la pantalla todavía no está lista: esperarla un poco
    for (var i = 0; i < 40 && LiveAlerts.navKey.currentState == null; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    final nav = LiveAlerts.navKey.currentState;
    try {
      if (q == 'photo') {
        final f = await takePhoto();
        if (f != null) state.setPendingShare(PendingShare([f], null));
      } else if (q == 'file') {
        final picked = await FilePicker.pickFiles(type: FileType.any);
        final files = <OutFile>[];
        for (final f in picked) {
          final path = f.path;
          if (path == null) continue;
          try {
            files.add(await OutFile.fromPath(path, name: f.name));
          } catch (_) {}
        }
        if (files.isNotEmpty) state.setPendingShare(PendingShare(files, null));
      } else if (q == 'notes') {
        nav?.popUntil((r) => r.isFirst);
        Notes.shown.value = true;
      } else if (q == 'games') {
        nav?.push(MaterialPageRoute(builder: (_) => const GamesPage()));
      } else if (q == 'clean') {
        nav?.push(MaterialPageRoute(builder: (_) => const CleanerPage()));
      } else if (q.startsWith('peer:')) {
        final ctx = nav?.context;
        if (ctx != null && ctx.mounted) await _contact(ctx, q.substring(5));
      }
    } catch (_) {}
  }

  /// Saca una foto con la cámara del teléfono (null si se canceló o no dieron permiso).
  static Future<OutFile?> takePhoto() async {
    try {
      final path = await _ch.invokeMethod<String>('takePhoto');
      return path == null ? null : await OutFile.fromPath(path);
    } catch (_) {
      return null;
    }
  }

  /// La pantalla principal presta su forma de enviar (con compresión, avisos y pendientes).
  static Future<void> Function(String peerId, List<OutFile> files)? sendTo;
  static Future<void> Function(String peerId)? pickFor;

  /// Tocaron un contacto del widget: qué hacer con él.
  static Future<void> _contact(BuildContext context, String id) async {
    final nav = Navigator.of(context);
    await showModalBottomSheet<void>(
      context: context,
      builder: (sheet) => ListenableBuilder(
        // al abrir la app desde el widget, enterarse de quién está lleva unos segundos: la hoja se pone al día sola
        listenable: Listenable.merge([appState, FarTrust.changed]),
        builder: (sheet, _) {
          final peer = appState.peers[id];
          final name = peer?.name ?? Aliases.name(id) ?? FarTrust.devices.where((d) => d['id'] == id).map((d) => d['name']).firstOrNull ?? 'Contacto';
          final calls = Calls.callable([id]);
          final far = peer == null && FarTrust.isTrusted(id);
          final farOn = far && FarTrust.available(id);
          void farDo(String pick) {
            Navigator.pop(sheet);
            farAction(nav.context, id, name, pick);
          }

          return SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: Avatar(id: id, type: peer?.type ?? DeviceType.phone, size: 44),
            title: Text(name, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
            subtitle: Text(
                peer != null
                    ? (peer.ip == '127.0.0.1' ? 'Conectado, lejos' : 'Conectado, en esta red')
                    : (farOn ? 'Lejos, disponible' : (far ? 'Lejos: no está disponible ahora (buscando…)' : 'No está conectado ahora')),
                style: TextStyle(color: peer != null || farOn ? kOk : kMuted)),
          ),
          if (farOn) ...[
            ListTile(leading: const Icon(Icons.call_rounded), title: const Text('Llamar'), onTap: () => farDo('voz')),
            ListTile(leading: const Icon(Icons.videocam_rounded), title: const Text('Videollamada'), onTap: () => farDo('video')),
            ListTile(leading: const Icon(Icons.folder_open_rounded), title: const Text('Ver sus archivos'), onTap: () => farDo('files')),
            if (FarTrust.devices.any((d) => d['id'] == id && (d['type'] == null || parseType(d['type']) == DeviceType.desktop)))
              ListTile(leading: const Icon(Icons.mouse_rounded), title: const Text('Controlar'), onTap: () => farDo('control')),
            ListTile(leading: const Icon(Icons.link_rounded), title: const Text('Conectar del todo'), onTap: () => farDo('link')),
          ],
          if (peer != null && !peer.web && peer.has('games'))
            ListTile(
              leading: const Icon(Icons.sports_esports_rounded),
              title: const Text('Jugar'),
              onTap: () {
                Navigator.pop(sheet);
                nav.push(MaterialPageRoute(builder: (_) => GamesPage(rival: id)));
              },
            ),
          if (peer != null && pickFor != null)
            ListTile(
              leading: const Icon(Icons.attach_file_rounded),
              title: const Text('Enviar archivo'),
              onTap: () {
                Navigator.pop(sheet);
                pickFor!(id);
              },
            ),
          if (peer != null && sendTo != null)
            ListTile(
              leading: const Icon(Icons.photo_camera_rounded),
              title: const Text('Sacar una foto y enviarla'),
              onTap: () async {
                Navigator.pop(sheet);
                final f = await takePhoto();
                if (f != null) await sendTo!(id, [f]);
              },
            ),
          if (calls.isNotEmpty) ...[
            ListTile(
              leading: const Icon(Icons.call_rounded),
              title: const Text('Llamar'),
              onTap: () {
                Navigator.pop(sheet);
                Calls.start(nav.context, calls, video: false);
              },
            ),
            ListTile(
              leading: const Icon(Icons.videocam_rounded),
              title: const Text('Videollamada'),
              onTap: () {
                Navigator.pop(sheet);
                Calls.start(nav.context, calls, video: true);
              },
            ),
          ],
          ListTile(
            leading: Icon(isPinned(id) ? Icons.push_pin_rounded : Icons.push_pin_outlined),
            title: Text(isPinned(id) ? 'Quitar de los fijos del widget' : 'Dejar fijo en el widget'),
            onTap: () {
              Navigator.pop(sheet);
              togglePin(id);
            },
          ),
          ListTile(
            leading: const Icon(Icons.chat_bubble_rounded),
            title: Text(far && !farOn ? 'Dejarle un mensaje' : 'Chat'),
            onTap: () {
              // a los de lejos: se conecta solo, o el mensaje queda en espera si no está
              if (far) {
                farDo('chat');
                return;
              }
              Navigator.pop(sheet);
              nav.push(MaterialPageRoute(builder: (_) => ChatPage(peerId: id, onAttach: pickFor)));
            },
          ),
          const SizedBox(height: 8),
        ]),
      );
        },
      ),
    );
  }
}
