import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'clean_scan.dart';
import 'cleaner.dart';
import 'main.dart';
import 'state.dart';
import 'sys_open.dart';
import 'widgets.dart';

/// Limpieza: libera espacio de forma segura y explica qué sirve (y qué no) para la velocidad.
class CleanerPage extends StatefulWidget {
  /// Si se indica, se limpia ESE equipo (emparejado) en lugar de este.
  final Peer? remote;
  const CleanerPage({super.key, this.remote});
  @override
  State<CleanerPage> createState() => _CleanerPageState();
}

class _CleanerPageState extends State<CleanerPage> with WidgetsBindingObserver {
  static const _ch = MethodChannel('wifidrop/net');
  List<CleanCategory>? _cats;
  String _status = 'Buscando…';
  bool _cleaning = false;
  double _progress = 0;
  (int, int)? _disk; // libre, total
  List<String> _startup = [];
  Map<String, dynamic> _android = {};
  List<Map>? _apps; // caché de cada app (Android)
  Cleaner _cleaner = Cleaner();
  String? _token; // búsqueda hecha en el otro equipo
  int _remoteStartup = 0;
  Peer? get _remote => widget.remote;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scan();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // al volver de Ajustes de Android (dar permisos), buscar de nuevo
  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed && Platform.isAndroid && !_cleaning) _scan();
  }

  Future<void> _scan() async {
    setState(() {
      _cats = null;
      _status = _remote == null ? 'Buscando…' : 'Buscando en ${_remote!.name}… (puede tardar un minuto)';
    });
    if (_remote != null) {
      final j = await client.remoteCleanScan(_remote!);
      if (!mounted) return;
      if (j == null || j['_error'] != null) {
        setState(() => _status = '${j?['_error'] ?? 'No respondió'}');
        return;
      }
      _token = '${j['token']}';
      final d = j['disk'] as List?;
      _disk = d == null ? null : ((d[0] as num).toInt(), (d[1] as num).toInt());
      _remoteStartup = (j['startup'] as num?)?.toInt() ?? 0;
      final cats = [for (final c in j['cats'] as List) categoryFromJson(c as Map)];
      for (final c in cats) {
        if (c.review) c.selected = false; // a distancia solo lo seguro
      }
      setState(() => _cats = cats);
      return;
    }
    final scan = await scanThisDevice(status: (s) {
      if (mounted) setState(() => _status = s);
    });
    _cleaner = scan.cleaner;
    _disk = scan.disk;
    _startup = scan.startup;
    _android = scan.android;
    if (Platform.isAndroid && _android['usage'] == true) {
      try {
        _apps = await _ch.invokeMethod<List>('appCaches').then((l) => l?.cast<Map>());
      } catch (_) {}
    }
    if (mounted) setState(() => _cats = scan.cats);
  }

  int get _selectedSize => (_cats ?? []).where((c) => c.selected).fold(0, (a, c) => a + c.size);

  Future<void> _clean() async {
    final cats = _cats!;
    if (cats.any((c) => c.selected && c.review)) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: kCard,
          title: const Text('¿Seguro?'),
          content: const Text('Marcaste categorías para revisar (instaladores o archivos grandes). '
              'Se borran definitivamente, sin pasar por la papelera.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Borrar')),
          ],
        ),
      );
      if (ok != true) return;
    }
    setState(() {
      _cleaning = true;
      _progress = 0;
    });
    final r = CleanResult();
    if (_remote != null) {
      final j = await client.remoteCleanRun(_remote!, _token ?? '', [for (final c in cats) if (c.selected) c.id]);
      if (!mounted) return;
      if (j['_error'] != null) {
        setState(() => _cleaning = false);
        _msg('${j['_error']}');
        return;
      }
      r.freed = (j['freed'] as num).toInt();
      r.deleted = (j['deleted'] as num).toInt();
      r.busy = (j['busy'] as num).toInt();
    } else {
      final res = await _cleaner.clean(cats, onProgress: (v) {
        if (mounted) setState(() => _progress = v);
      });
      r
        ..freed = res.freed
        ..deleted = res.deleted
        ..busy = res.busy;
    }
    if (!mounted) return;
    setState(() => _cleaning = false);
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kCard,
        icon: Icon(Icons.check_circle_rounded, color: kOk, size: 56),
        title: Text('Se liberaron ${fmtSize(r.freed)}'),
        content: Text(r.busy == 0
            ? 'Listo.'
            : '${r.busy} ${r.busy == 1 ? 'archivo estaba' : 'archivos estaban'} en uso y quedaron (es normal: '
                'los están usando programas abiertos).'),
        actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Bien'))],
      ),
    );
    _scan();
  }

  void _msg(String t) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(behavior: SnackBarBehavior.floating, content: Text(t, style: TextStyle(color: kText))));

  @override
  Widget build(BuildContext context) {
    final cats = _cats;
    return Scaffold(
      appBar: AppBar(title: Text(_remote == null ? 'Limpieza' : 'Limpiar ${_remote!.name}'), actions: [
        IconButton(tooltip: 'Buscar de nuevo', onPressed: _cleaning ? null : _scan, icon: const Icon(Icons.refresh_rounded)),
      ]),
      body: cats == null
          ? Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const GradientIcon(Icons.cleaning_services_rounded, size: 72),
                const SizedBox(height: 16),
                const SizedBox(width: 200, child: FatBar(value: null, height: 8)),
                const SizedBox(height: 12),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Text(_status, textAlign: TextAlign.center, style: TextStyle(color: kMuted)),
                ),
              ]),
            )
          : Column(children: [
              Expanded(
                child: ListView(padding: const EdgeInsets.all(14), children: [
                  if (_disk != null) _diskCard(),
                  if (_remote == null && Platform.isAndroid && _android['allFiles'] != true)
                    _permissionCard(
                      Icons.folder_open_rounded,
                      'Buscar en todo el almacenamiento',
                      'Para encontrar miniaturas viejas, instaladores y restos de otras apps, Android pide '
                          '"Acceso a todos los archivos". WiFiDrop solo borra lo que vos marques.',
                      'Dar permiso',
                      () => _ch.invokeMethod('requestAllFiles'),
                    ),
                  for (final c in cats) _catCard(c),
                  if (_remote == null && Platform.isAndroid) _appsCard(),
                  if (_remote == null && Platform.isWindows) _startupCard(),
                  if (_remote != null && _remoteStartup > 0)
                    _box(ListTile(
                      leading: const GradientIcon(Icons.rocket_launch_rounded, size: 28),
                      title: Text('$_remoteStartup programas arrancan con Windows en ${_remote!.name}'),
                      subtitle: Text('Para elegir cuáles, abrí Limpieza en esa PC.', style: TextStyle(color: kMuted)),
                    )),
                  if (_remote == null) _speedTips(),
                ]),
              ),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: _cleaning
                      ? FatBar(value: _remote == null ? _progress : null, height: 14)
                      : SizedBox(
                          width: double.infinity,
                          height: 58,
                          child: FilledButton.icon(
                            onPressed: _selectedSize == 0 && !cats.any((c) => c.selected && c.custom != null)
                                ? null
                                : _clean,
                            icon: const Icon(Icons.cleaning_services_rounded),
                            label: Text('Limpiar ${fmtSize(_selectedSize)}', style: const TextStyle(fontSize: 17)),
                          ),
                        ),
                ),
              ),
            ]),
    );
  }

  Widget _box(Widget child) => Container(
        margin: const EdgeInsets.only(bottom: 10),
        decoration: BoxDecoration(
          color: kCard.withValues(alpha: .82),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: kGlassBorder),
        ),
        child: child,
      );

  Widget _diskCard() {
    final (free, total) = _disk!;
    final used = total == 0 ? 0.0 : (total - free) / total;
    final low = total > 0 && free / total < .12;
    return _box(Padding(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(Icons.storage_rounded, color: low ? kDanger : kAccent),
          const SizedBox(width: 10),
          Expanded(
            child: Text('${fmtSize(free)} libres de ${fmtSize(total)}',
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
          ),
        ]),
        const SizedBox(height: 10),
        FatBar(value: used, height: 12),
        if (low) ...[
          const SizedBox(height: 8),
          Text('Queda poco lugar: por debajo de ~10–15 % libre el equipo se pone lento.',
              style: TextStyle(color: kDanger)),
        ],
      ]),
    ));
  }

  Widget _permissionCard(IconData icon, String title, String text, String button, VoidCallback onTap) => _box(Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            GradientIcon(icon, size: 28),
            const SizedBox(width: 10),
            Expanded(child: Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16))),
          ]),
          const SizedBox(height: 8),
          Text(text, style: TextStyle(color: kMuted)),
          const SizedBox(height: 10),
          FilledButton(onPressed: onTap, child: Text(button)),
        ]),
      ));

  Widget _catCard(CleanCategory c) {
    final empty = c.size == 0 && c.custom == null;
    return _box(Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        tilePadding: const EdgeInsets.fromLTRB(4, 4, 14, 4),
        leading: Checkbox(
          value: c.selected && !empty,
          onChanged: empty || (_remote != null && c.review) ? null : (v) => setState(() => c.selected = v ?? false),
        ),
        title: Text(c.title, style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text(
          empty
              ? 'Nada para limpiar'
              : '${fmtSize(c.size)}${c.count > 1 ? ' · ${c.count} archivos' : ''}${c.review ? ' · revisar' : ''}',
          style: TextStyle(color: empty ? kMuted : (c.review ? const Color(0xFFF59E0B) : kAccent)),
        ),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(c.description, style: TextStyle(color: kMuted)),
          if (_remote != null && c.review) ...[
            const SizedBox(height: 6),
            Text('Para borrar estos hay que revisarlos en ese equipo (a distancia solo se limpia lo seguro).',
                style: TextStyle(color: kMuted, fontStyle: FontStyle.italic)),
          ],
          if (c.note != null) ...[
            const SizedBox(height: 6),
            Text('⚠️ ${c.note}', style: const TextStyle(color: Color(0xFFF59E0B))),
          ],
          if (c.files.isNotEmpty) ...[
            const SizedBox(height: 8),
            for (final (path, size) in c.biggest)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(children: [
                  Expanded(
                    child: Text(path.split(RegExp(r'[\\/]')).last,
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
                  ),
                  Text(fmtSize(size), style: TextStyle(color: kMuted, fontSize: 13)),
                ]),
              ),
            if (c.files.length > 8)
              Text('y ${c.files.length - 8} más…', style: TextStyle(color: kMuted, fontSize: 13)),
          ],
        ],
      ),
    ));
  }

  Widget _appsCard() {
    if (_android['usage'] != true) {
      return _permissionCard(
        Icons.apps_rounded,
        'Caché de otras apps',
        'Android no deja que una app borre la caché de otras. Con "Acceso a uso" te muestro cuáles ocupan más '
            'y con un toque vas a la pantalla de Android para borrarla.',
        'Dar acceso',
        () => _ch.invokeMethod('requestUsage'),
      );
    }
    final apps = _apps ?? const [];
    final total = apps.fold<int>(0, (a, m) => a + (m['cache'] as num).toInt());
    return _box(Padding(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const GradientIcon(Icons.apps_rounded, size: 28),
          const SizedBox(width: 10),
          Expanded(
            child: Text('Caché de otras apps: ${fmtSize(total)}',
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
          ),
        ]),
        const SizedBox(height: 6),
        Text('Tocá una app → "Almacenamiento" → "Borrar caché". No borra tus datos ni cuentas.',
            style: TextStyle(color: kMuted)),
        const SizedBox(height: 6),
        for (final m in apps.take(10))
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text('${m['name']}', maxLines: 1, overflow: TextOverflow.ellipsis),
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              Text(fmtSize((m['cache'] as num).toInt()), style: TextStyle(color: kAccent)),
              const Icon(Icons.chevron_right_rounded),
            ]),
            onTap: () => _ch.invokeMethod('openAppDetails', {'pkg': m['pkg']}),
          ),
        const SizedBox(height: 6),
        OutlinedButton.icon(
          onPressed: () => _ch.invokeMethod('openStorageManager'),
          icon: const Icon(Icons.storage_rounded),
          label: const Text('Abrir "Liberar espacio" de Android'),
        ),
      ]),
    ));
  }

  Widget _startupCard() => _box(Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const GradientIcon(Icons.rocket_launch_rounded, size: 28),
            const SizedBox(width: 10),
            Expanded(
              child: Text('Programas al iniciar Windows: ${_startup.length}',
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
            ),
          ]),
          const SizedBox(height: 6),
          Text('Es lo que más acelera el arranque: desactivá los que no uses al prender la PC '
              '(no se desinstalan, solo no arrancan solos).',
              style: TextStyle(color: kMuted)),
          if (_startup.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(_startup.take(12).join(' · '), style: const TextStyle(fontSize: 13)),
          ],
          const SizedBox(height: 10),
          Wrap(spacing: 10, runSpacing: 8, children: [
            FilledButton.icon(
              onPressed: () async {
                if (!await openStartupApps() && mounted) _msg('No se pudo abrir la lista de inicio de Windows');
              },
              icon: const Icon(Icons.tune_rounded),
              label: const Text('Elegir cuáles arrancan'),
            ),
            OutlinedButton.icon(
              onPressed: () async {
                if (!await openWindows('cleanmgr') && mounted) _msg('No se pudo abrir el Liberador de espacio');
              },
              icon: const Icon(Icons.cleaning_services_rounded),
              label: const Text('Liberador de Windows'),
            ),
          ]),
        ]),
      ));

  Widget _speedTips() => _box(Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const GradientIcon(Icons.speed_rounded, size: 28),
            const SizedBox(width: 10),
            const Expanded(child: Text('¿Qué acelera de verdad?', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16))),
          ]),
          const SizedBox(height: 8),
          Text(
            Platform.isWindows
                ? '• Dejar al menos 10–15 % del disco libre.\n'
                    '• Menos programas al iniciar (botón de arriba).\n'
                    '• Reiniciar de vez en cuando (apagar con "inicio rápido" no limpia la memoria).\n'
                    '• Tener Windows y los controladores actualizados.\n'
                    '• No sirven los "liberadores de RAM": Windows usa la memoria libre como caché a propósito.'
                : '• Dejar al menos 10–15 % del almacenamiento libre.\n'
                    '• Borrar la caché de las apps que más ocupan (lista de arriba), sobre todo redes sociales.\n'
                    '• Reiniciar el celular cada tanto.\n'
                    '• No sirven los "limpiadores de RAM" ni cerrar todas las apps: Android las vuelve a abrir '
                    'y gasta más batería.',
            style: TextStyle(color: kMuted, height: 1.4),
          ),
        ]),
      ));
}
