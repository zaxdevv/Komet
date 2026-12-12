import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:komet/core/config/app_visual_style.dart';
import 'package:komet/core/config/glass_profile.dart';
import 'package:komet/frontend/widgets/glass_activity.dart';
import 'package:komet/frontend/widgets/glass_studio.dart';
import 'package:komet/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    GlassProfile.setting.current.value = const GlassProfile();
    AppVisualStyle.current.value = VisualStyle.liquidGlass;
  });

  test('invalid stored parameters are bounded and rules survive presets', () {
    final p = GlassProfile.decode(
      '{"opacity":-1,"tint":55,"blur":100,"lens":false,"keyboard":true}',
    );
    expect(p.opacity, 35);
    expect(p.tint, GlassProfile.swatches.length - 1);
    expect(p.blur, 16);
    expect(p.lens, 60);
    final fast = p.withPreset(GlassPreset.fast);
    expect(fast.flat, isTrue);
    expect(GlassProfile.decode(fast.encode()).onKeyboard, isTrue);
    expect(
      GlassProfile.decode('bad data').matches(const GlassProfile()),
      isTrue,
    );
  });

  test('style codes transfer only validated visual parameters and rules', () {
    for (final preset in GlassPreset.values) {
      final profile = preset.profile.copyWith(
        onRecord: false,
        onKeyboard: true,
      );
      expect(
        GlassProfile.fromShareCode(profile.shareCode)?.encode(),
        profile.encode(),
      );
    }
    for (final bad in [
      null,
      '',
      'KG1-50-120-12-24-0-3',
      'KG1-55-1-2-3-4-9',
      'KG1-hello',
      'KG1-50-2-3-4-0-1-extra',
    ]) {
      expect(GlassProfile.fromShareCode(bad), isNull);
    }
  });

  testWidgets('phone editor persists custom values and resets them', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 920);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        locale: const Locale('ru'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const Scaffold(body: SingleChildScrollView(child: GlassStudio())),
      ),
    );
    Future<void> tap(Finder target) async {
      await tester.ensureVisible(target);
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await tap(find.text('Скорость'));
    expect(GlassProfile.setting.current.value.flat, isTrue);
    await tap(find.byTooltip('Мята'));
    await tap(find.text('С открытой клавиатурой'));
    await tester.drag(find.byType(Slider).at(1), const Offset(45, 0));
    await tester.pumpAndSettle();
    final p = await GlassProfile.setting.load();
    expect(p.tint, 3);
    expect(p.onKeyboard, isTrue);
    expect(p.blur, greaterThan(0));
    await tap(find.text('Сбросить настройки стекла'));
    expect(
      (await GlassProfile.setting.load()).encode(),
      const GlassProfile().encode(),
    );
  });

  testWidgets(
    'recording, scrolling and keyboard reduce effects and restore them',
    (tester) async {
      bool? reduced;
      Future<void> show({
        bool recording = false,
        double keyboard = 0,
        GlassProfile profile = const GlassProfile(),
      }) async {
        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: MediaQueryData(
                viewInsets: EdgeInsets.only(bottom: keyboard),
              ),
              child: GlassActivity(
                recording: recording,
                child: Column(
                  children: [
                    Builder(
                      builder: (context) {
                        reduced = GlassActivity.reduced(context, profile);
                        return const SizedBox.shrink();
                      },
                    ),
                    Expanded(
                      child: ListView(children: const [SizedBox(height: 1800)]),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      }

      await show(recording: true);
      expect(reduced, isTrue);
      await show(keyboard: 280);
      expect(reduced, isFalse);
      await show(keyboard: 280, profile: const GlassProfile(onKeyboard: true));
      expect(reduced, isTrue);
      await show();
      final gesture = await tester.startGesture(const Offset(140, 310));
      await gesture.moveBy(const Offset(0, -100));
      await tester.pump();
      await tester.pump();
      expect(reduced, isTrue);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(reduced, isFalse);
    },
  );
}
