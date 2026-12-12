import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../contacts/phone_contacts.dart';
import 'thing_action.dart';

/// Opens links, apps and chats on the phone. Swapped out in tests.
class OpenApps {
  const OpenApps();
  static const _channel = MethodChannel('ascent/open');

  Future<bool> _ask(String method, Map<String, Object?> args) async {
    try {
      return await _channel.invokeMethod<bool>(method, args) ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Opens [uri], in [package] when it's installed.
  Future<bool> view(Uri uri, {String? package}) =>
      _ask('view', {'uri': '$uri', 'package': package});

  /// Opens an installed app; false when it isn't there.
  Future<bool> launch(String package) => _ask('launch', {'package': package});

  /// A WhatsApp chat with [phone], or SMS when WhatsApp is missing.
  Future<bool> chat(String phone) => _ask('chat', {'phone': phone});
}

final openAppsProvider = Provider<OpenApps>((_) => const OpenApps());

const _youtube = 'com.google.android.youtube';
const _telegram = 'org.telegram.messenger';
const _ytMusic = 'com.google.android.apps.youtube.music';
const _spotify = 'com.spotify.music';
const _maps = 'com.google.android.apps.maps';
const _gmail = 'com.google.android.gm';

/// Does [action] for a to-do called [title]: the app first, then the web.
/// Calls and chats need [who]; without it they return false. Needs no
/// screen, so a notification button can use it too.
Future<bool> openThing(
  OpenApps apps,
  PhoneContacts phone,
  ThingAction action, {
  required String title,
  PhoneContact? who,
}) async {
  final uri = action.uri;
  switch (action.kind) {
    case ThingActionKind.call:
      if (who == null) return false;
      return await phone.call(who.phone) != 'none';
    case ThingActionKind.message:
      return who != null && await apps.chat(who.phone);
    case ThingActionKind.email:
      return apps.view(
        Uri(scheme: 'mailto', query: 'subject=${Uri.encodeComponent(title)}'),
        package: _gmail,
      );
    case ThingActionKind.watch:
    case ThingActionKind.link:
      final yt = uri!.host.contains('youtu');
      // A Telegram channel opens in Telegram (its web page otherwise).
      if (uri.host == 't.me' || uri.host == 'telegram.me') {
        return await apps.view(uri, package: _telegram) || await apps.view(uri);
      }
      return apps.view(uri, package: yt ? _youtube : null);
    case ThingActionKind.listen:
      if (uri!.scheme == 'spotify') {
        return await apps.view(uri, package: _spotify) ||
            await apps.view(
              Uri.https(
                'open.spotify.com',
                '/search/${uri.path.replaceFirst('search:', '')}',
              ),
            );
      }
      return apps.view(uri, package: _ytMusic);
    case ThingActionKind.directions:
      final place = uri!.queryParameters['q'] ?? title;
      return await apps.view(uri, package: _maps) ||
          await apps.view(
            Uri.https('www.google.com', '/maps/search/', {
              'api': '1',
              'query': place,
            }),
          );
    case ThingActionKind.app:
      final app = action.app!;
      return await apps.launch(app.package) ||
          await apps.view(Uri.parse(app.web));
  }
}
