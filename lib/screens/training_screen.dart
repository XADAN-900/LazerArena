import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import '../audio.dart';
import '../settings.dart';

/// Antrenman: gerçek zamanlı 3D (three.js) AR sahnesi.
/// Kamera görüntüsünün önünde animasyonlu askerler yürür, telefonu çevirdikçe
/// dünyada sabit kalırlar. Oyun, uygulamanın içine gömülü ve yerel sunucudan çalışır.
class TrainingScreen extends StatefulWidget {
  const TrainingScreen({super.key});

  @override
  State<TrainingScreen> createState() => _TrainingScreenState();
}

class _AssetServer {
  HttpServer? _s;

  Future<int> start() async {
    final s = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _s = s;
    s.listen(_handle);
    return s.port;
  }

  ContentType _mime(String p) {
    if (p.endsWith('.html')) return ContentType('text', 'html', charset: 'utf-8');
    if (p.endsWith('.js')) return ContentType('text', 'javascript', charset: 'utf-8');
    if (p.endsWith('.json')) return ContentType('application', 'json');
    if (p.endsWith('.glb')) return ContentType('model', 'gltf-binary');
    if (p.endsWith('.wav')) return ContentType('audio', 'wav');
    if (p.endsWith('.png')) return ContentType('image', 'png');
    return ContentType.binary;
  }

  Future<void> _handle(HttpRequest r) async {
    var p = r.uri.path;
    if (p == '/' || p.isEmpty) p = '/ar/index.html';
    try {
      final data = await rootBundle.load('assets$p');
      r.response.headers.contentType = _mime(p);
      r.response.headers.set('Cache-Control', 'no-cache');
      r.response.add(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
    } catch (_) {
      r.response.statusCode = 404;
    }
    await r.response.close();
  }

  Future<void> stop() async {
    await _s?.close(force: true);
  }
}

class _TrainingScreenState extends State<TrainingScreen> {
  final _AssetServer _server = _AssetServer();
  WebViewController? _c;

  void _onActive() {
    final a = Sfx.I.appActive.value;
    _c?.runJavaScript('window.__setActive&&window.__setActive(${a ? 'true' : 'false'})').catchError((Object _) {});
  }
  String? _error;
  StreamSubscription<AccelerometerEvent>? _accSub;
  StreamSubscription<MagnetometerEvent>? _magSub;
  List<double>? _g, _m;
  int _lastOri = 0;

  // Telefon yönünü (alpha/beta/gamma) ivmeölçer + pusuladan hesapla ve oyuna ver.
  // WebView'in kendi yön sensörü çalışmazsa oyun bunu kullanır.
  void _startOri() {
    List<double> lp(List<double>? o, double x, double y, double z, double k) =>
        o == null ? [x, y, z] : [o[0] + (x - o[0]) * k, o[1] + (y - o[1]) * k, o[2] + (z - o[2]) * k];
    _magSub = magnetometerEventStream(samplingPeriod: SensorInterval.gameInterval).listen((e) {
      _m = lp(_m, e.x, e.y, e.z, 0.1);
    }, onError: (Object _) {});
    _accSub = accelerometerEventStream(samplingPeriod: SensorInterval.gameInterval).listen((e) {
      _g = lp(_g, e.x, e.y, e.z, 0.22);
      final g = _g!, m = _m;
      final now = DateTime.now().millisecondsSinceEpoch;
      if (m == null || now - _lastOri < 25) return;
      _lastOri = now;
      // Android getRotationMatrix: satırlar = doğu, kuzey, yukarı (cihaz koordinatında)
      var ex = m[1] * g[2] - m[2] * g[1], ey = m[2] * g[0] - m[0] * g[2], ez = m[0] * g[1] - m[1] * g[0];
      final en = math.sqrt(ex * ex + ey * ey + ez * ez), gn = math.sqrt(g[0] * g[0] + g[1] * g[1] + g[2] * g[2]);
      if (en < 0.1 || gn < 0.1) return;
      ex /= en; ey /= en; ez /= en;
      final ux = g[0] / gn, uy = g[1] / gn, uz = g[2] / gn;
      final nx = uy * ez - uz * ey, ny = uz * ex - ux * ez; // kuzey = yukarı x doğu
      final r01 = ey, r11 = ny, r20 = ux, r21 = uy, r22 = uz;
      double deg(double r) => r * 180 / math.pi;
      var a = deg(math.atan2(-r01, r11));
      if (a < 0) a += 360;
      final b = deg(math.asin(r21.clamp(-1.0, 1.0)));
      final gm = deg(math.atan2(-r20, r22));
      // nx kullanılmadı ama kuzey bileşeni r10/r11 için gerekli değil
      if (nx.isNaN) return;
      _c?.runJavaScript('window.__ori&&window.__ori(${a.toStringAsFixed(2)},${b.toStringAsFixed(2)},${gm.toStringAsFixed(2)})').catchError((Object _) {});
    }, onError: (Object _) {});
  }

  @override
  void initState() {
    super.initState();
    Sfx.I.appActive.addListener(_onActive);
    WakelockPlus.enable().catchError((Object _) {});
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    _startOri();
    _boot();
  }

  Future<void> _boot() async {
    // Kamera iznini uygulama düzeyinde iste (WebView'in kamerayı kullanabilmesi için).
    try {
      final cams = await availableCameras();
      if (cams.isNotEmpty) {
        final c = CameraController(cams.first, ResolutionPreset.low, enableAudio: false);
        await c.initialize();
        await c.dispose();
        await Future<void>.delayed(const Duration(milliseconds: 900)); // kamera tamamen serbest kalsın
      }
    } catch (_) {}
    try {
      final port = await _server.start();
      final c = WebViewController()
        ..setJavaScriptMode(JavaScriptMode.unrestricted)
        ..setBackgroundColor(Colors.black)
        ..addJavaScriptChannel('Flutter', onMessageReceived: (m) {
          final t = m.message;
          if (t == 'exit') {
            if (mounted) Navigator.of(context).maybePop();
          } else if (t == 'haptic') {
            HapticFeedback.mediumImpact();
          } else if (t.startsWith('error')) {
            debugPrint('AR hata: $t');
          } else if (t == 'ready') {
            debugPrint('AR hazır');
          }
        });
      final p = c.platform;
      if (p is AndroidWebViewController) {
        await p.setMediaPlaybackRequiresUserGesture(false);
        await p.setOnPlatformPermissionRequest((req) => req.grant());
      }
      await c.loadRequest(Uri.parse('http://127.0.0.1:$port/ar/index.html?d=${GameSettings.I.difficulty}&w=${GameSettings.I.owned.contains(GameSettings.I.weaponIndex) ? GameSettings.I.weaponIndex : 0}'));
      if (mounted) setState(() => _c = c);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  @override
  void dispose() {
    _accSub?.cancel();
    _magSub?.cancel();
    Sfx.I.appActive.removeListener(_onActive);
    WakelockPlus.disable().catchError((Object _) {});
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    _server.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: _error != null
          ? Center(child: Text('Antrenman açılamadı:\n$_error', style: const TextStyle(color: Colors.white)))
          : _c == null
              ? const Center(child: CircularProgressIndicator())
              : WebViewWidget(controller: _c!),
    );
  }
}
