import 'dart:io';
import 'dart:async';

import 'far_trust.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import 'chat_page.dart';
import 'home_widget.dart';
import 'live_room.dart';
import 'browser_page.dart';
import 'remote_desktop_page.dart';
import 'remote_page.dart';
import 'main.dart';
import 'pending.dart';
import 'remote_link.dart';
import 'state.dart';
import 'widgets.dart';

/// Opciones de tiempo sin actividad para la conexión (minutos; 0 = sin límite).
const farIdleOptions = [(15, '15 min'), (30, '30 min'), (60, '1 hora'), (120, '2 horas'), (240, '4 horas'), (0, 'Sin límite')];

String farLeft(int? s) {
  if (s == null) return 'sin límite';
  final h = s ~/ 3600, m = (s % 3600) ~/ 60, x = s % 60;
  return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:${x.toString().padLeft(2, '0')}' : '$m:${x.toString().padLeft(2, '0')}';
}

/// «Conectar desde lejos»: invitar con código y clave, o unirse a una invitación.
class FarPage extends StatefulWidget {
  final String? code;
  const FarPage({super.key, this.code});
  @override
  State<FarPage> createState() => _FarPageState();
}

class _FarPageState extends State<FarPage> {
  int _idle = 60;
  (String, String)? _invite;
  String _status = '';
  bool _busy = false;
  Completer<void>? _cancel;
  late final _code = TextEditingController(text: widget.code ?? '');
  final _key = TextEditingController();
  String? _joinError;

  @override
  void dispose() {
    _code.dispose();
    _key.dispose();
    super.dispose();
  }

  Future<void> _makeInvite() async {
    setState(() {
      _busy = true;
      _status = 'Creando la invitación…';
    });
    _cancel = Completer<void>();
    final r = await RemoteSessions.invite(
      idleMinutes: _idle,
      cancel: _cancel!.future,
      onStatus: (t) {
        if (mounted) setState(() => _status = t);
      },
    );
    if (!mounted) return;
    setState(() {
      _busy = false;
      _invite = r;
      if (r == null) _status = 'No se pudo crear la invitación. ¿Hay internet?';
    });
  }

  String _shareText((String, String) inv) =>
      'Te invito a mi WiFiDrop 📲\n\nAbrí WiFiDrop → Herramientas → «Conectar desde lejos» → Unirme, y poné:\n\nCódigo: ${inv.$1}\nClave: ${inv.$2}\n\n(La invitación dura 30 minutos.)';

  Future<void> _join() async {
    final code = RemoteSessions.codeFrom(_code.text);
    final key = RemoteSessions.keyFrom(_key.text) ?? RemoteSessions.keyFrom(_code.text);
    if (code == null || key == null) {
      setState(() => _joinError = 'Revisá el código (8 letras y números) y la clave (6 números).');
      return;
    }
    setState(() {
      _busy = true;
      _joinError = null;
    });
    final err = await RemoteSessions.join(code, key, (t) {
      if (mounted) setState(() => _status = t);
    });
    if (!mounted) return;
    setState(() {
      _busy = false;
      _joinError = err;
      _status = err == null ? '✓ ¡Conectados! El otro equipo ya aparece en la pantalla principal.' : '';
    });
  }

  /// Si pegan el mensaje entero en el código, se completan los dos campos.
  void _onCodeChanged(String t) {
    final c = RemoteSessions.codeFrom(t), k = RemoteSessions.keyFrom(t);
    if (c != null && k != null && t.length > 12) {
      _code.text = c;
      _key.text = k;
    }
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      initialIndex: widget.code != null ? 1 : 0,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Conectar desde lejos'),
          bottom: const TabBar(tabs: [Tab(text: 'Invitar'), Tab(text: 'Unirme')]),
        ),
        body: TabBarView(children: [_inviteTab(), _joinTab()]),
      ),
    );
  }

  Widget _sessions() => ValueListenableBuilder<int>(
        valueListenable: RemoteSessions.changed,
        builder: (context, _, __) {
          if (RemoteSessions.active.isEmpty) return const SizedBox.shrink();
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const SizedBox(height: 18),
            Text('CONECTADOS AHORA', style: TextStyle(color: kMuted, fontWeight: FontWeight.w800, letterSpacing: 1.5, fontSize: 12)),
            for (final s in RemoteSessions.active)
              Card(
                child: ListTile(
                  leading: const Icon(Icons.public_rounded),
                  title: Text(s.peerName.isEmpty ? 'Conectando…' : s.peerName),
                  subtitle: Text('Se corta en ${farLeft(s.left)} sin actividad'),
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    if (s.peerId.isNotEmpty && !FarTrust.isTrusted(s.peerId))
                      IconButton(
                        tooltip: 'Recordar este equipo (de confianza)',
                        icon: const Icon(Icons.bookmark_add_rounded),
                        onPressed: () {
                          FarTrust.propose(s);
                          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Le preguntamos a ${s.peerName} si quiere recordarlo…')));
                        },
                      ),
                    IconButton(
                      tooltip: 'Cortar',
                      icon: Icon(Icons.link_off_rounded, color: kDanger),
                      onPressed: () => RemoteSessions.end(s),
                    ),
                  ]),
                  onTap: s.host ? () => farIdleSheet(context, s) : null,
                ),
              ),
          ]);
        },
      );

  /// Equipos de confianza: conectar tocándolos, sin código.
  Widget _trusted() => ValueListenableBuilder<int>(
        valueListenable: FarTrust.changed,
        builder: (context, _, __) {
          if (FarTrust.devices.isEmpty && FarTrust.blocked.isEmpty) return const SizedBox.shrink();
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (FarTrust.devices.isNotEmpty) Text('CONTACTOS QUE ESTÁN LEJOS', style: TextStyle(color: kMuted, fontWeight: FontWeight.w800, letterSpacing: 1.5, fontSize: 12)),
            // en una computadora: los equipos propios (emparejados a mano) entran de lejos sin que nadie acepte
            if (Platform.isWindows && FarTrust.devices.isNotEmpty)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Mis equipos emparejados entran sin preguntar'),
                subtitle: Text(
                    'Para entrar a esta computadora cuando no hay nadie delante. Vale solo para contactos que además emparejaste a mano en la red local. Para los demás, usá «Dejar entrar sin preguntar» en su menú.',
                    style: TextStyle(color: kMuted, fontSize: 12)),
                value: FarTrust.autoPaired,
                onChanged: (v) => FarTrust.setAutoPaired(v),
              ),
            for (final d in FarTrust.sorted)
              Card(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 4, 4),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Row(children: [
                      _face(d['id']!, 40),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(appState.chatName(d['id']!) == 'Dispositivo' ? d['name']! : appState.chatName(d['id']!),
                              maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                          Text(
                              RemoteSessions.of(d['id']!) != null
                                  ? (RemoteSessions.of(d['id']!)!.limited ? 'Conectado solo para llamadas' : 'Conectado')
                                  : (FarTrust.available(d['id']!) ? 'Disponible' : 'No disponible (WiFiDrop cerrado)'),
                              style: TextStyle(color: kMuted, fontSize: 13)),
                        ]),
                      ),
                    ]),
                    Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                    IconButton(tooltip: 'Llamar', icon: const Icon(Icons.call_rounded), onPressed: _busy ? null : () => _ring(d['id']!, false)),
                    IconButton(tooltip: 'Videollamada', icon: const Icon(Icons.videocam_rounded), onPressed: _busy ? null : () => _ring(d['id']!, true)),
                    if (RemoteSessions.of(d['id']!) == null || RemoteSessions.of(d['id']!)!.limited)
                      IconButton(
                        tooltip: 'Conectar para archivos, chat y juegos (el otro tiene que aceptar)',
                        icon: const Icon(Icons.link_rounded),
                        onPressed: _busy
                            ? null
                            : () {
                                final cur = RemoteSessions.of(d['id']!);
                                if (cur != null) {
                                  FarTrust.upgrade(cur);
                                  setState(() => _status = 'Esperando que ${d['name']} acepte…');
                                } else {
                                  _call(d['id']!);
                                }
                              },
                      ),
                    PopupMenuButton<String>(
                      onSelected: (v) async {
                        if (v == 'auto') {
                          if (d['auto'] == '1') {
                            await FarTrust.setAuto(d['id']!, false);
                            return;
                          }
                          final ok = await showDialog<bool>(
                            context: context,
                            builder: (c) => AlertDialog(
                              title: Text('¿Dejar entrar a ${d['name']} sin preguntar?'),
                              content: const Text(
                                  'Va a poder conectarse a ESTE equipo cuando quiera, sin que nadie acepte acá. Si es una computadora, además va a poder ver tus carpetas personales (Escritorio, Documentos, Descargas, Imágenes…) y controlarla con el mouse y el teclado.\n\nUsalo solo con equipos tuyos (por ejemplo, tu teléfono, para entrar a esta computadora cuando no estás).'),
                              actions: [
                                TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
                                FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Sí, es mío')),
                              ],
                            ),
                          );
                          if (ok == true) await FarTrust.setAuto(d['id']!, true);
                          return;
                        }
                        if (v == 'block') {
                          final ok = await showDialog<bool>(
                            context: context,
                            builder: (c) => AlertDialog(
                              title: Text('¿Bloquear a ${d['name']}?'),
                              content: const Text('Se corta la conexión y no va a poder llamarte ni conectarse, ni siquiera con un código nuevo, hasta que lo desbloquees.'),
                              actions: [
                                TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
                                TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Bloquear')),
                              ],
                            ),
                          );
                          if (ok == true) await FarTrust.block(d['id']!, d['name']!);
                          return;
                        }
                        final ok = await showDialog<bool>(
                          context: context,
                          builder: (c) => AlertDialog(
                            title: Text('¿Olvidar a ${d['name']}?'),
                            content: const Text('No va a poder volver a conectarse sin un código nuevo.'),
                            actions: [
                              TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
                              TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Olvidar')),
                            ],
                          ),
                        );
                        if (ok == true) await FarTrust.forget(d['id']!);
                      },
                      itemBuilder: (c) => [
                        PopupMenuItem(value: 'auto', child: Text(d['auto'] == '1' ? '✅ Entra sin preguntar (quitar)' : 'Dejar entrar sin preguntar')),
                        const PopupMenuItem(value: 'forget', child: Text('Olvidar')),
                        const PopupMenuItem(value: 'block', child: Text('Bloquear')),
                      ],
                    ),
                    ]),
                  ]),
                ),
              ),
            if (FarTrust.blocked.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text('BLOQUEADOS', style: TextStyle(color: kMuted, fontWeight: FontWeight.w800, letterSpacing: 1.5, fontSize: 12)),
              for (final e in FarTrust.blocked.entries)
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.block_rounded),
                  title: Text(e.value),
                  trailing: TextButton(onPressed: () => FarTrust.unblock(e.key), child: const Text('Desbloquear')),
                ),
            ],
            const SizedBox(height: 18),
          ]);
        },
      );

  Future<void> _ring(String id, bool video) async {
    setState(() {
      _busy = true;
      _status = '';
    });
    final err = await FarTrust.ring(context, id, video: video, onStatus: (t) {
      if (mounted) setState(() => _status = t);
    });
    if (!mounted) return;
    setState(() {
      _busy = false;
      _status = err ?? '';
    });
  }

  Future<void> _call(String id) async {
    setState(() {
      _busy = true;
      _status = '';
    });
    final err = await FarTrust.call(id, (t) {
      if (mounted) setState(() => _status = t);
    });
    if (!mounted) return;
    setState(() {
      _busy = false;
      _status = err ?? '✓ ¡Conectados!';
    });
  }

  Widget _inviteTab() {
    final inv = _invite;
    return ListView(padding: const EdgeInsets.all(18), children: [
      _trusted(),
      Text('Invitá a alguien que esté en otro lugar (otra casa, otra ciudad). Le aparecés como un equipo más: pueden mandarse archivos, chatear, usar las notas y jugar.',
          style: TextStyle(color: kMuted)),
      const SizedBox(height: 16),
      if (inv == null) ...[
        Text('Se corta sola si no hay actividad durante:', style: const TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final (m, label) in farIdleOptions)
            ChoiceChip(label: Text(label), selected: _idle == m, onSelected: _busy ? null : (_) => setState(() => _idle = m)),
        ]),
        const SizedBox(height: 18),
        FilledButton.icon(
          onPressed: _busy ? null : _makeInvite,
          icon: const Icon(Icons.person_add_alt_1_rounded),
          label: const Text('Crear invitación'),
        ),
      ] else ...[
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(color: kCard.withValues(alpha: .85), borderRadius: BorderRadius.circular(20)),
          child: Column(children: [
            Text('Código', style: TextStyle(color: kMuted)),
            SelectableText(inv.$1, style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w900, letterSpacing: 4)),
            const SizedBox(height: 8),
            Text('Clave', style: TextStyle(color: kMuted)),
            SelectableText(inv.$2, style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800, letterSpacing: 6)),
          ]),
        ),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
            child: FilledButton.icon(
              onPressed: () => launchUrl(Uri.parse('https://wa.me/?text=${Uri.encodeComponent(_shareText(inv))}'), mode: LaunchMode.externalApplication),
              icon: const Icon(Icons.chat_rounded),
              label: const Text('Mandar por WhatsApp'),
            ),
          ),
          const SizedBox(width: 10),
          OutlinedButton.icon(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: _shareText(inv)));
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Copiado')));
            },
            icon: const Icon(Icons.copy_rounded),
            label: const Text('Copiar'),
          ),
        ]),
        const SizedBox(height: 10),
        TextButton(
          onPressed: () {
            _cancel?.complete();
            setState(() {
              _invite = null;
              _status = '';
            });
          },
          child: const Text('Cancelar invitación'),
        ),
      ],
      if (_status.isNotEmpty && _invite != null || _busy) ...[
        const SizedBox(height: 10),
        Row(children: [
          if (_busy || _status.startsWith('Esperando') || _status.contains('conectando')) const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
          const SizedBox(width: 10),
          Expanded(child: Text(_status)),
        ]),
      ] else if (_status.isNotEmpty)
        Padding(padding: const EdgeInsets.only(top: 10), child: Text(_status)),
      _sessions(),
    ]);
  }

  Widget _joinTab() {
    return ListView(padding: const EdgeInsets.all(18), children: [
      Text('Poné el código y la clave que te pasaron (o pegá el mensaje entero).', style: TextStyle(color: kMuted)),
      const SizedBox(height: 14),
      TextField(
        controller: _code,
        textCapitalization: TextCapitalization.characters,
        onChanged: _onCodeChanged,
        decoration: const InputDecoration(labelText: 'Código', hintText: 'ABCD-EFGH', prefixIcon: Icon(Icons.vpn_key_rounded)),
      ),
      const SizedBox(height: 10),
      TextField(
        controller: _key,
        keyboardType: TextInputType.number,
        decoration: const InputDecoration(labelText: 'Clave', hintText: '6 números', prefixIcon: Icon(Icons.password_rounded)),
      ),
      const SizedBox(height: 16),
      FilledButton.icon(
        onPressed: _busy ? null : _join,
        icon: _busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.link_rounded),
        label: Text(_busy ? 'Conectando…' : 'Unirme'),
      ),
      if (_busy && _status.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 10), child: Text(_status, style: TextStyle(color: kMuted))),
      if (_joinError != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_joinError!, style: TextStyle(color: kDanger))),
      if (!_busy && _joinError == null && _status.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_status, style: TextStyle(color: kOk))),
      _sessions(),
    ]);
  }
}

/// El que invitó cambia el tiempo sin actividad o corta.
Future<void> farIdleSheet(BuildContext context, RemoteSession s) => showModalBottomSheet(
      context: context,
      backgroundColor: kCard,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Conexión con ${s.peerName}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            const SizedBox(height: 6),
            Text('Se corta sola si no hay actividad durante:', style: TextStyle(color: kMuted)),
            const SizedBox(height: 10),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final (m, label) in farIdleOptions)
                ChoiceChip(
                  label: Text(label),
                  selected: s.idleMinutes == m,
                  onSelected: (_) {
                    RemoteSessions.setIdle(s, m);
                    Navigator.pop(ctx);
                  },
                ),
            ]),
            const SizedBox(height: 14),
            OutlinedButton.icon(
              onPressed: () {
                RemoteSessions.end(s);
                Navigator.pop(ctx);
              },
              icon: Icon(Icons.link_off_rounded, color: kDanger),
              label: Text('Cortar la conexión', style: TextStyle(color: kDanger)),
            ),
          ]),
        ),
      ),
    );

/// El reloj debajo de un equipo conectado desde lejos (en los dos equipos).
class FarTimer extends StatelessWidget {
  final String peerId;
  const FarTimer({super.key, required this.peerId});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: RemoteSessions.changed,
      builder: (context, _, __) {
        final s = RemoteSessions.of(peerId);
        if (s == null) return const SizedBox.shrink();
        final low = s.left != null && s.left! < 120;
        return GestureDetector(
          onTap: s.host ? () => farIdleSheet(context, s) : null,
          child: Container(
            margin: const EdgeInsets.only(top: 4),
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
            decoration: BoxDecoration(
              color: (low ? kDanger : kAccent).withValues(alpha: .22),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: (low ? kDanger : kAccent).withValues(alpha: .6)),
            ),
            child: Text('🌐 ${farLeft(s.left)}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: kText, fontFeatures: const [FontFeature.tabularFigures()])),
          ),
        );
      },
    );
  }
}


/// En la pantalla principal: los equipos de confianza de otro lugar que no están conectados.
/// Tocar uno lo llama (el otro tiene que aceptar).
class FarBar extends StatelessWidget {
  /// Qué hacer al tocar un equipo conocido de la red local que ahora no está (sus envíos pendientes).
  final void Function(Peer p)? onOffline;
  /// Qué hacer al tocar un equipo conectado por la red local (su menú de acciones).
  final void Function(Peer p)? onPeer;
  const FarBar({super.key, this.onOffline, this.onPeer});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([FarTrust.changed, RemoteSessions.changed, appState]),
      builder: (context, _) => Builder(
        builder: (context) {
          // el que está en esta misma red ya aparece arriba como un equipo más (y es lo más rápido): acá no se repite
          bool here(String id) {
            final p = appState.peers[id];
            return p != null && p.ip != '127.0.0.1';
          }

          final list = [
            for (final d in FarTrust.sorted)
              if (!here(d['id']!) && (RemoteSessions.of(d['id']!) == null || RemoteSessions.of(d['id']!)!.limited)) d
          ];
          // una sola lista de contactos: los de lejos y los equipos conocidos de la red que ahora no están
          final others = Pending.offline.where((p) => !FarTrust.isTrusted(p.id)).toList();
          final hereN = appState.peerList.where((p) => p.ip != '127.0.0.1' && !p.web).length;
          if (list.isEmpty && others.isEmpty) return const SizedBox.shrink();
          final on = list.where((d) => RemoteSessions.of(d['id']!) != null || FarTrust.available(d['id']!)).length;
          final waiting = Pending.offline.where((p) => Pending.forPeer(p.id).isNotEmpty).length;
          return ActionChip(
            avatar: Icon(Icons.people_alt_rounded, size: 18, color: on > 0 ? kOk : kMuted),
            label: Text('Contactos · ${list.length + others.length + hereN}'
                '${on > 0 ? '  ($on disponible${on > 1 ? 's' : ''})' : ''}${waiting > 0 ? '  · $waiting con envíos en espera' : ''}'),
            onPressed: () => showFarList(context, onOffline: onOffline, onPeer: onPeer),
          );
        },
      ),
    );
  }
}


/// La cara de un contacto lejano: su foto (o su ícono) con el puntito de conectado / disponible.
Widget _face(String id, double size, {bool on = false}) {
  on = on || RemoteSessions.of(id) != null;
  return SizedBox(
    width: size,
    height: size,
    child: Stack(children: [
      Avatar(id: id, type: appState.chatType(id) ?? DeviceType.phone, size: size),
      Positioned(
        right: 0,
        bottom: 0,
        child: Container(
          width: size * .32,
          height: size * .32,
          decoration: BoxDecoration(
            color: on || FarTrust.available(id) ? kOk : kMuted,
            shape: BoxShape.circle,
            border: Border.all(color: kCard, width: 1.5),
          ),
        ),
      ),
    ]),
  );
}



String agoText(int ms) {
  if (ms <= 0) return '';
  final d = DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(ms));
  if (d.inMinutes < 2) return 'recién';
  if (d.inMinutes < 60) return 'hace ${d.inMinutes} min';
  if (d.inHours < 24) return 'hace ${d.inHours} h';
  return 'hace ${d.inDays} día${d.inDays > 1 ? 's' : ''}';
}

/// La lista desplegable de contactos que están lejos: primero los conectados y disponibles, después por recientes.
void showFarList(BuildContext context, {void Function(Peer p)? onOffline, void Function(Peer p)? onPeer}) {
  var query = '', sort = 'estado';
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (sheet) => SafeArea(
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(sheet).viewInsets.bottom),
        child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(sheet).size.height * .78),
        child: StatefulBuilder(
          builder: (c0, setS) => ListenableBuilder(
          listenable: Listenable.merge([FarTrust.changed, RemoteSessions.changed, appState]),
          builder: (c, _) {
            // conectados por la red local
            final here = [
              for (final p in appState.peerList)
                if (p.ip != '127.0.0.1' && !p.web) p
            ];
            final list = [
              for (final d in FarTrust.sorted)
                if (!(appState.peers[d['id']!] != null && appState.peers[d['id']!]!.ip != '127.0.0.1')) d
            ];
            // los equipos conocidos de la red local que ahora no están (y no son contactos de lejos: esos ya están arriba)
            final others = Pending.offline.where((p) => !FarTrust.isTrusted(p.id)).toList();
            // todas las filas juntas: (nombre, orden por estado, última vez, fila)
            final rows = <(String, int, int, Widget)>[];
            final nowMs = DateTime.now().millisecondsSinceEpoch;
            for (final p in here) {
              final name = appState.chatName(p.id) == 'Dispositivo' ? p.name : appState.chatName(p.id);
              rows.add((
                name,
                0,
                nowMs,
                ListTile(
                  leading: _face(p.id, 40, on: true),
                  title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text('Conectado · en esta red', style: TextStyle(color: kOk, fontSize: 12.5)),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: onPeer == null
                      ? null
                      : () {
                          Navigator.pop(sheet);
                          onPeer(p);
                        },
                ),
              ));
            }
            for (final d in list) {
                      final id = d['id']!, name = appState.chatName(id) == 'Dispositivo' ? d['name']! : appState.chatName(id);
                      final s = RemoteSessions.of(id);
                      final av = s != null || FarTrust.available(id);
                      final status = s != null
                          ? (s.limited ? 'Conectado solo para llamadas' : 'Conectado')
                          : (av ? 'Disponible' : 'No está conectado${agoText(int.tryParse(d['last'] ?? '') ?? 0).isEmpty ? '' : ' · última vez ${agoText(int.tryParse(d['last'] ?? '') ?? 0)}'}') +
                              (Pending.forPeer(id).isEmpty ? '' : ' · ${Pending.forPeer(id).length} en espera');
                      void act(String pick) {
                        Navigator.pop(sheet);
                        farAction(context, id, name, pick);
                      }

                      rows.add((name, s != null ? 0 : (av ? 1 : 3), int.tryParse(d['last'] ?? '') ?? 0, ListTile(
                        leading: _face(id, 40),
                        title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                        subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                          Text(status, style: TextStyle(color: av ? kOk : kMuted, fontSize: 12.5)),
                          // por qué no se lo ve como equipo de esta red (si se intentó)
                          if (av && FarTrust.lanNote[id] != null && FarTrust.lanNote[id]!.contains('respondió')) Text(FarTrust.lanNote[id]!, style: TextStyle(color: kMuted, fontSize: 10.5)),
                        ]),
                        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                                IconButton(visualDensity: VisualDensity.compact, tooltip: 'Mensaje', icon: const Icon(Icons.chat_rounded), onPressed: () => act('chat')),
                                if (av) IconButton(visualDensity: VisualDensity.compact, tooltip: 'Llamar', icon: const Icon(Icons.call_rounded), onPressed: () => act('voz')),
                                if (av) IconButton(visualDensity: VisualDensity.compact, tooltip: 'Videollamada', icon: const Icon(Icons.videocam_rounded), onPressed: () => act('video')),
                                // lo demás, en un menú (no entran tantos botones en la fila)
                                if (av)
                                  PopupMenuButton<String>(
                                    tooltip: 'Más',
                                    padding: EdgeInsets.zero,
                                    icon: const Icon(Icons.more_vert_rounded),
                                    onSelected: act,
                                    itemBuilder: (_) => [
                                      const PopupMenuItem(value: 'files', child: ListTile(dense: true, contentPadding: EdgeInsets.zero, leading: Icon(Icons.folder_open_rounded), title: Text('Ver sus archivos'))),
                                      if (d['type'] == null || parseType(d['type']) == DeviceType.desktop)
                                        const PopupMenuItem(value: 'control', child: ListTile(dense: true, contentPadding: EdgeInsets.zero, leading: Icon(Icons.mouse_rounded), title: Text('Controlar'))),
                                      if (s == null || s.limited)
                                        const PopupMenuItem(value: 'link', child: ListTile(dense: true, contentPadding: EdgeInsets.zero, leading: Icon(Icons.link_rounded), title: Text('Conectar del todo'))),
                                    ],
                                  ),
                              ]),
                      )));
            }
            for (final p in others) {
              rows.add((
                appState.chatName(p.id) == 'Dispositivo' ? p.name : appState.chatName(p.id),
                4,
                Pending.lastSeen(p.id),
ListTile(
                      leading: Avatar(id: p.id, type: p.type, size: 40),
                      title: Text(appState.chatName(p.id) == 'Dispositivo' ? p.name : appState.chatName(p.id), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                      subtitle: Text(
                          [
                            'No está conectado',
                            if (agoText(Pending.lastSeen(p.id)).isNotEmpty) 'última vez ${agoText(Pending.lastSeen(p.id))}',
                            if (Pending.forPeer(p.id).isNotEmpty) '${Pending.forPeer(p.id).length} en espera',
                          ].join(' · '),
                          style: TextStyle(color: kMuted, fontSize: 12.5)),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: onOffline == null
                          ? null
                          : () {
                              Navigator.pop(sheet);
                              onOffline(p);
                            },
                    ),
              ));
            }
            // buscar y ordenar
            final q = query.trim().toLowerCase();
            final shown = [
              for (final r in rows)
                if (q.isEmpty || r.$1.toLowerCase().contains(q)) r
            ];
            shown.sort((x, y) => switch (sort) {
                  'nombre' => x.$1.toLowerCase().compareTo(y.$1.toLowerCase()),
                  'recientes' => y.$3.compareTo(x.$3),
                  _ => x.$2 != y.$2 ? x.$2.compareTo(y.$2) : y.$3.compareTo(x.$3),
                });
            return Column(mainAxisSize: MainAxisSize.min, children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 8, 4),
                child: Row(children: [
                  Expanded(child: Text('👥 Contactos · ${rows.length}', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800))),
                  TextButton(
                    onPressed: () {
                      Navigator.pop(sheet);
                      Navigator.of(context).push(MaterialPageRoute(builder: (_) => const FarPage()));
                    },
                    child: const Text('Invitar / más'),
                  ),
                ]),
              ),
              if (rows.length > 4)
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 4),
                  child: Column(children: [
                    TextField(
                      onChanged: (v) => setS(() => query = v),
                      decoration: InputDecoration(
                        isDense: true,
                        prefixIcon: const Icon(Icons.search_rounded, size: 20),
                        hintText: 'Buscar por nombre',
                        filled: true,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(children: [
                      Text('Ordenar: ', style: TextStyle(color: kMuted, fontSize: 12.5)),
                      for (final e in const {'estado': 'Conectados', 'nombre': 'Nombre', 'recientes': 'Recientes'}.entries)
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ChoiceChip(visualDensity: VisualDensity.compact, label: Text(e.value), selected: sort == e.key, onSelected: (_) => setS(() => sort = e.key)),
                        ),
                    ]),
                  ]),
                ),
              Flexible(
                child: ListView(shrinkWrap: true, children: [
                  if (rows.isEmpty) const Padding(padding: EdgeInsets.all(20), child: Text('No hay contactos.', textAlign: TextAlign.center)),
                  if (rows.isNotEmpty && shown.isEmpty) const Padding(padding: EdgeInsets.all(20), child: Text('Nadie con ese nombre.', textAlign: TextAlign.center)),
                  for (final r in shown) r.$4,
                  const SizedBox(height: 8),
                ]),
              ),
            ]);
          },
        ),
        ),
      ),
      ),
    ),
  );
}

/// Llamar, videollamar o conectar con un contacto lejano (avisando abajo cómo va).
Future<void> farAction(BuildContext context, String id, String name, String pick) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  void say(String t) {
    if (t.isEmpty) return;
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(t)));
  }

  if (pick == 'chat') {
    // para escribirse hace falta la conexión completa: se arma (el otro la acepta) y se abre el chat
    final cur = RemoteSessions.of(id);
    if (cur == null && !FarTrust.available(id) && appState.peers[id] == null) {
      // no está: el mensaje queda en espera y se le entrega solo cuando abra WiFiDrop
      final ctrl = TextEditingController();
      final text = await showDialog<String>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text('Mensaje para $name'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            Text('Ahora no está conectado. Queda en espera y le llega cuando abra WiFiDrop (tiene que aceptar la conexión).', style: TextStyle(color: kMuted, fontSize: 13)),
            const SizedBox(height: 10),
            TextField(controller: ctrl, autofocus: true, minLines: 1, maxLines: 5, textCapitalization: TextCapitalization.sentences, decoration: const InputDecoration(hintText: 'Escribí el mensaje')),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(c, ctrl.text), child: const Text('Dejar en espera')),
          ],
        ),
      );
      if (text == null || text.trim().isEmpty) return;
      final d = FarTrust.devices.where((x) => x['id'] == id).firstOrNull;
      // queda a la vista en el chat desde ya, con el relojito, hasta que se entregue
      if (appState.peers[id] == null) appState.chatPeers[id] ??= {'name': name, 'type': parseType(d?['type']).name};
      final m = appState.addOutgoing(id, text.trim());
      Pending.addText(Peer(id: id, name: name, type: parseType(d?['type'])), text.trim(), mid: m.id);
      say('⏳ En espera: le llega a $name cuando aparezca');
      return;
    }
    if (cur == null) {
      say('Conectando con $name para escribirle…');
      final err = await FarTrust.call(id, say);
      if (err != null) {
        say(err);
        return;
      }
    } else if (cur.limited) {
      if ((await FarTrust.ensureFull([id])).isNotEmpty) {
        say('$name no aceptó la conexión.');
        return;
      }
    }
    // esperar a que se presente (unos segundos)
    for (var i = 0; i < 30 && appState.peers[id] == null; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 400));
    }
    if (appState.peers[id] == null) {
      say('No se pudo conectar con $name.');
      return;
    }
    messenger?.hideCurrentSnackBar();
    LiveAlerts.navKey.currentState?.push(MaterialPageRoute(builder: (_) => ChatPage(peerId: id, onAttach: (pid) async => await HomeWidget.pickFor?.call(pid))));
    return;
  }
  if (pick == 'files' || pick == 'control') {
    // conectar del todo (un equipo propio entra sin que nadie acepte) y abrir directo lo pedido
    final cur = RemoteSessions.of(id);
    if (cur == null && appState.peers[id] == null) {
      say('Conectando con $name…');
      final err = await FarTrust.call(id, say);
      if (err != null) {
        say(err);
        return;
      }
    } else if (cur != null && cur.limited) {
      if ((await FarTrust.ensureFull([id])).isNotEmpty) {
        say('$name no dio la conexión completa. En ese equipo: Contactos → Invitar / más → tu menú → «Dejar entrar sin preguntar».');
        return;
      }
    }
    for (var i = 0; i < 30 && appState.peers[id] == null; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 400));
    }
    final peer = appState.peers[id];
    if (peer == null) {
      say('No se pudo conectar con $name.');
      return;
    }
    messenger?.hideCurrentSnackBar();
    final nav = LiveAlerts.navKey.currentState;
    if (pick == 'files') {
      if (!peer.has('browse')) {
        say('$name no tiene carpetas para ver (versión vieja).');
        return;
      }
      nav?.push(MaterialPageRoute(builder: (_) => RemoteBrowserPage(peer: peer)));
    } else {
      if (peer.type != DeviceType.desktop || !peer.has('remote')) {
        say('Solo se pueden controlar computadoras.');
        return;
      }
      nav?.push(MaterialPageRoute(builder: (_) => Platform.isWindows ? RemoteDesktopPage(peer: peer) : RemotePage(peer: peer)));
    }
    return;
  }
  if (pick == 'link') {
    final cur = RemoteSessions.of(id);
    if (cur != null) {
      await FarTrust.upgrade(cur);
      say('Esperando que $name acepte…');
    } else {
      say('Conectando con $name…');
      say(await FarTrust.call(id, say) ?? '✓ ¡Conectados con $name! Ya aparece arriba, en el círculo: tocalo para ver sus archivos, controlarlo o mandarle cosas.');
    }
    return;
  }
  say('Llamando a $name…');
  if (!context.mounted) return;
  final err = await FarTrust.ring(context, id, video: pick == 'video', onStatus: (_) {});
  if (err != null) say(err);
}
