import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/ascent_tokens.dart';
import '../../../app/theme/text_styles.dart';
import '../../../core/providers/database_provider.dart';
import '../../../core/providers/local_day_provider.dart';
import '../../../core/services/haptics.dart';
import '../../../shared/icons/app_icons.dart';
import '../../../shared/widgets/ascent_button.dart';
import '../../../shared/widgets/ascent_icon.dart';
import '../../../shared/widgets/ascent_snack_bar.dart';
import '../../../shared/widgets/undo_snackbar.dart';
import '../../today/add_activity_sheet.dart';
import '../model/evening_wrap.dart';
import '../model/home_day_provider.dart';
import 'home_region.dart';

/// After 9 pm: the day in one line, and two ways to close it out, carrying
/// what's left to tomorrow (with Undo) and planning tomorrow.
class HomeWrapUpSection extends ConsumerStatefulWidget {
  const HomeWrapUpSection({super.key, this.now});

  /// For tests; the real clock otherwise.
  final DateTime? now;

  @override
  ConsumerState<HomeWrapUpSection> createState() => _HomeWrapUpState();
}

class _HomeWrapUpState extends ConsumerState<HomeWrapUpSection> {
  bool _moving = false;

  DateTime get _tomorrow {
    final n = widget.now ?? DateTime.now();
    return DateTime(n.year, n.month, n.day + 1);
  }

  Future<void> _carryOver(List<int> ids) async {
    if (_moving) return;
    setState(() => _moving = true);
    AscentHaptics.lightImpact();
    final dao = ref.read(taskDaoProvider);
    try {
      final moved = await dao.moveManyToDay(ids, _tomorrow);
      if (!mounted) return;
      final n = moved.length;
      showUndoSnackbar(
        context,
        message: 'Moved $n ${n == 1 ? 'thing' : 'things'} to tomorrow',
        onUndo: () => dao.restorePlannedDays(moved),
      );
    } catch (_) {
      if (mounted) {
        AscentSnackBar.error(
          context,
          message: 'Could not move your things. Nothing changed.',
        );
      }
    } finally {
      if (mounted) setState(() => _moving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(localHourProvider);
    final now = widget.now ?? DateTime.now();
    if (!isWrapUpTime(now)) return const SizedBox.shrink();
    final t = context.tokens;
    final wrap = EveningWrap.from(
      ref.watch(homeTodayListProvider),
      waterMl: ref.watch(todayWaterMlStreamProvider).value ?? 0,
    );
    final movable = wrap.movableTaskIds.length;
    return HomeRegion(
      key: const ValueKey('home_wrap_up'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          HomeRegionHeader(
            glyph: AscentGlyph.moon,
            title: 'Your day',
            count: wrap.line,
          ),
          const SizedBox(height: 10),
          Text(
            wrap.message,
            style: AscentTextStyles.row.copyWith(color: t.labelSecondary),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (movable > 0)
                AscentButton.tonal(
                  key: const ValueKey('home_wrap_up_carry'),
                  compact: true,
                  icon: AppIcons.nextPlan,
                  label: 'Move $movable to tomorrow',
                  loading: _moving,
                  onPressed: () => _carryOver(wrap.movableTaskIds),
                ),
              AscentButton.ghost(
                key: const ValueKey('home_wrap_up_plan'),
                compact: true,
                icon: AppIcons.add,
                label: 'Plan tomorrow',
                onPressed: () =>
                    AddActivitySheet.show(context, initialDate: _tomorrow),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
