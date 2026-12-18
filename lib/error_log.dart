import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

/// Guarda los errores escondidos de la app (los que no se ven) para poder encontrarlos después.
/// Se ven en Herramientas → Diagnóstico → «Errores recientes».
class ErrorLog {
  static final List<String> recent = [];
  static File? _file;

  static Future<void> init() async {
    try {
      final dir = await getApplicationSupportDirectory();
      _file = File('${dir.path}${Platform.pathSeparator}errores.txt');
      if (await _file!.exists()) {
        final lines = (await _file!.readAsString()).split('\n§\n').where((x) => x.trim().isNotEmpty).toList();
        recent.addAll(lines.length > 40 ? lines.sublist(lines.length - 40) : lines);
      }
    } catch (_) {}
    final prev = FlutterError.onError;
    FlutterError.onError = (d) {
      add('${d.exceptionAsString()}\n${d.stack.toString().split('\n').where((l) => l.contains('wifidrop')).take(6).join('\n')}');
      prev?.call(d);
    };
    PlatformDispatcher.instance.onError = (e, st) {
      add('$e\n${st.toString().split('\n').where((l) => l.contains('wifidrop')).take(6).join('\n')}');
      return true;
    };
    // si una parte de la pantalla falla, que no tape todo con un recuadro gris
    if (kReleaseMode) ErrorWidget.builder = (_) => const SizedBox.shrink();
  }

  static void add(String text) {
    Trace.add('error', text.split('\n').take(3).join(' ⏎ '));
    final line = '${DateTime.now().toIso8601String().substring(0, 19)}  $text';
    // no repetir el mismo error cien veces seguidas
    if (recent.isNotEmpty && recent.last.substring(min(21, recent.last.length)) == line.substring(min(21, line.length))) return;
    recent.add(line);
    if (recent.length > 40) recent.removeAt(0);
    try {
      _file?.writeAsStringSync(recent.join('\n§\n'));
    } catch (_) {}
  }

  static int min(int a, int b) => a < b ? a : b;

  static Future<void> clear() async {
    recent.clear();
    try {
      await _file?.delete();
    } catch (_) {}
  }
}

/// Registro de lo que pasa por dentro: intentos de conexión, señales de llamadas, rechazos y errores
/// que no se ven. Sirve para saber por qué dos equipos no se conectan. Queda guardado en el equipo
/// (nada sale de acá) y se ve en Herramientas → Diagnóstico → «Registro».
class Trace {
  static final List<String> lines = [];
  static File? _file;
  static Timer? _flush;
  static const _max = 700;

  static Future<void> init() async {
    try {
      final dir = await getApplicationSupportDirectory();
      _file = File('${dir.path}${Platform.pathSeparator}registro.txt');
      if (await _file!.exists()) {
        final old = (await _file!.readAsString()).split('\n').where((x) => x.trim().isNotEmpty).toList();
        lines.insertAll(0, old.length > _max ? old.sublist(old.length - _max) : old);
      }
    } catch (_) {}
  }

  /// [tag]: de qué se trata (llamada, lejos, red, servidor, error…).
  static void add(String tag, String text) {
    final n = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    final line = '${two(n.day)}/${two(n.month)} ${two(n.hour)}:${two(n.minute)}:${two(n.second)} [$tag] ${text.replaceAll('\n', ' ⏎ ')}';
    // lo mismo repetido seguido se anota una sola vez
    if (lines.isNotEmpty && lines.last.length > 15 && line.length > 15 && lines.last.substring(15) == line.substring(15)) return;
    lines.add(line.length > 600 ? '${line.substring(0, 600)}…' : line);
    if (lines.length > _max) lines.removeRange(0, lines.length - _max);
    // se guarda cada un par de segundos (no en cada línea)
    _flush ??= Timer(const Duration(seconds: 2), () {
      _flush = null;
      try {
        _file?.writeAsStringSync(lines.join('\n'));
      } catch (_) {}
    });
  }

  static Future<void> clear() async {
    lines.clear();
    try {
      await _file?.delete();
    } catch (_) {}
  }
}
