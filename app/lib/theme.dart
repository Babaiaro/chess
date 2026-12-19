import 'package:flutter/material.dart';

import 'appearance.dart';

/// One full set of app colours.
class _Palette {
  const _Palette({
    required this.bg,
    required this.panel,
    required this.line,
    required this.text,
    required this.muted,
    required this.accent,
    required this.blue,
    required this.pos,
    required this.neg,
  });

  final Color bg, panel, line, text, muted, accent, blue, pos, neg;
}

const _dark = _Palette(
  bg: Color(0xFF12161C),
  panel: Color(0xFF1A2029),
  line: Color(0xFF2E3845),
  text: Color(0xFFE6EAF0),
  muted: Color(0xFF8B97A8),
  accent: Color(0xFFFFAA00),
  blue: Color(0xFF50A0FF),
  pos: Color(0xFF3ECF8E),
  neg: Color(0xFFFF6B6B),
);

// Darker greens, reds and blues than the dark palette, so text in them stays readable on white.
const _light = _Palette(
  bg: Color(0xFFF2F4F7),
  panel: Color(0xFFFFFFFF),
  line: Color(0xFFD6DCE4),
  text: Color(0xFF1B2430),
  muted: Color(0xFF5F6B7C),
  accent: Color(0xFFF29B00),
  blue: Color(0xFF2A74D6),
  pos: Color(0xFF16955B),
  neg: Color(0xFFD63B3B),
);

/// The app's colours. They follow the light/dark choice and board colours in [appearance].
class AppColors {
  static _Palette get _p => appearance.dark ? _dark : _light;

  static Color get bg => _p.bg;
  static Color get panel => _p.panel;
  static Color get line => _p.line;
  static Color get text => _p.text;
  static Color get muted => _p.muted;
  static Color get accent => _p.accent;
  static Color get blue => _p.blue;
  static Color get pos => _p.pos;
  static Color get neg => _p.neg;
  static Color get lightSquare => appearance.board.light;
  static Color get darkSquare => appearance.board.dark;

  /// Text drawn on an [accent] background (selected buttons, a running clock).
  static const onAccent = Color(0xFF1A1300);
}

/// Material theme built from [AppColors], used by the whole app.
ThemeData buildTheme() {
  final dark = appearance.dark;
  final scheme = (dark ? const ColorScheme.dark() : const ColorScheme.light()).copyWith(
    primary: AppColors.accent,
    onPrimary: AppColors.onAccent,
    secondary: AppColors.blue,
    surface: AppColors.panel,
    onSurface: AppColors.text,
    error: AppColors.neg,
  );
  final base = ThemeData(
    brightness: dark ? Brightness.dark : Brightness.light,
    useMaterial3: true,
    colorScheme: scheme,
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
    // Amber text is hard to read on white, so light mode uses dark button text.
    outlinedButtonTheme: dark
        ? null
        : OutlinedButtonThemeData(
            style: OutlinedButton.styleFrom(foregroundColor: AppColors.text, side: BorderSide(color: AppColors.line)),
          ),
  );
}

// Shared text styles: muted labels, explanatory hints and section headings.
TextStyle get mutedStyle => TextStyle(color: AppColors.muted, fontSize: 13);
TextStyle get hintStyle => TextStyle(color: AppColors.muted, fontSize: 12.5, height: 1.4);
const headingStyle = TextStyle(fontSize: 15, fontWeight: FontWeight.w600);

/// Green when White is ahead by more than [threshold] centipawns, red when
/// Black is, normal text colour when it's roughly equal.
Color scoreColor(num whiteView, {num threshold = 30}) =>
    whiteView > threshold ? AppColors.pos : (whiteView < -threshold ? AppColors.neg : AppColors.text);
