import 'dart:async';
import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'inbox_page.dart';
import 'main.dart';
import 'state.dart';
import 'transfer.dart';
import 'widgets.dart';

final bool isDesktop = Platform.isWindows || Platform.isMacOS || Platform.isLinux;

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final List<StreamSubscription> _subs = [];
  String? _dragOver;

  @override
  void initState() {
    super.initState();
    _subs.add(appState.incoming.listen(_showIncoming));
    _subs.add(appState.received.listen(_onReceived));
    if (startupError != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _toast(Icons.error_outline_rounded, 'Error de red: $startupError', error: true));
    }
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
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
          Expanded(child: Text(text, style: const TextStyle(color: Colors.white), maxLines: 2, overflow: TextOverflow.ellipsis)),
        ]),
      ),
    ));
  }

  void _onReceived(InboxItem it) {
    HapticFeedback.mediumImpact();
    _toast(it.isText ? Icons.chat_bubble_rounded : Icons.download_done_rounded,
        '${it.from.name}: ${it.isText ? it.text! : it.name!}', onTap: _openInbox);
  }

  void _openInbox() {
    appState.markRead();
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => const InboxPage()));
  }

  // ---------- Recepción: aceptar o rechazar ----------
  Future<void> _showIncoming(IncomingRequest r) async {
    HapticFeedback.heavyImpact();
    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => _IncomingDialog(request: r),
    );
    r.decide(ok ?? false);
  }

  // ---------- Envío ----------
  List<Peer> _targets(String id) => id == 'all' ? appState.peerList : [if (appState.peers[id] != null) appState.peers[id]!];

  Future<void> _sendFiles(String targetId, List<OutFile> files) async {
    if (files.isEmpty) return;
    final targets = _targets(targetId);
    final results = await Future.wait(targets.map((p) => client.sendFiles(p, files)));
    if (!mounted) return;
    final ok = results.where((r) => r == SendResult.ok).length;
    final rejected = results.where((r) => r == SendResult.rejected).length;
    if (ok > 0) _toast(Icons.check_circle_rounded, '${files.length} ${files.length == 1 ? 'archivo enviado' : 'archivos enviados'}');
    if (rejected > 0) _toast(Icons.block_rounded, 'Rechazado', error: true);
    if (ok + rejected < results.length) _toast(Icons.error_outline_rounded, 'No se pudo enviar', error: true);
  }

  Future<void> _sendText(String targetId, String text) async {
    if (text.trim().isEmpty) return;
    final results = await Future.wait(_targets(targetId).map((p) => client.sendText(p, text)));
    if (!mounted) return;
    results.every((r) => r)
        ? _toast(Icons.check_circle_rounded, 'Mensaje enviado')
        : _toast(Icons.error_outline_rounded, 'No se pudo enviar', error: true);
  }

  Future<void> _pick(String targetId, FileType type) async {
    final picked = await FilePicker.pickFiles(type: type);
    final files = <OutFile>[];
    for (final f in picked) {
      final path = f.path;
      if (path == null) continue;
      try {
        files.add(await OutFile.fromPath(path, name: f.name));
      } catch (_) {}
    }
    await _sendFiles(targetId, files);
  }

  void _openSheet(String targetId) {
    final isAll = targetId == 'all';
    final peer = appState.peers[targetId];
    if (!isAll && peer == null) return;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: kCard,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) => _SendSheet(
        name: isAll ? 'Todos' : peer!.name,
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
        onText: (t) {
          Navigator.pop(ctx);
          _sendText(targetId, t);
        },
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
    appState.setPendingShare(null);
    if (share.isText) {
      await _sendText(id, share.text!);
    } else {
      await _sendFiles(id, share.files);
    }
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
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 0),
      padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
      decoration: BoxDecoration(
        color: kCard,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: kAccent, width: 2),
      ),
      child: Row(children: [
        loading
            ? const SizedBox(width: 32, height: 32, child: CircularProgressIndicator(strokeWidth: 3))
            : Icon(icon, color: kAccent, size: 32),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
            Row(children: [
              const Icon(Icons.touch_app_rounded, size: 16, color: kMuted),
              const SizedBox(width: 4),
              Text(
                share != null && !share.isText ? '${fmtSize(share.totalSize)} · Tocá un dispositivo' : 'Tocá un dispositivo',
                style: const TextStyle(color: kMuted, fontSize: 13),
              ),
            ]),
          ]),
        ),
        IconButton(
          onPressed: () => appState.setPendingShare(null),
          icon: const Icon(Icons.close_rounded, size: 28),
        ),
      ]),
    );
  }

  Widget _peerTile(String id, String name, DeviceType? type) {
    final tile = GestureDetector(
      onTap: () => appState.pendingShare != null ? _sendPending(id) : _openSheet(id),
      child: SizedBox(
        width: 124,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          SizedBox(
            height: 112,
            child: Center(
              child: Avatar(id: id, type: type, progress: appState.progress[id], highlight: _dragOver == id),
            ),
          ),
          const SizedBox(height: 8),
          Text(name,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
        ]),
      ),
    );
    if (!isDesktop) return tile;
    return DropTarget(
      onDragEntered: (_) => setState(() => _dragOver = id),
      onDragExited: (_) => setState(() => _dragOver = null),
      onDragDone: (d) async {
        setState(() => _dragOver = null);
        final files = <OutFile>[];
        for (final f in d.files) {
          try {
            if (await FileSystemEntity.isFile(f.path)) files.add(await OutFile.fromPath(f.path, name: f.name));
          } catch (_) {}
        }
        await _sendFiles(id, files);
      },
      child: tile,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: ListenableBuilder(
          listenable: appState,
          builder: (context, _) {
            final peers = appState.peerList;
            return Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: Row(children: [
                  Material(
                    color: kCard,
                    borderRadius: BorderRadius.circular(999),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(999),
                      onTap: _rename,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(6, 6, 16, 6),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          Avatar(id: appState.me.id, type: appState.me.type, size: 38),
                          const SizedBox(width: 10),
                          Text(appState.me.name, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16)),
                        ]),
                      ),
                    ),
                  ),
                  const Spacer(),
                  SizedBox(
                    width: 56,
                    height: 56,
                    child: IconButton.filledTonal(
                      onPressed: _openInbox,
                      style: IconButton.styleFrom(
                        backgroundColor: kCard,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                      ),
                      icon: Badge(
                        isLabelVisible: appState.unread > 0,
                        label: Text('${appState.unread}'),
                        child: const Icon(Icons.inbox_rounded, size: 30),
                      ),
                    ),
                  ),
                ]),
              ),
              if (appState.shareLoading || appState.pendingShare != null) _shareBanner(),
              Expanded(
                child: peers.isEmpty
                    ? const Center(child: Pulse())
                    : Center(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.all(16),
                          child: Wrap(
                            alignment: WrapAlignment.center,
                            spacing: 24,
                            runSpacing: 28,
                            children: [
                              if (peers.length > 1) _peerTile('all', 'Todos', null),
                              for (final p in peers) _peerTile(p.id, p.name, p.type),
                            ],
                          ),
                        ),
                      ),
              ),
            ]);
          },
        ),
      ),
    );
  }
}

class _SendSheet extends StatefulWidget {
  final String name;
  final String id;
  final DeviceType? type;
  final VoidCallback onFile;
  final VoidCallback onMedia;
  final ValueChanged<String> onText;

  const _SendSheet({
    required this.name,
    required this.id,
    required this.type,
    required this.onFile,
    required this.onMedia,
    required this.onText,
  });

  @override
  State<_SendSheet> createState() => _SendSheetState();
}

class _SendSheetState extends State<_SendSheet> {
  bool _writing = false;
  final _ctrl = TextEditingController();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 20, 20, 24 + MediaQuery.of(context).viewInsets.bottom),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Avatar(id: widget.id, type: widget.type, size: 38),
            const SizedBox(width: 10),
            Text(widget.name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 17)),
          ]),
          const SizedBox(height: 18),
          Row(children: [
            Expanded(child: BigAction(icon: Icons.upload_file_rounded, label: 'Archivo', onTap: widget.onFile)),
            const SizedBox(width: 14),
            Expanded(child: BigAction(icon: Icons.photo_library_rounded, label: 'Foto/Video', onTap: widget.onMedia)),
            const SizedBox(width: 14),
            Expanded(child: BigAction(icon: Icons.chat_bubble_rounded, label: 'Texto', onTap: () => setState(() => _writing = true))),
          ]),
          if (_writing) ...[
            const SizedBox(height: 16),
            Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Expanded(
                child: TextField(
                  controller: _ctrl,
                  autofocus: true,
                  minLines: 2,
                  maxLines: 6,
                  style: const TextStyle(fontSize: 16),
                  decoration: InputDecoration(
                    hintText: 'Escribí o pegá algo…',
                    filled: true,
                    fillColor: const Color(0xFF0F172A),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              SizedBox(
                width: 64,
                height: 64,
                child: IconButton.filled(
                  onPressed: () => widget.onText(_ctrl.text),
                  style: IconButton.styleFrom(
                    backgroundColor: kAccent,
                    foregroundColor: const Color(0xFF082F49),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  ),
                  icon: const Icon(Icons.send_rounded, size: 30),
                ),
              ),
            ]),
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
    return Dialog(
      backgroundColor: kCard,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Avatar(id: r.from.id, type: r.from.type, size: 80),
            const SizedBox(height: 10),
            Text(r.from.name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18)),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: kCard2, borderRadius: BorderRadius.circular(16)),
              child: Row(children: [
                const Icon(Icons.insert_drive_file_rounded, color: kAccent, size: 36),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(r.files.length == 1 ? first.name : '${r.files.length} archivos',
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
                    Text(fmtSize(r.totalSize), style: const TextStyle(color: kMuted, fontSize: 13)),
                  ]),
                ),
              ]),
            ),
            const SizedBox(height: 22),
            Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
              _round(Icons.close_rounded, kDanger, () => Navigator.pop(context, false)),
              _round(Icons.check_rounded, kOk, () => Navigator.pop(context, true)),
            ]),
          ]),
        ),
      ),
    );
  }

  Widget _round(IconData icon, Color color, VoidCallback onTap) => SizedBox(
        width: 84,
        height: 84,
        child: IconButton.filled(
          onPressed: onTap,
          style: IconButton.styleFrom(backgroundColor: color, foregroundColor: const Color(0xFF0F172A)),
          icon: Icon(icon, size: 44),
        ),
      );
}
