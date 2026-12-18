// Revisión visual: dibuja las pantallas principales en tamaño celular y PC,
// guarda capturas y junta los errores de diseño (desbordes, textos que no entran, etc.).
import 'dart:convert';
import 'dart:math';
import 'dart:ui' show PictureRecorder;
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wifidrop/looks.dart';
import 'package:wifidrop/notes.dart';
import 'package:wifidrop/notes_board.dart';
import 'package:wifidrop/speed_page.dart';
import 'package:wifidrop/find_page.dart';
import 'package:wifidrop/chat_page.dart';
import 'package:wifidrop/inbox_page.dart';
import 'package:wifidrop/main.dart';
import 'package:wifidrop/settings_page.dart';
import 'package:wifidrop/state.dart';
import 'package:wifidrop/stats.dart';
import 'package:wifidrop/stats_page.dart';
import 'package:wifidrop/sync_page.dart';
import 'package:wifidrop/transfer.dart';
import 'package:wifidrop/walkie_page.dart';
import 'package:wifidrop/tools_page.dart';
import 'package:wifidrop/games.dart';
import 'package:wifidrop/game_fx.dart';
import 'package:wifidrop/game_page.dart';
import 'package:wifidrop/tetris_page.dart';
import 'package:wifidrop/pacman_page.dart';
import 'package:wifidrop/games_page.dart';
import 'package:wifidrop/arcade.dart';
import 'package:wifidrop/arcade_games.dart';
import 'package:wifidrop/arcade_page.dart';
import 'package:wifidrop/board4_page.dart';
import 'package:wifidrop/chess_page.dart';
import 'package:wifidrop/mines_page.dart';
import 'package:wifidrop/poker_page.dart';
import 'package:wifidrop/escoba_page.dart';
import 'package:wifidrop/truco_page.dart';
import 'package:wifidrop/conga_page.dart';
import 'package:wifidrop/doble_page.dart';
import 'package:wifidrop/generala_page.dart';
import 'package:wifidrop/tactica_page.dart';
import 'package:wifidrop/solitaire_page.dart';
import 'package:wifidrop/gondola_page.dart';
import 'package:wifidrop/diamantes_page.dart';
import 'package:wifidrop/trivia_page.dart';
import 'package:wifidrop/tutti_page.dart';
import 'package:wifidrop/game_ai.dart';
import 'package:wifidrop/remote_desktop_page.dart';
import 'package:wifidrop/cleaner_page.dart';
import 'package:wifidrop/diagnostics_page.dart';
import 'package:wifidrop/slideshow.dart';
import 'package:wifidrop/duplicates_page.dart';
import 'package:wifidrop/clip_history.dart';
import 'package:wifidrop/groups.dart';

final problems = <String>[];

Future<void> _font(String family, String path) async {
  final f = File(path);
  if (!f.existsSync()) return;
  final l = FontLoader(family)..addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())));
  await l.load();
}

void main() {
  setUpAll(() async {
    GameAudio.disabled = true;
    TetrisPage.demo = true;
    PacmanPage.demo = '1';
    TestWidgetsFlutterBinding.ensureInitialized();
    final tmp = Directory.systemTemp.createTempSync('wd_ui');
    PathProviderPlatform.instance = _FakePaths(tmp.path);
    SharedPreferences.setMockInitialValues({'themeMode': 'dark', 'name': 'Mi celular'});
    final root = Platform.environment['FLUTTER_ROOT'] ?? '';
    final fonts = '$root/bin/cache/artifacts/material_fonts';
    await _font('Roboto', '$fonts/Roboto-Regular.ttf');
    await _font('Roboto', '$fonts/Roboto-Medium.ttf');
    await _font('Roboto', '$fonts/Roboto-Bold.ttf');
    await _font('MaterialIcons', '$fonts/MaterialIcons-Regular.otf');

    appState = AppState();
    await appState.init(DeviceType.phone);
    client = TransferClient(appState);
    server = TransferServer(appState);
    final pc = Peer(
      id: 'pc1',
      name: 'Victor PC',
      type: DeviceType.desktop,
      ip: '192.168.0.10',
      port: 53318,
      version: '2.8.0',
      caps: const ['text', 'files', 'cancel', 'clip', 'folders', 'hello', 'preview', 'resume', 'voice', 'tls', 'pair',
        'browse', 'ring', 'notif', 'autoclip', 'remote', 'screen', 'status', 'print', 'talk'],
      tlsPort: 53320,
      fp: 'x',
    );
    appState.upsertPeer(pc);
    appState.upsertPeer(Peer(id: 'ph2', name: 'Celular de Ana con nombre largo', type: DeviceType.phone, version: '2.5.0'));
    appState.upsertPeer(Peer(id: 'tb3', name: 'Tablet', type: DeviceType.tablet, version: '2.8.0'));
    appState.paired['pc1'] = {'fp': 'x', 'key': 'k', 'name': 'Victor PC'};
    appState.chats['pc1'] = [
      ChatMessage('¡Hola! ¿Me pasás las fotos del viaje?', mine: false, at: DateTime.now().subtract(const Duration(days: 1))),
      ChatMessage('Sí, ahora te las mando 👍', mine: true),
      ChatMessage('😂🎉', mine: false),
      ChatMessage('Mirá este link: https://github.com/victortandil/wifidrop/releases y avisame si anda', mine: true,
          reactions: {'Victor PC': '👍', 'me': '❤️'}),
      ChatMessage('Anda perfecto 🎉', mine: false, replyTo: {'id': 'x', 'text': 'Mirá este link y avisame si anda', 'from': 'Mi celular'}),
      ChatMessage('Clave del WiFi: casa2026', mine: false, pinned: true),
    ];
    appState.chats['g:fam'] = [
      ChatMessage('¿Quién trae el postre?', mine: false, from: 'Ana'),
      ChatMessage('Yo llevo helado 🍨', mine: true, reactions: {'Ana': '😂', 'Tablet': '👍'}),
      ChatMessage('🎤 Nota de voz', mine: false, from: 'Tablet', audio: '/no/existe.m4a', ms: 4200),
    ];
    appState.addInbox(InboxItem.file(pc, '${tmp.path}/IMG_20260904_181045.jpg', 'IMG_20260904_181045.jpg', 3400000));
    appState.addInbox(InboxItem.file(pc, '${tmp.path}/Presupuesto final versión 3 corregida.pdf',
        'Presupuesto final versión 3 corregida.pdf', 820000));
    appState.addInbox(InboxItem.text(pc, 'Texto de prueba con varias palabras para ver cómo corta'));
    Groups.save('Familia', [pc, appState.peers['tb3']!]);
    UsageStats.recordSent(pc, 250000000, 34);
    UsageStats.recordReceived(pc, 1200000000, 120);
  });

  final sizes = {'celular': const Size(360, 780), 'chico': const Size(320, 640), 'pc': const Size(1280, 800)};

  Future<void> shot(WidgetTester t, String name, Size size, Future<void> Function(NavigatorState nav) open) async {
    t.view.physicalSize = size * 2;
    t.view.devicePixelRatio = 2;
    final old = FlutterError.onError;
    FlutterError.onError = (d) {
      final msg = d.exceptionAsString().split('\n').where((l) => l.trim().isNotEmpty).take(2).join(' | ');
      final where = d.informationCollector?.call().map((e) => e.toString()).firstWhere(
            (s) => s.contains('lib/'),
            orElse: () => '',
          );
      problems.add('[$name] $msg ${where ?? ''}');
    };
    try {
      await t.pumpWidget(const WiFiDropApp());
      await t.pump(const Duration(milliseconds: 300));
      final nav = t.state<NavigatorState>(find.byType(Navigator).first);
      await open(nav);
      await t.pump(const Duration(milliseconds: 800));
      await t.pump(const Duration(milliseconds: 800));
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/$name.png'));
    } catch (e) {
      problems.add('[$name] FALLÓ: ${'$e'.split('\n').first}');
    } finally {
      FlutterError.onError = old;
      // cerrar todo para la próxima captura
      await t.pumpWidget(const SizedBox());
      await t.pump();
    }
  }

  for (final e in sizes.entries) {
    final s = e.value, k = e.key;
    testWidgets('inicio $k', (t) => shot(t, '${k}_1_inicio', s, (_) async {}));
    testWidgets('notas $k', (t) => shot(t, '${k}_1_notas', s, (_) async {
          Notes.merge([
            {'id': 'n1', 'text': 'Comprar pan y leche 🥖🥛', 'color': 0xFFFFF176, 'font': 'mano', 'size': 18, 'bold': false, 'italic': false, 'under': false, 'x': .05, 'y': .08, 'rot': -.03, 'by': 'Ana', 'editedBy': 'Ana', 'at': 1, 'z': 1, 'replies': [{'by': 'Victor', 'text': 'Listo', 'at': 2}], 'deleted': false},
            {'id': 'n2', 'text': 'Reunión a las 18', 'color': 0xFFF48FB1, 'font': 'marcador', 'size': 22, 'bold': true, 'italic': false, 'under': true, 'x': .9, 'y': .55, 'rot': .04, 'by': 'Victor', 'editedBy': 'Victor', 'at': 3, 'z': 2, 'replies': [], 'deleted': false},
          ]);
          await t.pump();
          await t.pump(const Duration(milliseconds: 500));
          await t.pump(const Duration(milliseconds: 500));
          if (NoteSpots.obstacles.isEmpty || NoteSpots.origin == Offset.zero) {
            problems.add('[notas $k] obstáculos ${NoteSpots.obstacles.length}, origen ${NoteSpots.origin}');
          }
        }));
    testWidgets('notasocultas $k', (t) => shot(t, '${k}_1_notas_ocultas', s, (_) async {
          await Notes.setShown(false);
          await t.pump();
        }));
    testWidgets('sinequipos $k', (t) async {
      final saved = Map.of(appState.peers);
      appState.peers.clear();
      await shot(t, '${k}_1_sin_equipos', s, (_) async {
        await Notes.setShown(true);
        await t.pump();
      });
      appState.peers.addAll(saved);
    });
    testWidgets('notaeditor $k', (t) => shot(t, '${k}_1_nota_editor', s, (_) async {
          await t.tap(find.byIcon(Icons.post_add_rounded));
          await t.pump(const Duration(milliseconds: 400));
          await t.enterText(find.byType(TextField).last, 'Hola familia 👋');
        }));
    testWidgets('temas $k', (t) => shot(t, '${k}_1_temas', s, (nav) async {
          nav.push(MaterialPageRoute(builder: (_) => const ThemesDemo()));
          await t.pump(const Duration(milliseconds: 400));
          await t.runAsync(() => Future<void>.delayed(const Duration(seconds: 2)));
          await t.pump();
        }));
    testWidgets('notaestilos $k', (t) => shot(t, '${k}_1_nota_estilos', s, (nav) async {
          nav.push(MaterialPageRoute(builder: (_) => const NoteStylesDemo()));
          await t.pump(const Duration(milliseconds: 400));
          await t.runAsync(() => Future<void>.delayed(const Duration(seconds: 2)));
          await t.pump();
        }));
    testWidgets('velocidad $k', (t) => shot(t, '${k}_18_velocidad', s, (nav) async {
          nav.push(MaterialPageRoute(builder: (_) => const SpeedPage()));
        }));
    testWidgets('buscarpc $k', (t) => shot(t, '${k}_19_buscar_pc', s, (nav) async {
          nav.push(MaterialPageRoute(builder: (_) => const RemoteFindPage()));
        }));
    testWidgets('panel $k', (t) => shot(t, '${k}_2_panel_envio', s, (_) async {
          await t.tap(find.textContaining('Victor PC').first);
        }));
    testWidgets('chat $k', (t) => shot(t, '${k}_3_chat', s, (nav) async {
          nav.push(MaterialPageRoute(builder: (_) => const ChatPage(peerId: 'pc1')));
        }));
    testWidgets('emojis $k', (t) => shot(t, '${k}_4_emojis', s, (nav) async {
          nav.push(MaterialPageRoute(builder: (_) => const ChatPage(peerId: 'pc1')));
          await t.pump();
          await t.pump(const Duration(milliseconds: 600));
          await t.tap(find.byIcon(Icons.emoji_emotions_outlined, skipOffstage: false).last, warnIfMissed: false);
        }));
    testWidgets('bandeja $k', (t) => shot(t, '${k}_5_bandeja', s, (nav) async {
          nav.push(MaterialPageRoute(builder: (_) => const InboxPage()));
        }));
    testWidgets('ajustes $k', (t) => shot(t, '${k}_6_ajustes', s, (nav) async {
          nav.push(MaterialPageRoute(builder: (_) => SettingsPage(onRename: () async {})));
        }));
    testWidgets('estadisticas $k', (t) => shot(t, '${k}_7_estadisticas', s, (nav) async {
          nav.push(MaterialPageRoute(builder: (_) => const StatsPage()));
        }));
    testWidgets('walkie $k', (t) => shot(t, '${k}_9_walkie', s, (nav) async {
          nav.push(MaterialPageRoute(builder: (_) => WalkiePage(peer: appState.peers['pc1']!)));
        }));
    testWidgets('herramientas $k', (t) => shot(t, '${k}_10_herramientas', s, (nav) async {
          nav.push(MaterialPageRoute(builder: (_) => const ToolsPage()));
        }));
    testWidgets('duplicados $k', (t) => shot(t, '${k}_11_repetidos', s, (nav) async {
          nav.push(MaterialPageRoute(builder: (_) => const DuplicatesPage()));
        }));
    testWidgets('portapapeles $k', (t) => shot(t, '${k}_12_portapapeles', s, (nav) async {
          ClipHistory.add('https://www.ejemplo.com/una/direccion/bastante/larga/para/ver/como/corta');
          ClipHistory.add('Dirección: Av. Siempre Viva 742', from: 'Victor PC');
          nav.push(MaterialPageRoute(builder: (_) => const ClipHistoryPage()));
        }));
    testWidgets('diagnostico $k', (t) => shot(t, '${k}_13_diagnostico', s, (nav) async {
          nav.push(MaterialPageRoute(builder: (_) => const DiagnosticsPage()));
        }));
    testWidgets('presentacion $k', (t) => shot(t, '${k}_14_presentacion_pc', s, (nav) async {
          SlideShow.begin('Celular de Ana');
          nav.push(MaterialPageRoute(builder: (_) => const SlideShowPage()));
        }));
    testWidgets('limpieza $k', (t) => shot(t, '${k}_15_limpieza', s, (nav) async {
          nav.push(MaterialPageRoute(builder: (_) => const CleanerPage()));
          await t.runAsync(() => Future<void>.delayed(const Duration(seconds: 2)));
        }));
    testWidgets('chat grupal $k', (t) => shot(t, '${k}_16_chat_grupal', s, (nav) async {
          Groups.ensure('fam', 'Familia', [('pc1', 'Victor PC'), ('tb3', 'Tablet')]);
          nav.push(MaterialPageRoute(builder: (_) => const ChatPage(peerId: 'g:fam')));
        }));
    testWidgets('tema atardecer $k', (t) => shot(t, '${k}_17_tema_atardecer', s, (nav) async {
          await appState.setColorTheme('atardecer');
          await t.pump(const Duration(milliseconds: 300));
        }));
    testWidgets('volver al tema $k', (t) async => appState.setColorTheme('oceano'));
    testWidgets('juegos $k', (t) => shot(t, '${k}_18_juegos', s, (nav) async {
          final ttt = Game(type: 'ttt', a: appState.me.id, b: 'pc1', aName: 'Yo', bName: 'Victor PC');
          ttt.play(appState.me.id, 4);
          ttt.play('pc1', 0);
          final c4 = Game(type: 'c4', a: 'pc1', b: appState.me.id, aName: 'Victor PC', bName: 'Yo');
          for (final (p, c) in [('pc1', 3), (appState.me.id, 3), ('pc1', 4)]) {
            c4.play(p, c);
          }
          appState.chats['pc1'] = [
            ChatMessage('🎮 Ta-te-ti', mine: true, game: ttt.toJson()),
            ChatMessage('🎮 Cuatro en línea', mine: false, game: c4.toJson()),
          ];
          nav.push(MaterialPageRoute(builder: (_) => const ChatPage(peerId: 'pc1')));
        }));
    testWidgets('juegos nuevos $k', (t) => shot(t, '${k}_19_juegos2', s, (nav) async {
          final me = appState.me.id;
          final dam = Game(type: 'dam', a: me, b: 'pc1', aName: 'Yo', bName: 'Victor PC');
          dam.play(me, 42 * 64 + 33);
          dam.play('pc1', 21 * 64 + 28);
          final bn = Game(type: 'bn', a: 'pc1', b: me, aName: 'Victor PC', bName: 'Yo', sec: Game.randomFleet());
          bn.board[64 + 10] = 'o';
          bn.board[3] = 'x';
          bn.board[4] = 'o';
          bn.turn = me;
          final ah = Game(type: 'ahg', a: 'pc1', b: me, aName: 'Victor PC', bName: 'Yo')..setWord('CARPINCHO');
          ah.board = ['C', '', '', '', '', '', 'C', '', ''];
          ah.x = {'used': 'CEZ', 'err': 2};
          appState.chats['pc1'] = [
            ChatMessage('🎮 Damas', mine: true, game: dam.toJson()),
            ChatMessage('🎮 Batalla naval', mine: false, game: bn.toJson()),
            ChatMessage('🎮 Ahorcado', mine: false, game: Game.wire(ah.toJson())),
          ];
          nav.push(MaterialPageRoute(builder: (_) => const ChatPage(peerId: 'pc1')));
        }));
    testWidgets('damas $k', (t) => shot(t, '${k}_20_damas', s, (nav) async {
          final me = appState.me.id;
          final dam = Game(type: 'dam', a: me, b: 'pc1', aName: 'Yo', bName: 'Victor PC');
          dam.play(me, 42 * 64 + 33);
          dam.play('pc1', 21 * 64 + 28);
          dam.play(me, 44 * 64 + 35);
          dam.play('pc1', 17 * 64 + 26);
          appState.chats['pc1'] = [ChatMessage('🎮 Damas', mine: true, game: dam.toJson())];
          nav.push(MaterialPageRoute(builder: (_) => const ChatPage(peerId: 'pc1')));
        }));
    for (final type in ['ttt', 'c4', 'ppt', 'dam', 'bn', 'ahg']) {
      testWidgets('pantalla de juego $type $k', (t) => shot(t, '${k}_21_juego_$type', s, (nav) async {
            final me = appState.me.id;
            final g = Game(type: type, a: me, b: 'pc1', aName: 'Yo', bName: 'Victor PC');
            switch (type) {
              case 'ttt':
                for (final (p, c) in [(me, 4), ('pc1', 0), (me, 2), ('pc1', 8), (me, 6)]) {
                  g.play(p, c);
                }
              case 'c4':
                for (final (p, c) in [(me, 3), ('pc1', 3), (me, 4), ('pc1', 2), (me, 5)]) {
                  g.play(p, c);
                }
              case 'ppt':
                g.play('pc1', 0);
              case 'dam':
                g.play(me, 42 * 64 + 33);
                g.play('pc1', 21 * 64 + 28);
                g.play(me, 44 * 64 + 35);
              case 'bn':
                g.sec = Game.randomFleet();
                g.board[64 + 10] = 'o';
                g.board[64 + 20] = 's';
                g.board[64 + 21] = 's';
                g.board[64 + 33] = 'x';
                g.board[5] = 'x';
                g.board[9] = 'o';
              case 'ahg':
                final h = Game(type: 'ahg', a: 'pc1', b: me, aName: 'Victor PC', bName: 'Yo')..setWord('DULCE DE LECHE');
                for (final l in 'EZLQ'.split('')) {
                  h.play(me, l.codeUnitAt(0));
                  h.sec = 'DULCE DE LECHE';
                  h.resolve('pc1');
                }
                h.sec = null;
                final msg = ChatMessage('🎮 Ahorcado', mine: false, game: h.toJson());
                appState.chats['pc1'] = [msg];
                nav.push(MaterialPageRoute(builder: (_) => GamePage(peerId: 'pc1', mid: msg.id)));
                return;
            }
            final msg = ChatMessage('🎮 ${g.title}', mine: true, game: g.toJson());
            appState.chats['pc1'] = [msg];
            nav.push(MaterialPageRoute(builder: (_) => GamePage(peerId: 'pc1', mid: msg.id)));
          }));
    }
    testWidgets('tetris $k', (t) => shot(t, '${k}_22_tetris', s, (nav) async {
          final g = Game(type: 'tet', a: appState.me.id, b: 'pc1', aName: 'Yo', bName: 'Victor PC');
          final msg = ChatMessage('🎮 Tetris', mine: true, game: g.toJson());
          appState.chats['pc1'] = [msg];
          nav.push(MaterialPageRoute(builder: (_) => TetrisPage(peerId: 'pc1', mid: msg.id)));
        }));
    testWidgets('juegos lista $k', (t) => shot(t, '${k}_23_juegos_lista', s, (nav) async {
          nav.push(MaterialPageRoute(builder: (_) => const GamesPage()));
        }));
    testWidgets('pacman $k', (t) => shot(t, '${k}_24_pacman', s, (nav) async {
          PacmanPage.demo = '1';
          nav.push(MaterialPageRoute(builder: (_) => const PacmanPage(peerId: 'cpu', mid: '', solo: true)));
        }));
    testWidgets('pacman de a tres $k', (t) => shot(t, '${k}_24b_pacman_grupo', s, (nav) async {
          PacmanPage.demo = '3';
          nav.push(MaterialPageRoute(builder: (_) => const PacmanPage(peerId: 'cpu', mid: '', solo: true)));
        }));
    testWidgets('solo contra la compu $k', (t) => shot(t, '${k}_25_solo_damas', s, (nav) async {
          final g = Game(type: 'dam', a: appState.me.id, b: cpuId, aName: 'Yo', bName: cpuName);
          g.play(appState.me.id, 42 * 64 + 33);
          g.play(cpuId, 21 * 64 + 28);
          final msg = ChatMessage('🎮 Damas', mine: true, game: g.toJson());
          nav.push(MaterialPageRoute(builder: (_) => GamePage(peerId: cpuId, mid: msg.id, local: msg)));
        }));
    for (final mode in ['play', 'results']) {
      testWidgets('tutti $mode $k', (t) => shot(t, '${k}_26_tutti_$mode', s, (nav) async {
            TuttiPage.demo = mode;
            nav.push(MaterialPageRoute(builder: (_) => const TuttiPage(peerId: 'cpu', mid: '', solo: true)));
          }));
    }
    for (final mode in ['', '2', '4', '2a', '4a']) {
      testWidgets('ajedrez $mode $k', (t) => shot(t, '${k}_28_chess${mode.isEmpty ? '_setup' : mode}', s, (nav) async {
            ChessPage.demo = mode;
            nav.push(MaterialPageRoute(builder: (_) => const ChessPage(peerId: 'cpu', mid: '', solo: true)));
          }));
    }
    for (final mode in ['', '1', 'b']) {
      testWidgets('tactica $mode $k', (t) => shot(t, '${k}_38_tactica_${mode.isEmpty ? 'setup' : mode}', s, (nav) async {
            TacticaPage.demo = mode;
            nav.push(MaterialPageRoute(builder: (_) => const TacticaPage(peerId: 'cpu', mid: '', solo: true)));
          }));
    }
    for (final mode in ['', '1', '2', '3', '4']) {
      testWidgets('generala $mode $k', (t) => shot(t, '${k}_37_generala_${mode.isEmpty ? 'setup' : mode}', s, (nav) async {
            GeneralaPage.demo = mode;
            nav.push(MaterialPageRoute(builder: (_) => const GeneralaPage(peerId: 'cpu', mid: '', solo: true)));
          }));
    }
    for (final mode in ['', '2', '4', 'o']) {
      testWidgets('doble $mode $k', (t) => shot(t, '${k}_36_doble_${mode.isEmpty ? 'setup' : mode}', s, (nav) async {
            DoblePage.demo = mode;
            nav.push(MaterialPageRoute(builder: (_) => const DoblePage(peerId: 'cpu', mid: '', solo: true)));
          }));
    }
    for (final mode in ['', '2', '4', 'r']) {
      testWidgets('conga $mode $k', (t) => shot(t, '${k}_35_conga_${mode.isEmpty ? 'setup' : mode}', s, (nav) async {
            CongaPage.demo = mode;
            nav.push(MaterialPageRoute(builder: (_) => const CongaPage(peerId: 'cpu', mid: '', solo: true)));
          }));
    }
    for (final mode in ['', '2', '4', 'c']) {
      testWidgets('truco $mode $k', (t) => shot(t, '${k}_34_truco_${mode.isEmpty ? 'setup' : mode}', s, (nav) async {
            TrucoPage.demo = mode;
            nav.push(MaterialPageRoute(builder: (_) => const TrucoPage(peerId: 'cpu', mid: '', solo: true)));
          }));
    }
    for (final mode in ['', '2', '4', 'r', 'k']) {
      testWidgets('escoba $mode $k', (t) => shot(t, '${k}_33_escoba_${mode.isEmpty ? 'setup' : mode}', s, (nav) async {
            EscobaPage.demo = mode;
            nav.push(MaterialPageRoute(builder: (_) => const EscobaPage(peerId: 'cpu', mid: '', solo: true)));
          }));
    }
    for (final mode in ['', 'h', 'hs', 'd']) {
      testWidgets('poker $mode $k', (t) => shot(t, '${k}_32_poker_${mode.isEmpty ? 'setup' : mode}', s, (nav) async {
            PokerPage.demo = mode;
            nav.push(MaterialPageRoute(builder: (_) => const PokerPage(peerId: 'cpu', mid: '', solo: true)));
          }));
    }
    for (final mode in ['', '2', '4', 'c', 'x']) {
      testWidgets('mines $mode $k', (t) => shot(t, '${k}_30_mines_${mode.isEmpty ? 'setup' : mode}', s, (nav) async {
            MinesPage.demo = mode;
            nav.push(MaterialPageRoute(builder: (_) => const MinesPage(peerId: 'cpu', mid: '', solo: true)));
          }));
    }
    for (final mode in ['', '1', '5']) {
      testWidgets('gondola $mode $k', (t) => shot(t, '${k}_41_gondola_${mode.isEmpty ? 'setup' : mode}', s, (nav) async {
            GondolaPage.demo = mode;
            nav.push(MaterialPageRoute(builder: (_) => const GondolaPage(peerId: 'cpu', mid: '', solo: true)));
          }));
      for (final dm in mode == '' ? [''] : (mode == '1' ? ['1', 'esp', 'ayuda', 'fin'] : ['5', '10'])) {
        testWidgets('diamantes $dm $k', (t) => shot(t, '${k}_42_diamantes_${dm.isEmpty ? 'setup' : (dm == '1' ? 'juego' : (int.tryParse(dm) == null ? dm : 'nivel$dm'))}', s, (nav) async {
              DiamantesPage.demo = dm;
              nav.push(MaterialPageRoute(builder: (_) => const DiamantesPage(peerId: 'cpu', mid: '', solo: true)));
            }));
      }
    }
    for (final mode in ['', '1', '4']) {
      testWidgets('soli $mode $k', (t) => shot(t, '${k}_31_soli_${mode.isEmpty ? 'setup' : mode}', s, (nav) async {
            SolitairePage.demo = mode;
            nav.push(MaterialPageRoute(builder: (_) => const SolitairePage(peerId: 'cpu', mid: '', solo: true)));
          }));
    }
    for (final type in ['dam4', 'lin4']) {
      for (final mode in ['', '2', '4', '4a']) {
        testWidgets('$type $mode $k', (t) => shot(t, '${k}_29_${type}_${mode.isEmpty ? 'setup' : mode}', s, (nav) async {
              Board4Page.demo = mode;
              nav.push(MaterialPageRoute(builder: (_) => Board4Page(type: type, peerId: 'cpu', mid: '', solo: true)));
            }));
      }
    }
    for (final mode in ['setup', 'spin', 'question', 'reveal', 'end', 'sudden']) {
      testWidgets('sabelotodo $mode $k', (t) => shot(t, '${k}_27_quiz_$mode', s, (nav) async {
            TriviaPage.demo = mode;
            nav.push(MaterialPageRoute(builder: (_) => const TriviaPage(peerId: 'cpu', mid: '', solo: true)));
          }));
    }
    for (final type in arcadeTypes) {
      testWidgets('acción $type $k', (t) => shot(t, '${k}_30_$type', s, (nav) async {
            ArcadePage.demo = true;
            ArcadePage.demoPlayers = const ['race', 'climb', 'circus', 'moto'].contains(type) ? 1 : 3;
            nav.push(MaterialPageRoute(builder: (_) => ArcadePage(type: type, peerId: 'cpu', mid: '', solo: true)));
          }));
    }
    testWidgets('sincronizar $k', (t) => shot(t, '${k}_8_sincronizar', s, (nav) async {
          nav.push(MaterialPageRoute(builder: (_) => const SyncPage()));
        }));
  }

  test('teclado del escritorio remoto', () {
    String? k(LogicalKeyboardKey key, String? ch, {bool ctrl = false, bool alt = false, bool shift = false}) {
      final m = RemoteDesktopPageTest.key(key, ch, ctrl: ctrl, alt: alt, shift: shift);
      return m == null ? null : '${m['t']}:${m['k'] ?? m['s']}';
    }
    final checks = {
      'ctrl+c': k(LogicalKeyboardKey.keyC, 'c', ctrl: true) == 'k:ctrl+c',
      'letra': k(LogicalKeyboardKey.keyA, 'a') == 'txt:a',
      'ñ': k(LogicalKeyboardKey.semicolon, 'ñ') == 'txt:ñ',
      'AltGr+2 (@)': k(LogicalKeyboardKey.digit2, '@', ctrl: true, alt: true) == 'txt:@',
      'enter': k(LogicalKeyboardKey.enter, '\r') == 'k:enter',
      'flecha': k(LogicalKeyboardKey.arrowLeft, null) == 'k:left',
      'shift solo': k(LogicalKeyboardKey.shiftLeft, null) == null,
      'alt+f4': k(LogicalKeyboardKey.f4, null, alt: true) == 'k:alt+f4',
      'espacio': k(LogicalKeyboardKey.space, ' ') == 'txt: ',
    };
    for (final e in checks.entries) {
      if (!e.value) problems.add('[teclado] falla: ${e.key}');
    }
  });

  test('juegos de acción: arranques y ajustes', () {
    // escaladores: quieto al empezar no se cae
    final cl = makeArcade('climb')..local = 'yo';
    cl.start(['yo'], 5);
    for (var i = 0; i < 90; i++) {
      cl.update(1 / 30);
    }
    if ((cl.lives['yo'] ?? 0) != 3) problems.add('[climb] se cae al empezar (vidas ${cl.lives['yo']})');
    // tanques: las mejoras caen en lugares a los que se llega
    final tk = makeArcade('tank')..local = 'yo';
    for (var seed = 0; seed < 30; seed++) {
      tk.start(['yo'], seed);
      final snap = tk.snapshot();
      final tiles = '${snap['T']}';
      for (var i = 0; i < 40; i++) {
        tk.update(1 / 30);
      }
      for (final pw in (tk.snapshot()['P'] as List)) {
        final x = ((pw as List)[0] as num).floor(), y = (pw[1] as num).floor();
        final t = tiles[y * 13 + x];
        if (t != '0' && t != '4') problems.add('[tank] mejora sobre casilla $t');
      }
    }
  });

  test('juegos de acción: 90 s con jugadores al azar', () {
    for (final type in arcadeTypes) {
      for (final n in [1, 3]) {
        final ids = ['yo', 'b', 'c'].take(n).toList();
        final rnd = Random(n * 31 + type.length);
        final g = makeArcade(type)..local = 'yo';
        try {
          g.start(ids, 1234);
          final guest = makeArcade(type)..local = 'b';
          if (!g.shared) guest.start(ids, 1234);
          var frames = 0;
          for (var t = 0.0; t < 90 && !g.over && !g.finished('yo'); t += 1 / 30) {
            if (frames % 15 == 0) {
              for (final id in ids) {
                final p = g.pad(id);
                p.x = rnd.nextDouble() * 2 - 1;
                p.y = rnd.nextDouble() * 2 - 1;
                // en las carreras, casi siempre para adelante
                if (!g.shared) p.x = rnd.nextDouble() * 1.4 - .4;
                final a = rnd.nextBool();
                if (a && !p.a) p.aHit = true;
                p.a = a;
                p.b = rnd.nextDouble() < .2;
              }
            }
            g.update(1 / 30);
            g.events.clear();
            g.fx.update(1 / 30);
            frames++;
            if (frames % 30 == 0) {
              if (g.shared) {
                final snap = jsonDecode(jsonEncode(g.snapshot())) as Map<String, dynamic>;
                guest.apply(snap);
                guest.guestStep(1 / 30);
              } else {
                guest.setGhost('yo', jsonDecode(jsonEncode(g.ghostOf('yo'))) as Map<String, dynamic>);
              }
              for (final (who, view) in [('yo', g), ('b', guest)]) {
                final rec = PictureRecorder();
                view.paint(Canvas(rec), const Size(400, 500), who, (id) => id);
                rec.endRecording();
              }
            }
          }
          final rank = g.ranking();
          if (rank.isEmpty) problems.add('[$type x$n] sin posiciones');
          // ignore: avoid_print
          print('[$type x$n] ${frames ~/ 30} s · terminó: ${g.over || g.finished('yo')} · ${rank.map((r) => '${r.$1}:${r.$2}').join(' ')} · ${g.status('yo')}');
        } catch (e, st) {
          problems.add('[$type x$n] ERROR $e ${st.toString().split('\n').take(3).join(' | ')}');
        }
      }
    }
  });

  tearDownAll(() {
    final f = File('test/shots/problemas.txt')..createSync(recursive: true);
    f.writeAsStringSync(problems.isEmpty ? 'Sin problemas\n' : '${problems.join('\n')}\n');
    // ignore: avoid_print
    print('PROBLEMAS (${problems.length}):\n${problems.join('\n')}');
  });
}

class _FakePaths extends PathProviderPlatform {
  final String dir;
  _FakePaths(this.dir);
  @override
  Future<String?> getApplicationSupportPath() async => dir;
  @override
  Future<String?> getApplicationDocumentsPath() async => dir;
  @override
  Future<String?> getTemporaryPath() async => dir;
  @override
  Future<String?> getDownloadsPath() async => dir;
  @override
  Future<String?> getApplicationCachePath() async => dir;
  @override
  Future<List<String>?> getExternalStoragePaths({StorageDirectory? type}) async => [dir];
  @override
  Future<String?> getExternalStoragePath() async => dir;
}
