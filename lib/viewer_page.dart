import 'dart:io';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';

import 'main.dart';
import 'media_proxy.dart';
import 'state.dart';
import 'widgets.dart';

// ====================== Visor de fotos remotas ======================

/// Fotos de una carpeta remota a pantalla completa: deslizar, zoom y descargar.
class PhotoViewerPage extends StatefulWidget {
  final Peer peer;
  final String share;
  final String folder; // ruta relativa de la carpeta
  final List<Map<String, dynamic>> photos; // entradas (name, size)
  final int initial;
  const PhotoViewerPage({
    super.key,
    required this.peer,
    required this.share,
    required this.folder,
    required this.photos,
    required this.initial,
  });

  @override
  State<PhotoViewerPage> createState() => _PhotoViewerPageState();
}

class _PhotoViewerPageState extends State<PhotoViewerPage> {
  late final PageController _pc = PageController(initialPage: widget.initial);
  late int _index = widget.initial;
  bool _chrome = true;

  @override
  void dispose() {
    _pc.dispose();
    super.dispose();
  }

  String _path(int i) {
    final n = '${widget.photos[i]['name']}';
    return widget.folder.isEmpty ? n : '${widget.folder}/$n';
  }

  @override
  void initState() {
    super.initState();
    _prefetch(widget.initial);
  }

  void _prefetch(int i) {
    for (final j in [i + 1, i - 1]) {
      if (j >= 0 && j < widget.photos.length) client.fetchBytes(widget.peer, widget.share, _path(j));
    }
  }

  Future<void> _download() async {
    final e = widget.photos[_index];
    final ok = await client.fetchRemote(widget.peer, widget.share, _path(_index), '${e['name']}', (e['size'] as num).toInt());
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      behavior: SnackBarBehavior.floating,
      content: Text(ok ? '✓ Guardada en la bandeja' : 'No se pudo descargar', style: TextStyle(color: kText)),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final name = '${widget.photos[_index]['name']}';
    return Scaffold(
      backgroundColor: Colors.black,
      extendBodyBehindAppBar: true,
      appBar: _chrome
          ? AppBar(
              backgroundColor: Colors.black54,
              foregroundColor: Colors.white,
              title: Text('${_index + 1} / ${widget.photos.length} · $name',
                  overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15)),
              actions: [
                IconButton(tooltip: 'Descargar', onPressed: _download, icon: const Icon(Icons.download_rounded)),
                const SizedBox(width: 6),
              ],
            )
          : null,
      body: GestureDetector(
        onTap: () => setState(() => _chrome = !_chrome),
        child: PageView.builder(
          controller: _pc,
          itemCount: widget.photos.length,
          onPageChanged: (i) {
            setState(() => _index = i);
            _prefetch(i);
          },
          itemBuilder: (_, i) => _PhotoPage(
            key: ValueKey(_path(i)),
            peer: widget.peer,
            share: widget.share,
            path: _path(i),
          ),
        ),
      ),
    );
  }
}

class _PhotoPage extends StatelessWidget {
  final Peer peer;
  final String share;
  final String path;
  const _PhotoPage({super.key, required this.peer, required this.share, required this.path});

  @override
  Widget build(BuildContext context) {
    final thumb = client.cachedThumb(peer, share, path);
    return FutureBuilder<Uint8List?>(
      future: client.fetchBytes(peer, share, path),
      builder: (context, snap) {
        if (snap.data != null) {
          return InteractiveViewer(
            minScale: 1,
            maxScale: 6,
            child: Center(
              child: Image.memory(
                snap.data!,
                fit: BoxFit.contain,
                gaplessPlayback: true,
                errorBuilder: (_, __, ___) => const Icon(Icons.broken_image_rounded, color: Colors.white54, size: 64),
              ),
            ),
          );
        }
        // Mientras llega la foto completa: la miniatura agrandada y una barra de carga
        return Stack(fit: StackFit.expand, children: [
          if (thumb != null) Image.memory(thumb, fit: BoxFit.contain, gaplessPlayback: true),
          if (snap.connectionState == ConnectionState.done && snap.data == null)
            const Center(child: Icon(Icons.error_outline_rounded, color: Colors.white54, size: 64))
          else
            const Align(
              alignment: Alignment.bottomCenter,
              child: Padding(padding: EdgeInsets.all(24), child: FatBar(value: null, height: 6)),
            ),
        ]);
      },
    );
  }
}

// ====================== Reproductor sin descargar ======================

final _videoExt = RegExp(r'\.(mp4|m4v|mov|webm|mkv|3gp)$', caseSensitive: false);
final _audioExt = RegExp(r'\.(mp3|m4a|aac|wav|ogg|opus|flac)$', caseSensitive: false);
bool isVideoName(String n) => _videoExt.hasMatch(n);
bool isAudioName(String n) => _audioExt.hasMatch(n);

/// Reproduce un video o audio remoto. En Windows los videos se abren en el navegador
/// (el reproductor integrado de Flutter no tiene versión para Windows).
Future<void> playRemote(BuildContext context, Peer peer, String share, String path, String name) async {
  final url = await MediaProxy.urlFor(peer, share, path, name);
  if (!context.mounted) return;
  if (isVideoName(name) && Platform.isWindows) {
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    return;
  }
  await Navigator.of(context).push(MaterialPageRoute(
    builder: (_) => isVideoName(name) ? _VideoPage(url: url, name: name) : _AudioPage(url: url, name: name),
  ));
}

String _fmt(Duration d) {
  final h = d.inHours, m = d.inMinutes % 60, s = d.inSeconds % 60;
  String two(int n) => n.toString().padLeft(2, '0');
  return h > 0 ? '$h:${two(m)}:${two(s)}' : '$m:${two(s)}';
}

/// Reproduce un video que está en este equipo, sin salir de la app.
void openLocalVideo(BuildContext context, String path, String name) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => _VideoPage(url: '', name: name, file: path)));

class _VideoPage extends StatefulWidget {
  final String url;
  final String name;
  /// Si es un archivo de este equipo (si no, se reproduce desde [url]).
  final String? file;
  const _VideoPage({required this.url, required this.name, this.file});
  @override
  State<_VideoPage> createState() => _VideoPageState();
}

class _VideoPageState extends State<_VideoPage> {
  late final VideoPlayerController _c = widget.file != null ? VideoPlayerController.file(File(widget.file!)) : VideoPlayerController.networkUrl(Uri.parse(widget.url));
  String? _error;
  bool _chrome = true;

  @override
  void initState() {
    super.initState();
    _c.initialize().then((_) {
      if (!mounted) return;
      setState(() {});
      _c.play();
    }).catchError((e) {
      if (mounted) setState(() => _error = 'No se pudo reproducir este video ($e)');
    });
    _c.addListener(() {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final v = _c.value;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: _chrome
          ? AppBar(backgroundColor: Colors.black54, foregroundColor: Colors.white, title: Text(widget.name, overflow: TextOverflow.ellipsis))
          : null,
      body: GestureDetector(
        onTap: () => setState(() => _chrome = !_chrome),
        child: Center(
          child: _error != null
              ? Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70)),
                    // si este equipo no puede con el formato, que lo abra el reproductor del sistema
                    if (widget.file != null) ...[
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        onPressed: () => OpenFilex.open(widget.file!),
                        icon: const Icon(Icons.open_in_new_rounded),
                        label: const Text('Abrir con otra app'),
                      ),
                    ],
                  ]),
                )
              : !v.isInitialized
                  ? const CircularProgressIndicator()
                  : AspectRatio(aspectRatio: v.aspectRatio, child: VideoPlayer(_c)),
        ),
      ),
      bottomNavigationBar: v.isInitialized && _chrome
          ? SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                child: Row(children: [
                  IconButton(
                    iconSize: 40,
                    color: Colors.white,
                    onPressed: () => v.isPlaying ? _c.pause() : _c.play(),
                    icon: Icon(v.isPlaying ? Icons.pause_circle_filled_rounded : Icons.play_circle_fill_rounded),
                  ),
                  Text(_fmt(v.position), style: const TextStyle(color: Colors.white70)),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: VideoProgressIndicator(
                        _c,
                        allowScrubbing: true,
                        colors: const VideoProgressColors(playedColor: Color(0xFF818CF8), bufferedColor: Colors.white24),
                      ),
                    ),
                  ),
                  Text(_fmt(v.duration), style: const TextStyle(color: Colors.white70)),
                ]),
              ),
            )
          : null,
    );
  }
}

class _AudioPage extends StatefulWidget {
  final String url;
  final String name;
  const _AudioPage({required this.url, required this.name});
  @override
  State<_AudioPage> createState() => _AudioPageState();
}

class _AudioPageState extends State<_AudioPage> {
  final AudioPlayer _p = AudioPlayer();
  Duration _pos = Duration.zero, _dur = Duration.zero;
  bool _playing = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _p.onPositionChanged.listen((d) => mounted ? setState(() => _pos = d) : null);
    _p.onDurationChanged.listen((d) => mounted ? setState(() => _dur = d) : null);
    _p.onPlayerStateChanged.listen((s) => mounted ? setState(() => _playing = s == PlayerState.playing) : null);
    _p.play(UrlSource(widget.url)).catchError((e) {
      if (mounted) setState(() => _error = 'No se pudo reproducir ($e)');
    });
  }

  @override
  void dispose() {
    _p.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final max = _dur.inMilliseconds > 0 ? _dur.inMilliseconds.toDouble() : 1.0;
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(title: Text(widget.name, overflow: TextOverflow.ellipsis)),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: 160,
              height: 160,
              decoration: BoxDecoration(gradient: kGradient, borderRadius: BorderRadius.circular(40)),
              child: const Icon(Icons.music_note_rounded, size: 90, color: Colors.white),
            ),
            const SizedBox(height: 24),
            if (_error != null) Text(_error!, style: TextStyle(color: kMuted)),
            Slider(
              value: _pos.inMilliseconds.clamp(0, max.toInt()).toDouble(),
              max: max,
              onChanged: (v) => _p.seek(Duration(milliseconds: v.round())),
            ),
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              Text(_fmt(_pos), style: TextStyle(color: kMuted)),
              Text(_fmt(_dur), style: TextStyle(color: kMuted)),
            ]),
            const SizedBox(height: 12),
            GradientButton(
              icon: _playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
              size: 76,
              iconSize: 44,
              onTap: () => _playing ? _p.pause() : _p.resume(),
            ),
          ]),
        ),
      ),
    );
  }
}
