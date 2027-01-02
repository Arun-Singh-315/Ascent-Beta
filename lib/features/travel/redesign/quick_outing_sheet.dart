import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/app_navigation.dart';
import '../../../app/theme/ascent_tokens.dart';
import '../../../app/theme/text_styles.dart';
import '../../../app/theme/travel_palette.dart';
import '../../../core/providers/settings_provider.dart';
import '../../../core/services/haptics.dart';
import '../../../core/travel/travel_providers.dart';
import '../../../core/travel/trip_itinerary.dart';
import '../../../shared/icons/app_icons.dart';
import '../../../shared/widgets/app_text_field.dart';
import '../../../shared/widgets/ascent_button.dart';
import '../../../shared/widgets/ascent_dialog.dart';
import '../../../shared/widgets/ascent_sheet.dart';
import '../../../shared/widgets/voice_mic_button.dart';

/// Opens a calm, 1-step **Quick Outing / Local Roaming** launcher so you can
/// track a few-hour city trip (stops, rides, snacks, bills) live in 2 seconds
/// without filling out a full flight/hotel trip wizard.
Future<void> showQuickOutingSheet(BuildContext context) {
  AscentHaptics.selectionClick();
  return showAscentSheet<void>(
    context: context,
    contentPadding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
    builder: (_) => const _QuickOutingSheet(),
  );
}

class _QuickOutingSheet extends ConsumerStatefulWidget {
  const _QuickOutingSheet();

  @override
  ConsumerState<_QuickOutingSheet> createState() => _QuickOutingSheetState();
}

class _QuickOutingSheetState extends ConsumerState<_QuickOutingSheet> {
  final _nameCtrl = TextEditingController();
  final _budgetCtrl = TextEditingController();
  String _style = 'Roaming';
  bool _saving = false;
  String? _error;

  static const _styles = [
    ('Roaming', AppIcons.myLocation),
    ('Drive', AppIcons.taxi),
    ('Market', AppIcons.shoppingBag),
    ('Hangout', AppIcons.restaurant),
    ('Errands', AppIcons.checklist),
  ];

  @override
  void dispose() {
    _nameCtrl.dispose();
    _budgetCtrl.dispose();
    super.dispose();
  }

  bool get _isDirty =>
      _nameCtrl.text.trim().isNotEmpty || _budgetCtrl.text.trim().isNotEmpty;

  Future<void> _confirmClose() async {
    if (!_isDirty) {
      Navigator.of(context).pop();
      return;
    }
    final discard = await AscentDialog.confirm(
      context: context,
      title: 'Discard quick outing?',
      content: 'Your typed outing details will be cleared.',
      confirmLabel: 'Discard',
      cancelLabel: 'Keep',
      isDestructive: true,
    );
    if (discard == true && mounted) Navigator.of(context).pop();
  }

  Future<void> _start() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Give this outing a quick name.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final budget = double.tryParse(_budgetCtrl.text.replaceAll(',', '').trim());
    final tripId = await ref
        .read(travelServiceProvider)
        .createTrip(
          name: name,
          start: today,
          end: today,
          budget: (budget != null && budget > 0) ? budget : null,
        );
    final store = TripItineraryStore(ref.read(sharedPreferencesProvider));
    await store.save(
      TripItinerary(
        tripId: tripId,
        purpose: TripPurpose.roadTrip,
        scope: TripScope.domestic,
        stops: [name],
        skippedSteps: const {'arrive', 'stay', 'depart', 'docs'},
        startedAt: now,
        watchEnabled: false,
        localPlanNote: _style,
      ),
    );
    ref.invalidate(tripItineraryProvider(tripId));
    ref.invalidate(tripsProvider);
    AscentHaptics.mediumImpact();
    if (!mounted) return;
    Navigator.of(context).pop();
    context.open('/travel/trip?id=$tripId');
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final tr = context.travel;

    return PopScope(
      canPop: !_isDirty,
      onPopInvokedWithResult: (did, _) {
        if (!did) _confirmClose();
      },
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: tr.leafTint,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(AppIcons.myLocation, size: 19, color: tr.leafInk),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Quick outing',
                        style: AscentTextStyles.section.copyWith(
                          color: t.label,
                          fontSize: 20,
                        ),
                      ),
                      Text(
                        'Starts live now · log stops, fares & bills',
                        style: AscentTextStyles.caption.copyWith(
                          color: t.labelSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Close',
                  icon: Icon(AppIcons.close, color: t.labelSecondary),
                  onPressed: _confirmClose,
                ),
              ],
            ),
            const SizedBox(height: 16),
            AppTextField(
              key: const ValueKey('quick_outing_name'),
              controller: _nameCtrl,
              autofocus: true,
              textCapitalization: TextCapitalization.sentences,
              labelText: 'Where are you heading?',
              hintText: 'e.g. City market, Evening drive, Lake loop',
              suffixIcon: VoiceMicButton(
                controller: _nameCtrl,
                tooltip: 'Speak outing name',
              ),
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
              onSubmitted: (_) => _start(),
            ),
            if (_error != null) ...[
              const SizedBox(height: 5),
              Text(
                _error!,
                style: AscentTextStyles.caption.copyWith(color: t.danger),
              ),
            ],
            const SizedBox(height: 12),
            AppTextField(
              key: const ValueKey('quick_outing_budget'),
              controller: _budgetCtrl,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              labelText: 'Budget (optional, ₹)',
              hintText: 'e.g. 1500',
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (label, icon) in _styles)
                  ChoiceChip(
                    label: Text(label),
                    avatar: Icon(
                      icon,
                      size: 15,
                      color: _style == label ? tr.heroInk : t.labelSecondary,
                    ),
                    selected: _style == label,
                    selectedColor: tr.leaf,
                    labelStyle: AscentTextStyles.meta.copyWith(
                      color: _style == label ? tr.heroInk : t.label,
                      fontWeight: FontWeight.w600,
                    ),
                    onSelected: (_) {
                      AscentHaptics.selectionClick();
                      setState(() => _style = label);
                    },
                  ),
              ],
            ),
            const SizedBox(height: 18),
            AscentButton.primary(
              key: const ValueKey('quick_outing_start_btn'),
              label: 'Start live outing',
              expanded: true,
              loading: _saving,
              onPressed: _saving ? null : _start,
            ),
          ],
        ),
      ),
    );
  }
}
