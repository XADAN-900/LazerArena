import 'package:geolocator/geolocator.dart';

class GeoPoint {
  final double lat;
  final double lon;
  const GeoPoint(this.lat, this.lon);
}

/// Oyuncuların gerçekten aynı yerde olup olmadığını anlamak için konum.
class Geo {
  /// Bu mesafeden uzaktaki oyuncu odaya alınmaz (metre).
  static const double maxMeters = 300;

  static Future<GeoPoint?> current() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return null;
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) return null;
      final p = await Geolocator.getCurrentPosition().timeout(const Duration(seconds: 8));
      return GeoPoint(p.latitude, p.longitude);
    } catch (_) {
      return null;
    }
  }

  static double meters(GeoPoint a, GeoPoint b) => Geolocator.distanceBetween(a.lat, a.lon, b.lat, b.lon);
}
