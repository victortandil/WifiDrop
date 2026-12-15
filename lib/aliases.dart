import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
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


/// La foto que se ve de un equipo: la que yo le puse, o si no la que él eligió para sí.
String? photoFor(String id) => Aliases.photo(id) ?? Profiles.photo(id);

Uint8List? _shrink(String path) {
  final im = img.decodeImage(File(path).readAsBytesSync());
  if (im == null) return null;
  final sq = img.copyResizeCropSquare(img.bakeOrientation(im), size: 320);
  return img.encodeJpg(sq, quality: 82);
}

/// Fotos de perfil: la mía (la ven los demás) y las que los demás eligieron para sí.
class Profiles {
  /// Versión de mi foto ('' = no tengo). Viaja con mi nombre para que los demás sepan si cambió.
  static String myVersion = '';
  static String? myPath;
  /// id → (versión, archivo)
  static final Map<String, List<String>> _others = {};
  static final Set<String> _fetching = {};
  /// La descarga la hace el cliente de red (se conecta al arrancar).
  static Future<List<int>?> Function(String peerId)? fetcher;
  static String _dir = Directory.systemTemp.path;

  static Future<void> load() async {
    try {
      _dir = '${(await getApplicationSupportDirectory()).path}${Platform.pathSeparator}perfiles';
      await Directory(_dir).create(recursive: true);
      final p = await SharedPreferences.getInstance();
      final m = jsonDecode(p.getString('profiles') ?? '{}') as Map;
      final mine = '${m['mine'] ?? ''}', path = '${m['path'] ?? ''}';
      if (mine.isNotEmpty && File(path).existsSync()) {
        myVersion = mine;
        myPath = path;
      }
      for (final e in (m['others'] as Map? ?? {}).entries) {
        final v = e.value;
        if (v is List && v.length == 2 && File('${v[1]}').existsSync()) _others['${e.key}'] = ['${v[0]}', '${v[1]}'];
      }
    } catch (_) {}
  }

  static Future<void> _save() async {
    Aliases.changed.value++;
    final p = await SharedPreferences.getInstance();
    await p.setString('profiles', jsonEncode({'mine': myVersion, 'path': myPath ?? '', 'others': _others}));
  }

  static String? photo(String id) => _others[id]?[1];

  /// Elegir mi foto (se achica y se recorta cuadrada).
  static Future<bool> pickMine() async {
    final r = await FilePicker.pickFiles(type: FileType.image);
    final src = r.isEmpty ? null : r.first.path;
    if (src == null) return false;
    final bytes = await compute(_shrink, src);
    if (bytes == null) return false;
    final v = '${DateTime.now().millisecondsSinceEpoch}';
    final dst = '$_dir${Platform.pathSeparator}yo_$v.jpg';
    await File(dst).writeAsBytes(bytes);
    final old = myPath;
    myPath = dst;
    myVersion = v;
    if (old != null) File(old).delete().catchError((_) => File(old));
    await _save();
    return true;
  }

  static Future<void> clearMine() async {
    final old = myPath;
    myPath = null;
    myVersion = '';
    if (old != null) File(old).delete().catchError((_) => File(old));
    await _save();
  }

  /// Un equipo anunció su foto (versión [av]; vacío = no tiene): se baja si es nueva.
  static Future<void> sync(String id, String? av) async {
    final v = av ?? '';
    final have = _others[id];
    if (v.isEmpty) {
      if (have != null) {
        _others.remove(id);
        File(have[1]).delete().catchError((_) => File(have[1]));
        await _save();
      }
      return;
    }
    if (have?[0] == v || _fetching.contains(id) || fetcher == null) return;
    _fetching.add(id);
    try {
      final bytes = await fetcher!(id);
      // una foto de perfil es chica: lo que sea más grande no se guarda
      if (bytes == null || bytes.length < 100 || bytes.length > 400000) return;
      final dst = '$_dir${Platform.pathSeparator}${id.hashCode.toUnsigned(32)}_$v.jpg';
      await File(dst).writeAsBytes(bytes);
      if (have != null) File(have[1]).delete().catchError((_) => File(have[1]));
      _others[id] = [v, dst];
      await _save();
    } catch (_) {
    } finally {
      // si falló, se reintenta más tarde (no en cada anuncio)
      Future.delayed(const Duration(seconds: 30), () => _fetching.remove(id));
    }
  }
}
