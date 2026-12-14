import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import 'find_page.dart';
import 'main.dart';
import 'state.dart';
import 'transfer.dart';
import 'viewer_page.dart';
import 'widgets.dart';

final _imgExt = RegExp(r'\.(jpe?g|png|webp|gif|bmp|heic|heif)$', caseSensitive: false);
// Archivos que pueden tener miniatura (los videos solo si el otro equipo es Android)
final _thumbExt = RegExp(r'\.(jpe?g|png|webp|gif|bmp|heic|heif|mp4|mov|3gp|mkv|webm|m4v)$', caseSensitive: false);

IconData _iconFor(String name, bool dir) {
  if (dir) return Icons.folder_rounded;
  final n = name.toLowerCase();
  if (_imgExt.hasMatch(n)) return Icons.image_rounded;
  if (RegExp(r'\.(mp4|mov|mkv|avi|webm|3gp)$').hasMatch(n)) return Icons.movie_rounded;
  if (RegExp(r'\.(mp3|wav|ogg|m4a|flac|aac|opus)$').hasMatch(n)) return Icons.music_note_rounded;
  if (n.endsWith('.pdf')) return Icons.picture_as_pdf_rounded;
  if (RegExp(r'\.(zip|rar|7z)$').hasMatch(n)) return Icons.folder_zip_rounded;
  return Icons.insert_drive_file_rounded;
}

/// Explora las carpetas que comparte un dispositivo emparejado y descarga lo que elijas.
class RemoteBrowserPage extends StatefulWidget {
  final Peer peer;
  /// Para abrir directo en una carpeta (por ejemplo, desde la búsqueda).
  final String? initialShare, initialPath;
  const RemoteBrowserPage({super.key, required this.peer, this.initialShare, this.initialPath});
  @override
  State<RemoteBrowserPage> createState() => _RemoteBrowserPageState();
}

class _RemoteBrowserPageState extends State<RemoteBrowserPage> {
  List<Map<String, dynamic>>? _shares;
  String? _share;
  String _shareName = '';
  bool _writable = false; // la carpeta permite subir, renombrar y borrar
  final List<String> _path = [];
  List<Map<String, dynamic>>? _entries;
  bool _loading = true;
  String? _error;
  final Set<String> _selected = {};
  // Progreso de carga de las miniaturas de la carpeta abierta
  int _thumbsTotal = 0;
  int _thumbsDone = 0;

  Peer get peer => widget.peer;
  String get _rel => _path.join('/');

  @override
  void initState() {
    super.initState();
    client.thumbsVersion.addListener(_onThumb);
    _loadShares();
  }

  @override
  void dispose() {
    client.thumbsVersion.removeListener(_onThumb);
    _countTimer?.cancel();
    client.dropQueuedThumbs((_) => false); // dejar de precargar al salir
    super.dispose();
  }

  // El contador se recalcula como mucho 3 veces por segundo (no por cada miniatura)
  Timer? _countTimer;
  List<String> _thumbNames = [];
  void _onThumb() {
    if (_countTimer != null || !mounted) return;
    _countTimer = Timer(const Duration(milliseconds: 300), () {
      _countTimer = null;
      if (!mounted || _share == null) return;
      final share = _share!;
      final done = _thumbNames
          .where((n) => client.hasThumb(peer, share, _join(n)) || client.thumbFailed(peer, share, _join(n)))
          .length;
      if (done != _thumbsDone) setState(() => _thumbsDone = done);
    });
  }

  Future<void> _loadShares() async {
    setState(() => _loading = true);
    final s = await client.listShares(peer);
    if (!mounted) return;
    setState(() {
      _shares = s;
      _loading = false;
      _error = s == null ? 'No se pudo conectar. ¿Siguen emparejados?' : null;
    });
    final want = widget.initialShare == null || s == null ? null : s.where((x) => '${x['id']}' == widget.initialShare).firstOrNull;
    if (want != null) {
      await _openShare(want, path: widget.initialPath);
    } else if (s != null && s.length == 1) {
      _openShare(s.first);
    }
  }

  Future<void> _openShare(Map<String, dynamic> sh, {String? path}) async {
    _share = '${sh['id']}';
    _shareName = '${sh['name']}';
    _writable = sh['write'] == true;
    _path.clear();
    if (path != null) _path.addAll(path.split('/').where((x) => x.isNotEmpty));
    await _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _selected.clear();
    });
    final e = await client.browse(peer, _share!, _rel);
    if (!mounted) return;
    setState(() {
      _entries = e;
      _loading = false;
      _error = e == null ? 'No se pudo abrir la carpeta' : null;
    });
    if (e != null) _preloadThumbs(e);
  }

  /// Pone en cola todas las miniaturas de la carpeta: primero las que se ven, el resto detrás.
  void _preloadThumbs(List<Map<String, dynamic>> entries) {
    final share = _share!;
    final names = [
      for (final e in entries)
        if (e['dir'] != true && _thumbExt.hasMatch('${e['name']}')) '${e['name']}'
    ];
    final paths = {for (final n in names) _join(n)};
    client.dropQueuedThumbs(paths.contains); // lo de la carpeta anterior ya no hace falta
    _thumbNames = names;
    setState(() {
      _thumbsTotal = names.length;
      _thumbsDone = names
          .where((n) => client.hasThumb(peer, share, _join(n)) || client.thumbFailed(peer, share, _join(n)))
          .length;
    });
    for (final n in names) {
      client.remoteThumb(peer, share, _join(n), visible: false);
    }
  }

  void _msg(String text, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      behavior: SnackBarBehavior.floating,
      content: Row(children: [
        Icon(error ? Icons.error_outline_rounded : Icons.check_circle_rounded, color: error ? kDanger : kOk),
        const SizedBox(width: 12),
        Expanded(child: Text(text, style: TextStyle(color: kText))),
      ]),
    ));
  }

  Future<String?> _askName(String title, {String initial = ''}) {
    final c = TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kCard,
        title: Text(title),
        content: TextField(controller: c, autofocus: true, onSubmitted: (v) => Navigator.pop(ctx, v)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text), child: const Text('Aceptar')),
        ],
      ),
    );
  }

  /// Subir archivos de este equipo a la carpeta remota abierta.
  Future<void> _upload() async {
    final picked = await FilePicker.pickFiles();
    final files = <OutFile>[];
    for (final f in picked) {
      if (f.path != null) files.add(await OutFile.fromPath(f.path!, name: f.name));
    }
    if (files.isEmpty) return;
    final total = files.fold<int>(0, (a, f) => a + f.size);
    final t = appState.startTransfer(peer,
        id: 'fsup-${DateTime.now().microsecondsSinceEpoch}',
        sending: true,
        total: total,
        label: files.length == 1 ? files.first.name : '${files.length} archivos → $_shareName');
    var base = 0;
    String? err;
    for (final f in files) {
      err = await client.remoteUpload(peer, _share!, _rel, f, t: t, base: base);
      if (err != null) break;
      base += f.size;
    }
    appState.endTransfer(t);
    err == null ? _msg('Subido a "${[_shareName, ..._path].join(' › ')}"') : _msg(err, error: true);
    _load();
  }

  Future<void> _newFolder() async {
    final name = (await _askName('Nueva carpeta'))?.trim();
    if (name == null || name.isEmpty) return;
    final err = await client.remoteOp(peer, 'mkdir', _share!, _rel, {'name': name});
    err == null ? _load() : _msg(err, error: true);
  }

  Future<void> _rename(String name) async {
    final nn = (await _askName('Renombrar', initial: name))?.trim();
    if (nn == null || nn.isEmpty || nn == name) return;
    final err = await client.remoteOp(peer, 'rename', _share!, _join(name), {'name': nn});
    err == null ? _load() : _msg(err, error: true);
  }

  Future<void> _delete(String name, bool dir) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kCard,
        icon: Icon(Icons.delete_forever_rounded, color: kDanger, size: 44),
        title: Text(dir ? '¿Borrar la carpeta y todo su contenido?' : '¿Borrar el archivo?', textAlign: TextAlign.center),
        content: Text('"$name" en ${peer.name}. No se puede deshacer.', textAlign: TextAlign.center, style: TextStyle(color: kMuted)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: kDanger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Borrar'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final err = await client.remoteOp(peer, 'delete', _share!, _join(name));
    err == null ? _load() : _msg(err, error: true);
  }

  /// Mantener apretado un archivo: descargar, elegir varios y (si se permite) renombrar o borrar.
  void _fileMenu(Map<String, dynamic> e) {
    final name = '${e['name']}';
    showGlassSheet(
      context,
      (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Row(children: [
            GradientIcon(_iconFor(name, false), size: 28),
            const SizedBox(width: 10),
            Expanded(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700))),
          ]),
          const SizedBox(height: 16),
          GridView.count(
            crossAxisCount: _writable ? 4 : 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            children: [
              BigAction(icon: Icons.download_rounded, label: 'Descargar', onTap: () {
                Navigator.pop(ctx);
                _download([e]);
              }),
              BigAction(icon: Icons.checklist_rounded, label: 'Elegir', onTap: () {
                Navigator.pop(ctx);
                setState(() => _selected.add(name));
              }),
              if (_writable) ...[
                BigAction(icon: Icons.drive_file_rename_outline_rounded, label: 'Renombrar', onTap: () {
                  Navigator.pop(ctx);
                  _rename(name);
                }),
                BigAction(icon: Icons.delete_outline_rounded, label: 'Borrar', color: kDanger, onTap: () {
                  Navigator.pop(ctx);
                  _delete(name, false);
                }),
              ],
            ],
          ),
        ]),
      ),
    );
  }

  /// Mantener apretada una carpeta: abrirla o descargarla completa.
  void _folderMenu(String name) {
    showGlassSheet(
      context,
      (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Row(children: [
            const GradientIcon(Icons.folder_rounded, size: 28),
            const SizedBox(width: 10),
            Expanded(child: Text(name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16))),
          ]),
          const SizedBox(height: 16),
          Row(children: [
            Expanded(
              child: BigAction(icon: Icons.folder_open_rounded, label: 'Abrir', onTap: () {
                Navigator.pop(ctx);
                _enter(name);
              }),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: BigAction(icon: Icons.download_for_offline_rounded, label: 'Descargar todo', onTap: () {
                Navigator.pop(ctx);
                _downloadFolder(name);
              }),
            ),
            if (_writable) ...[
              const SizedBox(width: 12),
              Expanded(
                child: BigAction(icon: Icons.drive_file_rename_outline_rounded, label: 'Renombrar', onTap: () {
                  Navigator.pop(ctx);
                  _rename(name);
                }),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: BigAction(icon: Icons.delete_outline_rounded, label: 'Borrar', color: kDanger, onTap: () {
                  Navigator.pop(ctx);
                  _delete(name, true);
                }),
              ),
            ],
          ]),
        ]),
      ),
    );
  }

  Future<void> _downloadFolder(String name) async {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      behavior: SnackBarBehavior.floating,
      content: Text('Descargando la carpeta "$name"…', style: TextStyle(color: kText)),
    ));
    final ok = await client.fetchRemoteFolder(peer, _share!, _join(name), name);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      behavior: SnackBarBehavior.floating,
      content: Text(ok ? '✓ Carpeta "$name" descargada en la bandeja' : 'No se pudo descargar la carpeta "$name"',
          style: TextStyle(color: kText)),
    ));
  }

  void _enter(String name) {
    _path.add(name);
    _load();
  }

  bool _back() {
    if (_share == null) return true;
    if (_path.isNotEmpty) {
      _path.removeLast();
      _load();
      return false;
    }
    if ((_shares?.length ?? 0) > 1) {
      setState(() {
        _share = null;
        _entries = null;
      });
      return false;
    }
    return true;
  }

  String _join(String name) => _rel.isEmpty ? name : '$_rel/$name';

  Future<void> _download(List<Map<String, dynamic>> items) async {
    final files = items.where((e) => e['dir'] != true).toList();
    if (files.isEmpty) return;
    setState(() => _selected.clear());
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      behavior: SnackBarBehavior.floating,
      content: Text('Descargando ${files.length} ${files.length == 1 ? 'archivo' : 'archivos'}…', style: TextStyle(color: kText)),
    ));
    var ok = 0;
    for (final f in files) {
      if (await client.fetchRemote(peer, _share!, _join('${f['name']}'), '${f['name']}', (f['size'] as num).toInt())) ok++;
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      behavior: SnackBarBehavior.floating,
      content: Text(ok == files.length ? '✓ Descargado en la bandeja' : 'Se descargaron $ok de ${files.length}',
          style: TextStyle(color: kText)),
    ));
  }

  Widget _tile(Map<String, dynamic> e) {
    final name = '${e['name']}';
    final dir = e['dir'] == true;
    final sel = _selected.contains(name);
    Widget preview;
    if (!dir && _thumbExt.hasMatch(name)) {
      final share = _share!;
      final path = _join(name);
      final icon = Center(child: GradientIcon(_iconFor(name, dir), size: 40));
      preview = ValueListenableBuilder<int>(
        valueListenable: client.thumbsVersion,
        builder: (_, __, ___) {
          final bytes = client.cachedThumb(peer, share, path);
          if (bytes != null) return Image.memory(bytes, fit: BoxFit.cover, gaplessPlayback: true);
          if (!client.thumbFailed(peer, share, path)) {
            client.remoteThumb(peer, share, path); // en pantalla: pasa adelante en la cola
          }
          return icon;
        },
      );
      if (isVideoName(name)) {
        preview = Stack(fit: StackFit.expand, children: [
          preview,
          const Center(child: Icon(Icons.play_circle_fill_rounded, size: 40, color: Colors.white70)),
        ]);
      }
    } else {
      preview = Center(child: GradientIcon(_iconFor(name, dir), size: 44));
    }
    return GestureDetector(
      onTap: () {
        if (_selected.isNotEmpty && !dir) {
          setState(() => sel ? _selected.remove(name) : _selected.add(name));
        } else if (dir) {
          _enter(name);
        } else if (_imgExt.hasMatch(name)) {
          // Foto: visor a pantalla completa con las demás fotos de la carpeta
          final photos = _entries!.where((x) => x['dir'] != true && _imgExt.hasMatch('${x['name']}')).toList();
          Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => PhotoViewerPage(
              peer: peer,
              share: _share!,
              folder: _rel,
              photos: photos,
              initial: photos.indexWhere((x) => x['name'] == name).clamp(0, photos.length - 1),
            ),
          ));
        } else if (isVideoName(name) || isAudioName(name)) {
          playRemote(context, peer, _share!, _join(name), name);
        } else {
          _download([e]);
        }
      },
      onLongPress: dir
          ? () => _folderMenu(name)
          : () => _selected.isNotEmpty ? setState(() => sel ? _selected.remove(name) : _selected.add(name)) : _fileMenu(e),
      onSecondaryTap: dir ? () => _folderMenu(name) : () => _fileMenu(e),
      child: Container(
        decoration: BoxDecoration(
          color: kCard.withValues(alpha: .72),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: sel ? kAccent : kGlassBorder, width: sel ? 3 : 1),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(children: [
          Expanded(child: Stack(fit: StackFit.expand, children: [
            preview,
            if (sel)
              Positioned(
                right: 6,
                top: 6,
                child: Container(
                  decoration: BoxDecoration(gradient: kGradient, shape: BoxShape.circle),
                  padding: const EdgeInsets.all(3),
                  child: const Icon(Icons.check_rounded, color: Colors.white, size: 18),
                ),
              ),
          ])),
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 4, 6, 6),
            child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)),
          ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final title = _share == null ? peer.name : [_shareName, ..._path].join(' › ');
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_back()) Navigator.of(context).pop();
      },
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          titleSpacing: 0,
          title: Row(children: [
            const GradientIcon(Icons.travel_explore_rounded, size: 26),
            const SizedBox(width: 10),
            Expanded(child: Text(title, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16))),
          ]),
          actions: [
            if (peer.has('find'))
              IconButton(
                tooltip: 'Buscar',
                icon: const Icon(Icons.search_rounded),
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => RemoteFindPage(peer: peer))),
              ),
            if (_share != null && _writable) ...[
              IconButton(tooltip: 'Subir archivos aquí', onPressed: _upload, icon: const Icon(Icons.upload_file_rounded)),
              IconButton(tooltip: 'Nueva carpeta', onPressed: _newFolder, icon: const Icon(Icons.create_new_folder_rounded)),
            ],
            if (_share != null)
              IconButton(
                onPressed: () {
                  client.retryFailedThumbs();
                  _load();
                },
                icon: const Icon(Icons.refresh_rounded),
              ),
          ],
        ),
        bottomNavigationBar: _selected.isEmpty
            ? null
            : SafeArea(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Glass(
                    radius: BorderRadius.circular(20),
                    padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
                    child: Row(children: [
                      IconButton(onPressed: () => setState(_selected.clear), icon: const Icon(Icons.close_rounded)),
                      Expanded(child: Text('${_selected.length} elegidos', style: const TextStyle(fontWeight: FontWeight.w700))),
                      GradientButton(
                        icon: Icons.download_rounded,
                        size: 50,
                        onTap: () => _download(_entries!.where((e) => _selected.contains('${e['name']}')).toList()),
                      ),
                    ]),
                  ),
                ),
              ),
        body: Column(children: [
          // Barra de carga: abriendo la carpeta, y después el avance de las miniaturas
          if (_loading)
            const Padding(padding: EdgeInsets.fromLTRB(12, 6, 12, 6), child: FatBar(value: null, height: 8))
          else if (_share != null && _thumbsTotal > 0 && _thumbsDone < _thumbsTotal)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
              child: Row(children: [
                Expanded(child: FatBar(value: _thumbsDone / _thumbsTotal, height: 8)),
                const SizedBox(width: 10),
                Text('$_thumbsDone/$_thumbsTotal', style: TextStyle(color: kMuted, fontSize: 12)),
              ]),
            ),
          Expanded(
            child: _loading
                ? Center(child: Text('Abriendo…', style: TextStyle(color: kMuted)))
                : _error != null
                    ? Center(child: Text(_error!, style: TextStyle(color: kMuted)))
                    : _share == null
                        ? _sharesView()
                        : _entriesView(),
          ),
          // Descargas en curso desde este dispositivo
          ListenableBuilder(
            listenable: appState,
            builder: (context, _) {
              final mine = appState.transfers.where((t) => t.peer.id == peer.id).toList();
              if (mine.isEmpty) return const SizedBox();
              return ConstrainedBox(
                constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * .35),
                child: ListView(
                  shrinkWrap: true,
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                  children: [
                    for (final t in mine)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: TransferCard(t: t, onCancel: () => appState.cancelTransfer(t)),
                      ),
                  ],
                ),
              );
            },
          ),
        ]),
      ),
    );
  }

  Widget _sharesView() {
    final shares = _shares ?? [];
    if (shares.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(30),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.folder_off_rounded, size: 80, color: kCard2),
            const SizedBox(height: 12),
            Text('${peer.name} no comparte carpetas.\nEn ese equipo: Configuración → Carpetas compartidas.',
                textAlign: TextAlign.center, style: TextStyle(color: kMuted)),
          ]),
        ),
      );
    }
    return ListView(padding: const EdgeInsets.all(16), children: [
      for (final sh in shares)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Material(
            color: kCard.withValues(alpha: .72),
            borderRadius: BorderRadius.circular(18),
            child: ListTile(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
              leading: const GradientIcon(Icons.folder_shared_rounded, size: 34),
              title: Text('${sh['name']}', style: const TextStyle(fontWeight: FontWeight.w600)),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => _openShare(sh),
            ),
          ),
        ),
    ]);
  }

  Widget _entriesView() {
    final entries = _entries ?? [];
    if (entries.isEmpty) {
      return Center(child: Icon(Icons.folder_open_rounded, size: 80, color: kCard2));
    }
    return LayoutBuilder(builder: (context, c) {
      final cols = (c.maxWidth / 130).floor().clamp(3, 10);
      return GridView.builder(
        padding: const EdgeInsets.all(12),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: cols,
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          childAspectRatio: .82,
        ),
        itemCount: entries.length,
        itemBuilder: (_, i) => _tile(entries[i]),
      );
    });
  }
}
