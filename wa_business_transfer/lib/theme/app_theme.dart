import 'package:flutter/material.dart';

class AppTheme {
  // ═══════════════════════════════════════════════════════
  //  PALETA DE COLORES
  // ═══════════════════════════════════════════════════════
  static const Color background    = Color(0xFF0A0A0F);
  static const Color surface       = Color(0xFF12121A);
  static const Color surfaceLight  = Color(0xFF1C1C2E);
  static const Color glass         = Color(0x1AFFFFFF);
  static const Color glassBorder   = Color(0x26FFFFFF);

  static const Color accent        = Color(0xFF00E5FF);       // cyan
  static const Color accentGlow    = Color(0x3300E5FF);
  static const Color accentSend    = Color(0xFF00C896);       // verde esmeralda
  static const Color accentReceive = Color(0xFF6C63FF);       // violeta

  static const Color textPrimary   = Color(0xFFF0F0F5);
  static const Color textSecondary = Color(0xFF8888AA);
  static const Color textDim       = Color(0xFF444466);

  static const Color success       = Color(0xFF00C896);
  static const Color warning       = Color(0xFFFFB347);
  static const Color error         = Color(0xFFFF5C6E);

  // ═══════════════════════════════════════════════════════
  //  GRADIENTES
  // ═══════════════════════════════════════════════════════
  static const LinearGradient sendGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF00C896), Color(0xFF00899A)],
  );

  static const LinearGradient receiveGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF6C63FF), Color(0xFF3D35CC)],
  );

  static const RadialGradient backgroundGradient = RadialGradient(
    center: Alignment(0.3, -0.5),
    radius: 1.2,
    colors: [Color(0xFF1A0A2E), Color(0xFF0A0A0F)],
  );

  static const List<Color> bgGradientColors = [
    Color(0xFF0D0D1A),
    Color(0xFF0A0A0F),
  ];

  // ═══════════════════════════════════════════════════════
  //  TEMA MATERIAL
  // ═══════════════════════════════════════════════════════
  static ThemeData get theme => ThemeData(
    brightness: Brightness.dark,
    scaffoldBackgroundColor: background,
    fontFamily: 'SF Pro Display',
    colorScheme: const ColorScheme.dark(
      background: background,
      surface: surface,
      primary: accent,
      secondary: accentSend,
      tertiary: accentReceive,
      error: error,
    ),
    textTheme: const TextTheme(
      displayLarge: TextStyle(
        fontSize: 34, fontWeight: FontWeight.w700,
        letterSpacing: -1.0, color: textPrimary,
      ),
      displayMedium: TextStyle(
        fontSize: 28, fontWeight: FontWeight.w600,
        letterSpacing: -0.8, color: textPrimary,
      ),
      titleLarge: TextStyle(
        fontSize: 20, fontWeight: FontWeight.w600,
        letterSpacing: -0.3, color: textPrimary,
      ),
      titleMedium: TextStyle(
        fontSize: 16, fontWeight: FontWeight.w500,
        letterSpacing: -0.2, color: textPrimary,
      ),
      bodyLarge: TextStyle(
        fontSize: 16, fontWeight: FontWeight.w400,
        color: textSecondary,
      ),
      bodyMedium: TextStyle(
        fontSize: 14, fontWeight: FontWeight.w400,
        color: textSecondary,
      ),
      labelSmall: TextStyle(
        fontSize: 11, fontWeight: FontWeight.w500,
        letterSpacing: 0.5, color: textDim,
      ),
    ),
  );
}

// ═══════════════════════════════════════════════════════
//  HELPERS DE ESTILO
// ═══════════════════════════════════════════════════════

/// Glassmorphism box decoration
BoxDecoration glassDecoration({
  Color borderColor = AppTheme.glassBorder,
  double borderRadius = 20,
  Color? tint,
  List<BoxShadow>? shadows,
}) {
  return BoxDecoration(
    color: tint ?? AppTheme.glass,
    borderRadius: BorderRadius.circular(borderRadius),
    border: Border.all(color: borderColor, width: 0.8),
    boxShadow: shadows,
  );
}

/// Glow shadow
List<BoxShadow> glowShadow(Color color, {double spread = 0, double blur = 30, double opacity = 0.4}) => [
  BoxShadow(
    color: color.withOpacity(opacity),
    blurRadius: blur,
    spreadRadius: spread,
  ),
];