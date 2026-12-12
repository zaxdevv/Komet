import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/config/glass_profile.dart';
import '../../l10n/app_localizations.dart';
import 'hint_bubble.dart';
import 'liquid_glass.dart';

class _GlassPreview extends StatelessWidget {
  const _GlassPreview();

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final dark = cs.brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.all(16),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: dark
                ? [
                    const Color(0xff4961d2),
                    Colors.black,
                    const Color(0xff0f172a),
                    const Color(0xff23776e),
                  ]
                : [cs.primary, cs.tertiaryContainer, cs.secondary],
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
          child: GlassSurface(
            liquid: true,
            borderRadius: BorderRadius.circular(32),
            liquidTint: cs.surface.withValues(alpha: 0.6),
            frostTint: cs.surface.withValues(alpha: 0.7),
            border: Border.all(
              color: Colors.white.withValues(alpha: dark ? 0.09 : 0.38),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  Icon(Icons.chat_bubble_rounded, color: cs.primary),
                  Icon(Icons.call_outlined, color: cs.onSurface),
                  Icon(Icons.person_outline_rounded, color: cs.onSurface),
                  Icon(Icons.settings_outlined, color: cs.onSurface),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class GlassStudio extends StatelessWidget {
  const GlassStudio({super.key});

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final setting = GlassProfile.setting;
    final names = [
      t.glassClassic,
      t.glassMidnight,
      t.glassGlacier,
      t.glassAurora,
      t.glassFast,
    ];
    final colors = [
      t.glassAuto,
      t.glassMidnight,
      t.glassBlue,
      t.glassMint,
      t.glassPurple,
      t.glassPink,
      t.glassOrange,
    ];

    Widget transfer({required bool copy}) => Builder(
      builder: (anchor) => TextButton.icon(
        icon: Icon(
          copy ? Icons.copy_rounded : Icons.content_paste_rounded,
          size: 18,
        ),
        label: Text(copy ? t.glassCopy : t.glassPaste),
        onPressed: () async {
          try {
            if (copy) {
              await Clipboard.setData(
                ClipboardData(text: setting.current.value.shareCode),
              );
              if (anchor.mounted) showHintBubble(anchor, t.glassCopied);
              return;
            }
            final data = await Clipboard.getData(Clipboard.kTextPlain);
            if (!anchor.mounted) return;
            final next = GlassProfile.fromShareCode(data?.text);
            if (next == null) {
              showHintBubble(anchor, t.glassInvalid);
              return;
            }
            await setting.save(next);
            if (anchor.mounted) showHintBubble(anchor, t.glassApplied);
          } on PlatformException {
            if (anchor.mounted) showHintBubble(anchor, t.glassClipboardError);
          }
        },
      ),
    );

    Widget slider(
      String label,
      int value,
      int min,
      int max,
      GlassProfile Function(int) update, {
      String unit = '%',
    }) => Row(
      children: [
        Flexible(flex: 4, child: SizedBox(width: 104, child: Text(label))),
        Expanded(
          flex: 7,
          child: Slider(
            min: min.toDouble(),
            max: max.toDouble(),
            value: value.toDouble(),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 15),
            onChanged: (v) => setting.current.value = update(v.round()),
            onChangeEnd: (v) => setting.save(update(v.round())),
          ),
        ),
        SizedBox(
          width: 46,
          child: Text(
            '$value$unit',
            textAlign: TextAlign.end,
            style: theme.textTheme.labelLarge?.copyWith(color: cs.primary),
          ),
        ),
      ],
    );

    Widget rule(
      String title,
      bool enabled,
      GlassProfile Function(bool) update,
    ) => SwitchListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      title: Text(title),
      value: enabled,
      onChanged: (value) => setting.save(update(value)),
    );

    return Column(
      children: [
        const _GlassPreview(),
        ValueListenableBuilder(
          valueListenable: setting.current,
          builder: (context, p, _) => Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 6,
                  runSpacing: 8,
                  children: [
                    for (final preset in GlassPreset.values)
                      ChoiceChip(
                        shape: const StadiumBorder(),
                        showCheckmark: false,
                        label: Text(names[preset.index]),
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        selected: p.matches(preset.profile),
                        onSelected: (_) => setting.save(p.withPreset(preset)),
                      ),
                  ],
                ),
                const SizedBox(height: 18),
                Text(t.glassTint, style: theme.textTheme.titleSmall),
                Row(
                  children: [
                    for (final (index, color) in GlassProfile.swatches.indexed)
                      Expanded(
                        child: Semantics(
                          selected: p.tint == index,
                          child: IconButton(
                            tooltip: colors[index],
                            constraints: const BoxConstraints.tightFor(
                              width: 40,
                              height: 48,
                            ),
                            padding: const EdgeInsets.all(3),
                            onPressed: () =>
                                setting.save(p.copyWith(tint: index)),
                            icon: AnimatedContainer(
                              duration: const Duration(milliseconds: 150),
                              width: 34,
                              height: 34,
                              padding: const EdgeInsets.all(2),
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: p.tint == index
                                      ? cs.primary
                                      : Colors.transparent,
                                  width: 2,
                                ),
                              ),
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: color ?? cs.primaryContainer,
                                  border: Border.all(
                                    color: cs.onSurface.withValues(alpha: 0.16),
                                  ),
                                  shape: BoxShape.circle,
                                ),
                                child: color == null
                                    ? Icon(
                                        Icons.contrast_rounded,
                                        color: cs.onPrimaryContainer,
                                        size: 18,
                                      )
                                    : p.tint == index
                                    ? const Icon(
                                        Icons.check_rounded,
                                        color: Colors.white,
                                        size: 18,
                                      )
                                    : null,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                slider(
                  t.glassOpacity,
                  p.opacity,
                  35,
                  96,
                  (v) => p.copyWith(opacity: v),
                ),
                slider(
                  t.glassBlur,
                  p.blur,
                  0,
                  16,
                  (v) => p.copyWith(blur: v),
                  unit: '',
                ),
                slider(t.glassLens, p.lens, 0, 100, (v) => p.copyWith(lens: v)),
                slider(t.glassGlow, p.glow, 0, 100, (v) => p.copyWith(glow: v)),
                const Divider(height: 26),
                Text(
                  t.glassAdaptive,
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: cs.primary,
                  ),
                ),
                rule(t.glassScroll, p.onScroll, (v) => p.copyWith(onScroll: v)),
                rule(t.glassRecord, p.onRecord, (v) => p.copyWith(onRecord: v)),
                rule(
                  t.glassKeyboard,
                  p.onKeyboard,
                  (v) => p.copyWith(onKeyboard: v),
                ),
                const Divider(height: 18),
                Wrap(
                  alignment: WrapAlignment.spaceEvenly,
                  children: [transfer(copy: true), transfer(copy: false)],
                ),
                TextButton(
                  onPressed: () => setting.save(const GlassProfile()),
                  child: Text(t.glassReset),
                ),
                const SizedBox(height: 8),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
