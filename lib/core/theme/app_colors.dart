import 'package:flutter/material.dart';

/// Design tokens: dusty green on soft organic neutrals, in a light and a dark
/// palette. Colors follow [isDark]; the app sets it from the chosen theme and
/// rebuilds, so widgets read `AppColors.x` as before.
class AppColors {
  AppColors._();

  /// True while the dark palette is in use.
  static bool isDark = false;

  static Color _p(int light, int dark) => Color(isDark ? dark : light);

  // Core semantic palette
  static Color get dustyGreen => _p(0xFF416757, 0xFF4F8069);
  static Color get dustyGreenDark => _p(0xFF2E4B3E, 0xFF5F927B);
  static Color get dustyGreenLight => _p(0xFF5B8171, 0xFF7AA592);
  static Color get primary => dustyGreen;
  static Color get signalBlack => _p(0xFF1E2B25, 0xFFE4ECE8);

  /// Toasts and other dark floating surfaces (stay dark in both themes).
  static Color get forestCharcoal => _p(0xFF1E2B25, 0xFF2C3933);
  static Color get terracotta => _p(0xFFB85D43, 0xFFD07A60);
  static Color get ink => dustyGreen;
  static Color get paper => _p(0xFFFFFFFF, 0xFF111714);
  static Color get bodyGray => _p(0xFF283630, 0xFFD0DBD5);
  static Color get mistGray => _p(0xFFCDD9D3, 0xFF33413A);
  static Color get controlSurface => _p(0xFFF3F7F5, 0xFF1A2320);
  static Color get secondaryNeutral => _p(0xFFE4ECE7, 0xFF25302B);
  static Color get secondaryBorder => _p(0xFFBCCDC5, 0xFF3D4C45);
  static Color get secondaryText => _p(0xFF566A61, 0xFF9BAEA5);
  static const Color buttonText = Color(0xFFFFFFFF);

  // Older names
  static Color get brassGold => dustyGreen;
  static Color get brassGoldLight => dustyGreenLight;
  static Color get brassGoldDark => dustyGreenDark;
  static Color get parchment => paper;
  static Color get parchmentLight => paper;
  static Color get cardSurface => controlSurface;
  static Color get softSand => mistGray;
  static Color get softSandLight => secondaryNeutral;
  static Color get deepBrown => signalBlack;
  static Color get textMuted => secondaryText;
  static const Color textLight = buttonText;

  // Status & indicators
  static Color get statusCompleted => dustyGreen;
  static Color get statusToday => dustyGreenDark;
  static Color get statusMissed => _p(0xFF8A9C94, 0xFF6F807A);
  static Color get statusUpcoming => mistGray;

  // Soft surfaces (the Journey page look)
  static Color get softTint => _p(0xFFF1F7F3, 0xFF17221D); // today's row
  static Color get softMark => _p(0xFFF2F5F3, 0xFF1D2622); // round marks
  /// Days of Ramadan in a calendar: a deeper tone of the gradient's warm end.
  static Color get ramadanBand => _p(0xFFF6EFDC, 0xFF2F2B1F);

  /// Soft warning fill.
  static Color get warningTint => _p(0xFFFBF1EC, 0xFF2D211C);

  static LinearGradient get softGradient => LinearGradient(
    begin: AlignmentDirectional.topStart,
    end: AlignmentDirectional.bottomEnd,
    colors: [_p(0xFFEFF6F2, 0xFF172420), _p(0xFFF8F5EC, 0xFF201F19)],
  );

  // Geometry
  static const double standardRadius = 14;
  static const double cardRadius = 20;
  static const double listRadius = 18;
  static const double sheetRadius = 24;
  static const double microRadius = 0.0;
}
