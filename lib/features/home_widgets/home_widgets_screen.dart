import '../../core/services/haptics.dart';
import 'package:ascent/shared/icons/app_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_scaffold.dart';
import '../../shared/widgets/ascent_snack_bar.dart';
import '../../shared/widgets/grouped_list.dart';
import 'home_widget_pins.dart';

/// Pick a widget and put it on the phone's home screen in one tap: Android
/// shows its own "Add widget?" prompt. When the launcher can't, the steps to
/// add it by hand are shown instead.
class HomeWidgetsScreen extends ConsumerStatefulWidget {
  const HomeWidgetsScreen({super.key});

  @override
  ConsumerState<HomeWidgetsScreen> createState() => _HomeWidgetsScreenState();
}

class _HomeWidgetsScreenState extends ConsumerState<HomeWidgetsScreen> {
  bool? _canPin;
  Set<HomeWidgetKind> _placed = {};
  late final AppLifecycleListener _life;

  @override
  void initState() {
    super.initState();
    // The prompt is the launcher's; on coming back, see what got placed.
    _life = AppLifecycleListener(onResume: _load);
    _load();
  }

  @override
  void dispose() {
    _life.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final pins = ref.read(homeWidgetPinsProvider);
    final can = await pins.canPin();
    final placed = await pins.placed();
    if (!mounted) return;
    setState(() {
      _canPin = can;
      _placed = placed;
    });
  }

  Future<void> _add(HomeWidgetKind k) async {
    AscentHaptics.lightImpact();
    final ok = await ref.read(homeWidgetPinsProvider).pin(k);
    if (!mounted) return;
    if (!ok) {
      setState(() => _canPin = false);
      return;
    }
    AscentSnackBar.show(
      context,
      message: 'Tap Add on the prompt to place ${k.title}',
      icon: AppIcons.info,
    );
  }

  static IconData _icon(HomeWidgetKind k) => switch (k) {
    HomeWidgetKind.now => AppIcons.bolt,
    HomeWidgetKind.today => AppIcons.checklist,
    HomeWidgetKind.water => AppIcons.waterDrop,
    HomeWidgetKind.capture => AppIcons.add,
  };

  static Color _tint(AscentTokens t, HomeWidgetKind k) => switch (k) {
    HomeWidgetKind.water => t.water,
    HomeWidgetKind.capture => t.think,
    _ => t.action,
  };

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final can = _canPin;
    return AscentScaffold(
      title: 'Home screen widgets',
      showFeatureHelp: false,
      body: ListView(
        key: const ValueKey('widgets_list'),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Text(
            'See your day without opening Ascent. Pick one and it goes '
            'straight onto your home screen.',
            style: AscentTextStyles.row.copyWith(color: t.labelSecondary),
          ),
          const SizedBox(height: 16),
          GroupedList(
            rows: [
              for (final k in HomeWidgetKind.values)
                GroupedRow(
                  key: ValueKey('widget_${k.name}'),
                  leading: GroupedRow.tile(
                    context,
                    _icon(k),
                    color: _tint(t, k),
                  ),
                  title: k.title,
                  subtitle: '${k.description} · ${k.size}',
                  trailing: _placed.contains(k)
                      ? Semantics(
                          key: ValueKey('widget_on_${k.name}'),
                          label: 'On your home screen',
                          child: Icon(
                            AppIcons.checkCircle,
                            color: t.success,
                            size: 22,
                          ),
                        )
                      : can == true
                      ? AscentButton.tonal(
                          key: ValueKey('widget_add_${k.name}'),
                          label: 'Add',
                          compact: true,
                          onPressed: () => _add(k),
                        )
                      : null,
                ),
            ],
          ),
          if (can == false) ...[
            const SizedBox(height: 28),
            Text(
              'Add one by hand',
              style: AscentTextStyles.section.copyWith(color: t.label),
            ),
            const SizedBox(height: 8),
            for (final (i, step) in const [
              'Long-press an empty spot on your home screen.',
              'Tap Widgets.',
              'Find Ascent and pick a widget.',
              'Drag it where you want and let go.',
            ].indexed)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  '${i + 1}.  $step',
                  style: AscentTextStyles.row.copyWith(color: t.label),
                ),
              ),
          ],
          const SizedBox(height: 20),
          Text(
            'Widgets update whenever something changes in Ascent. If one '
            'looks behind, open the app once.',
            style: AscentTextStyles.meta.copyWith(color: t.labelTertiary),
          ),
        ],
      ),
    );
  }
}
