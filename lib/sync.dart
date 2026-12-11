import 'dart:async';
import 'dart:io';

import 'main.dart';
import 'state.dart';
import 'sync_plan.dart';
import 'transfer.dart';

/// Ejecuta las sincronizaciones configuradas (a mano o cada 10 minutos).
class SyncRunner {
  static final Set<String> _running = {};
  static Timer? _timer;

  static bool isRunning(String id) => _running.contains(id);

  static void startAuto() {
    _timer ??= Timer.periodic(const Duration(minutes: 10), (_) => runAuto());
    Future.delayed(const Duration(seconds: 40), runAuto);
  }

  static Future<void> runAuto() async {
    for (final j in List.of(appState.syncs)) {
      if (j['auto'] == true && appState.peers.containsKey(j['peerId'])) await run(j);
    }
  }

  static Future<void> _setResult(Map<String, dynamic> job, String result) async {
    for (final j in appState.syncs) {
      if (j['id'] == job['id']) {
        j['last'] = DateTime.now().millisecondsSinceEpoch;
        j['result'] = result;
      }
    }
    await appState.saveSyncs();
  }

  /// Devuelve un resumen ("2 subidos, 5 bajados") o el motivo del error.
  static Future<String> run(Map<String, dynamic> job) async {
    final id = '${job['id']}';
    if (_running.contains(id)) return 'Ya se está sincronizando';
    final peer = appState.peers[job['peerId']];
    if (peer == null) return 'El otro dispositivo no está conectado';
    if (!appState.isTrusted(peer.id)) return 'El otro dispositivo no está emparejado';
    _running.add(id);
    appState.refresh();
    final share = '${job['share']}';
    final remoteRoot = '${job['remote'] ?? ''}';
    final localRoot = '${job['local']}';
    final mode = '${job['mode']}';
    Transfer? t;
    try {
      if (mode != 'down') {
        final shares = await client.listShares(peer);
        final sh = shares?.where((s) => '${s['id']}' == share).firstOrNull;
        if (sh == null) return await _fail(job, 'La carpeta compartida ya no existe en ${peer.name}');
        if (sh['write'] != true) {
          return await _fail(job, 'En ${peer.name}, esa carpeta es de solo lectura (activá el candado)');
        }
      }
      // Árbol local
      final local = <String, FileInfo>{};
      final dir = Directory(localRoot);
      if (!await dir.exists()) await dir.create(recursive: true);
      await for (final e in dir.list(recursive: true, followLinks: false)) {
        if (e is! File || e.path.endsWith('.wifidrop-tmp')) continue;
        final rel = e.path.substring(dir.path.length).replaceAll('\\', '/').replaceAll(RegExp(r'^/+'), '');
        if (rel.split('/').any((x) => x.startsWith('.'))) continue;
        final st = await e.stat();
        local[rel] = FileInfo(st.size, st.modified.millisecondsSinceEpoch);
      }
      // Árbol remoto
      final tree = await client.listRemoteTree(peer, share, remoteRoot);
      if (tree == null) return await _fail(job, 'No se pudo leer la carpeta de ${peer.name}');
      final remote = {for (final (rel, size, mtime) in tree) rel: FileInfo(size, mtime)};

      final plan = planSync(local, remote, mode);
      if (plan.isEmpty) {
        await _setResult(job, 'Todo al día');
        return 'Todo al día';
      }
      final total = plan.fold<int>(0, (a, x) => a + x.size);
      t = appState.startTransfer(peer,
          id: 'sync-$id-${DateTime.now().millisecondsSinceEpoch}',
          sending: plan.any((x) => x.dir == SyncDir.upload),
          total: total > 0 ? total : 1,
          label: '🔄 ${job['shareName']} · ${plan.length} archivos');
      var base = 0, ups = 0, downs = 0, errors = 0;
      final sep = Platform.pathSeparator;
      for (final a in plan) {
        if (t.cancelled) break;
        final parts = a.rel.split('/');
        final name = parts.removeLast();
        final remoteDir = [if (remoteRoot.isNotEmpty) remoteRoot, ...parts].join('/');
        final localFile = File([localRoot, ...parts, name].join(sep));
        if (a.dir == SyncDir.upload) {
          final err = await client.remoteUpload(peer, share, remoteDir, OutFile(localFile.path, name, a.size),
              overwrite: true, mtime: a.mtime, t: t, base: base);
          err == null ? ups++ : errors++;
        } else {
          try {
            await localFile.parent.create(recursive: true);
            final tmp = File('${localFile.path}.wifidrop-tmp');
            await client.fetchToFile(peer, share, remoteDir.isEmpty ? name : '$remoteDir/$name', tmp, a.size, t, base);
            if (await localFile.exists()) await localFile.delete();
            await tmp.rename(localFile.path);
            await localFile.setLastModified(DateTime.fromMillisecondsSinceEpoch(a.mtime));
            downs++;
          } catch (_) {
            errors++;
          }
        }
        base += a.size;
        appState.updateTransfer(t, base);
      }
      final result = [
        if (ups > 0) '$ups subidos',
        if (downs > 0) '$downs bajados',
        if (errors > 0) '$errors con error',
        if (t.cancelled) 'cancelado',
      ].join(', ');
      await _setResult(job, result.isEmpty ? 'Sin cambios' : result);
      return result;
    } catch (e) {
      return await _fail(job, 'Error: $e');
    } finally {
      if (t != null) appState.endTransfer(t);
      _running.remove(id);
      appState.refresh();
    }
  }

  static Future<String> _fail(Map<String, dynamic> job, String msg) async {
    await _setResult(job, msg);
    return msg;
  }
}
