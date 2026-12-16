import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'aliases.dart';
import 'chat_page.dart';
import 'cleaner_page.dart';
import 'far_trust.dart';
import 'games_page.dart';
import 'live_room.dart';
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
  static Timer? _later;

  static void init() {
    if (!Platform.isAndroid) return;
    Aliases.changed.addListener(schedule);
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
        if (favs.length >= 4 || id.isEmpty || id == appState.me.id || !seen.add(id)) return;
        favs.add({'id': id, 'name': Aliases.name(id) ?? name, 'photo': photoFor(id) ?? ''});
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
      final data = jsonEncode({
        'dark': isDarkPalette,
        'colors': [for (final c in currentColors.colors) c.toARGB32()],
        'favs': favs,
      });
      if (data == _last) return;
      _last = data;
      await _ch.invokeMethod('widgetData', data);
    } catch (_) {}
  }

  /// Tocaron algo en el widget.
  static Future<void> act(String q, AppState state) async {
    final nav = LiveAlerts.navKey.currentState;
    try {
      if (q == 'file' || q == 'photo') {
        final picked = await FilePicker.pickFiles(type: q == 'photo' ? FileType.image : FileType.any);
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
        nav?.push(MaterialPageRoute(builder: (_) => ChatPage(peerId: q.substring(5))));
      }
    } catch (_) {}
  }
}
