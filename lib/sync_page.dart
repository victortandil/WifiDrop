import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import 'main.dart';
import 'sync.dart';
import 'widgets.dart';

const _modes = {
  'up': ('Subir', 'De este equipo al otro', Icons.cloud_upload_rounded),
  'down': ('Bajar', 'Del otro equipo a este', Icons.cloud_download_rounded),
  'both': ('En ambos sentidos', 'Gana el archivo más nuevo', Icons.sync_rounded),
};

String _ago(int? ms) {
  if (ms == null) return 'nunca';
  final d = DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(ms));
  if (d.inMinutes < 1) return 'recién';
  if (d.inHours < 1) return 'hace ${d.inMinutes} min';
  if (d.inDays < 1) return 'hace ${d.inHours} h';
  return 'hace ${d.inDays} días';
}

class SyncPage extends StatelessWidget {
  const SyncPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(title: const GradientIcon(Icons.sync_rounded, size: 30), centerTitle: true),
      floatingActionButton: GradientButton(
        icon: Icons.add_rounded,
        size: 60,
        iconSize: 32,
        onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const _NewSyncPage())),
      ),
      body: ListenableBuilder(
        listenable: appState,
        builder: (context, _) {
          final jobs = appState.syncs;
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 100), children: [
                Glass(
                  padding: const EdgeInsets.all(14),
                  radius: BorderRadius.circular(18),
                  child: Text(
                    'Mantiene igualadas una carpeta de este equipo y una carpeta compartida de un dispositivo emparejado. '
                    'Nunca borra: copia lo que falta y lo más nuevo. Las automáticas corren cada 10 minutos con los dos conectados.',
                    style: TextStyle(color: kMuted, fontSize: 13),
                  ),
                ),
                const SizedBox(height: 14),
                if (jobs.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(30),
                    child: Column(children: [
                      Icon(Icons.sync_disabled_rounded, size: 80, color: kMuted.withValues(alpha: .5)),
                      const SizedBox(height: 12),
                      Text('Todavía no hay carpetas sincronizadas.\nTocá + para crear la primera.',
                          textAlign: TextAlign.center, style: TextStyle(color: kMuted, fontSize: 16)),
                    ]),
                  ),
                for (final j in jobs) _JobCard(job: j),
              ]),
            ),
          );
        },
      ),
    );
  }
}

class _JobCard extends StatelessWidget {
  final Map<String, dynamic> job;
  const _JobCard({required this.job});

  @override
  Widget build(BuildContext context) {
    final mode = _modes[job['mode']] ?? _modes['both']!;
    final online = appState.peers.containsKey(job['peerId']);
    final running = SyncRunner.isRunning('${job['id']}');
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: kCard.withValues(alpha: .72),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: kGlassBorder),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          GradientIcon(mode.$3, size: 30),
          const SizedBox(width: 10),
          Expanded(
            child: Text('${job['shareName']}${(job['remote'] ?? '') != '' ? ' › ${job['remote']}' : ''}',
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
          ),
          Icon(Icons.circle, size: 12, color: online ? kOk : kMuted),
          const SizedBox(width: 4),
          Text('${job['peerName']}', style: TextStyle(color: kMuted, fontSize: 13)),
        ]),
        const SizedBox(height: 6),
        Text('${mode.$1} · ${job['local']}', maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: kMuted, fontSize: 13)),
        const SizedBox(height: 4),
        Text('Última: ${_ago(job['last'] as int?)}${job['result'] != null ? ' · ${job['result']}' : ''}',
            style: TextStyle(color: kMuted, fontSize: 12)),
        const SizedBox(height: 8),
        Row(children: [
          Icon(Icons.schedule_rounded, size: 18, color: kMuted),
          const SizedBox(width: 4),
          Text('Automática', style: TextStyle(color: kMuted, fontSize: 13)),
          Switch(
            value: job['auto'] == true,
            onChanged: (v) {
              job['auto'] = v;
              appState.saveSyncs();
            },
          ),
          const Spacer(),
          IconButton(
            tooltip: 'Quitar',
            icon: Icon(Icons.delete_outline_rounded, color: kDanger),
            onPressed: () => appState.removeSync('${job['id']}'),
          ),
          running
              ? const SizedBox(width: 48, height: 48, child: Padding(padding: EdgeInsets.all(12), child: CircularProgressIndicator()))
              : GradientButton(
                  icon: Icons.sync_rounded,
                  size: 48,
                  iconSize: 26,
                  onTap: online
                      ? () async {
                          final r = await SyncRunner.run(job);
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                              behavior: SnackBarBehavior.floating,
                              content: Text(r, style: TextStyle(color: kText)),
                            ));
                          }
                        }
                      : null,
                ),
        ]),
      ]),
    );
  }
}

/// Crear una sincronización: dispositivo emparejado → su carpeta compartida → carpeta local → sentido.
class _NewSyncPage extends StatefulWidget {
  const _NewSyncPage();
  @override
  State<_NewSyncPage> createState() => _NewSyncPageState();
}

class _NewSyncPageState extends State<_NewSyncPage> {
  String? _peerId;
  List<Map<String, dynamic>>? _shares;
  Map<String, dynamic>? _share;
  final _remote = TextEditingController();
  String? _local;
  String _mode = 'up';
  bool _auto = true;
  bool _loadingShares = false;

  Future<void> _pickPeer(String id) async {
    setState(() {
      _peerId = id;
      _shares = null;
      _share = null;
      _loadingShares = true;
    });
    final s = await client.listShares(appState.peers[id]!);
    if (!mounted) return;
    setState(() {
      _shares = s ?? [];
      _loadingShares = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final peers = appState.peerList.where((p) => appState.isTrusted(p.id) && p.has('browse')).toList();
    final ready = _peerId != null && _share != null && _local != null;
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(title: const Text('Nueva sincronización')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: ListView(padding: const EdgeInsets.all(16), children: [
            Text('1. Dispositivo emparejado', style: TextStyle(color: kMuted, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            if (peers.isEmpty)
              Text('No hay dispositivos emparejados conectados.', style: TextStyle(color: kMuted)),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final p in peers)
                ChoiceChip(
                  selected: _peerId == p.id,
                  label: Text(p.name),
                  avatar: Icon(iconFor(p.type), size: 18),
                  onSelected: (_) => _pickPeer(p.id),
                ),
            ]),
            const SizedBox(height: 18),
            Text('2. Su carpeta compartida', style: TextStyle(color: kMuted, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            if (_loadingShares) const LinearProgressIndicator(),
            if (_shares != null && _shares!.isEmpty)
              Text('Ese dispositivo no comparte carpetas (Configuración → Carpetas compartidas).',
                  style: TextStyle(color: kMuted)),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final sh in _shares ?? <Map<String, dynamic>>[])
                ChoiceChip(
                  selected: _share?['id'] == sh['id'],
                  label: Text('${sh['name']}${sh['write'] == true ? '' : ' 🔒'}'),
                  onSelected: (_) => setState(() => _share = sh),
                ),
            ]),
            if (_share != null) ...[
              const SizedBox(height: 8),
              TextField(
                controller: _remote,
                decoration: const InputDecoration(labelText: 'Subcarpeta dentro (opcional)', hintText: 'Ej: Fotos/2026'),
              ),
            ],
            const SizedBox(height: 18),
            Text('3. Carpeta de este equipo', style: TextStyle(color: kMuted, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              icon: const Icon(Icons.folder_open_rounded),
              label: Text(_local ?? 'Elegir carpeta', overflow: TextOverflow.ellipsis),
              onPressed: () async {
                final d = await FilePicker.getDirectoryPath();
                if (d != null && mounted) setState(() => _local = d);
              },
            ),
            const SizedBox(height: 18),
            Text('4. Sentido', style: TextStyle(color: kMuted, fontWeight: FontWeight.w700)),
            for (final e in _modes.entries)
              RadioListTile<String>(
                value: e.key,
                groupValue: _mode,
                onChanged: (v) => setState(() => _mode = v!),
                secondary: Icon(e.value.$3),
                title: Text(e.value.$1),
                subtitle: Text(e.value.$2, style: TextStyle(color: kMuted)),
              ),
            if (_share != null && _share!['write'] != true && _mode != 'down')
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text('🔒 Esa carpeta es de solo lectura: en el otro equipo tocá el candado para permitir subir.',
                    style: TextStyle(color: const Color(0xFFF59E0B), fontSize: 13)),
              ),
            SwitchListTile(
              value: _auto,
              onChanged: (v) => setState(() => _auto = v),
              title: const Text('Automática (cada 10 minutos)'),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              icon: const Icon(Icons.check_rounded),
              label: const Text('Guardar'),
              onPressed: !ready
                  ? null
                  : () async {
                      final p = appState.peers[_peerId]!;
                      await appState.addSync({
                        'peerId': p.id,
                        'peerName': p.name,
                        'share': _share!['id'],
                        'shareName': _share!['name'],
                        'remote': _remote.text.trim().replaceAll(RegExp(r'^/+|/+$'), ''),
                        'local': _local,
                        'mode': _mode,
                        'auto': _auto,
                      });
                      if (context.mounted) Navigator.pop(context);
                    },
            ),
          ]),
        ),
      ),
    );
  }
}
