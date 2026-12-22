import 'dart:async';
import 'dart:math' as math;

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../aim.dart';
import '../audio.dart';
import '../net.dart';
import '../settings.dart';
import '../theme.dart';
import '../vision.dart';
import '../weapons.dart';
import 'shop_screen.dart';
import '../widgets/combat_layer.dart';
import '../widgets/common.dart';

class BattleScreen extends StatefulWidget {
  const BattleScreen({super.key, required this.countdown});

  final int countdown;

  @override
  State<BattleScreen> createState() => _BattleScreenState();
}

class _FeedItem {
  final String text;
  final Color color;
  final DateTime at;
  _FeedItem(this.text, this.color) : at = DateTime.now();
}

class _BattleScreenState extends State<BattleScreen> with WidgetsBindingObserver {
  final NetGame net = NetGame.I;
  final GlobalKey<CombatLayerState> _combat = GlobalKey<CombatLayerState>();
  final BodyTracker _tracker = BodyTracker();
  final ValueNotifier<bool> _locked = ValueNotifier<bool>(false);
  final ValueNotifier<int> _visionTick = ValueNotifier<int>(0);

  CameraController? _cam;
  CameraDescription? _camDesc;
  String? _camError;
  double _minZoom = 1;
  double _maxZoom = 1;
  Size _screen = const Size(800, 400);

  final Map<int, _Pk> _pks = {};
  final ValueNotifier<int> _pkTick = ValueNotifier<int>(0);
  Timer? _pkRepaint;

  StreamSubscription<Map<String, dynamic>>? _sub;
  Timer? _clock;
  late final AimTracker _aim = AimTracker(net);

  final Set<int> _owned = GameSettings.I.owned.toSet();
  late int _weaponIndex = _owned.contains(GameSettings.I.weaponIndex) ? GameSettings.I.weaponIndex : 0;
  double _flashLeft = 0;
  Timer? _flashTimer;
  double _hp = 100;
  bool _alive = true;
  DateTime? _respawnAt;
  DateTime _protectedUntil = DateTime.now();
  String? _killedBy;

  late int _count = widget.countdown;
  bool _started = false;
  bool _ended = false;
  late DateTime _endsAt = DateTime.now().add(Duration(seconds: widget.countdown + net.rules.minutes * 60));

  final List<_FeedItem> _feed = [];
  String? _banner;
  Color _bannerColor = AppColors.red;
  Timer? _bannerTimer;
  DateTime _lastHint = DateTime.fromMillisecondsSinceEpoch(0);

  Weapon get _weapon => weapons[_weaponIndex];
  bool get _canPlay => _started && !_ended && _alive;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WakelockPlus.enable().catchError((Object _) {});
    _sub = net.events.listen(_onEvent);
    net.addListener(_onNet);
    _initCamera();
    _aim.start();
    _pkRepaint = Timer.periodic(const Duration(milliseconds: 100), (_) {
      if (_pks.isNotEmpty) _pkTick.value++;
    });
    _clock = Timer.periodic(const Duration(seconds: 1), (_) => _tickClock());
    if (_count > 0) Sfx.I.play('beep');
    Sfx.I.stopLoop('music_loop');
    Sfx.I.startLoop('ambient_wind');
    net.updateProfile(weapon: _weaponIndex);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    Sfx.I.stopLoop('ambient_wind');
    WakelockPlus.disable().catchError((Object _) {});
    _sub?.cancel();
    net.removeListener(_onNet);
    _clock?.cancel();
    _aim.stop();
    _pkRepaint?.cancel();
    _pkTick.dispose();
    _bannerTimer?.cancel();
    _flashTimer?.cancel();
    final cam = _cam;
    _cam = null;
    _tracker.close();
    if (cam != null) {
      () async {
        try {
          if (cam.value.isStreamingImages) await cam.stopImageStream();
        } catch (_) {}
        await cam.dispose();
      }();
    }
    _locked.dispose();
    _visionTick.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final cam = _cam;
    if (state == AppLifecycleState.inactive || state == AppLifecycleState.paused) {
      if (cam != null) {
        _cam = null;
        if (mounted) setState(() {});
        () async {
          try {
            if (cam.value.isStreamingImages) await cam.stopImageStream();
          } catch (_) {}
          await cam.dispose();
        }();
      }
    } else if (state == AppLifecycleState.resumed) {
      if (_cam == null) _initCamera();
    }
  }

  void _onNet() {
    if (mounted) setState(() {});
  }

  // ------------------------------------------------------------ camera

  Future<void> _initCamera() async {
    try {
      final cams = await availableCameras();
      if (cams.isEmpty) throw 'Kamera bulunamadı';
      final back = cams.firstWhere((c) => c.lensDirection == CameraLensDirection.back, orElse: () => cams.first);
      _camDesc = back;
      final c = CameraController(
        back,
        ResolutionPreset.medium,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.nv21,
      );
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
      await c.startImageStream(_onFrame);
      setState(() {
        _cam = c;
        _camError = null;
      });
    } on CameraException catch (e) {
      if (!mounted) return;
      setState(() => _camError = e.code == 'CameraAccessDenied'
          ? 'Kamera izni verilmedi. Ayarlar > Uygulamalar > Blacksite AR > İzinler bölümünden kamerayı aç.'
          : 'Kamera açılamadı: ${e.description ?? e.code}');
    } catch (e) {
      if (!mounted) return;
      setState(() => _camError = 'Kamera açılamadı: $e');
    }
  }

  void _onFrame(CameraImage img) {
    final cam = _cam;
    final desc = _camDesc;
    if (cam == null || desc == null) return;
    final orientation = cam.value.lockedCaptureOrientation ?? cam.value.deviceOrientation;
    _tracker.onFrame(img, desc, orientation, _screen, _onVision);
  }

  void _onVision() {
    if (!mounted) return;
    final c = _screen.center(Offset.zero);
    _locked.value = _tracker.bodies.any((b) => b.hitTest(c, tolerance: 4) != HitKind.miss);
    _visionTick.value++;
  }

  void _onZoom(bool z) {
    final cam = _cam;
    if (cam == null) return;
    final level = z ? _weapon.zoom.clamp(_minZoom, _maxZoom).toDouble() : _minZoom;
    cam.setZoomLevel(level).catchError((Object _) {});
  }

  // ------------------------------------------------------------ game flow

  void _tickClock() {
    if (!mounted) return;
    setState(() {
      if (!_started && !_ended) {
        _count--;
        if (_count > 0) {
          Sfx.I.play('beep');
        } else {
          _started = true;
          Sfx.I.play('go');
          Haptics.heavy();
          _showBanner('SAVAŞ BAŞLADI!', AppColors.neon);
        }
      }
      _feed.removeWhere((f) => DateTime.now().difference(f.at).inSeconds > 6);
    });
  }

  void _onEvent(Map<String, dynamic> m) {
    if (!mounted) return;
    final me = net.myId;
    switch (m['t']) {
      case 'hit':
        final to = (m['to'] as num?)?.toInt() ?? -1;
        if (to != me || !_canPlay) return;
        if (DateTime.now().isBefore(_protectedUntil)) return;
        final from = (m['from'] as num?)?.toInt() ?? -1;
        final dmg = (m['dmg'] as num?)?.toDouble() ?? 10;
        if (m['g'] == 'frag') Sfx.I.play('explosion', volume: 0.8);
        _takeDamage(dmg, from, m['head'] == true);
        break;
      case 'pk':
        final pid = (m['pid'] as num?)?.toInt() ?? -1;
        final az = (m['az'] as num?)?.toDouble();
        final el = (m['el'] as num?)?.toDouble();
        if (pid < 0 || az == null || el == null) return;
        setState(() => _pks[pid] = _Pk(pid, (m['k'] ?? 'coin').toString(), az, el));
        break;
      case 'pkx':
        final xid = (m['pid'] as num?)?.toInt() ?? -1;
        setState(() => _pks.remove(xid));
        break;
      case 'pkt':
        final tid = (m['pid'] as num?)?.toInt() ?? -1;
        final by = (m['by'] as num?)?.toInt() ?? -1;
        final kind = (m['k'] ?? 'coin').toString();
        setState(() => _pks.remove(tid));
        if (by == me) _applyPickup(kind);
        break;
      case 'flash':
        final ft = (m['to'] as num?)?.toInt() ?? -1;
        if (ft != me || !_canPlay) return;
        if (DateTime.now().isBefore(_protectedUntil)) return;
        _flashMe(((m['sec'] as num?)?.toDouble() ?? 3).clamp(1, 3).toDouble());
        break;
      case 'dead':
        final victim = (m['id'] as num?)?.toInt() ?? -1;
        final killer = (m['by'] as num?)?.toInt() ?? -1;
        final vn = net.players[victim]?.name ?? '?';
        final kn = net.players[killer]?.name ?? '?';
        final kc = net.players[killer] != null ? playerColor(net.players[killer]!.color) : Colors.white;
        setState(() => _feed.insert(0, _FeedItem('$kn  ➜  $vn', kc)));
        if (_feed.length > 5) _feed.removeLast();
        if (killer == me && victim != me) {
          Sfx.I.play('kill');
          Haptics.heavy();
          _showBanner('ELİMİNE ETTİN: $vn  +\$150', AppColors.green);
        }
        break;
      case 'end':
        setState(() {
          _ended = true;
          _alive = true;
        });
        Sfx.I.play(net.lastReward > 0 ? 'win' : 'go');
        _onZoom(false);
        break;
      case 'disconnected':
        _onDisconnected();
        break;
    }
  }

  void _takeDamage(double dmg, int from, bool head) {
    setState(() => _hp = (_hp - dmg).clamp(0.0, 100.0).toDouble());
    _combat.currentState?.flashDamage();
    Sfx.I.play('damage');
    Haptics.heavy();
    if (head) _showBanner('KAFADAN VURULDUN!', AppColors.red);
    if (_hp <= 0) {
      final respawn = net.rules.respawnSec;
      setState(() {
        _alive = false;
        _killedBy = net.players[from]?.name;
        _respawnAt = DateTime.now().add(Duration(seconds: respawn));
      });
      _onZoom(false);
      Sfx.I.play('death');
      net.send({'t': 'dead', 'id': net.myId, 'by': from});
      Future.delayed(Duration(seconds: respawn), _respawn);
    }
  }

  void _respawn() {
    if (!mounted || _alive) return;
    setState(() {
      _hp = 100;
      _alive = true;
      _killedBy = null;
      _respawnAt = null;
      _protectedUntil = DateTime.now().add(const Duration(seconds: 2));
    });
    _combat.currentState?.refill();
    Sfx.I.play('respawn');
    net.send({'t': 'respawn', 'id': net.myId});
  }

  void _showBanner(String text, Color color) {
    _bannerTimer?.cancel();
    setState(() {
      _banner = text;
      _bannerColor = color;
    });
    _bannerTimer = Timer(const Duration(milliseconds: 1800), () {
      if (mounted) setState(() => _banner = null);
    });
  }

  void _hint(String text) {
    final now = DateTime.now();
    if (now.difference(_lastHint).inMilliseconds < 2500) return;
    _lastHint = now;
    _showBanner(text, AppColors.yellow);
  }

  // ------------------------------------------------------------ shooting

  void _applyPickup(String kind) {
    Haptics.medium();
    if (kind == 'hp') {
      Sfx.I.play('medkit');
      setState(() => _hp = (_hp + 40).clamp(0.0, 100.0).toDouble());
      _showBanner('+40 CAN', AppColors.green);
    } else if (kind == 'ammo') {
      Sfx.I.play('reload_rifle');
      _combat.currentState?.refillAmmo();
      _showBanner('MERMİ DOLDU', AppColors.yellow);
    } else {
      Sfx.I.play('beep');
      GameSettings.I.money += 50;
      GameSettings.I.save();
      _showBanner('+\$50', AppColors.yellow);
    }
  }

  double get _pkFov => 65.0 / ((_combat.currentState?.zoomed ?? false) ? _weapon.zoom : 1.0);

  /// Havadaki paketin ekran merkezine göre açısal farkı (derece): x sağ, y yukarı.
  Offset? _pkDelta(_Pk p) {
    final h = _aim.heading, pt = _aim.pitch;
    if (h == null || pt == null) return null;
    var d = (p.az - h) % 360;
    if (d > 180) d -= 360;
    if (d < -180) d += 360;
    return Offset(d, p.el - pt);
  }

  void _claimPickup() {
    for (final p in _pks.values) {
      final d = _pkDelta(p);
      if (d == null) continue;
      if (d.distance < 9 * (65.0 / _pkFov).clamp(0.4, 1.0).toDouble()) {
        net.send({'t': 'pkc', 'pid': p.id});
        break;
      }
    }
  }

  Widget _pickupLayer() {
    return IgnorePointer(
      child: ValueListenableBuilder<int>(
        valueListenable: _pkTick,
        builder: (context, _, __) {
          final w = _screen.width, h = _screen.height;
          final hf = _pkFov;
          final vf = 2 * math.atan(math.tan(hf * math.pi / 360) * h / w) * 180 / math.pi;
          final kids = <Widget>[];
          for (final p in _pks.values) {
            final d = _pkDelta(p);
            if (d == null) continue;
            final x = w / 2 + d.dx / hf * w;
            final y = h / 2 - d.dy / vf * h;
            final img = 'assets/images/pk_${p.kind == 'hp' ? 'health' : p.kind}.png';
            if (x > -40 && x < w + 40 && y > -40 && y < h + 40) {
              kids.add(Positioned(left: x - 40, top: y - 40, width: 80, height: 80, child: Image.asset(img)));
            } else if (x <= -40 || x >= w + 40) {
              kids.add(Positioned(
                left: x < 0 ? 6 : null,
                right: x < 0 ? null : 6,
                top: (h / 2 - 20).clamp(0.0, h - 40).toDouble(),
                child: Opacity(opacity: 0.85, child: Icon(x < 0 ? Icons.chevron_left : Icons.chevron_right, size: 40, color: AppColors.yellow)),
              ));
            }
          }
          return Stack(children: kids);
        },
      ),
    );
  }

  HitKind _onShot() {
    if (!_canPlay) return HitKind.miss;
    _claimPickup();
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now - _tracker.lastUpdateMs > 700) return HitKind.miss;
    final c = _screen.center(Offset.zero);
    DetectedBody? best;
    var kind = HitKind.miss;
    for (final b in _tracker.bodies) {
      // Hareket tahmini: tetik gecikmesi kadar ilerideki konuma göre test et.
      final lead = b.vel * 0.12;
      final k = b.shifted(lead).hitTest(c, tolerance: 3);
      if (k == HitKind.head) {
        best = b;
        kind = k;
        break;
      }
      if (k == HitKind.body && best == null) {
        best = b;
        kind = k;
      }
    }
    if (best == null) return HitKind.miss;

    final others = net.players.values.where((p) => p.id != net.myId).toList();
    if (others.isEmpty) return kind; // tek başına test
    final target = _identify(best);
    if (target == null) return HitKind.miss;
    final me = net.me;
    if (net.rules.teams && me != null && target.team == me.team) {
      _hint('TAKIM ARKADAŞIN!');
      return HitKind.miss;
    }
    var dmg = _weapon.damage.toDouble();
    if (kind == HitKind.head) dmg *= _weapon.headMultiplier;
    net.send({'t': 'hit', 'from': net.myId, 'to': target.id, 'dmg': dmg.round(), 'head': kind == HitKind.head});
    return kind;
  }

  /// Vurulan kişinin kim olduğunu bulur: tek rakip varsa o, yoksa tişört renginden.
  NetPlayer? _identify(DetectedBody body) {
    final others = net.players.values.where((p) => p.id != net.myId).toList();
    if (others.isEmpty) return null;
    if (others.length == 1) return others.first;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    // Önce konum + pusula: nişan yönünde kim duruyorsa o.
    final byLoc = _aim.target(others);
    if (byLoc != null) {
      body.playerId = byLoc.id;
      body.playerAt = nowMs;
      return byLoc;
    }
    // İzlenen kişi az önce tanındıysa aynı oyuncu say.
    final cached = body.playerId;
    if (cached != null && nowMs - body.playerAt < 5000) {
      final p = net.players[cached];
      if (p != null && p.id != net.myId) return p;
    }
    _hint('KONUM / PUSULA BULUNAMADI – rakibin yönüne dön');
    return null;
  }




  // ------------------------------------------------------------ ekipman

  void _flashMe(double sec) {
    Sfx.I.play('flash_bang');
    Haptics.heavy();
    _flashTimer?.cancel();
    setState(() => _flashLeft = sec);
    _flashTimer = Timer.periodic(const Duration(milliseconds: 80), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      setState(() => _flashLeft = (_flashLeft - 0.08).clamp(0.0, 9.0).toDouble());
      if (_flashLeft <= 0) t.cancel();
    });
  }

  /// Görüşteki (kamerada algılanan) rakip oyuncular.
  List<NetPlayer> _visibleEnemies() {
    final out = <int, NetPlayer>{};
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now - _tracker.lastUpdateMs > 700) return [];
    final me = net.me;
    for (final b in _tracker.bodies) {
      final t = _identify(b);
      if (t == null || t.id == net.myId) continue;
      if (net.rules.teams && me != null && t.team == me.team) continue;
      out[t.id] = t;
    }
    return out.values.toList();
  }

  bool _gearReady() {
    if (!_canPlay) return false;
    if (net.players.length < 2) {
      _hint('Ekipman online maçta kullanılır');
      return false;
    }
    return true;
  }

  void _throwFrag() {
    if (!_gearReady()) return;
    final s = GameSettings.I;
    if (s.frag <= 0) {
      Sfx.I.play('deny');
      _hint('El bombası yok. MAĞAZA\'dan al');
      return;
    }
    final targets = _visibleEnemies();
    if (targets.isEmpty) {
      _hint('Görüşünde düşman yok');
      return;
    }
    s.frag--;
    s.save();
    setState(() {});
    Sfx.I.play('throw');
    Haptics.medium();
    Future.delayed(const Duration(milliseconds: 1500), () {
      if (!mounted || !_canPlay) return;
      Sfx.I.play('explosion', volume: 0.9);
      Haptics.heavy();
      for (final t in targets) {
        net.send({'t': 'hit', 'from': net.myId, 'to': t.id, 'dmg': 45, 'head': false, 'g': 'frag'});
      }
      _showBanner('BOMBA PATLADI  x${targets.length}', AppColors.red);
    });
  }

  void _throwFlash() {
    if (!_gearReady()) return;
    final s = GameSettings.I;
    if (s.flash <= 0) {
      Sfx.I.play('deny');
      _hint('Flaş bombası yok. MAĞAZA\'dan al');
      return;
    }
    final targets = _visibleEnemies();
    if (targets.isEmpty) {
      _hint('Görüşünde düşman yok');
      return;
    }
    s.flash--;
    s.save();
    setState(() {});
    Sfx.I.play('throw');
    Future.delayed(const Duration(milliseconds: 700), () {
      if (!mounted || !_canPlay) return;
      Sfx.I.play('flash_bang', volume: 0.7);
      for (final t in targets) {
        net.send({'t': 'flash', 'from': net.myId, 'to': t.id, 'sec': 3});
      }
      _showBanner('FLAŞ ATILDI  x${targets.length}', AppColors.yellow);
    });
  }

  void _useMedkit() {
    final s = GameSettings.I;
    if (!_canPlay) return;
    if (s.medkit <= 0) {
      Sfx.I.play('deny');
      _hint('Can paketi yok. MAĞAZA\'dan al');
      return;
    }
    if (_hp >= 100) {
      _hint('Canın zaten dolu');
      return;
    }
    s.medkit--;
    s.save();
    Sfx.I.play('medkit');
    Haptics.medium();
    setState(() => _hp = (_hp + 50).clamp(0.0, 100.0).toDouble());
    _showBanner('+50 CAN', AppColors.green);
  }

  Widget _gearBtn(IconData icon, Color color, int count, VoidCallback onTap, {bool badge = true}) {
    return GestureDetector(
      onTap: onTap,
      child: SizedBox(
        width: 44,
        height: 44,
        child: Stack(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AppColors.panel,
                border: Border.all(color: count > 0 || !badge ? color : Colors.white24, width: 1.6),
              ),
              child: Icon(icon, color: count > 0 || !badge ? color : Colors.white38, size: 22),
            ),
            if (badge)
              Positioned(
                right: 0,
                bottom: 0,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                  decoration: BoxDecoration(color: Colors.black, borderRadius: BorderRadius.circular(8), border: Border.all(color: color, width: 1)),
                  child: Text('$count', style: hud(10, color: color)),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _gearBar() {
    final s = GameSettings.I;
    return Positioned(
      left: 10,
      top: 90,
      child: Row(
        children: [
          _gearBtn(Icons.circle, AppColors.red, s.frag, _throwFrag),
          const SizedBox(width: 6),
          _gearBtn(Icons.flash_on, Colors.white, s.flash, _throwFlash),
          const SizedBox(width: 6),
          _gearBtn(Icons.medical_services, AppColors.green, s.medkit, _useMedkit),
          const SizedBox(width: 6),
          _gearBtn(Icons.shopping_cart, AppColors.yellow, 0, () async {
            await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ShopScreen(inMatch: true)));
            if (!mounted) return;
            setState(() {
              _owned
                ..clear()
                ..addAll(GameSettings.I.owned);
              final wi = GameSettings.I.weaponIndex;
              if (_owned.contains(wi) && wi != _weaponIndex) {
                _weaponIndex = wi;
                net.updateProfile(weapon: wi);
              }
            });
          }, badge: false),
        ],
      ),
    );
  }

  // ------------------------------------------------------------ exit

  Future<void> _confirmExit() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF0B1220),
        title: Text('Oyundan çık?', style: hud(18)),
        content: Text(
          net.isHost ? 'Odayı kuran sensin. Çıkarsan oda kapanır.' : 'Odadan ayrılacaksın.',
          style: hud(13, color: AppColors.dim, weight: FontWeight.w500, spacing: 0.3),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('VAZGEÇ')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('ÇIK', style: TextStyle(color: AppColors.red))),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await net.leave();
    if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
  }

  Future<void> _onDisconnected() async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF0B1220),
        title: Text('Bağlantı koptu', style: hud(18, color: AppColors.red)),
        content: Text('Oda kapandı veya Wi-Fi bağlantısı kesildi.',
            style: hud(13, color: AppColors.dim, weight: FontWeight.w500, spacing: 0.3)),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('MENÜYE DÖN'))],
      ),
    );
    if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
  }

  // ------------------------------------------------------------ UI

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: LayoutBuilder(builder: (context, cons) {
          _screen = Size(cons.maxWidth, cons.maxHeight);
          return Stack(
            fit: StackFit.expand,
            children: [
              CoverCamera(controller: _cam),
              if (!_alive) IgnorePointer(child: Container(color: Colors.black.withOpacity(0.55))),
              CombatLayer(
                key: _combat,
                weapon: _weapon,
                onShot: _onShot,
                locked: _locked,
                enabled: _canPlay,
                onZoom: _onZoom,
              ),
              _pickupLayer(),
              _topBar(),
              _gearBar(),
              if (_flashLeft > 0)
                IgnorePointer(child: Container(color: Colors.white.withOpacity((_flashLeft / 1.2).clamp(0.0, 1.0).toDouble()))),
              if (_camError != null) _cameraErrorPanel(),
              if (!_started && !_ended) _countdownOverlay(),
              if (!_alive && !_ended) _deadOverlay(),
              if (_banner != null)
                Positioned(
                  top: _screen.height * 0.22,
                  left: 0,
                  right: 0,
                  child: IgnorePointer(
                    child: Center(
                      child: Text(_banner!, style: hud(24, color: _bannerColor)),
                    ),
                  ),
                ),
              if (_ended) _endOverlay(),
            ],
          );
        }),
      ),
    );
  }

  String? _labelFor(DetectedBody b) {
    final others = net.players.values.where((p) => p.id != net.myId).toList();
    if (others.isEmpty) return null;
    if (others.length == 1) return others.first.name;
    if (!b.hasColor || b.sat < 0.22) return null;
    NetPlayer? best;
    var bestD = 1e9;
    for (final p in others) {
      final d = hueDistance(b.hue, HSVColor.fromColor(playerColor(p.color)).hue);
      if (d < bestD) {
        bestD = d;
        best = p;
      }
    }
    return bestD <= 50 ? best?.name : null;
  }

  Widget _topBar() {
    final me = net.me;
    final remaining = _endsAt.difference(DateTime.now());
    final secs = remaining.inSeconds.clamp(0, 99999).toInt();
    final clock = '${(secs ~/ 60).toString().padLeft(2, '0')}:${(secs % 60).toString().padLeft(2, '0')}';
    final protected = DateTime.now().isBefore(_protectedUntil) && _alive && _started;

    Widget scoreWidget;
    if (net.rules.teams) {
      final totals = [0, 0];
      for (final p in net.players.values) {
        totals[p.team.clamp(0, 1).toInt()] += p.kills;
      }
      scoreWidget = Row(mainAxisSize: MainAxisSize.min, children: [
        Text('${totals[0]}', style: hud(26, color: teamColors[0])),
        Text('  —  ', style: hud(18, color: AppColors.dim)),
        Text('${totals[1]}', style: hud(26, color: teamColors[1])),
      ]);
    } else {
      final sorted = net.sortedPlayers;
      final leader = sorted.isNotEmpty ? sorted.first : null;
      scoreWidget = Column(mainAxisSize: MainAxisSize.min, children: [
        Text('LEŞ: ${me?.kills ?? 0}  ÖLÜM: ${me?.deaths ?? 0}', style: hud(14)),
        if (leader != null)
          Text('LİDER: ${leader.name} (${leader.kills}/${net.rules.killLimit})',
              style: hud(11, color: playerColor(leader.color))),
      ]);
    }

    return Positioned(
      top: 8,
      left: 10,
      right: 10,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GestureDetector(
            onTap: _confirmExit,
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
                Row(children: [
                  Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: playerColor(me?.color ?? GameSettings.I.colorIndex),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(me?.name ?? GameSettings.I.name, style: hud(13)),
                  if (net.rules.teams && me != null) ...[
                    const SizedBox(width: 8),
                    Text(teamNames[me.team.clamp(0, 1).toInt()], style: hud(10, color: teamColors[me.team.clamp(0, 1).toInt()])),
                  ],
                  if (protected) ...[
                    const SizedBox(width: 8),
                    const Icon(Icons.shield, color: AppColors.neon, size: 16),
                    Text(' KORUMA', style: hud(10, color: AppColors.neon)),
                  ],
                ]),
                const SizedBox(height: 4),
                HealthBar(value: _hp, width: 180),
              ],
            ),
          ),
          Expanded(
            child: IgnorePointer(
              child: Column(
                children: [
                  Text(clock, style: hud(22, color: secs < 30 ? AppColors.red : Colors.white)),
                  scoreWidget,
                ],
              ),
            ),
          ),
          IgnorePointer(
            child: SizedBox(
              width: 220,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (final f in _feed)
                    Container(
                      margin: const EdgeInsets.only(bottom: 3),
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(color: Colors.black45, borderRadius: BorderRadius.circular(6)),
                      child: Text(f.text, style: hud(11, color: f.color, spacing: 0.5)),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _countdownOverlay() {
    return IgnorePointer(
      child: Container(
        color: Colors.black38,
        alignment: Alignment.center,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('HAZIRLAN', style: hud(20, color: AppColors.neon)),
            Text('${_count.clamp(0, 99)}', style: hud(96)),
            Text('Dağılın ve siper alın!', style: hud(14, color: AppColors.dim, weight: FontWeight.w500)),
          ],
        ),
      ),
    );
  }

  Widget _deadOverlay() {
    final left = _respawnAt == null ? 0 : _respawnAt!.difference(DateTime.now()).inSeconds + 1;
    return IgnorePointer(
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('ELENDİN', style: hud(52, color: AppColors.red)),
            if (_killedBy != null) Text('Seni vuran: $_killedBy', style: hud(16)),
            const SizedBox(height: 8),
            Text('Yeniden doğma: ${left.clamp(0, 99)}', style: hud(18, color: AppColors.yellow)),
          ],
        ),
      ),
    );
  }

  Widget _cameraErrorPanel() {
    return Center(
      child: GlassPanel(
        color: AppColors.red,
        child: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.no_photography, color: AppColors.red, size: 36),
              const SizedBox(height: 8),
              Text(_camError!, textAlign: TextAlign.center, style: hud(13, weight: FontWeight.w500, spacing: 0.3)),
              const SizedBox(height: 10),
              NeonButton(label: 'TEKRAR DENE', icon: Icons.refresh, onTap: _initCamera),
            ],
          ),
        ),
      ),
    );
  }

  Widget _endOverlay() {
    final sorted = net.sortedPlayers;
    String title;
    Color titleColor = AppColors.yellow;
    if (net.rules.teams) {
      final totals = [0, 0];
      for (final p in sorted) {
        totals[p.team.clamp(0, 1).toInt()] += p.kills;
      }
      if (totals[0] == totals[1]) {
        title = 'BERABERE';
      } else {
        final w = totals[0] > totals[1] ? 0 : 1;
        title = '${teamNames[w]} KAZANDI';
        titleColor = teamColors[w];
      }
    } else {
      title = sorted.isEmpty ? 'OYUN BİTTİ' : 'KAZANAN: ${sorted.first.name}';
      if (sorted.isNotEmpty) titleColor = playerColor(sorted.first.color);
    }
    return Container(
      color: Colors.black.withOpacity(0.8),
      alignment: Alignment.center,
      child: GlassPanel(
        child: SizedBox(
          width: 460,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('OYUN BİTTİ', style: hud(14, color: AppColors.dim)),
              Text(title, style: hud(26, color: titleColor)),
              const SizedBox(height: 10),
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: _screen.height * 0.45),
                child: SingleChildScrollView(
                  child: Column(
                    children: [
                      for (var i = 0; i < sorted.length; i++)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 3),
                          child: Row(
                            children: [
                              SizedBox(width: 28, child: Text('${i + 1}.', style: hud(14, color: AppColors.dim))),
                              Container(
                                width: 12,
                                height: 12,
                                decoration: BoxDecoration(shape: BoxShape.circle, color: playerColor(sorted[i].color)),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  sorted[i].name + (sorted[i].id == net.myId ? '  (SEN)' : ''),
                                  style: hud(14, color: sorted[i].id == net.myId ? AppColors.neon : Colors.white),
                                ),
                              ),
                              Text('${sorted[i].kills} leş  ·  ${sorted[i].deaths} ölüm', style: hud(13)),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              if (net.lastReward > 0) ...[
                const SizedBox(height: 8),
                Text('KAZANDIĞIN PARA: +\$${net.lastReward}   ·   BAKİYE: \$${GameSettings.I.money}', style: hud(15, color: AppColors.yellow)),
              ],
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (net.active)
                    NeonButton(
                      label: 'LOBİYE DÖN',
                      icon: Icons.groups,
                      onTap: () => Navigator.of(context).pop(),
                    ),
                  const SizedBox(width: 12),
                  NeonButton(
                    label: 'MENÜ',
                    icon: Icons.home,
                    color: AppColors.red,
                    onTap: () async {
                      await net.leave();
                      if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
                    },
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

/// Algılanan kişilerin etrafına AR hedef çerçevesi çizer.
class _BodyPainter extends CustomPainter {
  _BodyPainter(this.tracker, this.tick, this.locked, this.screen, this.labelFor)
      : super(repaint: Listenable.merge([tick, locked]));

  final BodyTracker tracker;
  final ValueNotifier<int> tick;
  final ValueNotifier<bool> locked;
  final Size screen;
  final String? Function(DetectedBody) labelFor;

  @override
  void paint(Canvas canvas, Size size) {
    final age = DateTime.now().millisecondsSinceEpoch - tracker.lastUpdateMs;
    if (age > 800) return;
    final c = size.center(Offset.zero);
    for (final b in tracker.bodies) {
      final isLocked = b.hitTest(c, tolerance: 4) != HitKind.miss;
      final col = isLocked ? AppColors.red : AppColors.neon;

      // Silik iskelet (tarama efekti)
      final bone = Paint()
        ..color = col.withOpacity(0.28)
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round;
      for (final l in b.limbs) {
        canvas.drawLine(l[0], l[1], bone);
      }
      final head = b.headCenter;
      if (head != null) {
        canvas.drawCircle(
            head,
            b.headRadius,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.5
              ..color = col.withOpacity(0.35));
      }

      // Köşe çerçeveleri
      final r = b.box;
      final len = (r.shortestSide * 0.18).clamp(10.0, 40.0).toDouble();
      final p = Paint()
        ..color = col.withOpacity(isLocked ? 0.95 : 0.7)
        ..strokeWidth = isLocked ? 3.5 : 2.5
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.square;
      void corner(Offset o, double dx, double dy) {
        canvas.drawLine(o, o + Offset(dx * len, 0), p);
        canvas.drawLine(o, o + Offset(0, dy * len), p);
      }

      corner(r.topLeft, 1, 1);
      corner(r.topRight, -1, 1);
      corner(r.bottomLeft, 1, -1);
      corner(r.bottomRight, -1, -1);

      final label = labelFor(b);
      final tp = TextPainter(
        text: TextSpan(
          text: label == null ? (isLocked ? 'HEDEF' : 'TESPİT') : label.toUpperCase(),
          style: TextStyle(
            color: col,
            fontSize: 12,
            fontWeight: FontWeight.w800,
            letterSpacing: 1.2,
            shadows: const [Shadow(color: Colors.black, blurRadius: 4)],
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(r.left, r.top - tp.height - 4));
      if (b.hasColor) {
        final hsv = HSVColor.fromAHSV(1, b.hue, b.sat.clamp(0.0, 1.0).toDouble(), b.val.clamp(0.0, 1.0).toDouble());
        canvas.drawCircle(Offset(r.left + tp.width + 10, r.top - tp.height / 2 - 4), 5, Paint()..color = hsv.toColor());
      }
    }
  }

  @override
  bool shouldRepaint(covariant _BodyPainter old) => true;
}

class _Pk {
  _Pk(this.id, this.kind, this.az, this.el);
  final int id;
  final String kind;
  final double az;
  final double el;
}
