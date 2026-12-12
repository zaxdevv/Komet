import 'dart:convert';

import 'package:flutter/material.dart';

import 'app_liquid_glass.dart';
import 'persisted_setting.dart';

enum GlassPreset {
  classic(GlassProfile()),
  midnight(GlassProfile(opacity: 84, blur: 4, lens: 45, glow: 34, tint: 1)),
  glacier(GlassProfile(opacity: 57, blur: 10, lens: 85, glow: 88, tint: 2)),
  aurora(GlassProfile(opacity: 71, blur: 8, lens: 74, glow: 82, tint: 4)),
  fast(GlassProfile(opacity: 90, blur: 0, lens: 0, glow: 0));

  const GlassPreset(this.profile);
  final GlassProfile profile;
}

@immutable
class GlassProfile {
  static const swatches = <Color?>[
    null,
    Color(0xff171820),
    Color(0xff438ada),
    Color(0xff18ae94),
    Color(0xff9463ea),
    Color(0xffe75f95),
    Color(0xffed9244),
  ];

  const GlassProfile({
    this.opacity = 68,
    this.blur = 5,
    this.lens = 60,
    this.glow = 60,
    this.tint = 0,
    this.onScroll = true,
    this.onRecord = true,
    this.onKeyboard = false,
  });

  final int opacity;
  final int blur;
  final int lens;
  final int glow;
  final int tint;
  final bool onScroll;
  final bool onRecord;
  final bool onKeyboard;

  bool get flat => blur == 0 && lens == 0 && glow == 0;

  bool matches(GlassProfile other) =>
      opacity == other.opacity &&
      blur == other.blur &&
      lens == other.lens &&
      glow == other.glow &&
      tint == other.tint;

  GlassProfile withPreset(GlassPreset preset) => preset.profile.copyWith(
    onScroll: onScroll,
    onRecord: onRecord,
    onKeyboard: onKeyboard,
  );

  GlassProfile copyWith({
    int? opacity,
    int? blur,
    int? lens,
    int? glow,
    int? tint,
    bool? onScroll,
    bool? onRecord,
    bool? onKeyboard,
  }) => GlassProfile(
    opacity: (opacity ?? this.opacity).clamp(35, 96),
    blur: (blur ?? this.blur).clamp(0, 16),
    lens: (lens ?? this.lens).clamp(0, 100),
    glow: (glow ?? this.glow).clamp(0, 100),
    tint: (tint ?? this.tint).clamp(0, swatches.length - 1),
    onScroll: onScroll ?? this.onScroll,
    onRecord: onRecord ?? this.onRecord,
    onKeyboard: onKeyboard ?? this.onKeyboard,
  );

  Color surface(ColorScheme scheme, Color original, {required bool reduced}) {
    final base = AppLiquidGlass.surfaceTint(scheme, original);
    final dark = scheme.brightness == Brightness.dark;
    if (original.a > 0.8 && HSLColor.fromColor(original).saturation > 0.35) {
      return reduced ? original : base;
    }
    final swatch = swatches[tint];
    if (!dark && !reduced && swatch == null && opacity == 68) return base;
    final neutral = base.a == 0 ? scheme.surface : base;
    final color = swatch == null
        ? neutral
        : Color.lerp(
            neutral,
            swatch,
            tint == 1 && dark
                ? 0.88
                : dark
                ? 0.32
                : 0.17,
          )!;
    final alpha = reduced && !flat ? 0.94 : opacity / 100;
    return color.withValues(alpha: alpha);
  }

  String get shareCode {
    final rules =
        (onScroll ? 1 : 0) | (onRecord ? 2 : 0) | (onKeyboard ? 4 : 0);
    return 'KG1-$opacity-$blur-$lens-$glow-$tint-$rules';
  }

  static GlassProfile? fromShareCode(String? raw) {
    if (raw == null || raw.length > 64) return null;
    final code = raw.trim();
    final parts = code.split('-');
    if (parts.length != 7 || parts.first != 'KG1') return null;
    final values = parts.skip(1).map(int.tryParse).toList();
    if (values.contains(null)) return null;
    final rules = values[5]!;
    final result = const GlassProfile().copyWith(
      opacity: values[0],
      blur: values[1],
      lens: values[2],
      glow: values[3],
      tint: values[4],
      onScroll: rules & 1 != 0,
      onRecord: rules & 2 != 0,
      onKeyboard: rules & 4 != 0,
    );
    return code == result.shareCode ? result : null;
  }

  String encode() => jsonEncode({
    'opacity': opacity,
    'blur': blur,
    'lens': lens,
    'glow': glow,
    'tint': tint,
    'scroll': onScroll,
    'record': onRecord,
    'keyboard': onKeyboard,
  });

  static GlassProfile decode(Object? raw) {
    const defaults = GlassProfile();
    if (raw is! String) return defaults;
    try {
      final values = jsonDecode(raw);
      if (values is! Map) return defaults;
      int? number(String key) => values[key] is int ? values[key] as int : null;
      bool? flag(String key) =>
          values[key] is bool ? values[key] as bool : null;
      return defaults.copyWith(
        opacity: number('opacity'),
        blur: number('blur'),
        lens: number('lens'),
        glow: number('glow'),
        tint: number('tint'),
        onScroll: flag('scroll'),
        onRecord: flag('record'),
        onKeyboard: flag('keyboard'),
      );
    } on FormatException {
      return defaults;
    }
  }

  static final setting = PersistedSetting<GlassProfile>(
    prefKey: 'glass_profile_v1',
    defaultValue: const GlassProfile(),
    read: (prefs, key) => decode(prefs.get(key)),
    write: (prefs, key, value) async {
      await prefs.setString(key, value.encode());
    },
  );
}
