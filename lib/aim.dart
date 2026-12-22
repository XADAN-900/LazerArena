import 'dart:async';
import 'dart:math' as math;

import 'package:geolocator/geolocator.dart';
import 'package:sensors_plus/sensors_plus.dart';

import 'geo.dart';
import 'net.dart';

/// Konum + pusula ile "nişangâh kimin üstünde?" hesabı.
/// Her oyuncu kendi konumunu paylaşır; vuran kişi telefonun baktığı yönü pusuladan bulur,
/// o yönde duran oyuncuyu GPS konumlarından hesaplar.
class AimTracker {
  AimTracker(this.net);
  final NetGame net;

  StreamSubscription<Position>? _gps;
  StreamSubscription<AccelerometerEvent>? _acc;
  StreamSubscription<MagnetometerEvent>? _mag;
  Timer? _tick;

  List<double>? _a;
  List<double>? _m;
  double? heading; // derece, 0 = kuzey
  double? pitch; // kamera yönünün yatayla açısı, derece (+ yukarı)
  GeoPoint? myPos;
  double myAcc = 8;
  int _lastSend = 0;

  void start() {
    try {
      _acc = accelerometerEventStream(samplingPeriod: SensorInterval.gameInterval).listen((e) {
        _a = _lp(_a, [e.x, e.y, e.z], 0.2);
      }, onError: (Object _) {});
      _mag = magnetometerEventStream(samplingPeriod: SensorInterval.gameInterval).listen((e) {
        _m = _lp(_m, [e.x, e.y, e.z], 0.12);
      }, onError: (Object _) {});
    } catch (_) {}
    _tick = Timer.periodic(const Duration(milliseconds: 80), (_) => _computeHeading());
    _startGps();
  }

  Future<void> _startGps() async {
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) return;
      _gps = Geolocator.getPositionStream(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.best, distanceFilter: 0),
      ).listen(_onPos, onError: (Object _) {});
    } catch (_) {}
  }

  void _onPos(Position p) {
    myPos = GeoPoint(p.latitude, p.longitude);
    myAcc = p.accuracy;
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now - _lastSend > 1500) {
      _lastSend = now;
      net.send({'t': 'pos', 'lat': p.latitude, 'lon': p.longitude, 'acc': p.accuracy});
    }
  }

  List<double> _lp(List<double>? old, List<double> v, double k) {
    if (old == null) return v;
    return [for (var i = 0; i < 3; i++) old[i] + (v[i] - old[i]) * k];
  }

  List<double> _cross(List<double> a, List<double> b) => [
        a[1] * b[2] - a[2] * b[1],
        a[2] * b[0] - a[0] * b[2],
        a[0] * b[1] - a[1] * b[0],
      ];

  void _computeHeading() {
    final a = _a, m = _m;
    if (a != null) {
      final an = math.sqrt(a[0] * a[0] + a[1] * a[1] + a[2] * a[2]);
      if (an > 1e-6) pitch = math.asin((-a[2] / an).clamp(-1.0, 1.0).toDouble()) * 180 / math.pi;
    }
    if (a == null || m == null) return;
    // a: yukarı yönü (cihaz ekseninde), m: manyetik alan.
    final east = _cross(m, a);
    final en = math.sqrt(east[0] * east[0] + east[1] * east[1] + east[2] * east[2]);
    if (en < 1e-6) return;
    final e = [east[0] / en, east[1] / en, east[2] / en];
    final north = _cross(a, e);
    final nn = math.sqrt(north[0] * north[0] + north[1] * north[1] + north[2] * north[2]);
    if (nn < 1e-6) return;
    final n = [north[0] / nn, north[1] / nn, north[2] / nn];
    // Arka kamera cihazın -Z yönüne bakar.
    var h = math.atan2(-e[2], -n[2]) * 180 / math.pi;
    if (h < 0) h += 360;
    final old = heading;
    if (old == null) {
      heading = h;
    } else {
      var d = h - old;
      while (d > 180) {
        d -= 360;
      }
      while (d < -180) {
        d += 360;
      }
      var nh = old + d * 0.35;
      if (nh < 0) nh += 360;
      if (nh >= 360) nh -= 360;
      heading = nh;
    }
  }

  /// Nişan yönündeki oyuncu. Konum/pusula yoksa veya uyan yoksa null.
  NetPlayer? target(Iterable<NetPlayer> candidates) {
    final h = heading;
    final me = myPos;
    if (h == null || me == null) return null;
    final now = DateTime.now().millisecondsSinceEpoch;
    NetPlayer? best;
    var bestScore = 1e9;
    for (final p in candidates) {
      final pos = net.positions[p.id];
      final at = net.posAt[p.id] ?? 0;
      if (pos == null || now - at > 15000) continue;
      final d = Geolocator.distanceBetween(me.lat, me.lon, pos.lat, pos.lon);
      if (d > 200) continue;
      final b = Geolocator.bearingBetween(me.lat, me.lon, pos.lat, pos.lon);
      var diff = (b - h) % 360;
      if (diff > 180) diff -= 360;
      if (diff < -180) diff += 360;
      diff = diff.abs();
      final err = math.min(myAcc + (net.posAcc[p.id] ?? 8), 25.0);
      final tol = (math.atan(err / math.max(d, 4.0)) * 180 / math.pi + 10).clamp(12.0, 45.0).toDouble();
      if (diff > tol) continue;
      final score = diff / tol;
      if (score < bestScore) {
        bestScore = score;
        best = p;
      }
    }
    return best;
  }

  void stop() {
    _gps?.cancel();
    _acc?.cancel();
    _mag?.cancel();
    _tick?.cancel();
  }
}
