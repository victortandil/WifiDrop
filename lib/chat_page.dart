import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import 'main.dart';
import 'notifier.dart';
import 'emoji_data.dart';
import 'game_card.dart';
import 'calls.dart';
import 'groups.dart';
import 'pending.dart';
import 'state.dart';
import 'transfer.dart';
import 'viewer_page.dart';
import 'voice.dart';
import 'widgets.dart';


final _urlRe = RegExp(r'https?://[^\s]+');

/// true si el texto son solo emojis (se muestran grandes, sin globo).
bool _onlyEmoji(String t) {
  final s = t.replaceAll(RegExp(r'\s'), '');
  if (s.isEmpty || s.runes.length > 8) return false;
  return !RegExp(r'[A-Za-z0-9À-ÿ.,;:!?¿¡()\[\]{}"' "'" r'@#$%&*+=/\\<>_-]').hasMatch(s);
}

String _two(int n) => n.toString().padLeft(2, '0');
String _hm(DateTime t) => '${_two(t.hour)}:${_two(t.minute)}';
bool _sameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;
String _dayLabel(DateTime t) {
  final now = DateTime.now();
  if (_sameDay(t, now)) return 'Hoy';
  if (_sameDay(t, now.subtract(const Duration(days: 1)))) return 'Ayer';
  return '${_two(t.day)}/${_two(t.month)}/${t.year}';
}

class ChatPage extends StatefulWidget {
  final String peerId;
  /// Callback para enviar archivos a este destino (lo provee la pantalla principal).
  final Future<void> Function(String peerId)? onAttach;
  /// Abrir ya filtrado por esta búsqueda (desde "Buscar en los chats").
  final String? search;
  const ChatPage({super.key, required this.peerId, this.onAttach, this.search});

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  final _ctrl = TextEditingController();
  final _focus = FocusNode();
  bool _showEmoji = false;
  bool _hasText = false;
  ChatMessage? _replying; // mensaje al que se está respondiendo
  String? _query; // búsqueda dentro del chat (null = sin buscar)
  late final _searchCtrl = TextEditingController(text: widget.search ?? '');

  // Notas de voz
  final VoiceRecorder _rec = VoiceRecorder();
  bool _recording = false;
  Timer? _recTick;
  static const _maxRecordMs = 5 * 60 * 1000;

  String get id => widget.peerId;
  bool get _isGroup => id.startsWith('g:');

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.search != null && _query == null) _query = widget.search;
  }
  Map<String, dynamic>? get _group => _isGroup ? Groups.byId(id.substring(2)) : null;

  @override
  void initState() {
    super.initState();
    appState.setOpenChat(id);
    Notifier.clearMessages(id); // leído: se borra su notificación
    _ctrl.addListener(() {
      final has = _ctrl.text.trim().isNotEmpty;
      if (has != _hasText) setState(() => _hasText = has);
      // avisar «está escribiendo», como mucho cada 3 segundos
      final now = DateTime.now();
      if (has && id != 'all' && now.difference(_typingSent).inSeconds >= 3) {
        _typingSent = now;
        for (final p in _opTargets()) {
          if (p.has('msgop')) client.sendMsgOp(p, _op({'op': 'typing'})).catchError((_) => false);
        }
      }
    });
    // para que el «escribiendo…» se apague solo cuando deja de llegar
    _typeTick = Timer.periodic(const Duration(seconds: 2), (_) {
      final t = appState.typing[id];
      if (t != null && mounted) {
        if (DateTime.now().difference(t.$1).inSeconds > 8) appState.typing.remove(id);
        setState(() {});
      }
    });
    _focus.addListener(() {
      if (_focus.hasFocus && _showEmoji && !isDesktopPlatform) setState(() => _showEmoji = false);
    });
  }

  DateTime _typingSent = DateTime.fromMillisecondsSinceEpoch(0);
  Timer? _typeTick;

  /// Quién está escribiendo ahora en esta conversación (null si nadie).
  String? get _typingName {
    final t = appState.typing[id];
    if (t == null || DateTime.now().difference(t.$1).inSeconds > 5) return null;
    // si después de avisar ya llegó su mensaje, terminó de escribir
    final last = appState.chatWith(id).where((m) => !m.mine).lastOrNull;
    return last != null && last.at.isAfter(t.$1) ? null : t.$2;
  }

  String _ago(int ms) {
    final at = DateTime.fromMillisecondsSinceEpoch(ms), d = DateTime.now().difference(at);
    String two(int n) => n.toString().padLeft(2, '0');
    if (d.inMinutes < 2) return 'recién';
    if (d.inMinutes < 60) return 'hace ${d.inMinutes} min';
    if (d.inHours < 24 && at.day == DateTime.now().day) return 'hoy a las ${two(at.hour)}:${two(at.minute)}';
    if (d.inDays < 2) return 'ayer a las ${two(at.hour)}:${two(at.minute)}';
    return 'el ${two(at.day)}/${two(at.month)}';
  }

  @override
  void dispose() {
    _typeTick?.cancel();
    appState.openChat = null;
    _recTick?.cancel();
    if (_recording) _rec.cancel();
    _rec.dispose();
    _ctrl.dispose();
    _focus.dispose();
    super.dispose();
  }

  List<Peer> _targets() =>
      id == 'all' ? appState.peerList : [if (appState.peers[id] != null) appState.peers[id]!];

  Future<void> _deliver(ChatMessage m) async {
    if (m.game != null) {
      final p = appState.peers[id];
      final ok = p != null && await client.sendGame(p, m.id, m.game!);
      appState.setMsgStatus(m, ok ? MsgStatus.sent : MsgStatus.failed);
      return;
    }
    if (m.isVoice) return _deliverVoice(m);
    if (m.file != null) return _deliverFile(m);
    if (_isGroup) return _deliverGroup(m);
    appState.setMsgStatus(m, MsgStatus.sending);
    final targets = _targets();
    if (targets.isEmpty) {
      appState.setMsgStatus(m, MsgStatus.failed);
      return;
    }
    final res = await Future.wait(targets.map((p) => client.sendText(p, m.text, mid: m.id, reply: m.replyTo)));
    appState.setMsgStatus(m, res.every((r) => r) ? MsgStatus.sent : MsgStatus.failed);
  }

  // ---------- Notas de voz ----------
  Future<void> _startRecording() async {
    final ok = await _rec.start(appState.voiceDir);
    if (!mounted) return;
    if (!ok) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No se pudo usar el micrófono (revisá el permiso)')));
      return;
    }
    setState(() => _recording = true);
    _recTick = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (!mounted) return;
      if (_rec.elapsedMs >= _maxRecordMs) {
        _stopRecording(send: true);
      } else {
        setState(() {});
      }
    });
  }

  Future<void> _stopRecording({required bool send}) async {
    _recTick?.cancel();
    if (!send) {
      await _rec.cancel();
      if (mounted) setState(() => _recording = false);
      return;
    }
    final r = await _rec.stop();
    if (mounted) setState(() => _recording = false);
    if (r == null) return;
    final (path, ms) = r;
    if (ms < 700) {
      File(path).delete().catchError((_) => File(path)); // demasiado corta: se descarta
      return;
    }
    if (_isGroup) {
      final g = _group;
      final m = appState.addOutgoingGroup(id.substring(2), '${g?['name'] ?? 'Grupo'}', '🎤 Nota de voz', audio: path, ms: ms);
      final out = OutFile(path, 'Nota de voz.${path.split('.').last}', await File(path).length());
      await _toGroup(m, files: [out], voiceMs: ms);
      return;
    }
    _deliverVoice(appState.addOutgoingVoice(id, path, ms));
  }

  Future<void> _deliverVoice(ChatMessage m) async {
    appState.setMsgStatus(m, MsgStatus.sending);
    final targets = _targets();
    final f = File(m.audio!);
    if (targets.isEmpty || !await f.exists()) {
      appState.setMsgStatus(m, MsgStatus.failed);
      return;
    }
    final ext = m.audio!.split('.').last;
    final out = OutFile(m.audio!, 'Nota de voz.$ext', await f.length());
    final res = await Future.wait(targets.map((p) async {
      if (p.web) {
        appState.offerWebFile(p, out.path, out.name, out.size);
        return true;
      }
      // Versión vieja sin notas de voz: le llega como archivo común
      final r = await client.sendFiles(p, [out], voiceMs: p.has('voice') ? m.ms : null);
      return r == SendResult.ok;
    }));
    appState.setMsgStatus(m, res.every((r) => r) ? MsgStatus.sent : MsgStatus.failed);
  }

  /// Reintentar un adjunto que no salió.
  Future<void> _deliverFile(ChatMessage m) async {
    appState.setMsgStatus(m, MsgStatus.sending);
    OutFile out;
    try {
      out = await OutFile.fromPath(m.file!, name: m.text.replaceFirst('📎 ', ''));
    } catch (_) {
      appState.setMsgStatus(m, MsgStatus.failed);
      return;
    }
    if (_isGroup) return _toGroup(m, files: [out]);
    final targets = _targets().where((p) => !p.web).toList();
    if (targets.isEmpty) {
      appState.setMsgStatus(m, MsgStatus.failed);
      return;
    }
    final res = await Future.wait(targets.map((p) => client.sendFiles(p, [out], chat: true)));
    appState.setMsgStatus(m, res.every((r) => r == SendResult.ok) ? MsgStatus.sent : MsgStatus.failed);
  }

  /// Chat grupal: a cada miembro conectado ahora; a los demás, cuando aparezcan.
  Future<void> _deliverGroup(ChatMessage m) => _toGroup(m);

  Future<void> _toGroup(ChatMessage m, {List<OutFile>? files, int? voiceMs}) async {
    final g = _group;
    if (g == null) {
      appState.setMsgStatus(m, MsgStatus.failed);
      return;
    }
    final wire = Groups.wire(g, appState.me.id, appState.me.name);
    var later = 0;
    await Future.wait(Groups.members(g).map((mid) async {
      final p = appState.peers[mid];
      if (p != null) {
        final ok = files != null
            ? await client.sendFiles(p, files, voiceMs: voiceMs, group: wire) == SendResult.ok
            : await client.sendText(p, m.text, group: wire, mid: m.id, reply: m.replyTo);
        if (ok) return;
      }
      // no está o falló: queda pendiente para cuando aparezca
      final known = Pending.known[mid]?['peer'];
      final target = p ??
          (known is Map
              ? Peer.fromJson(Map<String, dynamic>.from(known), ip: '')
              : Peer.fromJson({'id': mid, 'name': '${(g['names'] as Map?)?[mid] ?? 'Equipo'}', 'type': 'phone'}, ip: ''));
      files != null
          ? Pending.addFiles(target, files, group: wire, voiceMs: voiceMs)
          : Pending.addText(target, m.text, group: wire, mid: m.id);
      later++;
    }));
    appState.setMsgStatus(m, MsgStatus.sent);
    if (later > 0 && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Text('$later ${later == 1 ? 'miembro no está conectado: le llega' : 'miembros no están conectados: les llega'} '
            'cuando aparezca${later == 1 ? '' : 'n'}', style: TextStyle(color: kText)),
      ));
    }
  }

  /// Archivos al chat grupal: a todos los miembros (quedan en su bandeja y se avisa en el chat).
  Future<void> _attachToGroup() async {
    final picked = await FilePicker.pickFiles(type: FileType.any);
    final files = <OutFile>[];
    for (final f in picked) {
      if (f.path == null) continue;
      try {
        files.add(await OutFile.fromPath(f.path!, name: f.name));
      } catch (_) {}
    }
    if (files.isEmpty) return;
    final g = _group;
    // un mensaje por archivo: así cada uno se ve (y se abre) en la conversación
    for (final f in files) {
      await _toGroup(appState.addOutgoingGroup(id.substring(2), '${g?['name'] ?? 'Grupo'}', '📎 ${f.name}', file: f.path, fsize: f.size), files: [f]);
    }
  }

  // ---------- Responder, reaccionar, fijar ----------
  Map<String, dynamic> _quote(ChatMessage m) => {
        'id': m.id,
        'text': m.text.length > 140 ? '${m.text.substring(0, 140)}…' : m.text,
        'from': m.mine ? appState.me.name : (m.from ?? appState.chatName(id)),
      };

  void _replyTo(ChatMessage m) {
    setState(() => _replying = m);
    _focus.requestFocus();
  }

  Future<void> _react(ChatMessage m, String emoji) async {
    final now = appState.react(m, emoji);
    if (_isGroup) {
      final g = _group;
      if (g == null) return;
      final wire = Groups.wire(g, appState.me.id, appState.me.name);
      for (final mid in Groups.members(g)) {
        final p = appState.peers[mid];
        if (p != null) client.sendReaction(p, m.id, now, group: wire);
      }
    } else {
      final p = appState.peers[id];
      if (p != null) client.sendReaction(p, m.id, now);
    }
  }

  void _send() {
    final text = _ctrl.text.trim();
    if (text.isEmpty) return;
    _ctrl.clear();
    final reply = _replying == null ? null : _quote(_replying!);
    if (_replying != null) setState(() => _replying = null);
    if (_isGroup) {
      final g = _group;
      _deliverGroup(appState.addOutgoingGroup(id.substring(2), '${g?['name'] ?? 'Grupo'}', text, reply: reply));
      if (isDesktopPlatform) _focus.requestFocus();
      return;
    }
    _deliver(appState.addOutgoing(id, text, reply: reply));
    if (isDesktopPlatform) _focus.requestFocus();
  }

  void _insertEmoji(String e) {
    final sel = _ctrl.selection;
    final text = _ctrl.text;
    final start = sel.isValid ? sel.start : text.length;
    final end = sel.isValid ? sel.end : text.length;
    _ctrl.value = TextEditingValue(
      text: text.replaceRange(start, end, e),
      selection: TextSelection.collapsed(offset: start + e.length),
    );
  }

  void _toggleEmoji() {
    setState(() => _showEmoji = !_showEmoji);
    if (_showEmoji && !isDesktopPlatform) {
      _focus.unfocus();
    } else {
      _focus.requestFocus();
    }
  }

  void _messageMenu(ChatMessage m) {
    const quick = ['👍', '❤️', '😂', '😮', '😢', '🙏'];
    showGlassSheet(
      context,
      (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (id != 'all')
            Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
              for (final e in quick)
                InkWell(
                  borderRadius: BorderRadius.circular(30),
                  onTap: () {
                    Navigator.pop(ctx);
                    _react(m, e);
                  },
                  child: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: m.reactions['me'] == e ? kAccent.withValues(alpha: .3) : Colors.transparent,
                    ),
                    child: Text(e, style: const TextStyle(fontSize: 30)),
                  ),
                ),
            ]),
          if (_isGroup && m.mine)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(m.readBy.isEmpty ? 'Todavía no lo leyó nadie' : 'Leído por: ${m.readBy.values.join(', ')}', textAlign: TextAlign.center, style: TextStyle(color: kMuted)),
            ),
          const SizedBox(height: 14),
          Wrap(spacing: 12, runSpacing: 12, alignment: WrapAlignment.center, children: [
            SizedBox(
              width: 86,
              child: BigAction(
                icon: Icons.reply_rounded,
                label: 'Responder',
                onTap: () {
                  Navigator.pop(ctx);
                  _replyTo(m);
                },
              ),
            ),
            if (!m.isVoice)
              SizedBox(
                width: 86,
                child: BigAction(
                  icon: Icons.copy_rounded,
                  label: 'Copiar',
                  onTap: () {
                    Clipboard.setData(ClipboardData(text: m.text));
                    Navigator.pop(ctx);
                  },
                ),
              ),
            SizedBox(
              width: 86,
              child: BigAction(
                icon: m.pinned ? Icons.push_pin_outlined : Icons.push_pin_rounded,
                label: m.pinned ? 'Desfijar' : 'Fijar',
                onTap: () {
                  appState.setPinned(m, !m.pinned);
                  Navigator.pop(ctx);
                },
              ),
            ),
            if ((m.mine || m.game != null) && m.status == MsgStatus.failed)
              SizedBox(
                width: 86,
                child: BigAction(
                  icon: Icons.refresh_rounded,
                  label: 'Reintentar',
                  onTap: () {
                    Navigator.pop(ctx);
                    _deliver(m);
                  },
                ),
              ),
            if (m.mine && !m.isVoice && m.file == null && m.game == null && id != 'all')
              SizedBox(
                width: 86,
                child: BigAction(
                  icon: Icons.edit_rounded,
                  label: 'Editar',
                  onTap: () {
                    Navigator.pop(ctx);
                    _editMessage(m);
                  },
                ),
              ),
            if (m.mine && id != 'all')
              SizedBox(
                width: 86,
                child: BigAction(
                  icon: Icons.delete_forever_rounded,
                  label: 'Borrar para todos',
                  color: kDanger,
                  onTap: () {
                    Navigator.pop(ctx);
                    _deleteForAll(m);
                  },
                ),
              ),
            SizedBox(
              width: 86,
              child: BigAction(
                icon: Icons.delete_outline_rounded,
                label: m.mine ? 'Borrar acá' : 'Borrar',
                color: kDanger,
                onTap: () {
                  appState.deleteMessage(id, m);
                  Navigator.pop(ctx);
                },
              ),
            ),
          ]),
        ]),
      ),
    );
  }

  // ---------- Leído, editar y borrar para todos ----------
  List<Peer> _opTargets() => _isGroup
      ? [if (_group != null) for (final pid in Groups.members(_group!)) if (appState.peers[pid] != null) appState.peers[pid]!]
      : _targets();
  Map<String, dynamic> _op(Map<String, dynamic> op) => {'from': appState.me.toJson(), ...op, if (_isGroup) 'group': {'id': id.substring(2)}};

  void _say(String t) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(t)));
  }

  bool _acking = false;

  /// Cuántos integrantes tiene el grupo además de mí.
  int get _others => _group == null ? 1 : Groups.members(_group!).where((x) => x != appState.me.id).length;

  /// Avisar que leí lo que me mandaron, con la conversación a la vista (en grupos, a cada integrante conectado).
  Future<void> _ackReads() async {
    if (_acking || id == 'all' || !Notifier.inForeground) return;
    _acking = true;
    try {
      final all = appState.chatWith(id);
      if (_isGroup) {
        for (final p in _opTargets()) {
          if (!p.has('msgop')) continue;
          final pend = [for (final m in all) if (!m.mine && !m.ackTo.contains(p.id)) m];
          if (pend.isEmpty) continue;
          if (await client.sendMsgOp(p, _op({'op': 'read', 'mids': [for (final m in pend) m.id]}))) appState.markAcked(pend, to: p.id);
        }
        return;
      }
      final p = appState.peers[id];
      if (p == null || !p.has('msgop')) return;
      final pend = [for (final m in all) if (!m.mine && !m.acked) m];
      if (pend.isEmpty) return;
      if (await client.sendMsgOp(p, _op({'op': 'read', 'mids': [for (final m in pend) m.id]}))) appState.markAcked(pend);
    } finally {
      _acking = false;
    }
  }

  Future<void> _editMessage(ChatMessage m) async {
    final ctrl = TextEditingController(text: m.text);
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kCard,
        title: const Text('Editar mensaje'),
        content: TextField(controller: ctrl, autofocus: true, minLines: 1, maxLines: 6),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text.trim()), child: const Text('Guardar')),
        ],
      ),
    );
    if (text == null || text.isEmpty || text == m.text) return;
    appState.editMessage(m, text);
    final ts = _opTargets();
    final res = await Future.wait(ts.map((p) => client.sendMsgOp(p, _op({'op': 'edit', 'mid': m.id, 'text': text}))));
    if (ts.isEmpty || res.any((r) => !r)) _say('Se editó acá. Al otro no le llegó el cambio (no está conectado o tiene una versión vieja).');
  }

  Future<void> _deleteForAll(ChatMessage m) async {
    final ts = _opTargets();
    final res = await Future.wait(ts.map((p) => client.sendMsgOp(p, _op({'op': 'del', 'mid': m.id}))));
    appState.deleteMessage(id, m);
    if (ts.isEmpty || res.any((r) => !r)) _say('Se borró acá. Al otro no se le pudo borrar (no está conectado o tiene una versión vieja).');
  }

  Future<void> _confirmClear() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kCard,
        icon: Icon(Icons.delete_sweep_rounded, size: 44, color: kDanger),
        title: const Text('¿Borrar la conversación?', textAlign: TextAlign.center),
        actionsAlignment: MainAxisAlignment.spaceEvenly,
        actions: [
          IconButton.filledTonal(iconSize: 30, onPressed: () => Navigator.pop(ctx, false), icon: const Icon(Icons.close_rounded)),
          IconButton.filled(
            iconSize: 30,
            style: IconButton.styleFrom(backgroundColor: kDanger),
            onPressed: () => Navigator.pop(ctx, true),
            icon: const Icon(Icons.check_rounded),
          ),
        ],
      ),
    );
    if (ok == true) appState.clearChat(id);
  }

  // ---------- UI ----------
  Widget _bubble(ChatMessage m) {
    if (m.game != null) {
      return Align(
        alignment: m.mine ? Alignment.centerRight : Alignment.centerLeft,
        child: GestureDetector(
          onLongPress: () => _messageMenu(m),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(crossAxisAlignment: m.mine ? CrossAxisAlignment.end : CrossAxisAlignment.start, children: [
              GameCard(m: m, peerId: id),
              if (m.status == MsgStatus.failed)
                Text('No se pudo mandar · mantené presionado para reintentar', style: TextStyle(color: kDanger, fontSize: 12)),
            ]),
          ),
        ),
      );
    }
    final big = !m.isVoice && m.file == null && _onlyEmoji(m.text);
    final url = m.isVoice || m.file != null ? null : _urlRe.firstMatch(m.text)?.group(0);
    // alto contraste: la letra de mis mensajes es clara u oscura según el color del globo en este tema
    final mineDark = (kBubbleGradient.colors.first.computeLuminance() + kBubbleGradient.colors.last.computeLuminance()) / 2 < .42;
    final fg = m.mine ? (mineDark ? Colors.white : const Color(0xFF0B1220)) : kText;
    final meta = Row(mainAxisSize: MainAxisSize.min, children: [
      if (m.edited) Text('editado · ', style: TextStyle(fontSize: 11, fontStyle: FontStyle.italic, color: big ? kMuted : fg.withValues(alpha: .65))),
      Text(_hm(m.at), style: TextStyle(fontSize: 11, color: big ? kMuted : fg.withValues(alpha: .65))),
      if (m.mine) ...[
        const SizedBox(width: 4),
        switch (m.status) {
          MsgStatus.sending => Icon(Icons.schedule_rounded, size: 14, color: big ? kMuted : fg.withValues(alpha: .65)),
          // un tilde: enviado · dos tildes azules: lo leyó
          // en grupos: dos tildes grises si lo leyó alguno, azules si lo leyeron todos
          MsgStatus.sent => m.read || (_isGroup && m.readBy.isNotEmpty && m.readBy.length >= _others)
              ? Icon(Icons.done_all_rounded, size: 16, color: big || mineDark ? const Color(0xFF7DD3FC) : const Color(0xFF0048D9))
              : (_isGroup && m.readBy.isNotEmpty
                  ? Icon(Icons.done_all_rounded, size: 16, color: big ? kMuted : fg.withValues(alpha: .8))
                  : Icon(Icons.done_rounded, size: 15, color: big ? kMuted : fg.withValues(alpha: .8))),
          MsgStatus.failed => Icon(Icons.error_rounded, size: 15, color: kDanger),
        },
      ],
    ]);

    Widget content;
    if (big) {
      content = Column(crossAxisAlignment: m.mine ? CrossAxisAlignment.end : CrossAxisAlignment.start, children: [
        Text(m.text, style: const TextStyle(fontSize: 44)),
        meta,
      ]);
    } else {
      content = Container(
        constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * .78 > 520 ? 520 : MediaQuery.of(context).size.width * .78),
        padding: const EdgeInsets.fromLTRB(12, 8, 10, 6),
        decoration: BoxDecoration(
          gradient: m.mine ? kBubbleGradient : null,
          color: m.mine ? null : kCard.withValues(alpha: .88),
          border: m.mine ? null : Border.all(color: kGlassBorder),
          boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 8, offset: Offset(0, 2))],
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(18),
            topRight: const Radius.circular(18),
            bottomLeft: Radius.circular(m.mine ? 18 : 4),
            bottomRight: Radius.circular(m.mine ? 4 : 18),
          ),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.end, mainAxisSize: MainAxisSize.min, children: [
          // en grupos: quién lo mandó
          if (!m.mine && m.from != null)
            Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: Text(m.from!,
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: colorFor(m.from!))),
              ),
            ),
          if (m.replyTo != null) _quoteBox(m.replyTo!, fg),
          Align(
            alignment: Alignment.centerLeft,
            child: m.isVoice
                ? VoiceBubbleContent(m: m, fg: fg)
                : m.file != null
                    ? FileBubbleContent(m: m, fg: fg)
                    : Text(m.text, style: TextStyle(color: fg, fontSize: 16, height: 1.3)),
          ),
          if (url != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Material(
                color: Colors.black.withValues(alpha: m.mine ? .12 : .25),
                borderRadius: BorderRadius.circular(10),
                child: InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Icons.open_in_new_rounded, size: 16, color: fg),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(Uri.tryParse(url)?.host ?? url,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: fg, fontWeight: FontWeight.w600, fontSize: 13)),
                      ),
                    ]),
                  ),
                ),
              ),
            ),
          const SizedBox(height: 2),
          meta,
        ]),
      );
    }

    return Align(
      alignment: m.mine ? Alignment.centerRight : Alignment.centerLeft,
      child: GestureDetector(
        onLongPress: () => _messageMenu(m),
        onSecondaryTap: () => _messageMenu(m),
        onTap: m.mine && m.status == MsgStatus.failed ? () => _messageMenu(m) : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Column(
            crossAxisAlignment: m.mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(mainAxisSize: MainAxisSize.min, children: [
                if (m.pinned && m.mine) Icon(Icons.push_pin_rounded, size: 14, color: kMuted),
                Flexible(child: content),
                if (m.pinned && !m.mine) Icon(Icons.push_pin_rounded, size: 14, color: kMuted),
              ]),
              if (m.reactions.isNotEmpty) _reactionChip(m),
            ],
          ),
        ),
      ),
    );
  }

  /// Cita del mensaje al que responde (tocarla busca ese mensaje).
  Widget _quoteBox(Map<String, dynamic> q, Color fg) => GestureDetector(
        onTap: () => setState(() {
          _query = '${q['text']}'.split('\n').first;
          _searchCtrl.text = _query!;
        }),
        child: Container(
          margin: const EdgeInsets.only(bottom: 6),
          padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: .14),
            borderRadius: BorderRadius.circular(10),
            border: Border(left: BorderSide(color: fg.withValues(alpha: .7), width: 3)),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text('${q['from'] ?? ''}', style: TextStyle(color: fg, fontSize: 12, fontWeight: FontWeight.w700)),
            Text('${q['text'] ?? ''}',
                maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: fg.withValues(alpha: .85), fontSize: 13)),
          ]),
        ),
      );

  /// Reacciones agrupadas: 👍 2 ❤️ 1
  Widget _reactionChip(ChatMessage m) {
    final counts = <String, int>{};
    for (final e in m.reactions.values) {
      counts[e] = (counts[e] ?? 0) + 1;
    }
    final who = m.reactions.entries.map((e) => '${e.value} ${e.key == 'me' ? 'Vos' : e.key}').join('\n');
    return Transform.translate(
      offset: const Offset(0, -4),
      child: Tooltip(
        message: who,
        child: GestureDetector(
          onTap: () => _messageMenu(m),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: kCard,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: kGlassBorder),
            ),
            child: Text(
              counts.entries.map((e) => e.value > 1 ? '${e.key} ${e.value}' : e.key).join('  '),
              style: const TextStyle(fontSize: 15),
            ),
          ),
        ),
      ),
    );
  }

  /// Barra "respondiendo a…" arriba del campo de texto.
  Widget _replyBar() {
    final q = _quote(_replying!);
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 0),
      padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
      decoration: BoxDecoration(
        color: kCard.withValues(alpha: .92),
        borderRadius: BorderRadius.circular(14),
        border: Border(left: BorderSide(color: kAccent, width: 4)),
      ),
      child: Row(children: [
        Icon(Icons.reply_rounded, color: kAccent),
        const SizedBox(width: 8),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text('Respondiendo a ${q['from']}', style: TextStyle(color: kAccent, fontSize: 12, fontWeight: FontWeight.w700)),
            Text('${q['text']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: kMuted)),
          ]),
        ),
        IconButton(onPressed: () => setState(() => _replying = null), icon: const Icon(Icons.close_rounded)),
      ]),
    );
  }

  /// Mensajes fijados (arriba del chat).
  Widget _pinnedBar(List<ChatMessage> pinned) => Material(
        color: kCard.withValues(alpha: .85),
        child: InkWell(
          onTap: () => showGlassSheet(
            context,
            (ctx) => ListView(shrinkWrap: true, padding: const EdgeInsets.all(16), children: [
              const Text('Mensajes fijados', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              for (final m in pinned.reversed)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.push_pin_rounded),
                  title: Text(m.text, maxLines: 3, overflow: TextOverflow.ellipsis),
                  subtitle: Text('${m.mine ? 'Vos' : (m.from ?? appState.chatName(id))} · ${_dayLabel(m.at)} ${_hm(m.at)}',
                      style: TextStyle(color: kMuted)),
                  trailing: IconButton(
                    tooltip: 'Desfijar',
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () {
                      appState.setPinned(m, false);
                      Navigator.pop(ctx);
                    },
                  ),
                ),
            ]),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
            child: Row(children: [
              Icon(Icons.push_pin_rounded, size: 18, color: kAccent),
              const SizedBox(width: 8),
              Expanded(child: Text(pinned.last.text, maxLines: 1, overflow: TextOverflow.ellipsis)),
              if (pinned.length > 1) Text('+${pinned.length - 1}', style: TextStyle(color: kMuted)),
            ]),
          ),
        ),
      );

  Widget _daySeparator(DateTime t) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            decoration: BoxDecoration(color: kCard.withValues(alpha: .75), borderRadius: BorderRadius.circular(12)),
            child: Text(_dayLabel(t), style: TextStyle(color: kMuted, fontSize: 12)),
          ),
        ),
      );

  // ---------- Emojis: categorías + recientes ----------
  static List<String> _recent = [];
  static bool _recentLoaded = false;

  Future<void> _loadRecent() async {
    if (_recentLoaded) return;
    _recentLoaded = true;
    final p = await SharedPreferences.getInstance();
    _recent = p.getStringList('emojiRecientes') ?? [];
    if (mounted) setState(() {});
  }

  void _useEmoji(String e) {
    _insertEmoji(e);
    _recent = [e, ..._recent.where((x) => x != e)].take(32).toList();
    SharedPreferences.getInstance().then((p) => p.setStringList('emojiRecientes', _recent));
  }

  Widget _emojiPanel() {
    _loadRecent();
    final cats = [
      if (_recent.isNotEmpty) EmojiCategory('Recientes', '🕘', ''),
      ...emojiCategories,
    ];
    return Container(
      height: isDesktopPlatform ? 300 : 290,
      color: kCard.withValues(alpha: .94),
      child: DefaultTabController(
        key: ValueKey(cats.length),
        length: cats.length,
        child: Column(children: [
          TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            labelPadding: const EdgeInsets.symmetric(horizontal: 10),
            tabs: [
              for (final c in cats)
                Tooltip(message: c.name, child: Tab(child: Text(c.icon, style: const TextStyle(fontSize: 24)))),
            ],
          ),
          Expanded(
            child: TabBarView(children: [
              for (final c in cats)
                GridView.builder(
                  padding: const EdgeInsets.all(6),
                  gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: isDesktopPlatform ? 46 : 48),
                  itemCount: c.name == 'Recientes' ? _recent.length : c.emojis.length,
                  itemBuilder: (_, i) {
                    final e = c.name == 'Recientes' ? _recent[i] : c.emojis[i];
                    return InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => _useEmoji(e),
                      child: Center(child: Text(e, style: const TextStyle(fontSize: 28))),
                    );
                  },
                ),
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _inputBar() {
    final field = TextField(
      controller: _ctrl,
      focusNode: _focus,
      minLines: 1,
      maxLines: 5,
      textCapitalization: TextCapitalization.sentences,
      style: TextStyle(fontSize: 16, color: kText),
      cursorColor: kAccent,
      decoration: InputDecoration(
        hintText: 'Mensaje',
        hintStyle: TextStyle(color: kMuted),
        filled: true,
        fillColor: kCard.withValues(alpha: .96),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none),
        prefixIcon: IconButton(
          onPressed: _toggleEmoji,
          icon: Icon(_showEmoji ? Icons.keyboard_rounded : Icons.emoji_emotions_outlined, size: 26),
        ),
        suffixIcon: widget.onAttach == null && !_isGroup
            ? null
            : IconButton(
                onPressed: () => _isGroup ? _attachToGroup() : widget.onAttach!(id),
                icon: const Icon(Icons.attach_file_rounded, size: 26),
              ),
      ),
    );
    if (_recording) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(10, 6, 10, 10),
        child: Row(children: [
          IconButton(
            tooltip: 'Descartar',
            onPressed: () => _stopRecording(send: false),
            icon: Icon(Icons.delete_outline_rounded, color: kDanger, size: 30),
          ),
          Expanded(
            child: Container(
              height: 54,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              decoration: BoxDecoration(color: kCard.withValues(alpha: .9), borderRadius: BorderRadius.circular(27)),
              child: Row(children: [
                const RecordingDot(),
                const SizedBox(width: 12),
                Text(fmtMs(_rec.elapsedMs),
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600, fontFeatures: [FontFeature.tabularFigures()])),
                const Spacer(),
                Icon(Icons.mic_rounded, color: kMuted),
              ]),
            ),
          ),
          const SizedBox(width: 8),
          GradientButton(icon: Icons.send_rounded, size: 54, iconSize: 26, onTap: () => _stopRecording(send: true)),
        ]),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 10),
      child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        Expanded(
          // En la compu: Enter envía, Shift+Enter hace un salto de línea
          child: isDesktopPlatform
              ? CallbackShortcuts(bindings: {const SingleActivator(LogicalKeyboardKey.enter): _send}, child: field)
              : field,
        ),
        const SizedBox(width: 8),
        // Sin texto: micrófono para grabar una nota de voz
        _hasText
            ? GradientButton(icon: Icons.send_rounded, size: 54, iconSize: 26, onTap: _send)
            : GradientButton(icon: Icons.mic_rounded, size: 54, iconSize: 28, onTap: _startRecording),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: appState,
      builder: (context, _) {
        final members = _group == null ? const <String>[] : Groups.members(_group!);
        final onlineCount = members.where(appState.peers.containsKey).length;
        final online = _isGroup
            ? onlineCount > 0
            : (id == 'all' ? appState.peers.isNotEmpty : appState.peers.containsKey(id));
        final all = appState.chatWith(id);
        if (_isGroup
            ? _opTargets().any((p) => p.has('msgop') && all.any((m) => !m.mine && !m.ackTo.contains(p.id)))
            : all.any((m) => !m.mine && !m.acked)) {
          WidgetsBinding.instance.addPostFrameCallback((_) => _ackReads());
        }
        final q = (_query ?? '').trim().toLowerCase();
        final msgs = q.isEmpty ? all : [for (final m in all) if (m.text.toLowerCase().contains(q)) m];
        final pinned = [for (final m in all) if (m.pinned) m];
        return Scaffold(
          backgroundColor: Colors.transparent,
          appBar: AppBar(
            backgroundColor: kCard.withValues(alpha: .7),
            titleSpacing: 0,
            title: Row(children: [
              Stack(children: [
                _isGroup
                    ? Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(shape: BoxShape.circle, gradient: kGradient),
                        child: const Icon(Icons.groups_rounded, color: Colors.white, size: 24),
                      )
                    : Avatar(id: id, type: appState.chatType(id), size: 40),
                Positioned(
                  right: 0,
                  bottom: 0,
                  child: Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(
                      color: online ? kOk : kMuted,
                      shape: BoxShape.circle,
                      border: Border.all(color: kCard, width: 2),
                    ),
                  ),
                ),
              ]),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  Text(_isGroup ? '${_group?['name'] ?? appState.chatName(id)}' : appState.chatName(id),
                      overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
                  if (_typingName != null)
                    Text(_isGroup ? '$_typingName está escribiendo…' : 'escribiendo…', overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: kOk, fontStyle: FontStyle.italic))
                  else if (_isGroup)
                    Text('${members.length + 1} miembros · $onlineCount ${onlineCount == 1 ? 'conectado' : 'conectados'}',
                        style: TextStyle(fontSize: 12, color: kMuted))
                  else if (id != 'all')
                    Text(online ? 'en línea' : (Pending.lastSeen(id) > 0 ? 'últ. vez ${_ago(Pending.lastSeen(id))}' : 'sin conexión'),
                        overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: online ? kOk : kMuted)),
                ]),
              ),
            ]),
            actions: [
              if (!_isGroup && id != 'all' && (appState.peers[id]?.has('games') ?? false))
                IconButton(
                  tooltip: 'Jugar',
                  onPressed: () => startGame(context, id),
                  icon: const Icon(Icons.sports_esports_rounded),
                  iconSize: 28,
                ),
              if (Calls.callable(_isGroup ? members : [id]).isNotEmpty)
                IconButton(
                  tooltip: 'Llamar',
                  onPressed: () => Calls.offer(context, Calls.callable(_isGroup ? members : [id])),
                  icon: const Icon(Icons.call_rounded),
                  iconSize: 28,
                ),
              IconButton(
                tooltip: _query == null ? 'Buscar' : 'Cerrar búsqueda',
                onPressed: () => setState(() {
                  _query = _query == null ? '' : null;
                  _searchCtrl.clear();
                }),
                icon: Icon(_query == null ? Icons.search_rounded : Icons.search_off_rounded),
                iconSize: 28,
              ),
              IconButton(onPressed: all.isEmpty ? null : _confirmClear, icon: const Icon(Icons.delete_sweep_rounded), iconSize: 28),
              const SizedBox(width: 6),
            ],
          ),
          body: Column(children: [
            if (_query != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                child: TextField(
                  controller: _searchCtrl,
                  autofocus: widget.search == null,
                  decoration: InputDecoration(
                    hintText: 'Buscar en este chat',
                    prefixIcon: const Icon(Icons.search_rounded),
                    suffixText: q.isEmpty ? null : '${msgs.length}',
                    filled: true,
                    fillColor: kCard.withValues(alpha: .9),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: BorderSide.none),
                  ),
                  onChanged: (v) => setState(() => _query = v),
                ),
              ),
            if (_query == null && pinned.isNotEmpty) _pinnedBar(pinned),
            Expanded(
              child: msgs.isEmpty
                  ? Center(
                      child: q.isNotEmpty
                          ? Text('Ningún mensaje con "$q"', style: TextStyle(color: kMuted))
                          : Icon(Icons.forum_rounded, size: 96, color: kCard2))
                  : ListView.builder(
                      reverse: true,
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                      itemCount: msgs.length,
                      itemBuilder: (context, i) {
                        final idx = msgs.length - 1 - i;
                        final m = msgs[idx];
                        final showDay = idx == 0 || !_sameDay(msgs[idx - 1].at, m.at);
                        return Column(children: [if (showDay) _daySeparator(m.at), _bubble(m)]);
                      },
                    ),
            ),
            for (final t in appState.transfers.where((t) => id == 'all' || t.peer.id == id))
              Padding(padding: const EdgeInsets.fromLTRB(12, 4, 12, 4), child: TransferCard(t: t, onCancel: () => appState.cancelTransfer(t))),
            if (!online)
              Container(
                width: double.infinity,
                color: kCard,
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Icon(Icons.wifi_off_rounded, color: kMuted, size: 20),
              ),
            if (_replying != null) _replyBar(),
            SafeArea(top: false, child: _inputBar()),
            if (_showEmoji) _emojiPanel(),
          ]),
        );
      },
    );
  }
}

/// Un adjunto dentro del chat: las fotos se ven; lo demás, con su ícono, nombre y peso. Al tocarlo se abre.
class FileBubbleContent extends StatelessWidget {
  final ChatMessage m;
  final Color fg;
  const FileBubbleContent({super.key, required this.m, required this.fg});

  static const _img = {'jpg', 'jpeg', 'png', 'gif', 'webp', 'bmp', 'heic'};
  static const _vid = {'mp4', 'mkv', 'mov', 'avi', 'webm', '3gp', 'm4v'};
  static const _aud = {'mp3', 'm4a', 'aac', 'wav', 'ogg', 'opus', 'flac', 'wma'};

  /// Imagen de un video (la saca Android; en la PC no hay con qué, y queda el ícono).
  static final Map<String, Future<String?>> _thumbs = {};
  static Future<String?> _videoThumb(String path) async {
    try {
      if (Platform.isAndroid) return await const MethodChannel('wifidrop/net').invokeMethod<String>('videoThumb', {'path': path});
      if (!Platform.isWindows) return null;
      // Windows: la misma miniatura que muestra el Explorador de archivos, guardada como imagen
      final src = File(path);
      final dir = Directory('${Directory.systemTemp.path}\\wifidrop_vthumbs');
      await dir.create(recursive: true);
      final dst = File('${dir.path}\\${Object.hash(path, await src.length(), (await src.lastModified()).millisecondsSinceEpoch).toUnsigned(32)}.jpg');
      if (await dst.exists() && await dst.length() > 0) return dst.path;
      // de a una por vez: cada una arranca un proceso
      final prev = _winQueue;
      final done = Completer<void>();
      _winQueue = done.future;
      await prev;
      try {
        // el guion va en un archivo (pasado por la línea de comandos se le rompen las comillas)
        final ps = File('${dir.path}\\miniatura.ps1');
        if (!await ps.exists() || await ps.length() != _winThumbScript.length) await ps.writeAsString(_winThumbScript);
        await Process.run('powershell', ['-NoProfile', '-NonInteractive', '-WindowStyle', 'Hidden', '-ExecutionPolicy', 'Bypass', '-File', ps.path],
            environment: {'WD_SRC': path, 'WD_DST': dst.path}).timeout(const Duration(seconds: 25));
      } finally {
        done.complete();
      }
      return await dst.exists() && await dst.length() > 0 ? dst.path : null;
    } catch (_) {
      return null;
    }
  }

  static Future<void> _winQueue = Future.value();
  static const _winThumbScript = r'''
$code = @"
using System; using System.Runtime.InteropServices; using System.Drawing;
public static class WdThumb {
  [ComImport, Guid("bcc18b79-ba16-442f-80c4-8a59c30c463b"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
  interface IShellItemImageFactory { [PreserveSig] int GetImage(SIZE size, int flags, out IntPtr phbm); }
  [StructLayout(LayoutKind.Sequential)] struct SIZE { public int cx; public int cy; }
  [DllImport("shell32.dll", CharSet = CharSet.Unicode, PreserveSig = false)]
  static extern void SHCreateItemFromParsingName(string path, IntPtr pbc, [MarshalAs(UnmanagedType.LPStruct)] Guid riid, [MarshalAs(UnmanagedType.Interface)] out IShellItemImageFactory ppv);
  [DllImport("gdi32.dll")] static extern bool DeleteObject(IntPtr h);
  public static void Save(string src, string dst, int w) {
    IShellItemImageFactory f;
    SHCreateItemFromParsingName(src, IntPtr.Zero, new Guid("bcc18b79-ba16-442f-80c4-8a59c30c463b"), out f);
    IntPtr h; SIZE s; s.cx = w; s.cy = w;
    int hr = f.GetImage(s, 0x8, out h);
    if (hr != 0) throw new Exception("hr " + hr);
    try { using (Bitmap b = Image.FromHbitmap(h)) { b.Save(dst, System.Drawing.Imaging.ImageFormat.Jpeg); } } finally { DeleteObject(h); }
  }
}
"@
Add-Type -TypeDefinition $code -ReferencedAssemblies System.Drawing
[WdThumb]::Save($env:WD_SRC, $env:WD_DST, 480)
''';

  Future<void> _open(BuildContext context) async {
    final ok = await File(m.file!).exists();
    if (!ok) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('El archivo ya no está en este equipo')));
      return;
    }
    final r = await OpenFilex.open(m.file!);
    if (r.type != ResultType.done && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(r.type == ResultType.noAppToOpen ? 'No hay ninguna app instalada para abrir este tipo de archivo' : 'No se pudo abrir el archivo')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final name = m.text.replaceFirst('📎 ', '');
    final ext = name.contains('.') ? name.split('.').last.toLowerCase() : '';
    final f = File(m.file!);
    final here = f.existsSync();
    final icon = _vid.contains(ext)
        ? Icons.movie_rounded
        : _aud.contains(ext)
            ? Icons.audiotrack_rounded
            : _img.contains(ext)
                ? Icons.image_rounded
                : ext == 'pdf'
                    ? Icons.picture_as_pdf_rounded
                    : Icons.insert_drive_file_rounded;
    final tile = Row(mainAxisSize: MainAxisSize.min, children: [
      Container(
        width: 42,
        height: 42,
        decoration: BoxDecoration(color: Colors.black.withValues(alpha: .18), borderRadius: BorderRadius.circular(10)),
        child: Icon(here ? icon : Icons.cloud_off_rounded, color: fg, size: 24),
      ),
      const SizedBox(width: 10),
      Flexible(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Text(name, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: fg, fontSize: 14.5, fontWeight: FontWeight.w700)),
          Text(
            [
              if (m.fsize != null) fmtSize(m.fsize!),
              if (!here) 'ya no está en este equipo' else if (_vid.contains(ext)) 'video · tocá para ver' else if (_aud.contains(ext)) 'audio · tocá para escuchar' else 'tocá para abrir',
            ].join(' · '),
            style: TextStyle(color: fg.withValues(alpha: .7), fontSize: 11.5),
          ),
        ]),
      ),
    ]);
    // audio: se escucha acá mismo, sin salir del chat
    if (here && _aud.contains(ext)) {
      return ListenableBuilder(
        listenable: VoicePlayer.instance,
        builder: (context, _) {
          final vp = VoicePlayer.instance;
          final active = vp.playing == m.file;
          final total = active ? vp.dur.inMilliseconds : 0;
          final progress = active && total > 0 ? (vp.pos.inMilliseconds / total).clamp(0.0, 1.0) : 0.0;
          return SizedBox(
            width: 240,
            child: Row(children: [
              Material(
                color: fg.withValues(alpha: .18),
                shape: const CircleBorder(),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: () => vp.toggle(m.file!),
                  child: SizedBox(width: 42, height: 42, child: Icon(active && !vp.paused ? Icons.pause_rounded : Icons.play_arrow_rounded, color: fg, size: 28)),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  Text('🎵 $name', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: fg, fontSize: 13.5, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 4),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(value: progress, minHeight: 6, color: fg, backgroundColor: fg.withValues(alpha: .2)),
                  ),
                  const SizedBox(height: 3),
                  Text(active && total > 0 ? '${fmtMs(vp.pos.inMilliseconds)} / ${fmtMs(total)}' : (m.fsize != null ? fmtSize(m.fsize!) : ''), style: TextStyle(color: fg.withValues(alpha: .75), fontSize: 11.5)),
                ]),
              ),
            ]),
          );
        },
      );
    }
    // video: una imagen suya con el botón de reproducir (si el equipo puede sacarla)
    if (here && _vid.contains(ext)) {
      return GestureDetector(
        // se reproduce acá adentro (y si este equipo no puede con el formato, ofrece abrirlo con otra app)
        onTap: () => openLocalVideo(context, m.file!, name),
        onLongPress: () => _open(context),
        child: FutureBuilder<String?>(
          future: _thumbs.putIfAbsent(m.file!, () => _videoThumb(m.file!)),
          builder: (context, snap) {
            final t = snap.data;
            if (t == null) return tile;
            return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Stack(alignment: Alignment.center, children: [
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 240, maxHeight: 300),
                    child: Image.file(File(t), fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox(width: 240, height: 135)),
                  ),
                  Container(
                    width: 52,
                    height: 52,
                    decoration: const BoxDecoration(color: Colors.black54, shape: BoxShape.circle),
                    child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 36),
                  ),
                ]),
              ),
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text('🎬 $name${m.fsize != null ? ' · ${fmtSize(m.fsize!)}' : ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: fg.withValues(alpha: .75), fontSize: 11.5)),
              ),
            ]);
          },
        ),
      );
    }
    return GestureDetector(
      onTap: () => _open(context),
      child: here && _img.contains(ext) && ext != 'heic'
          ? Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 240, maxHeight: 300),
                  child: Image.file(f, cacheWidth: 480, fit: BoxFit.cover, errorBuilder: (_, __, ___) => tile),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: fg.withValues(alpha: .75), fontSize: 11.5)),
              ),
            ])
          : tile,
    );
  }
}
