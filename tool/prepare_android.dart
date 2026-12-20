// `flutter create` ile oluşan android klasörünü oyuna göre ayarlar:
// izinler, uygulama adı, minSdk, ikon ve ML Kit için proguard kuralları.
// Kullanım: dart run tool/prepare_android.dart
import 'dart:io';

void main() {
  final manifestFile = File('android/app/src/main/AndroidManifest.xml');
  if (!manifestFile.existsSync()) {
    stderr.writeln('android klasörü bulunamadı. Önce şunu çalıştırın:');
    stderr.writeln('  flutter create --platforms=android --org com.xadan --project-name blacksite_ar .');
    exit(1);
  }

  // 1) İzinler ve uygulama adı
  var m = manifestFile.readAsStringSync();
  const perms = [
    'android.permission.INTERNET',
    'android.permission.CAMERA',
    'android.permission.ACCESS_FINE_LOCATION',
    'android.permission.ACCESS_COARSE_LOCATION',
    'android.permission.ACCESS_NETWORK_STATE',
    'android.permission.ACCESS_WIFI_STATE',
    'android.permission.CHANGE_WIFI_MULTICAST_STATE',
    'android.permission.VIBRATE',
    'android.permission.WAKE_LOCK',
  ];
  final add = StringBuffer();
  for (final p in perms) {
    if (!m.contains('"$p"')) add.writeln('    <uses-permission android:name="$p"/>');
  }
  if (!m.contains('android.hardware.camera')) {
    add.writeln('    <uses-feature android:name="android.hardware.camera" android:required="false"/>');
  }
  if (add.isNotEmpty) {
    final i = m.indexOf('<application');
    m = m.substring(0, i) + add.toString() + '\n    ' + m.substring(i);
  }
  if (!m.contains('usesCleartextTraffic')) m = m.replaceFirst('<application', '<application android:usesCleartextTraffic="true"');
  m = m.replaceFirst(RegExp(r'android:label="[^"]*"'), 'android:label="Blacksite AR"');
  manifestFile.writeAsStringSync(m);
  print('✓ AndroidManifest.xml güncellendi');

  // 2) minSdk (kamera + ML Kit için en az 23)
  for (final path in ['android/app/build.gradle.kts', 'android/app/build.gradle']) {
    final f = File(path);
    if (!f.existsSync()) continue;
    final g = f.readAsStringSync();
    var ng = g.replaceAll('flutter.minSdkVersion', '23');
    // Release derlemesinde çöken Android lint denetimini kapat
    if (!ng.contains('checkReleaseBuilds')) {
      final kts = path.endsWith('.kts');
      final block = kts
          ? '    lint {\n        checkReleaseBuilds = false\n        abortOnError = false\n    }\n'
          : '    lint {\n        checkReleaseBuilds false\n        abortOnError false\n    }\n';
      final m = RegExp(r'^android\s*\{\s*\n', multiLine: true).firstMatch(ng);
      if (m != null) ng = ng.substring(0, m.end) + block + ng.substring(m.end);
    }
    // R8 küçültmeyi kapat: eklentilerin sınıfları silinip uygulama çökmesin
    if (!ng.contains('MinifyEnabled = false') && !ng.contains('minifyEnabled false')) {
      final kts = path.endsWith('.kts');
      final rel = RegExp(r'buildTypes\s*\{\s*\n(\s*)release\s*\{\s*\n').firstMatch(ng);
      if (rel != null) {
        final ind = '${rel.group(1)}    ';
        final lines = kts
            ? '${ind}isMinifyEnabled = false\n${ind}isShrinkResources = false\n'
            : '${ind}minifyEnabled false\n${ind}shrinkResources false\n';
        ng = ng.substring(0, rel.end) + lines + ng.substring(rel.end);
      }
    }
    if (ng != g) {
      f.writeAsStringSync(ng);
      print('✓ $path: minSdk = 23, lint kapalı, R8 kapalı');
    }
  }

  // 2b) Çökme yakalayıcı: Java/Kotlin tarafında çökme olursa bir sonraki açılışta raporu gösterir
  final kotlinDir = Directory('android/app/src/main/kotlin');
  if (kotlinDir.existsSync()) {
    for (final f in kotlinDir.listSync(recursive: true).whereType<File>()) {
      if (!f.path.endsWith('MainActivity.kt')) continue;
      final pkgLine = f.readAsLinesSync().firstWhere((l) => l.startsWith('package '), orElse: () => '');
      if (pkgLine.isEmpty) continue;
      f.writeAsStringSync('$pkgLine\n$_mainActivityBody');
      print('✓ MainActivity çökme raporlayıcı eklendi');
    }
  }

  // 3) Uygulama ikonu
  final res = Directory('tool/android_res');
  if (res.existsSync()) {
    for (final dir in res.listSync().whereType<Directory>()) {
      final name = dir.uri.pathSegments.where((s) => s.isNotEmpty).last;
      final dstDir = Directory('android/app/src/main/res/$name')..createSync(recursive: true);
      for (final src in dir.listSync().whereType<File>()) {
        src.copySync('${dstDir.path}/${src.uri.pathSegments.last}');
      }
    }
    var man = manifestFile.readAsStringSync();
    if (!man.contains('android:roundIcon')) {
      man = man.replaceFirst('android:icon="@mipmap/ic_launcher"',
          'android:icon="@mipmap/ic_launcher"\n        android:roundIcon="@mipmap/ic_launcher_round"');
      manifestFile.writeAsStringSync(man);
    }
    print('✓ İkonlar kopyalandı');
  }

  // 4) ML Kit için küçültme (R8) kuralları
  final pro = File('android/app/proguard-rules.pro');
  const rules = '''
-dontwarn com.google.mlkit.**
-keep class com.google.mlkit.** { *; }
-dontwarn com.google.android.gms.**
-keep class com.google.android.gms.internal.mlkit_vision_** { *; }
''';
  if (!pro.existsSync() || !pro.readAsStringSync().contains('com.google.mlkit')) {
    pro.writeAsStringSync((pro.existsSync() ? pro.readAsStringSync() : '') + rules);
    print('✓ proguard-rules.pro yazıldı');
  }

  // 5) flutter create'in örnek testi bu projeye uymaz
  final t = File('test/widget_test.dart');
  if (t.existsSync() && t.readAsStringSync().contains('MyApp')) {
    t.deleteSync();
    print('✓ Örnek test silindi');
  }
  print('Hazır! Şimdi: flutter build apk --release');
}

const String _mainActivityBody = r'''
import android.app.AlertDialog
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import java.io.File
import java.io.PrintWriter
import java.io.StringWriter

class MainActivity : FlutterActivity() {
    // Otomatik test: adb shell am start -n ... --es smoke /smoke-training
    override fun getInitialRoute(): String? {
        val smoke = intent?.getStringExtra("smoke")
        if (!smoke.isNullOrEmpty()) return smoke
        return super.getInitialRoute()
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        installCrashHandler()
        super.onCreate(savedInstanceState)
        showPreviousCrash()
    }

    private fun crashFile(): File = File(filesDir, "last_crash.txt")

    private fun installCrashHandler() {
        val previous = Thread.getDefaultUncaughtExceptionHandler()
        val file = crashFile()
        Thread.setDefaultUncaughtExceptionHandler { thread, error ->
            try {
                val sw = StringWriter()
                error.printStackTrace(PrintWriter(sw))
                file.writeText("Thread: " + thread.name + "\n" + sw.toString())
            } catch (ignored: Throwable) {
            }
            previous?.uncaughtException(thread, error)
        }
    }

    private fun showPreviousCrash() {
        val f = crashFile()
        if (!f.exists()) return
        val text = try { f.readText() } catch (ignored: Throwable) { "" }
        f.delete()
        if (text.isBlank()) return
        AlertDialog.Builder(this)
            .setTitle("Uygulama önceki açılışta çöktü")
            .setMessage(text.take(3500))
            .setPositiveButton("Raporu kopyala") { _, _ ->
                val cm = getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
                cm.setPrimaryClip(ClipData.newPlainText("crash", text))
            }
            .setNegativeButton("Kapat", null)
            .show()
    }
}
''';
