import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart' as c;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'calls.dart';
import 'widgets.dart';

/// Bloqueo de la app: al abrirla pide la huella / clave del teléfono (Android) o una clave propia.
/// Se desbloquea una vez y dura hasta que la app se cierra. Viene apagado.
class AppLock {
  static const _ch = MethodChannel('wifidrop/net');
  static bool enabled = false;
  /// Android: usar la huella (o el desbloqueo del teléfono) además de la clave.
  static bool biometric = true;
  static String _salt = '', _hash = '';
  static final ValueNotifier<bool> locked = ValueNotifier(false);

  static String _h(String pin, String salt) => c.sha256.convert(utf8.encode('$salt|$pin|wifidrop-lock')).toString();

  static Future<void> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      _salt = p.getString('lockSalt') ?? '';
      _hash = p.getString('lockHash') ?? '';
      enabled = (p.getBool('lockOn') ?? false) && _hash.isNotEmpty;
      biometric = p.getBool('lockBio') ?? true;
      locked.value = enabled;
    } catch (_) {}
  }

  static bool check(String pin) => _hash.isNotEmpty && _h(pin, _salt) == _hash;

  static Future<void> enable(String pin) async {
    final r = Random.secure();
    _salt = base64Url.encode(List.generate(16, (_) => r.nextInt(256)));
    _hash = _h(pin, _salt);
    enabled = true;
    final p = await SharedPreferences.getInstance();
    await p.setString('lockSalt', _salt);
    await p.setString('lockHash', _hash);
    await p.setBool('lockOn', true);
  }

  static Future<void> disable() async {
    enabled = false;
    _hash = '';
    final p = await SharedPreferences.getInstance();
    await p.setBool('lockOn', false);
    await p.remove('lockHash');
  }

  static Future<void> setBiometric(bool v) async {
    biometric = v;
    (await SharedPreferences.getInstance()).setBool('lockBio', v);
  }

  /// Android: huella o desbloqueo del teléfono. 'ok', 'fail' o 'none' (no hay).
  static Future<String> askBiometric() async {
    if (!Platform.isAndroid) return 'none';
    try {
      return await _ch.invokeMethod<String>('biometric') ?? 'none';
    } catch (_) {
      return 'none';
    }
  }

  /// Pide una clave nueva dos veces. Devuelve la clave o null.
  static Future<String?> askNewPin(BuildContext context) async {
    final a = TextEditingController(), b = TextEditingController();
    String? err;
    return showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: const Text('Clave para entrar a WiFiDrop'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('De 4 a 12 números. Anotala: si te la olvidás en una PC, no hay forma de recuperarla sin reinstalar.', style: TextStyle(fontSize: 13)),
            TextField(controller: a, obscureText: true, keyboardType: TextInputType.number, maxLength: 12, inputFormatters: [FilteringTextInputFormatter.digitsOnly], decoration: const InputDecoration(labelText: 'Clave')),
            TextField(controller: b, obscureText: true, keyboardType: TextInputType.number, maxLength: 12, inputFormatters: [FilteringTextInputFormatter.digitsOnly], decoration: InputDecoration(labelText: 'Repetila', errorText: err)),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
            FilledButton(
              onPressed: () {
                if (a.text.length < 4) return set(() => err = 'Mínimo 4 números');
                if (a.text != b.text) return set(() => err = 'No coinciden');
                Navigator.pop(ctx, a.text);
              },
              child: const Text('Guardar'),
            ),
          ],
        ),
      ),
    );
  }
}

/// La pantalla de bloqueo: tapa toda la app hasta que se desbloquea.
class LockOverlay extends StatefulWidget {
  const LockOverlay({super.key});
  @override
  State<LockOverlay> createState() => _LockOverlayState();
}

class _LockOverlayState extends State<LockOverlay> {
  final _pin = TextEditingController();
  String? _err;
  int _fails = 0;
  DateTime? _waitUntil;
  bool _asked = false;

  Future<void> _bio() async {
    if (!Platform.isAndroid || !AppLock.biometric) return;
    if (await AppLock.askBiometric() == 'ok') AppLock.locked.value = false;
  }

  void _try() {
    final w = _waitUntil;
    if (w != null && DateTime.now().isBefore(w)) {
      _refresh(() => _err = 'Esperá ${w.difference(DateTime.now()).inSeconds + 1} segundos');
      return;
    }
    if (AppLock.check(_pin.text)) {
      AppLock.locked.value = false;
      return;
    }
    _fails++;
    _pin.clear();
    // cada 5 errores, una espera cada vez más larga
    if (_fails % 5 == 0) _waitUntil = DateTime.now().add(Duration(seconds: 30 * (_fails ~/ 5)));
    _refresh(() => _err = _fails % 5 == 0 ? 'Demasiados intentos: esperá un momento' : 'Clave incorrecta');
  }

  void _refresh(VoidCallback f) {
    setState(f);
    _entry?.markNeedsBuild();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([AppLock.locked, Calls.changed, Calls.callOnTop]),
      builder: (context, _) {
        if (!AppLock.locked.value) return const SizedBox.shrink();
        // una llamada se puede atender sin desbloquear (como en el teléfono); al salir de ella, vuelve el bloqueo
        if (Calls.current != null && Calls.callOnTop.value) return const SizedBox.shrink();
        if (!_asked) {
          _asked = true;
          WidgetsBinding.instance.addPostFrameCallback((_) => _bio());
        }
        // los campos de texto necesitan una «capa» propia: acá estamos por encima de las pantallas de la app
        return Positioned.fill(child: Overlay(key: _layerKey, initialEntries: [_entry ??= OverlayEntry(builder: _lockScreen)]));
      },
    );
  }

  final _layerKey = GlobalKey();
  OverlayEntry? _entry;

  Widget _lockScreen(BuildContext context) {
    return ListenableBuilder(
      listenable: AppLock.locked,
      builder: (context, _) {
        return Positioned.fill(
          child: Material(
            color: kBg,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 320),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.lock_rounded, size: 64, color: kAccent),
                  const SizedBox(height: 12),
                  Text('WiFiDrop está bloqueado', style: TextStyle(color: kText, fontSize: 20, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 18),
                  TextField(
                    controller: _pin,
                    autofocus: !Platform.isAndroid || !AppLock.biometric,
                    obscureText: true,
                    textAlign: TextAlign.center,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    maxLength: 12,
                    onSubmitted: (_) => _try(),
                    decoration: InputDecoration(labelText: 'Clave', errorText: _err, counterText: ''),
                  ),
                  const SizedBox(height: 12),
                  FilledButton(onPressed: _try, style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)), child: const Text('Entrar')),
                  if (Platform.isAndroid && AppLock.biometric)
                    TextButton.icon(onPressed: _bio, icon: const Icon(Icons.fingerprint_rounded), label: const Text('Usar la huella o el desbloqueo del teléfono')),
                ]),
              ),
            ),
          ),
        );
      },
    );
  }
}
