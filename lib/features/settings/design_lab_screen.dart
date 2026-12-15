import 'package:flutter/foundation.dart' show kReleaseMode;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_navigation.dart';
import '../../app/theme/app_theme.dart';
import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/calm_blue_palette.dart';
import '../../app/theme/surface_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/providers/appearance_provider.dart';
import '../../core/providers/look_provider.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/widgets/app_chip.dart';
import '../../shared/widgets/ascent_backdrop.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_icon.dart';
import '../../shared/widgets/ascent_scaffold.dart';
import '../../shared/widgets/ascent_segmented_control.dart';
import '../../shared/widgets/ascent_small_button.dart';
import '../../shared/widgets/ascent_snack_bar.dart';
import '../../shared/widgets/ascent_stepper.dart';
import '../../shared/widgets/empty_state.dart';
import '../home/v7/home_region.dart';
import 'widgets/notification_samples.dart';

/// Design Lab: pick how Ascent's cards look, on the real phone. The top
/// half shows every kind of card in light or dark; the bottom half holds
/// the knobs. Every change is live on Home too. Left out of release builds;
/// it goes away once the look is chosen and frozen.
class DesignLabScreen extends ConsumerStatefulWidget {
  const DesignLabScreen({super.key});

  static const route = '/design-lab';

  /// Whether this build offers the lab.
  static const available = !kReleaseMode;

  @override
  ConsumerState<DesignLabScreen> createState() => _DesignLabScreenState();
}

class _DesignLabScreenState extends ConsumerState<DesignLabScreen> {
  bool? _dark;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final look = ref.watch(lookProvider);
    final shade = ref.watch(appearanceProvider.select((a) => a.shade));
    final set = ref.read(lookProvider.notifier).set;
    final dark = _dark ?? Theme.of(context).brightness == Brightness.dark;

    Widget step(
      String id,
      String title,
      String value, {
      required LookRecipe? less,
      required LookRecipe? more,
    }) => Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.s8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: AscentTextStyles.label.copyWith(color: t.label),
            ),
          ),
          Text(
            value,
            key: ValueKey('lab_${id}_value'),
            style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
          ),
          const SizedBox(width: AppSpace.s12),
          AscentStepper(
            lessKey: ValueKey('lab_${id}_less'),
            moreKey: ValueKey('lab_${id}_more'),
            lessLabel: 'Less: $title',
            moreLabel: 'More: $title',
            onLess: less == null ? null : () => set(less),
            onMore: more == null ? null : () => set(more),
          ),
        ],
      ),
    );

    // One tenth at a time, without floating-point dust.
    double tenth(double v, int by) => ((v * 10).round() + by) / 10;

    Widget heading(String text) => Padding(
      padding: const EdgeInsets.only(top: AppSpace.s12, bottom: AppSpace.s8),
      child: Text(
        text,
        style: AscentTextStyles.meta.copyWith(color: t.labelTertiary),
      ),
    );

    return AscentScaffold(
      title: 'Design Lab',
      showFeatureHelp: false,
      body: Column(
        children: [
          Expanded(
            flex: 5,
            child: Theme(
              data: dark ? AscentTheme.dark() : AscentTheme.light(),
              child: const AscentBackdrop(
                tone: BackdropTone.homeWhite,
                child: _Samples(),
              ),
            ),
          ),
          Divider(height: 1, thickness: 1, color: t.separator),
          Expanded(
            flex: 4,
            child: ListView(
              key: const ValueKey('lab_knobs'),
              padding: const EdgeInsets.fromLTRB(
                AppSpace.s16,
                AppSpace.s12,
                AppSpace.s16,
                AppSpace.s24,
              ),
              children: [
                AscentSegmentedControl<bool>(
                  key: const ValueKey('lab_mode'),
                  segments: const [
                    AscentSegment(
                      key: ValueKey('lab_light'),
                      value: false,
                      label: 'Light',
                    ),
                    AscentSegment(
                      key: ValueKey('lab_dark'),
                      value: true,
                      label: 'Dark',
                    ),
                  ],
                  selected: dark,
                  onChanged: (v) => setState(() => _dark = v),
                ),
                heading('Start from'),
                Wrap(
                  spacing: AppSpace.s8,
                  runSpacing: AppSpace.s8,
                  children: [
                    for (final p in LookRecipe.presets.entries)
                      AppChip(
                        key: ValueKey('lab_preset_${p.key}'),
                        label: p.key,
                        isSelected: p.value == look,
                        onTap: () => set(p.value),
                      ),
                  ],
                ),
                heading('Top card'),
                Wrap(
                  spacing: AppSpace.s8,
                  runSpacing: AppSpace.s8,
                  children: [
                    for (final h in HeroTone.values)
                      AppChip(
                        key: ValueKey('lab_hero_${h.name}'),
                        label: h.label,
                        isSelected: h == look.hero,
                        onTap: () => set(look.copyWith(hero: h)),
                      ),
                  ],
                ),
                heading('Page'),
                Wrap(
                  spacing: AppSpace.s8,
                  runSpacing: AppSpace.s8,
                  children: [
                    for (final s in PageShade.values)
                      AppChip(
                        key: ValueKey('lab_shade_${s.name}'),
                        label: s.label,
                        isSelected: s == shade,
                        onTap: () => ref
                            .read(appearanceProvider.notifier)
                            .update((a) => a.copyWith(shade: s)),
                      ),
                  ],
                ),
                heading('Cards'),
                step(
                  'radius',
                  'Roundness',
                  '${look.radius.round()}',
                  less: look.radius <= 12
                      ? null
                      : look.copyWith(radius: look.radius - 2),
                  more: look.radius >= 32
                      ? null
                      : look.copyWith(radius: look.radius + 2),
                ),
                step(
                  'edge',
                  'Border',
                  look.edge <= 0 ? 'None' : '${(look.edge * 100).round()}%',
                  less: look.edge <= 0
                      ? null
                      : look.copyWith(edge: tenth(look.edge, -1)),
                  more: look.edge >= 1
                      ? null
                      : look.copyWith(edge: tenth(look.edge, 1)),
                ),
                step(
                  'shadow',
                  'Lift',
                  look.shadow <= 0 ? 'Flat' : '${(look.shadow * 100).round()}%',
                  less: look.shadow <= 0
                      ? null
                      : look.copyWith(shadow: tenth(look.shadow, -1)),
                  more: look.shadow >= 1
                      ? null
                      : look.copyWith(shadow: tenth(look.shadow, 1)),
                ),
                heading('Notifications'),
                const NotificationSamples(),
                const SizedBox(height: AppSpace.s12),
                AscentButton.primary(
                  key: const ValueKey('lab_see_home'),
                  label: 'See it on Home',
                  onPressed: () => context.open(AscentTabs.home),
                ),
                const SizedBox(height: AppSpace.s8),
                AscentButton.tonal(
                  key: const ValueKey('lab_copy'),
                  label: 'Copy this look',
                  onPressed: () async {
                    await Clipboard.setData(
                      ClipboardData(
                        text: '${look.toDart()}, page: ${shade.label}',
                      ),
                    );
                    if (context.mounted) {
                      AscentSnackBar.success(
                        context,
                        message: 'Copied. Paste it in the chat.',
                      );
                    }
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Every kind of card and control, drawn with the look being tried.
class _Samples extends StatelessWidget {
  const _Samples();

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    Text line(String s, TextStyle style, Color c) =>
        Text(s, style: style.copyWith(color: c));

    Widget row(String time, String name, String note, {Widget? trailing}) =>
        Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpace.s12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    line(name, AscentTextStyles.row, t.label),
                    line(
                      '$time · $note',
                      AscentTextStyles.meta,
                      t.labelTertiary,
                    ),
                  ],
                ),
              ),
              ?trailing,
            ],
          ),
        );

    return ListView(
      key: const ValueKey('lab_samples'),
      padding: const EdgeInsets.symmetric(vertical: AppSpace.s16),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpace.s16,
            0,
            AppSpace.s16,
            AppSpace.s24,
          ),
          child: Container(
            key: const ValueKey('lab_hero'),
            decoration: homeTopCardDecoration(context),
            padding: const EdgeInsets.all(AppSpace.s20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                line(
                  'Up next · 6:30 pm',
                  AscentTextStyles.meta,
                  CalmBluePalette.onTopLabelTertiary,
                ),
                const SizedBox(height: AppSpace.s4),
                line(
                  'Evening walk',
                  AscentTextStyles.nowTitle,
                  CalmBluePalette.onAction,
                ),
                const SizedBox(height: AppSpace.s4),
                line(
                  '20 min · then Read 10 pages',
                  AscentTextStyles.meta,
                  CalmBluePalette.onTopLabelSecondary,
                ),
              ],
            ),
          ),
        ),
        HomeRegion(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              HomeRegionHeader(
                glyph: AscentGlyph.things,
                title: 'Today',
                trailing: AscentSmallButton.ghost(
                  label: 'See all',
                  onPressed: () {},
                ),
              ),
              row(
                '6:00 pm',
                'Call mom',
                'Reminder',
                trailing: AscentSmallButton.filled(
                  label: 'Call',
                  onPressed: () {},
                ),
              ),
              Divider(height: 1, thickness: 1, color: t.separator),
              row(
                '9:00 pm',
                'Vitamin D3',
                '1 tablet',
                trailing: AscentSmallButton.ghost(
                  label: 'Later',
                  onPressed: () {},
                ),
              ),
            ],
          ),
        ),
        HomeRegion(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(AppIcons.notificationsActive, size: 20, color: t.action),
              const SizedBox(width: AppSpace.s12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    line(
                      'A notification',
                      AscentTextStyles.eyebrow,
                      t.labelTertiary,
                    ),
                    const SizedBox(height: AppSpace.s4),
                    line('3 medicines now', AscentTextStyles.label, t.label),
                    line(
                      'Vitamin D3 · 1 tablet\nZinc · 1 tablet\nIron · 1 capsule',
                      AscentTextStyles.meta,
                      t.labelSecondary,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        HomeRegion(
          child: EmptyState(
            icon: AppIcons.event,
            title: 'Your day is wide open',
            subtitle: 'Add one small thing to begin.',
            actionLabel: 'Add a thing',
            onAction: () {},
          ),
        ),
      ],
    );
  }
}
