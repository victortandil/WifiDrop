import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'main.dart';
import 'state.dart';
import 'widgets.dart';

/// Energía de una PC: bloquear, apagar pantalla, suspender, apagar, reiniciar,
/// cerrar sesión, apagar más tarde, volumen y música.
class PowerPage extends StatefulWidget {
  final Peer peer;
  const PowerPage({super.key, required this.peer});

  @override
  State<PowerPage> createState() => _PowerPageState();
}

class _PowerPageState extends State<PowerPage> {
  bool _loading = true, _off = false, _busy = false;
  String? _error;
  DateTime? _at;
  String _kind = '';
  Timer? _timer;

  Peer get p => appState.peers[widget.peer.id] ?? widget.peer;

  @override
  void initState() {
    super.initState();
    _status();
    // el reloj del apagado programado se actualiza solo
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (t.tick % 10 == 0) _status(quiet: true);
      if (mounted && _at != null) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _read(Map<String, dynamic> r) {
    _off = r['off'] == true;
    final at = r['at'];
    _at = at is String ? DateTime.tryParse(at)?.toLocal() : null;
    if (_at != null && _at!.isBefore(DateTime.now())) _at = null;
    _kind = '${r['kind'] ?? ''}';
  }

  Future<void> _status({bool quiet = false}) async {
    final r = await client.power(p, 'status');
    if (!mounted) return;
    setState(() {
      _loading = false;
      _read(r);
      _error = _off ? null : r['_error'] as String?;
      if (quiet && _error != null) _error = null;
    });
  }

  Future<void> _do(String action, {int minutes = 0, String? done}) async {
    if (_busy) return;
    setState(() => _busy = true);
    HapticFeedback.mediumImpact();
    final r = await client.power(p, action, minutes: minutes);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _read(r);
    });
    final err = r['_error'] as String?;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      behavior: SnackBarBehavior.floating,
      backgroundColor: err == null ? null : kDanger,
      content: Text(err ?? done ?? 'Listo'),
    ));
  }

  Future<void> _confirm(String action, String title, String text, {int minutes = 0, String? done}) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(text),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('No')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: action == 'shutdown' ? kDanger : null),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Sí'),
          ),
        ],
      ),
    );
    if (ok == true) await _do(action, minutes: minutes, done: done);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('Energía · ${p.name}')),
      body: AppBackground(
        child: SafeArea(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _off
                  ? _offView()
                  : _error != null
                      ? _errorView()
                      : _controls(),
        ),
      ),
    );
  }

  Widget _offView() => Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Glass(
            padding: const EdgeInsets.all(22),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.lock_person_rounded, size: 64, color: kAccent),
              const SizedBox(height: 12),
              Text('${p.name} no lo permite todavía', textAlign: TextAlign.center, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              Text('En esa PC abrí WiFiDrop → Ajustes → Equipos unidos y activá\n"Permitir apagar y bloquear a distancia".',
                  textAlign: TextAlign.center, style: TextStyle(color: kMuted)),
              const SizedBox(height: 16),
              FilledButton.icon(onPressed: _status, icon: const Icon(Icons.refresh_rounded), label: const Text('Ya lo activé')),
            ]),
          ),
        ),
      );

  Widget _errorView() => Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.wifi_off_rounded, size: 56, color: kDanger),
            const SizedBox(height: 10),
            Text(_error!, textAlign: TextAlign.center, style: const TextStyle(fontSize: 17)),
            const SizedBox(height: 14),
            FilledButton.icon(onPressed: _status, icon: const Icon(Icons.refresh_rounded), label: const Text('Reintentar')),
          ]),
        ),
      );

  Widget _controls() {
    final left = _at?.difference(DateTime.now());
    return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
      if (_at != null && left != null && !left.isNegative)
        Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Glass(
            border: kDanger,
            borderWidth: 2,
            padding: const EdgeInsets.all(16),
            child: Row(children: [
              Icon(_kind == 'restart' ? Icons.restart_alt_rounded : Icons.power_settings_new_rounded, size: 40, color: kDanger),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(_kind == 'restart' ? 'Se reinicia en' : 'Se apaga en', style: TextStyle(color: kMuted)),
                  Text(_fmt(left), style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w900)),
                  Text('a las ${_at!.hour.toString().padLeft(2, '0')}:${_at!.minute.toString().padLeft(2, '0')}', style: TextStyle(color: kMuted)),
                ]),
              ),
              FilledButton.icon(
                style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14)),
                onPressed: _busy ? null : () => _do('cancel', done: 'Apagado cancelado'),
                icon: const Icon(Icons.cancel_rounded),
                label: const Text('Cancelar'),
              ),
            ]),
          ),
        ),
      _section('Ahora'),
      GridView.count(
        crossAxisCount: 3,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 12,
        crossAxisSpacing: 12,
        childAspectRatio: .95,
        children: [
          _big(Icons.lock_rounded, 'Bloquear', kAccent, () => _do('lock', done: 'PC bloqueada')),
          _big(Icons.desktop_access_disabled_rounded, 'Apagar pantalla', const Color(0xFF60A5FA), () => _do('screen_off', done: 'Pantalla apagada (vuelve al mover el mouse)')),
          _big(Icons.bedtime_rounded, 'Suspender', const Color(0xFFA78BFA),
              () => _confirm('sleep', '¿Suspender ${p.name}?', 'Se va a dormir y deja de estar conectada hasta que alguien la despierte.', done: 'Suspendiendo…')),
          _big(Icons.restart_alt_rounded, 'Reiniciar', const Color(0xFFFBBF24),
              () => _confirm('restart', '¿Reiniciar ${p.name}?', 'Va a avisar en la PC y reiniciar en 30 segundos. Lo que no esté guardado se pierde.', done: 'Se reinicia en 30 segundos')),
          _big(Icons.power_settings_new_rounded, 'Apagar', kDanger,
              () => _confirm('shutdown', '¿Apagar ${p.name}?', 'Va a avisar en la PC y apagarse en 30 segundos (se puede cancelar). Lo que no esté guardado se pierde.', done: 'Se apaga en 30 segundos')),
          _big(Icons.logout_rounded, 'Cerrar sesión', const Color(0xFFF472B6),
              () => _confirm('logoff', '¿Cerrar la sesión en ${p.name}?', 'Se cierran todos los programas abiertos. Lo que no esté guardado se pierde.')),
        ],
      ),
      const SizedBox(height: 18),
      _section('Apagar más tarde'),
      Wrap(spacing: 10, runSpacing: 10, children: [
        for (final m in const [15, 30, 60, 120])
          ActionChip(
            avatar: const Icon(Icons.timer_rounded),
            label: Text(m < 60 ? '$m min' : '${m ~/ 60} h', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
            onPressed: _busy
                ? null
                : () => _confirm('shutdown', '¿Apagar ${p.name} en ${m < 60 ? '$m minutos' : '${m ~/ 60} ${m == 60 ? 'hora' : 'horas'}'}?',
                    'Ideal para dejar algo descargando o una película. Se puede cancelar desde acá o desde la PC.',
                    minutes: m, done: 'Listo: se apaga en $m minutos'),
          ),
      ]),
      const SizedBox(height: 18),
      _section('Volumen y música'),
      Glass(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
        child: Column(children: [
          Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
            _round(Icons.volume_down_rounded, () => _do('voldown', done: 'Volumen −')),
            _round(Icons.volume_off_rounded, () => _do('mute', done: 'Silencio (tocá de nuevo para volver)')),
            _round(Icons.volume_up_rounded, () => _do('volup', done: 'Volumen +')),
          ]),
          const SizedBox(height: 10),
          Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
            _round(Icons.skip_previous_rounded, () => _do('prev', done: 'Anterior')),
            _round(Icons.play_arrow_rounded, () => _do('play', done: 'Reproducir / pausa'), big: true),
            _round(Icons.skip_next_rounded, () => _do('next', done: 'Siguiente')),
          ]),
        ]),
      ),
    ]);
  }

  String _fmt(Duration d) {
    final h = d.inHours, m = d.inMinutes % 60, s = d.inSeconds % 60;
    return h > 0 ? '$h h ${m.toString().padLeft(2, '0')} min' : '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  Widget _section(String t) => Padding(
        padding: const EdgeInsets.only(left: 4, bottom: 10),
        child: Text(t.toUpperCase(), style: TextStyle(color: kMuted, fontWeight: FontWeight.w800, letterSpacing: 1.4, fontSize: 12.5)),
      );

  Widget _big(IconData icon, String label, Color color, VoidCallback onTap) => Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(22),
          onTap: _busy ? null : onTap,
          child: Glass(
            padding: const EdgeInsets.all(8),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Container(
                width: 58,
                height: 58,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: color.withValues(alpha: .18),
                  border: Border.all(color: color.withValues(alpha: .6), width: 2),
                ),
                child: Icon(icon, size: 32, color: color),
              ),
              const SizedBox(height: 8),
              FittedBox(fit: BoxFit.scaleDown, child: Text(label, style: const TextStyle(fontWeight: FontWeight.w700))),
            ]),
          ),
        ),
      );

  Widget _round(IconData icon, VoidCallback onTap, {bool big = false}) => IconButton.filledTonal(
        iconSize: big ? 40 : 32,
        style: IconButton.styleFrom(padding: EdgeInsets.all(big ? 18 : 14)),
        onPressed: _busy ? null : onTap,
        icon: Icon(icon),
      );
}
