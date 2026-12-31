import '../../../core/services/haptics.dart';
import '../../calendar/your_days.dart';
import '../../tour/feature_tour.dart';
import '../../../shared/icons/app_icons.dart';
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../../app/theme/ascent_tokens.dart';
import '../../../app/theme/text_styles.dart';
import '../../../core/providers/appearance_provider.dart';
import '../../../core/providers/settings_provider.dart';
import '../../../core/providers/time_tracking_provider.dart';
import '../../../shared/widgets/ascent_icon.dart';
import '../../../core/providers/database_provider.dart';
import '../model/home_day_provider.dart';
import '../widgets/home_weather.dart';

/// Carries the app's true brightness inside Home's always-dark obsidian header
/// so [_ThemeToggle] always reflects and flips the real light/dark app theme.
class HomeAppBrightnessScope extends InheritedWidget {
  const HomeAppBrightnessScope({
    super.key,
    required this.dark,
    required super.child,
  });

  final bool dark;

  static bool of(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<HomeAppBrightnessScope>()
          ?.dark ??
      (Theme.of(context).brightness == Brightness.dark);

  @override
  bool updateShouldNotify(HomeAppBrightnessScope old) => old.dark != dark;
}

/// Home masthead: date and weather, theme toggle, avatar, then a quiet
/// hello over your name.
class HomeMasthead extends ConsumerWidget {
  const HomeMasthead({super.key, required this.name});
  final String name;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final period = ref.watch(homePeriodProvider);
    final now = DateTime.now();
    final first = name.trim().split(RegExp(r'\s+')).first;
    final big = first.isEmpty
        ? 'Your day'
        : '${first[0].toUpperCase()}${first.substring(1)}';
    final lines = mastheadLines(
      now,
      period: period,
      streak: ref.watch(currentStreakStreamProvider).value ?? 0,
    );
    return Column(
      key: const ValueKey('home_masthead'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            // The date is the way into the calendar: tap for Your days.
            Expanded(
              flex: 3,
              child: Align(
                alignment: Alignment.centerLeft,
                child: const TourTarget(id: 'home_date', child: _DateChip()),
              ),
            ),
            const _ThemeToggle(),
            const SizedBox(width: 6),
            _Avatar(initial: first.isEmpty ? null : first[0].toUpperCase()),
          ],
        ),
        const SizedBox(height: 14),
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Semantics(
                header: true,
                child: Column(
                  key: const ValueKey('home_headline'),
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _HeaderLines(lines: lines),
                    const SizedBox(height: 2),
                    Text(
                      big,
                      style: AscentTextStyles.greeting.copyWith(
                        color: t.label,
                        fontSize: 32,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.9,
                        height: 1.08,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            // The weather sits with the hello, where it has room.
            const _WeatherWord(),
          ],
        ),
      ],
    );
  }
}

/// Static crisp greeting line (no rotating ticker or ticking hours-left clock).
class _HeaderLines extends StatelessWidget {
  const _HeaderLines({required this.lines});
  final List<String> lines;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final line = lines.join(' · ');
    return Text(
      line,
      key: const ValueKey('home_header_lines'),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: AscentTextStyles.hello.copyWith(
        color: t.labelSecondary,
        fontSize: 14,
        fontWeight: FontWeight.w500,
        letterSpacing: 0.1,
        height: 1.35,
      ),
    );
  }
}

class _WeatherWord extends ConsumerWidget {
  const _WeatherWord();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final configured = weatherConfigured(ref.watch(sharedPreferencesProvider));
    final current =
        ref.watch(homeWeatherProvider).value?['current']
            as Map<String, dynamic>?;
    if (configured && current == null) return const SizedBox.shrink();
    final label = current == null
        ? 'Add weather'
        : '${(current['temperature_2m'] as num).round()}°';
    return Semantics(
      button: true,
      label: current == null ? 'Add weather' : 'Weather, $label',
      excludeSemantics: true,
      child: InkResponse(
        key: const ValueKey('home_weather'),
        radius: 24,
        onTap: () {
          AscentHaptics.selectionClick();
          showWeatherForecastSheet(context);
        },
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
          child: Center(
            widthFactor: 1,
            child: _HeaderBubble(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    AppIcons.wbSunny,
                    size: 14,
                    color: current == null ? t.action : t.warning,
                  ),
                  const SizedBox(width: 5),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AscentTextStyles.meta.copyWith(
                        color: current == null ? t.action : t.label,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The one look for the small things on the header's right: a soft
/// frosted bubble with a hairline, 32 tall, so they read as a set.
class _HeaderBubble extends StatelessWidget {
  const _HeaderBubble({required this.child, this.round = false});
  final Widget child;

  /// A circle (icon only) instead of a pill.
  final bool round;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Container(
      height: 32,
      width: round ? 32 : null,
      padding: round ? null : const EdgeInsets.symmetric(horizontal: 10),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: t.surface.withValues(alpha: .7),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: t.separator),
      ),
      child: child,
    );
  }
}

class _ThemeToggle extends ConsumerWidget {
  const _ThemeToggle();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final dark = HomeAppBrightnessScope.of(context);
    return Semantics(
      button: true,
      label: dark ? 'Switch to light' : 'Switch to dark',
      excludeSemantics: true,
      child: InkResponse(
        key: const ValueKey('home_theme_toggle'),
        radius: 22,
        onTap: () {
          AscentHaptics.selectionClick();
          ref
              .read(themeModeProvider.notifier)
              .setThemeMode(dark ? ThemeMode.light : ThemeMode.dark);
        },
        child: SizedBox(
          width: 44,
          height: 44,
          child: Center(
            child: _HeaderBubble(
              round: true,
              child: AscentIcon(
                dark ? AscentGlyph.sun : AscentGlyph.moon,
                size: 16,
                color: t.labelSecondary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar({required this.initial});
  final String? initial;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Semantics(
      button: true,
      label: 'Profile and settings',
      excludeSemantics: true,
      child: InkResponse(
        key: const ValueKey('home_profile_button'),
        radius: 22,
        onTap: () => context.push('/settings'),
        child: SizedBox(
          width: 44,
          height: 44,
          child: Center(
            child: Container(
              width: 32,
              height: 32,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: t.actionTint,
              ),
              child: initial == null
                  ? AscentIcon(AscentGlyph.you, size: 18, color: t.action)
                  : Text(
                      initial!,
                      style: AscentTextStyles.button.copyWith(
                        color: t.action,
                        fontSize: 14,
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The slim glass bar that replaces the masthead once you scroll past it:
/// "Today", progress, and tabs that follow the section you're in.
class HomeCompactBar extends ConsumerWidget {
  const HomeCompactBar({
    super.key,
    required this.tabs,
    required this.current,
    required this.onTab,
  });

  final List<String> tabs;
  final int current;
  final ValueChanged<int> onTab;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final intensity = GlassIntensityScope.of(context);
    final useBlur = intensity.sigma > 0 && !MediaQuery.highContrastOf(context);
    final list = ref.watch(homeTodayListProvider);
    final percent = ref.watch(homeSummaryProvider.select((s) => s.percent));
    final bar = Container(
      key: const ValueKey('home_compact_bar'),
      padding: EdgeInsets.fromLTRB(
        18,
        MediaQuery.paddingOf(context).top + 40,
        18,
        8,
      ),
      decoration: BoxDecoration(
        color: useBlur
            ? t.canvas.withValues(
                alpha: dark ? intensity.darkAlpha : intensity.lightAlpha,
              )
            : t.canvas,
        border: Border(
          bottom: BorderSide(
            color: dark && useBlur
                ? Colors.white.withValues(alpha: intensity.rimAlpha)
                : t.separator,
          ),
        ),
      ),
      child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Expanded(
                    child: Text(
                      'Today',
                      style: AscentTextStyles.section.copyWith(color: t.action),
                    ),
                  ),
                  if (list.total > 0)
                    Text(
                      '${list.done} of ${list.total} · ${percent ?? 0}%',
                      style: AscentTextStyles.meta.copyWith(
                        color: t.labelSecondary,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 7),
              ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: LinearProgressIndicator(
                  value: list.total == 0 ? 0 : list.done / list.total,
                  minHeight: 3,
                  backgroundColor: t.separator,
                  color: t.water,
                ),
              ),
              const SizedBox(height: 9),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final (i, name) in tabs.indexed) ...[
                      if (i > 0) const SizedBox(width: 6),
                      _Tab(
                        label: name,
                        selected: i == current,
                        onTap: () {
                          AscentHaptics.selectionClick();
                          onTab(i);
                        },
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        );
    if (!useBlur) return bar;
    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(
          sigmaX: intensity.sigma,
          sigmaY: intensity.sigma,
        ),
        child: bar,
      ),
    );
  }
}

class _Tab extends StatelessWidget {
  const _Tab({
    required this.label,
    required this.selected,
    required this.onTap,
  });
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Center(
            widthFactor: 1,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              height: 28,
              padding: const EdgeInsets.symmetric(horizontal: 11),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: selected ? t.actionTint : null,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: selected ? t.actionTint : t.separator,
                ),
              ),
              child: Text(
                label,
                style: AscentTextStyles.button.copyWith(
                  color: selected ? t.action : t.labelSecondary,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The frosted pill at the very top: a countdown to the next thing within
/// three hours. Hidden otherwise, and while a session runs: the live bar
/// at the bottom and the Now card already show it.
class HomeLivePill extends ConsumerWidget {
  const HomeLivePill({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final running = ref.watch(
      timeTrackingProvider.select(
        (s) => s.activeSession != null && (s.isRunning || s.isPaused),
      ),
    );
    if (running) return const SizedBox.shrink();
    final focus = ref.watch(homeDayProvider.select((d) => d.focus));
    final now = ref.watch(homeMinuteProvider).value ?? DateTime.now();
    final at = focus.activity?.scheduledTime;
    if (at == null || !at.isAfter(now)) return const SizedBox.shrink();
    final mins = at.difference(now).inMinutes;
    if (mins > 180) return const SizedBox.shrink();
    final when = mins < 60
        ? '$mins min'
        : '${mins ~/ 60} h ${mins % 60 == 0 ? '' : '${mins % 60} min'}'.trim();
    return _Pill(
      key: const ValueKey('home_live_pill'),
      label: focus.activity!.title,
      value: 'in $when',
      dot: context.tokens.warning,
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({
    super.key,
    required this.label,
    required this.value,
    required this.dot,
  });
  final String label, value;
  final Color dot;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Semantics(
      liveRegion: true,
      label: '$label $value',
      excludeSemantics: true,
      child: ExcludeSemantics(
        // No blur of its own: the compact bar is the one frosted thing on
        // Home, and two blurs cost a frame on a 120 Hz screen.
        child: Container(
          height: 30,
          constraints: BoxConstraints(
            maxWidth: MediaQuery.sizeOf(context).width - 120,
          ),
          padding: const EdgeInsets.fromLTRB(9, 0, 12, 0),
          decoration: BoxDecoration(
            color: t.canvas.withValues(alpha: .96),
            borderRadius: BorderRadius.circular(99),
            border: Border.all(color: t.separator),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
              ),
              const SizedBox(width: 7),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AscentTextStyles.button.copyWith(color: t.label),
                ),
              ),
              const SizedBox(width: 6),
              Text(
                value,
                style: AscentTextStyles.button.copyWith(
                  color: dot,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "Mon 30 Nov · 6 things" with a calendar mark: opens Your days.
class _DateChip extends StatelessWidget {
  const _DateChip();

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    // Just the date: how the day is going is one tap away (Your days).
    final label = DateFormat('EEE d MMM').format(DateTime.now());
    return Semantics(
      button: true,
      label: 'Open your calendar, $label',
      excludeSemantics: true,
      child: InkWell(
        key: const ValueKey('home_date'),
        borderRadius: BorderRadius.circular(999),
        onTap: () {
          AscentHaptics.selectionClick();
          showYourDays(context);
        },
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Center(
            widthFactor: 1,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              decoration: BoxDecoration(
                color: t.actionTint,
                borderRadius: BorderRadius.circular(999),
              ),
              child: LayoutBuilder(
                builder: (context, box) => Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(AppIcons.calendarMonth, size: 16, color: t.action),
                    // Very tight (narrow phone, huge text): the icon alone.
                    if (box.maxWidth >= 72) ...[
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AscentTextStyles.meta.copyWith(
                            color: t.action,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
