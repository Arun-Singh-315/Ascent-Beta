import 'package:ascent/shared/icons/app_icons.dart';
import 'package:flutter/material.dart';

import '../../app/theme/glass_theme.dart';
import '../../app/theme/shared_control_tokens.dart';
import 'ascent_dialog.dart';

class AscentAction<T> {
  const AscentAction(
    this.value,
    this.label,
    this.icon, {
    this.destructive = false,
    this.group,
    this.quick = false,
  });
  final T value;
  final String label;
  final IconData icon;
  final bool destructive;

  /// A section heading ("When", "Organise"); shown above the first action
  /// of each group, so long menus read in sets.
  final String? group;

  /// An everyday action: shown as a big button in the row at the top (up to
  /// four), so the common ones are one glance away and the list stays short.
  final bool quick;
}

/// One calm, centered action dialog for three-dots and overflow entry points.
/// Appears directly in the viewport center with a frosted background,
/// completely eliminating awkward bottom-bezel reaches.
Future<T?> showAscentActionMenu<T>({
  required BuildContext context,
  required String title,
  required List<AscentAction<T>> actions,
}) => showAscentFrostedDialog<T>(
  context: context,
  builder: (ctx) {
    final g = ctx.glass;
    final quick = [
      for (final a in actions)
        if (a.quick) a,
    ].take(4).toList();
    // The rest, in their groups and order (destructive ones last, alone).
    final sections = <(String?, List<AscentAction<T>>)>[];
    for (final a in actions) {
      if (quick.contains(a)) continue;
      final key = a.destructive ? null : a.group;
      if (sections.isEmpty ||
          sections.last.$1 != key ||
          a.destructive != sections.last.$2.last.destructive) {
        sections.add((key, [a]));
      } else {
        sections.last.$2.add(a);
      }
    }
    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: Container(
          decoration: BoxDecoration(
            color: g.elevated,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: g.line, width: 1.0),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: g.isDark ? 0.35 : 0.10),
                blurRadius: 24,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: g.ink,
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          height: 1.30,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton(
                      tooltip: 'Close actions',
                      onPressed: () => Navigator.pop(ctx),
                      icon: Icon(AppIcons.close, color: g.inkMuted, size: 20),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                if (quick.isNotEmpty) ...[
                  Row(
                    children: [
                      for (final (i, a) in quick.indexed) ...[
                        if (i > 0) const SizedBox(width: 8),
                        Expanded(
                          child: _QuickTile(action: a, ctx: ctx),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 12),
                ],
                for (final section in sections) ...[
                  if (section.$1 != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4, left: 4),
                      child: Text(
                        section.$1!,
                        style: TextStyle(
                          color: g.inkMuted,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  // One rounded group per section, hairlines between rows:
                  // a short list, not a stack of boxes.
                  Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    decoration: BoxDecoration(
                      color: g.ink.withValues(alpha: .035),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      children: [
                        for (final (i, a) in section.$2.indexed) ...[
                          if (i > 0)
                            Divider(
                              height: 1,
                              thickness: 1,
                              indent: 48,
                              color: g.line,
                            ),
                          _ListRow(action: a, ctx: ctx),
                        ],
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  },
);

/// A big square-ish button for an everyday action: icon over label.
class _QuickTile<T> extends StatelessWidget {
  const _QuickTile({required this.action, required this.ctx});
  final AscentAction<T> action;
  final BuildContext ctx;

  @override
  Widget build(BuildContext context) {
    final g = context.glass;
    final ink = g.isDark
        ? SharedControlColors.actionBlueDark
        : SharedControlColors.actionBlue;
    return Material(
      color: ink.withValues(alpha: g.isDark ? .16 : .09),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        key: ValueKey('action_quick_${action.value}'),
        borderRadius: BorderRadius.circular(14),
        onTap: () => Navigator.pop(ctx, action.value),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 64),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(action.icon, size: 22, color: ink),
                const SizedBox(height: 6),
                Text(
                  action.label,
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: g.ink,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    height: 1.2,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One compact row of the list: icon, label. 48 pt tall.
class _ListRow<T> extends StatelessWidget {
  const _ListRow({required this.action, required this.ctx});
  final AscentAction<T> action;
  final BuildContext ctx;

  @override
  Widget build(BuildContext context) {
    final g = context.glass;
    final ink = action.destructive
        ? SharedControlColors.errorInk(g.isDark)
        : (g.isDark
              ? SharedControlColors.actionBlueDark
              : SharedControlColors.actionBlue);
    return InkWell(
      onTap: () => Navigator.pop(ctx, action.value),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: [
              Icon(action.icon, size: 20, color: ink),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  action.label,
                  style: TextStyle(
                    color: action.destructive ? ink : g.ink,
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                    height: 1.3,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
