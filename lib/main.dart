import 'dart:async';
import 'dart:io';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'audio.dart';
import 'net.dart';
import 'screens/battle_screen.dart';
import 'screens/menu_screen.dart';
import 'screens/training_screen.dart';
import 'settings.dart';
import 'theme.dart';

Future<void> main() async {
  runZonedGuarded(() async {
    WidgetsFlutterBinding.ensureInitialized();
    FlutterError.onError = (details) {
      FlutterError.presentError(details);
      debugPrint('FLUTTER_ERROR: ${details.exceptionAsString()}\n${details.stack}');
    };
    PlatformDispatcher.instance.onError = (error, stack) {
      debugPrint('DART_ERROR: $error\n$stack');
      return true;
    };
    try {
      await SystemChrome.setPreferredOrientations([DeviceOrientation.landscapeLeft]);
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    } catch (_) {}
    await GameSettings.I.load();
    Sfx.I.init(); // arka planda yüklensin, açılışı bekletmesin
    runApp(const GameApp());
  }, (error, stack) {
    debugPrint('DART_ERROR: $error\n$stack');
  });
}

class GameApp extends StatefulWidget {
  const GameApp({super.key});

  @override
  State<GameApp> createState() => _GameAppState();
}

class _GameAppState extends State<GameApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    Sfx.I.disposeAll();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Arka plana gidince bütün sesler durur, dönünce döngüler devam eder.
    Sfx.I.setActive(state == AppLifecycleState.resumed);
  }

  @override
  Widget build(BuildContext context) {
    // Otomatik testler için: adb shell am start ... --es route /smoke-training
    var route = PlatformDispatcher.instance.defaultRouteName;
    try {
      final f = File('/sdcard/Android/data/com.xadan.blacksite_ar/files/smoke_route.txt');
      if (f.existsSync()) route = f.readAsStringSync().trim();
    } catch (_) {}
    debugPrint('SMOKE route=$route');
    Widget home = const MenuScreen();
    if (route == '/smoke-training') home = const TrainingScreen();
    if (route == '/smoke-battle') home = const _SmokeBattle();
    return MaterialApp(
      title: appTitle,
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      initialRoute: '/',
      home: home,
    );
  }
}

/// Test için tek kişilik oda kurup savaş ekranını açar.
class _SmokeBattle extends StatefulWidget {
  const _SmokeBattle();

  @override
  State<_SmokeBattle> createState() => _SmokeBattleState();
}

class _SmokeBattleState extends State<_SmokeBattle> {
  @override
  void initState() {
    super.initState();
    () async {
      try {
        await NetGame.I.host('Test', 0, online: false);
        NetGame.I.startGame();
      } catch (e) {
        debugPrint('SMOKE host error: $e');
      }
      if (!mounted) return;
      Navigator.of(context).pushReplacement(MaterialPageRoute<void>(builder: (_) => const BattleScreen(countdown: 3)));
    }();
  }

  @override
  Widget build(BuildContext context) => const Scaffold(body: Center(child: CircularProgressIndicator()));
}
