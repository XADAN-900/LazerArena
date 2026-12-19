import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/services.dart';

import 'settings.dart';

/// Kısa ses efektleri için basit bir oynatıcı havuzu.
class Sfx {
  Sfx._();
  static final Sfx I = Sfx._();

  static const Map<String, int> _poolSizes = {
    'shot_pistol': 4,
    'shot_rifle': 6,
    'shot_sniper': 2,
    'reload_pistol': 1,
    'reload_rifle': 1,
    'reload_sniper': 1,
    'casing': 4,
    'hit': 4,
    'empty': 2,
    'kill': 2,
    'damage': 3,
    'death': 1,
    'respawn': 1,
    'beep': 2,
    'go': 1,
    'drone_shot': 3,
    'explosion': 3,
    'ui': 2,
  };

  final Map<String, List<AudioPlayer>> _pools = {};
  final Map<String, int> _next = {};
  AudioPlayer? _loop;

  Future<void> init() async {
    for (final entry in _poolSizes.entries) {
      final list = <AudioPlayer>[];
      for (var i = 0; i < entry.value; i++) {
        final p = AudioPlayer();
        try {
          await p.setPlayerMode(PlayerMode.lowLatency);
          await p.setReleaseMode(ReleaseMode.stop);
          await p.setSource(AssetSource('sfx/${entry.key}.wav'));
        } catch (_) {}
        list.add(p);
      }
      _pools[entry.key] = list;
      _next[entry.key] = 0;
    }
  }

  void play(String name, {double volume = 1.0}) {
    if (!GameSettings.I.sound) return;
    final pool = _pools[name];
    if (pool == null || pool.isEmpty) return;
    final i = _next[name]! % pool.length;
    _next[name] = i + 1;
    final p = pool[i];
    p.stop().then((_) {
      return p.play(AssetSource('sfx/$name.wav'), volume: volume, mode: PlayerMode.lowLatency);
    }).catchError((_) {});
  }

  Future<void> startLoop(String name, {double volume = 0.4}) async {
    if (!GameSettings.I.sound) return;
    try {
      await stopLoop();
      final p = AudioPlayer();
      _loop = p;
      await p.setReleaseMode(ReleaseMode.loop);
      await p.play(AssetSource('sfx/$name.wav'), volume: volume);
    } catch (_) {}
  }

  Future<void> stopLoop() async {
    final p = _loop;
    _loop = null;
    if (p == null) return;
    try {
      await p.stop();
      await p.dispose();
    } catch (_) {}
  }
}

class Haptics {
  static void light() {
    if (GameSettings.I.vibration) HapticFeedback.lightImpact();
  }

  static void medium() {
    if (GameSettings.I.vibration) HapticFeedback.mediumImpact();
  }

  static void heavy() {
    if (GameSettings.I.vibration) HapticFeedback.heavyImpact();
  }
}
