import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';

import 'emoji_data.dart';
import 'notes.dart';
import 'widgets.dart';

/// Tipo de letra de una nota, con la fuente que hay en cada sistema.
String? noteFont(String f) {
  final win = Platform.isWindows;
  return switch (f) {
    'mano' => win ? 'Segoe Print' : 'cursive',
    'marcador' => win ? 'Comic Sans MS' : 'casual',
    'clasica' => win ? 'Georgia' : 'serif',
    'maquina' => win ? 'Consolas' : 'monospace',
    _ => null,
  };
}

TextStyle noteStyle(Map<String, dynamic> n, {double scale = 1}) => TextStyle(
      color: const Color(0xFF1F2937),
      fontFamily: noteFont('${n['font']}'),
      fontSize: ((n['size'] as num?)?.toDouble() ?? 18) * scale,
      fontWeight: n['bold'] == true ? FontWeight.w800 : FontWeight.w500,
      fontStyle: n['italic'] == true ? FontStyle.italic : FontStyle.normal,
      decoration: n['under'] == true ? TextDecoration.underline : TextDecoration.none,
      height: 1.2,
    );

/// Las notas clavadas sobre la pantalla principal. Donde no hay nota, los toques pasan de largo.
class NotesBoard extends StatefulWidget {
  const NotesBoard({super.key});
  @override
  State<NotesBoard> createState() => _NotesBoardState();
}

class _NotesBoardState extends State<NotesBoard> {
  String? _dragging;
  Offset _drag = Offset.zero; // posición mientras se arrastra (fracciones 0..1)

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: Notes.version,
      builder: (context, _, __) => LayoutBuilder(builder: (context, box) {
        final w = (box.maxWidth * .38).clamp(120.0, 190.0);
        final h = w * 1.05;
        final scale = w / 170;
        return Stack(clipBehavior: Clip.none, children: [
          for (final n in Notes.visible)
            Builder(builder: (context) {
              final id = '${n['id']}';
              final fx = _dragging == id ? _drag.dx : ((n['x'] as num?)?.toDouble() ?? .1);
              final fy = _dragging == id ? _drag.dy : ((n['y'] as num?)?.toDouble() ?? .1);
              return Positioned(
                key: ValueKey(id),
                left: fx.clamp(0.0, 1.0) * max(0.0, box.maxWidth - w),
                top: fy.clamp(0.0, 1.0) * max(0.0, box.maxHeight - h),
                width: w,
                height: h,
                child: GestureDetector(
                  onTap: () => openNoteEditor(context, n),
                  onPanStart: (_) => setState(() {
                    _dragging = id;
                    _drag = Offset(fx, fy);
                  }),
                  onPanUpdate: (d) => setState(() {
                    _drag = Offset(
                      (_drag.dx + d.delta.dx / max(1.0, box.maxWidth - w)).clamp(0.0, 1.0),
                      (_drag.dy + d.delta.dy / max(1.0, box.maxHeight - h)).clamp(0.0, 1.0),
                    );
                  }),
                  onPanEnd: (_) {
                    final p = _drag;
                    setState(() => _dragging = null);
                    Notes.update(id, {'x': p.dx, 'y': p.dy}, toTop: true);
                  },
                  child: AnimatedScale(
                    scale: _dragging == id ? 1.06 : 1,
                    duration: const Duration(milliseconds: 150),
                    child: _StickyNote(n: n, scale: scale, lifted: _dragging == id),
                  ),
                ),
              );
            }),
        ]);
      }),
    );
  }
}

class _StickyNote extends StatelessWidget {
  final Map<String, dynamic> n;
  final double scale;
  final bool lifted;
  const _StickyNote({required this.n, required this.scale, this.lifted = false});

  @override
  Widget build(BuildContext context) {
    final color = Color((n['color'] as num?)?.toInt() ?? Notes.colors.first);
    final replies = (n['replies'] as List? ?? const []).length;
    final text = '${n['text'] ?? ''}';
    return Transform.rotate(
      angle: lifted ? 0 : ((n['rot'] as num?)?.toDouble() ?? 0),
      child: Stack(clipBehavior: Clip.none, children: [
        Positioned.fill(
          child: Container(
            margin: const EdgeInsets.only(top: 8),
            padding: EdgeInsets.fromLTRB(10 * scale, 16 * scale, 10 * scale, 6 * scale),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color.lerp(color, Colors.white, .25)!, color],
              ),
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(3),
                topRight: Radius.circular(3),
                bottomLeft: Radius.circular(3),
                bottomRight: Radius.circular(14),
              ),
              boxShadow: [
                BoxShadow(color: Colors.black.withValues(alpha: lifted ? .5 : .35), blurRadius: lifted ? 18 : 8, offset: Offset(2, lifted ? 10 : 4)),
              ],
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: Text(
                  text.isEmpty ? '…' : text,
                  overflow: TextOverflow.fade,
                  style: noteStyle(n, scale: scale),
                ),
              ),
              Row(children: [
                Expanded(
                  child: Text('— ${n['by'] ?? ''}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: Colors.black54, fontSize: 10.5 * scale, fontStyle: FontStyle.italic)),
                ),
                if (replies > 0) Text('💬 $replies', style: TextStyle(fontSize: 11 * scale, color: Colors.black87)),
              ]),
            ]),
          ),
        ),
        // la chinche que la sostiene
        Positioned(
          top: -6,
          left: 0,
          right: 0,
          child: Center(
            child: Transform.rotate(
              angle: .5,
              child: Icon(Icons.push_pin_rounded,
                  size: 26 * scale,
                  color: const Color(0xFFDC2626),
                  shadows: const [Shadow(color: Colors.black45, blurRadius: 4, offset: Offset(1, 2))]),
            ),
          ),
        ),
      ]),
    );
  }
}

/// Abre el editor de una nota (o de una nueva si [n] es null).
Future<void> openNoteEditor(BuildContext context, Map<String, dynamic>? n, {Offset at = const Offset(.1, .1)}) {
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: kCard,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (_) => _NoteEditor(note: n, at: at),
  );
}

class _NoteEditor extends StatefulWidget {
  final Map<String, dynamic>? note;
  final Offset at;
  const _NoteEditor({this.note, required this.at});
  @override
  State<_NoteEditor> createState() => _NoteEditorState();
}

class _NoteEditorState extends State<_NoteEditor> {
  late final TextEditingController _text = TextEditingController(text: '${widget.note?['text'] ?? ''}');
  final _reply = TextEditingController();
  late Map<String, dynamic> _s = {
    'color': widget.note?['color'] ?? Notes.colors.first,
    'font': widget.note?['font'] ?? 'mano',
    'size': (widget.note?['size'] as num?)?.toDouble() ?? 18.0,
    'bold': widget.note?['bold'] == true,
    'italic': widget.note?['italic'] == true,
    'under': widget.note?['under'] == true,
  };
  bool _emojis = false;
  int _cat = 0;

  @override
  void dispose() {
    _text.dispose();
    _reply.dispose();
    super.dispose();
  }

  void _insert(String e) {
    final v = _text.value;
    final start = v.selection.isValid ? v.selection.start : v.text.length;
    final end = v.selection.isValid ? v.selection.end : v.text.length;
    final t = v.text.replaceRange(start, end, e);
    _text.value = TextEditingValue(text: t, selection: TextSelection.collapsed(offset: start + e.length));
    setState(() {});
  }

  void _save() {
    final t = _text.text.trim();
    final n = widget.note;
    if (n == null) {
      if (t.isNotEmpty) Notes.create(x: widget.at.dx, y: widget.at.dy, fields: {..._s, 'text': t});
    } else {
      Notes.update('${n['id']}', {..._s, 'text': t}, toTop: true);
    }
    Navigator.pop(context);
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('¿Despegar la nota?'),
        content: const Text('Se borra en todos los equipos.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Borrar')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    Notes.delete('${widget.note!['id']}');
    Navigator.pop(context);
  }

  Widget _toggle(String key, IconData icon, String tip) {
    final on = _s[key] == true;
    return IconButton(
      tooltip: tip,
      isSelected: on,
      style: IconButton.styleFrom(backgroundColor: on ? kAccent.withValues(alpha: .3) : null),
      icon: Icon(icon),
      onPressed: () => setState(() => _s[key] = !on),
    );
  }

  @override
  Widget build(BuildContext context) {
    final preview = {..._s, 'text': _text.text};
    final replies = [for (final r in (widget.note?['replies'] as List? ?? const [])) r as Map];
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              const Icon(Icons.push_pin_rounded, color: Color(0xFFDC2626)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(widget.note == null ? 'Nota nueva' : 'Nota de ${widget.note!['by']}',
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
              ),
              if (widget.note != null)
                IconButton(tooltip: 'Borrar', icon: Icon(Icons.delete_outline_rounded, color: kDanger), onPressed: _delete),
            ]),
            if (widget.note != null && '${widget.note!['editedBy']}' != '${widget.note!['by']}')
              Text('Último cambio: ${widget.note!['editedBy']}', style: TextStyle(color: kMuted, fontSize: 12)),
            const SizedBox(height: 10),
            // la nota tal como se va a ver, para escribir encima
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: Color((_s['color'] as num).toInt()), borderRadius: BorderRadius.circular(8)),
              child: TextField(
                controller: _text,
                autofocus: widget.note == null,
                minLines: 3,
                maxLines: 7,
                onChanged: (_) => setState(() {}),
                style: noteStyle(preview),
                cursorColor: Colors.black87,
                decoration: const InputDecoration(
                  border: InputBorder.none,
                  hintText: 'Escribí acá…',
                  hintStyle: TextStyle(color: Colors.black38),
                  filled: false,
                ),
              ),
            ),
            const SizedBox(height: 10),
            // colores
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final c in Notes.colors)
                GestureDetector(
                  onTap: () => setState(() => _s['color'] = c),
                  child: Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: Color(c),
                      shape: BoxShape.circle,
                      border: Border.all(color: _s['color'] == c ? kAccent : Colors.white24, width: _s['color'] == c ? 3 : 1),
                    ),
                  ),
                ),
            ]),
            const SizedBox(height: 10),
            // tipo de letra
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final f in Notes.fonts)
                ChoiceChip(
                  label: Text(Notes.fontNames[f]!, style: TextStyle(fontFamily: noteFont(f))),
                  selected: _s['font'] == f,
                  onSelected: (_) => setState(() => _s['font'] = f),
                ),
            ]),
            Row(children: [
              _toggle('bold', Icons.format_bold_rounded, 'Negrita'),
              _toggle('italic', Icons.format_italic_rounded, 'Cursiva'),
              _toggle('under', Icons.format_underlined_rounded, 'Subrayado'),
              IconButton(
                tooltip: 'Emojis',
                isSelected: _emojis,
                icon: const Text('😀', style: TextStyle(fontSize: 22)),
                onPressed: () => setState(() => _emojis = !_emojis),
              ),
              const Icon(Icons.format_size_rounded, size: 20),
              Expanded(
                child: Slider(
                  min: 12,
                  max: 34,
                  value: (_s['size'] as num).toDouble().clamp(12, 34),
                  onChanged: (v) => setState(() => _s['size'] = v.roundToDouble()),
                ),
              ),
            ]),
            if (_emojis) ...[
              SizedBox(
                height: 40,
                child: ListView(scrollDirection: Axis.horizontal, children: [
                  for (var i = 0; i < emojiCategories.length; i++)
                    TextButton(
                      onPressed: () => setState(() => _cat = i),
                      style: TextButton.styleFrom(backgroundColor: _cat == i ? kAccent.withValues(alpha: .25) : null),
                      child: Text(emojiCategories[i].icon, style: const TextStyle(fontSize: 20)),
                    ),
                ]),
              ),
              SizedBox(
                height: 170,
                child: GridView.count(
                  crossAxisCount: 8,
                  children: [
                    for (final e in emojiCategories[_cat].emojis)
                      InkWell(onTap: () => _insert(e), child: Center(child: Text(e, style: const TextStyle(fontSize: 24)))),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 6),
            FilledButton.icon(
              onPressed: _save,
              icon: const Icon(Icons.push_pin_rounded),
              label: Text(widget.note == null ? 'Clavar la nota' : 'Guardar'),
            ),
            // respuestas
            if (widget.note != null) ...[
              const SizedBox(height: 16),
              Text('Respuestas', style: TextStyle(color: kMuted, fontWeight: FontWeight.w700)),
              for (final r in replies)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text.rich(TextSpan(children: [
                    TextSpan(text: '${r['by']}: ', style: const TextStyle(fontWeight: FontWeight.w800)),
                    TextSpan(text: '${r['text']}'),
                  ])),
                ),
              const SizedBox(height: 6),
              TextField(
                controller: _reply,
                textInputAction: TextInputAction.send,
                decoration: InputDecoration(
                  hintText: 'Responder…',
                  suffixIcon: IconButton(
                    icon: const Icon(Icons.send_rounded),
                    onPressed: () {
                      Notes.reply('${widget.note!['id']}', _reply.text);
                      Navigator.pop(context);
                    },
                  ),
                ),
                onSubmitted: (t) {
                  Notes.reply('${widget.note!['id']}', t);
                  Navigator.pop(context);
                },
              ),
            ],
          ]),
        ),
      ),
    );
  }
}
