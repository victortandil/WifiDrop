import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import 'main.dart';
import 'notifier.dart';
import 'state.dart';

/// Batería y espacio del celular, visibles en las PC emparejadas.
class DeviceStatus {
  static const _ch = MethodChannel('wifidrop/net');
  static Timer? _timer;
  static Map<String, dynamic>? _last;

  /// En el celular: informar cada minuto (y enseguida si cambia la carga).
  static void start() {
    if (!Platform.isAndroid) return;
    _timer ??= Timer.periodic(const Duration(seconds: 60), (_) => report());
    Future<void>.delayed(const Duration(seconds: 5), report);
  }

  static Future<void> report({bool force = false}) async {
    Map<String, dynamic>? st;
    try {
      final r = await _ch.invokeMethod<Map>('deviceStatus');
      if (r != null) st = Map<String, dynamic>.from(r);
    } catch (_) {}
    if (st == null) return;
    _last = st;
    for (final p in appState.peerList) {
      if (p.web || p.type != DeviceType.desktop || !p.has('status')) continue;
      if (!appState.isTrusted(p.id) || appState.identityChanged(p)) continue;
      client.sendStatus(p, st);
    }
  }

  /// Último estado propio (para enviarlo apenas aparece una PC).
  static Map<String, dynamic>? get last => _last;

  // ---------- En la PC ----------
  static final Map<String, Map<String, dynamic>> _of = {};
  static final Map<String, String> _alerted = {}; // id → 'full' | 'low'

  static Map<String, dynamic>? of(String id) {
    final s = _of[id];
    if (s == null) return null;
    final at = s['_at'] as DateTime;
    return DateTime.now().difference(at) > const Duration(minutes: 4) ? null : s;
  }

  static void received(Peer from, Map<String, dynamic> st) {
    final prev = _of[from.id];
    _of[from.id] = {...st, '_at': DateTime.now()};
    final level = (st['level'] as num?)?.toInt() ?? -1;
    final charging = st['charging'] == true;
    if (level >= 100 && charging && _alerted[from.id] != 'full') {
      _alerted[from.id] = 'full';
      Notifier.showAlways('🔋 ${from.name}: carga completa', 'Ya podés desenchufarlo');
    } else if (level >= 0 && level <= 15 && !charging && _alerted[from.id] != 'low') {
      _alerted[from.id] = 'low';
      Notifier.showAlways('🪫 ${from.name}: batería baja ($level%)', 'Conviene ponerlo a cargar');
    } else if ((charging && level < 100 && _alerted[from.id] == 'low') || (!charging && _alerted[from.id] == 'full')) {
      _alerted.remove(from.id); // nuevo ciclo: se puede volver a avisar
    }
    if (prev == null || prev['level'] != st['level'] || prev['charging'] != st['charging']) {
      appState.refresh();
    }
  }
}
