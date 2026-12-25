import 'package:flutter/material.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/calm_blue_palette.dart';
import '../../app/theme/text_styles.dart';
import '../../core/promises/promise_parser.dart';
import '../../core/services/haptics.dart';
import '../../shared/icons/app_icons.dart';

/// Inserts [prefix] cleanly at the start of the current line (or on a new line
/// when the current line already has text) inside [controller].
void insertPromiseMarker(
  TextEditingController controller,
  String prefix, {
  VoidCallback? onChanged,
}) {
  AscentHaptics.selectionClick();
  final text = controller.text;
  final sel = controller.selection;
  final cursor = sel.isValid ? sel.start.clamp(0, text.length) : text.length;
  final before = text.substring(0, cursor);
  final after = text.substring(cursor);

  final atLineStart = before.isEmpty || before.endsWith('\n');
  final insertion = atLineStart ? prefix : '\n$prefix';
  final next = '$before$insertion$after';
  controller.value = TextEditingValue(
    text: next,
    selection: TextSelection.collapsed(offset: before.length + insertion.length),
  );
  onChanged?.call();
}

/// Crisp Harbor-contrast formatting strip right inside the promise writing box
/// (`• Bullet`, `☐ Check`, `1. List`, and conditional `Split`).
class PromiseFormatToolbar extends StatelessWidget {
  const PromiseFormatToolbar({
    super.key,
    required this.controller,
    required this.showSplit,
    required this.onSplit,
    required this.onChanged,
  });

  final TextEditingController controller;
  final bool showSplit;
  final VoidCallback onSplit;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        _FormatChip(
          label: '• Bullet',
          onTap: () =>
              insertPromiseMarker(controller, '• ', onChanged: onChanged),
        ),
        _FormatChip(
          label: '☐ Check',
          onTap: () =>
              insertPromiseMarker(controller, '☐ ', onChanged: onChanged),
        ),
        _FormatChip(
          label: '1. List',
          onTap: () {
            final count = controller.text
                .split('\n')
                .where((l) => RegExp(r'^\s*\d+[.)]\s+').hasMatch(l))
                .length;
            insertPromiseMarker(
              controller,
              '${count + 1}. ',
              onChanged: onChanged,
            );
          },
        ),
        if (showSplit)
          _FormatChip(
            label: 'Split points',
            accent: true,
            onTap: onSplit,
          ),
      ],
    );
  }
}

class _FormatChip extends StatelessWidget {
  const _FormatChip({
    required this.label,
    required this.onTap,
    this.accent = false,
  });

  final String label;
  final VoidCallback onTap;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: accent
              ? t.actionFill
              : (dark ? t.recessed : CalmBluePalette.recessed),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: accent
                ? t.actionFill
                : t.action.withValues(alpha: dark ? 0.25 : 0.14),
          ),
        ),
        child: Text(
          label,
          style: AscentTextStyles.meta.copyWith(
            color: accent ? t.onAction : t.action,
            fontSize: 11.6,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

/// Real-time formatted preview card rendered beneath the typing box so bullets,
/// checklists, and numbered points appear clean as the user writes.
class PromiseLivePreviewCard extends StatelessWidget {
  const PromiseLivePreviewCard({super.key, required this.rawText});
  final String rawText;

  @override
  Widget build(BuildContext context) {
    final lines = parsePromisePreviewLines(rawText);
    final hasStructure = lines.any((l) => l.kind != PromiseLineKind.plain) ||
        lines.length >= 2;
    if (!hasStructure || lines.isEmpty) return const SizedBox.shrink();

    final t = context.tokens;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: dark ? t.raised : t.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: t.action.withValues(alpha: dark ? 0.28 : 0.18)),
        boxShadow: dark
            ? null
            : const [
                BoxShadow(
                  color: CalmBluePalette.cardShadow,
                  blurRadius: 12,
                  offset: Offset(0, 4),
                ),
              ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(AppIcons.visibility, size: 13, color: t.action),
              const SizedBox(width: 6),
              Text(
                'PREVIEW',
                style: AscentTextStyles.eyebrow.copyWith(
                  color: t.action,
                  fontSize: 10.2,
                  letterSpacing: 0.9,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          for (final (i, line) in lines.indexed) ...[
            if (i > 0) const SizedBox(height: 6),
            if (line.kind == PromiseLineKind.plain)
              Text(
                line.text,
                style: AscentTextStyles.thoughtBook(
                  i == 0 ? 16.5 : 14.2,
                  height: 1.35,
                ).copyWith(
                  color: i == 0 ? t.label : t.labelSecondary,
                  fontWeight: i == 0 ? FontWeight.w600 : FontWeight.w400,
                ),
              )
            else
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 22,
                    child: Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: switch (line.kind) {
                        PromiseLineKind.checkboxDone => Icon(
                          AppIcons.checkCircle,
                          size: 16,
                          color: t.success,
                        ),
                        PromiseLineKind.checkbox => Icon(
                          AppIcons.radioButtonUnchecked,
                          size: 16,
                          color: t.action,
                        ),
                        PromiseLineKind.numbered => Text(
                          line.marker ?? '${i + 1}.',
                          style: AscentTextStyles.meta.copyWith(
                            color: t.action,
                            fontWeight: FontWeight.w700,
                            fontSize: 12.2,
                          ),
                        ),
                        _ => Padding(
                          padding: const EdgeInsets.only(top: 4, left: 4),
                          child: Container(
                            width: 6,
                            height: 6,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: t.actionFill,
                            ),
                          ),
                        ),
                      },
                    ),
                  ),
                  Expanded(
                    child: Text(
                      line.text,
                      style: AscentTextStyles.thoughtBook(
                        14.5,
                        height: 1.35,
                      ).copyWith(
                        color: line.kind == PromiseLineKind.checkboxDone
                            ? t.labelTertiary
                            : t.label,
                        decoration: line.kind == PromiseLineKind.checkboxDone
                            ? TextDecoration.lineThrough
                            : null,
                      ),
                    ),
                  ),
                ],
              ),
          ],
        ],
      ),
    );
  }
}

/// High-contrast selectable pill matching Ascent's Harbor Navy theme.
class PromiseSelectPill extends StatelessWidget {
  const PromiseSelectPill({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.activeFill,
    this.activeInk,
    this.padding = const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Color? activeFill;
  final Color? activeInk;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final bg = selected
        ? (activeFill ?? t.actionFill)
        : (dark ? t.surface : t.recessed);
    final fg = selected ? (activeInk ?? t.onAction) : t.label;
    final edge = selected
        ? (activeFill ?? t.actionFill)
        : t.action.withValues(alpha: dark ? 0.25 : 0.14);

    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: padding,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: edge, width: selected ? 1.2 : 1),
        ),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AscentTextStyles.meta.copyWith(
            color: fg,
            fontSize: 12.6,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
          ),
        ),
      ),
    );
  }
}
