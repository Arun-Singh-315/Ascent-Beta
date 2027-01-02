import '../../../shared/widgets/ascent_spotlight.dart';
import '../../../shared/widgets/ascent_tick.dart';
import '../../../core/services/haptics.dart';
import 'package:ascent/shared/icons/app_icons.dart';
import '../../../shared/widgets/ascent_icon.dart';
import '../../../shared/widgets/ascent_small_button.dart';
import '../../../shared/utils/thought_format.dart';
import '../../../shared/widgets/thought_rich_text.dart';
import 'package:flutter/material.dart';

import '../../../app/theme/ascent_tokens.dart';
import '../../../app/theme/color_tokens.dart';
import '../../../app/theme/glass_theme.dart';
import '../../../app/theme/surface_tokens.dart';
import '../../../app/theme/text_styles.dart';
import '../../../core/database/app_database.dart';
import '../../../shared/widgets/selection_tick.dart';
import '../thought_wall_preferences.dart';
import 'board_cards.dart' show boardAccentFor, boardMoodIcon;
import 'board_logic.dart';
import 'thought_lifecycle.dart';
import 'thought_lines.dart';
import '../utils/market_price_helper.dart';
import '../utils/task_hint.dart';

/// One thought in the Mindspace.
///
/// Reading never opens a popup: tapping the card grows it to its full text and
/// shows one action strip; tapping again folds it. The only extra control is a
/// small chevron on the footer row, drawn only when the text really overflows.
class PalaceCard extends StatefulWidget {
  const PalaceCard({
    super.key,
    required this.thought,
    required this.now,
    required this.appearance,
    this.place = ThoughtPlace.today,
    this.spaceName,
    this.isSelected = false,
    this.isSelectionMode = false,
    this.isLocked = false,
    this.highlight = false,
    this.onSelectToggle,
    this.onLongPress,
    this.onDoubleTap,
    this.onUnlock,
    this.onToggleItem,
    this.onPriceTap,
    this.onQuickAddItem,
    this.onDone,
    this.onEdit,
    this.onArchive,
    this.onMore,
    this.onBring,
    this.onMakeTodo,
    this.note,
  });

  final Thought thought;
  final DateTime now;
  final ThoughtWallAppearance appearance;
  final ThoughtPlace place;
  final String? spaceName;
  final bool isSelected;
  final bool isSelectionMode;

  /// A private commitment that is still locked.
  final bool isLocked;

  /// Opened from Home: starts expanded and gets an accent border.
  final bool highlight;
  final VoidCallback? onSelectToggle;
  final VoidCallback? onLongPress;
  final VoidCallback? onDoubleTap;
  final VoidCallback? onUnlock;

  /// Ticks or unticks the bullet with this checklist index.
  final void Function(int itemIndex)? onToggleItem;

  /// Opens the 1-tap `₹` price prompt for a checklist item.
  final void Function(
    int itemIndex,
    String itemLabel,
    double? currentPrice,
    bool isDone,
  )?
  onPriceTap;

  /// Appends a forgotten item directly onto this checklist card.
  final VoidCallback? onQuickAddItem;
  final VoidCallback? onDone;
  final VoidCallback? onEdit;
  final VoidCallback? onArchive;
  final VoidCallback? onMore;

  /// Present only in the Earlier row: brings this thought to Today.
  final VoidCallback? onBring;

  /// Turns the thought into a to-do; offered only when it reads like one.
  final VoidCallback? onMakeTodo;

  /// Pointer shown in History, e.g. "finished 20 Nov".
  final String? note;

  /// Canonical contour for a thought card, shared between the bubble itself,
  /// [AscentSpotlight] highlight, and drag-drop overlays so borders hug
  /// seamlessly in both LTR and RTL.
  static BorderRadius shapeFor(ThoughtCardStyle style, TextDirection dir) =>
      style == ThoughtCardStyle.minimal
      ? AppGeometry.roundedr8
      : const BorderRadiusDirectional.only(
          topStart: Radius.circular(6),
          topEnd: Radius.circular(22),
          bottomStart: Radius.circular(22),
          bottomEnd: Radius.circular(22),
        ).resolve(dir);

  /// Whether an open card shows To-do among its own buttons.
  static bool offersTodo(Thought t, DateTime now) =>
      !t.isCompleted &&
      !t.isArchived &&
      looksLikeTask(displayContent(t.content), now: now);

  @override
  State<PalaceCard> createState() => _PalaceCardState();
}

class _PalaceCardState extends State<PalaceCard> {
  late bool _expanded = widget.highlight;
  bool _boughtExpanded = false;

  static const _collapsedTextLines = 4;
  static const _collapsedItems = 10;

  Thought get thought => widget.thought;

  @override
  void didUpdateWidget(covariant PalaceCard old) {
    super.didUpdateWidget(old);
    if (old.thought.id != thought.id) {
      _expanded = widget.highlight;
      _boughtExpanded = false;
    }
    if (widget.isSelectionMode && _expanded) _expanded = false;
  }

  void _toggleExpanded() {
    AscentHaptics.lightImpact();
    setState(() => _expanded = !_expanded);
  }

  void _onTap() {
    if (widget.isSelectionMode) return widget.onSelectToggle?.call();
    if (widget.isLocked) return widget.onUnlock?.call();
    _toggleExpanded();
  }

  TextStyle _bodyStyle(AscentGlass g) =>
      AppTypography.thoughtContent(color: g.ink);

  TextStyle _listItemStyle(AscentGlass g) => AppTypography.thoughtContent(
    color: g.ink,
  ).copyWith(fontSize: 13.5, height: 1.28);

  /// True when the collapsed card would hide part of the text.
  bool _overflows(BuildContext context, double width, List<ThoughtLine> lines) {
    if (widget.isLocked) return false;
    final g = context.glass;
    final isList = listItems(displayContent(thought.content)).isNotEmpty;
    if (isList) {
      final style = resolveBulletStyle(
        thought.bulletStyle,
        widget.appearance.defaultBullets,
      );
      final openLines = lines
          .where((l) => !(l.isItem && style.showsCircle(l) && l.isDone))
          .toList();
      if (openLines.length > _collapsedItems) return true;
      // Bullet text is clamped to two lines; measure each against the width
      // left after the leading tick + price chip.
      final itemStyle = _listItemStyle(g);
      for (final line in openLines) {
        final label = line.isItem
            ? MarketPriceHelper.stripPrice(line.text)
            : line.text;
        if (_exceeds(context, label, width - 92, 2, itemStyle)) {
          return true;
        }
      }
      return false;
    }
    final text = lines.map((l) => l.text).join('\n');
    return _exceeds(context, text, width, _collapsedTextLines, _bodyStyle(g));
  }

  bool _exceeds(
    BuildContext context,
    String text,
    double width,
    int maxLines,
    TextStyle style,
  ) {
    if (width <= 0) return false;
    final painter = TextPainter(
      text: TextSpan(text: ThoughtFormat.plain(text), style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: maxLines,
    )..layout(maxWidth: width);
    final over = painter.didExceedMaxLines;
    painter.dispose();
    return over;
  }

  Widget _leading(
    AscentGlass g,
    ThoughtLine line,
    BulletStyle style,
    bool enabled,
  ) {
    if (style.showsCircle(line)) {
      final done = line.isDone;
      return GestureDetector(
        key: ValueKey('bullet_toggle_${thought.id}_${line.itemIndex}'),
        behavior: HitTestBehavior.opaque,
        onTap: enabled && !widget.isSelectionMode
            ? () {
                AscentHaptics.selectionClick();
                widget.onToggleItem?.call(line.itemIndex!);
              }
            : null,
        child: SizedBox(
          width: 38,
          height: 34,
          child: Center(
            child: AscentTick(
              done: done,
              size: 18,
              color: context.doneInk,
              idleColor: g.inkMuted,
            ),
          ),
        ),
      );
    }
    // Preserve checkbox identity even in bullet style!
    final glyph = line.isCheckbox
        ? (line.isDone ? '☑' : '☐')
        : (line.glyph ?? '•');
    return SizedBox(
      width: 34,
      height: 30,
      child: Center(
        child: Text(
          glyph,
          key: ValueKey('bullet_glyph_${thought.id}_${line.itemIndex}'),
          style: AscentTextStyles.bodyMedium.copyWith(
            color: g.inkMuted,
            fontSize: 13.5,
          ),
        ),
      ),
    );
  }

  Widget _priceChip(
    BuildContext context,
    AscentGlass g,
    ThoughtLine line,
    double? price,
    bool canEdit,
  ) {
    final t = context.tokens;
    final hasPrice = price != null;
    final label = hasPrice ? MarketPriceHelper.formatRupees(price) : '₹';
    final cleanLabel = MarketPriceHelper.stripPrice(line.text);
    final ink = hasPrice
        ? (line.isDone ? context.doneInk : t.action)
        : g.inkMuted;
    final border = hasPrice
        ? (line.isDone
              ? context.doneInk.withValues(alpha: .35)
              : t.action.withValues(alpha: .35))
        : g.edge.withValues(alpha: .7);

    return GestureDetector(
      key: ValueKey('market_price_${thought.id}_${line.itemIndex}'),
      behavior: HitTestBehavior.opaque,
      onTap: canEdit && !widget.isSelectionMode
          ? () {
              AscentHaptics.selectionClick();
              widget.onPriceTap?.call(
                line.itemIndex!,
                cleanLabel,
                price,
                line.isDone,
              );
            }
          : null,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 34, minWidth: 34),
        child: Center(
          child: Container(
            padding: EdgeInsets.symmetric(
              horizontal: hasPrice ? 7 : 6,
              vertical: 2,
            ),
            decoration: BoxDecoration(
              color: hasPrice ? ink.withValues(alpha: .09) : Colors.transparent,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: border, width: .9),
            ),
            child: Text(
              label,
              maxLines: 1,
              style: AscentTextStyles.labelSmall.copyWith(
                color: ink,
                fontSize: hasPrice ? 11.5 : 11,
                fontWeight: hasPrice ? FontWeight.w700 : FontWeight.w500,
                height: 1.15,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _itemRow(
    BuildContext context,
    AscentGlass g,
    ThoughtLine line,
    BulletStyle style,
    TextStyle itemStyle,
    bool canTick,
  ) {
    final showsCheck = style.showsCircle(line) || line.isCheckbox;
    final crossed = showsCheck && line.isDone;
    final price = MarketPriceHelper.parsePrice(line.text);
    final labelText = widget.onPriceTap != null || price != null
        ? MarketPriceHelper.stripPrice(line.text)
        : line.text;
    final showPriceChip =
        showsCheck && canTick && (widget.onPriceTap != null || price != null);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        _leading(g, line, style, canTick),
        Expanded(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: showsCheck && canTick && !widget.isSelectionMode
                ? () {
                    AscentHaptics.selectionClick();
                    widget.onToggleItem?.call(line.itemIndex!);
                  }
                : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 2),
              child: Text.rich(
                thoughtInlineSpan(
                  context,
                  labelText,
                  itemStyle.copyWith(
                    fontWeight: line.isHighlighted ? FontWeight.w600 : null,
                    color: crossed ? g.inkMuted : g.ink,
                    decoration: crossed ? TextDecoration.lineThrough : null,
                    decorationColor: g.inkMuted,
                    decorationThickness: 1.8,
                  ),
                  highlightAll: line.isHighlighted && !crossed,
                ),
                maxLines: _expanded ? null : 2,
                overflow: _expanded ? null : TextOverflow.ellipsis,
              ),
            ),
          ),
        ),
        if (showPriceChip) ...[
          const SizedBox(width: 4),
          _priceChip(context, g, line, price, widget.onPriceTap != null),
        ],
      ],
    );
  }

  Widget _boughtSummaryStrip(
    BuildContext context,
    AscentGlass g,
    BulletStyle style,
    TextStyle itemStyle,
    List<ThoughtLine> bought,
    double boughtPrice,
    bool hasBoughtPrice,
    bool canTick,
  ) {
    final t = context.tokens;
    final summaryText = hasBoughtPrice
        ? 'Bought ${bought.length} · ${MarketPriceHelper.formatRupees(boughtPrice)}'
        : 'Bought ${bought.length}';
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            key: ValueKey('market_bought_toggle_${thought.id}'),
            borderRadius: BorderRadius.circular(10),
            onTap: () {
              AscentHaptics.selectionClick();
              setState(() => _boughtExpanded = !_boughtExpanded);
            },
            child: Container(
              constraints: const BoxConstraints(minHeight: 32),
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
              decoration: BoxDecoration(
                color: context.doneInk.withValues(alpha: .07),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: context.doneInk.withValues(alpha: .20),
                  width: .9,
                ),
              ),
              child: Row(
                children: [
                  Icon(AppIcons.check, size: 13, color: context.doneInk),
                  const SizedBox(width: 5),
                  Expanded(
                    child: Text(
                      summaryText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AscentTextStyles.labelSmall.copyWith(
                        color: context.doneInk,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Icon(
                    _boughtExpanded
                        ? AppIcons.keyboardArrowUp
                        : AppIcons.keyboardArrowDown,
                    size: 16,
                    color: t.labelSecondary,
                  ),
                ],
              ),
            ),
          ),
          if (_boughtExpanded)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final line in bought)
                    _itemRow(context, g, line, style, itemStyle, canTick),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _body(
    BuildContext context,
    AscentGlass g,
    List<ThoughtLine> lines,
    bool overflow,
  ) {
    if (widget.isLocked) {
      return Row(
        children: [
          Icon(AppIcons.lock, size: 16, color: g.clay),
          const SizedBox(width: AppSpace.s8),
          Expanded(
            child: Text(
              'Private commitment',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AscentTextStyles.bodyMedium.copyWith(color: g.ink),
            ),
          ),
        ],
      );
    }
    final style = resolveBulletStyle(
      thought.bulletStyle,
      widget.appearance.defaultBullets,
    );
    final isList = listItems(displayContent(thought.content)).isNotEmpty;
    final body = _bodyStyle(g);
    final itemStyle = _listItemStyle(g);
    final canTick = !thought.isArchived;

    if (!isList) {
      final text = lines.map((l) => l.text).join('\n');
      final textWidget = _expanded || !overflow
          ? ThoughtRichText(text, style: body)
          : ShaderMask(
              shaderCallback: (rect) => const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Colors.black, Colors.black, Colors.transparent],
                stops: [0.0, 0.72, 1.0],
              ).createShader(rect),
              blendMode: BlendMode.dstIn,
              child: ThoughtRichText(
                text,
                maxLines: _collapsedTextLines,
                overflow: TextOverflow.clip,
                style: body,
              ),
            );
      return textWidget;
    }

    // Separate crossed-off items into a slim collapsible summary row inside
    // the same card so large market lists stay compact and scannable.
    final openLines = <ThoughtLine>[];
    final boughtLines = <ThoughtLine>[];
    var boughtPrice = 0.0;
    var hasBoughtPrice = false;
    for (final line in lines) {
      if (line.isItem && style.showsCircle(line) && line.isDone) {
        boughtLines.add(line);
        final p = MarketPriceHelper.parsePrice(line.text);
        if (p != null) {
          hasBoughtPrice = true;
          boughtPrice += p;
        }
      } else {
        openLines.add(line);
      }
    }

    var openItemCount = 0;
    for (final l in openLines) {
      if (l.isItem) openItemCount++;
    }
    final List<ThoughtLine> shownOpen;
    if (_expanded || openItemCount <= _collapsedItems) {
      shownOpen = openLines;
    } else {
      var taken = 0;
      shownOpen = <ThoughtLine>[];
      for (final l in openLines) {
        if (l.isItem) {
          if (taken >= _collapsedItems) break;
          taken++;
        }
        shownOpen.add(l);
      }
    }
    final hiddenOpenItems = openItemCount - _collapsedItems;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final line in shownOpen)
          if (line.isItem)
            _itemRow(context, g, line, style, itemStyle, canTick)
          else
            Padding(
              padding: const EdgeInsets.only(bottom: 3, left: 2),
              child: ThoughtRichText(
                line.text,
                maxLines: _expanded ? null : 2,
                overflow: _expanded ? null : TextOverflow.ellipsis,
                style: itemStyle.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
        if (!_expanded && hiddenOpenItems > 0)
          Padding(
            padding: const EdgeInsets.only(left: 38, top: 2, bottom: 2),
            child: Text(
              hiddenOpenItems == 1
                  ? '+1 more item'
                  : '+$hiddenOpenItems more items',
              style: AscentTextStyles.labelSmall.copyWith(
                color: g.inkSecondary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        if (boughtLines.isNotEmpty)
          _boughtSummaryStrip(
            context,
            g,
            style,
            itemStyle,
            boughtLines,
            boughtPrice,
            hasBoughtPrice,
            canTick,
          ),
      ],
    );
  }

  Widget _footer(
    BuildContext context,
    AscentGlass g,
    List<ThoughtLine> lines,
    bool canFold,
    Color accent,
  ) {
    final t = context.tokens;
    final tagStyle = AscentTextStyles.labelSmall.copyWith(color: g.inkMuted);
    final progress = widget.isLocked ? null : progressLabel(thought.content);
    final origin = originTag(thought, widget.now);
    final summary = widget.isLocked ? null : MarketPriceHelper.summarize(lines);
    final isList =
        !widget.isLocked &&
        summary != null &&
        summary.totalCount > 0 &&
        !thought.isArchived;
    final totalLabel = summary != null && summary.hasPrices
        ? (summary.boughtPrice > 0 &&
                  (summary.totalPrice - summary.boughtPrice).abs() >= 0.01
              ? '${MarketPriceHelper.formatRupees(summary.boughtPrice)} / ${MarketPriceHelper.formatRupees(summary.totalPrice)}'
              : 'Total ${MarketPriceHelper.formatRupees(summary.totalPrice)}')
        : null;
    final tags = <Widget>[
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(shape: BoxShape.circle, color: accent),
          ),
          const SizedBox(width: 6),
          Text(boardTimeLabel(thought.createdAt, widget.now), style: tagStyle),
        ],
      ),
      if (origin != null)
        Text(
          origin,
          key: ValueKey('tag_origin_${thought.id}'),
          style: tagStyle,
        ),
      if (widget.place == ThoughtPlace.archivedToday)
        Text(
          'Archived',
          key: ValueKey('tag_archived_${thought.id}'),
          style: tagStyle.copyWith(color: g.clay, fontWeight: FontWeight.w600),
        ),
      if (progress != null)
        Text(
          progress,
          key: ValueKey('tag_progress_${thought.id}'),
          style: tagStyle.copyWith(fontWeight: FontWeight.w600),
        ),
      if (totalLabel != null)
        Container(
          key: ValueKey('market_total_${thought.id}'),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
          decoration: BoxDecoration(
            color: t.action.withValues(alpha: .10),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Text(
            totalLabel,
            style: tagStyle.copyWith(
              color: t.action,
              fontWeight: FontWeight.w700,
              fontSize: 11.5,
            ),
          ),
        ),
      if (widget.note != null)
        Text(
          widget.note!,
          key: ValueKey('tag_note_${thought.id}'),
          style: tagStyle,
        ),
      if (widget.spaceName != null)
        Text('#${widget.spaceName}', style: tagStyle),
    ];
    return Row(
      children: [
        Expanded(
          child: Wrap(
            spacing: AppSpace.s8,
            runSpacing: AppSpace.s4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ...tags,
              if (thought.isPinned)
                Icon(AppIcons.pushPin, size: 13, color: accent),
              if (thought.isCompleted)
                AscentTick(done: true, size: 16, color: context.doneInk),
            ],
          ),
        ),
        if (isList && widget.onQuickAddItem != null && !widget.isSelectionMode)
          GestureDetector(
            key: ValueKey('market_add_item_${thought.id}'),
            behavior: HitTestBehavior.opaque,
            onTap: () {
              AscentHaptics.selectionClick();
              widget.onQuickAddItem?.call();
            },
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 32),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(AppIcons.add, size: 14, color: t.action),
                    const SizedBox(width: 2),
                    Text(
                      'Item',
                      style: tagStyle.copyWith(
                        color: t.action,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        if (canFold)
          GestureDetector(
            key: ValueKey('card_chevron_${thought.id}'),
            behavior: HitTestBehavior.opaque,
            onTap: _toggleExpanded,
            child: SizedBox(
              width: 44,
              height: 32,
              child: Align(
                alignment: Alignment.centerRight,
                child: Icon(
                  _expanded
                      ? AppIcons.keyboardArrowUp
                      : AppIcons.keyboardArrowDown,
                  size: 20,
                  color: g.inkSecondary,
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _action(
    AscentGlass g, {
    required Key key,
    IconData? icon,
    required String label,
    required VoidCallback? onTap,
    Color? color,
  }) {
    final ink = color ?? g.ink;
    return Semantics(
      button: true,
      label: label,
      child: GestureDetector(
        key: key,
        behavior: HitTestBehavior.opaque,
        onTap: onTap == null
            ? null
            : () {
                AscentHaptics.selectionClick();
                onTap();
              },
        child: Container(
          constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpace.s12,
            vertical: AppSpace.s8,
          ),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: ink.withValues(alpha: .28)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 17, color: ink),
                const SizedBox(width: 6),
              ],
              Text(
                label,
                style: AscentTextStyles.interfaceLabel.copyWith(color: ink),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _actionStrip(AscentGlass g) {
    final archived = thought.isArchived;
    return Padding(
      padding: const EdgeInsets.only(top: AppSpace.s8),
      child: Wrap(
        key: ValueKey('card_actions_${thought.id}'),
        spacing: AppSpace.s8,
        runSpacing: AppSpace.s8,
        children: [
          if (widget.onBring != null)
            _action(
              g,
              key: ValueKey('card_bring_${thought.id}'),
              icon: AppIcons.today,
              label: 'Bring to Today',
              onTap: widget.onBring,
            ),
          if (widget.onMakeTodo != null &&
              PalaceCard.offersTodo(thought, widget.now))
            _action(
              g,
              key: ValueKey('card_todo_${thought.id}'),
              icon: AppIcons.addTask,
              label: 'To-do',
              onTap: widget.onMakeTodo,
            ),
          _action(
            g,
            key: ValueKey('card_done_${thought.id}'),
            icon: thought.isCompleted ? AppIcons.replay : null,
            label: thought.isCompleted ? 'Reopen' : 'Done',
            onTap: widget.onDone,
          ),
          _action(
            g,
            key: ValueKey('card_edit_${thought.id}'),
            icon: AppIcons.edit,
            label: 'Edit',
            onTap: widget.onEdit,
          ),
          _action(
            g,
            key: ValueKey('card_archive_${thought.id}'),
            icon: archived ? AppIcons.unarchive : AppIcons.archive,
            label: archived ? 'Restore' : 'Archive',
            onTap: widget.onArchive,
          ),
          _action(
            g,
            key: ValueKey('card_more_${thought.id}'),
            icon: AppIcons.moreHoriz,
            label: 'More',
            onTap: widget.onMore,
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final g = context.glass;
    final dark = context.isDark;
    final appearance = widget.appearance;
    final minimal = appearance.style == ThoughtCardStyle.minimal;
    final padding = appearance.density == ThoughtCardDensity.comfortable
        ? AppSpace.s16
        : AppSpace.s12;
    final accentColor = boardAccentFor(g, thought);
    final filled = appearance.bubbleFilled && !dark && !minimal;
    final fill = filled
        ? g.elevated
        : (dark ? Colors.transparent : g.elevated.withValues(alpha: .55));
    final dimmed =
        thought.isCompleted || widget.place == ThoughtPlace.archivedToday;
    final borderColor = widget.isSelected
        ? g.clay
        : thought.isCompleted
        ? context.doneInk.withValues(alpha: dark ? .35 : .25)
        : Color.lerp(g.edge, accentColor.withValues(alpha: .20), .4)!;
    final moodIcon = boardMoodIcon(thought.mood);
    final high = isHighPriorityContent(thought.content);

    final lines = widget.isLocked
        ? const <ThoughtLine>[]
        : parseThoughtLines(displayContent(thought.content).trim());

    final cardShape = PalaceCard.shapeFor(
      appearance.style,
      Directionality.of(context),
    );
    final card = LayoutBuilder(
      builder: (context, constraints) {
        final textWidth = constraints.maxWidth - padding * 2 - 2;
        final overflow = _overflows(context, textWidth, lines);
        final listLike = listItems(displayContent(thought.content)).isNotEmpty;
        final showStrip =
            _expanded && !widget.isSelectionMode && !widget.isLocked;
        final style = resolveBulletStyle(
          thought.bulletStyle,
          appearance.defaultBullets,
        );
        final offerDone =
            showStrip &&
            listLike &&
            style != BulletStyle.bullet &&
            !thought.isCompleted &&
            !thought.isArchived &&
            allItemsDone(displayContent(thought.content));
        // docs/DESIGN_SYSTEM.md §3.3: light cards are a soft paper with a shadow and no
        // outline; dark cards are a fill with a hairline. Selection keeps an
        // accent border.
        final accentBorder = widget.isSelected;
        // A thought bubble carries its hue: a soft wash in the fill, a
        // tinted shadow by day and a tinted hairline by night.
        final base = dark ? g.surface : (filled ? fill : g.elevated);
        // See-through bubble with a border in the thought's colour.
        // Active checklist/market cards use slightly stronger backing so
        // compact 13.5 px rows stay effortless to read in bright daylight.
        final bubble = minimal || dimmed
            ? base
            : base.withValues(
                alpha: listLike ? (dark ? .72 : .88) : (dark ? .35 : .55),
              );
        return Container(
          decoration: BoxDecoration(
            color: bubble,
            // A chat-style bubble: one sharp corner, the rest round.
            borderRadius: cardShape,
            border: accentBorder
                ? Border.all(color: borderColor, width: 1.8)
                : Border.all(
                    color: minimal
                        ? borderColor
                        : accentColor.withValues(alpha: dark ? .45 : .40),
                    width: 1.2,
                  ),
            boxShadow: null,
          ),
          padding: EdgeInsets.all(padding),
          child: AnimatedSize(
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topLeft,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (moodIcon != null || high) ...[
                  Row(
                    children: [
                      if (moodIcon != null)
                        Icon(moodIcon, size: 15, color: accentColor),
                      if (high) ...[
                        const SizedBox(width: AppSpace.s6),
                        Icon(AppIcons.star, size: 15, color: g.clay),
                      ],
                    ],
                  ),
                  const SizedBox(height: AppSpace.s6),
                ],
                _body(context, g, lines, overflow),
                const SizedBox(height: AppSpace.s4),
                _footer(context, g, lines, overflow, accentColor),
                if (offerDone)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: AscentSmallButton(
                      key: ValueKey('card_all_done_${thought.id}'),
                      label: 'All done · Mark thought done',
                      glyph: AscentGlyph.check,
                      onPressed: widget.onDone,
                    ),
                  ),
                if (showStrip) _actionStrip(g),
              ],
            ),
          ),
        );
      },
    );

    Widget out = card;
    if (widget.isSelectionMode) {
      out = Stack(
        children: [
          card,
          PositionedDirectional(
            top: AppSpace.s8,
            end: AppSpace.s8,
            child: SelectionTick(selected: widget.isSelected),
          ),
        ],
      );
    }

    return Semantics(
      button: true,
      selected: widget.isSelected,
      expanded: _expanded,
      label: widget.isLocked
          ? 'Private commitment'
          : ThoughtFormat.plain(displayContent(thought.content)),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _onTap,
        onLongPress: widget.onLongPress,
        onDoubleTap: widget.isSelectionMode ? null : widget.onDoubleTap,
        // Opened from elsewhere: lit for a second, then just a card.
        child: AscentSpotlight(
          on: widget.highlight,
          borderRadius: cardShape,
          child: Opacity(opacity: dimmed ? .66 : 1, child: out),
        ),
      ),
    );
  }
}
