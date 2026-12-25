import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/surface_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/promises/promise_meta.dart';
import '../../core/promises/promise_providers.dart';
import '../../core/promises/promise_service.dart';
import '../../core/services/haptics.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_snack_bar.dart';

/// Quiet, shame-free Night Review screen — reflects once at night on every
/// active promise (`Kept today` / `Struggled today` + optional private note).
class PromiseNightReviewScreen extends ConsumerStatefulWidget {
  const PromiseNightReviewScreen({super.key});

  @override
  ConsumerState<PromiseNightReviewScreen> createState() =>
      _PromiseNightReviewScreenState();
}

class _PromiseNightReviewScreenState
    extends ConsumerState<PromiseNightReviewScreen> {
  final Map<String, TextEditingController> _noteCtrls = {};
  final Set<String> _revealed = {};

  @override
  void dispose() {
    for (final c in _noteCtrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  TextEditingController _ctrlFor(String id, String initial) =>
      _noteCtrls.putIfAbsent(id, () => TextEditingController(text: initial));

  Future<void> _answer(PromiseView p, String result) async {
    AscentHaptics.lightImpact();
    final today = dayOf(DateTime.now());
    final note = _noteCtrls[p.id]?.text ?? '';
    await ref.read(promiseServiceProvider).checkIn(p.id, result, day: today);
    if (note.trim().isNotEmpty) {
      await ref.read(promiseMetaProvider(p.id).notifier).setNightNote(today, note);
    }
    if (mounted) {
      AscentSnackBar.show(
        context,
        message: result == 'kept' ? 'Kept tonight.' : 'Tomorrow is a fresh start.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final active = ref.watch(activePromisesProvider).value ?? const [];
    final today = dayOf(DateTime.now());
    final todayKey = promiseDayKey(today);

    return Scaffold(
      backgroundColor: t.canvas,
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              t.commit.withValues(alpha: dark ? 0.16 : 0.08),
              t.canvas,
              t.canvas,
            ],
            stops: const [0, 0.4, 1],
          ),
        ),
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 6, 12, 4),
                child: Row(
                  children: [
                    IconButton(
                      onPressed: () => Navigator.of(context).maybePop(),
                      icon: Icon(AppIcons.arrowBack, color: t.label),
                    ),
                    Expanded(
                      child: Text(
                        'Night review · ${DateFormat('EEE d MMM').format(today)}',
                        style: AscentTextStyles.cardTitle.copyWith(
                          color: t.label,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpace.s20,
                    AppSpace.s12,
                    AppSpace.s20,
                    AppSpace.s24,
                  ),
                  children: [
                    Text(
                      'How did you hold\nup today?',
                      style: AscentTextStyles.screenTitle.copyWith(
                        color: t.label,
                        fontSize: 28,
                        height: 1.12,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Be honest with yourself. No judgment — just a quiet check at the end of the day.',
                      style: AscentTextStyles.meta.copyWith(
                        color: t.labelSecondary,
                        fontSize: 13.2,
                        height: 1.38,
                      ),
                    ),
                    const SizedBox(height: 20),
                    if (active.isEmpty)
                      Text(
                        'No active promises tonight.',
                        style: AscentTextStyles.body.copyWith(
                          color: t.labelSecondary,
                        ),
                      )
                    else
                      for (final p in active) ...[
                        Builder(
                          builder: (_) {
                            final meta = ref.watch(promiseMetaProvider(p.id));
                            final isHidden =
                                meta.isLocked && !_revealed.contains(p.id);
                            final ctrl = _ctrlFor(
                              p.id,
                              meta.nightNotes[todayKey] ?? '',
                            );
                            final todayResult = p.progress.today;
                            return Container(
                              margin: const EdgeInsets.only(bottom: 14),
                              padding: const EdgeInsets.all(16),
                              decoration: BoxDecoration(
                                color: t.surface,
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(
                                  color: todayResult == 'kept'
                                      ? t.success.withValues(alpha: 0.6)
                                      : t.separator,
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          isHidden
                                              ? meta.safeLabel(p.title)
                                              : p.title,
                                          style: AscentTextStyles.cardTitle
                                              .copyWith(
                                                color: t.label,
                                                fontSize: 16.5,
                                                fontWeight: FontWeight.w700,
                                              ),
                                        ),
                                      ),
                                      if (meta.isLocked)
                                        TextButton(
                                          onPressed: () async {
                                            if (!isHidden) {
                                              setState(
                                                () => _revealed.remove(p.id),
                                              );
                                              return;
                                            }
                                            final ok =
                                                await ensurePromiseUnlocked(
                                                  context,
                                                  ref,
                                                );
                                            if (ok && mounted) {
                                              setState(
                                                () => _revealed.add(p.id),
                                              );
                                            }
                                          },
                                          child: Text(
                                            isHidden ? 'Reveal' : 'Hide',
                                          ),
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    p.progress.length == null
                                        ? 'Day ${p.progress.dayNumber} · Ongoing'
                                        : 'Day ${p.progress.dayNumber} of ${p.progress.length}',
                                    style: AscentTextStyles.meta.copyWith(
                                      color: t.labelSecondary,
                                      fontSize: 12,
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  TextField(
                                    controller: ctrl,
                                    minLines: 1,
                                    maxLines: 3,
                                    textCapitalization:
                                        TextCapitalization.sentences,
                                    style: AscentTextStyles.meta.copyWith(
                                      color: t.label,
                                      fontSize: 13.2,
                                    ),
                                    decoration: InputDecoration(
                                      hintText: 'Optional reflection for tonight…',
                                      isDense: true,
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: OutlinedButton(
                                          onPressed: () =>
                                              _answer(p, 'missed'),
                                          style: OutlinedButton.styleFrom(
                                            foregroundColor:
                                                todayResult == 'missed'
                                                ? t.warning
                                                : t.labelSecondary,
                                            side: BorderSide(
                                              color: todayResult == 'missed'
                                                  ? t.warning
                                                  : t.separator,
                                            ),
                                          ),
                                          child: Text(
                                            todayResult == 'missed'
                                                ? 'Struggled ✓'
                                                : 'Struggled',
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: AscentButton.primary(
                                          compact: true,
                                          label: todayResult == 'kept'
                                              ? 'Kept ✓'
                                              : 'Kept today',
                                          onPressed: () => _answer(p, 'kept'),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                      ],
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpace.s20,
                  8,
                  AppSpace.s20,
                  16,
                ),
                child: AscentButton.tonal(
                  expanded: true,
                  label: 'Done for tonight',
                  onPressed: () => Navigator.of(context).maybePop(),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
