import 'package:flutter/services.dart';

import '../providers/appearance_provider.dart';

/// Every haptic in Ascent goes through here, so the person's choice in
/// Make it yours (Full, Subtle, Off) applies everywhere at once.
///
/// Subtle turns every impact into the lightest tick.
class AscentHaptics {
  AscentHaptics._();

  /// Set by the app root from [appearanceProvider].
  static HapticsChoice choice = HapticsChoice.full;

  static Future<void> selectionClick() => choice == HapticsChoice.off
      ? Future.value()
      : HapticFeedback.selectionClick();

  static Future<void> lightImpact() => switch (choice) {
    HapticsChoice.off => Future.value(),
    HapticsChoice.subtle => HapticFeedback.selectionClick(),
    HapticsChoice.full => HapticFeedback.lightImpact(),
  };

  static Future<void> mediumImpact() => switch (choice) {
    HapticsChoice.off => Future.value(),
    HapticsChoice.subtle => HapticFeedback.selectionClick(),
    HapticsChoice.full => HapticFeedback.mediumImpact(),
  };

  static Future<void> heavyImpact() => switch (choice) {
    HapticsChoice.off => Future.value(),
    HapticsChoice.subtle => HapticFeedback.lightImpact(),
    HapticsChoice.full => HapticFeedback.heavyImpact(),
  };
}
