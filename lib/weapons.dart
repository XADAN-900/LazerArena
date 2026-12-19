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

  /// Boş kovan sesi ne kadar sonra gelsin (nişancıda sürgü çekilince).
  final Duration casingDelay;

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
    required this.casingDelay,
  });
}

const List<Weapon> weapons = <Weapon>[
  Weapon(
    name: '9MM TABANCA',
    sfx: 'shot_pistol',
    reloadSfx: 'reload_pistol',
    image: 'assets/images/gun_pistol.png',
    damage: 20,
    mag: 15,
    fireDelay: Duration(milliseconds: 220),
    reload: Duration(milliseconds: 1300),
    automatic: false,
    headMultiplier: 1.6,
    zoom: 1.0,
    recoil: 0.7,
    accent: Color(0xFFFFB020),
    muzzle: Offset(0.531, 0.125),
    eject: Offset(0.738, 0.165),
    casingDelay: Duration(milliseconds: 380),
  ),
  Weapon(
    name: 'PİYADE TÜFEĞİ',
    sfx: 'shot_rifle',
    reloadSfx: 'reload_rifle',
    image: 'assets/images/gun_rifle.png',
    damage: 12,
    mag: 30,
    fireDelay: Duration(milliseconds: 105),
    reload: Duration(milliseconds: 2100),
    automatic: true,
    headMultiplier: 1.6,
    zoom: 1.0,
    recoil: 0.45,
    accent: Color(0xFFFF6A2A),
    muzzle: Offset(0.456, 0.170),
    eject: Offset(0.80, 0.24),
    casingDelay: Duration(milliseconds: 420),
  ),
  Weapon(
    name: 'NİŞANCI TÜFEĞİ',
    sfx: 'shot_sniper',
    reloadSfx: 'reload_sniper',
    image: 'assets/images/gun_sniper.png',
    damage: 60,
    mag: 5,
    fireDelay: Duration(milliseconds: 1450),
    reload: Duration(milliseconds: 2700),
    automatic: false,
    headMultiplier: 2.0,
    zoom: 3.0,
    recoil: 1.0,
    accent: Color(0xFF9CCC3C),
    muzzle: Offset(0.435, 0.180),
    eject: Offset(0.80, 0.26),
    casingDelay: Duration(milliseconds: 1350),
  ),
];

enum HitKind { miss, body, head }
