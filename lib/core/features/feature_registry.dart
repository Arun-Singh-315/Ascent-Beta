import 'package:ascent/shared/icons/app_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/settings_provider.dart';

/// The features a person can switch on. Each one declares, in one place,
/// everything other surfaces need: name, pitch, icon, route and the routes it
/// owns. Home tiles and sections, shortcuts, onboarding and the "Unlock next"
/// card all read this registry instead of keeping their own lists.
enum AscentFeature { things, mind, care, nourish, money, focus, vault, travel }

@immutable
class FeatureSpec {
  const FeatureSpec({
    required this.id,
    required this.title,
    required this.pick,
    required this.pitch,
    required this.icon,
    required this.route,
    required this.tintId,
    required this.routes,
    this.starter = true,
  });

  final AscentFeature id;

  /// Name used in lists and tiles ("Things").
  final String title;

  /// First-person label for the onboarding picker ("Plan my day").
  final String pick;

  /// One line on why it is worth turning on.
  final String pitch;
  final IconData icon;

  /// Main screen.
  final String route;

  /// Pillar tint id for `BrandPalette.pillarTint`.
  final String tintId;

  /// Every route this feature owns, for gating shortcuts.
  final Set<String> routes;

  /// Offered on the onboarding "Your first two" screen.
  final bool starter;
}

const featureSpecs = <FeatureSpec>[
  FeatureSpec(
    id: AscentFeature.things,
    title: 'Ascent Day',
    pick: 'Plan my day',
    pitch: 'To-dos, timed activities, plans and promises in one list.',
    icon: AppIcons.checklist,
    route: '/things',
    tintId: 'things',
    routes: {
      '/things',
      '/your-plans',
      '/reminders',
      '/plans',
      '/calendar',
      '/promises',
    },
  ),
  FeatureSpec(
    id: AscentFeature.mind,
    title: 'Ascent Mind',
    pick: 'Capture thoughts',
    pitch: 'A calm wall for ideas, notes and checklists.',
    icon: AppIcons.bubbleChart,
    route: '/thought-wall',
    tintId: 'mind',
    routes: {'/thought-wall'},
  ),
  FeatureSpec(
    id: AscentFeature.care,
    title: 'Ascent Care',
    pick: 'Manage my care plan',
    pitch: 'Care Plan, doses, health records and doctor prep.',
    icon: AppIcons.medication,
    route: '/medicine',
    tintId: 'health',
    routes: {'/medicine', '/health'},
  ),
  FeatureSpec(
    id: AscentFeature.nourish,
    title: 'Ascent Nourish',
    pick: 'Eat & hydrate better',
    pitch: 'Fruits, fresh juice, water and daily healthy habits.',
    icon: AppIcons.eco,
    route: '/nourish',
    tintId: 'health',
    routes: {'/nourish', '/hydration'},
  ),
  FeatureSpec(
    id: AscentFeature.money,
    title: 'Ascent Money',
    pick: 'Track money',
    pitch: 'See where today’s money went.',
    icon: AppIcons.accountBalanceWallet,
    route: '/money',
    tintId: 'money',
    routes: {'/money'},
  ),
  FeatureSpec(
    id: AscentFeature.focus,
    title: 'Ascent Focus',
    pick: 'Focus better',
    pitch: 'Timed focus sessions that build a gentle streak.',
    icon: AppIcons.timer,
    route: '/focus',
    tintId: 'focus',
    routes: {'/focus'},
    starter: false,
  ),
  FeatureSpec(
    id: AscentFeature.vault,
    title: 'Ascent Vault',
    pick: 'Keep things safe',
    pitch: 'Cards, IDs and notes, locked on this device.',
    icon: AppIcons.lockOutline,
    route: '/vault',
    tintId: 'assistant',
    routes: {'/vault'},
    starter: false,
  ),
  FeatureSpec(
    id: AscentFeature.travel,
    title: 'Ascent Travel',
    pick: 'Remember my trips',
    pitch: 'Tap I’m here anywhere; split bills and keep photos by place.',
    icon: AppIcons.luggage,
    route: '/travel',
    tintId: 'travel',
    routes: {'/travel'},
    starter: false,
  ),
];

FeatureSpec specOf(AscentFeature f) =>
    featureSpecs.firstWhere((s) => s.id == f);

/// The feature that owns [route], or null for routes every user has.
AscentFeature? featureForRoute(String route) {
  final path = Uri.parse(route).path;
  for (final s in featureSpecs) {
    if (s.routes.any((r) => path == r || path.startsWith('$r/'))) return s.id;
  }
  return null;
}

/// What a new person gets when they skip the picker.
const defaultStarterFeatures = {AscentFeature.things, AscentFeature.mind};

const unlockedFeaturesKey = 'ascent_unlocked_features_v1';
const _nourishExplicitLockKey = 'ascent_nourish_explicit_lock_v1';

/// Features switched on for this person. People who installed Ascent before
/// gating existed have no stored value and keep everything. Existing users who
/// had `care` unlocked before Nourish split out from medical Care also keep
/// `nourish` (Water + healthy fuel) automatically unless they explicitly lock it.
class UnlockedFeaturesNotifier extends Notifier<Set<AscentFeature>> {
  @override
  Set<AscentFeature> build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    final stored = prefs.getStringList(unlockedFeaturesKey);
    if (stored == null) return AscentFeature.values.toSet();
    final set = {
      for (final name in stored)
        ...AscentFeature.values.where((f) => f.name == name),
    };
    if (set.contains(AscentFeature.care) &&
        !set.contains(AscentFeature.nourish) &&
        !(prefs.getBool(_nourishExplicitLockKey) ?? false)) {
      set.add(AscentFeature.nourish);
    }
    return set;
  }

  Future<void> set(Set<AscentFeature> features) async {
    state = Set.unmodifiable(features);
    await ref.read(sharedPreferencesProvider).setStringList(
      unlockedFeaturesKey,
      [
        for (final f in AscentFeature.values)
          if (features.contains(f)) f.name,
      ],
    );
  }

  Future<void> unlock(AscentFeature f) async {
    if (f == AscentFeature.nourish) {
      await ref
          .read(sharedPreferencesProvider)
          .setBool(_nourishExplicitLockKey, false);
    }
    await set({...state, f});
  }

  Future<void> lock(AscentFeature f) async {
    if (f == AscentFeature.nourish) {
      await ref
          .read(sharedPreferencesProvider)
          .setBool(_nourishExplicitLockKey, true);
    }
    await set({...state}..remove(f));
  }
}

final unlockedFeaturesProvider =
    NotifierProvider<UnlockedFeaturesNotifier, Set<AscentFeature>>(
      UnlockedFeaturesNotifier.new,
    );

/// The next feature to suggest, in registry order, or null when all are on.
AscentFeature? nextLockedFeature(Set<AscentFeature> unlocked) {
  for (final s in featureSpecs) {
    if (!unlocked.contains(s.id)) return s.id;
  }
  return null;
}
