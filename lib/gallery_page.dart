import 'package:flutter/material.dart';

import 'main.dart';
import 'state.dart';
import 'viewer_page.dart';
import 'widgets.dart';

final _media = RegExp(r'\.(jpe?g|png|webp|gif|bmp|heic|heif|mp4|mov|3gp|mkv|webm|m4v)$', caseSensitive: false);
final _video = RegExp(r'\.(mp4|mov|3gp|mkv|webm|m4v)$', caseSensitive: false);
const _months = ['enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', 'julio', 'agosto', 'septiembre', 'octubre',
  'noviembre', 'diciembre'];

class _Item {
  final String share, path;
  final int size, mtime;
  _Item(this.share, this.path, this.size, this.mtime);
  String get name => path.split('/').last;
  DateTime get date => DateTime.fromMillisecondsSinceEpoch(mtime);
}

/// Todas las fotos y videos de las carpetas compartidas de otro equipo, ordenados por fecha.
class GalleryPage extends StatefulWidget {
  final Peer peer;
  const GalleryPage({super.key, required this.peer});

  @override
  State<GalleryPage> createState() => _GalleryPageState();
}

class _GalleryPageState extends State<GalleryPage> {
  /// Lo ya encontrado en cada equipo: al volver a entrar se ve al instante (y se repasa por detrás).
  static final Map<String, List<_Item>> _cache = {};

  List<_Item>? _items;
  String? _error;
  int _found = 0, _folders = 0;
  bool _videos = true, _loading = false;
  int _gen = 0; // cada búsqueda tiene su número: si se sale o se vuelve a empezar, la vieja se frena
  DateTime _shownAt = DateTime(2000);

  @override
  void initState() {
    super.initState();
    _items = _cache[widget.peer.id];
    _load();
  }

  @override
  void dispose() {
    _gen++;
    client.dropQueuedThumbs((_) => false);
    super.dispose();
  }

  /// Recorre las carpetas de a una y va mostrando las fotos a medida que aparecen
  /// (antes esperaba a revisar TODO, y con miles de archivos no se veía nada por minutos).
  Future<void> _load() async {
    final gen = ++_gen;
    setState(() {
      _error = null;
      _found = 0;
      _folders = 0;
      _loading = true;
    });
    final shares = await client.listShares(widget.peer);
    if (gen != _gen || !mounted) return;
    if (shares == null) {
      setState(() {
        _loading = false;
        if (_items == null) _error = 'No se pudo ver las carpetas de ${widget.peer.name}';
      });
      return;
    }
    final all = <_Item>[];
    // carpetas por revisar: (compartida, ruta)
    final queue = <(String, String)>[for (final sh in shares) ('${sh['id']}', '')];
    void show({bool force = false}) {
      if (gen != _gen || !mounted) return;
      // se refresca como mucho dos veces por segundo (ordenar y redibujar miles en cada archivo sería lento)
      if (!force && DateTime.now().difference(_shownAt).inMilliseconds < 500) return;
      _shownAt = DateTime.now();
      final sorted = [...all]..sort((a, b) => b.mtime.compareTo(a.mtime));
      setState(() {
        // mientras lo nuevo no alcance a lo que ya se veía (de la vez anterior), se deja lo anterior
        if (_items == null || sorted.length >= _items!.length || force) _items = sorted;
      });
    }

    Future<void> worker() async {
      while (queue.isNotEmpty && gen == _gen && mounted) {
        final (share, rel) = queue.removeLast();
        final entries = await client.browse(widget.peer, share, rel);
        if (gen != _gen || !mounted) return;
        _folders++;
        for (final e in entries ?? const []) {
          final name = '${e['name']}';
          final sub = rel.isEmpty ? name : '$rel/$name';
          if (e['dir'] == true) {
            // carpetas de programas y ocultas: no tienen fotos de uno y son enormes
            if (name.startsWith('.') || name.startsWith(r'$') || const {'node_modules', 'AppData', 'Windows', 'Program Files', 'Program Files (x86)'}.contains(name)) continue;
            queue.add((share, sub));
          } else {
            _found++;
            if (_media.hasMatch(name)) all.add(_Item(share, sub, (e['size'] as num?)?.toInt() ?? 0, (e['mtime'] as num?)?.toInt() ?? 0));
          }
        }
        show();
      }
    }

    // tres carpetas a la vez (de a una, por la conexión de lejos, tarda demasiado)
    await Future.wait([worker(), worker(), worker()]);
    if (gen != _gen || !mounted) return;
    _cache[widget.peer.id] = [...all]..sort((a, b) => b.mtime.compareTo(a.mtime));
    _loading = false;
    show(force: true);
  }

  void _open(_Item it, List<_Item> list) {
    if (_video.hasMatch(it.name)) {
      playRemote(context, widget.peer, it.share, it.path, it.name);
      return;
    }
    // el visor recorre las fotos de la misma carpeta compartida
    final photos = [for (final x in list) if (x.share == it.share && !_video.hasMatch(x.name)) x];
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => PhotoViewerPage(
        peer: widget.peer,
        share: it.share,
        folder: '',
        photos: [for (final x in photos) {'name': x.path, 'size': x.size}],
        initial: photos.indexOf(it).clamp(0, photos.length - 1),
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    return Scaffold(
      appBar: AppBar(
        title: Text('Galería de ${widget.peer.name}'),
        actions: [
          IconButton(
            tooltip: _videos ? 'Ocultar videos' : 'Mostrar videos',
            icon: Icon(_videos ? Icons.videocam_rounded : Icons.videocam_off_rounded),
            onPressed: () => setState(() => _videos = !_videos),
          ),
          IconButton(tooltip: 'Actualizar', icon: const Icon(Icons.refresh_rounded), onPressed: _load),
        ],
      ),
      body: _error != null
          ? Center(child: Text(_error!, style: TextStyle(color: kDanger)))
          : Column(children: [
              // mientras sigue buscando: una franja finita arriba con lo que lleva, y las fotos ya a la vista
              if (_loading) ...[
                const LinearProgressIndicator(minHeight: 3),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 2),
                  child: Text('Buscando… ${items?.length ?? 0} fotos y videos · $_found archivos en $_folders carpetas revisadas', style: TextStyle(color: kMuted, fontSize: 12.5)),
                ),
              ],
              Expanded(
                child: items == null || (items.isEmpty && _loading)
                    ? const Center(child: CircularProgressIndicator())
                    : _grid([for (final i in items) if (_videos || !_video.hasMatch(i.name)) i]),
              ),
            ]),
    );
  }

  Widget _grid(List<_Item> list) {
    if (list.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(30),
          child: Text('No hay fotos ni videos en las carpetas que comparte ${widget.peer.name}',
              textAlign: TextAlign.center, style: TextStyle(color: kMuted, fontSize: 16)),
        ),
      );
    }
    // agrupar por mes
    final groups = <String, List<_Item>>{};
    for (final it in list) {
      groups.putIfAbsent('${_months[it.date.month - 1]} ${it.date.year}', () => []).add(it);
    }
    return CustomScrollView(slivers: [
      for (final g in groups.entries) ...[
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 8),
            child: Text('${g.key[0].toUpperCase()}${g.key.substring(1)}  ·  ${g.value.length}',
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          sliver: SliverGrid(
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 130, mainAxisSpacing: 4, crossAxisSpacing: 4),
            delegate: SliverChildBuilderDelegate(
              (_, i) => _tile(g.value[i], list),
              childCount: g.value.length,
            ),
          ),
        ),
      ],
      const SliverToBoxAdapter(child: SizedBox(height: 30)),
    ]);
  }

  Widget _tile(_Item it, List<_Item> list) {
    final icon = Center(child: GradientIcon(_video.hasMatch(it.name) ? Icons.movie_rounded : Icons.image_rounded, size: 34));
    return GestureDetector(
      onTap: () => _open(it, list),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Container(
          color: kCard,
          child: Stack(fit: StackFit.expand, children: [
            ValueListenableBuilder<int>(
              valueListenable: client.thumbsVersion,
              builder: (_, __, ___) {
                final b = client.cachedThumb(widget.peer, it.share, it.path);
                if (b != null) return Image.memory(b, fit: BoxFit.cover, gaplessPlayback: true);
                if (!client.thumbFailed(widget.peer, it.share, it.path)) client.remoteThumb(widget.peer, it.share, it.path);
                return icon;
              },
            ),
            if (_video.hasMatch(it.name))
              const Center(child: Icon(Icons.play_circle_fill_rounded, color: Colors.white70, size: 34)),
            Positioned(
              left: 4,
              bottom: 3,
              child: Text('${it.date.day}/${it.date.month}',
                  style: const TextStyle(
                      fontSize: 11, color: Colors.white, shadows: [Shadow(color: Colors.black, blurRadius: 4)])),
            ),
          ]),
        ),
      ),
    );
  }
}
