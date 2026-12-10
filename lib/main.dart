import 'dart:io';

import 'package:flutter/material.dart';

import 'discovery.dart';
import 'home_page.dart';
import 'share_intent.dart';
import 'state.dart';
import 'transfer.dart';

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

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  appState = AppState();
  await appState.init(detectType());
  server = TransferServer(appState);
  client = TransferClient(appState);
  discovery = Discovery(appState);
  try {
    await server.start();
    await discovery.start();
  } catch (e) {
    startupError = '$e';
  }
  await ShareIntent.init(appState);
  runApp(const WiFiDropApp());
}

class WiFiDropApp extends StatelessWidget {
  const WiFiDropApp({super.key});

  @override
  Widget build(BuildContext context) {
    const bg = Color(0xFF0F172A);
    return MaterialApp(
      title: 'WiFiDrop',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        scaffoldBackgroundColor: bg,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF38BDF8),
          brightness: Brightness.dark,
          surface: const Color(0xFF1E293B),
        ),
      ),
      home: const HomePage(),
    );
  }
}
