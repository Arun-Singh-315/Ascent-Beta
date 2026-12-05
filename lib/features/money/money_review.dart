import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/finance/fin_merchants.dart';
import '../../core/finance/fin_providers.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_segmented_control.dart';
import '../../shared/widgets/ascent_snack_bar.dart';
import '../../shared/widgets/empty_state.dart';
import '../../core/providers/database_provider.dart';
import 'add_transaction_sheet.dart';
import 'money_activity.dart';
import '../../shared/widgets/ascent_action_menu.dart';
import '../../shared/widgets/ascent_dialog.dart';
import '../../shared/widgets/grouped_list.dart';

/// What the user decided about one found payment.
enum ReviewChoice { add, edit, same, ignore }

/// The suggested choice: "Same payment" when it looks like one already
/// recorded, else "Add".
ReviewChoice suggested(FinReviewItem i) =>
    i.candidate != null ? ReviewChoice.same : ReviewChoice.add;

/// Saves a decision, with Undo.
Future<void> decideReview(
  BuildContext context,
  WidgetRef ref,
  FinReviewItem item,
  ReviewChoice choice,
) async {
  HapticFeedback.lightImpact();
  final id = item.review.id;
  try {
    final e = await ref.read(finEngineProvider.future);
    int? created;
    switch (choice) {
      case ReviewChoice.add || ReviewChoice.edit:
        created = await e.confirmReview(id);
      case ReviewChoice.same:
        await e.mergeReview(id);
      case ReviewChoice.ignore:
        await e.ignoreReview(id);
    }
    if (!context.mounted) return;
    // "Edit and add": recorded, then opened to fix what the photo misread.
    if (choice == ReviewChoice.edit && created != null) {
      final db = ref.read(databaseProvider);
      final tx = await (db.select(
        db.financeTransactionTable,
      )..where((t) => t.id.equals(created!))).getSingleOrNull();
      if (tx != null && context.mounted) {
        AddTransactionSheet.show(context, transactionToEdit: tx);
      }
      return;
    }
    if (!context.mounted) return;
    AscentSnackBar.undo(
      context,
      message: switch (choice) {
        ReviewChoice.add || ReviewChoice.edit => 'Added ${_title(item)}',
        ReviewChoice.same => 'Counted once',
        ReviewChoice.ignore => 'Ignored',
      },
      onUndo: () => e.reopenReview(id),
    );
  } catch (_) {
    if (context.mounted) {
      AscentSnackBar.error(context, message: 'Could not save. Try again.');
    }
  }
}

String _title(FinReviewItem i) {
  final f = i.found;
  return f.merchantRaw == null
      ? (f.direction == 'credit' ? 'Money received' : 'Payment')
      : merchantName(f.merchantRaw!);
}

String _amount(FinReviewItem i) =>
    '${i.found.direction == 'credit' ? '+' : ''}${money(i.found.amountMinor, i.found.currency)}';

String _where(FinReviewItem i) {
  final f = i.found;
  return [
    DateFormat('d MMM, h:mm a').format(f.occurredAt),
    if (f.bank != null) f.bank!,
    if (f.accountLast4 != null && f.accountLast4 != 'WLT')
      '••${f.accountLast4}',
    switch (f.source) {
      'sms' => 'SMS',
      'notification' => 'app alert',
      'receipt' => 'photo',
      final s => s,
    },
  ].join(' · ');
}

String _why(FinReviewItem i) {
  final c = i.candidate;
  if (c == null) return i.review.note;
  return '${i.review.note}: “${c.title}”, ${money(c.amountMinor ?? (c.amount * 100).round())} on ${DateFormat('d MMM').format(c.date)}';
}

/// Found payments as compact rows in one grouped card: the payee and
/// amount, one quiet line for when and from where, and the two quick
/// choices (the suggestion, and ignore). Tap a row for everything else.
class ReviewList extends ConsumerStatefulWidget {
  const ReviewList({super.key, required this.items});
  final List<FinReviewItem> items;

  @override
  ConsumerState<ReviewList> createState() => _ReviewListState();
}

class _ReviewListState extends ConsumerState<ReviewList> {
  /// Rows swiped away, hidden until the list catches up (and shown again
  /// if Undo brings them back).
  final _hidden = <int>{};

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final ids = {for (final i in widget.items) i.review.id};
    _hidden.retainWhere(ids.contains);
    final shown = [
      for (final i in widget.items)
        if (!_hidden.contains(i.review.id)) i,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 8),
          child: Text(
            'Swipe right to add, left to ignore. Tap for more.',
            style: AscentTextStyles.meta.copyWith(color: t.labelTertiary),
          ),
        ),
        GroupedList(
          rows: [
            for (final i in shown)
              _ReviewRow(
                item: i,
                onSwiped: () => setState(() => _hidden.add(i.review.id)),
              ),
          ],
        ),
      ],
    );
  }
}


class _ReviewRow extends ConsumerWidget {
  const _ReviewRow({required this.item, required this.onSwiped});
  final FinReviewItem item;
  final VoidCallback onSwiped;

  Future<void> _more(BuildContext context, WidgetRef ref) async {
    final c = item.candidate;
    final pick = await showAscentActionMenu<String>(
      context: context,
      title: '${_title(item)} · ${_amount(item)}',
      actions: [
        if (c != null)
          const AscentAction('same', 'Same payment', AppIcons.check),
        AscentAction(
          'add',
          c != null ? 'Add as a new payment' : 'Add',
          AppIcons.add,
        ),
        const AscentAction('edit', 'Edit and add', AppIcons.edit),
        const AscentAction('source', 'See the message', AppIcons.visibility),
        const AscentAction('ignore', 'Ignore', AppIcons.close),
      ],
    );
    if (!context.mounted || pick == null) return;
    switch (pick) {
      case 'same':
        await decideReview(context, ref, item, ReviewChoice.same);
      case 'add':
        await decideReview(context, ref, item, ReviewChoice.add);
      case 'edit':
        await decideReview(context, ref, item, ReviewChoice.edit);
      case 'ignore':
        await decideReview(context, ref, item, ReviewChoice.ignore);
      case 'source':
        final text = await (await ref.read(
          finEngineProvider.future,
        )).originalText(item.found.id);
        if (!context.mounted) return;
        await AscentDialog.alert(
          context: context,
          title: 'What Ascent read',
          content:
              text ??
              'The message text was cleared (Ascent keeps it for 90 days).',
          buttonLabel: 'Close',
        );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final id = item.review.id;
    final c = item.candidate;
    final credit = item.found.direction == 'credit';
    final suggestion = suggested(item);
    final go = suggestion == ReviewChoice.same ? 'Same payment' : 'Add';
    Widget swipeBg(bool right) => Container(
      color: right ? t.success.withValues(alpha: .16) : t.recessed,
      alignment: right ? Alignment.centerLeft : Alignment.centerRight,
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            right ? AppIcons.checkCircle : AppIcons.close,
            size: 20,
            color: right ? t.success : t.labelSecondary,
          ),
          const SizedBox(width: 8),
          Text(
            right ? go : 'Ignore',
            style: AscentTextStyles.label.copyWith(
              color: right ? t.success : t.labelSecondary,
            ),
          ),
        ],
      ),
    );
    return Dismissible(
      key: ValueKey('money_review_swipe_$id'),
      background: swipeBg(true),
      secondaryBackground: swipeBg(false),
      confirmDismiss: (dir) async {
        onSwiped();
        await decideReview(
          context,
          ref,
          item,
          dir == DismissDirection.startToEnd ? suggestion : ReviewChoice.ignore,
        );
        return true;
      },
      child: GroupedRow(
        key: ValueKey('money_review_$id'),
        leading: GroupedRow.monogram(context, _title(item)),
        title: _title(item),
        subtitle: _where(item),
        semanticLabel:
            '${_title(item)}, ${_amount(item)}, ${_why(item)}. Swipe right to ${go.toLowerCase()}, left to ignore.',
        onTap: () => _more(context, ref),
        trailing: GroupedRow.value(
          context,
          _amount(item),
          caption: c != null ? 'like “${c.title}”' : null,
          color: credit ? t.success : null,
        ),
      ),
    );
  }
}

Future<void> openMoneyReview(BuildContext context) => Navigator.of(
  context,
).push(MaterialPageRoute(builder: (_) => const MoneyReviewScreen()));

/// Found payments to check: one card at a time (swipe right for the
/// suggestion, left to skip), or the whole list.
class MoneyReviewScreen extends ConsumerStatefulWidget {
  const MoneyReviewScreen({super.key});

  @override
  ConsumerState<MoneyReviewScreen> createState() => _MoneyReviewScreenState();
}

class _MoneyReviewScreenState extends ConsumerState<MoneyReviewScreen> {
  bool _cards = true;

  /// Skipped items go to the back of the pile (this visit only).
  final _skipped = <int>[];

  List<FinReviewItem> _ordered(List<FinReviewItem> items) {
    final rank = {for (final (i, id) in _skipped.indexed) id: i + 1};
    final out = [...items];
    out.sort(
      (a, b) => (rank[a.review.id] ?? 0).compareTo(rank[b.review.id] ?? 0),
    );
    return out;
  }

  void _skip(FinReviewItem i) {
    HapticFeedback.selectionClick();
    setState(() {
      _skipped
        ..remove(i.review.id)
        ..add(i.review.id);
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final items = _ordered(ref.watch(finReviewItemsProvider).value ?? const []);
    var spent = 0;
    for (final i in items) {
      if (i.found.direction == 'debit' && i.found.currency == 'INR') {
        spent += i.found.amountMinor;
      }
    }
    return MoneyScaffold(
      title: 'To check',
      body: ListView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 40),
        children: [
          if (items.isNotEmpty) ...[
            Text(
              '${items.length} ${items.length == 1 ? 'payment' : 'payments'} found'
              '${spent > 0 ? ' · ${money(spent)} spent' : ''}',
              key: const ValueKey('money_review_summary'),
              style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
            ),
            const SizedBox(height: 12),
            AscentSegmentedControl<bool>(
              key: const ValueKey('money_review_mode'),
              segments: const [
                AscentSegment(value: true, label: 'One by one'),
                AscentSegment(value: false, label: 'List'),
              ],
              selected: _cards,
              onChanged: (v) => setState(() => _cards = v),
            ),
            const SizedBox(height: 16),
          ],
          if (items.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 40),
              child: EmptyState(
                key: ValueKey('money_review_done'),
                icon: AppIcons.checkCircle,
                title: 'All checked',
                subtitle: 'New payments Ascent is unsure about will wait here.',
              ),
            )
          else if (_cards)
            _Deck(
              key: ValueKey('deck_${items.first.review.id}'),
              item: items.first,
              behind: items.length - 1,
              onSkip: () => _skip(items.first),
            )
          else
            ReviewList(items: items),
        ],
      ),
    );
  }
}

/// The top card: drag sideways (vertical scrolling is left alone),
/// release past a third of the width or with a flick to decide; it tilts
/// a little and springs back otherwise. Buttons do the same for anyone
/// who prefers not to swipe.
class _Deck extends ConsumerStatefulWidget {
  const _Deck({
    super.key,
    required this.item,
    required this.behind,
    required this.onSkip,
  });
  final FinReviewItem item;
  final int behind;
  final VoidCallback onSkip;

  @override
  ConsumerState<_Deck> createState() => _DeckState();
}

class _DeckState extends ConsumerState<_Deck>
    with SingleTickerProviderStateMixin {
  late final AnimationController _anim = AnimationController.unbounded(
    vsync: this,
  )..addListener(() => setState(() => _dx = _anim.value));
  double _dx = 0;
  bool _done = false;

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  void _onUpdate(DragUpdateDetails d) {
    if (_done) return;
    _anim.stop();
    setState(() => _dx += d.delta.dx);
  }

  Future<void> _onEnd(DragEndDetails d, double width) async {
    if (_done) return;
    final v = d.primaryVelocity ?? 0;
    final goRight = _dx > width * .3 || v > 800;
    final goLeft = _dx < -width * .3 || v < -800;
    if (goRight) {
      return _fly(
        width,
        () => decideReview(context, ref, widget.item, suggested(widget.item)),
      );
    }
    if (goLeft) return _fly(-width, widget.onSkip);
    _anim.value = _dx;
    await _anim.animateWith(
      SpringSimulation(
        const SpringDescription(mass: 1, stiffness: 300, damping: 30),
        _dx,
        0,
        v,
      ),
    );
  }

  Future<void> _fly(double to, VoidCallback then) async {
    _done = true;
    HapticFeedback.lightImpact();
    final still = MediaQuery.disableAnimationsOf(context);
    if (!still) {
      _anim.value = _dx;
      await _anim.animateTo(
        to * 1.4,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
      );
    }
    then();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final still = MediaQuery.disableAnimationsOf(context);
    final item = widget.item;
    final choice = suggested(item);
    final go = choice == ReviewChoice.same ? 'Same payment' : 'Add';
    return LayoutBuilder(
      builder: (context, box) {
        final w = box.maxWidth;
        final p = (_dx / (w * .3)).clamp(-1.0, 1.0);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                // The pile behind: one or two edges peeking out.
                for (var i = math.min(widget.behind, 2); i >= 1; i--)
                  Positioned.fill(
                    child: Transform.translate(
                      offset: Offset(0, 8.0 * i),
                      child: Transform.scale(
                        scale: 1 - .04 * i,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: t.surface.withValues(alpha: 1 - .3 * i),
                            borderRadius: BorderRadius.circular(24),
                            border: Border.all(color: t.separator),
                          ),
                        ),
                      ),
                    ),
                  ),
                GestureDetector(
                  key: const ValueKey('money_review_card'),
                  onHorizontalDragUpdate: _onUpdate,
                  onHorizontalDragEnd: (d) => _onEnd(d, w),
                  onTap: () {},
                  child: Transform.translate(
                    offset: Offset(_dx, 0),
                    child: Transform.rotate(
                      angle: still ? 0 : p * .08,
                      child: Transform.scale(
                        scale: _dx == 0 ? 1 : .98,
                        child: _CardFace(item: item, hint: p, go: go),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 22),
            Text(
              'Swipe right: $go · left: later',
              textAlign: TextAlign.center,
              style: AscentTextStyles.meta.copyWith(color: t.labelTertiary),
            ),
            const SizedBox(height: 14),
            // Wraps onto two lines when space is tight (narrow phones,
            // large text) instead of overflowing.
            Wrap(
              alignment: WrapAlignment.end,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                AscentButton.ghost(
                  key: const ValueKey('money_review_ignore'),
                  label: 'Ignore',
                  onPressed: () => _fly(
                    -w,
                    () => decideReview(context, ref, item, ReviewChoice.ignore),
                  ),
                ),
                AscentButton.secondary(
                  key: const ValueKey('money_review_skip'),
                  label: 'Later',
                  onPressed: () => _fly(-w, widget.onSkip),
                ),
                AscentButton.primary(
                  key: const ValueKey('money_review_go'),
                  label: go,
                  onPressed: () =>
                      _fly(w, () => decideReview(context, ref, item, choice)),
                ),
              ],
            ),
            if (choice != ReviewChoice.same) ...[
              const SizedBox(height: 6),
              Align(
                alignment: Alignment.centerRight,
                child: AscentButton.ghost(
                  key: const ValueKey('money_review_edit'),
                  label: 'Edit and add',
                  compact: true,
                  onPressed: () => _fly(
                    w,
                    () => decideReview(context, ref, item, ReviewChoice.edit),
                  ),
                ),
              ),
            ],
            if (choice == ReviewChoice.same) ...[
              const SizedBox(height: 6),
              Align(
                alignment: Alignment.centerRight,
                child: AscentButton.ghost(
                  key: const ValueKey('money_review_add_new'),
                  label: 'It’s a new payment',
                  compact: true,
                  onPressed: () => _fly(
                    w,
                    () => decideReview(context, ref, item, ReviewChoice.add),
                  ),
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

class _CardFace extends StatelessWidget {
  const _CardFace({required this.item, required this.hint, required this.go});
  final FinReviewItem item;

  /// −1 (skip) … 1 (go), how far the card is dragged.
  final double hint;
  final String go;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final credit = item.found.direction == 'credit';
    final edge = hint > 0 ? t.success : t.labelTertiary;
    return Container(
      padding: const EdgeInsets.fromLTRB(22, 26, 22, 22),
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: hint.abs() < .05
              ? t.separator
              : Color.lerp(t.separator, edge, hint.abs())!,
          width: 1,
        ),
        boxShadow: Theme.of(context).brightness == Brightness.dark
            ? null
            : [
                BoxShadow(
                  color: t.label.withValues(alpha: .08),
                  blurRadius: 24,
                  offset: const Offset(0, 10),
                ),
              ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  _title(item),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AscentTextStyles.section.copyWith(color: t.label),
                ),
              ),
              const SizedBox(width: 8),
              AnimatedOpacity(
                opacity: hint.abs() > .15 ? 1 : 0,
                duration: const Duration(milliseconds: 120),
                child: Text(
                  hint > 0 ? go : 'Later',
                  style: AscentTextStyles.label.copyWith(color: edge),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              _amount(item),
              key: const ValueKey('money_review_amount'),
              style: AscentTextStyles.tabular(
                AscentTextStyles.heroNumber,
              ).copyWith(color: credit ? t.success : t.label),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            _where(item),
            style: AscentTextStyles.meta.copyWith(color: t.labelTertiary),
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: t.recessed,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              _why(item),
              style: AscentTextStyles.meta.copyWith(
                color: t.labelSecondary,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
