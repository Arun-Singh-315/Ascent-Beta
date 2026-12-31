import 'workspace_lifecycle.dart';
import '../core/notifications/things_check_ins_provider.dart';
import '../core/health/health_providers.dart';
import '../core/security/app_lock_gate.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'router.dart';
import 'theme/app_theme.dart';
import 'theme/ascent_scroll_behavior.dart';
import 'theme/look_recipe.dart';
import 'theme/page_shades.dart';
import '../core/providers/settings_provider.dart';
import '../core/providers/appearance_provider.dart';
import '../core/providers/look_provider.dart' show lookProvider;
import '../core/services/haptics.dart';
import 'theme/text_styles.dart';
import '../core/notifications/pending_reminder_effects_provider.dart';
import '../core/travel/trip_follow.dart';
import '../features/home_widgets/home_widget_sync.dart';

/// Root application widget. Reads theme preference from [settingsProvider]
/// and builds a [MaterialApp.router] powered by [ascentRouter].
class AscentApp extends ConsumerWidget {
  const AscentApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(themeModeProvider);
    final look = ref.watch(appearanceProvider);
    final cards = ref.watch(lookProvider);
    AscentHaptics.choice = look.haptics;
    final serif = look.thoughtFont == ThoughtFont.book;
    if (AscentTextStyles.thoughtSerif != serif) {
      AscentTextStyles.thoughtSerif = serif;
      // Text styles are read at build time, so every screen already on
      // the stack builds once more to pick up the new typeface.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final root = WidgetsBinding.instance.rootElement;
        if (root != null) _rebuildAll(root);
      });
    }
    ref.watch(pendingReminderEffectsProvider);
    ref.watch(thingsCheckInsProvider);
    ref.watch(homeWidgetSyncProvider);
    ref.watch(healthWaterSyncProvider);
    // A trip being followed picks up again as soon as Ascent opens.
    ref.listen(tripFollowProvider, (_, _) {});

    return MaterialApp.router(
      title: 'Ascent',
      debugShowCheckedModeBanner: false,
      // One scroll feel everywhere: the soft bounce, no glow or stretch.
      scrollBehavior: const AscentScrollBehavior(),

      // Theme
      theme: AscentTheme.light(),
      darkTheme: AscentTheme.dark(),
      themeMode: themeMode,

      // Router
      routerConfig: ascentRouter,
      builder: (context, child) => PageShadeScope(
        shade: look.shade,
        child: GlassIntensityScope(
          intensity: look.glassIntensity,
          child: LookScope(
            look: cards,
            child: _Appearance(
              prefs: look,
              child: WorkspaceLifecycle(
                child: AppLockGate(child: child ?? const SizedBox.shrink()),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

void _rebuildAll(Element element) {
  element.markNeedsBuild();
  element.visitChildren(_rebuildAll);
}

/// Applies the person's text size and motion choices on top of the phone's.
class _Appearance extends StatelessWidget {
  const _Appearance({required this.prefs, required this.child});

  final AppearancePrefs prefs;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final factor = prefs.textSize.factor;
    return MediaQuery(
      data: mq.copyWith(
        textScaler: factor == 1
            ? mq.textScaler
            : TextScaler.linear(mq.textScaler.scale(14) / 14 * factor),
        disableAnimations: switch (prefs.motion) {
          MotionChoice.auto => mq.disableAnimations,
          MotionChoice.lively => false,
          MotionChoice.still => true,
        },
      ),
      child: child,
    );
  }
}
