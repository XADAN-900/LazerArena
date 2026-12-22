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

  // Ses seviyeleri (0..1)
  double volMaster = 1.0;
  double volSfx = 1.0;
  double volAmbient = 0.6;
  double volUi = 0.9;
  double volMusic = 0.5;

  /// Antrenman zorluğu: 0 kolay, 1 normal, 2 zor
  int difficulty = 1;

  // Kalıcı ekonomi
  int money = 500;
  List<int> owned = <int>[0];
  int skin = 0;
  List<int> ownedSkins = <int>[0];
  int frag = 0;
  int flash = 0;
  int medkit = 0;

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
      volMaster = p.getDouble('volMaster') ?? 1.0;
      volSfx = p.getDouble('volSfx') ?? 1.0;
      volAmbient = p.getDouble('volAmbient') ?? 0.6;
      volUi = p.getDouble('volUi') ?? 0.9;
      volMusic = p.getDouble('volMusic') ?? 0.5;
      difficulty = (p.getInt('difficulty') ?? 1).clamp(0, 2).toInt();
      money = p.getInt('money') ?? 500;
      owned = (p.getStringList('owned') ?? <String>['0']).map((e) => int.tryParse(e) ?? 0).toList();
      skin = p.getInt('skin') ?? 0;
      ownedSkins = (p.getStringList('ownedSkins') ?? <String>['0']).map((e) => int.tryParse(e) ?? 0).toList();
      if (!ownedSkins.contains(0)) ownedSkins.add(0);
      if (!ownedSkins.contains(skin)) skin = 0;
      frag = p.getInt('frag') ?? 0;
      flash = p.getInt('flash') ?? 0;
      medkit = p.getInt('medkit') ?? 0;
      if (!owned.contains(0)) owned.add(0);
      if (!owned.contains(weaponIndex)) weaponIndex = 0;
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
    await p.setDouble('volMaster', volMaster);
    await p.setDouble('volSfx', volSfx);
    await p.setDouble('volAmbient', volAmbient);
    await p.setDouble('volUi', volUi);
    await p.setDouble('volMusic', volMusic);
    await p.setInt('difficulty', difficulty);
    await p.setInt('money', money);
    await p.setInt('skin', skin);
    await p.setStringList('ownedSkins', ownedSkins.map((e) => e.toString()).toList());
    await p.setInt('frag', frag);
    await p.setInt('flash', flash);
    await p.setInt('medkit', medkit);
    await p.setStringList('owned', owned.map((e) => e.toString()).toList());
  }
}
