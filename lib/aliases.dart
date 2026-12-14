import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Nombres y fotos que YO le pongo a otros dispositivos. Solo se ven en este equipo:
/// no se mandan a nadie, y el otro sigue llamándose como quiera en los demás equipos.
class Aliases {
  static final Map<String, String> _names = {};
  static final Map<String, String> _photos = {};
  static final ValueNotifier<int> changed = ValueNotifier(0);

  static Future<void> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      final m = jsonDecode(p.getString('aliases') ?? '{}') as Map;
      _names
        ..clear()
        ..addAll({for (final e in (m['n'] as Map? ?? {}).entries) '${e.key}': '${e.value}'});
      _photos
        ..clear()
        ..addAll({
          for (final e in (m['p'] as Map? ?? {}).entries)
            if (File('${e.value}').existsSync()) '${e.key}': '${e.value}'
        });
    } catch (_) {}
  }

  static Future<void> _save() async {
    changed.value++;
    final p = await SharedPreferences.getInstance();
    await p.setString('aliases', jsonEncode({'n': _names, 'p': _photos}));
  }

  static String? name(String id) => _names[id];
  static String? photo(String id) => _photos[id];

  static Future<void> setName(String id, String? n) async {
    final t = (n ?? '').trim();
    t.isEmpty ? _names.remove(id) : _names[id] = t.length > 40 ? t.substring(0, 40) : t;
    await _save();
  }

  /// Elige una foto y guarda una copia propia (así no depende de que el original siga ahí).
  static Future<bool> pickPhoto(String id) async {
    final r = await FilePicker.pickFiles(type: FileType.image);
    final src = r.isEmpty ? null : r.first.path;
    if (src == null) return false;
    final dir = Directory('${(await getApplicationSupportDirectory()).path}${Platform.pathSeparator}apodos');
    await dir.create(recursive: true);
    final ext = src.contains('.') ? src.substring(src.lastIndexOf('.')) : '.jpg';
    // nombre nuevo cada vez: así la imagen vieja no queda guardada en la memoria de la pantalla
    final dst = '${dir.path}${Platform.pathSeparator}${id.hashCode.toUnsigned(32)}_${DateTime.now().millisecondsSinceEpoch}$ext';
    await File(src).copy(dst);
    final old = _photos[id];
    _photos[id] = dst;
    if (old != null) File(old).delete().catchError((_) => File(old));
    await _save();
    return true;
  }

  static Future<void> clearPhoto(String id) async {
    final old = _photos.remove(id);
    if (old != null) File(old).delete().catchError((_) => File(old));
    await _save();
  }
}

/// Cambiar cómo veo a un dispositivo (nombre y foto, solo en este equipo).
Future<void> editAlias(BuildContext context, String id, String realName) async {
  final ctrl = TextEditingController(text: Aliases.name(id) ?? '');
  await showDialog<void>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, setSt) {
        final ph = Aliases.photo(id);
        return AlertDialog(
          title: const Text('¿Cómo lo querés ver?'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            Text('Solo cambia en este equipo. Su nombre real es «$realName».',
                textAlign: TextAlign.center, style: const TextStyle(fontSize: 13, color: Colors.white60)),
            const SizedBox(height: 12),
            GestureDetector(
              onTap: () async {
                if (await Aliases.pickPhoto(id)) setSt(() {});
              },
              child: CircleAvatar(
                radius: 42,
                backgroundImage: ph == null ? null : FileImage(File(ph)),
                child: ph == null ? const Icon(Icons.add_a_photo_rounded, size: 32) : null,
              ),
            ),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              TextButton(
                onPressed: () async {
                  if (await Aliases.pickPhoto(id)) setSt(() {});
                },
                child: Text(ph == null ? 'Poner foto' : 'Cambiar foto'),
              ),
              if (ph != null)
                TextButton(
                  onPressed: () async {
                    await Aliases.clearPhoto(id);
                    setSt(() {});
                  },
                  child: const Text('Sacar foto'),
                ),
            ]),
            TextField(
              controller: ctrl,
              maxLength: 40,
              decoration: InputDecoration(labelText: 'Nombre para mí', hintText: realName),
            ),
          ]),
          actions: [
            TextButton(
              onPressed: () async {
                await Aliases.setName(id, null);
                if (c.mounted) Navigator.pop(c);
              },
              child: const Text('Usar su nombre'),
            ),
            FilledButton(
              onPressed: () async {
                await Aliases.setName(id, ctrl.text);
                if (c.mounted) Navigator.pop(c);
              },
              child: const Text('Guardar'),
            ),
          ],
        );
      },
    ),
  );
}
