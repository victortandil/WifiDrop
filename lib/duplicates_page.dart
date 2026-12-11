import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';

import 'main.dart';
import 'state.dart';
import 'widgets.dart';

/// Busca archivos repetidos (mismo contenido) en la carpeta de recibidos y deja borrar las copias.
class DuplicatesPage extends StatefulWidget {
  const DuplicatesPage({super.key});

  @override
  State<DuplicatesPage> createState() => _DuplicatesPageState();
}

class _DuplicatesPageState extends State<DuplicatesPage> {
  String _status = 'Buscando archivos…';
  double? _progress;
  List<List<File>>? _groups; // cada grupo: el primero se conserva (el más viejo)
  final Set<String> _toDelete = {};
  bool _stop = false;

  @override
  void initState() {
    super.initState();
    _scan();
  }

  @override
  void dispose() {
    _stop = true;
    super.dispose();
  }

  Future<void> _scan() async {
    // 1) juntar archivos: carpeta de recibidos + recibidos guardados en otro lado
    final files = <String, File>{};
    try {
      await for (final e in appState.saveDir.list(recursive: true, followLinks: false)) {
        if (_stop) return;
        if (e is File) files[e.path] = e;
      }
    } catch (_) {}
    for (final it in appState.inbox) {
      if (it.path != null && !it.folder && File(it.path!).existsSync()) files[it.path!] = File(it.path!);
    }
    // 2) agrupar por tamaño (solo comparar contenido si pesan lo mismo)
    final bySize = <int, List<File>>{};
    for (final f in files.values) {
      try {
        final len = await f.length();
        if (len > 0) bySize.putIfAbsent(len, () => []).add(f);
      } catch (_) {}
    }
    final candidates = [for (final l in bySize.values) if (l.length > 1) l];
    final total = candidates.fold<int>(0, (a, l) => a + l.length);
    if (mounted) setState(() => _status = 'Comparando $total archivos de ${files.length}…');
    // 3) comparar contenido (huella SHA-1)
    var done = 0;
    final groups = <List<File>>[];
    for (final l in candidates) {
      final byHash = <String, List<File>>{};
      for (final f in l) {
        if (_stop) return;
        try {
          final h = await sha1.bind(f.openRead()).first;
          byHash.putIfAbsent('$h', () => []).add(f);
        } catch (_) {}
        done++;
        if (mounted && done % 3 == 0) setState(() => _progress = done / total);
      }
      for (final g in byHash.values) {
        if (g.length < 2) continue;
        g.sort((a, b) => a.statSync().modified.compareTo(b.statSync().modified));
        groups.add(g);
      }
    }
    groups.sort((a, b) => (b.first.lengthSync() * (b.length - 1)).compareTo(a.first.lengthSync() * (a.length - 1)));
    if (!mounted) return;
    setState(() {
      _groups = groups;
      _toDelete
        ..clear()
        ..addAll([for (final g in groups) for (final f in g.skip(1)) f.path]); // por defecto: dejar el más viejo
      _progress = null;
    });
  }

  int get _freed {
    var t = 0;
    for (final g in _groups ?? const <List<File>>[]) {
      for (final f in g) {
        if (_toDelete.contains(f.path)) {
          try {
            t += f.lengthSync();
          } catch (_) {}
        }
      }
    }
    return t;
  }

  Future<void> _delete() async {
    final n = _toDelete.length;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kCard,
        title: Text('¿Borrar $n ${n == 1 ? 'copia' : 'copias'}?'),
        content: Text('Se liberan ${fmtSize(_freed)}. En cada grupo queda al menos un archivo.'),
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
    final freed = _freed;
    for (final path in _toDelete) {
      try {
        await File(path).delete();
      } catch (_) {}
      for (final it in [...appState.inbox]) {
        if (it.path == path) appState.removeInbox(it);
      }
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Text('Listo: se liberaron ${fmtSize(freed)}', style: TextStyle(color: kText))));
    setState(() {
      _groups = null;
      _status = 'Buscando de nuevo…';
    });
    _scan();
  }

  @override
  Widget build(BuildContext context) {
    final groups = _groups;
    return Scaffold(
      appBar: AppBar(title: const Text('Archivos repetidos')),
      body: groups == null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(30),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const GradientIcon(Icons.content_copy_rounded, size: 64),
                  const SizedBox(height: 18),
                  Text(_status, textAlign: TextAlign.center),
                  const SizedBox(height: 14),
                  FatBar(value: _progress, height: 10),
                ]),
              ),
            )
          : groups.isEmpty
              ? Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    const GradientIcon(Icons.check_circle_rounded, size: 72),
                    const SizedBox(height: 14),
                    Text('No hay archivos repetidos', style: TextStyle(color: kMuted, fontSize: 17)),
                  ]),
                )
              : Column(children: [
                  Expanded(
                    child: ListView(padding: const EdgeInsets.all(14), children: [
                      Text('${groups.length} ${groups.length == 1 ? 'grupo' : 'grupos'} de archivos iguales. '
                          'Marcados en rojo los que se borran (se deja el más viejo de cada grupo).',
                          style: TextStyle(color: kMuted)),
                      const SizedBox(height: 10),
                      for (final g in groups)
                        Container(
                          margin: const EdgeInsets.only(bottom: 10),
                          decoration: BoxDecoration(
                              color: kCard.withValues(alpha: .8), borderRadius: BorderRadius.circular(18)),
                          child: Column(children: [
                            for (final f in g)
                              CheckboxListTile(
                                dense: true,
                                activeColor: kDanger,
                                value: _toDelete.contains(f.path),
                                // no dejar marcar todos los de un grupo
                                onChanged: (v) => setState(() {
                                  if (v == true) {
                                    if (g.where((x) => !_toDelete.contains(x.path)).length > 1) _toDelete.add(f.path);
                                  } else {
                                    _toDelete.remove(f.path);
                                  }
                                }),
                                title: Text(f.path.split(RegExp(r'[\\/]')).last,
                                    maxLines: 1, overflow: TextOverflow.ellipsis),
                                subtitle: Text('${fmtSize(f.lengthSync())} · ${f.parent.path}',
                                    maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: kMuted)),
                              ),
                          ]),
                        ),
                    ]),
                  ),
                  SafeArea(
                    top: false,
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: SizedBox(
                        width: double.infinity,
                        height: 56,
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(backgroundColor: kDanger),
                          onPressed: _toDelete.isEmpty ? null : _delete,
                          icon: const Icon(Icons.delete_sweep_rounded),
                          label: Text('Borrar ${_toDelete.length} (${fmtSize(_freed)})'),
                        ),
                      ),
                    ),
                  ),
                ]),
    );
  }
}
