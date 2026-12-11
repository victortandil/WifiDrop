import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:open_filex/open_filex.dart';

import 'package:file_picker/file_picker.dart';

import 'main.dart';
import 'net_util.dart';
import 'state.dart';
import 'transfer.dart';
import 'widgets.dart';

class InboxPage extends StatelessWidget {
  /// Reenviar archivos del historial (elige destino la pantalla principal).
  final Future<void> Function(List<OutFile> files)? onResend;
  const InboxPage({super.key, this.onResend});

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
    if (!await File(path).exists()) {
      if (context.mounted) _toast(context, 'El archivo ya no está en este equipo', error: true);
      return;
    }
    // APK en Android: directo al instalador del sistema
    if (Platform.isAndroid && path.toLowerCase().endsWith('.apk')) {
      final r = await Invite.installApk(path);
      if (!context.mounted) return;
      if (r == 'permission') {
        _toast(context, 'Activá "Permitir de esta fuente" para WiFiDrop y volvé a tocar el archivo');
      } else if (r != 'ok') {
        _toast(context, 'No se pudo abrir el instalador ($r)', error: true);
      }
      return;
    }
    final r = await OpenFilex.open(path);
    if (!context.mounted || r.type == ResultType.done) return;
    final msg = switch (r.type) {
      ResultType.noAppToOpen => 'No hay ninguna app instalada para abrir este tipo de archivo',
      ResultType.fileNotFound => 'El archivo ya no está en este equipo',
      ResultType.permissionDenied => 'Sin permiso para abrir el archivo',
      _ => 'No se pudo abrir el archivo (${r.message})',
    };
    _toast(context, msg, error: true);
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
    } else if (_images.any((e) => it.name!.toLowerCase().endsWith(e)) && File(it.path!).existsSync()) {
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

  void _toast(BuildContext context, String text, {bool error = false}) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      behavior: SnackBarBehavior.floating,
      content: Row(children: [
        Icon(error ? Icons.error_outline_rounded : Icons.check_circle_rounded, color: error ? kDanger : kOk),
        const SizedBox(width: 12),
        Expanded(child: Text(text, style: TextStyle(color: kText))),
      ]),
    ));
  }

  /// Menú de un archivo recibido: abrir, guardar en, compartir, reenviar, mostrar y eliminar.
  void _fileMenu(BuildContext context, InboxItem it) {
    final exists = it.folder ? Directory(it.path!).existsSync() : File(it.path!).existsSync();
    showGlassSheet(
      context,
      (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Row(children: [
            GradientIcon(it.folder ? Icons.folder_rounded : _fileIcon(it.name!), size: 28),
            const SizedBox(width: 10),
            Expanded(
              child: Text(it.name!,
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
            ),
            Text(fmtSize(it.size), style: TextStyle(color: kMuted, fontSize: 13)),
          ]),
          const SizedBox(height: 16),
          if (!exists)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text('El archivo ya no está en este equipo.', style: TextStyle(color: kDanger)),
            ),
          GridView.count(
            crossAxisCount: 3,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            children: [
              if (exists) ...[
                BigAction(icon: Icons.open_in_new_rounded, label: 'Abrir', onTap: () {
                  Navigator.pop(ctx);
                  _openItem(context, it);
                }),
                BigAction(icon: Icons.save_alt_rounded, label: 'Guardar en…', onTap: () {
                  Navigator.pop(ctx);
                  _saveAs(context, it);
                }),
                if (Platform.isAndroid && !it.folder)
                  BigAction(icon: Icons.share_rounded, label: 'Compartir', onTap: () async {
                    Navigator.pop(ctx);
                    if (!await Invite.shareFile(it.path!) && context.mounted) {
                      _toast(context, 'No se pudo compartir', error: true);
                    }
                  }),
                if (onResend != null)
                  BigAction(icon: Icons.forward_rounded, label: 'Reenviar', onTap: () async {
                    Navigator.pop(ctx);
                    final files = it.folder
                        ? await expandPaths([it.path!])
                        : [await OutFile.fromPath(it.path!, name: it.name)];
                    if (files.isNotEmpty) await onResend!(files);
                  }),
                BigAction(icon: Icons.folder_open_rounded, label: 'Ubicación', onTap: () async {
                  Navigator.pop(ctx);
                  if (Platform.isWindows) {
                    _showFolder(it.path!); // abre el Explorador con el archivo seleccionado
                  } else {
                    final dir = it.folder ? it.path! : File(it.path!).parent.path;
                    if (!await Invite.openFolder(dir) && context.mounted) {
                      _toast(context, 'No se pudo abrir la ubicación: $dir', error: true);
                    }
                  }
                }),
              ],
              BigAction(icon: Icons.delete_outline_rounded, label: exists ? 'Eliminar' : 'Quitar', color: kDanger, onTap: () {
                Navigator.pop(ctx);
                exists ? _confirmDelete(context, it) : appState.removeInbox(it);
              }),
            ],
          ),
        ]),
      ),
    );
  }

  /// Copia el archivo (o la carpeta) a otra ubicación que elija el usuario.
  Future<void> _saveAs(BuildContext context, InboxItem it) async {
    final dir = await FilePicker.getDirectoryPath();
    if (dir == null) return;
    final sep = Platform.pathSeparator;
    try {
      if (it.folder) {
        final src = Directory(it.path!);
        var dest = Directory('$dir$sep${it.name}');
        var i = 1;
        while (await dest.exists()) {
          dest = Directory('$dir$sep${it.name} (${i++})');
        }
        await for (final e in src.list(recursive: true, followLinks: false)) {
          if (e is! File) continue;
          final rel = e.path.substring(src.path.length + 1);
          final out = File('${dest.path}$sep$rel');
          await out.parent.create(recursive: true);
          await e.copy(out.path);
        }
      } else {
        final name = it.name!;
        final dot = name.lastIndexOf('.');
        final base = dot > 0 ? name.substring(0, dot) : name;
        final ext = dot > 0 ? name.substring(dot) : '';
        var out = File('$dir$sep$name');
        var i = 1;
        while (await out.exists()) {
          out = File('$dir$sep$base (${i++})$ext');
        }
        await File(it.path!).copy(out.path);
      }
      if (context.mounted) _toast(context, 'Guardado en $dir');
    } catch (_) {
      if (context.mounted) {
        _toast(
          context,
          Platform.isAndroid
              ? 'Android no permite guardar ahí. Elegí una carpeta dentro de Descargas o Documentos.'
              : 'No se pudo guardar en esa carpeta.',
          error: true,
        );
      }
    }
  }

  Future<void> _confirmDelete(BuildContext context, InboxItem it) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kCard,
        icon: Icon(Icons.delete_forever_rounded, size: 44, color: kDanger),
        title: Text(it.folder ? '¿Eliminar la carpeta y todo su contenido?' : '¿Eliminar el archivo?',
            textAlign: TextAlign.center),
        content: Text(it.name!, textAlign: TextAlign.center, style: TextStyle(color: kMuted)),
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
    if (ok != true) return;
    try {
      if (it.folder) {
        await Directory(it.path!).delete(recursive: true);
      } else {
        await File(it.path!).delete();
      }
      appState.removeInbox(it);
      if (context.mounted) _toast(context, 'Eliminado');
    } catch (_) {
      if (context.mounted) _toast(context, 'No se pudo eliminar', error: true);
    }
  }

  Widget _actionButton(IconData icon, VoidCallback onTap) =>
      GradientButton(icon: icon, onTap: onTap, size: 56, radius: BorderRadius.circular(18));

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Builder(
        builder: (context) => Scaffold(
          backgroundColor: Colors.transparent,
          appBar: AppBar(
            backgroundColor: Colors.transparent,
            title: const GradientIcon(Icons.swap_vert_rounded, size: 30),
            centerTitle: true,
            actions: [
              IconButton(
                tooltip: 'Vaciar esta lista',
                onPressed: () =>
                    DefaultTabController.of(context).index == 0 ? appState.clearInbox() : appState.clearSent(),
                icon: const Icon(Icons.delete_outline_rounded),
                iconSize: 28,
              ),
              const SizedBox(width: 8),
            ],
            bottom: TabBar(
              indicatorColor: kAccent,
              labelColor: kText,
              unselectedLabelColor: kMuted,
              tabs: const [
                Tab(icon: Icon(Icons.move_to_inbox_rounded), text: 'Recibidos'),
                Tab(icon: Icon(Icons.outbox_rounded), text: 'Enviados'),
              ],
            ),
          ),
          body: TabBarView(children: [_receivedList(context), _sentList(context)]),
        ),
      ),
    );
  }

  // ---------- Enviados ----------
  Widget _sentList(BuildContext context) => ListenableBuilder(
        listenable: appState,
        builder: (context, _) {
          final items = appState.sent;
          if (items.isEmpty) return Center(child: Icon(Icons.outbox_rounded, size: 100, color: kCard2));
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: ListView.separated(
                padding: const EdgeInsets.all(16),
                itemCount: items.length,
                separatorBuilder: (_, __) => const SizedBox(height: 10),
                itemBuilder: (context, i) => _sentTile(context, items[i]),
              ),
            ),
          );
        },
      );

  Widget _sentTile(BuildContext context, SentItem it) {
    final (IconData icon, Color color) = switch (it.result) {
      'ok' => (Icons.check_circle_rounded, kOk),
      'rejected' => (Icons.block_rounded, kDanger),
      'cancelled' => (Icons.cancel_rounded, kMuted),
      _ => (Icons.error_rounded, kDanger),
    };
    final first = it.files.isNotEmpty ? it.files.first : const <String, String?>{};
    final isFolder = it.label.startsWith('📁');
    final isImage = it.files.length == 1 && _images.any((e) => '${first['name']}'.toLowerCase().endsWith(e));
    final exists = it.files.isNotEmpty && it.files.every((f) => f['path'] != null && File(f['path']!).existsSync());
    Widget thumb;
    if (isImage && exists) {
      thumb = Image.file(File(first['path']!), fit: BoxFit.cover, cacheWidth: 180,
          errorBuilder: (_, __, ___) => const GradientIcon(Icons.image_rounded, size: 30));
    } else {
      thumb = GradientIcon(isFolder ? Icons.folder_rounded : (it.files.length > 1 ? Icons.file_copy_rounded : _fileIcon('${first['name']}')),
          size: 30);
    }
    return Dismissible(
      key: ObjectKey(it),
      onDismissed: (_) => appState.removeSent(it),
      background: Container(
        decoration: BoxDecoration(color: kDanger.withValues(alpha: .25), borderRadius: BorderRadius.circular(18)),
        alignment: Alignment.center,
        child: Icon(Icons.delete_outline_rounded, color: kDanger, size: 32),
      ),
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: kCard.withValues(alpha: .72),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: kGlassBorder),
        ),
        child: Row(children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Container(width: 60, height: 60, color: kBg, child: Center(child: thumb)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(it.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 4),
              Row(children: [
                Icon(icon, size: 16, color: color),
                const SizedBox(width: 4),
                Icon(Icons.arrow_forward_rounded, size: 14, color: kMuted),
                const SizedBox(width: 4),
                Avatar(id: it.toId, type: it.toType, size: 20),
                const SizedBox(width: 6),
                Flexible(
                  child: Text('${it.toName} · ${_time(it.at)} · ${fmtSize(it.size)}',
                      overflow: TextOverflow.ellipsis, style: TextStyle(color: kMuted, fontSize: 13)),
                ),
              ]),
            ]),
          ),
          const SizedBox(width: 8),
          if (onResend != null)
            exists
                ? _actionButton(Icons.forward_rounded, () {
                    onResend!([
                      for (final f in it.files)
                        OutFile(f['path']!, f['name'] ?? 'archivo', File(f['path']!).lengthSync(), rel: f['rel']),
                    ]);
                  })
                : Tooltip(
                    message: 'Los archivos ya no están en este equipo',
                    child: Icon(Icons.link_off_rounded, color: kMuted, size: 26),
                  ),
        ]),
      ),
    );
  }

  // ---------- Recibidos (galería con filtros y búsqueda) ----------
  Widget _receivedList(BuildContext context) => _ReceivedView(page: this);

  Widget _receivedTile(BuildContext context, InboxItem it) {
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
          onLongPress: it.isText ? null : () => _fileMenu(context, it),
          onSecondaryTap: it.isText ? null : () => _fileMenu(context, it),
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Row(children: [
              _thumb(it),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  it.isText
                      ? SelectableText(it.text!, minLines: 1, maxLines: 8, style: const TextStyle(fontSize: 15))
                      : Text(it.name!, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  meta,
                ]),
              ),
              const SizedBox(width: 8),
              it.isText
                  ? _CopyButton(text: it.text!, builder: _actionButton)
                  : _actionButton(Icons.more_vert_rounded, () => _fileMenu(context, it)),
            ]),
          ),
        ),
      ),
    );
  }

  /// Celda de la cuadrícula: miniatura grande y nombre.
  Widget _gridTile(BuildContext context, InboxItem it) {
    final isImg = !it.isText && !it.folder && _images.any((e) => it.name!.toLowerCase().endsWith(e));
    Widget preview;
    if (it.isText) {
      preview = Padding(
        padding: const EdgeInsets.all(8),
        child: Text(it.text!, maxLines: 6, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)),
      );
    } else if (isImg && File(it.path!).existsSync()) {
      preview = Image.file(File(it.path!), fit: BoxFit.cover, cacheWidth: 320,
          errorBuilder: (_, __, ___) => const Center(child: GradientIcon(Icons.broken_image_rounded, size: 40)));
    } else {
      preview = Center(child: GradientIcon(it.folder ? Icons.folder_rounded : _fileIcon(it.name!), size: 46));
    }
    return GestureDetector(
      onTap: it.isText ? null : () => _openItem(context, it),
      onLongPress: it.isText ? null : () => _fileMenu(context, it),
      onSecondaryTap: it.isText ? null : () => _fileMenu(context, it),
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: kCard.withValues(alpha: .72),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: kGlassBorder),
        ),
        child: Column(children: [
          Expanded(child: SizedBox(width: double.infinity, child: preview)),
          if (!it.isText)
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 4, 6, 6),
              child: Text(it.name!, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)),
            ),
        ]),
      ),
    );
  }
}

/// Recibidos: filtros por tipo, búsqueda por nombre y vista lista / cuadrícula.
class _ReceivedView extends StatefulWidget {
  final InboxPage page;
  const _ReceivedView({required this.page});
  @override
  State<_ReceivedView> createState() => _ReceivedViewState();
}

class _ReceivedViewState extends State<_ReceivedView> {
  String _filter = 'todo';
  String _query = '';
  bool _grid = false;

  static final _video = RegExp(r'\.(mp4|mov|mkv|avi|webm|3gp|m4v)$', caseSensitive: false);
  static final _audio = RegExp(r'\.(mp3|wav|ogg|m4a|flac|aac|opus)$', caseSensitive: false);
  static final _image = RegExp(r'\.(jpe?g|png|gif|webp|bmp|heic|heif)$', caseSensitive: false);

  bool _matches(InboxItem it) {
    final name = (it.isText ? it.text! : it.name!).toLowerCase();
    if (_query.isNotEmpty && !name.contains(_query.toLowerCase()) && !it.from.name.toLowerCase().contains(_query.toLowerCase())) {
      return false;
    }
    switch (_filter) {
      case 'fotos':
        return !it.isText && !it.folder && _image.hasMatch(name);
      case 'videos':
        return !it.isText && !it.folder && _video.hasMatch(name);
      case 'audio':
        return !it.isText && !it.folder && _audio.hasMatch(name);
      case 'carpetas':
        return it.folder;
      case 'docs':
        return !it.isText && !it.folder && !_image.hasMatch(name) && !_video.hasMatch(name) && !_audio.hasMatch(name);
      default:
        return true;
    }
  }

  Widget _chip(String id, IconData icon, String label) {
    final on = _filter == id;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        selected: on,
        showCheckmark: false,
        avatar: Icon(icon, size: 18, color: on ? kOnAccent : kMuted),
        label: Text(label),
        labelStyle: TextStyle(color: on ? kOnAccent : kText, fontWeight: FontWeight.w600),
        selectedColor: kAccent,
        backgroundColor: kCard.withValues(alpha: .72),
        side: BorderSide(color: kGlassBorder),
        onSelected: (_) => setState(() => _filter = id),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final page = widget.page;
    return ListenableBuilder(
      listenable: appState,
      builder: (context, _) {
        final all = appState.inbox;
        final items = all.where(_matches).toList();
        return Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: _grid ? 1100 : 640),
            child: Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
                child: Row(children: [
                  Expanded(
                    child: TextField(
                      onChanged: (v) => setState(() => _query = v.trim()),
                      decoration: InputDecoration(
                        hintText: 'Buscar por nombre o dispositivo',
                        prefixIcon: const Icon(Icons.search_rounded),
                        isDense: true,
                        filled: true,
                        fillColor: kCard.withValues(alpha: .72),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filledTonal(
                    tooltip: _grid ? 'Ver como lista' : 'Ver como galería',
                    onPressed: () => setState(() => _grid = !_grid),
                    icon: Icon(_grid ? Icons.view_list_rounded : Icons.grid_view_rounded),
                  ),
                ]),
              ),
              SizedBox(
                height: 44,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  children: [
                    _chip('todo', Icons.all_inclusive_rounded, 'Todo'),
                    _chip('fotos', Icons.image_rounded, 'Fotos'),
                    _chip('videos', Icons.movie_rounded, 'Videos'),
                    _chip('docs', Icons.description_rounded, 'Documentos'),
                    _chip('audio', Icons.music_note_rounded, 'Audio'),
                    _chip('carpetas', Icons.folder_rounded, 'Carpetas'),
                  ],
                ),
              ),
              Expanded(
                child: items.isEmpty
                    ? Center(child: Icon(all.isEmpty ? Icons.inbox_rounded : Icons.search_off_rounded, size: 90, color: kCard2))
                    : _grid
                        ? LayoutBuilder(builder: (context, c) {
                            final cols = (c.maxWidth / 140).floor().clamp(3, 8);
                            return GridView.builder(
                              padding: const EdgeInsets.all(16),
                              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: cols,
                                mainAxisSpacing: 10,
                                crossAxisSpacing: 10,
                                childAspectRatio: .85,
                              ),
                              itemCount: items.length,
                              itemBuilder: (context, i) => page._gridTile(context, items[i]),
                            );
                          })
                        : ListView.separated(
                            padding: const EdgeInsets.all(16),
                            itemCount: items.length,
                            separatorBuilder: (_, __) => const SizedBox(height: 10),
                            itemBuilder: (context, i) => page._receivedTile(context, items[i]),
                          ),
              ),
            ]),
          ),
        );
      },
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
