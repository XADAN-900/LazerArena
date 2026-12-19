// `flutter create` ile oluşan android klasörünü oyuna göre ayarlar:
// izinler, uygulama adı, minSdk, ikon ve ML Kit için proguard kuralları.
// Kullanım: dart run tool/prepare_android.dart
import 'dart:io';

void main() {
  final manifestFile = File('android/app/src/main/AndroidManifest.xml');
  if (!manifestFile.existsSync()) {
    stderr.writeln('android klasörü bulunamadı. Önce şunu çalıştırın:');
    stderr.writeln('  flutter create --platforms=android --org com.xadan --project-name lazer_arena .');
    exit(1);
  }

  // 1) İzinler ve uygulama adı
  var m = manifestFile.readAsStringSync();
  const perms = [
    'android.permission.INTERNET',
    'android.permission.CAMERA',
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
  m = m.replaceFirst(RegExp(r'android:label="[^"]*"'), 'android:label="Lazer Arena"');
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
    if (ng != g) {
      f.writeAsStringSync(ng);
      print('✓ $path: minSdk = 23, lint (release) kapalı');
    }
  }

  // 3) Uygulama ikonu
  final res = Directory('tool/android_res');
  if (res.existsSync()) {
    for (final dir in res.listSync().whereType<Directory>()) {
      final name = dir.uri.pathSegments.where((s) => s.isNotEmpty).last;
      final src = File('${dir.path}/ic_launcher.png');
      if (!src.existsSync()) continue;
      final dstDir = Directory('android/app/src/main/res/$name')..createSync(recursive: true);
      src.copySync('${dstDir.path}/ic_launcher.png');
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
