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

  static Color panelTint(ColorScheme cs) => cs.surface.withValues(alpha: 0.42);
}
