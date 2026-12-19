import 'dart:math' as math;

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';

import '../audio.dart';
import '../theme.dart';

class NeonButton extends StatelessWidget {
  const NeonButton({
    super.key,
    required this.label,
    required this.onTap,
    this.icon,
    this.color = AppColors.neon,
    this.big = false,
    this.subtitle,
  });

  final String label;
  final String? subtitle;
  final IconData? icon;
  final VoidCallback? onTap;
  final Color color;
  final bool big;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    final c = enabled ? color : Colors.white24;
    return Opacity(
      opacity: enabled ? 1 : 0.6,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: enabled
              ? () {
                  Sfx.I.play('ui');
                  onTap!();
                }
              : null,
          child: Container(
            padding: EdgeInsets.symmetric(horizontal: big ? 22 : 16, vertical: big ? 14 : 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: c, width: 2),
              gradient: LinearGradient(
                colors: [c.withOpacity(0.28), c.withOpacity(0.06)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              boxShadow: enabled ? [BoxShadow(color: c.withOpacity(0.35), blurRadius: 16)] : null,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[
                  Icon(icon, color: c, size: big ? 28 : 20),
                  const SizedBox(width: 12),
                ],
                Flexible(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(label, style: hud(big ? 18 : 14, color: Colors.white)),
                      if (subtitle != null)
                        Text(subtitle!, style: hud(11, color: AppColors.dim, weight: FontWeight.w500, spacing: 0.5)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class GlassPanel extends StatelessWidget {
  const GlassPanel({super.key, required this.child, this.padding = const EdgeInsets.all(14), this.color});

  final Widget child;
  final EdgeInsets padding;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: AppColors.panel,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: (color ?? AppColors.neon).withOpacity(0.45), width: 1.5),
      ),
      child: child,
    );
  }
}

class HealthBar extends StatelessWidget {
  const HealthBar({super.key, required this.value, this.width = 220, this.label});

  /// 0..100
  final double value;
  final double width;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final v = (value / 100).clamp(0.0, 1.0).toDouble();
    final color = Color.lerp(AppColors.red, AppColors.green, v)!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.favorite, color: color, size: 16),
            const SizedBox(width: 6),
            Text('${value.round()}', style: hud(18, color: color)),
            if (label != null) ...[
              const SizedBox(width: 10),
              Text(label!, style: hud(12, color: AppColors.dim)),
            ],
          ],
        ),
        const SizedBox(height: 4),
        Container(
          width: width,
          height: 10,
          decoration: BoxDecoration(
            color: Colors.black54,
            borderRadius: BorderRadius.circular(5),
            border: Border.all(color: Colors.white24),
          ),
          child: Align(
            alignment: Alignment.centerLeft,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: width * v,
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(5),
                boxShadow: [BoxShadow(color: color.withOpacity(0.6), blurRadius: 8)],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Kamera görüntüsünü ekranı dolduracak şekilde (kırparak) gösterir.
class CoverCamera extends StatelessWidget {
  const CoverCamera({super.key, required this.controller});

  final CameraController? controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    if (c == null || !c.value.isInitialized || c.value.previewSize == null) {
      return const GridBackground();
    }
    final ps = c.value.previewSize!;
    final w = math.max(ps.width, ps.height);
    final h = math.min(ps.width, ps.height);
    return ClipRect(
      child: SizedBox.expand(
        child: FittedBox(
          fit: BoxFit.cover,
          child: SizedBox(width: w, height: h, child: CameraPreview(c)),
        ),
      ),
    );
  }
}

/// Kamera yokken / menüde kullanılan hareketli neon ızgara arka planı.
class GridBackground extends StatefulWidget {
  const GridBackground({super.key});

  @override
  State<GridBackground> createState() => _GridBackgroundState();
}

class _GridBackgroundState extends State<GridBackground> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(seconds: 6))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return CustomPaint(painter: _GridPainter(_c), size: Size.infinite);
  }
}

class _GridPainter extends CustomPainter {
  _GridPainter(this.anim) : super(repaint: anim);
  final Animation<double> anim;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF020409), Color(0xFF071526), Color(0xFF0B0F1E)],
        ).createShader(rect),
    );
    final horizon = size.height * 0.48;
    final line = Paint()
      ..color = AppColors.neon.withOpacity(0.22)
      ..strokeWidth = 1.2;
    final cx = size.width / 2;
    for (var i = -14; i <= 14; i++) {
      canvas.drawLine(Offset(cx + i * 18, horizon), Offset(cx + i * size.width * 0.16, size.height), line);
    }
    for (var i = 0; i < 12; i++) {
      final t = ((i + anim.value) / 12);
      final y = horizon + (size.height - horizon) * t * t;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), line..color = AppColors.neon.withOpacity(0.08 + 0.25 * t));
    }
    final glow = Paint()
      ..shader = RadialGradient(colors: [AppColors.neon.withOpacity(0.25), Colors.transparent])
          .createShader(Rect.fromCircle(center: Offset(cx, horizon), radius: size.width * 0.5));
    canvas.drawRect(rect, glow);
    // Uzakta gezinen lazer ışınları
    final t = anim.value * 2 * math.pi;
    final beam = Paint()
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    beam.color = AppColors.red.withOpacity(0.55);
    canvas.drawLine(Offset(size.width * (0.1 + 0.05 * math.sin(t)), size.height * 0.2),
        Offset(size.width * (0.45 + 0.1 * math.cos(t)), horizon - 10), beam);
    beam.color = AppColors.neon.withOpacity(0.55);
    canvas.drawLine(Offset(size.width * (0.9 + 0.05 * math.cos(t)), size.height * 0.25),
        Offset(size.width * (0.55 + 0.1 * math.sin(t)), horizon - 10), beam);
  }

  @override
  bool shouldRepaint(covariant _GridPainter oldDelegate) => false;
}
