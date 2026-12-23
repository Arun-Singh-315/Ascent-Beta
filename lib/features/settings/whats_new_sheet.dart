import 'package:ascent/shared/icons/app_icons.dart';
import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/surface_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_sheet.dart';

/// Plain-language changelog of what changed in the latest Ascent update.
class WhatsNewSheet extends StatelessWidget {
  const WhatsNewSheet({super.key, this.version = '1.0.0'});

  final String version;

  static const _updates = <(String, String)>[
    (
      'Calm dark mode & transparent buttons',
      'Removed bright button glow and drop shadows at night. Buttons now use clean transparent-inner bordered pills that are easy on the eyes.',
    ),
    (
      'Single-view Hydration',
      'Everything fits in one screen with a smart ml input bar, bell icon for reminders, and clean sheets for today’s logs and weekly trends.',
    ),
    (
      'Focus setup & practical workspace',
      'Start with a clean setup card (no chip wall), integrated Music inside the timer ring, a switchable Today queue, and inline weekly history.',
    ),
    (
      'Mindspace Read mode & cleaner Merge',
      'Toggle distraction-free Read mode from a text-only button, hide tabs under Filter, archive immediately, and merge without leaving duplicates.',
    ),
    (
      'Obsidian Home header & 2-line Thoughts',
      'Edge-to-edge dark header with live Trip summary, numbered shortcut badges, static briefings (no ticking clocks), and compact 2-line thoughts.',
    ),
    (
      'Settings Hub & Bank-style Money',
      'Organised Settings with Search, all permissions under one roof, explicit Save for names, and a simple Money ledger with inline sorting.',
    ),
  ];

  static Future<void> show(BuildContext context) async {
    var version = '1.0.0';
    try {
      final info = await PackageInfo.fromPlatform();
      if (info.version.isNotEmpty) version = info.version;
    } catch (_) {}
    if (!context.mounted) return;
    await showAscentSheet<void>(
      context: context,
      builder: (ctx) => WhatsNewSheet(version: version),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      key: const ValueKey('settings_whats_new_sheet'),
      padding: const EdgeInsets.fromLTRB(
        AppSpace.s20,
        AppSpace.s16,
        AppSpace.s20,
        AppSpace.s20,
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.72,
        ),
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
                        'What’s new',
                        style: AscentTextStyles.nowTitle.copyWith(
                          color: t.label,
                        ),
                      ),
                      Text(
                        'Version $version · December 2026',
                        style: AscentTextStyles.meta.copyWith(
                          color: t.labelSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                AscentButton.icon(
                  icon: AppIcons.close,
                  tooltip: 'Close',
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
            const SizedBox(height: AppSpace.s12),
            Flexible(
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: _updates.length,
                separatorBuilder: (_, _) =>
                    Divider(height: 1, color: t.separator),
                itemBuilder: (_, i) {
                  final (title, detail) = _updates[i];
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: AscentTextStyles.label.copyWith(
                            color: t.label,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          detail,
                          style: AscentTextStyles.meta.copyWith(
                            color: t.labelSecondary,
                            height: 1.4,
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: AppSpace.s12),
            AscentButton.primary(
              label: 'Got it',
              expanded: true,
              onPressed: () => Navigator.of(context).pop(),
            ),
          ],
        ),
      ),
    );
  }
}
