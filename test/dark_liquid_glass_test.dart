import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:komet/core/config/app_liquid_glass.dart';
import 'package:komet/frontend/widgets/liquid_glass.dart';

void main() {
  const oled = ColorScheme.dark(
    surface: Colors.black,
    surfaceContainerHigh: Colors.black,
  );
  test(
    'dark glass remains visible over black and retains colored controls',
    () {
      final tint = AppLiquidGlass.surfaceTint(oled, Colors.transparent);
      final surface = Color.alphaBlend(tint, Colors.black);
      expect(surface.computeLuminance(), inInclusiveRange(0.006, 0.008));
      expect(tint.a, lessThan(0.8));
      const accent = Color(0xff56bfff);
      expect(
        AppLiquidGlass.surfaceTint(oled, accent).withValues(alpha: 1),
        accent,
      );
      expect(
        AppLiquidGlass.surfaceTint(
          const ColorScheme.light(),
          Colors.transparent,
        ),
        Colors.transparent,
      );
    },
  );

  testWidgets('unsupported shader fallback uses the same dark surface', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(colorScheme: oled),
        home: const GlassSurface(
          liquid: true,
          frostTint: Colors.black,
          child: SizedBox.square(dimension: 48),
        ),
      ),
    );
    if (LiquidGlass.isSupported) return;
    final box = tester.widget<DecoratedBox>(
      find.descendant(
        of: find.byType(GlassSurface),
        matching: find.byType(DecoratedBox),
      ),
    );
    expect(
      (box.decoration as BoxDecoration).color,
      AppLiquidGlass.surfaceTint(oled, Colors.black),
    );
  });
}
