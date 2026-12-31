import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/surface_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/providers/appearance_provider.dart';
import '../../core/providers/settings_provider.dart';
import '../../core/services/haptics.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_card.dart';
import '../../shared/widgets/ascent_scaffold.dart';
import '../../shared/widgets/ascent_segmented_control.dart';
import '../../shared/widgets/grouped_list.dart';
import '../../shared/widgets/row_chevron.dart';
import '../../shared/widgets/undo_snackbar.dart';
import '../home/v7/home_region.dart';
import 'design_lab_screen.dart';

/// Make it yours: how Ascent looks and feels, with a live preview at the
/// top that changes the moment a choice is tapped. The choices are light or
/// dark, the page's white shade, text size, room, writing, motion, touch and
/// where Ascent opens.
class MakeItYoursScreen extends ConsumerWidget {
  const MakeItYoursScreen({super.key});

  static const route = '/appearance';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final look = ref.watch(appearanceProvider);
    final themeMode = ref.watch(themeModeProvider);
    final notifier = ref.read(appearanceProvider.notifier);
    final t = context.tokens;

    return AscentScaffold(
      title: 'Make it yours',
      showFeatureHelp: false,
      body: ListView(
        key: const ValueKey('make_it_yours_list'),
        padding: const EdgeInsets.fromLTRB(
          AppSpace.s16,
          AppSpace.s8,
          AppSpace.s16,
          AppSpace.s40,
        ),
        children: [
          const _Preview(),
          const SizedBox(height: AppSpace.s24),
          _Choice<ThemeMode>(
            id: 'theme',
            title: 'Light or dark',
            helper: 'Auto follows your phone.',
            selected: themeMode,
            options: const {
              ThemeMode.system: 'Auto',
              ThemeMode.light: 'Light',
              ThemeMode.dark: 'Dark',
            },
            onChanged: (v) =>
                ref.read(themeModeProvider.notifier).setThemeMode(v),
          ),
          _ShadeChoice(
            selected: look.shade,
            onChanged: (v) => notifier.update((a) => a.copyWith(shade: v)),
          ),
          _Choice<GlassIntensity>(
            id: 'glass_intensity',
            title: 'Glass style (dark mode)',
            helper: switch (look.glassIntensity) {
              GlassIntensity.off =>
                'Solid matte surfaces across bars, sheets and headers.',
              GlassIntensity.subtle =>
                'Light translucent sheen on tab bar, sheets and header.',
              GlassIntensity.medium =>
                'Balanced iOS-style frosted glass on chrome; crisp cards.',
              GlassIntensity.high =>
                'Deep frosted blur on tab bar, sheets and hero accents.',
            },
            selected: look.glassIntensity,
            options: {for (final v in GlassIntensity.values) v: v.label},
            onChanged: (v) =>
                notifier.update((a) => a.copyWith(glassIntensity: v)),
          ),
          _Choice<TextSizeChoice>(
            id: 'text_size',
            title: 'Text size',
            helper: 'On top of your phone’s own text size.',
            selected: look.textSize,
            options: {for (final v in TextSizeChoice.values) v: v.label},
            onChanged: (v) => notifier.update((a) => a.copyWith(textSize: v)),
          ),
          _Choice<HomeDensity>(
            id: 'density',
            title: 'Room on Home',
            helper: switch (look.density) {
              HomeDensity.airy => 'More space around every card.',
              HomeDensity.balanced => 'The standard spacing.',
              HomeDensity.compact => 'More of your day on one screen.',
            },
            selected: look.density,
            options: {for (final v in HomeDensity.values) v: v.label},
            onChanged: (v) => notifier.update((a) => a.copyWith(density: v)),
          ),
          _Choice<ThoughtFont>(
            id: 'thought_font',
            title: 'Thoughts are written in',
            helper: look.thoughtFont == ThoughtFont.book
                ? 'A book serif, like a journal.'
                : 'The same clean type as the rest of Ascent.',
            selected: look.thoughtFont,
            options: {for (final v in ThoughtFont.values) v: v.label},
            onChanged: (v) =>
                notifier.update((a) => a.copyWith(thoughtFont: v)),
          ),
          _Choice<MotionChoice>(
            id: 'motion',
            title: 'Motion',
            helper: switch (look.motion) {
              MotionChoice.auto =>
                'Follows your phone’s reduce-motion setting.',
              MotionChoice.lively => 'Cards rise in and progress springs.',
              MotionChoice.still => 'Things appear without moving.',
            },
            selected: look.motion,
            options: {for (final v in MotionChoice.values) v: v.label},
            onChanged: (v) => notifier.update((a) => a.copyWith(motion: v)),
          ),
          _Choice<HapticsChoice>(
            id: 'haptics',
            title: 'Touch feel',
            helper: switch (look.haptics) {
              HapticsChoice.full => 'A tap you can feel on every action.',
              HapticsChoice.subtle => 'Only the lightest tick.',
              HapticsChoice.off => 'No vibration.',
            },
            selected: look.haptics,
            options: {for (final v in HapticsChoice.values) v: v.label},
            onChanged: (v) async {
              await notifier.update((a) => a.copyWith(haptics: v));
              // Let the person feel what they picked.
              AscentHaptics.choice = v;
              AscentHaptics.mediumImpact();
            },
          ),
          _Choice<StartScreen>(
            id: 'start',
            title: 'Open Ascent on',
            helper: 'Where you land each time you open the app.',
            selected: look.startScreen,
            options: {for (final v in StartScreen.values) v: v.label},
            onChanged: (v) =>
                notifier.update((a) => a.copyWith(startScreen: v)),
          ),
          GroupedList(
            rows: [
              GroupedRow(
                key: const ValueKey('make_it_yours_home_layout'),
                leading: GroupedRow.tile(
                  context,
                  AppIcons.dashboardCustomize,
                  color: t.action,
                ),
                title: 'Your Home',
                subtitle: 'Choose and order the cards on Home',
                trailing: const RowChevron(),
                onTap: () => context.push('/home-layout'),
              ),
              if (DesignLabScreen.available)
                GroupedRow(
                  key: const ValueKey('make_it_yours_design_lab'),
                  leading: GroupedRow.tile(
                    context,
                    AppIcons.tune,
                    color: t.action,
                  ),
                  title: 'Design Lab',
                  subtitle: 'Try card shapes, borders and colours live',
                  trailing: const RowChevron(),
                  onTap: () => context.push(DesignLabScreen.route),
                ),
            ],
          ),
          const SizedBox(height: AppSpace.s24),
          if (!look.isDefault)
            Center(
              child: AscentButton.ghost(
                key: const ValueKey('make_it_yours_reset'),
                label: 'Back to the standard look',
                icon: AppIcons.restartAlt,
                onPressed: () {
                  final before = look;
                  notifier.reset();
                  showUndoSnackbar(
                    context,
                    message: 'Standard look restored',
                    onUndo: () => notifier.update((_) => before),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}

/// One choice: a label, a segmented control and a line on what it does.
class _Choice<T> extends StatelessWidget {
  const _Choice({
    required this.id,
    required this.title,
    required this.helper,
    required this.selected,
    required this.options,
    required this.onChanged,
  });

  final String id;
  final String title;
  final String helper;
  final T selected;
  final Map<T, String> options;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.s20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: AscentTextStyles.label.copyWith(color: t.label)),
          const SizedBox(height: AppSpace.s8),
          AscentSegmentedControl<T>(
            key: ValueKey('make_it_yours_$id'),
            segments: [
              for (final e in options.entries)
                AscentSegment(
                  key: ValueKey('make_it_yours_${id}_${e.value.toLowerCase()}'),
                  value: e.key,
                  label: e.value,
                ),
            ],
            selected: selected,
            onChanged: onChanged,
          ),
          const SizedBox(height: AppSpace.s6),
          AnimatedSwitcher(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 200),
            child: Text(
              helper,
              key: ValueKey(helper),
              style: AscentTextStyles.meta.copyWith(color: t.labelTertiary),
            ),
          ),
        ],
      ),
    );
  }
}

/// The page background, picked by hand from five white shades. Each swatch
/// shows its own gradient; the chosen one carries a ring and a tick.
class _ShadeChoice extends StatelessWidget {
  const _ShadeChoice({required this.selected, required this.onChanged});

  final PageShade selected;
  final ValueChanged<PageShade> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.s20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Background',
            style: AscentTextStyles.label.copyWith(color: t.label),
          ),
          const SizedBox(height: AppSpace.s8),
          Row(
            key: const ValueKey('make_it_yours_shade'),
            children: [
              for (final shade in PageShade.values)
                Expanded(
                  child: Semantics(
                    button: true,
                    selected: shade == selected,
                    label: '${shade.label} background',
                    child: GestureDetector(
                      key: ValueKey('make_it_yours_shade_${shade.name}'),
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        AscentHaptics.selectionClick();
                        onChanged(shade);
                      },
                      child: Column(
                        children: [
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 180),
                            width: AppSpace.s40,
                            height: AppSpace.s40,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: shade.colors,
                              ),
                              border: Border.all(
                                color: shade == selected
                                    ? t.action
                                    : PageShade.cardBorder,
                                width: shade == selected
                                    ? AppSpace.s2
                                    : AppSpace.s1,
                              ),
                            ),
                            child: shade == selected
                                ? Icon(
                                    AppIcons.check,
                                    size: AppSpace.s18,
                                    color: t.action,
                                  )
                                : null,
                          ),
                          const SizedBox(height: AppSpace.s6),
                          Text(
                            shade.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AscentTextStyles.meta.copyWith(
                              color: shade == selected
                                  ? t.label
                                  : t.labelTertiary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: AppSpace.s6),
          Text(
            '${selected.feel}. Light mode only.',
            style: AscentTextStyles.meta.copyWith(color: t.labelTertiary),
          ),
        ],
      ),
    );
  }
}

/// A small slice of Home drawn with the real Home card, so every choice
/// shows here exactly as it will on Home.
class _Preview extends StatelessWidget {
  const _Preview();

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Semantics(
      label: 'Preview of your Home',
      child: ExcludeSemantics(
        child: AscentCard.solid(
          key: const ValueKey('make_it_yours_preview'),
          color: t.canvas,
          padding: const EdgeInsets.only(top: AppSpace.s16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpace.s16),
                child: Text(
                  'PREVIEW',
                  style: AscentTextStyles.eyebrow.copyWith(
                    color: t.labelTertiary,
                  ),
                ),
              ),
              const SizedBox(height: AppSpace.s8),
              HomeRegion(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Up next',
                      style: AscentTextStyles.meta.copyWith(
                        color: t.labelSecondary,
                      ),
                    ),
                    const SizedBox(height: AppSpace.s4),
                    Text(
                      'Evening walk',
                      style: AscentTextStyles.nowTitle.copyWith(color: t.label),
                    ),
                    const SizedBox(height: AppSpace.s4),
                    Text(
                      '6:30 pm · 20 min',
                      style: AscentTextStyles.meta.copyWith(
                        color: t.labelTertiary,
                      ),
                    ),
                  ],
                ),
              ),
              HomeRegion(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(AppIcons.sparkleFill, size: 18, color: t.think),
                    const SizedBox(width: AppSpace.s12),
                    Expanded(
                      child: Text(
                        'Small steps still count. Write the plan, then rest.',
                        style: AscentTextStyles.thought.copyWith(
                          color: t.label,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
