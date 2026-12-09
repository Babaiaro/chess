import 'package:flutter/material.dart';

/// The app's colours (a dark theme, same palette as the original web app).
class AppColors {
  static const bg = Color(0xFF12161C);
  static const panel = Color(0xFF1A2029);
  static const line = Color(0xFF2E3845);
  static const text = Color(0xFFE6EAF0);
  static const muted = Color(0xFF8B97A8);
  static const accent = Color(0xFFFFAA00);
  static const blue = Color(0xFF50A0FF);
  static const pos = Color(0xFF3ECF8E);
  static const neg = Color(0xFFFF6B6B);
  static const lightSquare = Color(0xFFE8E2D0);
  static const darkSquare = Color(0xFF7D9A76);
}

/// Material theme built from [AppColors], used by the whole app.
ThemeData buildTheme() {
  final base = ThemeData(
    brightness: Brightness.dark,
    useMaterial3: true,
    colorScheme: const ColorScheme.dark(
      primary: AppColors.accent,
      secondary: AppColors.blue,
      surface: AppColors.panel,
      onSurface: AppColors.text,
      error: AppColors.neg,
    ),
    scaffoldBackgroundColor: AppColors.bg,
  );
  return base.copyWith(
    textTheme: base.textTheme.apply(bodyColor: AppColors.text, displayColor: AppColors.text),
    dividerColor: AppColors.line,
    sliderTheme: base.sliderTheme.copyWith(
      activeTrackColor: AppColors.accent,
      thumbColor: AppColors.accent,
      inactiveTrackColor: AppColors.line,
    ),
  );
}

// Shared text styles: muted labels, explanatory hints and section headings.
const mutedStyle = TextStyle(color: AppColors.muted, fontSize: 13);
const hintStyle = TextStyle(color: AppColors.muted, fontSize: 12.5, height: 1.4);
const headingStyle = TextStyle(fontSize: 15, fontWeight: FontWeight.w600);

/// Green when White is ahead by more than [threshold] centipawns, red when
/// Black is, normal text colour when it's roughly equal.
Color scoreColor(num whiteView, {num threshold = 30}) =>
    whiteView > threshold ? AppColors.pos : (whiteView < -threshold ? AppColors.neg : AppColors.text);
