/// Baraja española: id 0..47, palo = id ~/ 12 (0 espadas, 1 bastos, 2 oros, 3 copas),
/// número = id % 12 + 1 (1..12). El juego elige qué números usa (sin 8 y 9 en la de 40).
const spanishSuits = ['espadas', 'bastos', 'oros', 'copas'];
int esNumber(int id) => id % 12 + 1;
int esSuit(int id) => id ~/ 12;
String esName(int id) => '${esNumber(id)} de ${spanishSuits[esSuit(id)]}';

/// La baraja de 40 (sin 8 ni 9).
List<int> spanishDeck40() => [for (var i = 0; i < 48; i++) if (esNumber(i) != 8 && esNumber(i) != 9) i];
