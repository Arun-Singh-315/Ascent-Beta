import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/surface_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/calendar/special_occasion.dart';
import '../../core/database/app_database.dart';
import '../../core/features/feature_registry.dart';
import '../../core/finance/fin_merchants.dart';
import '../../core/providers/database_provider.dart';
import '../../core/providers/settings_provider.dart';
import '../../core/services/haptics.dart';
import '../../core/services/quick_capture_service.dart';
import '../../core/validation/input_validators.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/widgets/app_text_field.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_card.dart';
import '../../shared/widgets/ascent_sheet.dart';
import '../../shared/widgets/ascent_snack_bar.dart';
import '../../shared/widgets/voice_mic_button.dart';

const _donePrefix = 'morning_checkin_done_v1:';
const _moodPrefix = 'morning_checkin_mood_v1:';

String morningCheckInDayKey([DateTime? now]) =>
    DateFormat('yyyy-MM-dd').format(now ?? DateTime.now());

/// Opens the interactive Morning Check-In sheet from anywhere in Ascent.
Future<void> showMorningCheckIn(BuildContext context) {
  AscentHaptics.selectionClick();
  return showAscentSheet<void>(
    context: context,
    builder: (ctx) => _MorningCheckInBody(
      onFinished: () {
        if (ctx.mounted) Navigator.of(ctx).pop();
      },
    ),
  );
}

/// Full-screen route target (`/morning-checkin`) for out-of-app wake-up
/// notification taps and occasion banners.
class MorningCheckInScreen extends StatelessWidget {
  const MorningCheckInScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Scaffold(
      backgroundColor: t.canvas,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Padding(
              padding: const EdgeInsets.all(AppSpace.s16),
              child: AscentCard.solid(
                padding: const EdgeInsets.all(AppSpace.s20),
                child: _MorningCheckInBody(
                  onFinished: () {
                    if (context.canPop()) {
                      context.pop();
                    } else {
                      context.go('/home');
                    }
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

enum _EnergyLevel {
  fresh('Fresh', 'Ready for a good day', AppIcons.wbSunny),
  steady('Okay', 'Taking it step by step', AppIcons.spa),
  low('Low', 'Keep today light and gentle', AppIcons.bedtime);

  const _EnergyLevel(this.label, this.note, this.icon);
  final String label;
  final String note;
  final IconData icon;
}

class _MorningCheckInBody extends ConsumerStatefulWidget {
  const _MorningCheckInBody({required this.onFinished});
  final VoidCallback onFinished;

  @override
  ConsumerState<_MorningCheckInBody> createState() =>
      _MorningCheckInBodyState();
}

class _MorningCheckInBodyState extends ConsumerState<_MorningCheckInBody> {
  final _amountCtrl = TextEditingController();
  final _spendTitleCtrl = TextEditingController();
  final _intentionCtrl = TextEditingController();

  int _step = 0; // 0 mood, 1 water, 2 spend, 3 intention, 4 done
  _EnergyLevel? _energy;
  int _waterAddedMl = 0;
  int? _loggedMoneyAmount;
  String? _loggedMoneyTitle;
  String? _loggedIntention;
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _amountCtrl.dispose();
    _spendTitleCtrl.dispose();
    _intentionCtrl.dispose();
    super.dispose();
  }

  List<int> _visibleSteps(Set<AscentFeature> on) => [
    0,
    if (on.contains(AscentFeature.nourish)) 1,
    if (on.contains(AscentFeature.money)) 2,
    if (on.contains(AscentFeature.things)) 3,
  ];

  void _next(List<int> steps) {
    setState(() => _error = null);
    final idx = steps.indexOf(_step);
    if (idx < 0 || idx >= steps.length - 1) {
      _complete();
    } else {
      AscentHaptics.selectionClick();
      setState(() => _step = steps[idx + 1]);
    }
  }

  Future<void> _complete() async {
    AscentHaptics.lightImpact();
    try {
      final prefs = ref.read(sharedPreferencesProvider);
      final key = morningCheckInDayKey();
      await prefs.setBool('$_donePrefix$key', true);
      if (_energy != null) {
        await prefs.setString('$_moodPrefix$key', _energy!.name);
      }
    } catch (_) {}
    if (mounted) setState(() => _step = 4);
  }

  Future<void> _pourWater(int ml, List<int> steps) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await ref.read(waterDaoProvider).addWater(ml);
      AscentHaptics.lightImpact();
      if (!mounted) return;
      setState(() {
        _waterAddedMl += ml;
        _busy = false;
      });
      _next(steps);
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'Could not log water. Try again.';
        });
      }
    }
  }

  String _guessCategory(String title) {
    final lower = title.toLowerCase();
    if (RegExp(
      r'chai|tea|coffee|lunch|dinner|breakfast|food|snack|swiggy|zomato|cafe|meal',
    ).hasMatch(lower)) {
      return FinCategory.food;
    }
    if (RegExp(r'milk|veg|fruit|grocery|blinkit|zepto|mart').hasMatch(lower)) {
      return FinCategory.groceries;
    }
    if (RegExp(
      r'auto|cab|uber|ola|rapido|metro|bus|train|petrol|fuel',
    ).hasMatch(lower)) {
      return FinCategory.transport;
    }
    if (RegExp(r'med|pharmacy|doctor|clinic|lab').hasMatch(lower)) {
      return FinCategory.health;
    }
    if (RegExp(r'bill|recharge|wifi|electric|rent').hasMatch(lower)) {
      return FinCategory.bills;
    }
    return FinCategory.other;
  }

  Future<void> _saveSpend(List<int> steps) async {
    if (_busy) return;
    final rawAmt = _amountCtrl.text.trim();
    final rawTitle = _spendTitleCtrl.text.trim();
    if (rawAmt.isEmpty && rawTitle.isEmpty) {
      _next(steps);
      return;
    }
    final amtErr = validateAmount(rawAmt, field: 'Amount', min: 1);
    if (amtErr != null) {
      setState(() => _error = amtErr);
      return;
    }
    final title = rawTitle.isEmpty ? 'Quick expense' : rawTitle;
    final amount = double.parse(rawAmt.replaceAll(',', ''));
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(databaseProvider)
          .financeDao
          .insertTransaction(
            FinanceTransactionTableCompanion.insert(
              title: title,
              amount: amount,
              type: const Value('expense'),
              category: Value(_guessCategory(title)),
              date: DateTime.now(),
            ),
          );
      AscentHaptics.lightImpact();
      if (!mounted) return;
      setState(() {
        _loggedMoneyAmount = amount.round();
        _loggedMoneyTitle = title;
        _busy = false;
      });
      _next(steps);
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'Could not save expense. Try again.';
        });
      }
    }
  }

  Future<void> _saveIntention(
    List<int> steps,
    Set<AscentFeature> unlocked,
  ) async {
    if (_busy) return;
    final line = _intentionCtrl.text.trim();
    if (line.isEmpty) {
      _next(steps);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final drafts = parseQuickCapture(
        line,
        DateTime.now(),
        allowed: {
          CaptureKind.todo,
          CaptureKind.reminder,
          CaptureKind.timer,
          if (unlocked.contains(AscentFeature.mind)) CaptureKind.thought,
          if (unlocked.contains(AscentFeature.money)) CaptureKind.expense,
          if (unlocked.contains(AscentFeature.nourish)) CaptureKind.water,
        },
      );
      if (drafts.isEmpty) {
        setState(() {
          _busy = false;
          _error = 'Type a short task or thought first.';
        });
        return;
      }
      final svc = QuickCaptureService(ref.read(databaseProvider));
      await svc.save(
        drafts,
        requestId: 'morning_${DateTime.now().microsecondsSinceEpoch}',
      );
      AscentHaptics.lightImpact();
      if (!mounted) return;
      setState(() {
        _loggedIntention = line;
        _busy = false;
      });
      _next(steps);
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'Could not add that. Try a shorter line.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final assistant = ref.watch(assistantNameProvider);
    final profile = ref.watch(userProfileStreamProvider).value;
    final first = (profile?.name ?? '').trim().split(RegExp(r'\s+')).first;
    final unlocked = ref.watch(unlockedFeaturesProvider);
    final steps = _visibleSteps(unlocked);
    final now = DateTime.now();
    final occasion = specialOccasionFor(
      now,
      dateOfBirth: profile?.dateOfBirth,
      firstName: first,
    );

    final currentIdx = steps.indexOf(_step);
    final totalSteps = steps.length;
    final summaryParts = [
      if (_energy != null) 'Energy: ${_energy!.label}',
      if (_waterAddedMl > 0) '+$_waterAddedMl ml water',
      if (_loggedMoneyAmount != null)
        '₹$_loggedMoneyAmount · ${_loggedMoneyTitle ?? 'expense'}',
      if (_loggedIntention != null) 'Added: $_loggedIntention',
    ];

    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '$assistant · QUICK CHECK-IN'.toUpperCase(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AscentTextStyles.eyebrow.copyWith(color: t.action),
                    ),
                    if (_step != 4 && currentIdx >= 0) ...[
                      const SizedBox(height: 2),
                      Text(
                        'Step ${currentIdx + 1} of $totalSteps',
                        style: AscentTextStyles.meta.copyWith(
                          color: t.labelTertiary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              IconButton(
                key: const ValueKey('morning_checkin_close'),
                tooltip: 'Close',
                icon: Icon(AppIcons.close, color: t.labelSecondary),
                onPressed: () {
                  AscentHaptics.selectionClick();
                  widget.onFinished();
                },
              ),
            ],
          ),
          if (_step != 4 && totalSteps > 1) ...[
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: ((currentIdx + 1) / totalSteps).clamp(0.15, 1.0),
                minHeight: 4,
                backgroundColor: t.recessed,
                valueColor: AlwaysStoppedAnimation(t.action),
              ),
            ),
          ],
          const SizedBox(height: 18),
          if (_step == 0) ...[
            Text(
              occasion != null
                  ? occasion.title
                  : (first.isEmpty
                        ? 'Good morning'
                        : 'Good morning, ${first[0].toUpperCase()}${first.substring(1)}'),
              style: AscentTextStyles.section.copyWith(
                color: t.label,
                fontSize: 22,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'How are you feeling as you start today?',
              style: AscentTextStyles.body.copyWith(
                color: t.labelSecondary,
                fontSize: 15,
              ),
            ),
            const SizedBox(height: 16),
            for (final level in _EnergyLevel.values) ...[
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: InkWell(
                  key: ValueKey('morning_mood_${level.name}'),
                  borderRadius: BorderRadius.circular(14),
                  onTap: () {
                    AscentHaptics.selectionClick();
                    setState(() => _energy = level);
                    _next(steps);
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: _energy == level ? t.actionTint : t.recessed,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: _energy == level ? t.action : t.separator,
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          level.icon,
                          size: 20,
                          color: _energy == level ? t.action : t.labelSecondary,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                level.label,
                                style: AscentTextStyles.label.copyWith(
                                  color: t.label,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                level.note,
                                style: AscentTextStyles.meta.copyWith(
                                  color: t.labelSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Icon(
                          AppIcons.chevronRight,
                          size: 18,
                          color: t.labelTertiary,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 4),
            AscentButton.ghost(
              label: 'Skip',
              expanded: true,
              onPressed: () => _next(steps),
            ),
          ] else if (_step == 1) ...[
            Text(
              'Start with water',
              style: AscentTextStyles.section.copyWith(
                color: t.label,
                fontSize: 22,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'One tap logs your first glass right now.',
              style: AscentTextStyles.body.copyWith(
                color: t.labelSecondary,
                fontSize: 15,
              ),
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                Expanded(
                  child: AscentButton.primary(
                    key: const ValueKey('morning_water_250'),
                    label: '+250 ml',
                    icon: AppIcons.waterDrop,
                    loading: _busy,
                    onPressed: _busy ? null : () => _pourWater(250, steps),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: AscentButton.tonal(
                    key: const ValueKey('morning_water_500'),
                    label: '+500 ml',
                    icon: AppIcons.waterDrop,
                    onPressed: _busy ? null : () => _pourWater(500, steps),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            AscentButton.ghost(
              label: 'Already had water / Skip',
              expanded: true,
              onPressed: () => _next(steps),
            ),
          ] else if (_step == 2) ...[
            Text(
              'Any quick spend to log?',
              style: AscentTextStyles.section.copyWith(
                color: t.label,
                fontSize: 22,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Coffee, auto, milk, or anything from yesterday evening.',
              style: AscentTextStyles.body.copyWith(
                color: t.labelSecondary,
                fontSize: 15,
              ),
            ),
            const SizedBox(height: 16),
            AppTextField(
              key: const ValueKey('morning_spend_amount'),
              controller: _amountCtrl,
              labelText: 'Amount (₹)',
              hintText: 'e.g. 120',
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
              ],
            ),
            const SizedBox(height: 12),
            AppTextField(
              key: const ValueKey('morning_spend_title'),
              controller: _spendTitleCtrl,
              labelText: 'What for?',
              hintText: 'e.g. Tea, cab, groceries',
              textInputAction: TextInputAction.done,
              suffixIcon: VoiceMicButton(
                key: const ValueKey('morning_spend_mic'),
                controller: _spendTitleCtrl,
                tooltip: 'Dictate expense',
              ),
              onSubmitted: (_) => _saveSpend(steps),
            ),
            const SizedBox(height: 16),
            AscentButton.primary(
              key: const ValueKey('morning_spend_save'),
              label: 'Save & next',
              expanded: true,
              loading: _busy,
              onPressed: _busy ? null : () => _saveSpend(steps),
            ),
            const SizedBox(height: 8),
            AscentButton.ghost(
              label: 'Nothing spent',
              expanded: true,
              onPressed: () => _next(steps),
            ),
          ] else if (_step == 3) ...[
            Text(
              occasion != null && occasion.theme == OccasionTheme.newYear
                  ? 'One intention for ${now.year}'
                  : 'One thing for today',
              style: AscentTextStyles.section.copyWith(
                color: t.label,
                fontSize: 22,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Type naturally — I’ll route tasks, times, or reminders for you.',
              style: AscentTextStyles.body.copyWith(
                color: t.labelSecondary,
                fontSize: 15,
              ),
            ),
            const SizedBox(height: 16),
            AppTextField(
              key: const ValueKey('morning_intention_input'),
              controller: _intentionCtrl,
              labelText: 'Plan or thought',
              hintText: 'e.g. Morning walk at 7 am',
              textInputAction: TextInputAction.done,
              suffixIcon: VoiceMicButton(
                key: const ValueKey('morning_intention_mic'),
                controller: _intentionCtrl,
                tooltip: 'Dictate plan or thought',
              ),
              onSubmitted: (_) => _saveIntention(steps, unlocked),
            ),
            const SizedBox(height: 16),
            AscentButton.primary(
              key: const ValueKey('morning_intention_save'),
              label: 'Save & finish',
              expanded: true,
              loading: _busy,
              onPressed: _busy ? null : () => _saveIntention(steps, unlocked),
            ),
            const SizedBox(height: 8),
            AscentButton.ghost(
              label: 'Skip for now',
              expanded: true,
              onPressed: () => _next(steps),
            ),
          ] else ...[
            Center(
              child: Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: t.success.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Icon(AppIcons.checkCircle, size: 28, color: t.success),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              'All set for today',
              textAlign: TextAlign.center,
              style: AscentTextStyles.section.copyWith(
                color: t.label,
                fontSize: 22,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              summaryParts.isEmpty
                  ? 'You checked in. Have a calm day ahead.'
                  : summaryParts.join(' · '),
              textAlign: TextAlign.center,
              style: AscentTextStyles.body.copyWith(
                color: t.labelSecondary,
                fontSize: 14.5,
              ),
            ),
            const SizedBox(height: 20),
            AscentButton.primary(
              key: const ValueKey('morning_checkin_done'),
              label: 'Done',
              expanded: true,
              onPressed: () {
                widget.onFinished();
                if (summaryParts.isNotEmpty) {
                  AscentSnackBar.show(
                    context,
                    message: 'Morning check-in saved',
                    icon: AppIcons.checkCircle,
                  );
                }
              },
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(
              _error!,
              style: AscentTextStyles.meta.copyWith(color: t.danger),
            ),
          ],
        ],
      ),
    );
  }
}
