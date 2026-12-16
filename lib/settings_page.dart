import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'aliases.dart';
import 'home_widget.dart';
import 'android_bg.dart';
import 'app_lock.dart';
import 'main.dart';
import 'net_util.dart';
import 'phone_link.dart';
import 'stats_page.dart';
import 'security.dart';
import 'sync_page.dart';
import 'screenshot.dart';
import 'version.dart';
import 'widgets.dart';


/// Primeros 8 caracteres de una huella (sin fallar si es más corta).
String _short(String? fp) => (fp ?? '').length <= 8 ? (fp ?? '') : fp!.substring(0, 8);

class SettingsPage extends StatefulWidget {
  final Future<void> Function() onRename;
  const SettingsPage({super.key, required this.onRename});
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  List<String> _ips = [];

  @override
  void initState() {
    super.initState();
    NetworkInterface.list(type: InternetAddressType.IPv4).then((list) {
      if (!mounted) return;
      setState(() => _ips = [for (final i in list) for (final a in i.addresses) if (!a.isLoopback) a.address]);
    }).catchError((_) {});
  }

  void _toast(String text, {bool error = false}) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      behavior: SnackBarBehavior.floating,
      backgroundColor: kCard2,
      content: Row(children: [
        Icon(error ? Icons.error_outline_rounded : Icons.check_circle_rounded, color: error ? kDanger : kOk),
        const SizedBox(width: 12),
        Expanded(child: Text(text, style: TextStyle(color: kText))),
      ]),
    ));
  }

  Future<void> _chooseFolder() async {
    final path = await FilePicker.getDirectoryPath();
    if (path == null || !mounted) return;
    final ok = await appState.setSaveDir(path);
    if (!mounted) return;
    if (ok) {
      _toast('Carpeta guardada');
    } else {
      _toast(
        Platform.isAndroid
            ? 'Android no permite guardar ahí. Elegí una carpeta dentro de Descargas o Documentos.'
            : 'No se puede escribir en esa carpeta.',
        error: true,
      );
    }
  }

  // Material (no un Container con color) para que se vean los efectos al tocar las opciones
  Widget _section(IconData icon, String title, List<Widget> children) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Material(
          color: kCard.withValues(alpha: .72),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22), side: BorderSide(color: kGlassBorder)),
          clipBehavior: Clip.antiAlias,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                GradientIcon(icon, size: 26),
                const SizedBox(width: 10),
                Expanded(child: Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16))),
              ]),
              const SizedBox(height: 12),
              ...children,
            ]),
          ),
        ),
      );

  Widget _squareButton(IconData icon, String label, VoidCallback? onTap, {Color? color}) => Expanded(
        child: Material(
          color: kCard2.withValues(alpha: .7),
          borderRadius: BorderRadius.circular(18),
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Column(children: [
                Icon(icon, size: 34, color: onTap == null ? kMuted : (color ?? kAccent)),
                const SizedBox(height: 4),
                Text(label, style: TextStyle(color: kMuted, fontSize: 12)),
              ]),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: const GradientIcon(Icons.settings_rounded, size: 30),
        centerTitle: true,
      ),
      body: ListenableBuilder(
        listenable: appState,
        builder: (context, _) {
          final isDefault = appState.saveDir.path == appState.defaultSaveDir;
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 600),
              child: ListView(padding: const EdgeInsets.all(16), children: [
                // Este dispositivo
                Material(
                  color: kCard.withValues(alpha: .72),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22), side: BorderSide(color: kGlassBorder)),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(22),
                    onTap: widget.onRename,
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Row(children: [
                        GestureDetector(
                          onTap: () async {
                            final act = Profiles.myPath == null
                                ? 'pick'
                                : await showModalBottomSheet<String>(
                                    context: context,
                                    builder: (c) => SafeArea(
                                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                                        ListTile(leading: const Icon(Icons.photo_rounded), title: const Text('Cambiar mi foto'), onTap: () => Navigator.pop(c, 'pick')),
                                        ListTile(leading: const Icon(Icons.delete_outline_rounded), title: const Text('Sacar mi foto'), onTap: () => Navigator.pop(c, 'clear')),
                                      ]),
                                    ),
                                  );
                            if (act == 'pick' && await Profiles.pickMine()) appState.myPhotoChanged();
                            if (act == 'clear') {
                              await Profiles.clearMine();
                              appState.myPhotoChanged();
                            }
                          },
                          child: Stack(children: [
                            Avatar(id: appState.me.id, type: appState.me.type, size: 64),
                            const Positioned(right: 0, bottom: 0, child: CircleAvatar(radius: 11, child: Icon(Icons.photo_camera_rounded, size: 13))),
                          ]),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Text(appState.me.name, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
                        ),
                        Icon(Icons.edit_rounded, color: kMuted),
                      ]),
                    ),
                  ),
                ),
                const SizedBox(height: 14),

                // Carpeta de recepción
                _section(Icons.folder_rounded, 'Archivos recibidos', [
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(color: kBg, borderRadius: BorderRadius.circular(14)),
                    child: SelectableText(appState.saveDir.path, style: const TextStyle(fontSize: 14)),
                  ),
                  const SizedBox(height: 12),
                  Row(children: [
                    _squareButton(Icons.drive_folder_upload_rounded, 'Cambiar', _chooseFolder),
                    const SizedBox(width: 10),
                    _squareButton(Icons.folder_open_rounded, 'Abrir', () async {
                      if (!await Invite.openFolder(appState.saveDir.path)) {
                        _toast('No se pudo abrir: buscala en tu administrador de archivos', error: true);
                      }
                    }),
                    const SizedBox(width: 10),
                    _squareButton(Icons.restart_alt_rounded, 'Restaurar', isDefault ? null : appState.resetSaveDir),
                  ]),
                ]),

                // Captura rápida (solo Windows)
                if (Platform.isWindows)
                  _section(Icons.screenshot_monitor_rounded, 'Captura rápida', [
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      secondary: const Icon(Icons.keyboard_rounded, size: 30),
                      title: Text('Atajo ${ScreenCapture.shortcutLabel}'),
                      subtitle: Text('Captura la pantalla y la envía, aunque WiFiDrop esté minimizado',
                          style: TextStyle(color: kMuted)),
                      value: appState.captureHotkey,
                      onChanged: (v) async {
                        await appState.setCaptureHotkey(v);
                        await ScreenCapture.setHotkey(v, () async {
                          final path = await ScreenCapture.capture();
                          if (path != null) appState.emitCapture(path);
                        });
                      },
                    ),
                    const SizedBox(height: 6),
                    Row(children: [
                      Icon(Icons.send_rounded, color: kMuted),
                      const SizedBox(width: 12),
                      const Text('Enviar a'),
                      const SizedBox(width: 12),
                      Expanded(
                        child: DropdownButton<String?>(
                          isExpanded: true,
                          value: appState.peers.containsKey(appState.captureTarget) ? appState.captureTarget : null,
                          items: [
                            const DropdownMenuItem<String?>(
                                value: null, child: Text('Automático (el único conectado, si no pregunta)')),
                            for (final p in appState.peerList.where((p) => !p.web))
                              DropdownMenuItem<String?>(value: p.id, child: Text(p.name)),
                          ],
                          onChanged: appState.setCaptureTarget,
                        ),
                      ),
                    ]),
                  ]),

                // Carpetas compartidas (las pueden explorar los emparejados)
                _section(Icons.folder_shared_rounded, 'Carpetas compartidas', [
                  Text('Tus dispositivos emparejados pueden ver estas carpetas y bajar lo que quieran (botón Explorar). '
                      'El candado 🔒 permite además que suban, renombren y borren.',
                      style: TextStyle(color: kMuted, fontSize: 13)),
                  for (final sh in appState.shares)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const GradientIcon(Icons.folder_rounded, size: 28),
                      title: Text(sh['name'] ?? ''),
                      subtitle: Text(sh['path'] ?? '', maxLines: 1, overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: kMuted, fontSize: 12)),
                      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                        IconButton(
                          tooltip: sh['write'] == 'true'
                              ? 'Los emparejados pueden subir, renombrar y borrar'
                              : 'Solo lectura (tocá para permitir modificar)',
                          icon: Icon(sh['write'] == 'true' ? Icons.edit_note_rounded : Icons.lock_rounded,
                              color: sh['write'] == 'true' ? const Color(0xFFF59E0B) : kMuted),
                          onPressed: () => appState.setShareWritable(sh['id']!, sh['write'] != 'true'),
                        ),
                        IconButton(
                          tooltip: 'Dejar de compartir',
                          icon: Icon(Icons.remove_circle_outline_rounded, color: kDanger),
                          onPressed: () => appState.removeShare(sh['id']!),
                        ),
                      ]),
                    ),
                  const SizedBox(height: 8),
                  Row(children: [
                    if (Platform.isAndroid) ...[
                      _squareButton(
                          Icons.photo_camera_rounded,
                          'Cámara',
                          appState.isShared('/storage/emulated/0/DCIM/Camera')
                              ? null // ya está compartida
                              : () async {
                                  await Invite.requestMediaPermission();
                                  await appState.addShare('/storage/emulated/0/DCIM/Camera', name: 'Cámara');
                                }),
                      const SizedBox(width: 10),
                    ],
                    _squareButton(Icons.create_new_folder_rounded, 'Agregar carpeta', () async {
                      await Invite.requestMediaPermission();
                      final dir = await FilePicker.getDirectoryPath();
                      if (dir != null && !await appState.addShare(dir)) _toast('Esa carpeta ya está compartida', error: true);
                    }),
                  ]),
                  if (Platform.isAndroid)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text('En Android solo se ven fotos, videos y audios de otras carpetas (regla del sistema).',
                          style: TextStyle(color: kMuted, fontSize: 12)),
                    ),
                ]),

                // Equipos como uno solo
                _section(Icons.devices_rounded, 'Equipos unidos (emparejados)', [
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    secondary: const Icon(Icons.content_paste_go_rounded, size: 30),
                    title: const Text('Portapapeles automático'),
                    subtitle: Text(
                        Platform.isAndroid
                            ? 'Lo que copiás acá se pega en el otro equipo. En el celular, solo con WiFiDrop abierto (regla de Android).'
                            : 'Lo que copiás acá queda listo para pegar en tus equipos emparejados',
                        style: TextStyle(color: kMuted)),
                    value: appState.autoClip,
                    onChanged: appState.setAutoClip,
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    secondary: const Icon(Icons.cleaning_services_rounded, size: 30),
                    title: const Text('Permitir limpieza a distancia'),
                    subtitle: Text('Tus equipos emparejados pueden borrar temporales y cachés de este (nunca tus archivos)',
                        style: TextStyle(color: kMuted)),
                    value: appState.allowRemoteClean,
                    onChanged: appState.setAllowRemoteClean,
                  ),
                  if (Platform.isWindows)
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      secondary: const Icon(Icons.manage_search_rounded, size: 30),
                      title: const Text('Permitir buscar en mis carpetas'),
                      subtitle: Text(
                          'Tus equipos emparejados pueden buscar y bajar archivos de Escritorio, Documentos, Descargas, Imágenes, Videos y Música (solo leer: nunca cambiar ni borrar)',
                          style: TextStyle(color: kMuted)),
                      value: appState.allowFind,
                      onChanged: appState.setAllowFind,
                    ),
                  if (Platform.isWindows)
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      secondary: const Icon(Icons.power_settings_new_rounded, size: 30),
                      title: const Text('Permitir apagar y bloquear a distancia'),
                      subtitle: Text('Tus equipos emparejados pueden bloquear, suspender, apagar o reiniciar esta PC y cambiar el volumen',
                          style: TextStyle(color: kMuted)),
                      value: appState.allowPower,
                      onChanged: appState.setAllowPower,
                    ),
                  if (Platform.isWindows)
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      secondary: const Icon(Icons.push_pin_rounded, size: 30),
                      title: const Text('Al cerrar, seguir junto al reloj'),
                      subtitle: Text('La ventana se oculta y WiFiDrop sigue recibiendo. Para salir: clic derecho en el ícono → Salir.',
                          style: TextStyle(color: kMuted)),
                      value: appState.closeToTray,
                      onChanged: appState.setCloseToTray,
                    ),
                  if (Platform.isWindows)
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      secondary: const Icon(Icons.mouse_rounded, size: 30),
                      title: const Text('Permitir control a distancia'),
                      subtitle: Text('Tus celulares y PCs emparejados pueden ver esta pantalla y manejar el mouse y el teclado',
                          style: TextStyle(color: kMuted)),
                      value: appState.allowRemote,
                      onChanged: appState.setAllowRemote,
                    ),
                  if (Platform.isAndroid) ...[
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      secondary: const Icon(Icons.notifications_rounded, size: 30),
                      title: const Text('Mostrar mis notificaciones en la PC'),
                      subtitle: Text('WhatsApp, llamadas, mails… en tus PC emparejadas', style: TextStyle(color: kMuted)),
                      value: appState.forwardNotifs,
                      onChanged: (v) async {
                        await appState.setForwardNotifs(v);
                        if (v && !await PhoneLink.notifAccessEnabled()) await PhoneLink.openNotifAccess();
                        if (mounted) setState(() {});
                      },
                    ),
                    if (appState.forwardNotifs)
                      FutureBuilder<bool>(
                        future: PhoneLink.notifAccessEnabled(),
                        builder: (context, snap) => snap.data == false
                            ? ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: const Icon(Icons.warning_rounded, color: Color(0xFFF59E0B)),
                                title: const Text('Falta darle acceso a las notificaciones'),
                                trailing: FilledButton(
                                  onPressed: () async {
                                    await PhoneLink.openNotifAccess();
                                    await Future<void>.delayed(const Duration(seconds: 2));
                                    if (mounted) setState(() {});
                                  },
                                  child: const Text('Permitir'),
                                ),
                              )
                            : const SizedBox(),
                      ),
                    if (appState.forwardNotifs && appState.seenNotifApps.isNotEmpty) ...[
                      Padding(
                        padding: const EdgeInsets.only(top: 4, bottom: 4),
                        child: Text('Apps (apagá las que no quieras ver en la PC):',
                            style: TextStyle(color: kMuted, fontSize: 13)),
                      ),
                      for (final e in (appState.seenNotifApps.entries.toList()..sort((a, b) => a.value.compareTo(b.value))))
                        SwitchListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text(e.value),
                          value: !appState.mutedApps.contains(e.key),
                          onChanged: (v) => appState.setAppMuted(e.key, !v),
                        ),
                    ],
                  ],
                ]),

                // Sincronizar carpetas
                Material(
                  color: kCard.withValues(alpha: .72),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22), side: BorderSide(color: kGlassBorder)),
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                    leading: const GradientIcon(Icons.sync_rounded, size: 30),
                    title: const Text('Sincronizar carpetas', style: TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: Text(
                        appState.syncs.isEmpty ? 'Mantener carpetas iguales entre equipos' : '${appState.syncs.length} configuradas',
                        style: TextStyle(color: kMuted)),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SyncPage())),
                  ),
                ),
                const SizedBox(height: 14),

                Material(
                  color: kCard.withValues(alpha: .72),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22), side: BorderSide(color: kGlassBorder)),
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                    leading: const GradientIcon(Icons.bar_chart_rounded, size: 30),
                    title: const Text('Estadísticas de uso', style: TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: Text('Cuánto enviaste y recibiste; limpiar recibidos viejos', style: TextStyle(color: kMuted)),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const StatsPage())),
                  ),
                ),
                const SizedBox(height: 14),
                if (Platform.isAndroid) ...[
                  Card(
                    elevation: 0,
                    color: kCard.withValues(alpha: .72),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22), side: BorderSide(color: kGlassBorder)),
                    child: ListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                      leading: const GradientIcon(Icons.widgets_rounded, size: 30),
                      title: const Text('Contactos del widget', style: TextStyle(fontWeight: FontWeight.w700)),
                      subtitle: Text('Elegir cuáles quedan fijos en el widget de la pantalla de inicio', style: TextStyle(color: kMuted)),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => HomeWidget.choose(context),
                    ),
                  ),
                  const SizedBox(height: 14),
                ],

                // Seguridad: emparejados y modo estricto
                _section(Icons.verified_user_rounded, 'Seguridad y emparejamiento', [
                  Row(children: [
                    Icon(Icons.lock_rounded, size: 18, color: kOk),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text('Lo que se manda entre apps WiFiDrop 1.8 o más nuevas va cifrado.',
                          style: TextStyle(color: kMuted, fontSize: 13)),
                    ),
                  ]),
                  const SizedBox(height: 6),
                  Text('Emparejá tus equipos con el escudo 🛡️ del panel de envío: los dos muestran el mismo '
                      'código de 6 dígitos. Los emparejados reciben sin preguntar ✓/✗.',
                      style: TextStyle(color: kMuted, fontSize: 13)),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    secondary: const Icon(Icons.gpp_good_rounded, size: 30),
                    title: const Text('Recibir solo de dispositivos emparejados'),
                    subtitle: Text('Bloquea al resto y al modo navegador', style: TextStyle(color: kMuted)),
                    value: appState.onlyPaired,
                    onChanged: appState.setOnlyPaired,
                  ),
                  if (appState.paired.isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text('Todavía no hay dispositivos emparejados.', style: TextStyle(color: kMuted)),
                    ),
                  for (final e in appState.paired.entries)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.verified_user_rounded, color: kOk),
                      title: Text(appState.peers[e.key]?.name ?? e.value['name'] ?? 'Dispositivo'),
                      subtitle: Text(
                          '${appState.peers.containsKey(e.key) ? 'Conectado' : 'Desconectado'} · huella ${_short(e.value['fp'])}…',
                          style: TextStyle(color: kMuted, fontSize: 12)),
                      trailing: IconButton(
                        tooltip: 'Desemparejar',
                        icon: Icon(Icons.link_off_rounded, color: kDanger),
                        onPressed: () => appState.removeTrusted(e.key),
                      ),
                    ),
                ]),

                // Apariencia
                _section(Icons.lock_rounded, 'Bloqueo de la app', [
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    secondary: const Icon(Icons.password_rounded, size: 30),
                    title: const Text('Pedir clave al abrir WiFiDrop'),
                    subtitle: Text(Platform.isAndroid ? 'Con una clave propia, o con la huella / el desbloqueo del teléfono. Se pide una vez cada vez que se abre.' : 'Con una clave propia. Se pide una vez cada vez que se abre.',
                        style: TextStyle(color: kMuted)),
                    value: AppLock.enabled,
                    onChanged: (v) async {
                      if (v) {
                        final pin = await AppLock.askNewPin(context);
                        if (pin != null) await AppLock.enable(pin);
                      } else {
                        await AppLock.disable();
                      }
                      if (mounted) setState(() {});
                    },
                  ),
                  if (AppLock.enabled && Platform.isAndroid)
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      secondary: const Icon(Icons.fingerprint_rounded, size: 30),
                      title: const Text('Entrar con la huella'),
                      subtitle: Text('O con el desbloqueo del teléfono, sin escribir la clave', style: TextStyle(color: kMuted)),
                      value: AppLock.biometric,
                      onChanged: (v) async {
                        await AppLock.setBiometric(v);
                        if (mounted) setState(() {});
                      },
                    ),
                ]),
                _section(Icons.palette_rounded, 'Apariencia', [
                  Row(children: [
                    _themeOption(Icons.brightness_auto_rounded, 'Automático', 'system'),
                    const SizedBox(width: 10),
                    _themeOption(Icons.light_mode_rounded, 'Claro', 'light'),
                    const SizedBox(width: 10),
                    _themeOption(Icons.dark_mode_rounded, 'Oscuro', 'dark'),
                  ]),
                  const SizedBox(height: 16),
                  Text('Colores', style: TextStyle(color: kMuted, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 8),
                  Wrap(spacing: 12, runSpacing: 12, children: [
                    for (final c in colorThemes)
                      Tooltip(
                        message: c.name,
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: () => appState.setColorTheme(c.id),
                          child: Column(mainAxisSize: MainAxisSize.min, children: [
                            AnimatedContainer(
                              duration: const Duration(milliseconds: 200),
                              width: 48,
                              height: 48,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                gradient: LinearGradient(
                                    begin: Alignment.topLeft, end: Alignment.bottomRight, colors: c.colors),
                                border: Border.all(
                                    color: appState.colorTheme == c.id ? kText : Colors.transparent, width: 3),
                              ),
                              child: appState.colorTheme == c.id
                                  ? const Icon(Icons.check_rounded, color: Colors.white, size: 26)
                                  : null,
                            ),
                            const SizedBox(height: 4),
                            Text(c.name, style: TextStyle(fontSize: 11, color: kMuted)),
                          ]),
                        ),
                      ),
                  ]),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    secondary: const Icon(Icons.wallpaper_rounded, size: 30),
                    title: const Text('Fondo liso'),
                    subtitle: Text('Sin la imagen de fondo: más simple y fácil de leer', style: TextStyle(color: kMuted)),
                    value: appState.plainBackground,
                    onChanged: appState.setPlainBackground,
                  ),
                ]),

                if (Platform.isAndroid) _section(Icons.signal_cellular_alt_rounded, 'Datos móviles usados', const [_MobileData()]),

                // Recepción
                _section(Icons.download_rounded, 'Recepción', [
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    secondary: const Icon(Icons.verified_rounded, size: 30),
                    title: const Text('Aceptar archivos automáticamente'),
                    subtitle: Text('Sin preguntar ✓ / ✗', style: TextStyle(color: kMuted)),
                    value: appState.autoAccept,
                    onChanged: appState.setAutoAccept,
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    secondary: const Icon(Icons.compress_rounded, size: 30),
                    title: const Text('Comprimir fotos y videos al enviar'),
                    subtitle: Text(
                        Platform.isAndroid
                            ? 'Fotos hasta 2048 px · Videos a 720p'
                            : 'Fotos hasta 2048 px (los videos se envían originales)',
                        style: TextStyle(color: kMuted)),
                    value: appState.compressMedia,
                    onChanged: appState.setCompressMedia,
                  ),
                  if (Platform.isAndroid)
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      secondary: const Icon(Icons.nightlight_round, size: 30),
                      title: const Text('Recibir en segundo plano'),
                      subtitle: Text('Sigue recibiendo con la app cerrada (aviso fijo)', style: TextStyle(color: kMuted)),
                      value: appState.backgroundMode,
                      onChanged: (v) async {
                        await appState.setBackgroundMode(v);
                        await AndroidBackground.setEnabled(v, keepAwake: appState.keepAwake);
                      },
                    ),
                  if (Platform.isAndroid && appState.backgroundMode)
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      secondary: const Icon(Icons.screen_lock_portrait_rounded, size: 30),
                      title: const Text('Seguir conectado con la pantalla apagada'),
                      subtitle: Text('Usa algo más de batería', style: TextStyle(color: kMuted)),
                      value: appState.keepAwake,
                      onChanged: (v) async {
                        await appState.setKeepAwake(v);
                        await AndroidBackground.setEnabled(true, keepAwake: v);
                      },
                    ),
                  if (Platform.isAndroid)
                    FutureBuilder<bool>(
                      future: AndroidBackground.isIgnoringBattery(),
                      builder: (context, snap) {
                        final ok = snap.data ?? true;
                        return ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(ok ? Icons.battery_charging_full_rounded : Icons.battery_alert_rounded,
                              size: 30, color: ok ? kOk : const Color(0xFFF59E0B)),
                          title: Text(ok ? 'Sin restricciones de batería' : 'Android limita a WiFiDrop con la pantalla apagada'),
                          subtitle: ok
                              ? null
                              : Text('Permitilo para que no se desconecte', style: TextStyle(color: kMuted)),
                          trailing: ok
                              ? null
                              : FilledButton(
                                  onPressed: () async {
                                    await AndroidBackground.requestIgnoreBattery();
                                    await Future<void>.delayed(const Duration(seconds: 2));
                                    if (mounted) setState(() {});
                                  },
                                  child: const Text('Permitir'),
                                ),
                        );
                      },
                    ),
                ]),

                // Información
                _section(Icons.info_outline_rounded, 'Información', [
                  _info(Icons.tag_rounded, 'Versión $appVersion'),
                  _info(appState.me.tlsPort > 0 ? Icons.lock_rounded : Icons.lock_open_rounded,
                      appState.me.tlsPort > 0
                          ? 'Cifrado activo · huella ${_short(Security.fingerprint)}…'
                          : 'Cifrado no disponible: ${Security.lastError ?? 'motivo desconocido'}'),
                  for (final ip in _ips) _info(Icons.lan_rounded, ip),
                  _info(Icons.devices_rounded, '${appState.peers.length} dispositivos conectados'),
                  for (final p in appState.peerList.where((p) => !p.web))
                    Padding(
                      padding: const EdgeInsets.only(left: 30, top: 2, bottom: 2),
                      child: Row(children: [
                        Icon(
                          p.versionDiff == 0
                              ? Icons.check_circle_rounded
                              : (p.versionDiff < 0 ? Icons.warning_rounded : Icons.arrow_circle_up_rounded),
                          size: 18,
                          color: p.versionDiff == 0 ? kOk : (p.versionDiff < 0 ? const Color(0xFFF59E0B) : kAccent),
                        ),
                        const SizedBox(width: 8),
                        Expanded(child: Text('${p.name} · ${p.versionLabel}', style: TextStyle(color: kMuted))),
                      ]),
                    ),
                  if (appState.latestVersion != null)
                    _info(Icons.system_update_rounded, 'Disponible: ${appState.latestVersion}'),
                ]),
              ]),
            ),
          );
        },
      ),
    );
  }

  Widget _themeOption(IconData icon, String label, String mode) {
    final selected = appState.themeMode == mode;
    return Expanded(
      child: Material(
        color: selected ? kAccent : kCard2.withValues(alpha: .7),
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () => appState.setThemeMode(mode),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Column(children: [
              Icon(icon, size: 34, color: selected ? kOnAccent : kAccent),
              const SizedBox(height: 4),
              Text(label, style: TextStyle(color: selected ? kOnAccent : kMuted, fontSize: 12)),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _info(IconData icon, String text) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(children: [
          Icon(icon, size: 20, color: kMuted),
          const SizedBox(width: 10),
          Text(text, style: TextStyle(color: kMuted)),
        ]),
      );
}

/// Cuántos datos móviles gastó WiFiDrop (lo informa Android), con un botón para volver a cero.
class _MobileData extends StatefulWidget {
  const _MobileData();
  @override
  State<_MobileData> createState() => _MobileDataState();
}

class _MobileDataState extends State<_MobileData> {
  static const _ch = MethodChannel('wifidrop/net');
  int? _bytes; // null: cargando; -1: el teléfono no lo informa
  int _t0 = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<int> _read(int since) async {
    try {
      return (await _ch.invokeMethod<int>('mobileData', {'since': since})) ?? -1;
    } catch (_) {
      return -1;
    }
  }

  Future<void> _load({bool reset = false}) async {
    final p = await SharedPreferences.getInstance();
    var t0 = p.getInt('mobT0') ?? 0, base = p.getInt('mobB0') ?? 0;
    if (t0 == 0 || reset) {
      // Android cuenta de a tramos de un par de horas: se anota lo que ya había en el tramo para restarlo
      t0 = DateTime.now().millisecondsSinceEpoch;
      final now = await _read(t0 - 4 * 3600000);
      base = now < 0 ? 0 : now;
      await p.setInt('mobT0', t0);
      await p.setInt('mobB0', base);
    }
    final v = await _read(t0 - 4 * 3600000);
    if (!mounted) return;
    setState(() {
      _t0 = t0;
      _bytes = v < 0 ? -1 : (v - base < 0 ? 0 : v - base);
    });
  }

  @override
  Widget build(BuildContext context) {
    final d = DateTime.fromMillisecondsSinceEpoch(_t0);
    String two(int n) => n.toString().padLeft(2, '0');
    final b = _bytes;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(b == null ? '…' : (b < 0 ? 'No disponible' : fmtSize(b)), style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800)),
            Text(
                b != null && b < 0
                    ? 'Este teléfono no informa el consumo por app.'
                    : (_t0 == 0 ? '' : 'Desde el ${two(d.day)}/${two(d.month)} a las ${two(d.hour)}:${two(d.minute)}'),
                style: TextStyle(color: kMuted)),
          ]),
        ),
        IconButton(tooltip: 'Actualizar', icon: const Icon(Icons.refresh_rounded), onPressed: () => _load()),
        FilledButton.tonalIcon(onPressed: () => _load(reset: true), icon: const Icon(Icons.restart_alt_rounded), label: const Text('Poner en cero')),
      ]),
      const SizedBox(height: 6),
      Text('Lo que WiFiDrop envió y recibió por la red del celular (conexiones lejanas, llamadas, avisos). Lo que va por WiFi no cuenta. Android lo informa con algo de demora.', style: TextStyle(color: kMuted, fontSize: 12.5)),
    ]);
  }
}
