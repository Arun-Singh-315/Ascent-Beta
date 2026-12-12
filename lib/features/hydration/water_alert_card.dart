import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/notifications/water_alerts.dart';
import '../../core/providers/database_provider.dart';
import '../../core/providers/settings_provider.dart';
import '../../core/services/haptics.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_card.dart';
import '../../shared/widgets/ascent_date_sheet.dart';
import '../../shared/widgets/ascent_segmented_control.dart';
import '../../shared/widgets/ascent_switch_row.dart';

String _hour(int h) {
  final x = h % 24;
  final ap = x < 12 ? 'am' : 'pm';
  final h12 = x % 12 == 0 ? 12 : x % 12;
  return '$h12 $ap';
}

/// Remind me to drink: on or off, how often, and waking hours. The alerts
/// come with Ascent closed, one interval after your last drink.
class WaterAlertCard extends ConsumerStatefulWidget {
  const WaterAlertCard({super.key});

  @override
  ConsumerState<WaterAlertCard> createState() => _WaterAlertCardState();
}

class _WaterAlertCardState extends ConsumerState<WaterAlertCard> {
  late WaterAlertSettings _s = WaterAlertSettings.read(
    ref.read(sharedPreferencesProvider),
  );

  Future<void> _save(WaterAlertSettings s) async {
    setState(() => _s = s);
    final p = ref.read(sharedPreferencesProvider);
    await p.setBool(WaterAlertSettings.onKey, s.on);
    await p.setInt(WaterAlertSettings.everyKey, s.every);
    await p.setInt(WaterAlertSettings.fromKey, s.from);
    await p.setInt(WaterAlertSettings.toKey, s.to);
    try {
      await WaterAlertSync(ref.read(databaseProvider)).sync();
    } catch (_) {
      // Saved; the next sync applies it.
    }
  }

  Future<void> _pickHour(bool start) async {
    final picked = await showAscentTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: start ? _s.from : _s.to % 24, minute: 0),
      helpText: start ? 'When do you wake up?' : 'When do you go to bed?',
    );
    if (picked == null || !mounted) return;
    AscentHaptics.selectionClick();
    final h = picked.hour;
    await _save(
      WaterAlertSettings(
        on: _s.on,
        every: _s.every,
        from: start ? h : _s.from,
        to: start ? _s.to : (h == 0 ? 24 : h),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return AscentCard.solid(
      key: const ValueKey('water_alerts'),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AscentSwitchRow(
            key: const ValueKey('water_alerts_on'),
            title: 'Remind me to drink',
            helper: 'Works with Ascent closed. Stops once you reach your goal.',
            value: _s.on,
            onChanged: (on) => _save(
              WaterAlertSettings(
                on: on,
                every: _s.every,
                from: _s.from,
                to: _s.to,
              ),
            ),
          ),
          if (_s.on) ...[
            const SizedBox(height: 8),
            AscentSegmentedControl<int>(
              key: const ValueKey('water_alerts_every'),
              segments: const [
                AscentSegment(value: 60, label: 'Every 1 h'),
                AscentSegment(value: 90, label: '1½ h'),
                AscentSegment(value: 120, label: '2 h'),
              ],
              selected: const [60, 90, 120].contains(_s.every) ? _s.every : 90,
              onChanged: (v) => _save(
                WaterAlertSettings(
                  on: _s.on,
                  every: v,
                  from: _s.from,
                  to: _s.to,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'While I’m awake',
                    style: AscentTextStyles.meta.copyWith(
                      color: t.labelSecondary,
                    ),
                  ),
                ),
                AscentButton.ghost(
                  key: const ValueKey('water_alerts_from'),
                  compact: true,
                  label: _hour(_s.from),
                  onPressed: () => _pickHour(true),
                ),
                Text(
                  '–',
                  style: AscentTextStyles.meta.copyWith(
                    color: t.labelSecondary,
                  ),
                ),
                AscentButton.ghost(
                  key: const ValueKey('water_alerts_to'),
                  compact: true,
                  label: _hour(_s.to),
                  onPressed: () => _pickHour(false),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
