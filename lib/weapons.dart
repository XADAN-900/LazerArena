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
  });
}

const List<Weapon> weapons = <Weapon>[
  Weapon(
    name: 'LUGER P08',
    sfx: 'shot_pistol',
    reloadSfx: 'reload_pistol',
    image: 'assets/images/vm_luger.png',
    damage: 24,
    mag: 8,
    fireDelay: Duration(milliseconds: 240),
    reload: Duration(milliseconds: 1300),
    automatic: false,
    headMultiplier: 1.8,
    zoom: 1.0,
    recoil: 0.7,
    accent: Color(0xFFFFB020),
    muzzle: Offset(0.039, 0.233),
    eject: Offset(0.55, 0.12),
    src: Size(792, 508),
    scale: 0.52,
    casingDelay: Duration(milliseconds: 380),
  ),
  Weapon(
    name: 'AK-47',
    sfx: 'shot_ak',
    reloadSfx: 'reload_rifle',
    image: 'assets/images/vm_ak47.png',
    damage: 14,
    mag: 30,
    fireDelay: Duration(milliseconds: 115),
    reload: Duration(milliseconds: 2100),
    automatic: true,
    headMultiplier: 1.6,
    zoom: 1.0,
    recoil: 0.5,
    accent: Color(0xFFFF6A2A),
    muzzle: Offset(0.054, 0.369),
    eject: Offset(0.72, 0.50),
    src: Size(696, 405),
    scale: 1.0,
    casingDelay: Duration(milliseconds: 420),
  ),
  Weapon(
    name: 'M4A1',
    sfx: 'shot_m4',
    reloadSfx: 'reload_m4',
    image: 'assets/images/vm_m4a1.png',
    damage: 12,
    mag: 30,
    fireDelay: Duration(milliseconds: 90),
    reload: Duration(milliseconds: 2000),
    automatic: true,
    headMultiplier: 1.6,
    zoom: 1.0,
    recoil: 0.4,
    accent: Color(0xFF4FC3F7),
    muzzle: Offset(0.038, 0.23),
    eject: Offset(0.74, 0.40),
    src: Size(763, 450),
    scale: 0.97,
    casingDelay: Duration(milliseconds: 420),
  ),
  Weapon(
    name: 'POMPALI',
    sfx: 'shot_shotgun',
    reloadSfx: 'reload_shotgun',
    image: 'assets/images/vm_shotgun.png',
    damage: 65,
    mag: 6,
    fireDelay: Duration(milliseconds: 850),
    reload: Duration(milliseconds: 2600),
    automatic: false,
    headMultiplier: 1.4,
    zoom: 1.0,
    recoil: 0.9,
    accent: Color(0xFFE57373),
    muzzle: Offset(0.05, 0.118),
    eject: Offset(0.78, 0.55),
    src: Size(755, 414),
    scale: 1.08,
    casingDelay: Duration(milliseconds: 700),
  ),
  Weapon(
    name: 'NİŞANCI',
    sfx: 'shot_sniper',
    reloadSfx: 'reload_sniper',
    image: 'assets/images/vm_sniper.png',
    damage: 60,
    mag: 5,
    fireDelay: Duration(milliseconds: 1450),
    reload: Duration(milliseconds: 2700),
    automatic: false,
    headMultiplier: 2.0,
    zoom: 3.0,
    recoil: 1.0,
    accent: Color(0xFF9CCC3C),
    muzzle: Offset(0.031, 0.103),
    eject: Offset(0.80, 0.60),
    src: Size(752, 504),
    scale: 1.2,
    casingDelay: Duration(milliseconds: 1350),
  ),
];

enum HitKind { miss, body, head }

/// Silah fiyatları (ucuzdan pahalıya). Tabanca ücretsiz.
const List<String> weaponCategories = <String>['TABANCA', 'TÜFEK', 'TÜFEK', 'POMPALI', 'NİŞANCI'];

const List<int> weaponPrices = <int>[0, 400, 800, 1300, 2000];
