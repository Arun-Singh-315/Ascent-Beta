import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/surface_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/database/app_database.dart';
import '../../core/finance/fin_merchants.dart';
import '../../core/finance/fin_providers.dart';
import '../../core/services/haptics.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/widgets/app_chip.dart';
import '../../shared/widgets/app_text_field.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_card.dart';
import '../../shared/widgets/ascent_sheet.dart';
import '../../shared/widgets/ascent_switch_row.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/skeleton_shimmer.dart';
import '../../shared/widgets/undo_snackbar.dart';
import 'money_activity.dart';

final savedMerchantRulesProvider =
    StreamProvider.autoDispose<List<FinMerchant>>((ref) async* {
      final engine = await ref.watch(finEngineProvider.future);
      yield* engine.watchUserMerchants();
    });

/// Clean sheet to rename a person/shop and choose its category, remembering
/// it silently for future (and optionally past) payments with the same key.
Future<void> showRememberMerchantSheet(
  BuildContext context,
  WidgetRef ref, {
  required int txnId,
  required String currentTitle,
  required String currentCategory,
  String? existingKey,
}) => showAscentSheet<void>(
  context: context,
  builder: (_) => _RememberMerchantSheet(
    txnId: txnId,
    existingKey: existingKey,
    initialName: currentTitle,
    initialCategory: currentCategory,
  ),
);

/// Upfront CRUD screen for every saved person/shop name & category rule.
class MoneyRulesScreen extends ConsumerWidget {
  const MoneyRulesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final rulesAsync = ref.watch(savedMerchantRulesProvider);
    return MoneyScaffold(
      title: 'Saved names & rules',
      body: rulesAsync.when(
        loading: () => const ListSkeleton(),
        error: (_, _) => Center(
          child: AscentButton.ghost(
            label: 'Couldn’t load rules. Try again',
            onPressed: () => ref.invalidate(savedMerchantRulesProvider),
          ),
        ),
        data: (rules) {
          if (rules.isEmpty) {
            return ListView(
              padding: const EdgeInsets.all(AppSpace.s16),
              children: const [
                EmptyState(
                  icon: AppIcons.labelOutline,
                  title: 'No saved names yet',
                  subtitle:
                      'Rename a person or change a category on any payment — Ascent remembers it automatically next time.',
                ),
              ],
            );
          }
          return ListView.separated(
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
            itemCount: rules.length,
            separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (context, i) {
              final r = rules[i];
              return AscentCard.solid(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: t.action.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(11),
                          ),
                          child: Icon(
                            categoryIcon(r.category),
                            size: 18,
                            color: t.action,
                          ),
                        ),
                        const SizedBox(width: 11),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                r.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AscentTextStyles.cardTitle.copyWith(
                                  color: t.label,
                                  fontSize: 15.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                '${r.category} · matches “${r.key}”',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AscentTextStyles.caption.copyWith(
                                  color: t.labelSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        AscentButton.tonal(
                          compact: true,
                          label: 'Edit',
                          icon: AppIcons.edit,
                          onPressed: () => showAscentSheet<void>(
                            context: context,
                            builder: (_) => _RememberMerchantSheet(
                              existingKey: r.key,
                              initialName: r.name,
                              initialCategory: r.category,
                            ),
                          ),
                        ),
                        AscentButton.destructive(
                          compact: true,
                          label: 'Delete',
                          icon: AppIcons.deleteOutline,
                          onPressed: () async {
                            final engine = await ref.read(
                              finEngineProvider.future,
                            );
                            final restore = await engine
                                .deleteMerchantRuleWithUndo(r.key);
                            if (!context.mounted) return;
                            showUndoSnackbar(
                              context,
                              message: 'Forgot rule for ${r.name}',
                              onUndo: restore,
                            );
                          },
                        ),
                      ],
                    ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class _RememberMerchantSheet extends ConsumerStatefulWidget {
  const _RememberMerchantSheet({
    this.txnId,
    this.existingKey,
    required this.initialName,
    required this.initialCategory,
  });

  final int? txnId;
  final String? existingKey;
  final String initialName;
  final String initialCategory;

  @override
  ConsumerState<_RememberMerchantSheet> createState() =>
      _RememberMerchantSheetState();
}

class _RememberMerchantSheetState
    extends ConsumerState<_RememberMerchantSheet> {
  late final _nameCtrl = TextEditingController(text: widget.initialName);
  late String _category = FinCategory.fromLegacy(widget.initialCategory);
  bool _applyPast = true;
  bool _saving = false;

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) return;
    setState(() => _saving = true);
    final engine = await ref.read(finEngineProvider.future);
    if (widget.txnId != null) {
      await engine.rememberMerchant(
        widget.txnId!,
        name: name,
        category: _category,
        applyPast: _applyPast,
      );
    } else if (widget.existingKey != null) {
      await engine.saveMerchantRule(
        key: widget.existingKey!,
        name: name,
        category: _category,
        applyPast: _applyPast,
      );
    }
    AscentHaptics.lightImpact();
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Name & remember',
                  style: AscentTextStyles.cardTitle.copyWith(
                    color: t.label,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Close',
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(AppIcons.close),
              ),
            ],
          ),
          const SizedBox(height: 6),
          FieldLabel(
            label: 'Display name',
            child: AppTextField(
              key: const ValueKey('money_remember_name'),
              controller: _nameCtrl,
              hintText: 'e.g. Rahul, Mom, Chai stall',
              autofocus: true,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'Category',
            style: AscentTextStyles.meta.copyWith(
              color: t.labelSecondary,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 7,
            runSpacing: 7,
            children: [
              for (final c in FinCategory.all)
                AppChip(
                  label: c,
                  isSelected: _category == c,
                  onTap: () => setState(() => _category = c),
                ),
            ],
          ),
          const SizedBox(height: 10),
          AscentSwitchRow(
            title: 'Also update past payments',
            helper: 'Future payments with the same sender auto-fill silently',
            value: _applyPast,
            onChanged: (v) => setState(() => _applyPast = v),
          ),
          const SizedBox(height: 14),
          AscentButton.primary(
            key: const ValueKey('money_remember_save'),
            label: 'Save & remember',
            expanded: true,
            loading: _saving,
            onPressed: _saving ? null : _save,
          ),
        ],
      ),
    );
  }
}
