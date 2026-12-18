import 'dart:async';

import 'package:flutter/material.dart';

import 'live_room.dart';
import 'widgets.dart';

/// Chat rápido durante un juego en vivo: un botón flotante para escribir (se abre un renglón chico,
/// no el chat entero) y globitos arriba con lo que dicen los demás, que se van solos.
class GameChatFloat extends StatefulWidget {
  const GameChatFloat({super.key});
  @override
  State<GameChatFloat> createState() => _GameChatFloatState();
}

class _GameChatFloatState extends State<GameChatFloat> {
  static Offset? _pos;
  static const _quick = ['👍', '😂', '😮', '👏', '😡', '🙏', '¡Bien jugado!', '¡Dale!', 'Esperá', '¡Uh!'];
  Timer? _tick;
  bool _open = false;
  // desde cuándo está abierta esta partida (para mostrar contra quién se juega mientras se la arma)
  LiveRoom? _seenRoom;
  DateTime _seenAt = DateTime.now();

  @override
  void initState() {
    super.initState();
    // para que los globitos se vayan solos
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && LiveRoom.active.value != null) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  Future<void> _write(LiveRoom room) async {
    final nav = LiveAlerts.navKey.currentState;
    if (nav == null || _open) return;
    _open = true;
    final ctrl = TextEditingController();
    void send(BuildContext sheet, String text) {
      room.say(text);
      Navigator.pop(sheet);
    }

    try {
      // una página transparente propia (no depende de dónde esté parado el botón): anda igual en el celular y en la PC
      await nav.push(PageRouteBuilder<void>(
        opaque: false,
        barrierDismissible: true,
        barrierLabel: 'Cerrar',
        barrierColor: Colors.black26,
        transitionDuration: const Duration(milliseconds: 160),
        transitionsBuilder: (c, a, _, child) => FadeTransition(opacity: a, child: child),
        pageBuilder: (sheet, _, __) => _sheet(sheet, room, ctrl, send),
      ));
    } catch (_) {
    } finally {
      _open = false;
    }
  }

  Widget _sheet(BuildContext sheet, LiveRoom room, TextEditingController ctrl, void Function(BuildContext, String) send) => Material(
        type: MaterialType.transparency,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => Navigator.pop(sheet), // tocar afuera cierra
          child: _sheetBody(sheet, room, ctrl, send),
        ),
      );

  Widget _sheetBody(BuildContext sheet, LiveRoom room, TextEditingController ctrl, void Function(BuildContext, String) send) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(sheet).viewInsets.bottom),
        child: SafeArea(
          child: Align(
            alignment: Alignment.bottomCenter,
            heightFactor: 1,
            child: GestureDetector(
            onTap: () {},
            child: Container(
              constraints: const BoxConstraints(maxWidth: 520),
              margin: const EdgeInsets.all(8),
              padding: const EdgeInsets.fromLTRB(10, 8, 6, 8),
              decoration: BoxDecoration(color: const Color(0xF21E293B), borderRadius: BorderRadius.circular(18), border: Border.all(color: Colors.white24)),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                // lo último que se dijo en la partida
                if (room.says.isNotEmpty)
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 150),
                    child: ListView(reverse: true, shrinkWrap: true, padding: const EdgeInsets.only(bottom: 6), children: [
                      for (final s in room.says.reversed.take(12))
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2, horizontal: 4),
                          child: Text.rich(
                            TextSpan(children: [
                              TextSpan(text: '${s.$1 == room.me ? 'Vos' : room.name(s.$1)}: ', style: TextStyle(fontWeight: FontWeight.w800, color: s.$1 == room.me ? kAccent : Colors.white)),
                              TextSpan(text: s.$2),
                              TextSpan(text: '  ${s.$3.hour.toString().padLeft(2, '0')}:${s.$3.minute.toString().padLeft(2, '0')}', style: const TextStyle(fontSize: 10.5, color: Colors.white38)),
                            ]),
                            style: const TextStyle(fontSize: 13.5, color: Colors.white70),
                          ),
                        ),
                    ]),
                  ),
                // respuestas de un toque
                SizedBox(
                  height: 38,
                  child: ListView(scrollDirection: Axis.horizontal, children: [
                    for (final q in _quick)
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ActionChip(
                          visualDensity: VisualDensity.compact,
                          label: Text(q, style: TextStyle(fontSize: q.length <= 2 ? 18 : 13)),
                          onPressed: () => send(sheet, q),
                        ),
                      ),
                  ]),
                ),
                const SizedBox(height: 6),
                Row(children: [
                  Expanded(
                    child: TextField(
                      controller: ctrl,
                      autofocus: true,
                      maxLength: 200,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (v) => v.trim().isEmpty ? Navigator.pop(sheet) : send(sheet, v),
                      style: const TextStyle(fontSize: 16),
                      decoration: InputDecoration(
                        hintText: 'Mensaje para ${room.others.length == 1 ? room.name(room.others.first) : 'los jugadores'}',
                        counterText: '',
                        isDense: true,
                        filled: true,
                        fillColor: Colors.black26,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => ctrl.text.trim().isEmpty ? Navigator.pop(sheet) : send(sheet, ctrl.text),
                    icon: Icon(Icons.send_rounded, color: kAccent),
                  ),
                ]),
              ]),
            ),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([LiveRoom.active, LiveRoom.said]),
      builder: (context, _) {
        final room = LiveRoom.active.value;
        if (room == null || room.others.isEmpty) return const SizedBox.shrink();
        if (!identical(room, _seenRoom)) {
          _seenRoom = room;
          _seenAt = DateTime.now();
        }
        // los primeros 25 segundos (mientras se elige cómo jugar) se ve abajo contra quién es; después se va sola
        final age = DateTime.now().difference(_seenAt).inMilliseconds;
        final vsAlpha = age < 22000 ? 1.0 : (1 - (age - 22000) / 3000).clamp(0.0, 1.0);
        final mq = MediaQuery.of(context);
        final size = mq.size;
        final pos = _pos ?? Offset(8, size.height * .42 + 58);
        final now = DateTime.now();
        // los últimos tres mensajes, cada uno a la vista unos segundos (más si es largo)
        final fresh = [
          for (final s in room.says)
            if (now.difference(s.$3).inMilliseconds < 5000 + s.$2.length * 60) s
        ];
        final shown = fresh.length > 3 ? fresh.sublist(fresh.length - 3) : fresh;
        return Positioned.fill(
          child: Stack(children: [
            // globitos de lo que se dice (no tapan los toques del juego)
            Positioned(
              top: mq.padding.top + 54,
              left: 12,
              right: 12,
              child: IgnorePointer(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  for (final s in shown)
                    Align(
                      alignment: s.$1 == room.me ? Alignment.centerRight : Alignment.centerLeft,
                      child: Container(
                        constraints: BoxConstraints(maxWidth: size.width * .78 > 420 ? 420 : size.width * .78),
                        margin: const EdgeInsets.only(bottom: 6),
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                        decoration: BoxDecoration(
                          color: s.$1 == room.me ? const Color(0xE60E7490) : const Color(0xF2FFFFFF),
                          borderRadius: BorderRadius.only(
                            topLeft: const Radius.circular(16),
                            topRight: const Radius.circular(16),
                            bottomLeft: Radius.circular(s.$1 == room.me ? 16 : 4),
                            bottomRight: Radius.circular(s.$1 == room.me ? 4 : 16),
                          ),
                          boxShadow: const [BoxShadow(color: Colors.black45, blurRadius: 8, offset: Offset(0, 2))],
                        ),
                        child: Text.rich(
                          TextSpan(children: [
                            if (s.$1 != room.me) TextSpan(text: '${room.name(s.$1)}: ', style: const TextStyle(fontWeight: FontWeight.w800)),
                            TextSpan(text: s.$2),
                          ]),
                          style: TextStyle(color: s.$1 == room.me ? Colors.white : const Color(0xFF111827), fontSize: s.$2.runes.length <= 2 ? 26 : 15, decoration: TextDecoration.none, fontWeight: FontWeight.w500),
                        ),
                      ),
                    ),
                ]),
              ),
            ),
            if (vsAlpha > 0)
              Positioned(
                left: 12,
                right: 12,
                bottom: mq.padding.bottom + 10,
                child: IgnorePointer(
                  child: Opacity(
                    opacity: vsAlpha,
                    child: Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                        decoration: BoxDecoration(color: const Color(0xE61E1B4B), borderRadius: BorderRadius.circular(20), border: Border.all(color: const Color(0xFF818CF8), width: 1.2)),
                        child: Text(
                          '🎮 Jugás contra ${room.others.map(room.name).join(', ')}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w800, decoration: TextDecoration.none),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            // el botón para escribir (se puede arrastrar para que no tape el juego)
            Positioned(
              left: pos.dx.clamp(0, size.width - 56),
              top: pos.dy.clamp(mq.padding.top, size.height - 60),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _write(room),
                onPanUpdate: (d) => setState(() => _pos = (_pos ?? pos) + d.delta),
                child: Container(
                  width: 48,
                  height: 48,
                  decoration: const BoxDecoration(
                    color: Color(0xCC1E293B),
                    shape: BoxShape.circle,
                    boxShadow: [BoxShadow(color: Colors.black54, blurRadius: 8, offset: Offset(0, 3))],
                  ),
                  child: const Icon(Icons.chat_bubble_rounded, color: Colors.white),
                ),
              ),
            ),
          ]),
        );
      },
    );
  }
}
