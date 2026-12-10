import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import 'main.dart';
import 'state.dart';
import 'widgets.dart';

const _emojis = [
  '😀', '😂', '🤣', '😊', '😍', '😘', '😎', '🤔', '😅', '😉', '🤗', '😴',
  '😢', '😭', '😡', '😱', '🙄', '🥳', '👍', '👎', '👏', '🙏', '💪', '👌',
  '✌️', '🤝', '🙌', '👀', '❤️', '💔', '🔥', '🎉', '✅', '❌', '⭐', '💯',
  '⚡', '💡', '📁', '📷', '🎵', '⏰', '📌', '🏠', '🚗', '☕', '🍕', '🎁',
];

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

  String get id => widget.peerId;

  @override
  void initState() {
    super.initState();
    appState.setOpenChat(id);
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
    _ctrl.dispose();
    _focus.dispose();
    super.dispose();
  }

  List<Peer> _targets() =>
      id == 'all' ? appState.peerList : [if (appState.peers[id] != null) appState.peers[id]!];

  Future<void> _deliver(ChatMessage m) async {
    appState.setMsgStatus(m, MsgStatus.sending);
    final targets = _targets();
    if (targets.isEmpty) {
      appState.setMsgStatus(m, MsgStatus.failed);
      return;
    }
    final res = await Future.wait(targets.map((p) => client.sendText(p, m.text)));
    appState.setMsgStatus(m, res.every((r) => r) ? MsgStatus.sent : MsgStatus.failed);
  }

  void _send() {
    final text = _ctrl.text.trim();
    if (text.isEmpty) return;
    _ctrl.clear();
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
    showModalBottomSheet(
      context: context,
      backgroundColor: kCard,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
        child: Row(children: [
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
        icon: const Icon(Icons.delete_sweep_rounded, size: 44, color: kDanger),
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
    final big = _onlyEmoji(m.text);
    final url = _urlRe.firstMatch(m.text)?.group(0);
    final fg = m.mine ? const Color(0xFF082F49) : Colors.white;
    final meta = Row(mainAxisSize: MainAxisSize.min, children: [
      Text(_hm(m.at), style: TextStyle(fontSize: 11, color: big ? kMuted : fg.withValues(alpha: .65))),
      if (m.mine) ...[
        const SizedBox(width: 4),
        switch (m.status) {
          MsgStatus.sending => Icon(Icons.schedule_rounded, size: 14, color: big ? kMuted : fg.withValues(alpha: .65)),
          MsgStatus.sent => Icon(Icons.done_rounded, size: 15, color: big ? kMuted : fg.withValues(alpha: .8)),
          MsgStatus.failed => const Icon(Icons.error_rounded, size: 15, color: kDanger),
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
          color: m.mine ? kAccent : kCard2,
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(18),
            topRight: const Radius.circular(18),
            bottomLeft: Radius.circular(m.mine ? 18 : 4),
            bottomRight: Radius.circular(m.mine ? 4 : 18),
          ),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.end, mainAxisSize: MainAxisSize.min, children: [
          Align(
            alignment: Alignment.centerLeft,
            child: Text(m.text, style: TextStyle(color: fg, fontSize: 16, height: 1.3)),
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
            decoration: BoxDecoration(color: kCard, borderRadius: BorderRadius.circular(12)),
            child: Text(_dayLabel(t), style: const TextStyle(color: kMuted, fontSize: 12)),
          ),
        ),
      );

  Widget _emojiPanel() => Container(
        height: 230,
        color: kCard,
        child: GridView.count(
          crossAxisCount: isDesktopPlatform ? 12 : 8,
          padding: const EdgeInsets.all(8),
          children: [
            for (final e in _emojis)
              InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => _insertEmoji(e),
                child: Center(child: Text(e, style: const TextStyle(fontSize: 28))),
              ),
          ],
        ),
      );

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
        fillColor: kCard2,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none),
        prefixIcon: IconButton(
          onPressed: _toggleEmoji,
          icon: Icon(_showEmoji ? Icons.keyboard_rounded : Icons.emoji_emotions_outlined, size: 26),
        ),
        suffixIcon: widget.onAttach == null
            ? null
            : IconButton(
                onPressed: () => widget.onAttach!(id),
                icon: const Icon(Icons.attach_file_rounded, size: 26),
              ),
      ),
    );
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
        SizedBox(
          width: 54,
          height: 54,
          child: IconButton.filled(
            onPressed: _hasText ? _send : null,
            style: IconButton.styleFrom(
              backgroundColor: kAccent,
              foregroundColor: const Color(0xFF082F49),
              disabledBackgroundColor: kCard2,
            ),
            icon: const Icon(Icons.send_rounded, size: 26),
          ),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: appState,
      builder: (context, _) {
        final online = id == 'all' ? appState.peers.isNotEmpty : appState.peers.containsKey(id);
        final msgs = appState.chatWith(id);
        return Scaffold(
          appBar: AppBar(
            backgroundColor: kCard,
            titleSpacing: 0,
            title: Row(children: [
              Stack(children: [
                Avatar(id: id, type: appState.chatType(id), size: 40),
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
                child: Text(appState.chatName(id),
                    overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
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
                  ? const Center(child: Icon(Icons.forum_rounded, size: 96, color: kCard2))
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
              Padding(padding: const EdgeInsets.fromLTRB(12, 4, 12, 4), child: TransferCard(t: t)),
            if (!online)
              Container(
                width: double.infinity,
                color: kCard,
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: const Icon(Icons.wifi_off_rounded, color: kMuted, size: 20),
              ),
            SafeArea(top: false, child: _inputBar()),
            if (_showEmoji) _emojiPanel(),
          ]),
        );
      },
    );
  }
}
