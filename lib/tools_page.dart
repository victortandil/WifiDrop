import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'state.dart';

import 'chat_page.dart';
import 'clip_history.dart';
import 'cleaner_page.dart';
import 'diagnostics_page.dart';
import 'duplicates_page.dart';
import 'find_page.dart';
import 'games_page.dart';
import 'groups.dart';
import 'main.dart';
import 'schedule.dart';
import 'far_page.dart';
import 'speed_page.dart';
import 'stats_page.dart';
import 'widgets.dart';

/// Herramientas: todo lo que no es "mandar ya" en un solo lugar, con íconos grandes.
class ToolsPage extends StatelessWidget {
  /// Pantallas extra que agregan otras partes de la app (galería, diagnóstico...).
  static final List<(IconData, String, String, Widget Function())> extra = [];

  const ToolsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final tools = <(IconData, String, String, Widget Function())>[
      (Icons.sports_esports_rounded, 'Juegos', 'Cartas, dados, tablero y más, solo o con alguien', () => const GamesPage()),
      (Icons.manage_search_rounded, 'Buscar en chats', 'Una palabra en todas las conversaciones', () => const ChatSearchPage()),
      (Icons.travel_explore_rounded, 'Buscar en la PC', 'Encontrar un archivo de otro equipo y bajarlo', () => const RemoteFindPage()),
      (Icons.content_paste_search_rounded, 'Portapapeles', 'Lo último copiado en tus equipos', () => const ClipHistoryPage()),
      (Icons.schedule_send_rounded, 'Programados', 'Envíos a una hora elegida', () => const ScheduledPage()),
      (Icons.groups_rounded, 'Grupos', 'Mandar a varios con un toque', () => const GroupsPage()),
      (Icons.cleaning_services_rounded, 'Limpieza', 'Liberar espacio y acelerar', () => const CleanerPage()),
      (Icons.content_copy_rounded, 'Repetidos', 'Buscar y borrar copias', () => const DuplicatesPage()),
      (Icons.bar_chart_rounded, 'Estadísticas', 'Cuánto enviaste y recibiste', () => const StatsPage()),
      (Icons.public_rounded, 'Conectar desde lejos', 'Invitar con código a alguien de otro lugar', () => const FarPage()),
      (Icons.speed_rounded, 'Medir la conexión', 'Velocidad real entre tus equipos', () => const SpeedPage()),
      (Icons.health_and_safety_rounded, 'Diagnóstico', 'Revisar por qué no conecta', () => const DiagnosticsPage()),
      ...extra,
    ];
    return Scaffold(
      appBar: AppBar(title: const Text('Herramientas')),
      body: GridView.extent(
        padding: const EdgeInsets.all(16),
        maxCrossAxisExtent: 220,
        mainAxisSpacing: 14,
        crossAxisSpacing: 14,
        childAspectRatio: MediaQuery.of(context).size.width < 360 ? .72 : .95,
        children: [
          for (final (icon, title, sub, page) in tools)
            Material(
              color: kCard.withValues(alpha: .8),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24), side: BorderSide(color: kGlassBorder)),
              child: InkWell(
                borderRadius: BorderRadius.circular(24),
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => page())),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    GradientIcon(icon, size: 52),
                    const SizedBox(height: 10),
                    Text(title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 4),
                    Text(sub,
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: kMuted, fontSize: 12)),
                  ]),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

String _when(int ms) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  final now = DateTime.now();
  final hm = '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(d.year, d.month, d.day);
  final diff = day.difference(today).inDays;
  if (diff == 0) return 'hoy $hm';
  if (diff == -1) return 'ayer $hm';
  if (diff == 1) return 'mañana $hm';
  return '${d.day}/${d.month} $hm';
}

// ---------------- Historial del portapapeles ----------------
class ClipHistoryPage extends StatefulWidget {
  const ClipHistoryPage({super.key});
  @override
  State<ClipHistoryPage> createState() => _ClipHistoryPageState();
}

class _ClipHistoryPageState extends State<ClipHistoryPage> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final list = [
      for (final i in ClipHistory.items)
        if (_q.isEmpty || '${i['text']}'.toLowerCase().contains(_q.toLowerCase())) i
    ]..sort((a, b) => (b['pin'] == true ? 1 : 0).compareTo(a['pin'] == true ? 1 : 0));
    return Scaffold(
      appBar: AppBar(title: const Text('Portapapeles'), actions: [
        IconButton(
          tooltip: 'Borrar todo (menos los fijados)',
          icon: const Icon(Icons.delete_sweep_rounded),
          onPressed: ClipHistory.items.isEmpty ? null : () => setState(ClipHistory.clear),
        ),
      ]),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 6),
          child: TextField(
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search_rounded),
              hintText: 'Buscar',
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(18)),
            ),
            onChanged: (v) => setState(() => _q = v),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: Text('Tocá uno para copiarlo de nuevo. Se guarda lo que copiás con WiFiDrop abierto '
              '(en el celular, Android solo lo permite con la app en pantalla).',
              style: TextStyle(color: kMuted, fontSize: 12)),
        ),
        Expanded(
          child: list.isEmpty
              ? Center(child: Text('Todavía no hay nada', style: TextStyle(color: kMuted)))
              : ListView.separated(
                  padding: const EdgeInsets.all(14),
                  itemCount: list.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (_, i) {
                    final it = list[i];
                    return Material(
                      color: kCard.withValues(alpha: .8),
                      borderRadius: BorderRadius.circular(16),
                      child: ListTile(
                        title: Text('${it['text']}', maxLines: 3, overflow: TextOverflow.ellipsis),
                        subtitle: Text('${it['from'] ?? 'Este equipo'} · ${_when(it['at'] as int)}',
                            style: TextStyle(color: kMuted, fontSize: 12)),
                        onTap: () async {
                          await Clipboard.setData(ClipboardData(text: '${it['text']}'));
                          if (!context.mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                              behavior: SnackBarBehavior.floating,
                              duration: const Duration(seconds: 1),
                              content: Text('Copiado', style: TextStyle(color: kText))));
                        },
                        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                          IconButton(
                            tooltip: it['pin'] == true ? 'Soltar' : 'Fijar',
                            icon: Icon(it['pin'] == true ? Icons.push_pin_rounded : Icons.push_pin_outlined,
                                color: it['pin'] == true ? kAccent : kMuted),
                            onPressed: () => setState(() => ClipHistory.togglePin(it)),
                          ),
                          IconButton(
                            tooltip: 'Quitar',
                            icon: Icon(Icons.close_rounded, color: kMuted),
                            onPressed: () => setState(() => ClipHistory.remove(it)),
                          ),
                        ]),
                      ),
                    );
                  },
                ),
        ),
      ]),
    );
  }
}

// ---------------- Envíos programados ----------------
class ScheduledPage extends StatelessWidget {
  const ScheduledPage({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: appState,
      builder: (context, _) => Scaffold(
        appBar: AppBar(title: const Text('Envíos programados')),
        body: ListView(padding: const EdgeInsets.all(14), children: [
          Text('Para programar: tocá un dispositivo y elegí "Programar". Se manda a la hora elegida '
              'con WiFiDrop abierto o en segundo plano; si el otro no está, queda pendiente hasta que aparezca.',
              style: TextStyle(color: kMuted)),
          const SizedBox(height: 12),
          if (Scheduled.items.isEmpty)
            Padding(
              padding: const EdgeInsets.all(30),
              child: Column(children: [
                Icon(Icons.schedule_rounded, size: 72, color: kMuted.withValues(alpha: .5)),
                const SizedBox(height: 10),
                Text('No hay envíos programados', style: TextStyle(color: kMuted)),
              ]),
            ),
          for (final it in Scheduled.items)
            Card(
              color: kCard.withValues(alpha: .8),
              child: ListTile(
                leading: const GradientIcon(Icons.schedule_send_rounded, size: 30),
                title: Text(Scheduled.describe(it), maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text('${_when(it['at'] as int)} → ${(it['toNames'] as List).join(', ')}',
                    style: TextStyle(color: kMuted)),
                trailing: IconButton(
                  tooltip: 'Cancelar',
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () => Scheduled.remove(it),
                ),
              ),
            ),
        ]),
      ),
    );
  }
}

// ---------------- Grupos ----------------
class GroupsPage extends StatefulWidget {
  const GroupsPage({super.key});
  @override
  State<GroupsPage> createState() => _GroupsPageState();
}

class _GroupsPageState extends State<GroupsPage> {
  Future<void> _rename(Map<String, dynamic> g) async {
    final c = TextEditingController(text: '${g['name']}');
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kCard,
        title: const Text('Nombre del grupo'),
        content: TextField(controller: c, autofocus: true),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('Guardar')),
        ],
      ),
    );
    if (name != null && name.isNotEmpty) {
      Groups.rename(g, name);
      appState.refresh();
      if (mounted) setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Grupos')),
      body: ListView(padding: const EdgeInsets.all(14), children: [
        Text('Para crear un grupo: en la pantalla principal tocá "Elegir varios", marcá los dispositivos y tocá '
            'el botón de guardar grupo. Los grupos aparecen arriba de los dispositivos y tienen su propio chat: '
            'lo que escribas les llega a todos (y ellos pueden responder a todos).',
            style: TextStyle(color: kMuted)),
        const SizedBox(height: 12),
        if (Groups.items.isEmpty)
          Padding(
            padding: const EdgeInsets.all(30),
            child: Column(children: [
              Icon(Icons.groups_rounded, size: 72, color: kMuted.withValues(alpha: .5)),
              const SizedBox(height: 10),
              Text('Todavía no hay grupos', style: TextStyle(color: kMuted)),
            ]),
          ),
        for (final g in Groups.items)
          Card(
            color: kCard.withValues(alpha: .8),
            child: ListTile(
              leading: const GradientIcon(Icons.groups_rounded, size: 32),
              title: Text('${g['name']}'),
              subtitle: Text(
                [for (final id in Groups.members(g)) '${(g['names'] as Map?)?[id] ?? id}'].join(', '),
                style: TextStyle(color: kMuted),
              ),
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                IconButton(
                  tooltip: 'Chat del grupo',
                  icon: const Icon(Icons.forum_rounded),
                  onPressed: () => Navigator.of(context)
                      .push(MaterialPageRoute(builder: (_) => ChatPage(peerId: 'g:${g['id']}'))),
                ),
                IconButton(tooltip: 'Renombrar', icon: const Icon(Icons.edit_rounded), onPressed: () => _rename(g)),
                IconButton(
                  tooltip: 'Borrar',
                  icon: Icon(Icons.delete_outline_rounded, color: kDanger),
                  onPressed: () => setState(() {
                    Groups.remove(g);
                    appState.refresh();
                  }),
                ),
              ]),
            ),
          ),
      ]),
    );
  }
}


// ---------------- Buscar en todos los chats ----------------
class ChatSearchPage extends StatefulWidget {
  const ChatSearchPage({super.key});
  @override
  State<ChatSearchPage> createState() => _ChatSearchPageState();
}

class _ChatSearchPageState extends State<ChatSearchPage> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final q = _q.trim().toLowerCase();
    final results = <(String, ChatMessage)>[];
    if (q.length >= 2) {
      for (final e in appState.chats.entries) {
        for (final m in e.value) {
          if (m.text.toLowerCase().contains(q)) results.add((e.key, m));
        }
      }
      results.sort((a, b) => b.$2.at.compareTo(a.$2.at));
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Buscar en los chats')),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 6),
          child: TextField(
            autofocus: true,
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search_rounded),
              hintText: 'Palabra o frase (mínimo 2 letras)',
              suffixText: q.length >= 2 ? '${results.length}' : null,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(18)),
            ),
            onChanged: (v) => setState(() => _q = v),
          ),
        ),
        Expanded(
          child: q.length < 2
              ? Center(child: Icon(Icons.manage_search_rounded, size: 80, color: kMuted.withValues(alpha: .4)))
              : results.isEmpty
                  ? Center(child: Text('No se encontró "$_q"', style: TextStyle(color: kMuted)))
                  : ListView.builder(
                      padding: const EdgeInsets.all(12),
                      itemCount: results.length > 300 ? 300 : results.length,
                      itemBuilder: (_, i) {
                        final (key, m) = results[i];
                        final chat = key.startsWith('g:')
                            ? '👥 ${Groups.byId(key.substring(2))?['name'] ?? appState.chatName(key)}'
                            : appState.chatName(key);
                        return Card(
                          color: kCard.withValues(alpha: .8),
                          child: ListTile(
                            title: Text(chat, style: const TextStyle(fontWeight: FontWeight.w700)),
                            subtitle: Text(
                              '${m.mine ? 'Vos' : (m.from ?? chat)}: ${m.text}',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            trailing: Text(_when(m.at.millisecondsSinceEpoch), style: TextStyle(color: kMuted, fontSize: 12)),
                            onTap: () => Navigator.of(context)
                                .push(MaterialPageRoute(builder: (_) => ChatPage(peerId: key, search: _q.trim()))),
                          ),
                        );
                      },
                    ),
        ),
      ]),
    );
  }
}
