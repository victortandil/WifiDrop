import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

  /// Olvida las listas que quedaron en memoria (al borrar lo guardado desde otra pantalla).
  static void forget() => _GalleryPageState._cache.clear();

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

  // ---- Elegir en qué carpetas buscar ----
  /// Lo elegido en cada equipo: 'compartida|ruta' ('' = toda la compartida). Se recuerda entre una vez y otra.
  static final Map<String, Set<String>> _picked = {};
  List<Map<String, dynamic>>? _shares; // las carpetas que comparte el equipo
  final Map<String, List<String>?> _subs = {}; // subcarpetas ya pedidas de cada compartida (null = cargando)
  bool _choosing = false;
  Set<String> get _sel => _picked[widget.peer.id] ??= {};

  @override
  void initState() {
    super.initState();
    _items = _cache[widget.peer.id];
    _start();
  }

  // La lista de lo encontrado también queda guardada en el equipo (se ve al instante aunque se haya cerrado la app)
  File get _listFile => File('${Directory.systemTemp.path}${Platform.pathSeparator}wifidrop_miniaturas${Platform.pathSeparator}lista_${widget.peer.id.replaceAll(RegExp('[^A-Za-z0-9]'), '_')}.json');

  Future<void> _loadSaved() async {
    if (_items != null) return;
    try {
      final f = _listFile;
      if (!await f.exists()) return;
      final list = [
        for (final e in jsonDecode(await f.readAsString()) as List) _Item('${e[0]}', '${e[1]}', (e[2] as num).toInt(), (e[3] as num).toInt())
      ];
      if (mounted && _items == null && list.isNotEmpty) setState(() => _items = _cache[widget.peer.id] = list);
    } catch (_) {}
  }

  Future<void> _saveList(List<_Item> list) async {
    try {
      await _listFile.parent.create(recursive: true);
      await _listFile.writeAsString(jsonEncode([for (final i in list) [i.share, i.path, i.size, i.mtime]]));
    } catch (_) {}
  }

  /// Borra lo guardado en este equipo (miniaturas de todos los equipos y las listas), previa confirmación.
  Future<void> _clearSaved() async {
    final size = await client.savedThumbsSize();
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    if (size == 0) {
      messenger.showSnackBar(const SnackBar(content: Text('No hay miniaturas guardadas.')));
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('¿Borrar las miniaturas guardadas?'),
        content: Text('Ocupan ${fmtSize(size)} en este equipo. Son las de todas las galerías y carpetas remotas que viste. No se borra ninguna foto: solo las copias chiquitas, que se vuelven a bajar cuando haga falta.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Borrar')),
        ],
      ),
    );
    if (ok != true) return;
    final freed = await client.clearSavedThumbs();
    _cache.clear();
    if (!mounted) return;
    messenger.showSnackBar(SnackBar(content: Text('Listo: se liberaron ${fmtSize(freed)}.')));
    setState(() {});
  }

  Future<void> _start() async {
    unawaited(client.pruneThumbs());
    await _loadSaved();
    final shares = await client.listShares(widget.peer);
    if (!mounted) return;
    if (shares == null) {
      if (_items == null) setState(() => _error = 'No se pudo ver las carpetas de ${widget.peer.name}');
      return;
    }
    _shares = shares;
    try {
      final saved = (await SharedPreferences.getInstance()).getStringList('galSel_${widget.peer.id}');
      if (saved != null && !_picked.containsKey(widget.peer.id)) _picked[widget.peer.id] = saved.toSet();
    } catch (_) {}
    if (!mounted) return;
    // con una sola carpeta (o si ya se eligió antes) se busca directo; si hay varias, primero se elige
    if (shares.length <= 1 || _sel.isNotEmpty) {
      if (_sel.isEmpty) _sel.addAll([for (final sh in shares) '${sh['id']}|']);
      _load();
    } else {
      // de entrada, tildadas las que suelen tener fotos
      final likely = [for (final sh in shares) if (RegExp('imagen|foto|picture|video|c[aá]mara|dcim', caseSensitive: false).hasMatch('${sh['name']} ${sh['id']}')) '${sh['id']}|'];
      _sel.addAll(likely.isNotEmpty ? likely : [for (final sh in shares) '${sh['id']}|']);
      setState(() => _choosing = true);
    }
  }

  Future<void> _search() async {
    try {
      (await SharedPreferences.getInstance()).setStringList('galSel_${widget.peer.id}', _sel.toList());
    } catch (_) {}
    _cache.remove(widget.peer.id);
    setState(() {
      _choosing = false;
      _items = null;
    });
    _load();
  }

  Future<void> _expand(String share) async {
    if (_subs.containsKey(share)) return;
    setState(() => _subs[share] = null);
    final entries = await client.browse(widget.peer, share, '');
    if (!mounted) return;
    setState(() => _subs[share] = [
          for (final e in entries ?? const <Map<String, dynamic>>[])
            if (e['dir'] == true && !'${e['name']}'.startsWith('.') && !'${e['name']}'.startsWith(r'$')) '${e['name']}'
        ]..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase())));
  }

  Widget _chooser() {
    final shares = _shares ?? const [];
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
        child: Text('¿En qué carpetas busco las fotos y videos? Tildá las que quieras. Con la flechita se abren sus subcarpetas, por si querés solo algunas.',
            style: TextStyle(color: kMuted)),
      ),
      Expanded(
        child: ListView(children: [
          for (final sh in shares)
            () {
              final id = '${sh['id']}';
              final whole = _sel.contains('$id|');
              final subs = _subs[id];
              final some = _sel.any((x) => x.startsWith('$id|') && x != '$id|');
              return ExpansionTile(
                onExpansionChanged: (open) {
                  if (open) _expand(id);
                },
                leading: Checkbox(
                  tristate: true,
                  value: whole ? true : (some ? null : false),
                  onChanged: (_) => setState(() {
                    _sel.removeWhere((x) => x.startsWith('$id|'));
                    if (!whole) _sel.add('$id|');
                  }),
                ),
                title: Text('${sh['name']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text(whole ? 'Toda la carpeta' : (some ? '${_sel.where((x) => x.startsWith('$id|')).length} subcarpetas elegidas' : 'No se busca acá'), style: TextStyle(color: kMuted, fontSize: 12.5)),
                children: [
                  if (!_subs.containsKey(id) || subs == null)
                    const Padding(padding: EdgeInsets.all(14), child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5)))
                  else if (subs.isEmpty)
                    Padding(padding: const EdgeInsets.all(12), child: Text('No tiene subcarpetas', style: TextStyle(color: kMuted)))
                  else
                    for (final name in subs)
                      CheckboxListTile(
                        dense: true,
                        controlAffinity: ListTileControlAffinity.leading,
                        contentPadding: const EdgeInsets.only(left: 40, right: 12),
                        title: Text(name),
                        value: whole || _sel.contains('$id|$name'),
                        // con toda la carpeta tildada, al destildar una subcarpeta quedan tildadas las demás
                        onChanged: (v) => setState(() {
                          if (whole) {
                            _sel.remove('$id|');
                            _sel.addAll([for (final n in subs) if (n != name) '$id|$n']);
                          } else if (v == true) {
                            _sel.add('$id|$name');
                            if (subs.every((n) => _sel.contains('$id|$n'))) {
                              _sel.removeWhere((x) => x.startsWith('$id|'));
                              _sel.add('$id|');
                            }
                          } else {
                            _sel.remove('$id|$name');
                          }
                        }),
                      ),
                ],
              );
            }(),
        ]),
      ),
      SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
          child: SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _sel.isEmpty ? null : _search,
              icon: const Icon(Icons.search_rounded),
              label: Text(_sel.isEmpty ? 'Tildá al menos una carpeta' : 'Buscar fotos y videos'),
            ),
          ),
        ),
      ),
    ]);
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
    final all = <_Item>[];
    // carpetas por revisar: (compartida, ruta). Solo las elegidas.
    final queue = <(String, String)>[
      for (final x in _sel) (x.substring(0, x.indexOf('|')), x.substring(x.indexOf('|') + 1))
    ];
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
    unawaited(_saveList(_cache[widget.peer.id]!));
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
          if ((_shares?.length ?? 0) > 1)
            IconButton(
              tooltip: 'Elegir carpetas',
              icon: const Icon(Icons.folder_copy_rounded),
              onPressed: () => setState(() {
                _gen++;
                _loading = false;
                _choosing = true;
              }),
            ),
          IconButton(tooltip: 'Actualizar', icon: const Icon(Icons.refresh_rounded), onPressed: _choosing ? null : _load),
          PopupMenuButton<String>(
            onSelected: (_) => _clearSaved(),
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'clear', child: ListTile(dense: true, contentPadding: EdgeInsets.zero, leading: Icon(Icons.delete_sweep_rounded), title: Text('Borrar miniaturas guardadas'))),
            ],
          ),
        ],
      ),
      body: _error != null
          ? Center(child: Text(_error!, style: TextStyle(color: kDanger)))
          : _choosing
              ? _chooser()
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
