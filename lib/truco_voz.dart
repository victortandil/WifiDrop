import 'dart:async';
import 'dart:math';

import 'package:flutter_tts/flutter_tts.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Voz del truco: usa la voz del teléfono (en castellano). Los cantos suben de intensidad:
/// envido < envido envido < real envido < falta envido, y truco < retruco < vale cuatro.
class TrucoVoz {
  static final instance = TrucoVoz._();
  TrucoVoz._();
  final _tts = FlutterTts();
  bool _ready = false, enabled = true;
  Future<void>? _init;
  Future<void> _chain = Future.value();

  Future<void> init() => _init ??= _doInit();

  Future<void> _doInit() async {
    try {
      final p = await SharedPreferences.getInstance();
      enabled = p.getBool('truco_voz') ?? true;
      for (final lang in const ['es-AR', 'es-US', 'es-419', 'es-MX', 'es-ES', 'es']) {
        try {
          final ok = await _tts.isLanguageAvailable(lang);
          if (ok == true || ok == 1) {
            await _tts.setLanguage(lang);
            break;
          }
        } catch (_) {}
      }
      await _tts.awaitSpeakCompletion(true);
      _ready = true;
    } catch (_) {}
  }

  Future<void> setEnabled(bool v) async {
    enabled = v;
    if (!v) {
      try {
        await _tts.stop();
      } catch (_) {}
    }
    try {
      final p = await SharedPreferences.getInstance();
      await p.setBool('truco_voz', v);
    } catch (_) {}
  }

  /// Dice [text] (en fila: una frase después de la otra). [level] 0..3: cuanto más alto, más agudo y rápido.
  void say(String text, {int level = 0}) {
    if (!enabled) return;
    _chain = _chain.then((_) async {
      await init();
      if (!_ready || !enabled) return;
      try {
        await _tts.setPitch(1.0 + .13 * level);
        await _tts.setSpeechRate(.5 + .07 * level);
        await _tts.setVolume(1.0);
        await _tts.speak(text.replaceAll('¡', '').replaceAll('¿', ''));
      } catch (_) {}
    });
  }

  Future<void> stop() async {
    try {
      await _tts.stop();
    } catch (_) {}
  }

  static String numero(int n) {
    const u = ['cero', 'uno', 'dos', 'tres', 'cuatro', 'cinco', 'seis', 'siete', 'ocho', 'nueve', 'diez', 'once', 'doce', 'trece', 'catorce', 'quince', 'dieciséis', 'diecisiete', 'dieciocho', 'diecinueve'];
    if (n < 20) return u[n];
    if (n == 20) return 'veinte';
    if (n < 30) return n == 22 ? 'veintidós' : (n == 23 ? 'veintitrés' : (n == 26 ? 'veintiséis' : 'veinti${u[n - 20]}'));
    if (n == 30) return 'treinta';
    return 'treinta y ${u[n - 30]}';
  }
}

/// Dichos de la compu, con mucha variedad y sin repetir los últimos.
class TrucoDichos {
  static final _r = Random();
  static final Map<String, List<int>> _last = {};

  static const envido = [
    'Envido.', 'Envido, a ver qué tenés.', 'Tengo algo para contar… ¡envido!', 'Envido, y no me mires así.', 'Me pica la mano: ¡envido!',
    'Envido, que vengo perfumado.', 'A ver esos tantos… ¡envido!', 'Envido, de una.', '¿Cuánto tenés? Envido.', 'Envido, pa\' arrancar.',
    'Envido, y que hable la baraja.', 'Envido, despacito nomás.',
  ];
  static const envidoEnvido = ['¡Envido envido!', 'Envido sobre envido.', 'Te subo: ¡envido!', 'Envido y otro envido más.', '¡Envido envido, compañero!', 'No me achico: ¡envido envido!'];
  static const realEnvido = [
    '¡Real envido!', 'Real envido, y que Dios reparta suerte.', 'Real envido, ¿te animás?', 'Vamos fuerte: ¡real envido!', 'Real envido, no me tiembla el pulso.',
    '¡Real envido, compañero!', 'Real envido, y miralas bien.', '¡Real envido, que estoy inspirado!',
  ];
  static const faltaEnvido = ['¡Falta envido!', '¡Falta envido y que se termine!', 'Todo o nada: ¡falta envido!', '¡Falta envido, a cara de perro!', 'Me la juego: ¡falta envido!', '¡Falta envido, y a otra cosa!'];
  static const truco = [
    '¡Truco!', '¡Truco, y no me hagas esperar!', 'Acá hay olor a truco… ¡truco!', '¡Truco! ¿Querés o te vas?', '¡Truco, mi amigo!', 'Que no se diga: ¡truco!',
    '¡Truco! Mirá que vengo armado.', 'Ahí va: ¡truco!', '¡Truco, y que se escuche!', 'Esta mano es mía: ¡truco!', '¡Truco! A ver si tenés agallas.',
    '¡Truco, che!', 'Con estas cartas… ¡truco!', '¡Truco, y pensalo bien!',
  ];
  static const retruco = [
    '¡Quiero retruco!', '¡Retruco, y con ganas!', '¿Truco a mí? ¡Quiero retruco!', '¡Quiero retruco, que no se diga!', 'Subo la apuesta: ¡quiero retruco!',
    '¡Quiero retruco! Acá no se arruga nadie.', '¡Retruco, y agarrate!', '¡Quiero retruco, mi viejo!',
  ];
  static const valeCuatro = ['¡Quiero vale cuatro!', '¡Vale cuatro, y que tiemble la mesa!', '¡Quiero vale cuatro! Esta la gano yo.', '¡Vale cuatro, a todo o nada!', '¡Quiero vale cuatro! ¿Te la bancás?', '¡Vale cuatro, y se terminó la discusión!'];
  static const quiero = ['¡Quiero!', 'Quiero, dale.', 'Quiero, a ver qué tenés.', '¡Quiero y vamos!', 'Quiero, no me asustás.', 'Bueno… quiero.', 'Quiero, que de esta no me voy.', '¡Quiero, faltaba más!', 'Quiero, y mirá que no me la creo.'];
  static const noQuiero = ['No quiero.', 'No quiero, andá nomás.', 'Esta no, no quiero.', 'No quiero, te la regalo.', 'Paso… no quiero.', 'Mmm… no quiero.', 'No quiero, la próxima te agarro.', 'No quiero, disfrutala.'];
  static const mazo = ['Me voy al mazo.', 'Al mazo, esta no es mi mano.', 'Me voy, me voy al mazo.', 'Mazo, que vengan cartas mejores.', 'Me voy al mazo, sin rencores.'];
  static const sonBuenas = ['Son buenas.', 'Son buenas, son buenas.', 'Buenas son.', 'Son buenas… qué le vamos a hacer.', 'Son buenas, ganaste esa.'];
  static const mejores = ['Las mías son mejores: {n}.', '{n}, son mejores.', '{n}, y gano yo.', 'Tengo {n}, son mejores.', '¡{n}! Las mías son mejores.'];
  static const primero = ['Tengo {n}.', '{n}.', '{n} de mano.', 'Tengo {n}, a ver.'];

  // la compu descubre una mentira, o ya conoce al rival
  static const descubiertoTruco = [
    '¡Ya te conozco, mentiroso!', '¿Con eso cantabas truco? Te tengo junado.', '¡Mirá lo que tenía! Puro humo.',
    'Truco con nada… ¡qué caradura!', 'Me la anoto: la próxima te digo quiero sin pensarlo.', 'Se te vio la hilacha.',
    'Así que cantabas con nada… Tomo nota.', '¡Mentiroso! Esa no me la olvido.',
  ];
  static const descubiertoEnvido = [
    '¿Envido con eso? Te tengo calado.', 'Cantaste envido con poquito, ¿eh? Me acuerdo.', 'Ese envido era de mentira, ya lo sé.',
    '¡Qué envido flojito! La próxima te lo quiero.',
  ];
  static const flor = ['¡Flor!', '¡Flor, flor!', 'Tengo flor.', '¡Flor! Y se terminó el envido.', 'Flor, compañero.'];
  static const achico = ['Yo también tengo flor.', 'Flor y flor: tres y tres.', '¡Yo también tengo flor!', 'Flor acá también, quedamos tres y tres.'];
  static const contraflor = ['¡Contraflor!', '¡Contraflor, compañero!', 'Tengo flor y te digo: ¡contraflor!', '¡Contraflor, a ver quién la tiene más grande!'];
  static const contraflorResto = ['¡Contraflor al resto!', '¡Contraflor al resto, y que sea lo que Dios quiera!', 'Todo o nada: ¡contraflor al resto!'];
  static const noTeCreo = [
    'Quiero, que a vos no te creo nada.', '¡Quiero! Ya te conozco.', 'Quiero, vos siempre mentís.', 'Quiero, a ver si esta vez tenés algo.',
    'Dale, quiero. No me asustás más.', 'Quiero, que de vos no me fío.',
  ];
  static const respeto = [
    'No quiero, que vos cuando cantás, tenés.', 'No quiero, con vos no me hago el vivo.', 'Andá, no quiero. Vos no mentís.', 'No quiero, te creo.',
  ];

  static String pick(String key, List<String> list) {
    final used = _last[key] ??= [];
    var k = _r.nextInt(list.length);
    for (var t = 0; t < 6 && used.contains(k); t++) {
      k = _r.nextInt(list.length);
    }
    used.add(k);
    if (used.length > min(4, list.length - 1)) used.removeAt(0);
    return list[k];
  }
}
