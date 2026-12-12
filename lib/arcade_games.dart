import 'arcade.dart';
import 'arcade_bombs.dart';
import 'arcade_circus.dart';
import 'arcade_climb.dart';
import 'arcade_moto.dart';
import 'arcade_race.dart';
import 'arcade_ships.dart';
import 'arcade_tanks.dart';

/// Juegos de acción disponibles (tipo → nombre).
const arcadeTypes = ['tank', 'bomb', 'ship', 'race', 'climb', 'circus', 'moto'];

Arcade makeArcade(String type) => switch (type) {
      'tank' => TanksGame(),
      'bomb' => BombsGame(),
      'ship' => ShipsGame(),
      'race' => RaceGame(),
      'climb' => ClimbGame(),
      'circus' => CircusGame(),
      _ => MotoGame(),
    };
