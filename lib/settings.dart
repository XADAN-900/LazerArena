import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

class GameSettings {
  GameSettings._();
  static final GameSettings I = GameSettings._();

  String name = 'Oyuncu';
  int colorIndex = 0;
  int weaponIndex = 0;
  bool sound = true;
  bool vibration = true;
  int bestTraining = 0;
  String lastIp = '';

  SharedPreferences? _prefs;

  Future<void> load() async {
    try {
      _prefs = await SharedPreferences.getInstance();
      final p = _prefs!;
      name = p.getString('name') ?? 'Oyuncu${Random().nextInt(900) + 100}';
      colorIndex = p.getInt('color') ?? Random().nextInt(6);
      weaponIndex = p.getInt('weapon') ?? 0;
      sound = p.getBool('sound') ?? true;
      vibration = p.getBool('vibration') ?? true;
      bestTraining = p.getInt('best') ?? 0;
      lastIp = p.getString('lastIp') ?? '';
      if (!p.containsKey('name')) await save();
    } catch (_) {
      // Ayarlar okunamazsa varsayılanlarla devam et.
    }
  }

  Future<void> save() async {
    final p = _prefs;
    if (p == null) return;
    await p.setString('name', name);
    await p.setInt('color', colorIndex);
    await p.setInt('weapon', weaponIndex);
    await p.setBool('sound', sound);
    await p.setBool('vibration', vibration);
    await p.setInt('best', bestTraining);
    await p.setString('lastIp', lastIp);
  }
}
