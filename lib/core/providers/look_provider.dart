import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/look_recipe.dart';
import 'settings_provider.dart';

export '../../app/theme/look_recipe.dart' show HeroTone, LookRecipe;

/// Renamed when a new standard look is frozen, so an old try-out never
/// hides it.
const lookPreferenceKey = 'ascent_look_lab_v2';

/// The card look being tried in Design Lab. Saved, so a look can be lived
/// with for a day before it is chosen.
class LookNotifier extends Notifier<LookRecipe> {
  @override
  LookRecipe build() {
    final raw = ref
        .watch(sharedPreferencesProvider)
        .getString(lookPreferenceKey);
    if (raw == null) return LookRecipe.standard;
    try {
      return LookRecipe.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return LookRecipe.standard;
    }
  }

  Future<void> set(LookRecipe look) async {
    state = look;
    await ref
        .read(sharedPreferencesProvider)
        .setString(lookPreferenceKey, jsonEncode(look.toJson()));
  }
}

final lookProvider = NotifierProvider<LookNotifier, LookRecipe>(
  LookNotifier.new,
);
