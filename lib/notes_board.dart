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

/// "hoy 21:00", "mañana 9:00" o "16/12 9:00".
String noteWhen(int ms, {bool short = false}) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  final now = DateTime.now();
  final day = DateTime(d.year, d.month, d.day).difference(DateTime(now.year, now.month, now.day)).inDays;
  final hm = '${d.hour}:${d.minute.toString().padLeft(2, '0')}';
  if (day == 0) return short ? hm : 'hoy $hm';
  if (day == 1) return short ? 'mañ. $hm' : 'mañana $hm';
  return '${d.day}/${d.month}${short ? '' : ' $hm'}';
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

/// Marca algo de la pantalla principal (un dispositivo, un botón) que las notas no deben tapar.
class NoteObstacle extends StatefulWidget {
  final Widget child;
  const NoteObstacle({super.key, required this.child});
  @override
  State<NoteObstacle> createState() => _NoteObstacleState();
}

class _NoteObstacleState extends State<NoteObstacle> {
  @override
  Widget build(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback((_) => _report());
    return NotificationListener<SizeChangedLayoutNotification>(
      onNotification: (_) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _report());
        return false;
      },
      child: SizeChangedLayoutNotifier(child: widget.child),
    );
  }

  void _report() {
    if (!mounted) return;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize || !box.attached) return;
    final r = box.localToGlobal(Offset.zero) & box.size;
    if (NoteSpots.obstacles[this] != r) {
      NoteSpots.obstacles[this] = r;
      NoteSpots.changed.value++;
    }
  }

  @override
  void dispose() {
    if (NoteSpots.obstacles.remove(this) != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => NoteSpots.changed.value++);
    }
    super.dispose();
  }
}

/// Dónde poner las notas para que no tapen los dispositivos.
class NoteSpots {
  /// Lo que no hay que tapar, en coordenadas de pantalla.
  static final Map<Object, Rect> obstacles = {};
  static final ValueNotifier<int> changed = ValueNotifier(0);
  // lo último que se vio del tablero (para ubicar notas nuevas)
  static Offset origin = Offset.zero;
  static Size board = Size.zero, note = const Size(150, 158);
  static List<Rect> placed = [];

  /// Lo que no hay que tapar, en coordenadas del tablero y con un poco de margen.
  static List<Rect> localObstacles() => [for (final r in obstacles.values) r.shift(-origin).inflate(6)];

  static bool _hits(Rect r, List<Rect> rs) => rs.any((o) => o.overlaps(r));

  /// La ubicación libre más cercana a [want] (esquina superior izquierda, en píxeles del tablero).
  /// Primero evita los dispositivos y las otras notas; si no hay lugar, al menos los dispositivos.
  static Offset free(Offset want, List<Rect> obs, List<Rect> notes, {Size? size}) => freeOk(want, obs, notes, size: size).$1;

  /// Igual que [free], y además dice si encontró un lugar que no tapa nada.
  static (Offset, bool) freeOk(Offset want, List<Rect> obs, List<Rect> notes, {Size? size}) {
    final w = (size ?? note).width, h = (size ?? note).height;
    final maxX = max(0.0, board.width - w), maxY = max(0.0, board.height - h);
    Rect at(Offset o) => Rect.fromLTWH(o.dx, o.dy, w, h);
    final start = Offset(want.dx.clamp(0.0, maxX), want.dy.clamp(0.0, maxY));
    if (!_hits(at(start), obs)) return (start, true);
    final cands = <Offset>[
      for (var y = 0.0; y <= maxY; y += 12)
        for (var x = 0.0; x <= maxX; x += 12) Offset(x, y),
      Offset(maxX, maxY),
    ]..sort((a, b) => (a - start).distanceSquared.compareTo((b - start).distanceSquared));
    for (final c in cands) {
      if (!_hits(at(c), obs) && !_hits(at(c).deflate(10), notes)) return (c, true);
    }
    // no hay hueco sin pisar otra nota: la que menos pise (así se ven las dos, escalonadas)
    Offset? best;
    var bestArea = double.infinity;
    for (final c in cands) {
      final r = at(c);
      if (_hits(r, obs)) continue;
      var area = 0.0;
      for (final o in notes) {
        final i = r.intersect(o);
        if (i.width > 0 && i.height > 0) area += i.width * i.height;
      }
      if (area < bestArea) {
        bestArea = area;
        best = c;
      }
    }
    if (best != null) return (best, true);
    return (start, false); // la pantalla está llena: queda donde la pusieron
  }

  /// Fracciones (0..1) para una nota nueva: el primer hueco libre empezando arriba a la izquierda.
  static Offset suggest() {
    if (board.isEmpty) return const Offset(.1, .1);
    final maxX = max(1.0, board.width - note.width), maxY = max(1.0, board.height - note.height);
    final p = free(Offset.zero, localObstacles(), placed);
    return Offset((p.dx / maxX).clamp(0.0, 1.0), (p.dy / maxY).clamp(0.0, 1.0));
  }
}

/// Las notas clavadas sobre la pantalla principal. Donde no hay nota, los toques pasan de largo.
class NotesBoard extends StatefulWidget {
  const NotesBoard({super.key});
  @override
  State<NotesBoard> createState() => _NotesBoardState();
}

class _NotesBoardState extends State<NotesBoard> {
  final _key = GlobalKey();
  double _lastW = 0;
  String? _dragging;
  Offset _drag = Offset.zero; // posición mientras se arrastra (fracciones 0..1)

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: NoteSpots.changed,
      builder: (context, _, __) => ValueListenableBuilder<int>(
      valueListenable: Notes.version,
      builder: (context, _, __) => LayoutBuilder(builder: (context, box) {
        final full = (box.maxWidth * .34).clamp(110.0, 180.0);
        // si no entran sin tapar dispositivos, se achican (hasta la mitad)
        final obs0 = NoteSpots.localObstacles();
        var w = full;
        for (final k in _dragging != null && _lastW > 0 ? const <double>[] : const [1.0, .82, .68, .55]) {
          w = full * k;
          final hh = w * 1.05, mx = max(0.0, box.maxWidth - w), my = max(0.0, box.maxHeight - hh);
          final tried = <Rect>[];
          var all = true;
          for (final n in Notes.visible) {
            final want = Offset(((n['x'] as num?)?.toDouble() ?? .1).clamp(0.0, 1.0) * mx, ((n['y'] as num?)?.toDouble() ?? .1).clamp(0.0, 1.0) * my);
            final (p, ok) = NoteSpots.freeOk(want, obs0, tried, size: Size(w, hh));
            if (!ok) {
              all = false;
              break;
            }
            tried.add(Rect.fromLTWH(p.dx, p.dy, w, hh));
          }
          if (all) break;
        }
        if (_dragging != null && _lastW > 0) w = _lastW; // mientras se arrastra no se recalcula
        _lastW = w;
        final h = w * 1.05;
        final scale = w / 170;
        // dónde está el tablero en la pantalla (lo del cuadro anterior alcanza)
        final rb = _key.currentContext?.findRenderObject();
        if (rb is RenderBox && rb.attached && rb.hasSize) {
          final o = rb.localToGlobal(Offset.zero);
          if (o != NoteSpots.origin) {
            NoteSpots.origin = o;
            WidgetsBinding.instance.addPostFrameCallback((_) => NoteSpots.changed.value++);
          }
        } else {
          WidgetsBinding.instance.addPostFrameCallback((_) => NoteSpots.changed.value++);
        }
        NoteSpots.board = Size(box.maxWidth, box.maxHeight);
        NoteSpots.note = Size(w, h);
        final obs = obs0;
        final maxX = max(0.0, box.maxWidth - w), maxY = max(0.0, box.maxHeight - h);
        // cada nota va donde la dejaron, salvo que acá tape un dispositivo: entonces al hueco más cercano
        final placed = <Rect>[];
        final pos = <String, Offset>{};
        for (final n in Notes.visible) {
          final id = '${n['id']}';
          final fx = _dragging == id ? _drag.dx : ((n['x'] as num?)?.toDouble() ?? .1);
          final fy = _dragging == id ? _drag.dy : ((n['y'] as num?)?.toDouble() ?? .1);
          final want = Offset(fx.clamp(0.0, 1.0) * maxX, fy.clamp(0.0, 1.0) * maxY);
          final p = _dragging == id ? want : NoteSpots.free(want, obs, placed);
          pos[id] = p;
          placed.add(Rect.fromLTWH(p.dx, p.dy, w, h));
        }
        NoteSpots.placed = placed;
        return Stack(key: _key, clipBehavior: Clip.none, children: [
          for (final n in Notes.visible)
            Builder(builder: (context) {
              final id = '${n['id']}';
              final p = pos[id]!;
              final fx = maxX <= 0 ? 0.0 : p.dx / maxX, fy = maxY <= 0 ? 0.0 : p.dy / maxY;
              return AnimatedPositioned(
                duration: Duration(milliseconds: _dragging == id ? 0 : 350),
                curve: Curves.easeOutBack,
                key: ValueKey(id),
                left: p.dx,
                top: p.dy,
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
                    // si la soltó arriba de un dispositivo, se corre sola al hueco libre más cercano
                    final want = Offset(_drag.dx * maxX, _drag.dy * maxY);
                    final others = [for (final e in pos.entries) if (e.key != id) Rect.fromLTWH(e.value.dx, e.value.dy, w, h)];
                    final p = NoteSpots.free(want, obs, others);
                    setState(() => _dragging = null);
                    Notes.update(id, {'x': maxX <= 0 ? 0.0 : p.dx / maxX, 'y': maxY <= 0 ? 0.0 : p.dy / maxY}, toTop: true);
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
      ),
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
                if (((n['remindAt'] as num?) ?? 0) > 0)
                  Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: Text(Notes.reminded(n) ? '⏰✓' : '⏰ ${noteWhen((n['remindAt'] as num).toInt(), short: true)}',
                        style: TextStyle(fontSize: 10.5 * scale, color: Colors.black87, fontWeight: FontWeight.w700)),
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
    'remindAt': (widget.note?['remindAt'] as num?)?.toInt() ?? 0,
    'expireAt': (widget.note?['expireAt'] as num?)?.toInt() ?? 0,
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

  /// Elegir fecha y hora (desde ahora en adelante).
  Future<int?> _pickWhen(int current) async {
    final now = DateTime.now();
    final init = current > now.millisecondsSinceEpoch ? DateTime.fromMillisecondsSinceEpoch(current) : now.add(const Duration(hours: 1));
    final d = await showDatePicker(context: context, firstDate: DateTime(now.year, now.month, now.day), lastDate: now.add(const Duration(days: 730)), initialDate: init);
    if (d == null || !mounted) return null;
    final t = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(init));
    if (t == null) return null;
    return DateTime(d.year, d.month, d.day, t.hour, t.minute).millisecondsSinceEpoch;
  }

  Widget _whenRow(String key, IconData icon, String label, String none, List<(String, DateTime Function())> quick) {
    final v = (_s[key] as int?) ?? 0;
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(icon, size: 20, color: kMuted),
          const SizedBox(width: 6),
          Expanded(
            child: Text(v == 0 ? '$label: $none' : '$label: ${noteWhen(v)}',
                style: TextStyle(fontWeight: FontWeight.w700, color: v == 0 ? kMuted : kText)),
          ),
          if (v != 0) TextButton(onPressed: () => setState(() => _s[key] = 0), child: const Text('Quitar')),
        ]),
        Wrap(spacing: 6, runSpacing: 4, children: [
          for (final (name, at) in quick)
            ActionChip(label: Text(name), onPressed: () => setState(() => _s[key] = at().millisecondsSinceEpoch)),
          ActionChip(
            avatar: const Icon(Icons.edit_calendar_rounded, size: 18),
            label: const Text('Elegir…'),
            onPressed: () async {
              final w = await _pickWhen(v);
              if (w != null && mounted) setState(() => _s[key] = w);
            },
          ),
        ]),
      ]),
    );
  }

  static DateTime _at(int dayOffset, int hour) {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day + dayOffset, hour);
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
            _whenRow('remindAt', Icons.alarm_rounded, 'Recordar', 'no', [
              ('En 1 hora', () => DateTime.now().add(const Duration(hours: 1))),
              ('Esta noche', () => _at(DateTime.now().hour >= 21 ? 1 : 0, 21)),
              ('Mañana 9:00', () => _at(1, 9)),
            ]),
            _whenRow('expireAt', Icons.event_busy_rounded, 'Se despega sola', 'nunca', [
              ('Mañana', () => _at(1, 23)),
              ('En una semana', () => _at(7, 23)),
            ]),
            const SizedBox(height: 10),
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
