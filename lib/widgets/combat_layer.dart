import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../audio.dart';
import '../settings.dart';
import '../theme.dart';
import '../weapons.dart';

/// Silah, nişangah, ateş/şarjör düğmeleri, geri tepme ve hasar efektleri.
/// Hem çok oyunculu savaşta hem antrenmanda kullanılır.
class CombatLayer extends StatefulWidget {
  const CombatLayer({
    super.key,
    required this.weapon,
    required this.onShot,
    required this.locked,
    this.enabled = true,
    this.onZoom,
    this.onSwitchWeapon,
  });

  final Weapon weapon;

  /// Ateş edildiğinde isabet kontrolü yapar.
  final HitKind Function() onShot;

  /// Nişangah bir hedefin üstünde mi?
  final ValueListenable<bool> locked;
  final bool enabled;
  final ValueChanged<bool>? onZoom;
  final VoidCallback? onSwitchWeapon;

  static Rect reloadRect(Size s, Weapon wp) {
    final k = s.height / 720;
    return Rect.fromLTWH(s.width / 2 + wp.rl.left * k, s.height - (720 - wp.rl.top) * k, wp.rl.width * k, (720 - wp.rl.top) * k);
  }

  static Rect gunRect(Size s, Weapon wp) {
    // Birinci şahıs: silah arkadan, namlu ileri (nişangâha) bakar, dipçik ekranın altından çıkar.
    // 3D antrenman görünümüyle aynı oran: 720 birim yükseklik referansı.
    final k = s.height / 720;
    final w = wp.src.width * k;
    final h = wp.src.height * k;
    return Rect.fromLTWH(s.width / 2 + wp.ox * k, s.height - h, w, h);
  }

  @override
  State<CombatLayer> createState() => CombatLayerState();
}

class CombatLayerState extends State<CombatLayer> with TickerProviderStateMixin {
  late int ammo = widget.weapon.mag;
  bool reloading = false;
  bool zoomed = false;

  /// Mermi paketi alınınca şarjör dolar.
  void refillAmmo() {
    if (mounted) setState(() => ammo = widget.weapon.mag);
  }

  bool _headshot = false;
  bool _triggerHeld = false;
  DateTime _lastShot = DateTime.fromMillisecondsSinceEpoch(0);
  Timer? _autoTimer;
  final math.Random _rng = math.Random();
  double _kickX = 0;

  late final AnimationController _recoil =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 170));
  late final AnimationController _hit = AnimationController(vsync: this, duration: const Duration(milliseconds: 280));
  late final AnimationController _damage =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 650));
  late final AnimationController _beam = AnimationController(vsync: this, duration: const Duration(milliseconds: 110));
  late final AnimationController _reload = AnimationController(vsync: this);
  late final AnimationController _swap = AnimationController(vsync: this, duration: const Duration(milliseconds: 380));
  late final AnimationController _idle = AnimationController(vsync: this, duration: const Duration(seconds: 3))
    ..repeat();

  // Boş kovan ve duman efektleri
  final List<_Casing> _casings = [];
  final List<_Smoke> _smokes = [];
  final ValueNotifier<int> _fxTick = ValueNotifier<int>(0);
  late final Ticker _fxTicker;
  Duration _fxLast = Duration.zero;
  DateTime _lastCasingSfx = DateTime.fromMillisecondsSinceEpoch(0);
  Size _size = Size.zero;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      for (var i = 0; i < kReloadFrames; i++) {
        precacheImage(AssetImage(widget.weapon.reloadFrame(i)), context);
      }
    });
    _fxTicker = createTicker(_fxStep);
  }

  void _fxStep(Duration elapsed) {
    final dt = ((elapsed - _fxLast).inMicroseconds / 1e6).clamp(0.0, 0.05).toDouble();
    _fxLast = elapsed;
    for (final c in _casings) {
      c.v = c.v + Offset(0, 2200 * dt);
      c.p = c.p + c.v * dt;
      c.rot += c.vr * dt;
      c.life -= dt;
    }
    _casings.removeWhere((c) => c.life <= 0 || c.p.dy > _size.height + 40);
    for (final m in _smokes) {
      m.p = m.p + Offset(-18 * dt, -46 * dt);
      m.r += 60 * dt;
      m.life -= dt;
    }
    _smokes.removeWhere((m) => m.life <= 0);
    _fxTick.value++;
    if (_casings.isEmpty && _smokes.isEmpty) _fxTicker.stop();
  }

  void _startFx() {
    if (!_fxTicker.isActive) {
      _fxLast = Duration.zero;
      _fxTicker.start();
    }
  }

  void _spawnCasing() {
    if (!mounted || _size.isEmpty) return;
    final w = widget.weapon;
    final gun = CombatLayer.gunRect(_size, widget.weapon);
    final ej = Offset(gun.left + gun.width * w.eject.dx, gun.top + gun.height * w.eject.dy);
    _casings.add(_Casing(
      ej,
      Offset(160 + _rng.nextDouble() * 200, -560 - _rng.nextDouble() * 260),
      _rng.nextDouble() * 6,
      (_rng.nextDouble() - 0.5) * 36,
      w.zoom > 1 ? 1.25 : 1.0,
    ));
    _startFx();
  }

  @override
  void didUpdateWidget(covariant CombatLayer old) {
    super.didUpdateWidget(old);
    if (old.weapon != widget.weapon) {
      _triggerUp();
      _reload.stop();
      reloading = false;
      ammo = widget.weapon.mag;
      if (zoomed) _setZoom(false);
      _swap.forward(from: 0);
    }
    if (!widget.enabled && old.enabled) {
      _triggerUp();
      if (zoomed) _setZoom(false);
    }
  }

  @override
  void dispose() {
    _autoTimer?.cancel();
    _recoil.dispose();
    _hit.dispose();
    _damage.dispose();
    _beam.dispose();
    _fxTicker.dispose();
    _fxTick.dispose();
    _reload.dispose();
    _swap.dispose();
    _idle.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------ public API

  void flashDamage() => _damage.forward(from: 0);

  void refill() {
    _reload.stop();
    setState(() {
      reloading = false;
      ammo = widget.weapon.mag;
    });
  }

  void reload() {
    if (reloading || ammo == widget.weapon.mag || !widget.enabled) return;
    _triggerUp();
    if (zoomed) _setZoom(false);
    setState(() => reloading = true);
    Sfx.I.play(widget.weapon.reloadSfx);
    Haptics.light();
    _reload.duration = widget.weapon.reload;
    _reload.forward(from: 0).whenComplete(() {
      if (!mounted || !reloading) return;
      setState(() {
        reloading = false;
        ammo = widget.weapon.mag;
      });
    });
  }

  // ------------------------------------------------------------ firing

  void _triggerDown() {
    if (!widget.enabled) return;
    _triggerHeld = true;
    _fire();
    if (widget.weapon.automatic) {
      _autoTimer?.cancel();
      _autoTimer = Timer.periodic(widget.weapon.fireDelay, (_) {
        if (_triggerHeld) _fire();
      });
    }
  }

  void _triggerUp() {
    _triggerHeld = false;
    _autoTimer?.cancel();
    _autoTimer = null;
  }

  void _fire() {
    if (!mounted || !widget.enabled) {
      _triggerUp();
      return;
    }
    if (reloading) return;
    final now = DateTime.now();
    if (now.difference(_lastShot) < widget.weapon.fireDelay - const Duration(milliseconds: 20)) return;
    if (ammo <= 0) {
      Sfx.I.play('empty');
      _triggerUp();
      reload();
      return;
    }
    _lastShot = now;
    setState(() => ammo--);
    Sfx.I.play(widget.weapon.sfx);
    if (widget.weapon.recoil > 0.8) {
      Haptics.heavy();
    } else {
      Haptics.medium();
    }
    _kickX = (_rng.nextDouble() - 0.5) * 2;
    _recoil.forward(from: 0);
    _beam.forward(from: 0);
    // Namlu dumanı + boş kovan
    final w = widget.weapon;
    if (!zoomed && !_size.isEmpty) {
      final gun = CombatLayer.gunRect(_size, widget.weapon);
      final mz = Offset(gun.left + gun.width * w.muzzle.dx, gun.top + gun.height * w.muzzle.dy);
      _smokes.add(_Smoke(mz, 10 + _rng.nextDouble() * 8, 0.7 + _rng.nextDouble() * 0.4));
      _startFx();
    }
    if (w.zoom > 1) {
      Future.delayed(w.casingDelay - const Duration(milliseconds: 300), _spawnCasing);
    } else {
      _spawnCasing();
    }
    Future.delayed(w.casingDelay, () {
      final t = DateTime.now();
      if (t.difference(_lastCasingSfx).inMilliseconds < 170) return;
      _lastCasingSfx = t;
      Sfx.I.play('casing', volume: 0.55);
    });
    final result = widget.onShot();
    if (result != HitKind.miss) {
      _headshot = result == HitKind.head;
      _hit.forward(from: 0);
      Sfx.I.play('hit', volume: 0.9);
    }
    if (widget.weapon.zoom > 1 && zoomed) {
      // Nişancı tüfeği atıştan sonra dürbünden çıkar (gerçekçi sürgü hissi)
      Future.delayed(const Duration(milliseconds: 250), () {
        if (mounted && zoomed) _setZoom(false);
      });
    }
    if (ammo == 0) {
      Future.delayed(const Duration(milliseconds: 350), () {
        if (mounted && ammo == 0 && !reloading) reload();
      });
    }
  }

  void _setZoom(bool z) {
    if (widget.weapon.zoom <= 1) return;
    setState(() => zoomed = z);
    widget.onZoom?.call(z);
  }

  // ------------------------------------------------------------ build

  @override
  Widget build(BuildContext context) {
    final w = widget.weapon;
    return LayoutBuilder(builder: (context, cons) {
      final size = Size(cons.maxWidth, cons.maxHeight);
      _size = size;
      final gun = CombatLayer.gunRect(size, w);
      final muzzle = Offset(gun.left + gun.width * w.muzzle.dx, gun.top + gun.height * w.muzzle.dy);
      return Stack(
        fit: StackFit.expand,
        children: [
          // Dürbün, nişangah ve isabet işareti
          IgnorePointer(
            child: CustomPaint(
              painter: _HudPainter(
                locked: widget.locked,
                recoil: _recoil,
                beam: _beam,
                hit: _hit,
                headshot: () => _headshot,
                zoomed: zoomed,
                accent: w.accent,
                muzzle: muzzle,
                kick: () => _kickX,
              ),
            ),
          ),
          // Silah görseli (dürbündeyken gizli)
          if (!zoomed)
            IgnorePointer(
              child: AnimatedBuilder(
                animation: Listenable.merge([_recoil, _idle, _reload, _swap]),
                builder: (context, _) {
                  final r = Curves.easeOut.transform(1 - _recoil.value) * (_recoil.isAnimating ? 1 : 0);
                  final sway = math.sin(_idle.value * 2 * math.pi);
                  const reloadDip = 0.0;
                  const shake = 0.0;
                  final rf = reloading ? (_reload.value * (kReloadFrames - 1)).round().clamp(0, kReloadFrames - 1) : -1;
                  final up = _swap.isAnimating ? 1 - Curves.easeOutCubic.transform(_swap.value) : 0.0;
                  final dx = r * 26 * w.recoil + sway * 3 + _kickX * r * 6 + shake + up * gun.width * 0.18;
                  final dy = r * 34 * w.recoil + math.cos(_idle.value * 4 * math.pi) * 2 + reloadDip * gun.height * 0.45 + up * gun.height * 0.85;
                  final rot = r * 0.10 * w.recoil + reloadDip * 0.35 - up * 0.45;
                  final flashOn = _beam.isAnimating && _beam.value < 0.55;
                  final flashW = gun.width * (0.5 + 0.12 * _kickX.abs()) * (0.7 + 0.3 * w.recoil);
                  final flashH = flashW / 2;
                  return Stack(
                    children: [
                      Positioned.fromRect(
                        rect: (rf >= 0 ? CombatLayer.reloadRect(_size, w) : gun).shift(Offset(dx, dy)),
                        child: Transform.rotate(
                          angle: rot,
                          alignment: const Alignment(0.6, 0.8),
                          child: ColorFiltered(
                            colorFilter: skinFilter(GameSettings.I.skin) ?? const ColorFilter.mode(Colors.transparent, BlendMode.dst),
                            child: Image.asset(rf >= 0 ? w.reloadFrame(rf) : w.image, fit: BoxFit.fill, gaplessPlayback: true, filterQuality: FilterQuality.medium),
                          ),
                        ),
                      ),
                      if (flashOn)
                        Positioned(
                          left: muzzle.dx + dx - flashW * 0.75,
                          top: muzzle.dy + dy - flashH * 0.5,
                          width: flashW,
                          height: flashH,
                          child: Transform.rotate(
                            angle: 0.28 + rot + _kickX * 0.08,
                            alignment: const Alignment(0.5, 0),
                            child: Opacity(
                              opacity: (1 - _beam.value / 0.55).clamp(0.0, 1.0).toDouble(),
                              child: Image.asset('assets/images/muzzle_flash.png', fit: BoxFit.fill),
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
          // Duman ve boş kovanlar
          IgnorePointer(
            child: CustomPaint(painter: _FxPainter(_casings, _smokes, _fxTick)),
          ),
          // Hasar alınca kırmızı kenar efekti
          IgnorePointer(
            child: AnimatedBuilder(
              animation: _damage,
              builder: (context, _) {
                final t = _damage.isAnimating ? (1 - _damage.value) : 0.0;
                if (t <= 0) return const SizedBox.shrink();
                return Container(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      radius: 0.95,
                      colors: [Colors.transparent, AppColors.red.withOpacity(0.75 * t)],
                      stops: const [0.45, 1.0],
                    ),
                  ),
                );
              },
            ),
          ),
          // Mermi sayacı
          Positioned(
            right: 18,
            top: size.height * 0.62,
            child: IgnorePointer(child: _ammoBox(w)),
          ),
          // Sol taraf: ateş + şarjör
          Positioned(
            left: 22,
            bottom: 26,
            child: _FireButton(onDown: _triggerDown, onUp: _triggerUp, size: 92, color: w.accent),
          ),
          Positioned(
            left: 128,
            bottom: 30,
            child: _RoundButton(
              icon: Icons.autorenew,
              label: 'ŞARJÖR',
              onTap: reload,
              active: reloading,
            ),
          ),
          if (widget.onSwitchWeapon != null)
            Positioned(
              left: 128,
              bottom: 108,
              child: _RoundButton(
                icon: Icons.swap_horiz,
                label: 'SİLAH',
                onTap: () {
                  if (!reloading) widget.onSwitchWeapon!();
                },
              ),
            ),
          // Sağ taraf: ana ateş düğmesi + dürbün
          Positioned(
            right: 26,
            top: size.height * 0.30,
            child: _FireButton(onDown: _triggerDown, onUp: _triggerUp, size: 104, color: w.accent),
          ),
          if (w.zoom > 1)
            Positioned(
              right: 144,
              top: size.height * 0.33,
              child: _RoundButton(
                icon: zoomed ? Icons.zoom_out : Icons.zoom_in,
                label: 'DÜRBÜN',
                onTap: () => _setZoom(!zoomed),
                active: zoomed,
              ),
            ),
        ],
      );
    });
  }

  Widget _ammoBox(Weapon w) {
    final low = ammo <= (w.mag / 4).ceil();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.black.withOpacity(0.45),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: w.accent.withOpacity(0.6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(w.name, style: hud(10, color: w.accent)),
          if (reloading)
            AnimatedBuilder(
              animation: _reload,
              builder: (context, _) => SizedBox(
                width: 90,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text('DOLDURULUYOR', style: hud(12, color: AppColors.yellow)),
                    const SizedBox(height: 3),
                    LinearProgressIndicator(
                      value: _reload.value,
                      color: AppColors.yellow,
                      backgroundColor: Colors.white12,
                      minHeight: 4,
                    ),
                  ],
                ),
              ),
            )
          else
            RichText(
              text: TextSpan(children: [
                TextSpan(text: '$ammo', style: hud(28, color: low ? AppColors.red : Colors.white)),
                TextSpan(text: ' / ${w.mag}', style: hud(14, color: AppColors.dim)),
              ]),
            ),
        ],
      ),
    );
  }
}

class _FireButton extends StatefulWidget {
  const _FireButton({required this.onDown, required this.onUp, required this.size, required this.color});

  final VoidCallback onDown;
  final VoidCallback onUp;
  final double size;
  final Color color;

  @override
  State<_FireButton> createState() => _FireButtonState();
}

class _FireButtonState extends State<_FireButton> {
  bool _down = false;

  void _set(bool d) {
    if (_down == d) return;
    setState(() => _down = d);
    if (d) {
      widget.onDown();
    } else {
      widget.onUp();
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.color;
    return Listener(
      onPointerDown: (_) => _set(true),
      onPointerUp: (_) => _set(false),
      onPointerCancel: (_) => _set(false),
      child: AnimatedScale(
        scale: _down ? 0.9 : 1,
        duration: const Duration(milliseconds: 70),
        child: Container(
          width: widget.size,
          height: widget.size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: _down ? c.withOpacity(0.55) : Colors.black.withOpacity(0.35),
            border: Border.all(color: c, width: 3),
            boxShadow: [BoxShadow(color: c.withOpacity(_down ? 0.8 : 0.35), blurRadius: _down ? 26 : 14)],
          ),
          child: Icon(Icons.gps_fixed, color: Colors.white, size: widget.size * 0.45),
        ),
      ),
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({required this.icon, required this.label, required this.onTap, this.active = false});

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final c = active ? AppColors.yellow : Colors.white;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.black.withOpacity(0.4),
              border: Border.all(color: c.withOpacity(0.8), width: 2),
            ),
            child: Icon(icon, color: c, size: 28),
          ),
          const SizedBox(height: 3),
          Text(label, style: hud(9, color: c)),
        ],
      ),
    );
  }
}

class _HudPainter extends CustomPainter {
  _HudPainter({
    required this.locked,
    required this.recoil,
    required this.beam,
    required this.hit,
    required this.headshot,
    required this.zoomed,
    required this.accent,
    required this.muzzle,
    required this.kick,
  }) : super(repaint: Listenable.merge([locked, recoil, beam, hit]));

  final ValueListenable<bool> locked;
  final Animation<double> recoil;
  final Animation<double> beam;
  final Animation<double> hit;
  final bool Function() headshot;
  final bool zoomed;
  final Color accent;
  final Offset muzzle;
  final double Function() kick;

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final isLocked = locked.value;
    final col = isLocked ? AppColors.red : Colors.white;
    final spread = recoil.value > 0 && recoil.value < 1 ? (1 - recoil.value) * 14 : 0.0;

    // Merminin çarptığı noktada küçük kıvılcım/toz
    if (!zoomed && beam.value > 0 && beam.value < 1) {
      final a = 1 - beam.value;
      canvas.drawCircle(c, 3 + 9 * beam.value, Paint()..color = const Color(0xFFFFC266).withOpacity(0.55 * a));
    }

    if (zoomed) {
      // Dürbün görünümü
      final r = size.height * 0.46;
      final path = Path()
        ..fillType = PathFillType.evenOdd
        ..addRect(Offset.zero & size)
        ..addOval(Rect.fromCircle(center: c, radius: r));
      canvas.drawPath(path, Paint()..color = Colors.black.withOpacity(0.92));
      canvas.drawCircle(
          c,
          r,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 6
            ..color = Colors.black);
      canvas.drawCircle(
          c,
          r - 4,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2
            ..color = accent.withOpacity(0.6));
      final thin = Paint()
        ..color = col.withOpacity(0.9)
        ..strokeWidth = 1.4;
      canvas.drawLine(Offset(c.dx - r, c.dy), Offset(c.dx + r, c.dy), thin);
      canvas.drawLine(Offset(c.dx, c.dy - r), Offset(c.dx, c.dy + r), thin);
      final thick = Paint()
        ..color = Colors.black
        ..strokeWidth = 5;
      canvas.drawLine(Offset(c.dx - r, c.dy), Offset(c.dx - r * 0.35, c.dy), thick);
      canvas.drawLine(Offset(c.dx + r * 0.35, c.dy), Offset(c.dx + r, c.dy), thick);
      canvas.drawLine(Offset(c.dx, c.dy + r * 0.35), Offset(c.dx, c.dy + r), thick);
      for (var i = 1; i <= 4; i++) {
        final y = c.dy + i * r * 0.07;
        canvas.drawLine(Offset(c.dx - 6, y), Offset(c.dx + 6, y), thin);
      }
      canvas.drawCircle(c, 2.5, Paint()..color = AppColors.red);
    } else {
      // Klasik nişangah
      final gap = (isLocked ? 7.0 : 10.0) + spread;
      const len = 14.0;
      final shadow = Paint()
        ..color = Colors.black54
        ..strokeWidth = 4.5
        ..strokeCap = StrokeCap.round;
      final p = Paint()
        ..color = col
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round;
      for (final paint in [shadow, p]) {
        canvas.drawLine(Offset(c.dx - gap - len, c.dy), Offset(c.dx - gap, c.dy), paint);
        canvas.drawLine(Offset(c.dx + gap, c.dy), Offset(c.dx + gap + len, c.dy), paint);
        canvas.drawLine(Offset(c.dx, c.dy - gap - len), Offset(c.dx, c.dy - gap), paint);
        canvas.drawLine(Offset(c.dx, c.dy + gap), Offset(c.dx, c.dy + gap + len), paint);
      }
      canvas.drawCircle(c, 2.6, Paint()..color = col);
      if (isLocked) {
        canvas.drawCircle(
            c,
            gap + len + 6,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.5
              ..color = AppColors.red.withOpacity(0.7));
      }
    }

    // İsabet işareti (X)
    if (hit.value > 0 && hit.value < 1) {
      final a = 1 - hit.value;
      final hs = headshot();
      final hp = Paint()
        ..color = (hs ? AppColors.red : Colors.white).withOpacity(a)
        ..strokeWidth = hs ? 3.5 : 2.8
        ..strokeCap = StrokeCap.round;
      final d1 = 9.0 + hit.value * 6;
      final d2 = d1 + (hs ? 14 : 10);
      for (final s in [
        const Offset(1, 1),
        const Offset(-1, 1),
        const Offset(1, -1),
        const Offset(-1, -1),
      ]) {
        canvas.drawLine(c + s * d1, c + s * d2, hp);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _HudPainter old) =>
      old.zoomed != zoomed || old.accent != accent || old.muzzle != muzzle;
}


class _Casing {
  Offset p;
  Offset v;
  double rot;
  final double vr;
  double life = 1.1;
  final double scale;
  _Casing(this.p, this.v, this.rot, this.vr, this.scale);
}

class _Smoke {
  Offset p;
  double r;
  double life;
  final double maxLife;
  _Smoke(this.p, this.r, this.life) : maxLife = life;
}

class _FxPainter extends CustomPainter {
  _FxPainter(this.casings, this.smokes, Listenable tick) : super(repaint: tick);

  final List<_Casing> casings;
  final List<_Smoke> smokes;

  @override
  void paint(Canvas canvas, Size size) {
    for (final m in smokes) {
      final a = (m.life / m.maxLife).clamp(0.0, 1.0).toDouble();
      canvas.drawCircle(
        m.p,
        m.r,
        Paint()
          ..shader = RadialGradient(colors: [
            const Color(0xFFBFBFBF).withOpacity(0.35 * a),
            const Color(0xFF9A9A9A).withOpacity(0.0),
          ]).createShader(Rect.fromCircle(center: m.p, radius: m.r)),
      );
    }
    for (final c in casings) {
      canvas.save();
      canvas.translate(c.p.dx, c.p.dy);
      canvas.rotate(c.rot);
      canvas.scale(c.scale);
      const body = Rect.fromLTWH(-9, -3.2, 18, 6.4);
      canvas.drawRRect(
        RRect.fromRectAndRadius(body, const Radius.circular(2)),
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFFFFE9A8), Color(0xFFD9A441), Color(0xFF8A5A12)],
          ).createShader(body),
      );
      canvas.drawRect(const Rect.fromLTWH(7, -3.2, 2, 6.4), Paint()..color = const Color(0xFF6E470E));
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _FxPainter oldDelegate) => false;
}
