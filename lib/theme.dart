import 'package:flutter/material.dart';

class AppColors {
  static const bg = Color(0xFF05080F);
  static const neon = Color(0xFFFFA62B);
  static const red = Color(0xFFFF3B30);
  static const green = Color(0xFF2EE66B);
  static const yellow = Color(0xFFFFD60A);
  static const panel = Color(0xCC0B1220);
  static const text = Color(0xFFE8F4FF);
  static const dim = Color(0x99E8F4FF);
}

/// Oyuncu renkleri: kol bandı / tişört rengi olarak da kullanılır.
const List<Color> playerColors = <Color>[
  Color(0xFFFF3B30),
  Color(0xFF2D7BFF),
  Color(0xFF2EE66B),
  Color(0xFFFFD60A),
  Color(0xFFB04DFF),
  Color(0xFFFF8A00),
];

const List<String> playerColorNames = <String>[
  'Kırmızı',
  'Mavi',
  'Yeşil',
  'Sarı',
  'Mor',
  'Turuncu',
];

const List<Color> teamColors = <Color>[Color(0xFFFF3B30), Color(0xFF2D7BFF)];
const List<String> teamNames = <String>['KIRMIZI TAKIM', 'MAVİ TAKIM'];

Color playerColor(int i) => playerColors[i.clamp(0, playerColors.length - 1).toInt()];

TextStyle hud(double size,
    {Color color = AppColors.text, FontWeight weight = FontWeight.w800, double spacing = 1.5}) {
  return TextStyle(
    fontSize: size,
    color: color,
    fontWeight: weight,
    letterSpacing: spacing,
    shadows: const [Shadow(color: Colors.black87, blurRadius: 6)],
  );
}

ThemeData buildTheme() {
  return ThemeData(
    brightness: Brightness.dark,
    scaffoldBackgroundColor: AppColors.bg,
    colorScheme: const ColorScheme.dark(
      primary: AppColors.neon,
      secondary: AppColors.red,
      surface: Color(0xFF0B1220),
    ),
    inputDecorationTheme: const InputDecorationTheme(
      filled: true,
      fillColor: Color(0x22FFFFFF),
      border: OutlineInputBorder(borderSide: BorderSide(color: AppColors.neon)),
      enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: Color(0x6622E6FF))),
      focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: AppColors.neon, width: 2)),
    ),
    useMaterial3: true,
  );
}

const String appTitle = 'Blacksite AR';
