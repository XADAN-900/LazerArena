import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../audio.dart';
import '../net.dart';
import '../settings.dart';
import '../theme.dart';
import '../vision.dart';
import '../weapons.dart';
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

  StreamSubscription<Map<String, dynamic>>? _sub;
  Timer? _clock;

  int _weaponIndex = 0;
  int _money = 0;
  final Set<int> _owned = <int>{0};
  bool _shopOpen = false;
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
    _clock = Timer.periodic(const Duration(seconds: 1), (_) => _tickClock());
    if (_count > 0) Sfx.I.play('beep');
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    WakelockPlus.disable().catchError((Object _) {});
    _sub?.cancel();
    net.removeListener(_onNet);
    _clock?.cancel();
    _bannerTimer?.cancel();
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
        _takeDamage(dmg, from, m['head'] == true);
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
          setState(() => _money += 150);
          _showBanner('ELİMİNE ETTİN: $vn  +\$150', AppColors.green);
        }
        break;
      case 'end':
        setState(() {
          _ended = true;
          _alive = true;
        });
        Sfx.I.play('go');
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

  HitKind _onShot() {
    if (!_canPlay) return HitKind.miss;
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now - _tracker.lastUpdateMs > 700) return HitKind.miss;
    final c = _screen.center(Offset.zero);
    DetectedBody? best;
    var kind = HitKind.miss;
    for (final b in _tracker.bodies) {
      final k = b.hitTest(c, tolerance: 3);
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
    if (mounted) setState(() => _money += kind == HitKind.head ? 15 : 10);
    return kind;
  }

  /// Vurulan kişinin kim olduğunu bulur: tek rakip varsa o, yoksa tişört renginden.
  NetPlayer? _identify(DetectedBody body) {
    final others = net.players.values.where((p) => p.id != net.myId).toList();
    if (others.isEmpty) return null;
    if (others.length == 1) return others.first;
    final colorKnown = body.hasColor && body.sat > 0.22 && body.val > 0.12;
    if (!colorKnown) {
      _hint('RENK TANINAMADI – rakibin tişörtü görünsün');
      return null;
    }
    NetPlayer? best;
    var bestD = 1e9;
    for (final p in others) {
      final d = hueDistance(body.hue, HSVColor.fromColor(playerColor(p.color)).hue);
      if (d < bestD) {
        bestD = d;
        best = p;
      }
    }
    if (bestD > 50) {
      _hint('RENK EŞLEŞMEDİ');
      return null;
    }
    return best;
  }

  void _switchWeapon() {
    if (!_alive) return;
    var next = _weaponIndex;
    for (var i = 1; i <= weapons.length; i++) {
      final c = (_weaponIndex + i) % weapons.length;
      if (_owned.contains(c)) {
        next = c;
        break;
      }
    }
    if (next == _weaponIndex) {
      _hint('Başka silahın yok. MARKET\'ten yenisini al');
      return;
    }
    setState(() => _weaponIndex = next);
    _onZoom(false);
    Sfx.I.play('empty');
  }


  // ------------------------------------------------------------ market

  Widget _shopButton() {
    return Positioned(
      left: 10,
      top: _screen.height * 0.40,
      child: GestureDetector(
        onTap: () => setState(() => _shopOpen = !_shopOpen),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(
            color: AppColors.panel,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: AppColors.yellow, width: 1.5),
          ),
          child: Text('MARKET  \$$_money', style: hud(13, color: AppColors.yellow)),
        ),
      ),
    );
  }

  void _buy(int i) {
    final price = weaponPrices[i];
    if (_owned.contains(i)) {
      setState(() {
        _weaponIndex = i;
        _shopOpen = false;
      });
      return;
    }
    if (!_owned.contains(i - 1)) {
      _hint('Önce bir önceki silahı al');
      return;
    }
    if (_money < price) {
      _hint('Para yetmiyor: \$$price gerekli');
      return;
    }
    setState(() {
      _money -= price;
      _owned.add(i);
      _weaponIndex = i;
      _shopOpen = false;
    });
    Sfx.I.play('respawn');
    _showBanner('${weapons[i].name} ALINDI', AppColors.green);
  }

  Widget _shopPanel() {
    return Positioned.fill(
      child: GestureDetector(
        onTap: () => setState(() => _shopOpen = false),
        child: Container(
          color: Colors.black.withOpacity(0.6),
          alignment: Alignment.center,
          child: GestureDetector(
            onTap: () {},
            child: Container(
              width: 380,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.panel,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.yellow, width: 1.5),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('MARKET   \$$_money', style: hud(18, color: AppColors.yellow)),
                  const SizedBox(height: 4),
                  Text('Düşman vurarak para kazan, silahları sırayla al', style: hud(10, color: AppColors.dim, weight: FontWeight.w600)),
                  const SizedBox(height: 8),
                  for (var i = 0; i < weapons.length; i++)
                    GestureDetector(
                      onTap: () => _buy(i),
                      child: Container(
                        margin: const EdgeInsets.symmetric(vertical: 3),
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: i == _weaponIndex ? Colors.white12 : Colors.white10,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          children: [
                            Expanded(child: Text(weapons[i].name, style: hud(14))),
                            Text(
                              _owned.contains(i)
                                  ? (i == _weaponIndex ? 'KULLANILIYOR' : 'SEÇ')
                                  : (_owned.contains(i - 1) ? '\$${weaponPrices[i]}' : 'KİLİTLİ'),
                              style: hud(
                                13,
                                color: _owned.contains(i)
                                    ? AppColors.green
                                    : (_owned.contains(i - 1) && _money >= weaponPrices[i] ? AppColors.yellow : AppColors.dim),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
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
              IgnorePointer(
                child: CustomPaint(
                  painter: _BodyPainter(_tracker, _visionTick, _locked, _screen, _labelFor),
                ),
              ),
              if (!_alive) IgnorePointer(child: Container(color: Colors.black.withOpacity(0.55))),
              CombatLayer(
                key: _combat,
                weapon: _weapon,
                onShot: _onShot,
                locked: _locked,
                enabled: _canPlay,
                onZoom: _onZoom,
                onSwitchWeapon: _switchWeapon,
              ),
              _topBar(),
              _shopButton(),
              if (_shopOpen) _shopPanel(),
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
