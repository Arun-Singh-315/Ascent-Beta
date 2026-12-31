import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../shared/widgets/ascent_snack_bar.dart';
import 'open_apps.dart';
import 'thing_action.dart';

/// Quick launcher descriptor for Indian food, grocery, and ride apps.
typedef QuickAppAction = ({KnownApp app, String verb});

/// Reuses [knownApps] from `thing_action.dart` so package IDs stay in one place.
final groceryQuickApps = <KnownApp>[
  knownApps['zepto']!,
  knownApps['blinkit']!,
  knownApps['swiggy']!,
];

final rideQuickApps = <KnownApp>[
  knownApps['ola']!,
  knownApps['rapido']!,
  knownApps['uber']!,
];

final foodQuickApps = <KnownApp>[knownApps['zomato']!, knownApps['swiggy']!];

/// Returns the matching quick app + repeat verb (`"Order again"` or
/// `"Book again"`) for a payment title or merchant key, or `null`.
QuickAppAction? quickAppForMerchant(String title, String? merchantKey) {
  final hay = '${title.toLowerCase()} ${(merchantKey ?? '').toLowerCase()}';
  if (hay.contains('swiggy') || hay.contains('instamart')) {
    return (app: knownApps['swiggy']!, verb: 'Order again');
  }
  if (hay.contains('zomato')) {
    return (app: knownApps['zomato']!, verb: 'Order again');
  }
  if (hay.contains('zepto')) {
    return (app: knownApps['zepto']!, verb: 'Order again');
  }
  if (hay.contains('blinkit') || hay.contains('grofers')) {
    return (app: knownApps['blinkit']!, verb: 'Order again');
  }
  if (hay.contains('rapido')) {
    return (app: knownApps['rapido']!, verb: 'Book again');
  }
  if (hay.contains('ola')) {
    return (app: knownApps['ola']!, verb: 'Book again');
  }
  if (hay.contains('uber')) {
    return (app: knownApps['uber']!, verb: 'Book again');
  }
  return null;
}

/// Launches [app] (falling back to web). When [copyText] is provided, copies
/// it to the clipboard first so the user can paste their grocery list right in.
Future<void> openQuickApp(
  BuildContext context,
  OpenApps apps,
  KnownApp app, {
  String? copyText,
}) async {
  if (copyText != null && copyText.trim().isNotEmpty) {
    await Clipboard.setData(ClipboardData(text: copyText.trim()));
  }
  final ok =
      await apps.launch(app.package) || await apps.view(Uri.parse(app.web));
  if (!context.mounted) return;
  if (copyText != null && copyText.trim().isNotEmpty) {
    AscentSnackBar.show(
      context,
      message: ok
          ? 'List copied — paste in ${app.name}'
          : 'List copied for ${app.name}',
    );
  } else if (!ok) {
    AscentSnackBar.show(context, message: 'Couldn’t open ${app.name}');
  }
}
