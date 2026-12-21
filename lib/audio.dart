import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'settings.dart';

enum Bus { sfx, ui }

/// Ses sistemi: havuzlu efektler + döngüler (ortam / müzik), ayrı ses seviyeleri
/// ve uygulama arka plana gidince tamamen susturma.
class Sfx {
  Sfx._();
  static final Sfx I = Sfx._();

  /// Uygulama ön planda mı? (WebView gibi dış parçalar da dinler.)
  final ValueNotifier<bool> appActive = ValueNotifier<bool>(true);

  static const Map<String, int> _poolSizes = {
    'shot_pistol': 4,
    'shot_ak': 6,
    'shot_m4': 6,
    'shot_rifle': 4,
    'shot_shotgun': 2,
    'shot_sniper': 2,
    'reload_pistol': 1,
    'reload_rifle': 1,
    'reload_m4': 1,
    'reload_shotgun': 1,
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
    'reward': 1,
    'win': 1,
    'buy': 1,
    'deny': 1,
    'throw': 2,
    'flash_bang': 2,
    'medkit': 1,
  };

  static const Set<String> _uiNames = {'ui', 'beep', 'go', 'respawn', 'reward', 'win', 'buy', 'deny'};

  final Map<String, List<AudioPlayer>> _pools = {};
  final Map<String, int> _next = {};
  final Map<String, AudioPlayer> _loops = {};
  bool _active = true;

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

  double _vol(String name, double v) {
    final s = GameSettings.I;
    final bus = _uiNames.contains(name) ? s.volUi : s.volSfx;
    return (v * s.volMaster * bus).clamp(0.0, 1.0).toDouble();
  }

  final Map<String, int> _lastAt = {};
  int _lastShotAt = 0;

  /// Aynı sesin üst üste binmesini önleyen en kısa aralıklar (ms).
  static const Map<String, int> _minGap = {'casing': 160, 'hit': 70, 'empty': 120, 'ui': 80, 'damage': 120};

  void play(String name, {double volume = 1.0, double pan = 0}) {
    if (!GameSettings.I.sound || !_active) return;
    final pool = _pools[name];
    if (pool == null || pool.isEmpty) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    final gap = _minGap[name];
    if (gap != null && now - (_lastAt[name] ?? 0) < gap) return;
    // Silah sesi varken kovan/boş tık gibi küçük sesler araya girmesin.
    if ((name == 'casing' || name == 'empty') && now - _lastShotAt < 120) return;
    _lastAt[name] = now;
    final isShot = name.startsWith('shot_');
    if (isShot) {
      _lastShotAt = now;
      // Önceki atışın kuyruğunu kes: seri atışta çamur gibi birikmesin.
      for (final q in pool) {
        q.stop().catchError((Object _) {});
      }
    }
    final i = _next[name]! % pool.length;
    _next[name] = i + 1;
    final p = pool[i];
    final v = _vol(name, volume);
    if (v <= 0.001) return;
    p.stop().then((_) {
      return p.play(AssetSource('sfx/$name.wav'), volume: v, balance: pan.clamp(-1.0, 1.0).toDouble(), mode: PlayerMode.lowLatency);
    }).catchError((_) {});
  }

  // ---------------------------------------------------------- döngüler

  double _loopVol(String name) {
    final s = GameSettings.I;
    final bus = name == 'music_loop' ? s.volMusic * 0.7 : s.volAmbient * 0.35;
    return (s.volMaster * bus).clamp(0.0, 1.0).toDouble();
  }

  Future<void> startLoop(String name) async {
    if (!GameSettings.I.sound || _loops.containsKey(name)) return;
    final p = AudioPlayer();
    _loops[name] = p;
    try {
      await p.setReleaseMode(ReleaseMode.loop);
      await p.setVolume(_loopVol(name));
      if (_active) await p.play(AssetSource('sfx/$name.wav'), volume: _loopVol(name));
    } catch (_) {}
  }

  Future<void> stopLoop(String name) async {
    final p = _loops.remove(name);
    if (p == null) return;
    try {
      await p.stop();
      await p.dispose();
    } catch (_) {}
  }

  Future<void> stopAllLoops() async {
    for (final n in _loops.keys.toList()) {
      await stopLoop(n);
    }
  }

  /// Ses ayarları değişince çalan döngülerin seviyesini günceller.
  void refreshVolumes() {
    for (final e in _loops.entries) {
      e.value.setVolume(_loopVol(e.key)).catchError((Object _) {});
    }
    if (!GameSettings.I.sound) {
      stopAllLoops();
    }
  }

  // ------------------------------------------------- yaşam döngüsü

  /// Uygulama arka plana gidince tüm sesleri durdurur, dönünce döngüleri sürdürür.
  Future<void> setActive(bool active) async {
    if (_active == active) return;
    _active = active;
    appActive.value = active;
    if (!active) {
      for (final p in _loops.values) {
        try {
          await p.pause();
        } catch (_) {}
      }
      for (final list in _pools.values) {
        for (final p in list) {
          try {
            await p.stop();
          } catch (_) {}
        }
      }
    } else {
      for (final e in _loops.entries) {
        try {
          await e.value.setVolume(_loopVol(e.key));
          await e.value.play(AssetSource('sfx/${e.key}.wav'), volume: _loopVol(e.key));
        } catch (_) {}
      }
    }
  }

  Future<void> disposeAll() async {
    await stopAllLoops();
    for (final list in _pools.values) {
      for (final p in list) {
        try {
          await p.dispose();
        } catch (_) {}
      }
    }
    _pools.clear();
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
