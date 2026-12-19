import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../audio.dart';
import '../settings.dart';
import '../theme.dart';
import '../weapons.dart';
import '../widgets/combat_layer.dart';
import '../widgets/common.dart';

/// Antrenman: gerçek ortamda (kamera + jiroskop) yerde yürüyen düşman askerleri vur.
/// Askerler insan algılamasıyla değil, odadaki boş zemin noktalarına yerleştirilir;
/// telefonu çevirdikçe dünyada sabit kalırlar.
class TrainingScreen extends StatefulWidget {
  const TrainingScreen({super.key});

  @override
  State<TrainingScreen> createState() => _TrainingScreenState();
}

double _wrap(double a) {
  while (a > math.pi) {
    a -= 2 * math.pi;
  }
  while (a < -math.pi) {
    a += 2 * math.pi;
  }
  return a;
}

// ------------------------------------------------------------------ sprite'lar

class _FrameMeta {
  _FrameMeta(this.muzzle, this.head, this.feet);
  final Offset muzzle;
  final Offset head;
  final Offset feet;
}

class _Sprites {
  static bool ready = false;
  static bool loading = false;
  static double cellW = 256;
  static double cellH = 384;
  static final Map<String, List<ui.Image>> images = {};
  static final Map<String, List<_FrameMeta>> meta = {};

  static Future<void> load() async {
    if (ready || loading) return;
    loading = true;
    try {
      final raw = await rootBundle.loadString('assets/soldier/soldier_meta.json');
      final j = jsonDecode(raw) as Map<String, dynamic>;
      final cell = (j['cell'] as List).cast<num>();
      cellW = cell[0].toDouble();
      cellH = cell[1].toDouble();
      final anims = j['anims'] as Map<String, dynamic>;
      for (final key in anims.keys) {
        final list = (anims[key] as List).cast<Map<String, dynamic>>();
        final ms = <_FrameMeta>[];
        final ims = <ui.Image>[];
        for (var i = 0; i < list.length; i++) {
          Offset o(String k) {
            final v = (list[i][k] as List).cast<num>();
            return Offset(v[0].toDouble(), v[1].toDouble());
          }

          ms.add(_FrameMeta(o('muzzle'), o('head'), o('feet')));
          final name = '$key${'_'}${i.toString().padLeft(2, '0')}';
          final data = await rootBundle.load('assets/soldier/$name.png');
          final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
          ims.add((await codec.getNextFrame()).image);
        }
        meta[key] = ms;
        images[key] = ims;
      }
      ready = true;
    } catch (e) {
      debugPrint('sprite yükleme hatası: $e');
    }
    loading = false;
  }

  /// Bakış açısına en yakın hazır sprite yönü (0,45,90,135,180) ve ayna gerekip gerekmediği.
  static (int, bool) pickYaw(double a, List<int> avail) {
    final deg = a.abs() * 180 / math.pi;
    var best = avail.first;
    for (final y in avail) {
      if ((y - deg).abs() < (best - deg).abs()) best = y;
    }
    return (best, a < 0 && best != 0 && best != 180);
  }
}

// ------------------------------------------------------------------ dünya

const double _kCamH = 1.45; // telefon yüksekliği (m)
const double _kSoldierH = 1.8; // asker boyu (m)

class _Soldier {
  _Soldier({
    required this.x,
    required this.z,
    required this.tx,
    required this.tz,
    required this.shootIn,
    required this.speed,
  }) {
    heading = math.atan2(tx - x, tz - z);
  }

  double x; // sağ (m)
  double z; // ileri (m)
  double tx;
  double tz;
  double heading = 0; // yürüme/bakış yönü: (sin, cos) = (sağ, ileri)
  final double speed;
  double hp = 50;
  bool dead = false;
  bool standing = false;
  double stateT = 0;
  double standFor = 3;
  double walkPh = 0;
  double shootIn;
  int burst = 0;
  double shotTimer = 0;
  double flash = 0;
  double hitFlash = 0;
  double deathT = 0;
  double deathYaw = 0;
  bool deathMirror = false;
  int deathSet = 0;

  double get dist => math.sqrt(x * x + z * z);
  double get bearing => math.atan2(-x, z);
}

class _Particle {
  _Particle(this.x, this.y, this.vx, this.vy, this.life, this.size, this.color);
  double x; // dünya yaw
  double y; // dünya pitch
  double vx;
  double vy;
  double life;
  final double size;
  final Color color;
}

class _Bolt {
  _Bolt(this.from);
  final Offset from; // ekran konumu
  double t = 0;
}

class _View {
  _View(this.f, this.h, this.d);
  final Offset f; // ayak noktası (ekran)
  final double h; // ekrandaki boy (px)
  final double d;
}

class _World {
  double yaw = 0;
  double pitch = 0;
  double pxPerRad = 600;
  Size screen = const Size(800, 400);
  final List<_Soldier> soldiers = [];
  final List<_Particle> particles = [];
  final List<_Bolt> bolts = [];
  double time = 0;

  Offset project(double y, double p) {
    final c = screen.center(Offset.zero);
    return Offset(c.dx + _wrap(yaw - y) * pxPerRad, c.dy - (p - pitch) * pxPerRad);
  }

  _View view(_Soldier s) {
    final d = math.max(s.dist, 1.2);
    final feetP = -math.atan2(_kCamH, d);
    final headP = math.atan2(_kSoldierH - _kCamH, d);
    final f = project(s.bearing, feetP);
    final top = project(s.bearing, headP);
    return _View(f, f.dy - top.dy, d);
  }
}

typedef _Pick = ({ui.Image img, bool mirror, _FrameMeta m});

_Pick? _pickFrame(_Soldier s) {
  if (!_Sprites.ready) return null;
  final dist = s.dist;
  final px = s.x / dist, pz = s.z / dist; // oyuncudan askere birim vektör
  // oyuncunun sağ vektörü
  final rx = pz, rz = -px;
  final hx = math.sin(s.heading), hz = math.cos(s.heading);
  final toward = hx * -px + hz * -pz;
  final side = hx * rx + hz * rz;
  final a = math.atan2(side, toward); // 0: kameraya bakıyor, +: ekranın sağına
  const yaws = [0, 45, 90, 135, 180];
  if (s.dead) {
    final (y, m) = _Sprites.pickYaw(s.deathYaw, const [0, 90]);
    final list = _Sprites.images['death_$y']!;
    final i = math.min((s.deathT * 12).floor(), list.length - 1);
    return (img: list[i], mirror: s.deathMirror, m: _Sprites.meta['death_$y']![i]);
  }
  final (y, mirror) = _Sprites.pickYaw(a, yaws);
  if (s.standing) {
    return (img: _Sprites.images['aim_$y']![0], mirror: mirror, m: _Sprites.meta['aim_$y']![0]);
  }
  final list = _Sprites.images['walk_$y']!;
  final i = ((s.walkPh % 1.0) * list.length).floor() % list.length;
  return (img: list[i], mirror: mirror, m: _Sprites.meta['walk_$y']![i]);
}

class _TrainingScreenState extends State<TrainingScreen> with SingleTickerProviderStateMixin {
  final GlobalKey<CombatLayerState> _combat = GlobalKey<CombatLayerState>();
  final ValueNotifier<bool> _locked = ValueNotifier<bool>(false);
  final ValueNotifier<int> _frame = ValueNotifier<int>(0);
  final _World _w = _World();
  final math.Random _rng = math.Random();

  CameraController? _cam;
  double _minZoom = 1;
  double _maxZoom = 1;
  StreamSubscription<AccelerometerEvent>? _accSub;
  StreamSubscription<GyroscopeEvent>? _gyroSub;
  double _ux = 0, _uy = 0, _uz = 0;
  bool _haveUp = false;
  bool _haveGyro = false;
  bool _manual = false;
  final Stopwatch _gyroClock = Stopwatch();
  int _lastGyroUs = 0;

  late final Ticker _ticker;
  Duration _lastTick = Duration.zero;

  int _weaponIndex = GameSettings.I.weaponIndex.clamp(0, weapons.length - 1).toInt();
  double _zoomMul = 1;

  double _hp = 100;
  double _armor = 100;
  int _score = 0;
  int _wave = 0;
  int _kills = 0;
  int _shots = 0;
  int _hits = 0;
  bool _over = false;
  bool _spawning = true;
  bool _loaded = false;
  int _gen = 0;
  bool _newBest = false;
  String? _banner;
  Timer? _bannerTimer;

  Weapon get _weapon => weapons[_weaponIndex];

  @override
  void initState() {
    super.initState();
    WakelockPlus.enable().catchError((Object _) {});
    _ticker = createTicker(_tick)..start();
    _initCamera();
    _initSensors();
    _Sprites.load().then((_) {
      if (!mounted) return;
      setState(() => _loaded = true);
      _nextWave();
    });
    Future.delayed(const Duration(milliseconds: 1500), () {
      if (mounted && !_haveGyro) {
        setState(() => _manual = true);
        _showBanner('JİROSKOP YOK: ekranı kaydırarak nişan al');
      }
    });
  }

  @override
  void dispose() {
    WakelockPlus.disable().catchError((Object _) {});
    _ticker.dispose();
    _accSub?.cancel();
    _gyroSub?.cancel();
    _bannerTimer?.cancel();
    final cam = _cam;
    _cam = null;
    cam?.dispose();
    _locked.dispose();
    _frame.dispose();
    super.dispose();
  }

  Future<void> _initCamera() async {
    try {
      final cams = await availableCameras();
      if (cams.isEmpty) return;
      final back = cams.firstWhere((c) => c.lensDirection == CameraLensDirection.back, orElse: () => cams.first);
      final c = CameraController(back, ResolutionPreset.high, enableAudio: false);
      await c.initialize();
      try {
        await c.lockCaptureOrientation(DeviceOrientation.landscapeLeft);
      } catch (_) {}
      try {
        _minZoom = await c.getMinZoomLevel();
        _maxZoom = await c.getMaxZoomLevel();
      } catch (_) {}
      if (!mounted) {
        await c.dispose();
        return;
      }
      setState(() => _cam = c);
    } catch (_) {
      // Kamera yoksa sanal arka planla oynanır.
    }
  }

  void _initSensors() {
    _gyroClock.start();
    try {
      _accSub = accelerometerEventStream(samplingPeriod: SensorInterval.gameInterval).listen((e) {
        if (!_haveUp) {
          _ux = e.x;
          _uy = e.y;
          _uz = e.z;
          _haveUp = true;
        } else {
          const k = 0.12;
          _ux += (e.x - _ux) * k;
          _uy += (e.y - _uy) * k;
          _uz += (e.z - _uz) * k;
        }
        if (_manual) return;
        final n = math.sqrt(_ux * _ux + _uy * _uy + _uz * _uz);
        if (n < 1e-3) return;
        // Kamera (cihazın -Z ekseni) ile yukarı yön arasındaki açı = bakış yüksekliği
        _w.pitch = math.asin((-_uz / n).clamp(-1.0, 1.0).toDouble());
      }, onError: (Object _) {});
    } catch (_) {}
    try {
      _gyroSub = gyroscopeEventStream(samplingPeriod: SensorInterval.gameInterval).listen((e) {
        final now = _gyroClock.elapsedMicroseconds;
        final dt = ((now - _lastGyroUs) / 1e6).clamp(0.0, 0.05).toDouble();
        _lastGyroUs = now;
        if (!_haveGyro) {
          _haveGyro = true;
          return;
        }
        if (!_haveUp || _manual) return;
        final n = math.sqrt(_ux * _ux + _uy * _uy + _uz * _uz);
        if (n < 1e-3) return;
        // Dünya dikey ekseni etrafındaki dönüş hızı = sapma (yaw) hızı
        final yawRate = (e.x * _ux + e.y * _uy + e.z * _uz) / n;
        _w.yaw = _wrap(_w.yaw + yawRate * dt);
      }, onError: (Object _) {});
    } catch (_) {}
  }

  // ------------------------------------------------------------ oyun döngüsü

  void _tick(Duration elapsed) {
    final dt = ((elapsed - _lastTick).inMicroseconds / 1e6).clamp(0.0, 0.05).toDouble();
    _lastTick = elapsed;
    if (!mounted) return;
    final w = _w;
    w.time += dt;
    w.pxPerRad = w.screen.width / 1.1 * _zoomMul;

    for (final s in w.soldiers) {
      _updateSoldier(s, dt);
    }
    w.soldiers.removeWhere((s) => s.dead && s.deathT > 3.2);

    for (final p in w.particles) {
      p.x += p.vx * dt;
      p.y += p.vy * dt;
      p.vy -= 0.25 * dt;
      p.life -= dt;
    }
    w.particles.removeWhere((p) => p.life <= 0);
    for (final b in w.bolts) {
      b.t += dt * 5;
    }
    w.bolts.removeWhere((b) => b.t >= 1);

    // Nişangah kilidi
    var lock = false;
    final c = w.screen.center(Offset.zero);
    for (final s in w.soldiers) {
      if (!s.dead && _hitTest(s, c) != HitKind.miss) {
        lock = true;
        break;
      }
    }
    if (_locked.value != lock) _locked.value = lock;

    if (!_over && !_spawning && _loaded && w.soldiers.where((s) => !s.dead).isEmpty) _waveCleared();
    _frame.value++;
  }

  void _updateSoldier(_Soldier s, double dt) {
    if (s.hitFlash > 0) s.hitFlash = math.max(0.0, s.hitFlash - dt * 5);
    if (s.flash > 0) s.flash -= dt;
    if (s.dead) {
      s.deathT += dt;
      return;
    }
    if (_over) return;
    s.stateT += dt;
    if (!s.standing) {
      final dx = s.tx - s.x, dz = s.tz - s.z;
      final d = math.sqrt(dx * dx + dz * dz);
      if (d < 0.15) {
        s.standing = true;
        s.stateT = 0;
        s.standFor = 2.5 + _rng.nextDouble() * 3.5;
        s.shootIn = 0.4 + _rng.nextDouble() * 1.2;
        return;
      }
      final step = math.min(d, s.speed * dt);
      s.x += dx / d * step;
      s.z += dz / d * step;
      final want = math.atan2(dx, dz);
      s.heading = _wrap(s.heading + _wrap(want - s.heading) * math.min(1.0, dt * 8));
      s.walkPh += dt * s.speed / 1.25;
      return;
    }
    // Durup oyuncuya nişan al
    final want = math.atan2(-s.x, -s.z);
    s.heading = _wrap(s.heading + _wrap(want - s.heading) * math.min(1.0, dt * 8));
    if (s.burst > 0) {
      s.shotTimer -= dt;
      if (s.shotTimer <= 0) {
        _soldierFire(s);
        s.burst--;
        s.shotTimer = 0.14;
        if (s.burst == 0) s.shootIn = math.max(0.8, 2.6 - _wave * 0.12) + _rng.nextDouble() * 1.8;
      }
    } else {
      s.shootIn -= dt;
      if (s.shootIn <= 0) {
        s.burst = 2 + _rng.nextInt(3);
        s.shotTimer = 0;
      } else if (s.stateT > s.standFor) {
        _newTarget(s);
      }
    }
  }

  void _newTarget(_Soldier s) {
    // Mevcut konumun etrafında yeni bir boş zemin noktası
    final a = _rng.nextDouble() * math.pi * 2;
    final r = 1.5 + _rng.nextDouble() * 3.0;
    var nx = s.x + math.cos(a) * r;
    var nz = s.z + math.sin(a) * r;
    final d = math.sqrt(nx * nx + nz * nz);
    // 3..9 m arasında tut
    final dd = d.clamp(3.0, 9.0).toDouble();
    nx = nx / d * dd;
    nz = nz / d * dd;
    s.tx = nx;
    s.tz = nz;
    s.standing = false;
    s.stateT = 0;
  }

  void _nextWave() {
    if (!_loaded) return;
    _spawning = false;
    _wave++;
    final count = math.min(2 + _wave, 8);
    for (var i = 0; i < count; i++) {
      final bearing = _wrap(_w.yaw + (_rng.nextDouble() * 2 - 1) * (i == 0 ? 0.35 : 1.8));
      final far = 9.0 + _rng.nextDouble() * 3.0;
      final near = 3.5 + _rng.nextDouble() * 3.5;
      // bearing: sol pozitif; kartezyen (sağ, ileri)
      final sx = -math.sin(bearing) * far, sz = math.cos(bearing) * far;
      final tb = bearing + (_rng.nextDouble() - 0.5) * 0.6;
      final tx = -math.sin(tb) * near, tz = math.cos(tb) * near;
      _w.soldiers.add(_Soldier(
        x: sx,
        z: sz,
        tx: tx,
        tz: tz,
        shootIn: 1.0 + _rng.nextDouble() * 2.0,
        speed: 1.0 + _rng.nextDouble() * 0.5 + _wave * 0.03,
      ));
    }
    _showBanner('DALGA $_wave  ·  $count DÜŞMAN');
    Sfx.I.play('go', volume: 0.7);
  }

  void _waveCleared() {
    _spawning = true;
    setState(() {
      _hp = math.min(100.0, _hp + 25);
      _armor = math.min(100.0, _armor + 25);
    });
    _showBanner('BÖLGE TEMİZ!  +25 CAN  +25 ZIRH');
    Sfx.I.play('respawn');
    final gen = _gen;
    Future.delayed(const Duration(milliseconds: 2500), () {
      if (!mounted || _over || gen != _gen) return;
      _nextWave();
    });
  }

  void _soldierFire(_Soldier s) {
    final v = _w.view(s);
    final pk = _pickFrame(s);
    s.flash = 0.09;
    if (pk != null) {
      final cellH = v.h / _kSoldierH * 2.35;
      final cellW = cellH * _Sprites.cellW / _Sprites.cellH;
      final mx = pk.mirror ? 1 - pk.m.muzzle.dx : pk.m.muzzle.dx;
      final fx = pk.mirror ? 1 - pk.m.feet.dx : pk.m.feet.dx;
      _w.bolts.add(_Bolt(Offset(v.f.dx + (mx - fx) * cellW, v.f.dy - (pk.m.feet.dy - pk.m.muzzle.dy) * cellH)));
    } else {
      _w.bolts.add(_Bolt(v.f - Offset(0, v.h * 0.7)));
    }
    final dist = s.dist;
    Sfx.I.play('shot_rifle', volume: (0.55 - dist * 0.04).clamp(0.12, 0.5).toDouble());
    final chance = (0.7 - dist * 0.045 - (_zoomMul > 1 ? 0.05 : 0)).clamp(0.2, 0.7).toDouble();
    if (_rng.nextDouble() > chance) return;
    final dmg = math.min(5 + _wave * 0.9, 13).toDouble();
    Future.delayed(const Duration(milliseconds: 120), () {
      if (!mounted || _over) return;
      setState(() {
        var d = dmg;
        if (_armor > 0) {
          final a = math.min(_armor, d * 0.6);
          _armor -= a;
          d -= a;
        }
        _hp = math.max(0.0, _hp - d);
      });
      _combat.currentState?.flashDamage();
      Sfx.I.play('damage');
      Haptics.heavy();
      if (_hp <= 0) _gameOver();
    });
  }

  void _gameOver() {
    if (_over) return;
    final s = GameSettings.I;
    _newBest = _score > s.bestTraining;
    if (_newBest) {
      s.bestTraining = _score;
      s.save();
    }
    setState(() => _over = true);
    Sfx.I.play('death');
    _setZoom(false);
  }

  void _restart() {
    _gen++;
    setState(() {
      _w.soldiers.clear();
      _w.particles.clear();
      _w.bolts.clear();
      _hp = 100;
      _armor = 100;
      _score = 0;
      _wave = 0;
      _kills = 0;
      _shots = 0;
      _hits = 0;
      _over = false;
      _spawning = false;
      _newBest = false;
    });
    _combat.currentState?.refill();
    _nextWave();
  }

  /// Ekran merkezindeki nişangahın askere göre isabeti.
  HitKind _hitTest(_Soldier s, Offset c) {
    final v = _w.view(s);
    final dx = (c.dx - v.f.dx).abs();
    final up = v.f.dy - c.dy; // ayaktan yukarı
    if (up < 0 || up > v.h * 1.02) return HitKind.miss;
    if (up > v.h * 0.80 && dx < v.h * 0.10) return HitKind.head;
    if (dx < v.h * 0.19) return HitKind.body;
    return HitKind.miss;
  }

  HitKind _onShot() {
    if (_over) return HitKind.miss;
    _shots++;
    final c = _w.screen.center(Offset.zero);
    _Soldier? best;
    var kind = HitKind.miss;
    var bestD = double.infinity;
    for (final s in _w.soldiers) {
      if (s.dead) continue;
      final k = _hitTest(s, c);
      if (k != HitKind.miss && s.dist < bestD) {
        best = s;
        kind = k;
        bestD = s.dist;
      }
    }
    if (best == null) return HitKind.miss;
    _hits++;
    final crit = kind == HitKind.head;
    var dmg = _weapon.damage.toDouble();
    if (crit) dmg *= _weapon.headMultiplier;
    best.hp -= dmg;
    best.hitFlash = 1;
    _spawnBlood(best);
    if (best.hp <= 0) {
      _kill(best, crit);
    } else if (best.standing) {
      best.shootIn = math.max(best.shootIn, 0.6); // vurulan asker bir an duraksar
    }
    return kind;
  }

  void _spawnBlood(_Soldier s) {
    final d = math.max(s.dist, 1.2);
    final mid = math.atan2(1.0 - _kCamH, d);
    for (var i = 0; i < 6; i++) {
      final a = _rng.nextDouble() * math.pi * 2;
      _w.particles.add(_Particle(
        s.bearing,
        mid,
        math.cos(a) * 0.06,
        math.sin(a) * 0.08,
        0.25 + _rng.nextDouble() * 0.3,
        2 + _rng.nextDouble() * 3,
        const Color(0xFFFFD27A),
      ));
    }
  }

  void _kill(_Soldier s, bool crit) {
    s.dead = true;
    s.deathT = 0;
    // Düşme yönü: görünüm açısına göre ön/yan
    final dist = s.dist;
    final px = s.x / dist, pz = s.z / dist;
    final rx = pz, rz = -px;
    final hx = math.sin(s.heading), hz = math.cos(s.heading);
    final a = math.atan2(hx * rx + hz * rz, hx * -px + hz * -pz);
    s.deathYaw = a;
    s.deathMirror = a < 0 && a.abs() > math.pi / 4;
    _kills++;
    setState(() => _score += 100 + _wave * 10 + (crit ? 50 : 0));
    Sfx.I.play('kill', volume: 0.6);
    Haptics.heavy();
    if (crit) _showBanner('KAFADAN VURUŞ!');
  }

  void _setZoom(bool z) {
    setState(() => _zoomMul = z ? _weapon.zoom : 1);
    final cam = _cam;
    if (cam != null) {
      final level = z ? _weapon.zoom.clamp(_minZoom, _maxZoom).toDouble() : _minZoom;
      cam.setZoomLevel(level).catchError((Object _) {});
    }
  }

  void _switchWeapon() {
    setState(() => _weaponIndex = (_weaponIndex + 1) % weapons.length);
    GameSettings.I.weaponIndex = _weaponIndex;
    GameSettings.I.save();
    _setZoom(false);
    Sfx.I.play('empty');
  }

  void _showBanner(String text) {
    _bannerTimer?.cancel();
    setState(() => _banner = text);
    _bannerTimer = Timer(const Duration(milliseconds: 2000), () {
      if (mounted) setState(() => _banner = null);
    });
  }

  void _recenter() {
    // Askerleri kameranın baktığı yöne doğru çevirir (jiroskop kayması için).
    final alive = _w.soldiers.where((s) => !s.dead).toList();
    if (alive.isEmpty) return;
    double sx = 0, sy = 0;
    for (final s in alive) {
      sx += math.cos(s.bearing);
      sy += math.sin(s.bearing);
    }
    final mean = math.atan2(sy, sx);
    final shift = _wrap(_w.yaw - mean);
    final cs = math.cos(shift), sn = math.sin(shift);
    (double, double) rot(double x, double z) => (x * cs - z * sn, z * cs + x * sn);
    for (final s in _w.soldiers) {
      final p1 = rot(s.x, s.z);
      s.x = p1.$1;
      s.z = p1.$2;
      final p2 = rot(s.tx, s.tz);
      s.tx = p2.$1;
      s.tz = p2.$2;
      final (hx, hz) = rot(math.sin(s.heading), math.cos(s.heading));
      s.heading = math.atan2(hx, hz);
    }
    Sfx.I.play('ui');
  }

  // ------------------------------------------------------------ UI

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: LayoutBuilder(builder: (context, cons) {
        _w.screen = Size(cons.maxWidth, cons.maxHeight);
        return Stack(
          fit: StackFit.expand,
          children: [
            CoverCamera(controller: _cam),
            if (_manual)
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onPanUpdate: (d) {
                  _w.yaw = _wrap(_w.yaw - d.delta.dx / _w.pxPerRad);
                  _w.pitch = (_w.pitch + d.delta.dy / _w.pxPerRad).clamp(-0.8, 0.9).toDouble();
                },
              ),
            IgnorePointer(
              child: CustomPaint(painter: _WorldPainter(_w, _frame)),
            ),
            CombatLayer(
              key: _combat,
              weapon: _weapon,
              onShot: _onShot,
              locked: _locked,
              enabled: !_over,
              onZoom: _setZoom,
              onSwitchWeapon: _switchWeapon,
            ),
            _topBar(),
            if (!_loaded)
              Center(child: IgnorePointer(child: Text('SAHA HAZIRLANIYOR...', style: hud(18, color: AppColors.yellow)))),
            if (_banner != null)
              Positioned(
                top: _w.screen.height * 0.2,
                left: 0,
                right: 0,
                child: IgnorePointer(child: Center(child: Text(_banner!, style: hud(22, color: AppColors.yellow)))),
              ),
            if (_over) _gameOverPanel(),
          ],
        );
      }),
    );
  }

  Widget _topBar() {
    final left = _w.soldiers.where((s) => !s.dead).length;
    return Positioned(
      top: 8,
      left: 10,
      right: 10,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GestureDetector(
            onTap: () => Navigator.of(context).pop(),
            child: Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: Colors.black45,
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white38),
              ),
              child: const Icon(Icons.close, color: Colors.white),
            ),
          ),
          const SizedBox(width: 10),
          IgnorePointer(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                HealthBar(value: _hp, width: 180, label: 'CAN'),
                const SizedBox(height: 4),
                Row(children: [
                  const Icon(Icons.shield, color: Color(0xFF4FC3F7), size: 14),
                  const SizedBox(width: 4),
                  Text('${_armor.round()}', style: hud(13, color: const Color(0xFF4FC3F7))),
                  const SizedBox(width: 12),
                  Text('\$ $_score', style: hud(13, color: AppColors.yellow)),
                ]),
              ],
            ),
          ),
          Expanded(
            child: IgnorePointer(
              child: Column(
                children: [
                  Text('DALGA $_wave', style: hud(20)),
                  Text('KALAN $left  ·  ÖLDÜRME $_kills', style: hud(12, color: AppColors.dim)),
                ],
              ),
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text('EN İYİ ${math.max(GameSettings.I.bestTraining, _score)}', style: hud(12, color: AppColors.yellow)),
              const SizedBox(height: 6),
              if (!_manual)
                GestureDetector(
                  onTap: _recenter,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: Colors.black45,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: AppColors.neon.withOpacity(0.6)),
                    ),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      const Icon(Icons.center_focus_strong, color: AppColors.neon, size: 16),
                      const SizedBox(width: 4),
                      Text('ORTALA', style: hud(10, color: AppColors.neon)),
                    ]),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _gameOverPanel() {
    final acc = _shots == 0 ? 0 : (_hits * 100 / _shots).round();
    return Container(
      color: Colors.black.withOpacity(0.78),
      alignment: Alignment.center,
      child: GlassPanel(
        color: AppColors.red,
        child: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('VURULDUN', style: hud(34, color: AppColors.red)),
              if (_newBest) Text('YENİ REKOR!', style: hud(16, color: AppColors.yellow)),
              const SizedBox(height: 10),
              Text('Skor: $_score', style: hud(22)),
              const SizedBox(height: 4),
              Text('Dalga: $_wave   ·   Öldürme: $_kills   ·   İsabet: %$acc', style: hud(13, color: AppColors.dim)),
              Text('En iyi: ${GameSettings.I.bestTraining}', style: hud(13, color: AppColors.yellow)),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  NeonButton(label: 'TEKRAR', icon: Icons.replay, onTap: _restart),
                  const SizedBox(width: 12),
                  NeonButton(
                    label: 'MENÜ',
                    icon: Icons.home,
                    color: AppColors.red,
                    onTap: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WorldPainter extends CustomPainter {
  _WorldPainter(this.w, this.frame) : super(repaint: frame);

  final _World w;
  final ValueListenable<int> frame;

  @override
  void paint(Canvas canvas, Size size) {
    final screenRect = Offset.zero & size;
    final c = size.center(Offset.zero);

    // Uzaktakiler önce çizilsin
    final list = List<_Soldier>.from(w.soldiers)..sort((a, b) => b.dist.compareTo(a.dist));
    for (final s in list) {
      final v = w.view(s);
      final cellH = v.h / _kSoldierH * 2.35;
      final cellW = cellH * _Sprites.cellW / _Sprites.cellH;
      final bounds = Rect.fromLTWH(v.f.dx - cellW / 2, v.f.dy - cellH, cellW, cellH);
      if (!bounds.inflate(40).overlaps(screenRect)) {
        if (!s.dead) _offscreenArrow(canvas, size, c, v.f - Offset(0, v.h / 2), s.standing);
        continue;
      }
      final alpha = s.dead ? (1 - ((s.deathT - 2.4) / 0.8).clamp(0.0, 1.0)).toDouble() : 1.0;
      // Yer gölgesi
      canvas.drawOval(
        Rect.fromCenter(center: v.f, width: v.h * 0.55, height: v.h * 0.07),
        Paint()
          ..color = Colors.black.withOpacity(0.35 * alpha)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
      );
      final pk = _pickFrame(s);
      if (pk == null) continue;
      final img = pk.img;
      final feetY = pk.m.feet.dy;
      final feetX = pk.mirror ? 1 - pk.m.feet.dx : pk.m.feet.dx;
      final dst = Rect.fromLTWH(v.f.dx - feetX * cellW, v.f.dy - feetY * cellH, cellW, cellH);
      final paint = Paint()..filterQuality = FilterQuality.medium;
      if (s.hitFlash > 0) {
        paint.colorFilter = ColorFilter.mode(Colors.white.withOpacity(0.55 * s.hitFlash), BlendMode.srcATop);
      }
      if (alpha < 1) paint.color = Colors.white.withOpacity(alpha);
      canvas.save();
      if (pk.mirror) {
        canvas.translate(v.f.dx, 0);
        canvas.scale(-1, 1);
        canvas.translate(-v.f.dx, 0);
      }
      final src = Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble());
      // Aynalamada ayak x konumu simetriktir: dst'yi ayna öncesi konumuna göre hesapla
      final dstDraw = pk.mirror
          ? Rect.fromLTWH(v.f.dx - (1 - feetX) * cellW, dst.top, cellW, cellH)
          : dst;
      canvas.drawImageRect(img, src, dstDraw, paint);
      canvas.restore();

      if (s.dead) continue;

      // Namlu alevi
      if (s.flash > 0 && s.standing) {
        final mx = pk.mirror ? 1 - pk.m.muzzle.dx : pk.m.muzzle.dx;
        final mp = Offset(dst.left + mx * cellW, dst.top + pk.m.muzzle.dy * cellH);
        final r = v.h * 0.09;
        canvas.drawCircle(
          mp,
          r,
          Paint()
            ..shader = RadialGradient(colors: [
              Colors.white.withOpacity(0.95),
              const Color(0xFFFFC04D).withOpacity(0.8),
              Colors.transparent,
            ]).createShader(Rect.fromCircle(center: mp, radius: r)),
        );
      }
      // Can çubuğu
      final hpw = v.h * 0.3;
      final top = v.f.dy - v.h - 8;
      canvas.drawRect(Rect.fromLTWH(v.f.dx - hpw / 2, top, hpw, 3), Paint()..color = Colors.black54);
      canvas.drawRect(
        Rect.fromLTWH(v.f.dx - hpw / 2, top, hpw * (s.hp / 50).clamp(0.0, 1.0).toDouble(), 3),
        Paint()..color = AppColors.red,
      );
    }

    // Parçacıklar
    for (final pt in w.particles) {
      final p = w.project(pt.x, pt.y);
      final a = pt.life.clamp(0.0, 1.0).toDouble();
      canvas.drawCircle(
        p,
        pt.size * (0.5 + a),
        Paint()
          ..color = pt.color.withOpacity(a)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2),
      );
    }

    // Düşman mermi izleri (oyuncuya doğru)
    for (final b in w.bolts) {
      final to = Offset(c.dx + (b.from.dx - c.dx) * 0.2, size.height + 20);
      final head = Offset.lerp(b.from, to, b.t)!;
      final tail = Offset.lerp(b.from, to, math.max(0.0, b.t - 0.2))!;
      for (final layer in [
        [6.0, 0.25],
        [2.5, 1.0],
      ]) {
        canvas.drawLine(
          tail,
          head,
          Paint()
            ..color = (layer[1] == 1.0 ? const Color(0xFFFFE9A8) : const Color(0xFFFF9A3C)).withOpacity(layer[1])
            ..strokeWidth = layer[0]
            ..strokeCap = StrokeCap.round,
        );
      }
    }
  }

  void _offscreenArrow(Canvas canvas, Size size, Offset c, Offset p, bool danger) {
    final dir = p - c;
    if (dir.distance < 1) return;
    final n = dir / dir.distance;
    final mx = size.width / 2 - 36;
    final my = size.height / 2 - 36;
    final t = math.min(mx / math.max(n.dx.abs(), 1e-6), my / math.max(n.dy.abs(), 1e-6));
    final pos = c + n * t;
    final ang = math.atan2(n.dy, n.dx);
    canvas.save();
    canvas.translate(pos.dx, pos.dy);
    canvas.rotate(ang);
    final path = Path()
      ..moveTo(16, 0)
      ..lineTo(-10, -11)
      ..lineTo(-5, 0)
      ..lineTo(-10, 11)
      ..close();
    canvas.drawPath(
      path,
      Paint()
        ..color = (danger ? AppColors.red : AppColors.yellow).withOpacity(0.9)
        ..maskFilter = danger ? const MaskFilter.blur(BlurStyle.solid, 4) : null,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _WorldPainter old) => true;
}
