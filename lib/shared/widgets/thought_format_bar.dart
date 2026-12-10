import '../../core/services/haptics.dart';
import 'package:ascent/shared/icons/app_icons.dart';
import 'package:flutter/material.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../utils/thought_format.dart';

/// The formatting row shown under a thought field while typing: Bullet,
/// Checklist, Highlight, Bold and Heading. Each button edits the text in
/// place (see [ThoughtFormat]) and keeps the keyboard up.
class ThoughtFormatBar extends StatelessWidget {
  const ThoughtFormatBar({
    super.key,
    required this.controller,
    this.focusNode,
    this.enabled = true,
  });

  final TextEditingController controller;
  final FocusNode? focusNode;
  final bool enabled;

  void _apply(TextEditingValue Function(TextEditingValue) edit) {
    AscentHaptics.selectionClick();
    controller.value = edit(controller.value);
    focusNode?.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    // Part of the field: tapping a button does not close the keyboard.
    return TextFieldTapRegion(
      child: ValueListenableBuilder<TextEditingValue>(
        valueListenable: controller,
        builder: (context, value, _) {
          final line = ThoughtFormat.lineMarker(value);
          Widget button(
            String id,
            IconData icon,
            String label,
            bool on,
            TextEditingValue Function(TextEditingValue) edit,
          ) => _FormatButton(
            key: ValueKey('thought_format_$id'),
            icon: icon,
            label: label,
            on: on,
            onTap: enabled ? () => _apply(edit) : null,
          );
          return SingleChildScrollView(
            key: const ValueKey('thought_format_bar'),
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            child: Row(
              children: [
                button(
                  'bullet',
                  AppIcons.formatListBulleted,
                  'Bullet',
                  line == ThoughtFormat.bullet,
                  (v) => ThoughtFormat.toggleLine(v, ThoughtFormat.bullet),
                ),
                button(
                  'checklist',
                  AppIcons.checkCircleOutline,
                  'Checklist',
                  line == ThoughtFormat.checklist,
                  (v) => ThoughtFormat.toggleLine(v, ThoughtFormat.checklist),
                ),
                button(
                  'highlight',
                  AppIcons.borderColor,
                  'Highlight',
                  false,
                  (v) => ThoughtFormat.toggleWrap(v, ThoughtFormat.highlight),
                ),
                button(
                  'bold',
                  AppIcons.formatBold,
                  'Bold',
                  false,
                  (v) => ThoughtFormat.toggleWrap(v, ThoughtFormat.bold),
                ),
                button(
                  'heading',
                  AppIcons.title,
                  'Heading',
                  line == ThoughtFormat.heading,
                  (v) => ThoughtFormat.toggleLine(v, ThoughtFormat.heading),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _FormatButton extends StatelessWidget {
  const _FormatButton({
    super.key,
    required this.icon,
    required this.label,
    required this.on,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool on;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final fg = on ? t.action : t.labelSecondary;
    return Semantics(
      button: true,
      toggled: on,
      label: label,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
          child: Center(
            child: Opacity(
              opacity: onTap == null ? .4 : 1,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 140),
                margin: const EdgeInsets.only(right: 6),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: on ? t.actionTint : Colors.transparent,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: on ? t.actionTint : t.separator),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icon, size: 16, color: fg),
                    const SizedBox(width: 5),
                    Text(
                      label,
                      style: AscentTextStyles.meta.copyWith(color: fg),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
