import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import 'main.dart';
import 'notifier.dart';
import 'emoji_data.dart';
import 'groups.dart';
import 'pending.dart';
import 'state.dart';
import 'transfer.dart';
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
  const ChatPage({super.key, required this.peerId, this.onAttach});

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  final _ctrl = TextEditingController();
  final _focus = FocusNode();
  bool _showEmoji = false;
  bool _hasText = false;

  // Notas de voz
  final VoiceRecorder _rec = VoiceRecorder();
  bool _recording = false;
  Timer? _recTick;
  static const _maxRecordMs = 5 * 60 * 1000;

  String get id => widget.peerId;
  bool get _isGroup => id.startsWith('g:');
  Map<String, dynamic>? get _group => _isGroup ? Groups.byId(id.substring(2)) : null;

  @override
  void initState() {
    super.initState();
    appState.setOpenChat(id);
    Notifier.clearMessages(id); // leído: se borra su notificación
    _ctrl.addListener(() {
      final has = _ctrl.text.trim().isNotEmpty;
      if (has != _hasText) setState(() => _hasText = has);
    });
    _focus.addListener(() {
      if (_focus.hasFocus && _showEmoji && !isDesktopPlatform) setState(() => _showEmoji = false);
    });
  }

  @override
  void dispose() {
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
    if (m.isVoice) return _deliverVoice(m);
    if (_isGroup) return _deliverGroup(m);
    appState.setMsgStatus(m, MsgStatus.sending);
    final targets = _targets();
    if (targets.isEmpty) {
      appState.setMsgStatus(m, MsgStatus.failed);
      return;
    }
    final res = await Future.wait(targets.map((p) => client.sendText(p, m.text)));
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

  /// Chat grupal: a cada miembro conectado ahora; a los demás, cuando aparezcan.
  Future<void> _deliverGroup(ChatMessage m) async {
    final g = _group;
    if (g == null) {
      appState.setMsgStatus(m, MsgStatus.failed);
      return;
    }
    final wire = Groups.wire(g, appState.me.id, appState.me.name);
    var failed = 0;
    await Future.wait(Groups.members(g).map((mid) async {
      final p = appState.peers[mid];
      if (p != null && await client.sendText(p, m.text, group: wire)) return;
      // no está o falló: queda pendiente para cuando aparezca
      final known = Pending.known[mid]?['peer'];
      final target = p ??
          (known is Map
              ? Peer.fromJson(Map<String, dynamic>.from(known), ip: '')
              : Peer.fromJson({'id': mid, 'name': '${(g['names'] as Map?)?[mid] ?? 'Equipo'}', 'type': 'phone'}, ip: ''));
      Pending.addText(target, m.text, group: wire);
      failed++;
    }));
    appState.setMsgStatus(m, MsgStatus.sent);
    if (failed > 0 && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Text('$failed ${failed == 1 ? 'miembro no está conectado: le llega' : 'miembros no están conectados: les llega'} '
            'cuando aparezca${failed == 1 ? '' : 'n'}', style: TextStyle(color: kText)),
      ));
    }
  }

  void _send() {
    final text = _ctrl.text.trim();
    if (text.isEmpty) return;
    _ctrl.clear();
    if (_isGroup) {
      final g = _group;
      _deliverGroup(appState.addOutgoingGroup(id.substring(2), '${g?['name'] ?? 'Grupo'}', text));
      if (isDesktopPlatform) _focus.requestFocus();
      return;
    }
    _deliver(appState.addOutgoing(id, text));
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
    showGlassSheet(
      context,
      (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
        child: Row(children: [
          if (!m.isVoice)
            Expanded(
              child: BigAction(
                icon: Icons.copy_rounded,
                label: 'Copiar',
                onTap: () {
                  Clipboard.setData(ClipboardData(text: m.text));
                  Navigator.pop(ctx);
                },
              ),
            ),
          if (m.mine && m.status == MsgStatus.failed) ...[
            const SizedBox(width: 14),
            Expanded(
              child: BigAction(
                icon: Icons.refresh_rounded,
                label: 'Reintentar',
                onTap: () {
                  Navigator.pop(ctx);
                  _deliver(m);
                },
              ),
            ),
          ],
          const SizedBox(width: 14),
          Expanded(
            child: BigAction(
              icon: Icons.delete_outline_rounded,
              label: 'Borrar',
              color: kDanger,
              onTap: () {
                appState.deleteMessage(id, m);
                Navigator.pop(ctx);
              },
            ),
          ),
        ]),
      ),
    );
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
    final big = !m.isVoice && _onlyEmoji(m.text);
    final url = m.isVoice ? null : _urlRe.firstMatch(m.text)?.group(0);
    final fg = m.mine ? const Color(0xFF0B1220) : kText;
    final meta = Row(mainAxisSize: MainAxisSize.min, children: [
      Text(_hm(m.at), style: TextStyle(fontSize: 11, color: big ? kMuted : fg.withValues(alpha: .65))),
      if (m.mine) ...[
        const SizedBox(width: 4),
        switch (m.status) {
          MsgStatus.sending => Icon(Icons.schedule_rounded, size: 14, color: big ? kMuted : fg.withValues(alpha: .65)),
          MsgStatus.sent => Icon(Icons.done_rounded, size: 15, color: big ? kMuted : fg.withValues(alpha: .8)),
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
          gradient: m.mine ? const LinearGradient(colors: [Color(0xFF38BDF8), Color(0xFF818CF8)]) : null,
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
          Align(
            alignment: Alignment.centerLeft,
            child: m.isVoice
                ? VoiceBubbleContent(m: m, fg: fg)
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
        child: Padding(padding: const EdgeInsets.symmetric(vertical: 3), child: content),
      ),
    );
  }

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
      style: const TextStyle(fontSize: 16),
      decoration: InputDecoration(
        hintText: 'Mensaje',
        filled: true,
        fillColor: kCard.withValues(alpha: .9),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none),
        prefixIcon: IconButton(
          onPressed: _toggleEmoji,
          icon: Icon(_showEmoji ? Icons.keyboard_rounded : Icons.emoji_emotions_outlined, size: 26),
        ),
        suffixIcon: widget.onAttach == null || _isGroup
            ? null
            : IconButton(
                onPressed: () => widget.onAttach!(id),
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
        _hasText || _isGroup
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
        final msgs = appState.chatWith(id);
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
                        decoration: const BoxDecoration(shape: BoxShape.circle, gradient: kGradient),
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
                  if (_isGroup)
                    Text('${members.length + 1} miembros · $onlineCount ${onlineCount == 1 ? 'conectado' : 'conectados'}',
                        style: TextStyle(fontSize: 12, color: kMuted)),
                ]),
              ),
            ]),
            actions: [
              IconButton(onPressed: msgs.isEmpty ? null : _confirmClear, icon: const Icon(Icons.delete_sweep_rounded), iconSize: 28),
              const SizedBox(width: 6),
            ],
          ),
          body: Column(children: [
            Expanded(
              child: msgs.isEmpty
                  ? Center(child: Icon(Icons.forum_rounded, size: 96, color: kCard2))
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
            SafeArea(top: false, child: _inputBar()),
            if (_showEmoji) _emojiPanel(),
          ]),
        );
      },
    );
  }
}
