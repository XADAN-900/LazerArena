import 'package:flutter/material.dart';

class Weapon {
  final String name;
  final String sfx;
  final String reloadSfx;
  final String image;
  final int damage;
  final int mag;
  final Duration fireDelay;
  final Duration reload;
  final bool automatic;
  final double headMultiplier;
  final double zoom;
  final double recoil;
  final Color accent;

  /// Namlu ağzının silah görselindeki konumu (0..1).
  final Offset muzzle;

  /// Boş kovanın fırladığı yer (0..1).
  final Offset eject;

  /// Görselin piksel boyutu (ekranda ölçek için).
  final Size src;

  /// Boş kovan sesi ne kadar sonra gelsin (nişancıda sürgü çekilince).
  final Duration casingDelay;

  /// Gerçek boyuta göre ekran ölçeği (tabanca küçük, nişancı tüfeği büyük).
  final double scale;

  /// Görselin sol kenarının ekran ortasına uzaklığı (720 birimlik yükseklik üzerinden).
  final double ox;

  /// Şarjör değiştirme karelerinin (CEPHE animasyonu, 3D'den alınmış) kutusu: 720 birimlik referansta sol/üst/en/boy.
  final Rect rl;

  String reloadFrame(int i) => image.replaceFirst('vm3d_', 'rl_').replaceFirst('.png', '_$i.webp');

  const Weapon({
    required this.name,
    required this.sfx,
    required this.reloadSfx,
    required this.image,
    required this.damage,
    required this.mag,
    required this.fireDelay,
    required this.reload,
    required this.automatic,
    required this.headMultiplier,
    required this.zoom,
    required this.recoil,
    required this.accent,
    required this.muzzle,
    required this.eject,
    required this.src,
    required this.casingDelay,
    this.scale = 1.0,
    this.ox = 0,
    required this.rl,
  });
}

const int kReloadFrames = 18;

const List<Weapon> weapons = <Weapon>[
  Weapon(
    name: 'LUGER P08',
    sfx: 'shot_pistol',
    reloadSfx: 'reload_pistol',
    image: 'assets/images/vm3d_luger.png',
    damage: 24,
    mag: 8,
    fireDelay: Duration(milliseconds: 240),
    reload: Duration(milliseconds: 680),
    automatic: false,
    headMultiplier: 1.8,
    zoom: 1.0,
    recoil: 0.7,
    accent: Color(0xFFFFB020),
    muzzle: Offset(0.03, 0.085),
    eject: Offset(0.38, 0.30),
    src: Size(122.5, 239.5),
    scale: 1.0,
    ox: 143.5,
    rl: Rect.fromLTWH(92.0, 390.0, 224.7, 330.0),
    casingDelay: Duration(milliseconds: 380),
  ),
  Weapon(
    name: 'AK-47',
    sfx: 'shot_ak',
    reloadSfx: 'reload_rifle',
    image: 'assets/images/vm3d_ak47.png',
    damage: 14,
    mag: 30,
    fireDelay: Duration(milliseconds: 115),
    reload: Duration(milliseconds: 1080),
    automatic: true,
    headMultiplier: 1.6,
    zoom: 1.0,
    recoil: 0.5,
    accent: Color(0xFFFF6A2A),
    muzzle: Offset(0.03, 0.059),
    eject: Offset(0.38, 0.30),
    src: Size(254.5, 334.0),
    scale: 1.0,
    ox: 74.0,
    rl: Rect.fromLTWH(-14.7, 350.0, 428.0, 370.0),
    casingDelay: Duration(milliseconds: 420),
  ),
  Weapon(
    name: 'M4A1',
    sfx: 'shot_m4',
    reloadSfx: 'reload_m4',
    image: 'assets/images/vm3d_m4a1.png',
    damage: 12,
    mag: 30,
    fireDelay: Duration(milliseconds: 90),
    reload: Duration(milliseconds: 1040),
    automatic: true,
    headMultiplier: 1.6,
    zoom: 1.0,
    recoil: 0.4,
    accent: Color(0xFF4FC3F7),
    muzzle: Offset(0.03, 0.115),
    eject: Offset(0.38, 0.30),
    src: Size(235.5, 325.0),
    scale: 1.0,
    ox: 76.5,
    rl: Rect.fromLTWH(-0.7, 362.7, 394.0, 357.3),
    casingDelay: Duration(milliseconds: 420),
  ),
  Weapon(
    name: 'POMPALI',
    sfx: 'shot_shotgun',
    reloadSfx: 'reload_shotgun',
    image: 'assets/images/vm3d_shotgun.png',
    damage: 65,
    mag: 6,
    fireDelay: Duration(milliseconds: 850),
    reload: Duration(milliseconds: 2750),
    automatic: false,
    headMultiplier: 1.4,
    zoom: 1.0,
    recoil: 0.9,
    accent: Color(0xFFE57373),
    muzzle: Offset(0.03, 0.059),
    eject: Offset(0.38, 0.30),
    src: Size(270.5, 316.5),
    scale: 1.0,
    ox: 74.0,
    rl: Rect.fromLTWH(19.3, 358.0, 356.0, 362.0),
    casingDelay: Duration(milliseconds: 700),
  ),
  Weapon(
    name: 'NİŞANCI',
    sfx: 'shot_sniper',
    reloadSfx: 'reload_sniper',
    image: 'assets/images/vm3d_sniper.png',
    damage: 60,
    mag: 5,
    fireDelay: Duration(milliseconds: 1450),
    reload: Duration(milliseconds: 1380),
    automatic: false,
    headMultiplier: 2.0,
    zoom: 3.0,
    recoil: 1.0,
    accent: Color(0xFF9CCC3C),
    muzzle: Offset(0.03, 0.060),
    eject: Offset(0.38, 0.30),
    src: Size(266.0, 313.0),
    scale: 1.0,
    ox: 68.5,
    rl: Rect.fromLTWH(30.0, 368.7, 360.7, 351.3),
    casingDelay: Duration(milliseconds: 1350),
  ),
];

enum HitKind { miss, body, head }

/// Silah fiyatları (ucuzdan pahalıya). Tabanca ücretsiz.
const List<String> weaponCategories = <String>['TABANCA', 'TÜFEK', 'TÜFEK', 'POMPALI', 'NİŞANCI'];

const List<int> weaponPrices = <int>[0, 400, 800, 1300, 2000];

/// Silah kaplamaları (skin): görsele renk uygular. Ücretlidir.
class WeaponSkin {
  const WeaponSkin(this.name, this.price, this.tint, this.mix);
  final String name;
  final int price;
  final Color? tint; // null = orijinal
  final double mix; // 0..1
}

const List<WeaponSkin> weaponSkins = <WeaponSkin>[
  WeaponSkin('STANDART', 0, null, 0),
  WeaponSkin('ORMAN', 250, Color(0xFF7BB343), 0.75),
  WeaponSkin('GECE MAVİSİ', 350, Color(0xFF2BB8FF), 0.8),
  WeaponSkin('KIZIL ALEV', 450, Color(0xFFFF3B30), 0.8),
  WeaponSkin('NEON MOR', 500, Color(0xFFB24BFF), 0.8),
  WeaponSkin('ALTIN', 800, Color(0xFFFFC83D), 0.88),
];

/// Seçili skine göre renk filtresi (null = filtre yok).
ColorFilter? skinFilter(int idx) {
  if (idx <= 0 || idx >= weaponSkins.length) return null;
  final k = weaponSkins[idx];
  final c = k.tint!;
  final m = k.mix;
  const g = 1.75;
  final r = c.red / 255, gr = c.green / 255, b = c.blue / 255;
  List<double> line(double tone, int ch) {
    final lr = 0.299 * m * tone * g, lg = 0.587 * m * tone * g, lb = 0.114 * m * tone * g;
    return <double>[
      (ch == 0 ? 1 - m : 0) + lr,
      (ch == 1 ? 1 - m : 0) + lg,
      (ch == 2 ? 1 - m : 0) + lb,
    ];
  }
  final a = line(r, 0), bb = line(gr, 1), cc = line(b, 2);
  return ColorFilter.matrix(<double>[
    a[0], a[1], a[2], 0, 0,
    bb[0], bb[1], bb[2], 0, 0,
    cc[0], cc[1], cc[2], 0, 0,
    0, 0, 0, 1, 0,
  ]);
}

/// Tüketilebilir ekipmanlar.
const int fragPrice = 150;
const int flashPrice = 100;
const int medkitPrice = 120;
const int gearMax = 5;
