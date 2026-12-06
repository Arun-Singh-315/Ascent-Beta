import 'workspace_lifecycle.dart';
import '../core/notifications/things_check_ins_provider.dart';
import '../core/health/health_providers.dart';
import '../core/security/app_lock_gate.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'router.dart';
import 'theme/app_theme.dart';
import 'theme/ascent_scroll_behavior.dart';
import '../core/providers/settings_provider.dart';
import '../core/notifications/pending_reminder_effects_provider.dart';
import '../features/home_widgets/home_widget_sync.dart';

/// Root application widget. Reads theme preference from [settingsProvider]
/// and builds a [MaterialApp.router] powered by [ascentRouter].
class AscentApp extends ConsumerWidget {
  const AscentApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(themeModeProvider);
    ref.watch(pendingReminderEffectsProvider);
    ref.watch(thingsCheckInsProvider);
    ref.watch(homeWidgetSyncProvider);
    ref.watch(healthWaterSyncProvider);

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
      builder: (context, child) => WorkspaceLifecycle(
        child: AppLockGate(child: child ?? const SizedBox.shrink()),
      ),
    );
  }
}
