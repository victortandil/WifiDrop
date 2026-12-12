import 'arcade.dart';
import 'arcade_bombs.dart';
import 'arcade_climb.dart';
import 'arcade_race.dart';
import 'arcade_ships.dart';
import 'arcade_tanks.dart';

/// Juegos de acción disponibles.
const arcadeTypes = ['tank', 'bomb', 'ship', 'race', 'climb'];

/// (Circo y Motos se quitaron: una partida vieja de esos se abre como carrera.)
Arcade makeArcade(String type) => switch (type) {
      'tank' => TanksGame(),
      'bomb' => BombsGame(),
      'ship' => ShipsGame(),
      'climb' => ClimbGame(),
      _ => RaceGame(),
    };
