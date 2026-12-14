import 'package:flutter/material.dart';

import 'browser_page.dart';
import 'main.dart';
import 'state.dart';
import 'transfer.dart';
import 'widgets.dart';

IconData _iconFor(String name, bool dir) {
  if (dir) return Icons.folder_rounded;
  final n = name.toLowerCase();
  if (RegExp(r'\.(jpe?g|png|webp|gif|bmp|heic|heif)$').hasMatch(n)) return Icons.image_rounded;
  if (RegExp(r'\.(mp4|mov|mkv|avi|webm|3gp)$').hasMatch(n)) return Icons.movie_rounded;
  if (RegExp(r'\.(mp3|wav|ogg|m4a|flac|aac|opus)$').hasMatch(n)) return Icons.music_note_rounded;
  if (n.endsWith('.pdf')) return Icons.picture_as_pdf_rounded;
  if (RegExp(r'\.(docx?|odt|rtf|txt)$').hasMatch(n)) return Icons.description_rounded;
  if (RegExp(r'\.(xlsx?|ods|csv)$').hasMatch(n)) return Icons.table_chart_rounded;
  if (RegExp(r'\.(zip|rar|7z)$').hasMatch(n)) return Icons.folder_zip_rounded;
  return Icons.insert_drive_file_rounded;
}

/// Buscar archivos en otro equipo emparejado (por ejemplo, la PC) y bajarlos.
class RemoteFindPage extends StatefulWidget {
  final Peer? peer;
  const RemoteFindPage({super.key, this.peer});
  @override
  State<RemoteFindPage> createState() => _RemoteFindPageState();
}

class _RemoteFindPageState extends State<RemoteFindPage> {
  final _q = TextEditingController();
  Peer? _peer;
  List<Map<String, dynamic>>? _results;
  bool _loading = false, _personal = true, _windows = false;
  String? _error;
  final Set<String> _got = {};

  List<Peer> get _peers =>
      appState.peerList.where((p) => p.has('find') && appState.isTrusted(p.id) && !appState.identityChanged(p)).toList();

  @override
  void initState() {
    super.initState();
    _peer = widget.peer ?? (_peers.length == 1 ? _peers.first : null);
  }

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final p = _peer, q = _q.text.trim();
    if (p == null || q.isEmpty) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _loading = true;
      _error = null;
    });
    final r = await client.findRemote(p, q);
    if (!mounted) return;
    setState(() {
      _loading = false;
      if (r == null) {
        _error = 'No se pudo buscar en ${p.name}. ¿Está prendido y emparejado?';
        _results = null;
      } else {
        final (res, personal, windows) = r;
        _results = res;
        _personal = personal;
        _windows = windows;
      }
    });
  }

  String _when(int ms) {
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    String two(int x) => x.toString().padLeft(2, '0');
    return '${two(d.day)}/${two(d.month)}/${d.year}';
  }

  Future<void> _get(Map<String, dynamic> e) async {
    final p = _peer!;
    final key = '${e['share']}|${e['path']}';
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      behavior: SnackBarBehavior.floating,
      content: Text('Bajando ${e['name']}…', style: TextStyle(color: kText)),
    ));
    final ok = await client.fetchRemote(p, '${e['share']}', '${e['path']}', '${e['name']}', (e['size'] as num).toInt());
    if (!mounted) return;
    if (ok) setState(() => _got.add(key));
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      behavior: SnackBarBehavior.floating,
      content: Text(ok ? '✓ ${e['name']} quedó en la bandeja' : 'No se pudo bajar ${e['name']}', style: TextStyle(color: kText)),
    ));
  }

  void _openFolder(Map<String, dynamic> e, {bool parent = false}) {
    final path = '${e['path']}';
    final at = parent ? (path.contains('/') ? path.substring(0, path.lastIndexOf('/')) : '') : path;
    Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => RemoteBrowserPage(peer: _peer!, initialShare: '${e['share']}', initialPath: at)));
  }

  @override
  Widget build(BuildContext context) {
    final peers = _peers;
    return Scaffold(
        appBar: AppBar(title: Text(_peer == null ? 'Buscar en otro equipo' : 'Buscar en ${_peer!.name}')),
        body: Column(children: [
          if (widget.peer == null && peers.length > 1)
            SizedBox(
              height: 52,
              child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12), children: [
                for (final p in peers)
                  Padding(
                    padding: const EdgeInsets.only(right: 8, top: 8),
                    child: ChoiceChip(
                      label: Text(p.name),
                      selected: _peer?.id == p.id,
                      onSelected: (_) => setState(() {
                        _peer = p;
                        _results = null;
                      }),
                    ),
                  ),
              ]),
            ),
          if (peers.isEmpty && widget.peer == null)
            Expanded(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(28),
                  child: Text(
                    'No hay ningún equipo emparejado que permita buscar.\n\nEmparejá tu PC y actualizá WiFiDrop en los dos equipos.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: kMuted, fontSize: 15),
                  ),
                ),
              ),
            )
          else ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
              child: TextField(
                controller: _q,
                enabled: _peer != null,
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => _search(),
                decoration: InputDecoration(
                  hintText: _peer == null ? 'Elegí un equipo' : 'Nombre del archivo o carpeta',
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: IconButton(icon: const Icon(Icons.arrow_forward_rounded), onPressed: _search),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(18)),
                ),
              ),
            ),
            if (_results != null && !_personal && _windows)
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 6),
                child: Text(
                  'Solo se busca en las carpetas compartidas. Para buscar también en Escritorio, Documentos, Descargas, Imágenes, Videos y Música, '
                  'en la PC activá: Configuración → «Permitir buscar en mis carpetas».',
                  style: TextStyle(color: kMuted, fontSize: 12.5),
                ),
              ),
            Expanded(child: _body()),
          ],
        ]),
    );
  }

  Widget _body() {
    if (_loading) {
      return Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const CircularProgressIndicator(),
          const SizedBox(height: 14),
          Text('Buscando en ${_peer?.name ?? ''}…', style: TextStyle(color: kMuted)),
        ]),
      );
    }
    if (_error != null) return Center(child: Text(_error!, textAlign: TextAlign.center, style: TextStyle(color: kDanger)));
    final r = _results;
    if (r == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Text('Escribí parte del nombre. No importan las mayúsculas ni las tildes.',
              textAlign: TextAlign.center, style: TextStyle(color: kMuted)),
        ),
      );
    }
    if (r.isEmpty) return Center(child: Text('No se encontró nada con ese nombre', style: TextStyle(color: kMuted)));
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
      itemCount: r.length + (r.length >= 300 ? 1 : 0),
      separatorBuilder: (_, __) => const SizedBox(height: 6),
      itemBuilder: (_, i) {
        if (i >= r.length) {
          return Padding(
            padding: const EdgeInsets.all(12),
            child: Text('Hay más resultados: escribí algo más preciso.', textAlign: TextAlign.center, style: TextStyle(color: kMuted)),
          );
        }
        final e = r[i];
        final dir = e['dir'] == true;
        final path = '${e['path']}';
        final where = [
          '${e['shareName']}',
          if (path.contains('/')) path.substring(0, path.lastIndexOf('/')).replaceAll('/', ' › '),
        ].join(' › ');
        final got = _got.contains('${e['share']}|$path');
        return Material(
          color: kCard.withValues(alpha: .8),
          borderRadius: BorderRadius.circular(16),
          child: ListTile(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            leading: GradientIcon(_iconFor('${e['name']}', dir), size: 32),
            title: Text('${e['name']}', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text(
              '$where\n${dir ? 'Carpeta' : fmtSize((e['size'] as num).toInt())} · ${_when((e['mtime'] as num).toInt())}',
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: kMuted, fontSize: 12.5),
            ),
            isThreeLine: true,
            onTap: () => dir ? _openFolder(e) : _get(e),
            trailing: dir
                ? const Icon(Icons.chevron_right_rounded)
                : Row(mainAxisSize: MainAxisSize.min, children: [
                    IconButton(
                      tooltip: 'Ver la carpeta',
                      icon: const Icon(Icons.folder_open_rounded),
                      onPressed: () => _openFolder(e, parent: true),
                    ),
                    Icon(got ? Icons.check_circle_rounded : Icons.download_rounded, color: got ? kOk : null),
                  ]),
          ),
        );
      },
    );
  }
}
