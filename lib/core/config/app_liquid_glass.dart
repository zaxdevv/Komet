import 'package:flutter/material.dart';

// #***! параметры жидкого стекла, enabled false значит выключено везде
class AppLiquidGlass {
  static const bool enabled = true;

  // #***! подобрано на глаз, крутится только тут
  static const double blurSigma = 5;
  static const double spread = 1;
  static const double refraction = 14;
  static const double chroma = 0.018;
  static const double specular = 0.45;
  static const double rimWidth = 5;
  static const Offset light = Offset(-0.4, -1);
  static const double tintFeather = 16;

  static Color navTint(ColorScheme cs) =>
      cs.surfaceContainerHigh.withValues(alpha: 0.36);

  static Color surfaceTint(ColorScheme cs, Color tint) {
    if (cs.brightness != Brightness.dark) return tint;
    final base = tint.a == 0 ? cs.surfaceContainerHigh : tint;
    if (base.computeLuminance() > 0.09) {
      return base.withValues(alpha: base.a.clamp(0.56, 0.88));
    }
    return Color.lerp(
      const Color(0xff282e38),
      base,
      0.36,
    )!.withValues(alpha: 0.68);
  }
}
