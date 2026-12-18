import 'games_page.dart';
import 'dart:async';
import 'aliases.dart';
import 'locate.dart';
import 'sound_cast.dart';
import 'watch.dart';
import 'calls.dart';
import 'home_widget.dart';
import 'far_page.dart';
import 'notes.dart';
import 'notes_board.dart';
import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import 'browser_page.dart';
import 'chat_page.dart';
import 'compress.dart';
import 'screenshot.dart';
import 'thumbs.dart';
import 'connect_page.dart';
import 'inbox_page.dart';
import 'main.dart';
import 'android_bg.dart';
import 'notifier.dart';
import 'device_status.dart';
import 'cleaner_page.dart';
import 'gallery_page.dart';
import 'groups.dart';
import 'mirror.dart';
import 'slideshow.dart';
import 'pending.dart';
import 'schedule.dart';
import 'tools_page.dart';
import 'update_check.dart';
import 'power_page.dart';
import 'print_flow.dart';
import 'walkie_page.dart';
import 'phone_link.dart';
import 'remote_desktop_page.dart';
import 'remote_page.dart';
import 'settings_page.dart';
import 'state.dart';
import 'transfer.dart';
import 'version.dart';
import 'widgets.dart';


class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final List<StreamSubscription> _subs = [];
  String? _dragOver;

  /// Dispositivos elegidos para enviarles a todos juntos ('sel').
  final Set<String> _selected = {};
  bool _selectMode = false;
  bool get _selecting => _selectMode || _selected.isNotEmpty;

  void _toggleSelect(String id) {
    if (id == 'all') return;
    setState(() {
      _selectMode = true;
      if (!_selected.remove(id)) _selected.add(id);
    });
    HapticFeedback.selectionClick();
  }

  void _clearSelection() => setState(() {
        _selected.clear();
        _selectMode = false;
      });

  @override
  void initState() {
    super.initState();
    // el widget de inicio usa esta misma forma de enviar
    HomeWidget.sendTo = _sendFiles;
    HomeWidget.pickFor = (id) => _pick(id, FileType.any, chat: true);
    _subs.add(appState.incoming.listen(_showIncoming));
    _subs.add(appState.received.listen(_onReceived));
    _subs.add(appState.textReceived.listen(_onText));
    _subs.add(appState.clipboardReceived.listen(_onClipboard));
    _subs.add(appState.captures.listen(_onCapture));
    _subs.add(appState.pairingRequests.listen(_showPairing));
    _subs.add(appState.ringRequests.listen(_onRing));
    _subs.add(appState.talkEvents.listen(_onTalk));
    SlideShow.active.addListener(_onSlideShow);
    Mirror.active.addListener(_onMirror);
    if (Platform.isAndroid) WidgetsBinding.instance.addPostFrameCallback((_) => _askBattery());
    if (startupError != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _toast(Icons.error_outline_rounded, 'Error de red: $startupError', error: true));
    }
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    SlideShow.active.removeListener(_onSlideShow);
    Mirror.active.removeListener(_onMirror);
    super.dispose();
  }

  // ---------- Avisos ----------
  void _toast(IconData icon, String text, {bool error = false, VoidCallback? onTap}) {
    final m = ScaffoldMessenger.of(context);
    m.hideCurrentSnackBar();
    m.showSnackBar(SnackBar(
      behavior: SnackBarBehavior.floating,
      backgroundColor: kCard2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      duration: const Duration(seconds: 3),
      content: GestureDetector(
        onTap: onTap == null
            ? null
            : () {
                m.hideCurrentSnackBar();
                onTap();
              },
        child: Row(children: [
          Icon(icon, color: error ? kDanger : kOk),
          const SizedBox(width: 12),
          Expanded(child: Text(text, style: TextStyle(color: kText), maxLines: 2, overflow: TextOverflow.ellipsis)),
        ]),
      ),
    ));
  }

  void _onText(Peer from) {
    HapticFeedback.mediumImpact();
    final last = appState.chatWith(from.id).isNotEmpty ? appState.chatWith(from.id).last.text : '';
    Notifier.showMessages(from.id, from.name, appState.chatUnread[from.id] ?? 1, last);
    _toast(Icons.chat_bubble_rounded, '${from.name}: $last', onTap: () => _openChat(from.id));
  }

  Future<void> _onClipboard((Peer, String) e) async {
    final (from, text) = e;
    await Clipboard.setData(ClipboardData(text: text));
    HapticFeedback.mediumImpact();
    Notifier.show('📋 ${from.name}', 'Portapapeles recibido: listo para pegar');
    _toast(Icons.content_paste_rounded, '📋 ${from.name}: listo para pegar', onTap: () => _openChat(from.id));
  }

  Future<void> _sendClipboard(String targetId) async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim() ?? '';
    if (text.isEmpty) {
      _toast(Icons.content_paste_off_rounded, 'El portapapeles está vacío', error: true);
      return;
    }
    final targets = _usable(_targets(targetId));
    if (targets.isEmpty) return;
    _warnMissing(targets, 'clip', 'le llega como mensaje y no se copia solo.');
    final results = await Future.wait(targets.map((p) => client.sendClipboard(p, text)));
    if (!mounted) return;
    results.isNotEmpty && results.every((r) => r)
        ? _toast(Icons.content_paste_go_rounded, 'Portapapeles enviado')
        : _toast(Icons.error_outline_rounded, 'No se pudo enviar', error: true);
  }

  // ---------- Presentación de fotos que manda un celular ----------
  bool _showing = false;
  Future<void> _onSlideShow() async {
    if (!SlideShow.active.value || _showing || !mounted) return;
    _showing = true;
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SlideShowPage()));
    _showing = false;
    SlideShow.end();
  }

  // ---------- Pantalla de un celular (espejo) ----------
  bool _mirroring = false;
  Future<void> _onMirror() async {
    if (!Mirror.active.value || _mirroring || !mounted) return;
    _mirroring = true;
    await Notifier.bringToFront();
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const MirrorViewPage()));
    _mirroring = false;
  }

  // ---------- Walkie-talkie entrante ----------
  final Set<String> _talkNotified = {};

  void _onTalk((Peer, bool) e) {
    final (from, speaking) = e;
    if (!speaking || !mounted) return;
    // Si ya está en la pantalla de hablar con esa persona, no hace falta avisar
    if (ModalRoute.of(context)?.isCurrent == true) {
      _toast(Icons.record_voice_over_rounded, '🎙️ ${from.name} te está hablando · Tocá para responder', onTap: () {
        Navigator.push(context, MaterialPageRoute(builder: (_) => WalkiePage(peer: from)));
      });
    }
    if (!Notifier.inForeground && _talkNotified.add(from.id)) {
      Notifier.showAlways('🎙️ ${from.name} te está hablando', 'Abrí WiFiDrop para responder');
      Future<void>.delayed(const Duration(minutes: 2), () => _talkNotified.remove(from.id));
    }
  }

  // ---------- Hacer sonar ----------
  bool _ringDialog = false;

  /// Un equipo emparejado busca este celular: sonar a todo volumen hasta que lo detengas.
  Future<void> _onRing((Peer, bool) e) async {
    final (from, on) = e;
    if (!on) {
      await PhoneLink.ring(false);
      if (_ringDialog && mounted) Navigator.of(context).pop();
      return;
    }
    if (!Platform.isAndroid) {
      Notifier.showAlways('🔔 ${from.name}', 'Te está buscando');
      return;
    }
    await PhoneLink.ring(true);
    if (!mounted || _ringDialog) return;
    _ringDialog = true;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        backgroundColor: kCard,
        icon: const GradientIcon(Icons.notifications_active_rounded, size: 64),
        title: Text('${from.name} te está buscando', textAlign: TextAlign.center),
        actionsAlignment: MainAxisAlignment.center,
        actions: [
          SizedBox(
            width: 200,
            height: 64,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: kDanger),
              onPressed: () => Navigator.pop(ctx),
              icon: const Icon(Icons.stop_circle_rounded, size: 30),
              label: const Text('Detener', style: TextStyle(fontSize: 20)),
            ),
          ),
        ],
      ),
    );
    _ringDialog = false;
    await PhoneLink.ring(false);
  }

  Future<void> _ringPeer(Peer p) async {
    if (!await client.ring(p, true)) {
      _toast(Icons.error_outline_rounded, 'No se pudo hacer sonar ${p.name}', error: true);
      return;
    }
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kCard,
        icon: const GradientIcon(Icons.volume_up_rounded, size: 56),
        title: Text('Sonando en ${p.name}…', textAlign: TextAlign.center),
        content: Text('Suena hasta 30 segundos, aunque esté en silencio.',
            textAlign: TextAlign.center, style: TextStyle(color: kMuted)),
        actionsAlignment: MainAxisAlignment.center,
        actions: [
          FilledButton.icon(
            onPressed: () => Navigator.pop(ctx),
            icon: const Icon(Icons.stop_rounded),
            label: const Text('Detener'),
          ),
        ],
      ),
    );
    await client.ring(p, false);
  }

  /// Una sola vez: pedir que Android no restrinja a WiFiDrop con la pantalla apagada.
  Future<void> _askBattery() async {
    if (appState.askedBattery || !appState.backgroundMode) return;
    if (await AndroidBackground.isIgnoringBattery()) return;
    if (!mounted) return;
    await appState.setAskedBattery();
    if (!mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kCard,
        icon: const GradientIcon(Icons.battery_charging_full_rounded, size: 44),
        title: const Text('Que no se desconecte', textAlign: TextAlign.center),
        content: Text(
          'Con la pantalla apagada, Android limita a las apps para ahorrar batería y WiFiDrop deja de recibir. '
          'En la ventana que sigue, tocá "Permitir".',
          textAlign: TextAlign.center,
          style: TextStyle(color: kMuted),
        ),
        actionsAlignment: MainAxisAlignment.spaceEvenly,
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Ahora no')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Continuar')),
        ],
      ),
    );
    if (ok == true) await AndroidBackground.requestIgnoreBattery();
  }

  // ---------- Emparejamiento ----------
  Widget _codeText(String code) => Text(
        '${code.substring(0, 3)} ${code.substring(3)}',
        style: const TextStyle(fontSize: 44, fontWeight: FontWeight.w800, letterSpacing: 4, fontFeatures: [FontFeature.tabularFigures()]),
      );

  Future<void> _pair(Peer p) async {
    if (!p.secure) {
      _toast(Icons.lock_open_rounded, '${p.name} no tiene cifrado (versión ${p.versionLabel}). Actualizalo.', error: true);
      return;
    }
    final start = await client.pairStart(p);
    if (!mounted) return;
    if (start == null) {
      _toast(Icons.error_outline_rounded, 'No se pudo iniciar el emparejamiento', error: true);
      return;
    }
    var remoteDone = false;
    var remoteOk = false;
    start.remote.then((ok) {
      remoteDone = true;
      remoteOk = ok;
    });
    final mine = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        backgroundColor: kCard,
        icon: const GradientIcon(Icons.verified_user_rounded, size: 44),
        title: Text('Emparejar con ${p.name}', textAlign: TextAlign.center),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          _codeText(start.code),
          const SizedBox(height: 10),
          Text('¿En ${p.name} aparece el mismo código? Confirmá en los dos dispositivos.',
              textAlign: TextAlign.center, style: TextStyle(color: kMuted)),
        ]),
        actionsAlignment: MainAxisAlignment.spaceEvenly,
        actions: [
          IconButton.filled(
              iconSize: 32,
              style: IconButton.styleFrom(backgroundColor: kDanger),
              onPressed: () => Navigator.pop(ctx, false),
              icon: const Icon(Icons.close_rounded)),
          IconButton.filled(
              iconSize: 32,
              style: IconButton.styleFrom(backgroundColor: kOk),
              onPressed: () => Navigator.pop(ctx, true),
              icon: const Icon(Icons.check_rounded)),
        ],
      ),
    );
    if (mine != true) {
      await client.pairAbort(p);
      if (mounted) _toast(Icons.cancel_rounded, 'Emparejamiento cancelado', error: true);
      return;
    }
    if (!remoteDone) {
      if (mounted) _toast(Icons.hourglass_top_rounded, 'Esperando que ${p.name} confirme…');
      remoteOk = await start.remote;
    }
    if (remoteOk) {
      await appState.setPaired(p.id, start.fp, start.key, p.name);
      if (mounted) _toast(Icons.verified_user_rounded, 'Emparejado con ${p.name} 🔒');
    } else {
      if (mounted) _toast(Icons.cancel_rounded, '${p.name} no confirmó el emparejamiento', error: true);
    }
  }

  Future<void> _unpair(Peer p) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kCard,
        icon: Icon(Icons.link_off_rounded, size: 44, color: kDanger),
        title: Text('¿Desemparejar ${p.name}?', textAlign: TextAlign.center),
        content: Text('Sus envíos van a volver a pedir ✓/✗.', textAlign: TextAlign.center, style: TextStyle(color: kMuted)),
        actionsAlignment: MainAxisAlignment.spaceEvenly,
        actions: [
          IconButton.filledTonal(iconSize: 30, onPressed: () => Navigator.pop(ctx, false), icon: const Icon(Icons.close_rounded)),
          IconButton.filled(
              iconSize: 30,
              style: IconButton.styleFrom(backgroundColor: kDanger),
              onPressed: () => Navigator.pop(ctx, true),
              icon: const Icon(Icons.check_rounded)),
        ],
      ),
    );
    if (ok != true) return;
    final key = appState.pairedKey(p.id);
    await appState.removeTrusted(p.id);
    await client.pairAbort(p, undoKey: key); // que el otro también lo olvide
  }

  /// Otro dispositivo quiere emparejarse: mostrar el código y confirmar.
  Future<void> _showPairing(IncomingPairing r) async {
    HapticFeedback.heavyImpact();
    Notifier.show('🔒 ${r.from.name}', 'Quiere emparejarse. Código: ${r.code}');
    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        r.decision.then((_) {
          if (ctx.mounted && Navigator.of(ctx).canPop()) Navigator.of(ctx).pop();
        });
        return AlertDialog(
          backgroundColor: kCard,
          icon: Avatar(id: r.from.id, type: r.from.type, size: 64),
          title: Text('${r.from.name} quiere emparejarse', textAlign: TextAlign.center),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            _codeText(r.code),
            const SizedBox(height: 10),
            Text('Confirmá solo si en ${r.from.name} aparece el mismo código.',
                textAlign: TextAlign.center, style: TextStyle(color: kMuted)),
          ]),
          actionsAlignment: MainAxisAlignment.spaceEvenly,
          actions: [
            IconButton.filled(
                iconSize: 32,
                style: IconButton.styleFrom(backgroundColor: kDanger),
                onPressed: () => Navigator.pop(ctx, false),
                icon: const Icon(Icons.close_rounded)),
            IconButton.filled(
                iconSize: 32,
                style: IconButton.styleFrom(backgroundColor: kOk),
                onPressed: () => Navigator.pop(ctx, true),
                icon: const Icon(Icons.check_rounded)),
          ],
        );
      },
    );
    r.decide(ok ?? false);
  }

  /// Captura hecha con el atajo: va al destino elegido, al único dispositivo conectado,
  /// o queda lista para que elijas a quién (y se trae la ventana al frente).
  Future<void> _onCapture(String path) async {
    final file = await OutFile.fromPath(path);
    final real = appState.peerList.where((p) => !p.web).toList();
    String? target;
    if (appState.captureTarget != null && appState.peers.containsKey(appState.captureTarget)) {
      target = appState.captureTarget;
    } else if (real.length == 1) {
      target = real.first.id;
    }
    if (target != null) {
      final name = appState.peers[target]!.name;
      Notifier.show('📸 Captura', 'Enviando a $name');
      await _sendFiles(target, [file]);
    } else {
      appState.setPendingShare(PendingShare([file], null));
      Notifier.bringToFront();
    }
  }

  Future<void> _captureAndSend(String targetId) async {
    final path = await ScreenCapture.capture(hideWindow: true);
    if (path == null) {
      if (mounted) _toast(Icons.error_outline_rounded, 'No se pudo capturar la pantalla', error: true);
      return;
    }
    await _sendFiles(targetId, [await OutFile.fromPath(path)]);
  }

  void _openChat(String id) {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => ChatPage(peerId: id, onAttach: (pid) => _pick(pid, FileType.any, chat: true)),
    ));
  }

  void _openSettings() {
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => SettingsPage(onRename: _rename)));
  }

  void _onReceived(InboxItem it) {
    HapticFeedback.mediumImpact();
    if (!it.isText) Notifier.showFiles(appState.unread, '${it.from.name}: ${it.name} · ${fmtSize(it.size)}');
    _toast(it.isText ? Icons.chat_bubble_rounded : Icons.download_done_rounded,
        '${it.from.name}: ${it.isText ? it.text! : it.name!}', onTap: _openInbox);
  }

  void _openInbox() {
    appState.markRead();
    Notifier.clearFiles();
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => InboxPage(onResend: _resend)));
  }

  /// Reenviar archivos del historial: elegir a quién.
  Future<void> _resend(List<OutFile> files) async {
    final peers = appState.peerList;
    if (peers.isEmpty) {
      _toast(Icons.wifi_off_rounded, 'No hay dispositivos conectados', error: true);
      return;
    }
    final id = await showGlassSheet<String>(
      context,
      (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const GradientIcon(Icons.forward_rounded, size: 34),
          const SizedBox(height: 14),
          Wrap(spacing: 18, runSpacing: 18, alignment: WrapAlignment.center, children: [
            if (peers.length > 1)
              _pickTile(ctx, 'all', 'Todos', null),
            for (final p in peers) _pickTile(ctx, p.id, p.name, p.type),
          ]),
        ]),
      ),
    );
    if (id != null) await _sendFiles(id, files);
  }

  Widget _pickTile(BuildContext ctx, String id, String name, DeviceType? type) => GestureDetector(
        onTap: () => Navigator.pop(ctx, id),
        child: SizedBox(
          width: 90,
          child: Column(children: [
            Avatar(id: id, type: type, size: 64),
            const SizedBox(height: 6),
            Text(name, maxLines: 2, textAlign: TextAlign.center, overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
          ]),
        ),
      );

  // ---------- Recepción: aceptar o rechazar ----------
  Future<void> _showIncoming(IncomingRequest r) async {
    HapticFeedback.heavyImpact();
    Notifier.show('📥 ${r.from.name}',
        '${r.files.length == 1 ? r.files.first.name : '${r.files.length} archivos'} · ${fmtSize(r.totalSize)} — abrí WiFiDrop para aceptar');
    final ans = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => _IncomingDialog(request: r),
    );
    r.decide(ans == 'ok' || ans == 'pair');
    if (ans == 'pair') {
      final p = appState.peers[r.from.id];
      if (p != null) {
        await Future<void>.delayed(const Duration(milliseconds: 600));
        if (mounted) await _pair(p);
      }
    }
  }

  // ---------- Envío ----------
  /// Quita los dispositivos incompatibles y avisa. Devuelve los que sí pueden recibir.
  List<Peer> _usable(List<Peer> targets) {
    final bad = targets.where((p) => p.incompatible).toList();
    if (bad.isNotEmpty) {
      _toast(Icons.block_rounded, '${bad.map((p) => p.name).join(', ')}: versión ${bad.first.versionLabel} incompatible. Actualizá WiFiDrop.',
          error: true);
    }
    return targets.where((p) => !p.incompatible).toList();
  }

  /// Avisa si algún destino no tiene una función (se usa la alternativa compatible).
  void _warnMissing(List<Peer> targets, String cap, String fallback) {
    final old = targets.where((p) => !p.has(cap)).toList();
    if (old.isEmpty) return;
    _toast(Icons.update_rounded,
        '${old.map((p) => p.name).join(', ')} tiene una versión vieja (${old.first.versionLabel}): $fallback', error: true);
  }

  List<Peer> _targets(String id) {
    if (id == 'all') return appState.peerList;
    if (id == 'sel') return [for (final s in _selected) if (appState.peers[s] != null) appState.peers[s]!];
    return [if (appState.peers[id] != null) appState.peers[id]!];
  }

  Future<void> _sendFiles(String targetId, List<OutFile> files, {bool chat = false}) async {
    if (files.isEmpty) return;
    final originals = files; // para el historial y reenviar (sin comprimir)
    if (appState.compressMedia && files.any(MediaCompressor.canCompress)) {
      final t = appState.startTransfer(appState.me,
          id: 'cmp-${DateTime.now().microsecondsSinceEpoch}',
          sending: true,
          total: 1,
          label: 'Comprimiendo',
          waiting: true);
      try {
        files = await MediaCompressor.compressAll(
          files,
          cancelled: () => t.cancelled,
          onProgress: (d, n) => appState.setWaitingText(t, 'Comprimiendo ${d + 1 > n ? n : d + 1} de $n…'),
        );
      } finally {
        appState.endTransfer(t);
      }
      if (t.cancelled) return;
    }
    final targets = _usable(_targets(targetId));
    if (targets.isEmpty) return;
    if (files.any((f) => f.rel != null)) _warnMissing(targets, 'folders', 'la carpeta llegará sin subcarpetas.');
    // Miniaturas para la vista previa del receptor (solo si alguno la entiende)
    Map<int, String>? thumbs;
    if (targets.any((p) => !p.web && p.has('preview')) && wantsThumbs(files)) thumbs = await makeThumbs(files);
    // Adjuntado desde un chat: cada archivo queda también en la conversación (acá y en el otro equipo)
    final bubbles = <ChatMessage>[
      if (chat && targets.length == 1)
        for (final f in originals)
          if (f.rel == null) appState.addOutgoingFile(targets.first.id, f.path, f.name, f.size),
    ];
    final results = await Future.wait(targets.map((p) => client.sendFiles(p, files, thumbs: thumbs, chat: chat)));
    for (var i = 0; i < targets.length; i++) {
      appState.logSent(targets[i], originals, results[i].name);
    }
    for (final m in bubbles) {
      appState.setMsgStatus(m, results.first == SendResult.ok ? MsgStatus.sent : MsgStatus.failed);
    }
    if (!mounted) return;
    final ok = results.where((r) => r == SendResult.ok).length;
    final rejected = results.where((r) => r == SendResult.rejected).length;
    final cancelled = results.where((r) => r == SendResult.cancelled).length;
    final needPair = results.where((r) => r == SendResult.needsPairing).length;
    if (cancelled > 0) _toast(Icons.cancel_rounded, 'Cancelado', error: true);
    if (needPair > 0) {
      _toast(Icons.lock_rounded, 'Solo recibe de dispositivos emparejados: tocá el escudo 🛡️ para emparejar', error: true);
    }
    if (ok > 0) _toast(Icons.check_circle_rounded, '${files.length} ${files.length == 1 ? 'archivo enviado' : 'archivos enviados'}');
    if (rejected > 0) _toast(Icons.block_rounded, 'Rechazado', error: true);
    final failed = [for (var i = 0; i < targets.length; i++) if (results[i] == SendResult.failed && !targets[i].web) targets[i]];
    if (failed.isNotEmpty) {
      _toast(Icons.error_outline_rounded, 'No se pudo enviar · Tocá acá para enviarlo cuando vuelva', error: true, onTap: () {
        for (final p in failed) {
          Pending.addFiles(p, originals);
        }
        _toast(Icons.schedule_send_rounded, 'Quedó pendiente: se envía solo cuando vuelva');
      });
    }
  }

  Future<void> _sendText(String targetId, String text) async {
    if (text.trim().isEmpty) return;
    if (targetId == 'sel') {
      // A varios elegidos: el mensaje queda en el chat de cada uno
      final targets = _targets('sel');
      final results = await Future.wait(targets.map((p) async {
        final m = appState.addOutgoing(p.id, text.trim());
        final ok = await client.sendText(p, text.trim());
        appState.setMsgStatus(m, ok ? MsgStatus.sent : MsgStatus.failed);
        return ok;
      }));
      if (!mounted) return;
      results.isNotEmpty && results.every((r) => r)
          ? _toast(Icons.check_circle_rounded, 'Mensaje enviado a ${results.length}')
          : _toast(Icons.error_outline_rounded, 'No se pudo enviar a todos', error: true);
      return;
    }
    final m = appState.addOutgoing(targetId, text.trim());
    final results = await Future.wait(_targets(targetId).map((p) => client.sendText(p, text.trim())));
    final ok = results.isNotEmpty && results.every((r) => r);
    appState.setMsgStatus(m, ok ? MsgStatus.sent : MsgStatus.failed);
    if (!mounted) return;
    ok
        ? _toast(Icons.check_circle_rounded, 'Mensaje enviado', onTap: () => _openChat(targetId))
        : _toast(Icons.error_outline_rounded, 'No se pudo enviar', error: true);
  }

  Future<void> _pick(String targetId, FileType type, {bool chat = false}) async {
    final picked = await FilePicker.pickFiles(type: type);
    final files = <OutFile>[];
    for (final f in picked) {
      final path = f.path;
      if (path == null) continue;
      try {
        files.add(await OutFile.fromPath(path, name: f.name));
      } catch (_) {}
    }
    await _sendFiles(targetId, files, chat: chat);
  }

  Future<void> _pickFolder(String targetId) async {
    final dir = await FilePicker.getDirectoryPath();
    if (dir == null) return;
    final files = await expandPaths([dir]);
    if (files.isEmpty) {
      if (mounted) _toast(Icons.folder_off_rounded, 'La carpeta está vacía', error: true);
      return;
    }
    await _sendFiles(targetId, files);
  }

  Future<void> _quickText(String targetId) async {
    final ctrl = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kCard,
        icon: const GradientIcon(Icons.chat_bubble_rounded, size: 40),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          minLines: 2,
          maxLines: 6,
          style: const TextStyle(fontSize: 16),
          decoration: InputDecoration(
            hintText: 'Mensaje para ${_targets(targetId).length} dispositivos',
            filled: true,
            fillColor: kBg.withValues(alpha: .6),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
          ),
        ),
        actionsAlignment: MainAxisAlignment.center,
        actions: [GradientButton(icon: Icons.send_rounded, onTap: () => Navigator.pop(ctx, ctrl.text))],
      ),
    );
    if (text != null && text.trim().isNotEmpty) await _sendText(targetId, text);
  }

  void _openSheet(String targetId) {
    final isSel = targetId == 'sel';
    final isAll = targetId == 'all' || isSel;
    final peer = appState.peers[targetId];
    if (!isAll && peer == null) return;
    if (isSel && _targets('sel').isEmpty) return;
    showGlassSheet(
      context,
      (ctx) => _SendSheet(
        name: isSel ? '${_targets('sel').length} dispositivos' : (isAll ? 'Todos' : peer!.name),
        id: targetId,
        type: isAll ? null : peer!.type,
        onFile: () {
          Navigator.pop(ctx);
          _pick(targetId, FileType.any);
        },
        onMedia: () {
          Navigator.pop(ctx);
          _pick(targetId, FileType.media);
        },
        onChat: () {
          Navigator.pop(ctx);
          isSel ? _quickText(targetId) : _openChat(targetId);
        },
        onClipboard: () {
          Navigator.pop(ctx);
          _sendClipboard(targetId);
        },
        versionNote: _versionNote(targetId),
        trustPeer: isAll || peer!.web || !peer.has('pair') ? null : peer,
        onPairTap: isAll || peer!.web
            ? null
            : () {
                final pp = peer;
                Navigator.pop(ctx);
                appState.isTrusted(pp.id) && !appState.identityChanged(pp) ? _unpair(pp) : _pair(pp);
              },
        onSchedule: () {
          Navigator.pop(ctx);
          _schedule(targetId);
        },
        onOpenOnPc: !isAll &&
                !isDesktopPlatform &&
                peer!.has('open') &&
                peer.type == DeviceType.desktop &&
                appState.isTrusted(peer.id) &&
                !appState.identityChanged(peer)
            ? () {
                Navigator.pop(ctx);
                _openOnPc(peer);
              }
            : null,
        onPrint: !isAll &&
                Platform.isAndroid &&
                peer!.has('print') &&
                peer.type == DeviceType.desktop &&
                appState.isTrusted(peer.id) &&
                !appState.identityChanged(peer)
            ? () {
                Navigator.pop(ctx);
                printOnPc(context, peer);
              }
            : null,
        onGame: !isAll && !peer!.web && peer.has('games')
            ? () {
                Navigator.pop(ctx);
                Navigator.push(context, MaterialPageRoute(builder: (_) => GamesPage(rival: peer.id)));
              }
            : null,
        onCall: !isAll && !peer!.web && peer.has('call') && appState.isTrusted(peer.id) && !appState.identityChanged(peer)
            ? (video) {
                Navigator.pop(ctx);
                Calls.start(context, [peer], video: video);
              }
            : null,
        onTalk: !isAll &&
                !peer!.web &&
                peer.has('talk') &&
                appState.isTrusted(peer.id) &&
                !appState.identityChanged(peer)
            ? () {
                Navigator.pop(ctx);
                Navigator.push(context, MaterialPageRoute(builder: (_) => WalkiePage(peer: peer)));
              }
            : null,
        onRemote: !isAll &&
                (Platform.isAndroid || Platform.isWindows) &&
                peer!.has('remote') &&
                peer.type == DeviceType.desktop &&
                appState.isTrusted(peer.id) &&
                !appState.identityChanged(peer)
            ? () {
                Navigator.pop(ctx);
                // desde una PC: escritorio remoto con mouse y teclado reales; desde el celular: touchpad
                Navigator.push(
                    context,
                    MaterialPageRoute(
                        builder: (_) => Platform.isWindows ? RemoteDesktopPage(peer: peer) : RemotePage(peer: peer)));
              }
            : null,
        onCast: !isAll && !peer!.web && peer.has('cast') && appState.isTrusted(peer.id) && !appState.identityChanged(peer)
            ? () async {
                Navigator.pop(ctx);
                final messenger = ScaffoldMessenger.of(context);
                if (!Platform.isAndroid) {
                  // desde la PC el sonido va dentro de una llamada
                  await Calls.start(context, [peer], video: false, shareSound: true);
                  return;
                }
                final err = await SoundCast.start(peer);
                if (err != null) messenger.showSnackBar(SnackBar(content: Text(err)));
              }
            : null,
        onLocate: !isAll && !peer!.web && peer.has('locate') && appState.isTrusted(peer.id) && !appState.identityChanged(peer)
            ? () {
                Navigator.pop(ctx);
                Locate.ask(context, peer);
              }
            : null,
        onRing: !isAll &&
                peer!.has('ring') &&
                peer.type != DeviceType.desktop &&
                appState.isTrusted(peer.id) &&
                !appState.identityChanged(peer)
            ? () {
                Navigator.pop(ctx);
                _ringPeer(peer);
              }
            : null,
        onGallery: !isAll && peer!.has('browse') && appState.isTrusted(peer.id) && !appState.identityChanged(peer)
            ? () {
                Navigator.pop(ctx);
                Navigator.of(context).push(MaterialPageRoute(builder: (_) => GalleryPage(peer: peer)));
              }
            : null,
        onClean: !isAll &&
                !peer!.web &&
                peer.has('clean') &&
                appState.isTrusted(peer.id) &&
                !appState.identityChanged(peer)
            ? () {
                Navigator.pop(ctx);
                Navigator.of(context).push(MaterialPageRoute(builder: (_) => CleanerPage(remote: peer)));
              }
            : null,
        onPower: !isAll &&
                !peer!.web &&
                peer.has('power') &&
                peer.type == DeviceType.desktop &&
                appState.isTrusted(peer.id) &&
                !appState.identityChanged(peer)
            ? () {
                Navigator.pop(ctx);
                Navigator.of(context).push(MaterialPageRoute(builder: (_) => PowerPage(peer: peer)));
              }
            : null,
        onMirror: !isAll &&
                Platform.isAndroid &&
                peer!.has('mirror') &&
                peer.type == DeviceType.desktop &&
                appState.isTrusted(peer.id) &&
                !appState.identityChanged(peer)
            ? () async {
                Navigator.pop(ctx);
                Navigator.of(context).push(MaterialPageRoute(builder: (_) => MirrorSenderPage(peer: peer)));
                if (!Mirror.sending.value) {
                  final err = await Mirror.start(peer);
                  if (err != null) _toast(Icons.error_outline_rounded, err, error: true);
                }
              }
            : null,
        onShow: !isAll &&
                !isDesktopPlatform &&
                peer!.has('show') &&
                peer.type == DeviceType.desktop &&
                appState.isTrusted(peer.id) &&
                !appState.identityChanged(peer)
            ? () async {
                Navigator.pop(ctx);
                final picked = await FilePicker.pickFiles(type: FileType.image);
                final paths = [for (final f in picked) if (f.path != null) f.path!];
                if (paths.isEmpty || !mounted) return;
                Navigator.of(context)
                    .push(MaterialPageRoute(builder: (_) => SlideShowSenderPage(peer: peer, photos: paths)));
              }
            : null,
        onBrowse: !isAll && peer!.has('browse') && appState.isTrusted(peer.id) && !appState.identityChanged(peer)
            ? () {
                Navigator.pop(ctx);
                Navigator.of(context).push(MaterialPageRoute(builder: (_) => RemoteBrowserPage(peer: peer)));
              }
            : null,
        onCapture: Platform.isWindows
            ? () {
                Navigator.pop(ctx);
                _captureAndSend(targetId);
              }
            : null,
        onFolder: isDesktopPlatform
            ? () {
                Navigator.pop(ctx);
                _pickFolder(targetId);
              }
            : null,
      ),
    );
  }

  Future<void> _rename() async {
    final ctrl = TextEditingController(text: appState.me.name);
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kCard,
        icon: Icon(iconFor(appState.me.type), size: 40),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          maxLength: 40,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 20),
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actionsAlignment: MainAxisAlignment.center,
        actions: [
          IconButton.filled(iconSize: 32, onPressed: () => Navigator.pop(ctx, ctrl.text), icon: const Icon(Icons.check_rounded)),
        ],
      ),
    );
    if (name != null && name.trim().isNotEmpty) {
      await appState.rename(name.trim());
      discovery.announce();
    }
  }

  // ---------- UI ----------
  Future<void> _sendPending(String id) async {
    final share = appState.pendingShare;
    if (share == null) return;
    // un enlace de YouTube: se puede abrir directamente en la pantalla del otro
    final yt = share.isText ? Watch.parse(share.text!) : null;
    if (yt != null) {
      final to = [for (final p in _targets(id)) if (p.has('watch') && !p.web && appState.isTrusted(p.id)) p];
      if (to.isNotEmpty) {
        final how = await showModalBottomSheet<String>(
          context: context,
          builder: (c) => SafeArea(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Padding(padding: EdgeInsets.all(14), child: Text('Video de YouTube', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800))),
              ListTile(
                leading: const Icon(Icons.smart_display_rounded, size: 30, color: Color(0xFFEF4444)),
                title: const Text('Abrirlo en su pantalla'),
                subtitle: const Text('Se le abre en una ventanita para verlo ahí mismo'),
                onTap: () => Navigator.pop(c, 'watch'),
              ),
              ListTile(
                leading: const Icon(Icons.link_rounded, size: 30),
                title: const Text('Mandar solo el enlace'),
                subtitle: const Text('Como un mensaje de chat'),
                onTap: () => Navigator.pop(c, 'text'),
              ),
              const SizedBox(height: 8),
            ]),
          ),
        );
        if (how == null) return; // se arrepintió: el enlace sigue esperando destino
        if (how == 'watch') {
          appState.setPendingShare(null);
          var ok = 0;
          for (final p in to) {
            if (await client.sendWatch(p, yt.$1, yt.$2)) ok++;
          }
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ok > 0 ? '✓ Video compartido: lo tiene que aceptar del otro lado' : 'No se pudo compartir el video')));
          }
          return;
        }
      }
    }
    appState.setPendingShare(null);
    if (share.isText) {
      await _sendText(id, share.text!);
    } else {
      await _sendFiles(id, share.files);
    }
  }

  /// Barra de selección múltiple: cantidad, elegir todos, cancelar y enviar.
  Widget _selectionBar() {
    final n = _targets('sel').length;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
      child: Glass(
        radius: BorderRadius.circular(20),
        border: kAccent,
        borderWidth: 2,
        padding: const EdgeInsets.fromLTRB(6, 6, 8, 6),
        child: Row(children: [
          IconButton(onPressed: _clearSelection, icon: const Icon(Icons.close_rounded, size: 28)),
          const GradientIcon(Icons.checklist_rounded, size: 26),
          const SizedBox(width: 8),
          Expanded(
            child: Text(n == 0 ? 'Tocá los dispositivos' : '$n ${n == 1 ? 'elegido' : 'elegidos'}',
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
          ),
          IconButton(
            tooltip: 'Elegir todos',
            onPressed: () => setState(() => _selected.addAll(appState.peers.keys)),
            icon: const Icon(Icons.select_all_rounded, size: 28),
          ),
          IconButton(
            tooltip: 'Guardar como grupo',
            onPressed: n < 2 ? null : _saveGroup,
            icon: const Icon(Icons.group_add_rounded, size: 28),
          ),
          const SizedBox(width: 4),
          GradientButton(
            icon: Icons.send_rounded,
            size: 50,
            iconSize: 24,
            onTap: n == 0 ? null : () => appState.pendingShare != null ? _sendPending('sel') : _openSheet('sel'),
          ),
        ]),
      ),
    );
  }

  Widget _shareBanner() {
    final share = appState.pendingShare;
    final loading = appState.shareLoading && share == null;
    String title;
    IconData icon;
    if (loading) {
      title = '…';
      icon = Icons.hourglass_top_rounded;
    } else if (share!.isText) {
      title = share.text!;
      icon = Icons.chat_bubble_rounded;
    } else {
      title = share.files.length == 1 ? share.files.first.name : '${share.files.length} archivos';
      icon = Icons.insert_drive_file_rounded;
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
      child: Glass(
      padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
      radius: BorderRadius.circular(20),
      border: kAccent,
      borderWidth: 2,
      child: Row(children: [
        loading
            ? const SizedBox(width: 32, height: 32, child: CircularProgressIndicator(strokeWidth: 3))
            : Icon(icon, color: kAccent, size: 32),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
            Row(children: [
              Icon(Icons.touch_app_rounded, size: 16, color: kMuted),
              const SizedBox(width: 4),
              Text(
                share != null && !share.isText ? '${fmtSize(share.totalSize)} · Tocá un dispositivo' : 'Tocá un dispositivo',
                style: TextStyle(color: kMuted, fontSize: 13),
              ),
            ]),
          ]),
        ),
        IconButton(
          onPressed: () => appState.setPendingShare(null),
          icon: const Icon(Icons.close_rounded, size: 28),
        ),
      ]),
    ),
    );
  }

  /// ⚠ si el otro tiene una versión vieja; ⬆ si la mía es la vieja.
  Widget? _versionBadge(String id) {
    final p = appState.peers[id];
    if (p != null && appState.identityChanged(p)) {
      return Tooltip(
        message: 'Su identidad cambió (¿reinstaló la app?). Volvé a emparejar.',
        child: Container(
          width: 30,
          height: 30,
          decoration: BoxDecoration(color: kDanger, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 2)),
          child: const Icon(Icons.gpp_bad_rounded, color: Colors.white, size: 18),
        ),
      );
    }
    if (p == null || p.web || p.versionDiff == 0) return null;
    final older = p.versionDiff < 0;
    return Tooltip(
      message: older ? 'Tiene una versión vieja (${p.versionLabel})' : 'Tiene una versión más nueva (${p.version})',
      child: Container(
        width: 30,
        height: 30,
        decoration: BoxDecoration(
          color: older ? const Color(0xFFF59E0B) : kAccent,
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 2),
        ),
        child: Icon(older ? Icons.priority_high_rounded : Icons.arrow_upward_rounded, color: Colors.white, size: 18),
      ),
    );
  }

  /// Explicación de diferencias de versión para el panel de envío.
  String? _versionNote(String targetId) {
    final targets = _targets(targetId).where((p) => !p.web).toList();
    if (targetId == 'all' || targetId == 'sel') {
      final diff = targets.where((p) => p.versionDiff != 0).toList();
      if (diff.isEmpty) return null;
      return '${diff.map((p) => '${p.name} (${p.versionLabel})').join(', ')} tienen otra versión. Vos: $appVersion.';
    }
    if (targets.isEmpty) return null;
    final p = targets.first;
    if (p.incompatible) return 'Tiene WiFiDrop ${p.versionLabel}, incompatible con la tuya ($appVersion). Hay que actualizarlo.';
    if (p.versionDiff < 0) {
      // los juegos se nombran juntos; lo demás con su nombre en castellano
      final caps = p.missingCaps;
      final missing = [
        for (final c in caps)
          if (!gameCaps.contains(c) && capNames[c] != null) capNames[c]!,
        if (caps.any(gameCaps.contains)) 'juegos nuevos',
      ].join(', ');
      return 'Tiene WiFiDrop ${p.versionLabel} (vos $appVersion)'
          '${missing.isEmpty ? '' : '. No tiene: $missing'}. Conviene actualizarlo.';
    }
    if (p.versionDiff > 0) return 'Tiene una versión más nueva (${p.version}). Actualizá tu WiFiDrop para usar todo.';
    return null;
  }

  Widget _updateBanner() => Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
        child: Glass(
          radius: BorderRadius.circular(18),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: _update,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                child: Row(children: [
                  const GradientIcon(Icons.system_update_rounded, size: 28),
                  const SizedBox(width: 12),
                  Expanded(
                    child: ValueListenableBuilder<double?>(
                      valueListenable: UpdateCheck.progress,
                      builder: (_, v, __) => v == null
                          ? Text('Nueva versión ${appState.latestVersion} · tocá para actualizar',
                              style: const TextStyle(fontWeight: FontWeight.w600))
                          : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text('Descargando ${appState.latestVersion}… ${(v * 100).round()} %'),
                              const SizedBox(height: 6),
                              FatBar(value: v, height: 6),
                            ]),
                    ),
                  ),
                  Icon(Icons.download_rounded, color: kMuted),
                ]),
              ),
            ),
          ),
        ),
      );

  Future<void> _update() async {
    if (!UpdateCheck.canInstall) {
      launchUrl(Uri.parse(appState.latestUrl!), mode: LaunchMode.externalApplication);
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kCard,
        icon: const GradientIcon(Icons.system_update_rounded, size: 52),
        title: Text('Actualizar a ${appState.latestVersion}'),
        content: Text(Platform.isWindows
            ? 'Se descarga e instala sola. WiFiDrop se cierra un momento y vuelve a abrirse '
                '(Windows puede pedir permiso de administrador).'
            : 'Se descarga y se abre el instalador de Android: tocá "Actualizar".'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Ahora no')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Actualizar')),
        ],
      ),
    );
    if (ok != true) return;
    final err = await UpdateCheck.install();
    if (err != null) _toast(Icons.error_outline_rounded, err, error: true);
  }

  // ---------- Tamaños de la barra superior (más chicos en pantallas angostas) ----------
  double get _w => MediaQuery.of(context).size.width;
  bool get _narrow => _w < 420;
  bool get _tiny => _w < 360; // celulares chicos (320 de ancho): todo más compacto
  double get _btn => _tiny ? 40 : (_narrow ? 46 : 56);
  double get _ico => _tiny ? 21 : (_narrow ? 24 : 28);
  double get _gap => _tiny ? 4 : (_narrow ? 6 : 10);

  // ---------- Grupos ----------
  Future<void> _saveGroup() async {
    final peers = _targets('sel');
    final c = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kCard,
        title: Text('Guardar grupo de ${peers.length}'),
        content: TextField(
          controller: c,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'Ej.: Familia, Oficina'),
          onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('Guardar')),
        ],
      ),
    );
    if (name == null || name.isEmpty) return;
    Groups.save(name, peers);
    _clearSelection();
    _toast(Icons.groups_rounded, 'Grupo "$name" guardado');
  }

  Widget _groupsBar() => SizedBox(
        height: 52,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 4),
          children: [
            for (final g in Groups.items)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Builder(builder: (_) {
                  final ids = Groups.members(g);
                  final online = ids.where(appState.peers.containsKey).length;
                  return ActionChip(
                    avatar: const Icon(Icons.groups_rounded, size: 20),
                    label: Text('${g['name']}  $online/${ids.length}'),
                    onPressed: () => _groupSheet(g, ids, online),
                  );
                }),
              ),
          ],
        ),
      );

  void _groupSheet(Map<String, dynamic> g, List<String> ids, int online) {
    showGlassSheet(
      context,
      (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('${g['name']}', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
          Text('$online de ${ids.length} conectados', style: TextStyle(color: kMuted)),
          const SizedBox(height: 16),
          // llamar a todos los del grupo que estén conectados, al mismo tiempo
          Builder(builder: (_) {
            final callable = [
              for (final id in ids)
                if (appState.peers[id] case final p? when p.has('call') && appState.isTrusted(id) && !appState.identityChanged(p)) p
            ];
            if (callable.isEmpty) return const SizedBox.shrink();
            return Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Row(children: [
                Expanded(
                  child: BigAction(icon: Icons.call_rounded, label: 'Llamar a todos', onTap: () {
                    Navigator.pop(ctx);
                    Calls.start(context, callable, video: false);
                  }),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: BigAction(icon: Icons.videocam_rounded, label: 'Video con todos', onTap: () {
                    Navigator.pop(ctx);
                    Calls.start(context, callable, video: true);
                  }),
                ),
              ]),
            );
          }),
          Row(children: [
            Expanded(
              child: BigAction(icon: Icons.forum_rounded, label: 'Chat del grupo', onTap: () {
                Navigator.pop(ctx);
                _openChat('g:${g['id']}');
              }),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: BigAction(icon: Icons.send_rounded, label: 'Mandar a todos', onTap: () {
                Navigator.pop(ctx);
                if (online == 0) {
                  _toast(Icons.wifi_off_rounded, 'Nadie de "${g['name']}" está conectado ahora', error: true);
                  return;
                }
                setState(() {
                  _selected
                    ..clear()
                    ..addAll(ids.where(appState.peers.containsKey));
                });
                appState.pendingShare != null ? _sendPending('sel') : _openSheet('sel');
              }),
            ),
          ]),
        ]),
      ),
    );
  }

  // ---------- Programar un envío ----------
  Future<void> _schedule(String targetId) async {
    final targets = [for (final p in _targets(targetId)) if (!p.web) p];
    if (targets.isEmpty) return;
    final kind = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        backgroundColor: kCard,
        title: const Text('¿Qué querés programar?'),
        children: [
          SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, 'files'),
              child: const ListTile(leading: Icon(Icons.insert_drive_file_rounded), title: Text('Archivos o fotos'))),
          SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, 'text'),
              child: const ListTile(leading: Icon(Icons.chat_rounded), title: Text('Un mensaje'))),
        ],
      ),
    );
    if (kind == null || !mounted) return;
    List<OutFile>? files;
    String? text;
    if (kind == 'files') {
      final picked = await FilePicker.pickFiles(type: FileType.any);
      files = [];
      for (final f in picked) {
        if (f.path == null) continue;
        try {
          files.add(await OutFile.fromPath(f.path!, name: f.name));
        } catch (_) {}
      }
      if (files.isEmpty) return;
    } else {
      final c = TextEditingController();
      if (!mounted) return;
      text = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: kCard,
          title: const Text('Mensaje programado'),
          content: TextField(controller: c, autofocus: true, minLines: 2, maxLines: 6),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('Siguiente')),
          ],
        ),
      );
      if (text == null || text.isEmpty) return;
    }
    if (!mounted) return;
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: now,
      firstDate: now,
      lastDate: now.add(const Duration(days: 365)),
      helpText: '¿Qué día?',
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(now.add(const Duration(hours: 1))),
      helpText: '¿A qué hora?',
    );
    if (time == null) return;
    var at = DateTime(date.year, date.month, date.day, time.hour, time.minute);
    if (at.isBefore(now)) at = now.add(const Duration(seconds: 30));
    Scheduled.add(to: targets, at: at, files: files, text: text);
    _toast(Icons.schedule_send_rounded,
        'Programado para el ${at.day}/${at.month} a las ${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}');
  }

  // ---------- Abrir en la PC ----------
  Future<void> _openOnPc(Peer pc) async {
    String clip = '';
    try {
      clip = (await Clipboard.getData(Clipboard.kTextPlain))?.text?.trim() ?? '';
    } catch (_) {}
    final c = TextEditingController(text: RegExp(r'^https?://\S+$').hasMatch(clip) ? clip : '');
    if (!mounted) return;
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kCard,
        icon: const GradientIcon(Icons.open_in_new_rounded, size: 48),
        title: Text('Abrir en ${pc.name}'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
            controller: c,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(labelText: 'Link (https://…)', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 10),
          Text('o mandá un archivo y se abre con el programa que tenga la PC', style: TextStyle(color: kMuted, fontSize: 13)),
        ]),
        actions: [
          TextButton.icon(
            onPressed: () => Navigator.pop(ctx, 'file'),
            icon: const Icon(Icons.attach_file_rounded),
            label: const Text('Archivo'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.pop(ctx, 'url'),
            icon: const Icon(Icons.link_rounded),
            label: const Text('Abrir link'),
          ),
        ],
      ),
    );
    if (choice == null) return;
    String? err;
    if (choice == 'url') {
      var url = c.text.trim();
      if (url.isEmpty) return;
      if (!url.startsWith('http://') && !url.startsWith('https://')) url = 'https://$url';
      err = await client.openUrlOn(pc, url);
    } else {
      final picked = await FilePicker.pickFiles(type: FileType.any);
      final f = picked.where((x) => x.path != null).firstOrNull;
      if (f == null) return;
      _toast(Icons.upload_rounded, 'Mandando ${f.name}…');
      err = await client.openFileOn(pc, f.path!, f.name);
    }
    err == null
        ? _toast(Icons.check_circle_rounded, 'Abierto en ${pc.name}')
        : _toast(Icons.error_outline_rounded, err, error: true);
  }

  // ---------- Minimizar o salir (celular) ----------
  static const _sys = MethodChannel('wifidrop/net');

  void _exitMenu() {
    showGlassSheet(
      context,
      (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Row(children: [
            Expanded(
              child: BigAction(icon: Icons.minimize_rounded, label: 'Minimizar', onTap: () {
                Navigator.pop(ctx);
                _sys.invokeMethod('minimize');
              }),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: BigAction(icon: Icons.power_settings_new_rounded, label: 'Salir', onTap: () async {
                Navigator.pop(ctx);
                await _exitApp();
              }),
            ),
          ]),
          const SizedBox(height: 14),
          Text(
              'Minimizar: sigue recibiendo en segundo plano.\n'
              'Salir: se cierra del todo y libera la memoria; no recibe nada hasta que la vuelvas a abrir.',
              textAlign: TextAlign.center,
              style: TextStyle(color: kMuted)),
        ]),
      ),
    );
  }

  Future<void> _exitApp() async {
    if (appState.transfers.isNotEmpty) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: kCard,
          title: const Text('Hay transferencias en curso'),
          content: const Text('Si salís ahora se cortan. ¿Salir igual?'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('No')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Salir')),
          ],
        ),
      );
      if (ok != true) return;
    }
    try {
      discovery.stop(); // avisa a los demás que se va (desaparece de su lista enseguida)
      await Future<void>.delayed(const Duration(milliseconds: 300));
    } catch (_) {}
    await _sys.invokeMethod('exitApp');
  }

  // ---------- Equipos sin conexión y envíos pendientes ----------
  Widget _offlineBar() {
    final off = Pending.offline;
    final waiting = off.where((p) => Pending.forPeer(p.id).isNotEmpty).length;
    return ActionChip(
      avatar: Icon(Icons.cloud_off_rounded, size: 18, color: kMuted),
      label: Text('Sin conexión · ${off.length}${waiting > 0 ? '  ($waiting con envíos pendientes)' : ''}'),
      onPressed: () => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (sheet) => SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.of(sheet).size.height * .7),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 16, 16, 6),
                child: Align(alignment: Alignment.centerLeft, child: Text('Equipos sin conexión', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800))),
              ),
              Flexible(
                child: ListView(shrinkWrap: true, children: [
                  // los que estuvieron hace menos tiempo, primero
                  for (final p in Pending.offline)
                    ListTile(
                      leading: Avatar(id: p.id, type: p.type, size: 40),
                      title: Text(appState.chatName(p.id) == 'Dispositivo' ? p.name : appState.chatName(p.id), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                      subtitle: Text(
                          [
                            if (agoText(Pending.lastSeen(p.id)).isNotEmpty) 'Visto ${agoText(Pending.lastSeen(p.id))}',
                            if (Pending.forPeer(p.id).isNotEmpty) '${Pending.forPeer(p.id).length} envío(s) pendiente(s)',
                          ].join(' · '),
                          style: TextStyle(color: kMuted, fontSize: 12.5)),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () {
                        Navigator.pop(sheet);
                        _offlineSheet(p);
                      },
                    ),
                  const SizedBox(height: 8),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  void _offlineSheet(Peer p) {
    showGlassSheet(
      context,
      (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          final list = Pending.forPeer(p.id);
          return Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${p.name} no está en la red', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
              const SizedBox(height: 4),
              Text('Lo que elijas se envía solo cuando vuelva a aparecer (con las dos apps abiertas en la misma WiFi).',
                  style: TextStyle(color: kMuted)),
              const SizedBox(height: 16),
              Row(children: [
                Expanded(
                  child: BigAction(icon: Icons.insert_drive_file_rounded, label: 'Archivos', onTap: () async {
                    Navigator.pop(ctx);
                    await _queuePick(p, FileType.any);
                  }),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: BigAction(icon: Icons.photo_library_rounded, label: 'Fotos', onTap: () async {
                    Navigator.pop(ctx);
                    await _queuePick(p, FileType.media);
                  }),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: BigAction(icon: Icons.chat_rounded, label: 'Mensaje', onTap: () async {
                    Navigator.pop(ctx);
                    await _queueText(p);
                  }),
                ),
              ]),
              if (list.isNotEmpty) ...[
                const SizedBox(height: 16),
                Text('Pendientes', style: TextStyle(color: kMuted, fontWeight: FontWeight.w700)),
                for (final it in list)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(Pending.describe(it), maxLines: 1, overflow: TextOverflow.ellipsis),
                    trailing: IconButton(
                      tooltip: 'Quitar',
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () => setSheet(() => Pending.remove(it)),
                    ),
                  ),
              ],
              const SizedBox(height: 8),
              TextButton.icon(
                onPressed: () {
                  Navigator.pop(ctx);
                  Pending.forget(p.id);
                },
                icon: const Icon(Icons.delete_outline_rounded),
                label: const Text('Olvidar este equipo'),
              ),
            ]),
          );
        },
      ),
    );
  }

  Future<void> _queuePick(Peer p, FileType type) async {
    final picked = await FilePicker.pickFiles(type: type);
    final files = <OutFile>[];
    for (final f in picked) {
      final path = f.path;
      if (path == null) continue;
      try {
        files.add(await OutFile.fromPath(path, name: f.name));
      } catch (_) {}
    }
    if (files.isEmpty) return;
    Pending.addFiles(p, files);
    _toast(Icons.schedule_send_rounded, 'Se enviará cuando ${p.name} aparezca');
  }

  Future<void> _queueText(Peer p) async {
    final ctrl = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kCard,
        title: Text('Mensaje para ${p.name}'),
        content: TextField(controller: ctrl, autofocus: true, minLines: 2, maxLines: 6),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text), child: const Text('Dejar pendiente')),
        ],
      ),
    );
    if (text == null || text.trim().isEmpty) return;
    Pending.addText(p, text.trim());
    _toast(Icons.schedule_send_rounded, 'Se enviará cuando ${p.name} aparezca');
  }

  Offset _tapAt = Offset.zero;

  Widget _peerTile(String id, String name, DeviceType? type) {
    final selected = _selected.contains(id);
    final tile = GestureDetector(
      onTapDown: (d) => _tapAt = d.globalPosition,
      onTap: () {
        if (_selecting && id != 'all') return _toggleSelect(id);
        appState.pendingShare != null ? _sendPending(id) : _openSheet(id);
      },
      // toque largo: abanico con lo más rápido (llamar, video, chat) y elegir varios
      onLongPressStart: (d) => _tapAt = d.globalPosition,
      onLongPress: id == 'all'
          ? null
          : () async {
              final p = appState.peers[id];
              if (_selecting || p == null || p.web || !p.has('call') || !appState.isTrusted(id) || appState.identityChanged(p)) return _toggleSelect(id);
              final pick = await showFan(context, _tapAt, const [
                ('voz', Icons.call_rounded, 'Llamar', Color(0xFF16A34A)),
                ('video', Icons.videocam_rounded, 'Video', Color(0xFF2563EB)),
                ('chat', Icons.chat_rounded, 'Chat', Color(0xFF0891B2)),
                ('sel', Icons.checklist_rounded, 'Elegir varios', Color(0xFF475569)),
              ]);
              if (!mounted || pick == null) return;
              switch (pick) {
                case 'voz' || 'video':
                  final now = appState.peers[id];
                  if (now != null) Calls.start(context, [now], video: pick == 'video');
                case 'chat':
                  _openChat(id);
                default:
                  _toggleSelect(id);
              }
            },
      onSecondaryTap: id == 'all' ? null : () => _toggleSelect(id),
      child: SizedBox(
        width: 124,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          SizedBox(
            height: 112,
            child: Center(
              child: Badge(
                isLabelVisible: (appState.chatUnread[id] ?? 0) > 0,
                label: Text('${appState.chatUnread[id] ?? 0}', style: const TextStyle(fontSize: 13)),
                largeSize: 24,
                offset: const Offset(-8, 6),
                child: Stack(clipBehavior: Clip.none, children: [
                  AnimatedOpacity(
                    duration: const Duration(milliseconds: 150),
                    opacity: _selecting && !selected && id != 'all' ? .45 : 1,
                    child: Avatar(id: id, type: type, progress: appState.progress[id], highlight: _dragOver == id || selected),
                  ),
                  if (_versionBadge(id) != null) Positioned(left: -2, top: -2, child: _versionBadge(id)!),
                  if (selected)
                    Positioned(
                      right: -2,
                      bottom: -2,
                      child: Container(
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          gradient: kGradient,
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 2),
                        ),
                        child: const Icon(Icons.check_rounded, color: Colors.white, size: 20),
                      ),
                    ),
                ]),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text('${appState.isTrusted(id) ? '🛡️ ' : ''}$name',
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: 15,
                shadows: isDarkPalette ? const [Shadow(color: Color(0xAA000000), blurRadius: 8)] : null,
              )),
          if (DeviceStatus.of(id) case final st?)
            Text(
              '${st['charging'] == true ? '⚡' : (((st['level'] as num?) ?? 100) <= 15 ? '🪫' : '🔋')}${st['level']}%'
              '${st['free'] != null ? ' · ${fmtSize((st['free'] as num).toInt())} libres' : ''}',
              style: TextStyle(fontSize: 12, color: kMuted),
            ),
        ]),
      ),
    );
    if (!isDesktopPlatform) return tile;
    return DropTarget(
      onDragEntered: (_) => setState(() => _dragOver = id),
      onDragExited: (_) => setState(() => _dragOver = null),
      onDragDone: (d) async {
        setState(() => _dragOver = null);
        // Admite archivos y carpetas completas
        final files = await expandPaths([for (final f in d.files) f.path]);
        await _sendFiles(_selected.contains(id) ? 'sel' : id, files);
      },
      child: tile,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        child: ListenableBuilder(
          listenable: appState,
          builder: (context, _) {
            final peers = appState.peerList;
            _selected.removeWhere((id) => !appState.peers.containsKey(id));
            return Column(children: [
              Padding(
                padding: EdgeInsets.fromLTRB(_tiny ? 10 : 16, 12, _tiny ? 10 : 16, 8),
                child: Row(children: [
                  Flexible(
                   child: Glass(
                    radius: BorderRadius.circular(999),
                    child: Material(
                      type: MaterialType.transparency,
                      child: InkWell(
                        onTap: _rename,
                        child: Padding(
                          padding: EdgeInsets.fromLTRB(_tiny ? 4 : 6, _tiny ? 4 : 6, _narrow ? (_tiny ? 4 : 6) : 16, _tiny ? 4 : 6),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            Avatar(id: appState.me.id, type: appState.me.type, size: _tiny ? 32 : 38),
                            if (MediaQuery.of(context).size.width >= 420) const SizedBox(width: 10),
                            if (MediaQuery.of(context).size.width >= 420)
                            Flexible(
                              child: Text(appState.me.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16)),
                            ),
                          ]),
                        ),
                      ),
                    ),
                   ),
                  ),
                  SizedBox(width: _gap),
                  GlassIconButton(
                    size: _btn,
                    onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ConnectPage())),
                    icon: Icon(Icons.qr_code_2_rounded, size: _ico),
                  ),
                  SizedBox(width: _gap),
                  GlassIconButton(
                    size: _btn,
                    onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ToolsPage())),
                    icon: Icon(Icons.apps_rounded, size: _ico),
                  ),
                  SizedBox(width: _gap),
                  GlassIconButton(size: _btn, onTap: _openSettings, icon: Icon(Icons.settings_rounded, size: _ico)),
                  SizedBox(width: _gap),
                  if (Platform.isAndroid) ...[
                    GlassIconButton(size: _btn, onTap: _exitMenu, icon: Icon(Icons.power_settings_new_rounded, size: _ico)),
                    SizedBox(width: _gap),
                  ],
                  GlassIconButton(
                    size: _btn,
                    onTap: _openInbox,
                    icon: Badge(
                      isLabelVisible: appState.unread > 0,
                      label: Text('${appState.unread}'),
                      child: Icon(Icons.inbox_rounded, size: _ico + 2),
                    ),
                  ),
                ]),
              ),
              if (appState.shareLoading || appState.pendingShare != null) _shareBanner(),
              if (_selecting) _selectionBar(),
              if (!_selecting && Groups.items.isNotEmpty) _groupsBar(),
              if (appState.latestVersion != null) _updateBanner(),
              Expanded(
                // expand: que ocupe todo el ancho aunque las notas estén ocultas
                child: Stack(fit: StackFit.expand, children: [
                  Positioned.fill(child: peers.isEmpty
                    ? Center(
                        child: NoteObstacle(child: Column(mainAxisSize: MainAxisSize.min, children: [
                          const Pulse(),
                          const SizedBox(height: 36),
                          Glass(
                            radius: BorderRadius.circular(18),
                            child: Material(
                              type: MaterialType.transparency,
                              child: InkWell(
                                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ConnectPage())),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                                    const GradientIcon(Icons.qr_code_2_rounded, size: 26),
                                    const SizedBox(width: 10),
                                    Text('Conectar por QR o IP', style: TextStyle(color: kText, fontWeight: FontWeight.w600)),
                                  ]),
                                ),
                              ),
                            ),
                          ),
                        ])),
                      )
                    : Center(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.all(16),
                          child: Wrap(
                            alignment: WrapAlignment.center,
                            spacing: 24,
                            runSpacing: 28,
                            children: [
                              if (peers.length > 1 && !_selecting) NoteObstacle(child: _peerTile('all', 'Todos', null)),
                              for (final p in peers) NoteObstacle(child: Column(mainAxisSize: MainAxisSize.min, children: [_peerTile(p.id, p.web ? '🌐 ${p.name}' : p.name, p.type), FarTimer(peerId: p.id)])),
                              if (peers.length > 1 && !_selecting)
                                SizedBox(
                                  width: double.infinity,
                                  child: Center(
                                    child: NoteObstacle(child: Glass(
                                      radius: BorderRadius.circular(999),
                                      child: Material(
                                        type: MaterialType.transparency,
                                        child: InkWell(
                                          onTap: () => setState(() => _selectMode = true),
                                          child: Padding(
                                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                                            child: Row(mainAxisSize: MainAxisSize.min, children: [
                                              const GradientIcon(Icons.checklist_rounded, size: 22),
                                              const SizedBox(width: 8),
                                              Text('Elegir varios', style: TextStyle(color: kText, fontWeight: FontWeight.w600)),
                                            ]),
                                          ),
                                        ),
                                      ),
                                    )),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      )),
                  // notas compartidas clavadas encima (los toques en lo vacío pasan de largo)
                  ValueListenableBuilder<bool>(
                    valueListenable: Notes.shown,
                    builder: (context, shown, _) => shown && !_selecting ? const Positioned.fill(child: NotesBoard()) : const SizedBox.shrink(),
                  ),
                  if (!_selecting)
                    Positioned(
                      right: 12,
                      bottom: 10,
                      child: ValueListenableBuilder<int>(
                        valueListenable: Notes.version,
                        builder: (context, _, __) => ValueListenableBuilder<bool>(
                          valueListenable: Notes.shown,
                          builder: (context, shown, _) => NoteObstacle(child: Column(mainAxisSize: MainAxisSize.min, children: [
                            if (Notes.visible.isNotEmpty)
                              GlassIconButton(
                                size: 40,
                                onTap: () => Notes.setShown(!shown),
                                icon: Badge(
                                  isLabelVisible: !shown,
                                  label: Text('${Notes.visible.length}'),
                                  child: Icon(shown ? Icons.visibility_off_rounded : Icons.sticky_note_2_rounded, size: 20),
                                ),
                              ),
                            const SizedBox(height: 8),
                            GlassIconButton(
                              size: 48,
                              onTap: () {
                                Notes.setShown(true);
                                openNoteEditor(context, null, at: NoteSpots.suggest());
                              },
                              icon: const Icon(Icons.post_add_rounded, size: 26),
                            ),
                          ])),
                        ),
                      ),
                    ),
                ]),
              ),
              // contactos lejanos y equipos sin conexión: dos botones que despliegan su lista
              if (!_selecting)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
                  child: Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 4, children: [
                    const FarBar(),
                    if (Pending.offline.isNotEmpty) _offlineBar(),
                  ]),
                ),
              if (appState.transfers.isNotEmpty)
                ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * .4, maxWidth: 640),
                  child: ListView.separated(
                    shrinkWrap: true,
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                    itemCount: appState.transfers.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (_, i) => TransferCard(t: appState.transfers[i], onCancel: () => appState.cancelTransfer(appState.transfers[i])),
                  ),
                ),
            ]);
          },
        ),
      ),
    );
  }
}

class _SendSheet extends StatelessWidget {
  final String name;
  final String id;
  final DeviceType? type;
  final VoidCallback onFile;
  final VoidCallback onMedia;
  final VoidCallback onChat;
  final VoidCallback onClipboard;
  final VoidCallback? onFolder;
  final VoidCallback? onCapture;
  final VoidCallback? onBrowse;
  final VoidCallback? onRing;
  final VoidCallback? onLocate;
  final VoidCallback? onCast;
  final VoidCallback? onRemote;
  final VoidCallback? onPrint;
  final VoidCallback? onTalk;
  /// Llamar (false) o videollamada (true).
  final void Function(bool video)? onCall;
  final VoidCallback? onGame;
  final VoidCallback? onSchedule;
  final VoidCallback? onOpenOnPc;
  final VoidCallback? onGallery;
  final VoidCallback? onShow;
  final VoidCallback? onMirror;
  final VoidCallback? onClean;
  final VoidCallback? onPower;
  final String? versionNote;
  final Peer? trustPeer;
  final VoidCallback? onPairTap;

  const _SendSheet({
    this.versionNote,
    this.trustPeer,
    this.onPairTap,
    this.onCapture,
    this.onBrowse,
    this.onRing,
    this.onLocate,
    this.onCast,
    this.onRemote,
    this.onPrint,
    this.onTalk,
    this.onCall,
    this.onGame,
    this.onSchedule,
    this.onOpenOnPc,
    this.onGallery,
    this.onShow,
    this.onMirror,
    this.onClean,
    this.onPower,
    required this.onClipboard,
    this.onFolder,
    required this.name,
    required this.id,
    required this.type,
    required this.onFile,
    required this.onMedia,
    required this.onChat,
  });

  @override
  Widget build(BuildContext context) {
    final unread = appState.chatUnread[id] ?? 0;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Avatar(id: id, type: type, size: 38),
            const SizedBox(width: 10),
            Flexible(
              child: ListenableBuilder(
                listenable: Aliases.changed,
                builder: (context, _) => Text(type != null ? appState.chatName(id) : name,
                    overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 17)),
              ),
            ),
            if (type != null && appState.peers[id] != null)
              IconButton(
                tooltip: 'Cambiar cómo lo veo (nombre y foto, solo en este equipo)',
                onPressed: () => editAlias(context, id, appState.peers[id]?.realName ?? name),
                icon: const Icon(Icons.edit_rounded, size: 20),
              ),
            if (trustPeer != null)
              ListenableBuilder(
                listenable: appState,
                builder: (context, _) {
                  final on = appState.isTrusted(trustPeer!.id);
                  final changed = appState.identityChanged(trustPeer!);
                  return IconButton(
                    tooltip: changed
                        ? 'Su identidad cambió: volvé a emparejar'
                        : (on ? 'Emparejado y verificado' : 'Emparejar (código de 6 dígitos)'),
                    onPressed: onPairTap,
                    icon: Icon(
                      changed ? Icons.gpp_bad_rounded : (on ? Icons.verified_user_rounded : Icons.shield_outlined),
                      color: changed ? kDanger : (on ? kOk : kMuted),
                      size: 28,
                    ),
                  );
                },
              ),
          ]),
          const SizedBox(height: 18),
          GridView.count(
            crossAxisCount: () {
              final n = 4 +
                  (onFolder == null ? 0 : 1) +
                  (onCapture == null ? 0 : 1) +
                  (onBrowse == null ? 0 : 1) +
                  (onRing == null ? 0 : 1) +
                  (onLocate == null ? 0 : 1) +
                  (onCast == null ? 0 : 1) +
                  (onRemote == null ? 0 : 1) +
                  (onPrint == null ? 0 : 1) +
                  (onTalk == null ? 0 : 1) +
                  (onCall == null ? 0 : 2) +
                  (onGame == null ? 0 : 1) +
                  (onSchedule == null ? 0 : 1) +
                  (onOpenOnPc == null ? 0 : 1) +
                  (onGallery == null ? 0 : 1) +
                  (onShow == null ? 0 : 1) +
                  (onMirror == null ? 0 : 1) +
                  (onClean == null ? 0 : 1);
              return n > 6 ? 4 : n;
            }(),
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            children: [
              BigAction(icon: Icons.upload_file_rounded, label: 'Archivo', onTap: onFile),
              if (onFolder != null) BigAction(icon: Icons.drive_folder_upload_rounded, label: 'Carpeta', onTap: onFolder!),
              BigAction(icon: Icons.photo_library_rounded, label: 'Foto/Video', onTap: onMedia),
              Badge(
                isLabelVisible: unread > 0,
                label: Text('$unread'),
                offset: const Offset(-6, 6),
                child: BigAction(icon: Icons.forum_rounded, label: 'Chat', onTap: onChat),
              ),
              BigAction(icon: Icons.content_paste_go_rounded, label: 'Portapap.', onTap: onClipboard),
              if (onGame != null) BigAction(icon: Icons.sports_esports_rounded, label: 'Jugar', onTap: onGame!),
              if (onCapture != null) BigAction(icon: Icons.screenshot_monitor_rounded, label: 'Captura', onTap: onCapture!),
              if (onBrowse != null) BigAction(icon: Icons.travel_explore_rounded, label: 'Explorar', onTap: onBrowse!),
              if (onGallery != null) BigAction(icon: Icons.calendar_month_rounded, label: 'Galería', onTap: onGallery!),
              if (onClean != null) BigAction(icon: Icons.cleaning_services_rounded, label: 'Limpiar', onTap: onClean!),
              if (onPower != null) BigAction(icon: Icons.power_settings_new_rounded, label: 'Energía', onTap: onPower!),
              if (onMirror != null) BigAction(icon: Icons.cast_rounded, label: 'Mi pantalla', onTap: onMirror!),
              if (onShow != null) BigAction(icon: Icons.slideshow_rounded, label: 'Mostrar fotos', onTap: onShow!),
              if (onOpenOnPc != null) BigAction(icon: Icons.open_in_new_rounded, label: 'Abrir en la PC', onTap: onOpenOnPc!),
              if (onSchedule != null) BigAction(icon: Icons.schedule_send_rounded, label: 'Programar', onTap: onSchedule!),
              if (onCall != null) BigAction(icon: Icons.call_rounded, label: 'Llamar', onTap: () => onCall!(false)),
              if (onCall != null) BigAction(icon: Icons.videocam_rounded, label: 'Video', onTap: () => onCall!(true)),
              if (onTalk != null) BigAction(icon: Icons.record_voice_over_rounded, label: 'Hablar', onTap: onTalk!),
              if (onPrint != null) BigAction(icon: Icons.print_rounded, label: 'Imprimir', onTap: onPrint!),
              if (onRemote != null)
                BigAction(
                    icon: Platform.isWindows ? Icons.desktop_windows_rounded : Icons.mouse_rounded,
                    label: Platform.isWindows ? 'Escritorio' : 'Controlar',
                    onTap: onRemote!),
              if (onRing != null) BigAction(icon: Icons.notifications_active_rounded, label: 'Hacer sonar', onTap: onRing!),
              if (onLocate != null) BigAction(icon: Icons.location_on_rounded, label: 'Ubicación', onTap: onLocate!),
              if (onCast != null) BigAction(icon: Icons.headphones_rounded, label: 'Compartir sonido', onTap: onCast!),
            ],
          ),
          if (versionNote != null) ...[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFF59E0B).withValues(alpha: .15),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFF59E0B).withValues(alpha: .5)),
              ),
              child: Row(children: [
                const Icon(Icons.update_rounded, color: Color(0xFFF59E0B), size: 26),
                const SizedBox(width: 10),
                Expanded(child: Text(versionNote!, style: const TextStyle(fontSize: 13))),
              ]),
            ),
          ],
        ]),
      ),
    );
  }
}

class _IncomingDialog extends StatefulWidget {
  final IncomingRequest request;
  const _IncomingDialog({required this.request});
  @override
  State<_IncomingDialog> createState() => _IncomingDialogState();
}

class _IncomingDialogState extends State<_IncomingDialog> {
  bool _always = false;

  void _answer(bool ok) {
    Navigator.pop(context, ok ? (_always ? 'pair' : 'ok') : 'no');
  }

  @override
  void initState() {
    super.initState();
    // Si el pedido expira (nadie respondió), cerrar el diálogo solo.
    widget.request.decision.then((_) {
      if (mounted && Navigator.of(context).canPop()) Navigator.of(context).pop();
    });
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.request;
    final first = r.files.first;
    final roots = {for (final f in r.files) if (f.dirs.isNotEmpty) f.dirs.first};
    final isFolder = roots.length == 1 && r.files.every((f) => f.dirs.isNotEmpty);
    return Dialog(
      backgroundColor: kCard,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
            Avatar(id: r.from.id, type: r.from.type, size: 80),
            const SizedBox(height: 10),
            Text(r.from.name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18)),
            const SizedBox(height: 16),
            if (r.files.any((f) => f.thumb != null)) ...[
              SizedBox(
                height: 84,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  shrinkWrap: true,
                  children: [
                    for (final f in r.files.where((f) => f.thumb != null))
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(14),
                          child: Image.memory(f.thumb!, width: 84, height: 84, fit: BoxFit.cover, gaplessPlayback: true),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ],
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: kCard2, borderRadius: BorderRadius.circular(16)),
              child: Row(children: [
                GradientIcon(isFolder ? Icons.folder_rounded : Icons.insert_drive_file_rounded, size: 36),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(isFolder ? roots.first : (r.files.length == 1 ? first.name : '${r.files.length} archivos'),
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
                    Text(isFolder ? '${r.files.length} archivos · ${fmtSize(r.totalSize)}' : fmtSize(r.totalSize), style: TextStyle(color: kMuted, fontSize: 13)),
                  ]),
                ),
              ]),
            ),
            if (!r.from.web && r.from.secure && !appState.isTrusted(r.from.id)) ...[
              const SizedBox(height: 6),
              CheckboxListTile(
                value: _always,
                onChanged: (v) => setState(() => _always = v ?? false),
                dense: true,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text('Emparejar con este dispositivo (no volver a preguntar)', style: TextStyle(fontSize: 14)),
              ),
            ],
            const SizedBox(height: 14),
            Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
              _round(Icons.close_rounded, kDanger, () => _answer(false)),
              _round(Icons.check_rounded, kOk, () => _answer(true)),
            ]),
          ])),
        ),
      ),
    );
  }

  Widget _round(IconData icon, Color color, VoidCallback onTap) => SizedBox(
        width: 84,
        height: 84,
        child: IconButton.filled(
          onPressed: onTap,
          style: IconButton.styleFrom(backgroundColor: color, foregroundColor: const Color(0xFF0F172A), fixedSize: const Size(84, 84)),
          icon: Icon(icon, size: 44),
        ),
      );
}
