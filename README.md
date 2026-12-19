# BLACKSITE AR

Telefonun kamerasıyla **gerçek dünyada atış savaşı** (Light Wars AR tarzı). Flutter ile yazıldı.

- **Çok oyunculu (2–6 kişi):** Aynı Wi‑Fi ağındaki (ya da bir telefonun hotspot'una bağlı) telefonlar birbirini bulur. Kamera rakibin vücudunu yapay zekâ ile algılar (Google ML Kit poz algılama). Nişangah vücudun üstündeyken ateş edersen vurursun, kafaya isabet daha çok hasar verir.
- **Antrenman (tek kişi):** Odanın zemininde yürüyen, siper alıp sana ateş eden düşman askerler (gerçek zamanlı 3D, three.js; insan algılama yok). Kamera önünde animasyonlu askerler, telefonu çevirdikçe yerinde kalır. Dalgalar zorlaşır, rekor kaydedilir.
- **3 silah:** 9mm Tabanca (dengeli), Piyade Tüfeği (basılı tut, seri atış), Nişancı Tüfeği (dürbün, tek atışta büyük hasar).
- Geri tepme animasyonu, namlu ateşi, duman, fırlayan boş kovanlar, gerçekçi silah sesleri, isabet işareti, hasar efekti, titreşim, yeniden doğma, skor tablosu, öldürme akışı.
- Bütün sesler ve görseller bu proje için sıfırdan üretildi, telif sorunu yok (`assets/`).

---

## APK nasıl alınır?

### Yol 1: GitHub ile (bilgisayara hiçbir şey kurmadan) — önerilen

1. GitHub'da yeni bir depo aç (ör. `blacksite-ar`).
2. Bu klasördeki **her şeyi** (gizli `.github` klasörü dahil) depoya yükle.
   - Web'den yüklüyorsan: "Add file → Upload files" ile klasörün içeriğini sürükle.
   - Git ile: `git init && git add . && git commit -m "ilk" && git branch -M main && git remote add origin <depo-adresi> && git push -u origin main`
3. Deponun **Actions** sekmesine gir. "APK Derle" otomatik başlar (yaklaşık 8–12 dakika).
4. Bitince çalışmaya tıkla, en alttaki **Artifacts** bölümünden APK'yı indir. Ya da **Releases** bölümünden `BlacksiteAR.apk`'yı doğrudan indir.
5. APK'yı telefona at ve kur ("bilinmeyen kaynaklara izin ver" demen gerekebilir).

> Not: Web'den yüklerken `.github` klasörü görünmeyebilir. Görünmezse depoda **Add file → Create new file** ile `.github/workflows/build-apk.yml` adında dosya aç ve buradaki dosyanın içeriğini yapıştır.

### Yol 2: Kendi Windows bilgisayarında

1. [Flutter](https://docs.flutter.dev/get-started/install/windows) ve Android Studio'yu (Android SDK için) kur. `flutter doctor` hepsi yeşil olsun.
2. Bu klasörde **`build_apk.bat`** dosyasına çift tıkla.
3. Bitince klasörde `BlacksiteAR.apk` oluşur.

El ile yapmak istersen:

```bash
flutter create --platforms=android --org com.xadan --project-name blacksite_ar .
flutter pub get
dart run tool/prepare_android.dart
flutter build apk --release
```

---

## Nasıl oynanır?

1. Herkes aynı Wi‑Fi'a bağlansın (Wi‑Fi yoksa biri hotspot açar, diğerleri ona bağlanır).
2. Bir kişi **ODA KUR**, diğerleri **ODAYA KATIL**. Oda listede çıkmazsa kurucunun ekranındaki IP'yi elle yazın.
3. 3 ve daha fazla kişiyle oynarken herkes farklı renk seçsin ve **o renkte tişört/yelek giysin**. Oyun, vurulan kişiyi tişört renginden tanır. 2 kişilik düelloda buna gerek yok.
4. Telefonu **yatay** tut. Rakibin etrafında çerçeve belirir, nişangah kırmızıya dönünce ateş et.
5. Modlar: **Herkes Tek** veya **Takım** (kırmızı/mavi). Süre ve leş limiti kurucu tarafından seçilir.

**Güvenlik:** Koşarken ekrana değil etrafına bakın. Merdivenlerde, cadde kenarında, kalabalıkta oynamayın.

---

## Teknik notlar

| Dosya | Görev |
|---|---|
| `lib/net.dart` | TCP oda sunucusu (port 47800) + UDP ile oda bulma (port 47801). Kurucu hem oyuncu hem hakemdir. |
| `lib/vision.dart` | Kamera karesi → NV21 → ML Kit poz algılama, vücut/kafa isabet testi, tişört rengi örnekleme |
| `lib/screens/battle_screen.dart` | Çok oyunculu AR savaş ekranı |
| `lib/screens/training_screen.dart` | Jiroskop + ivmeölçerle AR asker antrenmanı |
| `lib/widgets/combat_layer.dart` | Silah, nişangah, ateş/şarjör/dürbün, efektler |
| `tool/prepare_android.dart` | İzinler, minSdk 23, ikon, proguard kuralları |
| `tool/android_res/` | Uygulama ikonu (tüm çözünürlükler) |

**Bilinen sınırlar**

- ML Kit poz algılama her karede **en belirgin tek kişiyi** algılar. Kadrajda iki kişi varsa ön plandaki/büyük olan hedef alınır.
- Renk tanıma ışığa bağlıdır. Canlı, düz renkli tişörtler (kırmızı, mavi, yeşil, sarı) en iyi sonucu verir.
- Oda bulma UDP yayını kullanır. Bazı modem ve hotspot'lar bunu engeller, o zaman IP ile bağlanın.
- Android 6.0 (API 23) ve üstü gerekir. iOS için ayrıca `flutter create --platforms=ios .` ve kamera izni metni gerekir.
