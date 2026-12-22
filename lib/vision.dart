import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:camera/camera.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';

import 'weapons.dart';

/// Kamera karesini ML Kit'in istediği NV21 biçimine çevirir.
class Nv21Frame {
  final Uint8List bytes;
  final int width;
  final int height;

  Nv21Frame(this.bytes, this.width, this.height);

  static Nv21Frame? from(CameraImage img) {
    final w = img.width;
    final h = img.height;
    if (img.planes.isEmpty) return null;
    if (img.planes.length == 1) {
      return Nv21Frame(img.planes[0].bytes, w, h);
    }
    if (img.planes.length < 3) return null;
    final yP = img.planes[0];
    final uP = img.planes[1];
    final vP = img.planes[2];
    final out = Uint8List(w * h + 2 * (w ~/ 2) * (h ~/ 2));
    final yRow = yP.bytesPerRow;
    if (yRow == w && yP.bytes.length >= w * h) {
      out.setRange(0, w * h, yP.bytes);
    } else {
      for (var y = 0; y < h; y++) {
        final start = y * yRow;
        if (start + w > yP.bytes.length) break;
        out.setRange(y * w, y * w + w, yP.bytes, start);
      }
    }
    final uRow = uP.bytesPerRow;
    final vRow = vP.bytesPerRow;
    final uPix = uP.bytesPerPixel ?? 1;
    final vPix = vP.bytesPerPixel ?? 1;
    final ub = uP.bytes;
    final vb = vP.bytes;
    var o = w * h;
    final hw = w ~/ 2;
    final hh = h ~/ 2;
    for (var y = 0; y < hh; y++) {
      for (var x = 0; x < hw; x++) {
        final ui = y * uRow + x * uPix;
        final vi = y * vRow + x * vPix;
        out[o++] = vi < vb.length ? vb[vi] : 128;
        out[o++] = ui < ub.length ? ub[ui] : 128;
      }
    }
    return Nv21Frame(out, w, h);
  }

  /// (x, y) ham sensör koordinatındaki pikselin RGB değeri.
  List<int> rgbAt(int x, int y) {
    x = x.clamp(0, width - 1).toInt();
    y = y.clamp(0, height - 1).toInt();
    final yi = y * width + x;
    if (yi >= bytes.length) return const [0, 0, 0];
    final yy = bytes[yi].toDouble();
    final uvi = width * height + (y >> 1) * width + (x & ~1);
    double u = 0;
    double v = 0;
    if (uvi + 1 < bytes.length) {
      v = bytes[uvi] - 128.0;
      u = bytes[uvi + 1] - 128.0;
    }
    final r = (yy + 1.402 * v).round().clamp(0, 255).toInt();
    final g = (yy - 0.344 * u - 0.714 * v).round().clamp(0, 255).toInt();
    final b = (yy + 1.772 * u).round().clamp(0, 255).toInt();
    return [r, g, b];
  }
}

class CamUtil {
  static const Map<DeviceOrientation, int> _orient = {
    DeviceOrientation.portraitUp: 0,
    DeviceOrientation.landscapeLeft: 90,
    DeviceOrientation.portraitDown: 180,
    DeviceOrientation.landscapeRight: 270,
  };

  static int rotationDegrees(CameraDescription cam, DeviceOrientation device) {
    final s = cam.sensorOrientation;
    final d = _orient[device] ?? 0;
    if (cam.lensDirection == CameraLensDirection.front) return (s + d) % 360;
    return (s - d + 360) % 360;
  }

  /// Dik (ekranda görülen) görüntü koordinatından ham sensör koordinatına.
  static math.Point<int> uprightToRaw(double ux, double uy, int rot, int w, int h) {
    switch (rot) {
      case 90:
        return math.Point(uy.round(), (h - 1 - ux).round());
      case 180:
        return math.Point((w - 1 - ux).round(), (h - 1 - uy).round());
      case 270:
        return math.Point((w - 1 - uy).round(), ux.round());
      default:
        return math.Point(ux.round(), uy.round());
    }
  }

  /// BoxFit.cover ile ekrana yayılan görüntü için dönüşüm.
  static Offset toScreen(Offset p, Size img, Size screen) {
    final s = math.max(screen.width / img.width, screen.height / img.height);
    final dx = (screen.width - img.width * s) / 2;
    final dy = (screen.height - img.height * s) / 2;
    return Offset(p.dx * s + dx, p.dy * s + dy);
  }
}

/// Kamerada algılanan bir insan gövdesi (ekran koordinatlarında).
class DetectedBody {
  final Map<PoseLandmarkType, Offset> pts;
  final Rect box;

  /// Gövde (tişört) bölgesinin ortalama rengi: HSV
  double hue = 0;
  double sat = 0;
  double val = 0;
  bool hasColor = false;

  /// Kareler arası izleme: sabit kimlik, hız (px/sn), tanınan oyuncu.
  int id = 0;
  Offset vel = Offset.zero;
  int seenMs = 0;
  int? playerId;
  int playerAt = 0;

  DetectedBody(this.pts, this.box);

  /// Aynı gövdenin [d] kadar kaydırılmış kopyası (hareket tahmini için).
  DetectedBody shifted(Offset d) {
    final n = DetectedBody({for (final e in pts.entries) e.key: e.value + d}, box.shift(d));
    n
      ..hue = hue
      ..sat = sat
      ..val = val
      ..hasColor = hasColor
      ..id = id
      ..vel = vel
      ..seenMs = seenMs
      ..playerId = playerId
      ..playerAt = playerAt;
    return n;
  }

  double get shoulderWidth {
    final l = pts[PoseLandmarkType.leftShoulder];
    final r = pts[PoseLandmarkType.rightShoulder];
    if (l != null && r != null) return math.max((l - r).distance, 24.0);
    return math.max(box.width * 0.4, 24.0);
  }

  Offset? get headCenter {
    final nose = pts[PoseLandmarkType.nose];
    if (nose != null) return nose;
    final l = pts[PoseLandmarkType.leftShoulder];
    final r = pts[PoseLandmarkType.rightShoulder];
    if (l != null && r != null) return (l + r) / 2 - Offset(0, shoulderWidth * 0.7);
    return null;
  }

  double get headRadius => shoulderWidth * 0.5;

  List<List<Offset>> get limbs {
    final out = <List<Offset>>[];
    void seg(PoseLandmarkType a, PoseLandmarkType b) {
      final pa = pts[a];
      final pb = pts[b];
      if (pa != null && pb != null) out.add([pa, pb]);
    }

    seg(PoseLandmarkType.leftShoulder, PoseLandmarkType.leftElbow);
    seg(PoseLandmarkType.leftElbow, PoseLandmarkType.leftWrist);
    seg(PoseLandmarkType.rightShoulder, PoseLandmarkType.rightElbow);
    seg(PoseLandmarkType.rightElbow, PoseLandmarkType.rightWrist);
    seg(PoseLandmarkType.leftHip, PoseLandmarkType.leftKnee);
    seg(PoseLandmarkType.leftKnee, PoseLandmarkType.leftAnkle);
    seg(PoseLandmarkType.rightHip, PoseLandmarkType.rightKnee);
    seg(PoseLandmarkType.rightKnee, PoseLandmarkType.rightAnkle);
    seg(PoseLandmarkType.leftShoulder, PoseLandmarkType.rightShoulder);
    seg(PoseLandmarkType.leftHip, PoseLandmarkType.rightHip);
    seg(PoseLandmarkType.leftShoulder, PoseLandmarkType.leftHip);
    seg(PoseLandmarkType.rightShoulder, PoseLandmarkType.rightHip);
    return out;
  }

  List<Offset>? get torso {
    final ls = pts[PoseLandmarkType.leftShoulder];
    final rs = pts[PoseLandmarkType.rightShoulder];
    final rh = pts[PoseLandmarkType.rightHip];
    final lh = pts[PoseLandmarkType.leftHip];
    if (ls == null || rs == null || rh == null || lh == null) return null;
    return [ls, rs, rh, lh];
  }

  /// Nişangah noktası vücuda isabet ediyor mu?
  HitKind hitTest(Offset c, {double tolerance = 0}) {
    final sw = shoulderWidth;
    final head = headCenter;
    if (head != null && (c - head).distance <= headRadius + tolerance) return HitKind.head;
    final t = torso;
    if (t != null) {
      if (_inPoly(c, t)) return HitKind.body;
      for (var i = 0; i < 4; i++) {
        if (_segDist(c, t[i], t[(i + 1) % 4]) <= sw * 0.12 + tolerance) return HitKind.body;
      }
    }
    final thick = sw * 0.2 + tolerance;
    for (final l in limbs) {
      if (_segDist(c, l[0], l[1]) <= thick) return HitKind.body;
    }
    if (t == null && pts.length < 8 && box.deflate(sw * 0.1).contains(c)) return HitKind.body;
    return HitKind.miss;
  }

  static bool _inPoly(Offset p, List<Offset> poly) {
    var inside = false;
    for (var i = 0, j = poly.length - 1; i < poly.length; j = i++) {
      final a = poly[i];
      final b = poly[j];
      if ((a.dy > p.dy) != (b.dy > p.dy) && p.dx < (b.dx - a.dx) * (p.dy - a.dy) / (b.dy - a.dy) + a.dx) {
        inside = !inside;
      }
    }
    return inside;
  }

  static double _segDist(Offset p, Offset a, Offset b) {
    final ab = b - a;
    final len2 = ab.dx * ab.dx + ab.dy * ab.dy;
    if (len2 < 1e-6) return (p - a).distance;
    var t = ((p.dx - a.dx) * ab.dx + (p.dy - a.dy) * ab.dy) / len2;
    t = t.clamp(0.0, 1.0).toDouble();
    final proj = Offset(a.dx + ab.dx * t, a.dy + ab.dy * t);
    return (p - proj).distance;
  }
}

/// RGB -> HSV (h: 0..360, s/v: 0..1)
List<double> rgbToHsv(double r, double g, double b) {
  r /= 255;
  g /= 255;
  b /= 255;
  final mx = math.max(r, math.max(g, b));
  final mn = math.min(r, math.min(g, b));
  final d = mx - mn;
  double h = 0;
  if (d > 1e-6) {
    if (mx == r) {
      h = 60 * (((g - b) / d) % 6);
    } else if (mx == g) {
      h = 60 * ((b - r) / d + 2);
    } else {
      h = 60 * ((r - g) / d + 4);
    }
  }
  if (h < 0) h += 360;
  final s = mx <= 0 ? 0.0 : d / mx;
  return [h, s, mx];
}

double hueDistance(double a, double b) {
  final d = (a - b).abs() % 360;
  return d > 180 ? 360 - d : d;
}

/// Kamera karelerinde poz algılama ve ekran koordinatlarına dönüştürme.
class BodyTracker {
  final PoseDetector _detector = PoseDetector(
    options: PoseDetectorOptions(mode: PoseDetectionMode.stream, model: PoseDetectionModel.base),
  );
  bool _busy = false;
  int _last = 0;
  bool _closed = false;

  /// Son algılanan gövdeler (ekran koordinatı).
  List<DetectedBody> bodies = const [];
  int lastUpdateMs = 0;

  Future<void> close() async {
    _closed = true;
    try {
      await _detector.close();
    } catch (_) {}
  }

  /// [onUpdate] yalnızca yeni sonuç geldiğinde çağrılır.
  void onFrame(CameraImage img, CameraDescription cam, DeviceOrientation orientation, Size screen,
      void Function() onUpdate) {
    final now = DateTime.now().millisecondsSinceEpoch;
    if (_busy || _closed || now - _last < 70) return;
    _busy = true;
    _last = now;
    _process(img, cam, orientation, screen).then((_) {
      if (!_closed) onUpdate();
    }).catchError((Object _) {}).whenComplete(() => _busy = false);
  }

  Future<void> _process(CameraImage img, CameraDescription cam, DeviceOrientation orientation, Size screen) async {
    final frame = Nv21Frame.from(img);
    if (frame == null) return;
    final rot = CamUtil.rotationDegrees(cam, orientation);
    final rotation = InputImageRotationValue.fromRawValue(rot) ?? InputImageRotation.rotation0deg;
    final input = InputImage.fromBytes(
      bytes: frame.bytes,
      metadata: InputImageMetadata(
        size: Size(frame.width.toDouble(), frame.height.toDouble()),
        rotation: rotation,
        format: InputImageFormat.nv21,
        bytesPerRow: frame.width,
      ),
    );
    final poses = await _detector.processImage(input);
    if (_closed) return;
    final upright = (rot == 90 || rot == 270)
        ? Size(frame.height.toDouble(), frame.width.toDouble())
        : Size(frame.width.toDouble(), frame.height.toDouble());

    final out = <DetectedBody>[];
    for (final pose in poses) {
      final pts = <PoseLandmarkType, Offset>{};
      final raw = <PoseLandmarkType, Offset>{};
      double minX = double.infinity, minY = double.infinity, maxX = -double.infinity, maxY = -double.infinity;
      pose.landmarks.forEach((type, lm) {
        if (lm.likelihood < 0.45) return;
        final up = Offset(lm.x, lm.y);
        raw[type] = up;
        final sp = CamUtil.toScreen(up, upright, screen);
        pts[type] = sp;
        minX = math.min(minX, sp.dx);
        minY = math.min(minY, sp.dy);
        maxX = math.max(maxX, sp.dx);
        maxY = math.max(maxY, sp.dy);
      });
      if (pts.length < 4) continue;
      final box = Rect.fromLTRB(minX, minY, maxX, maxY);
      final body = DetectedBody(pts, box.inflate(box.width * 0.08 + 8));
      _sampleColor(body, raw, frame, rot);
      out.add(body);
    }
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    bodies = _track(out, bodies, nowMs);
    lastUpdateMs = nowMs;
  }

  int _nextId = 0;

  double _blendHue(double old, double nw, double k) {
    final d = ((nw - old + 540) % 360) - 180;
    return (old + d * k + 360) % 360;
  }

  /// Yeni algılamaları önceki karelerle eşleştirir: sabit kimlik, yumuşatılmış renk,
  /// hız ve kısa süreli kayıp toleransı (ML Kit titremesine karşı).
  List<DetectedBody> _track(List<DetectedBody> fresh, List<DetectedBody> prev, int now) {
    final used = <int>{};
    for (final nb in fresh) {
      nb.seenMs = now;
      var bi = -1;
      var bd = double.infinity;
      for (var i = 0; i < prev.length; i++) {
        if (used.contains(i)) continue;
        final pb = prev[i];
        final d = (nb.box.center - pb.box.center).distance;
        final lim = math.max(pb.box.width, pb.box.height) * 0.9 + 30;
        if (d < lim && d < bd) {
          bd = d;
          bi = i;
        }
      }
      if (bi < 0) {
        nb.id = ++_nextId;
        continue;
      }
      used.add(bi);
      final pb = prev[bi];
      nb
        ..id = pb.id
        ..playerId = pb.playerId
        ..playerAt = pb.playerAt;
      final dt = (now - pb.seenMs) / 1000.0;
      if (dt > 0.01 && dt < 1.0) {
        final v = (nb.box.center - pb.box.center) / dt;
        nb.vel = Offset.lerp(pb.vel, v, 0.5)!;
      }
      if (pb.hasColor && nb.hasColor) {
        nb.hue = _blendHue(pb.hue, nb.hue, 0.45);
        nb.sat = pb.sat + (nb.sat - pb.sat) * 0.45;
        nb.val = pb.val + (nb.val - pb.val) * 0.45;
      }
    }
    final out = List<DetectedBody>.of(fresh);
    for (var i = 0; i < prev.length; i++) {
      if (!used.contains(i) && now - prev[i].seenMs < 350) out.add(prev[i]);
    }
    return out;
  }

  /// Omuz-kalça arasındaki bölgeden tişört rengini örnekler.
  void _sampleColor(DetectedBody body, Map<PoseLandmarkType, Offset> raw, Nv21Frame f, int rot) {
    final ls = raw[PoseLandmarkType.leftShoulder];
    final rs = raw[PoseLandmarkType.rightShoulder];
    if (ls == null || rs == null) return;
    final lh = raw[PoseLandmarkType.leftHip] ?? ls + Offset(0, (ls - rs).distance * 1.4);
    final rh = raw[PoseLandmarkType.rightHip] ?? rs + Offset(0, (ls - rs).distance * 1.4);
    double r = 0, g = 0, b = 0;
    var n = 0;
    for (var i = 1; i <= 5; i++) {
      for (var j = 1; j <= 5; j++) {
        final u = 0.2 + 0.6 * (i / 6);
        final v = 0.15 + 0.6 * (j / 6);
        final top = Offset.lerp(ls, rs, u)!;
        final bot = Offset.lerp(lh, rh, u)!;
        final p = Offset.lerp(top, bot, v)!;
        final rp = CamUtil.uprightToRaw(p.dx, p.dy, rot, f.width, f.height);
        final c = f.rgbAt(rp.x, rp.y);
        r += c[0];
        g += c[1];
        b += c[2];
        n++;
      }
    }
    if (n == 0) return;
    final hsv = rgbToHsv(r / n, g / n, b / n);
    body
      ..hue = hsv[0]
      ..sat = hsv[1]
      ..val = hsv[2]
      ..hasColor = true;
  }
}
