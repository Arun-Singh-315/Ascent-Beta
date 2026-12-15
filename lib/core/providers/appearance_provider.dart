import 'dart:convert';

import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/page_shades.dart';
import 'settings_provider.dart';

export '../../app/theme/page_shades.dart' show PageShade;

/// How big text is, on top of the phone's own text size.
enum TextSizeChoice {
  small('Small', 0.92),
  standard('Standard', 1.0),
  large('Large', 1.12);

  const TextSizeChoice(this.label, this.factor);
  final String label;
  final double factor;
}

/// How much things move. Auto follows the phone's reduce-motion setting.
enum MotionChoice {
  auto('Auto'),
  lively('Lively'),
  still('Still');

  const MotionChoice(this.label);
  final String label;
}

/// How strongly taps and completions are felt.
enum HapticsChoice {
  full('Full'),
  subtle('Subtle'),
  off('Off');

  const HapticsChoice(this.label);
  final String label;
}

/// The typeface thoughts are written in.
enum ThoughtFont {
  clean('Clean'),
  book('Book');

  const ThoughtFont(this.label);
  final String label;
}

/// The tab Ascent opens on.
enum StartScreen {
  home('Home', '/home'),
  things('Things', '/things'),
  mind('Mind', '/thought-wall');

  const StartScreen(this.label, this.route);
  final String label;
  final String route;
}

/// How much room Home's cards get.
enum HomeDensity {
  airy('Airy', padding: 20, gap: 32),
  balanced('Balanced', padding: 18, gap: 24),
  compact('Compact', padding: 14, gap: 14);

  const HomeDensity(this.label, {required this.padding, required this.gap});
  final String label;

  /// Inside a Home card.
  final double padding;

  /// Below a Home card.
  final double gap;
}

/// Everything a person can choose about how Ascent looks and feels: the
/// page's white shade, size, room, motion and touch.
class AppearancePrefs {
  const AppearancePrefs({
    this.textSize = TextSizeChoice.standard,
    this.motion = MotionChoice.auto,
    this.haptics = HapticsChoice.full,
    this.thoughtFont = ThoughtFont.clean,
    this.startScreen = StartScreen.home,
    this.density = HomeDensity.balanced,
    this.shade = PageShade.pearl,
  });

  final TextSizeChoice textSize;
  final MotionChoice motion;
  final HapticsChoice haptics;
  final ThoughtFont thoughtFont;
  final StartScreen startScreen;
  final HomeDensity density;

  /// The page background in light mode.
  final PageShade shade;

  bool get isDefault => mapEquals(toJson(), const AppearancePrefs().toJson());

  AppearancePrefs copyWith({
    TextSizeChoice? textSize,
    MotionChoice? motion,
    HapticsChoice? haptics,
    ThoughtFont? thoughtFont,
    StartScreen? startScreen,
    HomeDensity? density,
    PageShade? shade,
  }) => AppearancePrefs(
    textSize: textSize ?? this.textSize,
    motion: motion ?? this.motion,
    haptics: haptics ?? this.haptics,
    thoughtFont: thoughtFont ?? this.thoughtFont,
    startScreen: startScreen ?? this.startScreen,
    density: density ?? this.density,
    shade: shade ?? this.shade,
  );

  Map<String, String> toJson() => {
    'textSize': textSize.name,
    'motion': motion.name,
    'haptics': haptics.name,
    'thoughtFont': thoughtFont.name,
    'startScreen': startScreen.name,
    'density': density.name,
    'shade': shade.name,
  };

  static T _pick<T extends Enum>(List<T> values, Object? name, T fallback) =>
      values.firstWhere((v) => v.name == name, orElse: () => fallback);

  /// Unknown or missing values fall back to the defaults, one by one.
  factory AppearancePrefs.fromJson(Map<String, dynamic> json) {
    const d = AppearancePrefs();
    return AppearancePrefs(
      textSize: _pick(TextSizeChoice.values, json['textSize'], d.textSize),
      motion: _pick(MotionChoice.values, json['motion'], d.motion),
      haptics: _pick(HapticsChoice.values, json['haptics'], d.haptics),
      thoughtFont: _pick(
        ThoughtFont.values,
        json['thoughtFont'],
        d.thoughtFont,
      ),
      startScreen: _pick(
        StartScreen.values,
        json['startScreen'],
        d.startScreen,
      ),
      density: _pick(HomeDensity.values, json['density'], d.density),
      shade: _pick(PageShade.values, json['shade'], d.shade),
    );
  }
}

const appearancePreferenceKey = 'ascent_appearance_v1';

class AppearanceNotifier extends Notifier<AppearancePrefs> {
  @override
  AppearancePrefs build() {
    final raw = ref
        .watch(sharedPreferencesProvider)
        .getString(appearancePreferenceKey);
    if (raw == null) return const AppearancePrefs();
    try {
      return AppearancePrefs.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return const AppearancePrefs();
    }
  }

  Future<void> update(AppearancePrefs Function(AppearancePrefs) change) async {
    state = change(state);
    await ref
        .read(sharedPreferencesProvider)
        .setString(appearancePreferenceKey, jsonEncode(state.toJson()));
  }

  Future<void> reset() => update((_) => const AppearancePrefs());
}

final appearanceProvider =
    NotifierProvider<AppearanceNotifier, AppearancePrefs>(
      AppearanceNotifier.new,
    );
