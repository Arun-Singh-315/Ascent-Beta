import '../../core/services/haptics.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../icons/app_icons.dart';
import '../widgets/ascent_action_menu.dart';
import '../widgets/ascent_button.dart';
import '../widgets/ascent_snack_bar.dart';

/// Sends text to WhatsApp, or any app, or copies it. One place for every
/// "Share" in Ascent, so it looks and works the same everywhere.
abstract class ShareOut {
  /// Opens WhatsApp with [text] ready; false if WhatsApp isn't installed.
  Future<bool> whatsapp(String text);
  Future<void> sheet(String text, {String? subject});
}

class DeviceShareOut implements ShareOut {
  static const _channel = MethodChannel('ascent/whatsapp');

  @override
  Future<bool> whatsapp(String text) async {
    try {
      return await _channel.invokeMethod<bool>('send', {'text': text}) ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> sheet(String text, {String? subject}) =>
      SharePlus.instance.share(ShareParams(text: text, subject: subject));
}

/// Swapped in tests.
ShareOut shareOut = DeviceShareOut();

/// Straight to WhatsApp; falls back to the share sheet when it's missing.
Future<void> shareToWhatsApp(String text, {String? subject}) async {
  AscentHaptics.lightImpact();
  if (!await shareOut.whatsapp(text)) {
    await shareOut.sheet(text, subject: subject);
  }
}

/// The share menu: WhatsApp, other apps, or copy.
Future<void> showShareMenu(
  BuildContext context,
  String text, {
  String title = 'Share',
  String? subject,
}) async {
  final pick = await showAscentActionMenu<String>(
    context: context,
    title: title,
    actions: const [
      AscentAction('whatsapp', 'WhatsApp', AppIcons.whatsapp),
      AscentAction('more', 'Other apps', AppIcons.share),
      AscentAction('copy', 'Copy text', AppIcons.copy),
    ],
  );
  if (!context.mounted || pick == null) return;
  switch (pick) {
    case 'whatsapp':
      await shareToWhatsApp(text, subject: subject);
    case 'more':
      AscentHaptics.lightImpact();
      await shareOut.sheet(text, subject: subject);
    case 'copy':
      await Clipboard.setData(ClipboardData(text: text));
      if (context.mounted) {
        AscentSnackBar.show(context, message: 'Copied', icon: AppIcons.copy);
      }
  }
}

/// A "Share" icon for an app bar that opens [showShareMenu].
class ShareAction extends StatelessWidget {
  const ShareAction({
    super.key,
    required this.text,
    this.title = 'Share',
    this.tooltip = 'Share',
  });

  /// Built when tapped, so it is always current.
  final String Function() text;
  final String title, tooltip;

  @override
  Widget build(BuildContext context) => AscentButton.icon(
    icon: AppIcons.share,
    tooltip: tooltip,
    semanticLabel: tooltip,
    onPressed: () => showShareMenu(context, text(), title: title),
  );
}
