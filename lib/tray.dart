import 'dart:io';

import 'package:flutter/services.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';

import 'main.dart';
import 'net_util.dart';
import 'notifier.dart';

/// Windows: ícono junto al reloj. Al cerrar la ventana, WiFiDrop sigue recibiendo ahí.
class Tray with TrayListener, WindowListener {
  static final instance = Tray._();
  Tray._();

  bool _ready = false;
  bool _warned = false;
  String _menuKey = '';

  Future<void> init() async {
    if (!Platform.isWindows || _ready) return;
    try {
      await trayManager.setIcon('assets/tray.ico');
      await trayManager.setToolTip('WiFiDrop');
      await _menu();
      trayManager.addListener(this);
      windowManager.addListener(this);
      await windowManager.setPreventClose(appState.closeToTray);
      appState.addListener(_onState);
      _ready = true;
    } catch (_) {}
  }

  /// El menú cambia cuando aparecen o se van equipos emparejados.
  void _onState() {
    windowManager.setPreventClose(appState.closeToTray).catchError((_) {});
    _menu();
  }

  Future<void> _menu() async {
    final paired = [
      for (final p in appState.peerList)
        if (!p.web && appState.isTrusted(p.id) && !appState.identityChanged(p)) p
    ];
    final key = paired.map((p) => '${p.id}${p.name}').join('|');
    if (key == _menuKey && _ready) return;
    _menuKey = key;
    await trayManager.setContextMenu(Menu(items: [
      MenuItem(key: 'open', label: 'Abrir WiFiDrop'),
      MenuItem(key: 'folder', label: 'Abrir carpeta de recibidos'),
      if (paired.isNotEmpty)
        MenuItem.submenu(
          label: 'Mandar lo copiado a…',
          submenu: Menu(items: [for (final p in paired) MenuItem(key: 'clip:${p.id}', label: p.name)]),
        ),
      MenuItem.separator(),
      MenuItem(key: 'quit', label: 'Salir de WiFiDrop'),
    ]));
  }

  @override
  void onTrayIconMouseDown() => Notifier.bringToFront();

  @override
  void onTrayIconRightMouseDown() => trayManager.popUpContextMenu();

  @override
  Future<void> onTrayMenuItemClick(MenuItem item) async {
    final k = item.key ?? '';
    if (k == 'open') {
      await Notifier.bringToFront();
    } else if (k == 'folder') {
      await Invite.openFolder(appState.saveDir.path);
    } else if (k.startsWith('clip:')) {
      final p = appState.peers[k.substring(5)];
      final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '';
      if (p == null || text.isEmpty) {
        Notifier.showAlways('WiFiDrop', text.isEmpty ? 'No hay texto copiado' : 'Ese equipo ya no está conectado');
        return;
      }
      final ok = await client.sendClipboard(p, text);
      Notifier.showAlways('📋 ${ok ? 'Enviado a ${p.name}' : 'No se pudo mandar a ${p.name}'}',
          text.length > 60 ? '${text.substring(0, 60)}…' : text);
    } else if (k == 'quit') {
      await quit();
    }
  }

  /// Cerrar del todo.
  static Future<void> quit() async {
    try {
      discovery.stop();
      await trayManager.destroy();
      await windowManager.setPreventClose(false);
    } catch (_) {}
    exit(0);
  }

  @override
  Future<void> onWindowClose() async {
    if (!appState.closeToTray) return;
    await windowManager.hide();
    if (!_warned) {
      _warned = true;
      Notifier.showAlways('WiFiDrop sigue funcionando', 'Está junto al reloj. Para cerrarlo del todo: clic derecho → Salir.');
    }
  }
}
