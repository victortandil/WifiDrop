import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:open_filex/open_filex.dart';

import 'main.dart';
import 'state.dart';
import 'widgets.dart';

class InboxPage extends StatelessWidget {
  const InboxPage({super.key});

  static const _images = ['.jpg', '.jpeg', '.png', '.gif', '.webp', '.bmp', '.heic'];

  IconData _fileIcon(String name) {
    final n = name.toLowerCase();
    if (RegExp(r'\.(mp4|mov|mkv|avi|webm|3gp)$').hasMatch(n)) return Icons.movie_rounded;
    if (RegExp(r'\.(mp3|wav|ogg|m4a|flac|aac|opus)$').hasMatch(n)) return Icons.music_note_rounded;
    if (RegExp(r'\.(zip|rar|7z|tar|gz)$').hasMatch(n)) return Icons.folder_zip_rounded;
    if (n.endsWith('.pdf')) return Icons.picture_as_pdf_rounded;
    if (n.endsWith('.apk')) return Icons.android_rounded;
    return Icons.insert_drive_file_rounded;
  }

  String _time(DateTime t) {
    final now = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    final hm = '${two(t.hour)}:${two(t.minute)}';
    if (t.year == now.year && t.month == now.month && t.day == now.day) return hm;
    return '${two(t.day)}/${two(t.month)} $hm';
  }

  Future<void> _open(BuildContext context, String path) async {
    final r = await OpenFilex.open(path);
    if (r.type != ResultType.done && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(r.message)));
    }
  }

  void _showFolder(String path) {
    if (Platform.isWindows) Process.run('explorer', ['/select,', path]);
  }

  Future<void> _openItem(BuildContext context, InboxItem it) async {
    if (!it.folder) return _open(context, it.path!);
    if (Platform.isWindows) {
      await Process.run('explorer', [it.path!]);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Guardada en ${it.path}')));
    }
  }

  Widget _thumb(InboxItem it) {
    Widget child;
    if (it.isText) {
      child = Icon(Icons.chat_bubble_rounded, color: kAccent, size: 30);
    } else if (it.folder) {
      child = const GradientIcon(Icons.folder_rounded, size: 32);
    } else if (_images.any((e) => it.name!.toLowerCase().endsWith(e))) {
      child = Image.file(File(it.path!), fit: BoxFit.cover, cacheWidth: 180,
          errorBuilder: (_, __, ___) => Icon(Icons.image_rounded, color: kAccent, size: 30));
    } else {
      child = Icon(_fileIcon(it.name!), color: kAccent, size: 30);
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Container(width: 60, height: 60, color: kBg, child: Center(child: child)),
    );
  }

  Widget _actionButton(IconData icon, VoidCallback onTap) =>
      GradientButton(icon: icon, onTap: onTap, size: 56, radius: BorderRadius.circular(18));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: const GradientIcon(Icons.inbox_rounded, size: 30),
        centerTitle: true,
        actions: [
          IconButton(onPressed: appState.clearInbox, icon: const Icon(Icons.delete_outline_rounded), iconSize: 28),
          const SizedBox(width: 8),
        ],
      ),
      body: ListenableBuilder(
        listenable: appState,
        builder: (context, _) {
          final items = appState.inbox;
          if (items.isEmpty) {
            return Center(child: Icon(Icons.inbox_rounded, size: 100, color: kCard2));
          }
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: ListView.separated(
                padding: const EdgeInsets.all(16),
                itemCount: items.length,
                separatorBuilder: (_, __) => const SizedBox(height: 10),
                itemBuilder: (context, i) {
                  final it = items[i];
                  final meta = Row(children: [
                    Avatar(id: it.from.id, type: it.from.type, size: 20),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text('${it.from.name} · ${_time(it.at)}${it.isText ? '' : ' · ${fmtSize(it.size)}'}',
                          overflow: TextOverflow.ellipsis, style: TextStyle(color: kMuted, fontSize: 13)),
                    ),
                  ]);
                  return Dismissible(
                    key: ObjectKey(it),
                    onDismissed: (_) => appState.removeInbox(it),
                    background: Container(
                      decoration: BoxDecoration(color: kDanger.withValues(alpha: .25), borderRadius: BorderRadius.circular(18)),
                      alignment: Alignment.center,
                      child: Icon(Icons.delete_outline_rounded, color: kDanger, size: 32),
                    ),
                    child: Material(
                    color: kCard.withValues(alpha: .72),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: kGlassBorder)),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(18),
                      onTap: it.isText ? null : () => _openItem(context, it),
                      onLongPress: it.isText ? null : () => _showFolder(it.path!),
                      child: Padding(
                        padding: const EdgeInsets.all(10),
                        child: Row(children: [
                          _thumb(it),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              it.isText
                                  ? SelectableText(it.text!, maxLines: 8, style: const TextStyle(fontSize: 15))
                                  : Text(it.name!,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontWeight: FontWeight.w600)),
                              const SizedBox(height: 4),
                              meta,
                            ]),
                          ),
                          const SizedBox(width: 8),
                          it.isText
                              ? _CopyButton(text: it.text!, builder: _actionButton)
                              : _actionButton(it.folder ? Icons.folder_open_rounded : Icons.open_in_new_rounded, () => _openItem(context, it)),
                        ]),
                      ),
                    ),
                    ),
                  );
                },
              ),
            ),
          );
        },
      ),
    );
  }
}

class _CopyButton extends StatefulWidget {
  final String text;
  final Widget Function(IconData, VoidCallback) builder;
  const _CopyButton({required this.text, required this.builder});
  @override
  State<_CopyButton> createState() => _CopyButtonState();
}

class _CopyButtonState extends State<_CopyButton> {
  bool _copied = false;
  @override
  Widget build(BuildContext context) {
    return widget.builder(_copied ? Icons.check_rounded : Icons.copy_rounded, () async {
      await Clipboard.setData(ClipboardData(text: widget.text));
      if (!mounted) return;
      setState(() => _copied = true);
      Future.delayed(const Duration(milliseconds: 1200), () {
        if (mounted) setState(() => _copied = false);
      });
    });
  }
}
