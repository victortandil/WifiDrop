/// Versión de WiFiDrop. Debe coincidir con `version:` de pubspec.yaml (la compilación lo verifica).
const appVersion = '2.156.0';

/// Funciones que este dispositivo entiende. Se anuncian a los demás para no usar
/// algo que el otro no tiene (por ejemplo, si quedó con una versión vieja).
const appCaps = <String>['text', 'files', 'cancel', 'clip', 'folders', 'hello', 'preview', 'resume', 'voice', 'tls', 'pair', 'browse', 'ring', 'notif', 'autoclip', 'remote', 'screen', 'status', 'print', 'talk', 'open', 'show', 'mirror', 'clean', 'react', 'games', 'tetris', 'pacman', 'tutti', 'arcade', 'power', 'quiz', 'chess', 'board4', 'minesoli', 'poker', 'espanola', 'truco', 'conga', 'doble', 'generala', 'tactica', 'find', 'notes', 'speed', 'far', 'call', 'locate', 'sort', 'cast', 'watch', 'gems', 'msgop', 'upd'];

/// Lo que entiende cualquier versión anterior a 1.3 (que todavía no anunciaba nada).
const legacyCaps = <String>['text', 'files'];

/// Versión mínima con la que se puede intercambiar (por debajo, no es compatible).
const minCompatibleVersion = '0.2.0';

/// Compara versiones tipo "1.10.2": negativo si a < b, 0 si son iguales, positivo si a > b.
int compareVersions(String a, String b) {
  List<int> parts(String v) =>
      v.split(RegExp(r'[.+\-]')).take(3).map((x) => int.tryParse(x) ?? 0).toList()..addAll([0, 0, 0]);
  final pa = parts(a), pb = parts(b);
  for (var i = 0; i < 3; i++) {
    if (pa[i] != pb[i]) return pa[i] - pb[i];
  }
  return 0;
}

/// Nombre legible de las funciones, para los avisos.
const capNames = {
  'clip': 'portapapeles',
  'folders': 'carpetas',
  'cancel': 'cancelar envíos',
  'hello': 'conexión por IP',
  'preview': 'vista previa',
  'resume': 'reanudar envíos',
  'voice': 'notas de voz',
  'tls': 'cifrado',
  'pair': 'emparejamiento',
  'browse': 'explorar carpetas',
  'ring': 'hacer sonar',
  'notif': 'notificaciones en la PC',
  'autoclip': 'portapapeles automático',
  'remote': 'control desde el celular',
  'screen': 'ver la pantalla de la PC',
  'status': 'batería del celular en la PC',
  'print': 'imprimir desde el celular',
  'talk': 'walkie-talkie',
  'open': 'abrir en la PC',
  'show': 'presentación de fotos',
  'mirror': 'espejo del celular',
  'clean': 'limpieza a distancia',
  'react': 'reacciones y respuestas',
  'games': 'juegos en el chat',
  'power': 'apagar o suspender la PC',
  'find': 'buscar archivos de la PC',
  'notes': 'notas compartidas',
  'speed': 'medir la conexión',
  'far': 'conectar desde lejos',
  'call': 'llamadas de voz y video',
  'locate': 'pedir la ubicación',
  'cast': 'compartir lo que suena',
  'watch': 'ver videos juntos',
};

/// Capacidades que son juegos: en los avisos se nombran todas juntas como «juegos nuevos».
const gameCaps = {'tetris', 'pacman', 'tutti', 'arcade', 'quiz', 'chess', 'board4', 'minesoli', 'poker', 'espanola', 'truco', 'conga', 'doble', 'generala', 'tactica', 'sort', 'gems'};
