import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'main.dart';
import 'state.dart';
import 'widgets.dart';

const _ch = MethodChannel('wifidrop/net');

/// Elegir PDFs o fotos en el celular y sacarlos por la impresora de la PC.
Future<void> printOnPc(BuildContext context, Peer pc) async {
  final picked = await FilePicker.pickFiles(
    type: FileType.custom,
    allowedExtensions: const ['pdf', 'jpg', 'jpeg', 'png', 'webp', 'heic', 'heif', 'bmp', 'gif'],
  );
  final paths = [for (final f in picked) if (f.path != null) f.path!];
  if (paths.isEmpty || !context.mounted) return;

  // En paralelo: preparar páginas en el celular y pedir las impresoras a la PC
  final pagesF = _ch.invokeMethod<List>('printPages', {'paths': paths});
  final printersF = client.printers(pc);
  final progress = ValueNotifier<String>('Preparando las páginas…');
  _showProgress(context, progress);
  List<String> pages;
  (List<String>, String?)? printers;
  try {
    pages = [for (final x in (await pagesF) ?? const []) '$x'];
    printers = await printersF;
  } catch (_) {
    pages = [];
  }
  if (!context.mounted) return;
  Navigator.of(context, rootNavigator: true).pop();
  if (pages.isEmpty) {
    _snack(context, 'No se pudieron leer los archivos', error: true);
    return;
  }
  if (printers == null || printers.$1.isEmpty) {
    _snack(context, printers == null ? 'No se pudo hablar con ${pc.name}' : '${pc.name} no tiene impresoras instaladas',
        error: true);
    return;
  }

  // Elegir impresora y copias
  var printer = printers.$2 ?? printers.$1.first;
  var copies = 1;
  final go = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => AlertDialog(
        backgroundColor: kCard,
        icon: const GradientIcon(Icons.print_rounded, size: 48),
        title: Text('Imprimir ${pages.length} ${pages.length == 1 ? 'página' : 'páginas'} en ${pc.name}'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Impresora', style: TextStyle(color: kMuted)),
          DropdownButton<String>(
            isExpanded: true,
            value: printers!.$1.contains(printer) ? printer : printers.$1.first,
            items: [for (final x in printers.$1) DropdownMenuItem(value: x, child: Text(x, overflow: TextOverflow.ellipsis))],
            onChanged: (v) => set(() => printer = v ?? printer),
          ),
          const SizedBox(height: 12),
          Row(children: [
            Text('Copias', style: TextStyle(color: kMuted)),
            const Spacer(),
            IconButton.filledTonal(
              onPressed: copies > 1 ? () => set(() => copies--) : null,
              icon: const Icon(Icons.remove_rounded),
            ),
            SizedBox(width: 44, child: Text('$copies', textAlign: TextAlign.center, style: const TextStyle(fontSize: 20))),
            IconButton.filledTonal(
              onPressed: copies < 20 ? () => set(() => copies++) : null,
              icon: const Icon(Icons.add_rounded),
            ),
          ]),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton.icon(
            onPressed: () => Navigator.pop(ctx, true),
            icon: const Icon(Icons.print_rounded),
            label: const Text('Imprimir'),
          ),
        ],
      ),
    ),
  );
  if (go != true || !context.mounted) return;

  progress.value = 'Enviando página 1 de ${pages.length}…';
  _showProgress(context, progress);
  final name = picked.length == 1 ? picked.first.name : '${picked.length} archivos';
  final err = await client.printPages(pc, pages, printer: printer, copies: copies, name: name, onPage: (d) {
    progress.value = d < pages.length ? 'Enviando página ${d + 1} de ${pages.length}…' : 'Mandando a la impresora…';
  });
  if (!context.mounted) return;
  Navigator.of(context, rootNavigator: true).pop();
  err == null
      ? _snack(context, '🖨️ Listo: se mandó a imprimir en $printer')
      : _snack(context, 'No se pudo imprimir: $err', error: true);
}

void _showProgress(BuildContext context, ValueNotifier<String> text) {
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => AlertDialog(
      backgroundColor: kCard,
      content: Row(children: [
        const SizedBox(width: 28, height: 28, child: CircularProgressIndicator()),
        const SizedBox(width: 18),
        Expanded(child: ValueListenableBuilder<String>(valueListenable: text, builder: (_, t, __) => Text(t))),
      ]),
    ),
  );
}

void _snack(BuildContext context, String t, {bool error = false}) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
    behavior: SnackBarBehavior.floating,
    content: Row(children: [
      Icon(error ? Icons.error_outline_rounded : Icons.check_circle_rounded, color: error ? kDanger : kOk),
      const SizedBox(width: 12),
      Expanded(child: Text(t, style: TextStyle(color: kText))),
    ]),
  ));
}
