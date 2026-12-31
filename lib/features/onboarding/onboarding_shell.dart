import '../../core/services/haptics.dart';
import 'dart:math' as math;

import 'package:drift/drift.dart' as drift;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/calm_blue_palette.dart';
import '../../app/theme/surface_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/database/app_database.dart';
import '../../core/features/feature_registry.dart';
import '../../core/notifications/notification_service.dart';
import '../../core/providers/database_provider.dart';
import '../../core/providers/local_day_provider.dart';
import '../../core/providers/settings_provider.dart';
import '../../core/services/cosmic_profile_service.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/widgets/app_text_field.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_icon.dart';
import '../../shared/widgets/ascent_segmented_control.dart';
import '../home/widgets/home_unlock_next_card.dart';
import 'onboarding_art.dart';

const _pageCount = 5;

/// First run: five swipeable screens (docs/PRODUCT.md §1.2).
///
/// 1. Welcome: the logo reveal over a slow aurora.
/// 2. Name (required): a live greeting as you type.
/// 3. Birthday (required): a date wheel with your sign, age and countdown.
/// 4. Make it yours: the look (with a live phone) and starting features.
/// 5. You're set: a summary, optional reminders, Enter Ascent.
///
/// You swipe or use the buttons. Swiping past the name or birthday is
/// blocked until it is filled in, with a gentle shake and a hint.
class OnboardingShell extends ConsumerStatefulWidget {
  const OnboardingShell({super.key});

  @override
  ConsumerState<OnboardingShell> createState() => _OnboardingShellState();
}

class _OnboardingShellState extends ConsumerState<OnboardingShell>
    with SingleTickerProviderStateMixin {
  final _pages = PageController();
  final _name = TextEditingController();
  final _nameFocus = FocusNode();
  late final _shake = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
  );
  int _page = 0;
  bool _finishing = false;
  bool _nudged = false;
  bool _reminders = false;
  DateTime? _dob;
  final Set<AscentFeature> _picked = {...defaultStarterFeatures};

  @override
  void initState() {
    super.initState();
    _name.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _pages.dispose();
    _name.dispose();
    _nameFocus.dispose();
    _shake.dispose();
    super.dispose();
  }

  bool get _hasName => _name.text.trim().isNotEmpty;

  /// The furthest page you can reach: the name and birthday gate the rest.
  int get _reach => !_hasName
      ? 1
      : _dob == null
      ? 2
      : _pageCount - 1;

  void _go(int page) {
    AscentHaptics.selectionClick();
    FocusScope.of(context).unfocus();
    if (MediaQuery.disableAnimationsOf(context)) {
      _pages.jumpToPage(page);
    } else {
      _pages.animateToPage(
        page,
        duration: const Duration(milliseconds: 480),
        curve: Curves.easeOutCubic,
      );
    }
  }

  /// Tried to move on without the name or birthday: shake and say why.
  void _nudge() {
    AscentHaptics.mediumImpact();
    setState(() => _nudged = true);
    if (!MediaQuery.disableAnimationsOf(context)) _shake.forward(from: 0);
    if (_page == 1) _nameFocus.requestFocus();
  }

  void _next() {
    if (_page >= _reach && _page < _pageCount - 1) return _nudge();
    if (_page == _pageCount - 1) {
      _finish();
      return;
    }
    setState(() => _nudged = false);
    _go(_page + 1);
  }

  static String _titleCase(String s) => s
      .trim()
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .map((w) => '${w[0].toUpperCase()}${w.substring(1)}')
      .join(' ');

  Future<void> _askReminders() async {
    AscentHaptics.selectionClick();
    final granted = await NotificationService.instance.requestPermissions();
    if (mounted) setState(() => _reminders = granted);
  }

  Future<void> _finish() async {
    if (_finishing || !_hasName || _dob == null) return;
    setState(() => _finishing = true);
    AscentHaptics.lightImpact();
    final name = _titleCase(_name.text);
    try {
      final db = ref.read(databaseProvider);
      final existing = await db.userProfileDao.getProfile();
      await db.userProfileDao.upsertProfile(
        UserProfileTableCompanion(
          id: drift.Value(existing?.id ?? 1),
          name: drift.Value(name.length > 100 ? name.substring(0, 100) : name),
          dateOfBirth: drift.Value(_dob),
          onboardingComplete: const drift.Value(true),
          lastOpenedAt: drift.Value(DateTime.now()),
        ),
      );
      final prefs = ref.read(sharedPreferencesProvider);
      await ref
          .read(unlockedFeaturesProvider.notifier)
          .set(_picked.isEmpty ? defaultStarterFeatures : _picked);
      await prefs.setString(
        featuresStartedKey,
        ref.read(localDayProvider).toIso8601String(),
      );
      await prefs.setBool('ascent_quick_start_v1', true);
      await prefs.setBool('ascent_first_moment_pending_v1', true);
      await markOnboardingComplete(ref);
      if (!mounted) return;
      context.go(NotificationService.consumePendingDestination() ?? '/home');
    } catch (_) {
      if (mounted) setState(() => _finishing = false);
    }
  }

  String get _nextLabel => switch (_page) {
    0 => 'Get started',
    1 => _hasName ? 'Continue' : 'Add your name',
    2 => _dob == null ? 'Set your birthday' : 'Continue',
    3 => 'Continue',
    _ => 'Enter Ascent',
  };

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final bottom = MediaQuery.paddingOf(context).bottom;
    final pages = <Widget>[
      _WelcomePage(active: _page == 0),
      _NamePage(
        controller: _name,
        focus: _nameFocus,
        active: _page == 1,
        shake: _shake,
        nudged: _nudged && !_hasName,
        onDone: _next,
      ),
      _BirthdayPage(
        active: _page == 2,
        dob: _dob,
        shake: _shake,
        nudged: _nudged && _dob == null,
        onChanged: (d) => setState(() {
          _dob = d;
          _nudged = false;
        }),
      ),
      _LookPage(
        active: _page == 3,
        picked: _picked,
        onToggle: (f) => setState(() {
          AscentHaptics.selectionClick();
          _picked.contains(f) && _picked.length > 1
              ? _picked.remove(f)
              : _picked.add(f);
        }),
      ),
      _SetPage(
        active: _page == 4,
        name: _titleCase(_name.text),
        dob: _dob,
        features: _picked.length,
        reminders: _reminders,
        onReminders: _askReminders,
      ),
    ];

    return Scaffold(
      key: const ValueKey('onboarding'),
      backgroundColor: t.canvas,
      resizeToAvoidBottomInset: true,
      body: Stack(
        children: [
          const Positioned.fill(child: OnboardingAurora()),
          SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
                  child: _Dots(count: _pageCount, index: _page),
                ),
                Expanded(
                  // Pages past the gate are not built yet, so a forward
                  // swipe there just bounces; we shake and explain.
                  child: NotificationListener<OverscrollNotification>(
                    onNotification: (n) {
                      if (n.overscroll > 6 &&
                          _page == _reach &&
                          _reach < _pageCount - 1 &&
                          !_shake.isAnimating) {
                        _nudge();
                      }
                      return false;
                    },
                    child: PageView(
                      key: const ValueKey('onboarding_pages'),
                      controller: _pages,
                      physics: const BouncingScrollPhysics(),
                      onPageChanged: (p) {
                        AscentHaptics.selectionClick();
                        FocusScope.of(context).unfocus();
                        setState(() {
                          _page = p;
                          _nudged = false;
                        });
                      },
                      children: [
                        for (var i = 0; i <= _reach; i++)
                          _Parallax(
                            controller: _pages,
                            index: i,
                            child: pages[i],
                          ),
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    16,
                    8,
                    16,
                    16 + (bottom > 0 ? 0 : 8),
                  ),
                  child: Row(
                    children: [
                      // Back: one clear arrow button, from the second page.
                      AnimatedSwitcher(
                        duration: const Duration(milliseconds: 200),
                        child: _page == 0
                            ? const SizedBox.shrink()
                            : Padding(
                                padding: const EdgeInsets.only(right: 8),
                                child: AscentButton.secondary(
                                  key: const ValueKey('onboarding_back'),
                                  label: 'Back',
                                  icon: AppIcons.arrowBack,
                                  onPressed: _finishing
                                      ? null
                                      : () => _go(_page - 1),
                                ),
                              ),
                      ),
                      Expanded(
                        child: AscentButton.primary(
                          key: const ValueKey('onboarding_next'),
                          label: _nextLabel,
                          icon: _page == _pageCount - 1
                              ? AppIcons.check
                              : AppIcons.arrowForward,
                          iconAtEnd: true,
                          expanded: true,
                          loading: _finishing,
                          onPressed: _finishing ? null : _next,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// Pages -----------------------------------------------------------------------

/// A feature's glyph and colour, matching Home.
(AscentGlyph?, Color) _look(AscentTokens t, AscentFeature f) => switch (f) {
  AscentFeature.things => (AscentGlyph.things, t.action),
  AscentFeature.mind => (AscentGlyph.mind, t.think),
  AscentFeature.care => (AscentGlyph.medicine, t.care),
  AscentFeature.nourish => (AscentGlyph.life, t.water),
  AscentFeature.money => (AscentGlyph.money, t.money),
  AscentFeature.focus => (AscentGlyph.focus, t.focus),
  AscentFeature.travel => (AscentGlyph.travel, t.water),
  _ => (null, t.action),
};

class _Title extends StatelessWidget {
  const _Title(this.text, {this.center = false});
  final String text;
  final bool center;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Text(
      text,
      textAlign: center ? TextAlign.center : TextAlign.start,
      style: AscentTextStyles.greeting.copyWith(color: context.tokens.label),
    ),
  );
}

class _Lede extends StatelessWidget {
  const _Lede(this.text, {this.center = false});
  final String text;
  final bool center;

  @override
  Widget build(BuildContext context) => Text(
    text,
    textAlign: center ? TextAlign.center : TextAlign.start,
    style: AscentTextStyles.row.copyWith(
      color: context.tokens.labelSecondary,
      height: 1.45,
    ),
  );
}

class _WelcomePage extends StatelessWidget {
  const _WelcomePage({required this.active});
  final bool active;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final pillars = [
      (AscentGlyph.home, t.action, 'Today'),
      (AscentGlyph.things, t.action, 'Plan'),
      (AscentGlyph.mind, t.think, 'Think'),
      (AscentGlyph.life, t.care, 'Live'),
    ];
    return _PageBody(
      center: true,
      children: [
        const _Hero(child: Center(child: OnboardingLogoReveal(size: 84))),
        const SizedBox(height: AppSpace.s16),
        _Reveal(
          active: active,
          index: 1,
          child: const _Title('One calm place\nfor your day.', center: true),
        ),
        const SizedBox(height: AppSpace.s12),
        _Reveal(
          active: active,
          index: 2,
          child: const _Lede(
            'Plan, think and take care of yourself. '
            'Works offline and stays yours.',
            center: true,
          ),
        ),
        const SizedBox(height: AppSpace.s24),
        _Reveal(
          active: active,
          index: 3,
          child: Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (glyph, color, label) in pillars)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: t.surface.withValues(alpha: .7),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: t.separator),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AscentIcon(glyph, size: 16, color: color),
                      const SizedBox(width: 6),
                      Text(
                        label,
                        style: AscentTextStyles.meta.copyWith(
                          color: t.label,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

String _greeting(DateTime now) {
  final h = now.hour;
  if (h >= 5 && h < 12) return 'Good morning';
  if (h >= 12 && h < 17) return 'Good afternoon';
  if (h >= 17 && h < 21) return 'Good evening';
  return 'Good night';
}

class _NamePage extends ConsumerWidget {
  const _NamePage({
    required this.controller,
    required this.focus,
    required this.active,
    required this.shake,
    required this.nudged,
    required this.onDone,
  });
  final TextEditingController controller;
  final FocusNode focus;
  final bool active;
  final Animation<double> shake;
  final bool nudged;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final assistant = ref.watch(assistantNameProvider);
    final typed = controller.text.trim();
    final name = typed.isEmpty
        ? ''
        : '${typed[0].toUpperCase()}${typed.substring(1)}';
    return _PageBody(
      children: [
        _Hero(
          child: _GreetingPreview(
            text: name.isEmpty
                ? '${_greeting(DateTime.now())}.'
                : '${_greeting(DateTime.now())}, $name.',
            assistant: assistant,
          ),
        ),
        const SizedBox(height: AppSpace.s24),
        _Reveal(
          active: active,
          index: 1,
          child: const _Title('What’s your name?'),
        ),
        const SizedBox(height: AppSpace.s8),
        _Reveal(
          active: active,
          index: 2,
          child: const _Lede('So Ascent and your assistant can greet you.'),
        ),
        const SizedBox(height: AppSpace.s20),
        _Reveal(
          active: active,
          index: 3,
          child: _Shake(
            animation: shake,
            child: AppTextField(
              key: const ValueKey('onboarding_name'),
              controller: controller,
              focusNode: focus,
              hintText: 'e.g. Arun',
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.next,
              onSubmitted: (_) => onDone(),
            ),
          ),
        ),
        _Hint(show: nudged, text: 'Add your name to continue'),
      ],
    );
  }
}

/// The greeting as Home will show it, on the same navy panel.
class _GreetingPreview extends StatelessWidget {
  const _GreetingPreview({required this.text, required this.assistant});
  final String text, assistant;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: dark
              ? const [
                  CalmBluePalette.darkSummaryTop,
                  CalmBluePalette.darkSummaryBottom,
                ]
              : const [
                  CalmBluePalette.summaryTop,
                  CalmBluePalette.summaryBottom,
                ],
        ),
        border: dark ? Border.all(color: CalmBluePalette.summaryEdge) : null,
        boxShadow: dark
            ? null
            : const [
                BoxShadow(
                  color: CalmBluePalette.summaryShadow,
                  blurRadius: 24,
                  offset: Offset(0, 10),
                  spreadRadius: -12,
                ),
              ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AnimatedSwitcher(
            duration: Duration(
              milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 220,
            ),
            child: Text(
              text,
              key: ValueKey(text),
              style: AscentTextStyles.nowTitle.copyWith(
                color: CalmBluePalette.summaryInk,
              ),
            ),
          ),
          const SizedBox(height: 10),
          Container(height: 1, color: CalmBluePalette.summaryDivider),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.only(top: 1),
                child: AscentIcon(
                  AscentGlyph.riya,
                  size: 14,
                  color: CalmBluePalette.ringFocus,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '$assistant will greet you by name too.',
                  style: AscentTextStyles.meta.copyWith(
                    color: CalmBluePalette.summarySoft,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Sign, age and days to the next birthday, for [dob] on [today].
({ZodiacSignInfo sign, int age, int daysToGo}) birthdayFacts(
  DateTime dob,
  DateTime today,
) {
  final day = DateTime(today.year, today.month, today.day);
  var age = day.year - dob.year;
  if (day.month < dob.month || (day.month == dob.month && day.day < dob.day)) {
    age--;
  }
  var next = DateTime(day.year, dob.month, dob.day);
  if (next.isBefore(day)) next = DateTime(day.year + 1, dob.month, dob.day);
  return (
    sign: const CosmicProfileService().getZodiac(dob),
    age: age,
    daysToGo: next.difference(day).inDays,
  );
}

class _BirthdayPage extends StatelessWidget {
  const _BirthdayPage({
    required this.active,
    required this.dob,
    required this.shake,
    required this.nudged,
    required this.onChanged,
  });
  final bool active;
  final DateTime? dob;
  final Animation<double> shake;
  final bool nudged;
  final ValueChanged<DateTime> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final now = DateTime.now();
    final facts = dob == null ? null : birthdayFacts(dob!, now);
    final line = facts == null
        ? 'Turn the wheel to your birthday'
        : [
            facts.sign.name,
            '${facts.age} ${facts.age == 1 ? 'year' : 'years'}',
            facts.daysToGo == 0
                ? 'happy birthday!'
                : 'birthday in ${facts.daysToGo} '
                      '${facts.daysToGo == 1 ? 'day' : 'days'}',
          ].join(' · ');
    final ms = MediaQuery.disableAnimationsOf(context) ? 0 : 260;
    return _PageBody(
      children: [
        _Hero(
          child: Column(
            children: [
              AnimatedSwitcher(
                duration: Duration(milliseconds: ms),
                transitionBuilder: (child, a) => ScaleTransition(
                  scale: Tween(begin: .7, end: 1.0).animate(a),
                  child: FadeTransition(opacity: a, child: child),
                ),
                child: Container(
                  key: ValueKey(facts?.sign.name ?? 'none'),
                  width: 92,
                  height: 92,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: t.actionTint,
                    border: Border.all(color: t.separator),
                  ),
                  child: facts == null
                      ? Icon(AppIcons.cake, size: 40, color: t.action)
                      : Text(
                          facts.sign.symbol,
                          style: AscentTextStyles.greeting.copyWith(
                            fontFamily: 'AscentZodiacSymbols',
                            color: t.action,
                            height: 1,
                          ),
                        ),
                ),
              ),
              const SizedBox(height: AppSpace.s12),
              AnimatedSwitcher(
                duration: Duration(milliseconds: ms),
                child: Text(
                  line,
                  key: ValueKey(line),
                  textAlign: TextAlign.center,
                  style: AscentTextStyles.label.copyWith(
                    color: facts == null ? t.labelSecondary : t.label,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpace.s20),
        _Reveal(
          active: active,
          index: 1,
          child: const _Title('When’s your birthday?'),
        ),
        const SizedBox(height: AppSpace.s8),
        _Reveal(
          active: active,
          index: 2,
          child: const _Lede(
            'For birthday wishes and your sign. It stays on this phone.',
          ),
        ),
        const SizedBox(height: AppSpace.s16),
        _Reveal(
          active: active,
          index: 3,
          child: _Shake(
            animation: shake,
            child: Container(
              key: const ValueKey('onboarding_birthday'),
              height: 180,
              decoration: BoxDecoration(
                color: t.surface,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: nudged ? t.danger : t.separator),
              ),
              child: CupertinoTheme(
                data: CupertinoThemeData(
                  textTheme: CupertinoTextThemeData(
                    dateTimePickerTextStyle: AscentTextStyles.value.copyWith(
                      color: t.label,
                    ),
                  ),
                ),
                child: CupertinoDatePicker(
                  mode: CupertinoDatePickerMode.date,
                  dateOrder: DatePickerDateOrder.dmy,
                  initialDateTime: dob ?? DateTime(now.year - 25, 1, 1),
                  minimumYear: 1920,
                  maximumDate: now,
                  onDateTimeChanged: (d) {
                    AscentHaptics.selectionClick();
                    onChanged(DateTime(d.year, d.month, d.day));
                  },
                ),
              ),
            ),
          ),
        ),
        _Hint(show: nudged, text: 'Set your birthday to continue'),
      ],
    );
  }
}

class _LookPage extends ConsumerWidget {
  const _LookPage({
    required this.active,
    required this.picked,
    required this.onToggle,
  });
  final bool active;
  final Set<AscentFeature> picked;
  final ValueChanged<AscentFeature> onToggle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final mode = ref.watch(themeModeProvider);
    final dark = switch (mode) {
      ThemeMode.dark => true,
      ThemeMode.light => false,
      ThemeMode.system =>
        MediaQuery.platformBrightnessOf(context) == Brightness.dark,
    };
    final specs = featureSpecs.where((s) => s.id != AscentFeature.vault);
    return _PageBody(
      children: [
        _Reveal(active: active, index: 0, child: const _Title('Make it yours')),
        const SizedBox(height: AppSpace.s16),
        _Hero(
          child: Row(
            children: [
              OnboardingPhoneMock(dark: dark),
              const SizedBox(width: AppSpace.s16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Look',
                      style: AscentTextStyles.label.copyWith(color: t.label),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Change it any time in You.',
                      style: AscentTextStyles.meta.copyWith(
                        color: t.labelSecondary,
                      ),
                    ),
                    const SizedBox(height: AppSpace.s12),
                    AscentSegmentedControl<ThemeMode>(
                      key: const ValueKey('onboarding_mode'),
                      slim: true,
                      selected: mode,
                      onChanged: (m) {
                        AscentHaptics.selectionClick();
                        ref.read(themeModeProvider.notifier).setThemeMode(m);
                      },
                      segments: const [
                        AscentSegment(value: ThemeMode.system, label: 'Auto'),
                        AscentSegment(value: ThemeMode.light, label: 'Light'),
                        AscentSegment(value: ThemeMode.dark, label: 'Dark'),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpace.s24),
        _Reveal(
          active: active,
          index: 2,
          child: Text(
            'Start with',
            style: AscentTextStyles.label.copyWith(color: t.label),
          ),
        ),
        const SizedBox(height: 4),
        _Reveal(
          active: active,
          index: 3,
          child: Text(
            'Turn more on later from Home.',
            style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
          ),
        ),
        const SizedBox(height: AppSpace.s12),
        _Reveal(
          active: active,
          index: 4,
          child: LayoutBuilder(
            builder: (context, box) {
              final cols = box.maxWidth >= 300 ? 2 : 1;
              final w = (box.maxWidth - 10 * (cols - 1)) / cols;
              return Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final s in specs)
                    SizedBox(
                      width: w,
                      child: _FeatureCard(
                        spec: s,
                        selected: picked.contains(s.id),
                        onTap: () => onToggle(s.id),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

class _FeatureCard extends StatelessWidget {
  const _FeatureCard({
    required this.spec,
    required this.selected,
    required this.onTap,
  });
  final FeatureSpec spec;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final (glyph, color) = _look(t, spec.id);
    final d = Duration(
      milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 220,
    );
    return Semantics(
      button: true,
      selected: selected,
      label: '${spec.title}. ${spec.pitch}',
      excludeSemantics: true,
      child: AnimatedScale(
        scale: selected ? 1 : .97,
        duration: d,
        curve: Curves.easeOutBack,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            key: ValueKey('onboarding_pick_${spec.id.name}'),
            borderRadius: BorderRadius.circular(18),
            onTap: onTap,
            child: AnimatedContainer(
              duration: d,
              constraints: const BoxConstraints(minHeight: 72),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: selected ? color.withValues(alpha: .12) : t.surface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: selected ? color : t.separator),
              ),
              child: Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: .14),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: AscentIcon(
                      glyph ?? AscentGlyph.you,
                      size: 18,
                      color: color,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      spec.title,
                      style: AscentTextStyles.label.copyWith(color: t.label),
                    ),
                  ),
                  AnimatedSwitcher(
                    duration: d,
                    transitionBuilder: (c, a) =>
                        ScaleTransition(scale: a, child: c),
                    child: selected
                        ? Icon(
                            AppIcons.checkCircle,
                            key: const ValueKey('on'),
                            size: 22,
                            color: color,
                          )
                        : Icon(
                            AppIcons.add,
                            key: const ValueKey('off'),
                            size: 20,
                            color: t.labelTertiary,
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

class _SetPage extends ConsumerWidget {
  const _SetPage({
    required this.active,
    required this.name,
    required this.dob,
    required this.features,
    required this.reminders,
    required this.onReminders,
  });
  final bool active;
  final String name;
  final DateTime? dob;
  final int features;
  final bool reminders;
  final VoidCallback onReminders;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final mode = switch (ref.watch(themeModeProvider)) {
      ThemeMode.system => 'Auto',
      ThemeMode.light => 'Light',
      ThemeMode.dark => 'Dark',
    };
    final rows = [
      (AppIcons.person, 'Name', name),
      (
        AppIcons.cake,
        'Birthday',
        dob == null ? '–' : DateFormat('d MMMM y').format(dob!),
      ),
      (AppIcons.tune, 'Look', mode),
      (
        AppIcons.dashboard,
        'Starting with',
        '$features ${features == 1 ? 'feature' : 'features'}',
      ),
    ];
    return _PageBody(
      center: true,
      children: [
        if (active) const _Hero(child: Center(child: OnboardingCheck())),
        if (!active) const SizedBox(height: 88),
        const SizedBox(height: AppSpace.s16),
        _Reveal(
          active: active,
          index: 1,
          child: _Title(
            name.isEmpty
                ? 'You’re set.'
                : 'You’re set, ${name.split(' ').first}.',
            center: true,
          ),
        ),
        const SizedBox(height: AppSpace.s20),
        for (final (i, r) in rows.indexed)
          _Reveal(
            active: active,
            index: 2 + i,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Container(
                constraints: const BoxConstraints(minHeight: 48),
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: t.surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: t.separator),
                ),
                child: Row(
                  children: [
                    Icon(r.$1, size: 18, color: t.action),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        r.$2,
                        style: AscentTextStyles.meta.copyWith(
                          color: t.labelSecondary,
                        ),
                      ),
                    ),
                    Flexible(
                      child: Text(
                        r.$3,
                        textAlign: TextAlign.end,
                        style: AscentTextStyles.label.copyWith(color: t.label),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Icon(AppIcons.check, size: 16, color: t.success),
                  ],
                ),
              ),
            ),
          ),
        const SizedBox(height: AppSpace.s8),
        _Reveal(
          active: active,
          index: 6,
          child: Center(
            child: reminders
                ? Text(
                    'Reminders are on',
                    key: const ValueKey('onboarding_reminders_on'),
                    style: AscentTextStyles.meta.copyWith(color: t.success),
                  )
                : AscentButton.tonal(
                    key: const ValueKey('onboarding_reminders'),
                    label: 'Turn on reminders',
                    icon: AppIcons.notificationsNone,
                    compact: true,
                    onPressed: onReminders,
                  ),
          ),
        ),
      ],
    );
  }
}

// Pieces ----------------------------------------------------------------------

class _PageBody extends StatelessWidget {
  const _PageBody({required this.children, this.center = false});
  final List<Widget> children;
  final bool center;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 16),
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: math.max(0, box.maxHeight - 32)),
        child: Column(
          mainAxisAlignment: center
              ? MainAxisAlignment.center
              : MainAxisAlignment.start,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    ),
  );
}

/// The big graphic of a page; it moves at half speed while you swipe.
class _Hero extends StatelessWidget {
  const _Hero({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final offset = _ParallaxScope.of(context);
    final w = MediaQuery.sizeOf(context).width;
    return Transform.translate(
      offset: Offset(offset * w * .5, 0),
      child: Opacity(
        opacity: (1 - offset.abs() * 1.2).clamp(0.0, 1.0),
        child: child,
      ),
    );
  }
}

class _ParallaxScope extends InheritedWidget {
  const _ParallaxScope({required this.offset, required super.child});
  final double offset;

  static double of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_ParallaxScope>()?.offset ?? 0;

  @override
  bool updateShouldNotify(_ParallaxScope old) => old.offset != offset;
}

/// Tells a page how far it is from the centre (-1 … 1) while swiping.
class _Parallax extends StatelessWidget {
  const _Parallax({
    required this.controller,
    required this.index,
    required this.child,
  });
  final PageController controller;
  final int index;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) {
      return _ParallaxScope(offset: 0, child: child);
    }
    return AnimatedBuilder(
      animation: controller,
      child: child,
      builder: (context, child) {
        var page = index.toDouble();
        if (controller.hasClients && controller.position.hasContentDimensions) {
          page = controller.page ?? page;
        }
        return _ParallaxScope(
          offset: (page - index).clamp(-1.0, 1.0),
          child: child!,
        );
      },
    );
  }
}

/// A quick side-to-side shake (the "not yet" gesture).
class _Shake extends StatelessWidget {
  const _Shake({required this.animation, required this.child});
  final Animation<double> animation;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: animation,
    child: child,
    builder: (context, child) {
      final v = animation.value;
      final dx = math.sin(v * math.pi * 6) * 10 * (1 - v);
      return Transform.translate(offset: Offset(dx, 0), child: child);
    },
  );
}

class _Hint extends StatelessWidget {
  const _Hint({required this.show, required this.text});
  final bool show;
  final String text;

  @override
  Widget build(BuildContext context) => AnimatedSize(
    duration: const Duration(milliseconds: 200),
    child: show
        ? Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              text,
              key: const ValueKey('onboarding_hint'),
              style: AscentTextStyles.meta.copyWith(
                color: context.tokens.danger,
              ),
            ),
          )
        : const SizedBox(width: double.infinity),
  );
}

/// Fades and rises each element in, 60 ms apart, when its page is shown.
class _Reveal extends StatefulWidget {
  const _Reveal({
    required this.active,
    required this.index,
    required this.child,
  });
  final bool active;
  final int index;
  final Widget child;

  @override
  State<_Reveal> createState() => _RevealState();
}

class _RevealState extends State<_Reveal> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 520),
  );
  bool _started = false;

  void _maybeStart() {
    if (_started || !widget.active) return;
    _started = true;
    if (MediaQuery.disableAnimationsOf(context)) {
      _c.value = 1;
      return;
    }
    Future<void>.delayed(Duration(milliseconds: 60 * widget.index), () {
      if (mounted) _c.forward();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _maybeStart();
  }

  @override
  void didUpdateWidget(covariant _Reveal old) {
    super.didUpdateWidget(old);
    _maybeStart();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _c,
    child: widget.child,
    builder: (context, child) {
      final t = Curves.easeOutCubic.transform(_c.value);
      return Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, 14 * (1 - t)),
          child: child,
        ),
      );
    },
  );
}

class _Dots extends StatelessWidget {
  const _Dots({required this.count, required this.index});
  final int count;
  final int index;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Semantics(
      label: 'Step ${index + 1} of $count',
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (var i = 0; i < count; i++)
            AnimatedContainer(
              duration: Duration(
                milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 260,
              ),
              curve: Curves.easeOutCubic,
              margin: const EdgeInsets.symmetric(horizontal: 3),
              width: i == index ? 22 : 8,
              height: 8,
              decoration: BoxDecoration(
                color: i <= index ? t.actionFill : t.separator,
                borderRadius: BorderRadius.circular(999),
              ),
            ),
        ],
      ),
    );
  }
}
