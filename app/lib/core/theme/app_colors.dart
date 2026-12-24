import 'package:flutter/material.dart';

/// Design tokens for the «پیش‌فاکتور» identity.
/// Deep navy base, industrial blue, silver text and a restrained gold accent.
class AppColors {
  AppColors._();

  static const navy950 = Color(0xFF030A17);
  static const navy900 = Color(0xFF06142E);
  static const navy850 = Color(0xFF081A3A);
  static const navy800 = Color(0xFF0A2148);
  static const navy700 = Color(0xFF0F2C5C);
  static const navy600 = Color(0xFF173B75);
  static const navy500 = Color(0xFF22509A);

  static const blue500 = Color(0xFF2D8CFF);
  static const blue400 = Color(0xFF57A9FF);
  static const blue300 = Color(0xFF8AC6FF);
  static const blue200 = Color(0xFFB8DCFF);
  static const blue600 = Color(0xFF1E6FE0);
  static const cyan = Color(0xFF56CCF2);
  static const violet = Color(0xFFA78BFA);

  static const gold = Color(0xFFE3B25A);
  static const goldDark = Color(0xFFB8862E);
  static const goldSoft = Color(0x33E3B25A);

  /// Opaque cream-gold for text/icons on navy/surface backgrounds (>=11.9:1).
  /// Never use [goldSoft] as a foreground colour: its alpha is for fills only.
  static const goldText = Color(0xFFFFE3A3);

  static const silver = Color(0xFFC9D6E8);
  static const silverBright = Color(0xFFE8EEF8);
  static const textMid = Color(0xFFA9B8D0);
  // Raises contrast on surfaceHigh from 3.88:1 to 5.31:1 (WCAG AA).
  static const textLow = Color(0xFF8A9BB8);
  static const white = Color(0xFFF6F9FF);

  static const success = Color(0xFF39D98A);
  static const successSoft = Color(0x2639D98A);
  static const warning = Color(0xFFFFB547);
  static const warningSoft = Color(0x26FFB547);
  static const danger = Color(0xFFFF6B6B);
  static const dangerSoft = Color(0x26FF6B6B);
  static const info = Color(0xFF56CCF2);
  static const infoSoft = Color(0x2656CCF2);

  static const surface = Color(0xFF0B1D3D);
  static const surfaceHigh = Color(0xFF10264D);
  static const surfaceHigher = Color(0xFF16305C);
  static const border = Color(0x24A9C7F5);
  static const borderStrong = Color(0x40A9C7F5);
  static const divider = Color(0x1FA9C7F5);

  static const heroGradient = LinearGradient(
    begin: Alignment.topRight,
    end: Alignment.bottomLeft,
    colors: [Color(0xFF143A78), Color(0xFF0A2148), Color(0xFF061633)],
  );

  static const blueGradient = LinearGradient(
    begin: Alignment.topRight,
    end: Alignment.bottomLeft,
    colors: [Color(0xFF4BA8FF), Color(0xFF2D8CFF), Color(0xFF1B66D6)],
  );

  static const goldGradient = LinearGradient(
    begin: Alignment.topRight,
    end: Alignment.bottomLeft,
    colors: [Color(0xFFF3D28A), Color(0xFFE3B25A), Color(0xFFC18E36)],
  );

  static const backgroundGradient = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [navy900, navy950],
  );

  static const brandBlue = Color(0xFF2D8CFF);
  static const brandGold = Color(0xFFE3B25A);
  static const brandNavy = Color(0xFF06142E);
}
