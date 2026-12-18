import 'autostart.dart';
import 'home_widget.dart';
import 'mobile_data.dart';
import 'dart:io';

import 'far_trust.dart';
import 'error_log.dart';
import 'aliases.dart';
import 'app_lock.dart';
import 'calls.dart';
import 'game_invite.dart';
import 'sound_cast.dart';
import 'watch.dart';
import 'game_chat.dart';
import 'live_room.dart';
import 'looks.dart';
import 'version.dart';
import 'notes.dart';
import 'recent_games.dart';
import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'android_bg.dart';
import 'device_status.dart';
import 'discovery.dart';
import 'home_page.dart';
import 'notifier.dart';
import 'groups.dart';
import 'pending.dart';
import 'schedule.dart';
import 'phone_link.dart';
import 'screenshot.dart';
import 'security.dart';
import 'selftest.dart';
import 'slideshow.dart';
import 'server_thumbs.dart';
import 'share_intent.dart';
import 'single_instance.dart';
import 'sync.dart';
import 'state.dart';
import 'transfer.dart';
import 'tray.dart';
import 'update_check.dart';
import 'widgets.dart';

late final AppState appState;
late final Discovery discovery;
late final TransferServer server;
late final TransferClient client;
String? startupError;

DeviceType detectType() {
  if (!(Platform.isAndroid || Platform.isIOS)) return DeviceType.desktop;
  final view = WidgetsBinding.instance.platformDispatcher.views.first;
  final shortest = view.physicalSize.shortestSide / view.devicePixelRatio;
  return shortest >= 600 ? DeviceType.tablet : DeviceType.phone;
}

Future<void> main(List<String> rawArgs) async {
  // «--inicio»: lo abrió Windows al prender la PC (queda junto al reloj). El resto son archivos para enviar.
  final boot = rawArgs.contains(Autostart.bootArg);
  final args = [for (final a in rawArgs) if (!a.startsWith('--')) a];
  // Windows: si WiFiDrop ya está abierto, pasarle los archivos y salir.
  if (await SingleInstance.handOff(args)) exit(0);
  WidgetsFlutterBinding.ensureInitialized();
  await ErrorLog.init();
  await Trace.init();
  Trace.add('inicio', 'WiFiDrop $appVersion en ${Platform.operatingSystem} ${Platform.operatingSystemVersion}');
  appState = AppState();
  await appState.init(detectType());
  RecentGames.load(); // orden de los juegos: los últimos jugados primero
  server = TransferServer(appState);
  client = TransferClient(appState);
  Profiles.fetcher = client.avatarBytes;
  discovery = Discovery(appState)..manualConnect = client.connectHost;
  // Identidad cifrada del dispositivo (se genera una sola vez)
  var securityOk = false;
  try {
    await Security.init();
    securityOk = true;
  } catch (e) {
    Security.lastError = 'identidad: $e';
    Trace.add('inicio', 'FALLÓ la identidad cifrada: $e');
  }
  try {
    try {
      serverThumbDir = '${(await getApplicationSupportDirectory()).path}${Platform.pathSeparator}miniaturas';
    } catch (_) {}
    if (Platform.isAndroid) {
      const ch = MethodChannel('wifidrop/net');
      nativeThumb = (path) async {
        final r = await ch.invokeMethod<Uint8List>('thumb', {'path': path, 'size': 240});
        return r;
      };
    }
    await server.start();
    if (securityOk && server.tlsReady) {
      appState.me.tlsPort = AppState.tlsPort;
      appState.me.fp = Security.fingerprint;
    }
    Trace.add('inicio', 'canal cifrado: ${appState.me.tlsPort > 0 ? 'sí (puerto ${appState.me.tlsPort})' : 'NO (seguridad ${securityOk ? 'ok' : 'falló'}, servidor cifrado ${server.tlsReady ? 'ok' : 'no levantó'}: ${Security.lastError ?? ''})'} · id ${appState.me.id.length > 6 ? appState.me.id.substring(0, 6) : appState.me.id}');
    await discovery.start();
  } catch (e) {
    startupError = '$e';
  }
  ShareIntent.connect = client.connectHost;
  await ShareIntent.init(appState);
  HomeWidget.init();
  MobileData.start();
  await Notifier.init();
  AndroidBackground.watch(appState);
  if (appState.backgroundMode) await AndroidBackground.setEnabled(true, keepAwake: appState.keepAwake && !appState.batterySaver);
  appState.focusRequests.listen((_) => Notifier.bringToFront());
  if (Platform.isWindows && args.isNotEmpty) await appState.openPaths(args);
  // Atajo global de captura de pantalla (Windows)
  await ScreenCapture.setHotkey(appState.captureHotkey, () async {
    final path = await ScreenCapture.capture();
    if (path != null) appState.emitCapture(path);
  });
  runApp(const WiFiDropApp());
  var selfTest = Platform.environment['WIFIDROP_SELFTEST'];
  if (Platform.isAndroid) {
    try {
      selfTest = await const MethodChannel('wifidrop/net').invokeMethod<String>('selftestMode');
    } catch (_) {}
  }
  if (selfTest != null) {
    setFrameInfo(() => SlideShow.frame.value == null ? 'ninguno' : '${SlideShow.frame.value!.length} bytes');
    SlideShow.debug = (m) => File(selfTestLogPath)
        .writeAsStringSync('${DateTime.now().toIso8601String().substring(11, 23)} [PC] $m\n', mode: FileMode.append);
    runSelfTest(selfTest);
  }
  SyncRunner.startAuto();
  PhoneLink.start();
  DeviceStatus.start();
  await Pending.init();
  await Groups.load();
  await Notes.load();
  await AppLock.load();
  await FarTrust.load();
  await Scheduled.init();
  appState.refresh();
  UpdateCheck.start(appState);
  // respuestas automáticas de los juegos (disparo recibido, letra del ahorcado)
  appState.gameReplies.listen((r) async {
    final (peerId, m) = r;
    final p = appState.peers[peerId];
    final ok = p != null && await client.sendGame(p, m.id, m.game!);
    appState.setMsgStatus(m, ok ? MsgStatus.sent : MsgStatus.failed);
  });
  await Tray.instance.init();
  if (boot && Platform.isWindows) {
    // arrancó con la PC: no molestar con la ventana (se abre desde el ícono junto al reloj o la barra)
    Future<void>.delayed(const Duration(milliseconds: 900), () async {
      try {
        appState.closeToTray ? await windowManager.hide() : await windowManager.minimize();
      } catch (_) {}
    });
  }
}

class WiFiDropApp extends StatefulWidget {
  const WiFiDropApp({super.key});
  @override
  State<WiFiDropApp> createState() => _WiFiDropAppState();
}

class _WiFiDropAppState extends State<WiFiDropApp> with WidgetsBindingObserver {
  String? _lastLook;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangePlatformBrightness() => setState(() {});

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    Notifier.inForeground = state == AppLifecycleState.resumed;
    if (Notifier.inForeground && appState.openChat != null) Notifier.clearMessages(appState.openChat!);
  }

  bool _isDark() {
    switch (appState.themeMode) {
      case 'light':
        return false;
      case 'dark':
        return true;
      default:
        return WidgetsBinding.instance.platformDispatcher.platformBrightness == Brightness.dark;
    }
  }

  /// Fuerza a reconstruir toda la interfaz (los colores se leen de la paleta global).
  void _rebuildAll() {
    void visit(Element el) {
      el.markNeedsBuild();
      el.visitChildren(visit);
    }

    (context as Element).visitChildren(visit);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: appState,
      builder: (context, _) {
        final dark = _isDark();
        applyPalette(dark: dark, colorId: appState.colorTheme);
        plainBackground = appState.plainBackground;
        curPanel = appState.lookPanel;
        curButtons = appState.lookButtons;
        curBg = appState.lookBg;
        curFont = appState.lookFont;
        if (panelLook.frame != null) ensureFrameArt(appState.refresh);
        final (fontFam, fontFb) = fontOf(curFont);
        final bl = buttonLook;
        // el redondeo de botones, diálogos y casilleros sale del tema
        final br = bl.radius >= 99 ? null : BorderRadius.circular(bl.radius);
        final bside = bl.border > 0 ? BorderSide(color: const Color(0xFF0B0B12), width: bl.border) : BorderSide.none;
        final bshape = br == null ? null : RoundedRectangleBorder(borderRadius: br, side: bside);
        final wide = br == null ? null : RoundedRectangleBorder(borderRadius: BorderRadius.circular(bl.radius * 1.6 > 28 ? 28 : bl.radius * 1.6), side: bside);
        final look = '$dark${appState.colorTheme}${appState.plainBackground}$curPanel$curButtons$curBg$curFont';
        if (_lastLook != null && _lastLook != look) {
          WidgetsBinding.instance.addPostFrameCallback((_) => _rebuildAll());
        }
        _lastLook = look;
        final brightness = dark ? Brightness.dark : Brightness.light;
        return MaterialApp(
          navigatorKey: LiveAlerts.navKey,
          navigatorObservers: [Calls.observer],
          title: 'WiFiDrop',
          debugShowCheckedModeBanner: false,
          theme: ThemeData(
            useMaterial3: true,
            brightness: brightness,
            fontFamily: fontFam,
            fontFamilyFallback: fontFb.isEmpty ? null : fontFb,
            filledButtonTheme: bshape == null ? null : FilledButtonThemeData(style: FilledButton.styleFrom(shape: bshape)),
            elevatedButtonTheme: bshape == null ? null : ElevatedButtonThemeData(style: ElevatedButton.styleFrom(shape: bshape)),
            outlinedButtonTheme: bshape == null ? null : OutlinedButtonThemeData(style: OutlinedButton.styleFrom(shape: RoundedRectangleBorder(borderRadius: br!))),
            textButtonTheme: bshape == null ? null : TextButtonThemeData(style: TextButton.styleFrom(shape: RoundedRectangleBorder(borderRadius: br!))),
            dialogTheme: wide == null ? null : DialogThemeData(shape: wide),
            cardTheme: wide == null ? null : CardThemeData(shape: wide),
            chipTheme: bshape == null ? null : ChipThemeData(shape: RoundedRectangleBorder(borderRadius: br!)),
            popupMenuTheme: wide == null ? null : PopupMenuThemeData(shape: wide),
            bottomSheetTheme: br == null ? null : BottomSheetThemeData(shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(bl.radius * 1.6 > 28 ? 28 : bl.radius * 1.6)))),
            scaffoldBackgroundColor: Colors.transparent,
            appBarTheme: const AppBarTheme(backgroundColor: Colors.transparent, surfaceTintColor: Colors.transparent),
            pageTransitionsTheme: const PageTransitionsTheme(builders: {
              TargetPlatform.android: SoftPageTransitions(),
              TargetPlatform.windows: SoftPageTransitions(),
              TargetPlatform.linux: SoftPageTransitions(),
              TargetPlatform.macOS: SoftPageTransitions(),
              TargetPlatform.iOS: SoftPageTransitions(),
            }),
            snackBarTheme: SnackBarThemeData(backgroundColor: pal.card, contentTextStyle: TextStyle(color: pal.text, fontSize: 15, fontWeight: FontWeight.w600), actionTextColor: pal.accent),
            colorScheme: ColorScheme.fromSeed(
              seedColor: pal.accent,
              brightness: brightness,
              surface: pal.card,
              // el texto siempre con el color de letra del tema (alto contraste sobre sus paneles)
              onSurface: pal.text,
              onSurfaceVariant: pal.muted,
            ),
          ),
          builder: (context, child) => AppBackground(
            child: Stack(children: [
              child ?? const SizedBox(),
              // aviso de partidas en vivo: alguien salió o perdió la conexión
              const LiveAlertBanner(),
              // llamar a los otros jugadores / volver a la llamada achicada
              const CallFloat(),
              // chat rápido entre los jugadores de la partida en vivo
              const GameChatFloat(),
              // invitación a jugar: aparece en cualquier pantalla
              const GameInviteBanner(),
              // compartir lo que suena: oferta, escuchando o compartiendo
              const SoundBanner(),
              // ver juntos: la ventanita del video
              const Positioned.fill(child: WatchWindow()),
              // Android: videollamada en la ventanita flotante
              const CallPipView(),
              // bloqueo de la app (si está activado en Ajustes)
              const LockOverlay(),
            ]),
          ),
          home: const HomePage(),
        );
      },
    );
  }
}
