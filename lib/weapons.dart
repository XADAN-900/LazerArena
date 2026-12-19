import 'package:flutter/material.dart';

class Weapon {
  final String name;
  final String sfx;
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

  /// Namlunun silah görselindeki konumu (0..1, görsel boyutuna oranla).
  final Offset muzzle;

  const Weapon({
    required this.name,
    required this.sfx,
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
  });
}

const List<Weapon> weapons = <Weapon>[
  Weapon(
    name: 'FOTON TABANCA',
    sfx: 'shot_pistol',
    image: 'assets/images/gun_pistol.png',
    damage: 20,
    mag: 12,
    fireDelay: Duration(milliseconds: 260),
    reload: Duration(milliseconds: 1200),
    automatic: false,
    headMultiplier: 1.5,
    zoom: 1.0,
    recoil: 0.6,
    accent: Color(0xFF26F2FF),
    muzzle: Offset(0.489, 0.158),
  ),
  Weapon(
    name: 'PLAZMA TÜFEĞİ',
    sfx: 'shot_rifle',
    image: 'assets/images/gun_rifle.png',
    damage: 11,
    mag: 30,
    fireDelay: Duration(milliseconds: 115),
    reload: Duration(milliseconds: 2000),
    automatic: true,
    headMultiplier: 1.5,
    zoom: 1.0,
    recoil: 0.35,
    accent: Color(0xFFFF5A33),
    muzzle: Offset(0.418, 0.157),
  ),
  Weapon(
    name: 'KUANTUM NİŞANCI',
    sfx: 'shot_sniper',
    image: 'assets/images/gun_sniper.png',
    damage: 55,
    mag: 4,
    fireDelay: Duration(milliseconds: 1100),
    reload: Duration(milliseconds: 2600),
    automatic: false,
    headMultiplier: 2.0,
    zoom: 2.5,
    recoil: 1.0,
    accent: Color(0xFF8CFF4D),
    muzzle: Offset(0.414, 0.182),
  ),
];

enum HitKind { miss, body, head }
