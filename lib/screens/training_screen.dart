import 'dart:async';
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

/// Tek kişilik antrenman: odanın içinde süzülen saldırgan dronları vur.
/// Telefonun jiroskobu sayesinde dronlar gerçek dünyada sabit durur.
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

class _Drone {
  double baseYaw;
  double basePitch;
  double dist;
  double targetDist;
  final double phase;
  final double strafeAmp;
  final double strafeFreq;
  double hp = 40;
  double attackIn;
  double charge = -1; // <0: şarj yok, 0..1 şarj ilerlemesi
  double hitFlash = 0;

  // Hesaplanan anlık konum
  double yaw = 0;
  double pitch = 0;

  _Drone({
    required this.baseYaw,
    required this.basePitch,
    required this.dist,
    required this.targetDist,
    required this.phase,
    required this.strafeAmp,
    required this.strafeFreq,
    required this.attackIn,
  });
}

class _Particle {
  double yaw;
  double pitch;
  double vy;
  double vp;
  double life;
  final double size;
  final Color color;

  _Particle(this.yaw, this.pitch, this.vy, this.vp, this.life, this.size, this.color);
}

class _Bolt {
  final double yaw;
  final double pitch;
  double t = 0;
  _Bolt(this.yaw, this.pitch);
}

class _World {
  double yaw = 0;
  double pitch = 0;
  double pxPerRad = 600;
  Size screen = const Size(800, 400);
  final List<_Drone> drones = [];
  final List<_Particle> particles = [];
  final List<_Bolt> bolts = [];
  double time = 0;

  Offset project(double y, double p) {
    final c = screen.center(Offset.zero);
    return Offset(c.dx + _wrap(yaw - y) * pxPerRad, c.dy - (p - pitch) * pxPerRad);
  }

  double droneSize(_Drone d) => screen.height * 0.42 / d.dist * (pxPerRad / (screen.width / 1.1));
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

  ui.Image? _droneImg;
  int _weaponIndex = GameSettings.I.weaponIndex.clamp(0, weapons.length - 1).toInt();
  double _zoomMul = 1;

  double _hp = 100;
  int _score = 0;
  int _wave = 0;
  int _kills = 0;
  int _shots = 0;
  int _hits = 0;
  bool _over = false;
  bool _spawning = true;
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
    _loadImage();
    _initCamera();
    _initSensors();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _nextWave();
    });
    Sfx.I.startLoop('drone_hum', volume: 0.22);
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
    Sfx.I.stopLoop();
    final cam = _cam;
    _cam = null;
    cam?.dispose();
    _locked.dispose();
    _frame.dispose();
    super.dispose();
  }

  Future<void> _loadImage() async {
    try {
      final data = await rootBundle.load('assets/images/drone.png');
      final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
      final frame = await codec.getNextFrame();
      if (mounted) setState(() => _droneImg = frame.image);
    } catch (_) {}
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

  // ------------------------------------------------------------ game loop

  void _tick(Duration elapsed) {
    final dt = ((elapsed - _lastTick).inMicroseconds / 1e6).clamp(0.0, 0.05).toDouble();
    _lastTick = elapsed;
    if (!mounted) return;
    final w = _w;
    w.time += dt;
    w.pxPerRad = w.screen.width / 1.1 * _zoomMul;

    if (!_over) {
      for (final d in w.drones) {
        d.dist += (d.targetDist - d.dist) * dt * 0.25;
        d.yaw = d.baseYaw + math.sin(w.time * d.strafeFreq + d.phase) * d.strafeAmp;
        d.pitch = d.basePitch + math.cos(w.time * d.strafeFreq * 1.7 + d.phase) * 0.04;
        if (d.hitFlash > 0) d.hitFlash = math.max(0.0, d.hitFlash - dt * 4);
        if (d.charge < 0) {
          d.attackIn -= dt;
          if (d.attackIn <= 0) d.charge = 0;
        } else {
          final chargeTime = math.max(1.1, 2.5 - _wave * 0.12);
          d.charge += dt / chargeTime;
          if (d.charge >= 1) {
            d.charge = -1;
            d.attackIn = 2.5 + _rng.nextDouble() * math.max(1.0, 4.5 - _wave * 0.25);
            _droneFire(d);
          }
        }
      }
    }

    for (final p in w.particles) {
      p.yaw += p.vy * dt;
      p.pitch += p.vp * dt;
      p.vp -= 0.25 * dt;
      p.life -= dt;
    }
    w.particles.removeWhere((p) => p.life <= 0);
    for (final b in w.bolts) {
      b.t += dt * 4;
    }
    w.bolts.removeWhere((b) => b.t >= 1);

    // Nişangah kilidi
    final c = w.screen.center(Offset.zero);
    var lock = false;
    for (final d in w.drones) {
      final p = w.project(d.yaw, d.pitch);
      if ((p - c).distance < w.droneSize(d) * 0.3) {
        lock = true;
        break;
      }
    }
    if (_locked.value != lock) _locked.value = lock;

    if (!_over && !_spawning && w.drones.isEmpty) _waveCleared();
    _frame.value++;
  }

  void _nextWave() {
    _spawning = false;
    _wave++;
    final count = math.min(2 + _wave, 9);
    for (var i = 0; i < count; i++) {
      final dist = 2.6 + _rng.nextDouble() * 1.2;
      _w.drones.add(_Drone(
        baseYaw: _wrap(_w.yaw + (_rng.nextDouble() * 2 - 1) * (i == 0 ? 0.3 : 1.7)),
        basePitch: -0.08 + _rng.nextDouble() * 0.38,
        dist: dist,
        targetDist: 1.25 + _rng.nextDouble() * 0.9,
        phase: _rng.nextDouble() * 6.28,
        strafeAmp: 0.05 + _rng.nextDouble() * (0.10 + _wave * 0.015),
        strafeFreq: 0.5 + _rng.nextDouble() * (0.6 + _wave * 0.08),
        attackIn: 2.0 + _rng.nextDouble() * 4.0 + i * 0.6,
      ));
    }
    _showBanner('DALGA $_wave  ·  $count DRON');
    Sfx.I.play('go', volume: 0.7);
  }

  void _waveCleared() {
    _spawning = true;
    setState(() => _hp = math.min(100.0, _hp + 25));
    _showBanner('DALGA TEMİZLENDİ!  +25 CAN');
    Sfx.I.play('respawn');
    final gen = _gen;
    Future.delayed(const Duration(milliseconds: 2500), () {
      if (!mounted || _over || gen != _gen) return;
      _nextWave();
    });
  }

  void _droneFire(_Drone d) {
    _w.bolts.add(_Bolt(d.yaw, d.pitch));
    Sfx.I.play('drone_shot');
    final dmg = math.min(8 + _wave * 1.5, 22).toDouble();
    Future.delayed(const Duration(milliseconds: 160), () {
      if (!mounted || _over) return;
      setState(() => _hp = math.max(0.0, _hp - dmg));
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
    Sfx.I.stopLoop();
    Sfx.I.play('death');
    _setZoom(false);
  }

  void _restart() {
    _gen++;
    setState(() {
      _w.drones.clear();
      _w.particles.clear();
      _w.bolts.clear();
      _hp = 100;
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
    Sfx.I.startLoop('drone_hum', volume: 0.22);
    _nextWave();
  }

  HitKind _onShot() {
    if (_over) return HitKind.miss;
    _shots++;
    final w = _w;
    final c = w.screen.center(Offset.zero);
    _Drone? best;
    var bestDist = double.infinity;
    for (final d in w.drones) {
      final p = w.project(d.yaw, d.pitch);
      final dist = (p - c).distance;
      if (dist < w.droneSize(d) * 0.3 && dist < bestDist) {
        best = d;
        bestDist = dist;
      }
    }
    if (best == null) return HitKind.miss;
    _hits++;
    final crit = bestDist < w.droneSize(best) * 0.1;
    var dmg = _weapon.damage.toDouble();
    if (crit) dmg *= _weapon.headMultiplier;
    best.hp -= dmg;
    best.hitFlash = 1;
    if (best.hp <= 0) {
      _explode(best, crit);
    } else if (best.charge >= 0) {
      // Vurulan dron şarjını kaybeder
      best.charge = math.max(0.0, best.charge - 0.35);
    }
    return crit ? HitKind.head : HitKind.body;
  }

  void _explode(_Drone d, bool crit) {
    _w.drones.remove(d);
    _kills++;
    final bonus = d.charge >= 0 ? 50 : 0;
    setState(() => _score += 100 + _wave * 10 + (crit ? 50 : 0) + bonus);
    Sfx.I.play('explosion');
    Sfx.I.play('kill', volume: 0.6);
    Haptics.heavy();
    const colors = [Color(0xFFFFF3B0), Color(0xFFFF9A3C), Color(0xFFFF3B30), Color(0xFF9AA4B2)];
    for (var i = 0; i < 34; i++) {
      final a = _rng.nextDouble() * math.pi * 2;
      final sp = (0.05 + _rng.nextDouble() * 0.25) / d.dist;
      _w.particles.add(_Particle(
        d.yaw,
        d.pitch,
        math.cos(a) * sp,
        math.sin(a) * sp,
        0.4 + _rng.nextDouble() * 0.7,
        (4 + _rng.nextDouble() * 10) / d.dist,
        colors[_rng.nextInt(colors.length)],
      ));
    }
    if (crit) _showBanner('KRİTİK VURUŞ!');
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
    Sfx.I.play('reload', volume: 0.6);
  }

  void _showBanner(String text) {
    _bannerTimer?.cancel();
    setState(() => _banner = text);
    _bannerTimer = Timer(const Duration(milliseconds: 2000), () {
      if (mounted) setState(() => _banner = null);
    });
  }

  void _recenter() {
    // Dronları kameranın baktığı yöne doğru çevirir (jiroskop kayması için).
    if (_w.drones.isEmpty) return;
    double sx = 0, sy = 0;
    for (final d in _w.drones) {
      sx += math.cos(d.baseYaw);
      sy += math.sin(d.baseYaw);
    }
    final mean = math.atan2(sy, sx);
    final shift = _wrap(_w.yaw - mean);
    for (final d in _w.drones) {
      d.baseYaw = _wrap(d.baseYaw + shift);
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
              child: CustomPaint(painter: _WorldPainter(_w, _frame, _droneImg)),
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
          IgnorePointer(child: HealthBar(value: _hp, width: 180, label: 'ANTRENMAN')),
          Expanded(
            child: IgnorePointer(
              child: Column(
                children: [
                  Text('SKOR $_score', style: hud(22)),
                  Text('DALGA $_wave  ·  KALAN ${_w.drones.length}', style: hud(12, color: AppColors.dim)),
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
              Text('DÜŞÜRÜLDÜN', style: hud(34, color: AppColors.red)),
              if (_newBest) Text('YENİ REKOR!', style: hud(16, color: AppColors.yellow)),
              const SizedBox(height: 10),
              Text('Skor: $_score', style: hud(22)),
              const SizedBox(height: 4),
              Text('Dalga: $_wave   ·   Dron: $_kills   ·   İsabet: %$acc', style: hud(13, color: AppColors.dim)),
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
  _WorldPainter(this.w, this.frame, this.droneImg) : super(repaint: frame);

  final _World w;
  final ValueListenable<int> frame;
  final ui.Image? droneImg;

  @override
  void paint(Canvas canvas, Size size) {
    final screenRect = Offset.zero & size;
    final c = size.center(Offset.zero);

    // Uzaktakiler önce çizilsin
    final drones = List<_Drone>.from(w.drones)..sort((a, b) => b.dist.compareTo(a.dist));
    for (final d in drones) {
      final p = w.project(d.yaw, d.pitch);
      final s = w.droneSize(d);
      final rect = Rect.fromCenter(center: p, width: s, height: s);
      if (!rect.inflate(40).overlaps(screenRect)) {
        _offscreenArrow(canvas, size, c, p, d.charge >= 0);
        continue;
      }
      // Yerde gölge hissi
      canvas.drawOval(
        Rect.fromCenter(center: p + Offset(0, s * 0.55), width: s * 0.6, height: s * 0.08),
        Paint()
          ..color = Colors.black.withOpacity(0.25)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
      );
      // Şarj halkası (saldırı uyarısı)
      if (d.charge >= 0) {
        final glow = Paint()
          ..shader = RadialGradient(colors: [
            AppColors.red.withOpacity(0.15 + 0.45 * d.charge),
            Colors.transparent,
          ]).createShader(Rect.fromCircle(center: p, radius: s * 0.7));
        canvas.drawCircle(p, s * 0.7, glow);
        canvas.drawArc(
          Rect.fromCircle(center: p, radius: s * 0.42),
          -math.pi / 2,
          2 * math.pi * d.charge,
          false,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 4
            ..strokeCap = StrokeCap.round
            ..color = AppColors.red,
        );
      }
      final img = droneImg;
      if (img != null) {
        final paint = Paint()..filterQuality = FilterQuality.medium;
        if (d.hitFlash > 0) {
          paint.colorFilter = ColorFilter.mode(Colors.white.withOpacity(0.6 * d.hitFlash), BlendMode.srcATop);
        }
        canvas.drawImageRect(
          img,
          Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
          rect,
          paint,
        );
      } else {
        canvas.drawCircle(p, s * 0.2, Paint()..color = Colors.grey);
        canvas.drawCircle(p, s * 0.08, Paint()..color = AppColors.red);
      }
      // Can çubuğu
      final hpw = s * 0.5;
      final top = p.dy + s * 0.36;
      canvas.drawRect(Rect.fromLTWH(p.dx - hpw / 2, top, hpw, 4), Paint()..color = Colors.black54);
      canvas.drawRect(
        Rect.fromLTWH(p.dx - hpw / 2, top, hpw * (d.hp / 40).clamp(0.0, 1.0).toDouble(), 4),
        Paint()..color = AppColors.red,
      );
    }

    // Patlama parçacıkları
    for (final pt in w.particles) {
      final p = w.project(pt.yaw, pt.pitch);
      final a = pt.life.clamp(0.0, 1.0).toDouble();
      canvas.drawCircle(
        p,
        pt.size * (0.5 + a),
        Paint()
          ..color = pt.color.withOpacity(a)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2),
      );
    }

    // Dronların ateşi (oyuncuya doğru)
    for (final b in w.bolts) {
      final from = w.project(b.yaw, b.pitch);
      final to = Offset(c.dx + (from.dx - c.dx) * 0.15, size.height + 20);
      final head = Offset.lerp(from, to, b.t)!;
      final tail = Offset.lerp(from, to, math.max(0.0, b.t - 0.25))!;
      for (final layer in [
        [12.0, 0.2],
        [5.0, 0.6],
        [2.0, 1.0],
      ]) {
        canvas.drawLine(
          tail,
          head,
          Paint()
            ..color = (layer[1] == 1.0 ? Colors.white : AppColors.red).withOpacity(layer[1])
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
  bool shouldRepaint(covariant _WorldPainter old) => old.droneImg != droneImg;
}
