import '../contacts/phone_contacts.dart';

/// What a to-do lets you do right away, read from its own words: "Call mom"
/// calls, "Text Rahul" opens his chat, "Watch Dune trailer" opens YouTube,
/// "Listen to Arijit" plays music, "Go to Phoenix mall" opens directions,
/// "Order dinner on Swiggy" opens Swiggy. Labels are the button's words. Pure, so it is cheap on every row.
enum ThingActionKind {
  call,
  message,
  email,
  link,
  watch,
  listen,
  directions,
  app,
}

/// An app a to-do can name, its Android package and a web address to fall
/// back on when it isn't installed.
typedef KnownApp = ({String name, String package, String web});

const knownApps = <String, KnownApp>{
  'telegram': (
    name: 'Telegram',
    package: 'org.telegram.messenger',
    web: 'https://web.telegram.org',
  ),
  'swiggy': (
    name: 'Swiggy',
    package: 'in.swiggy.android',
    web: 'https://www.swiggy.com',
  ),
  'zomato': (
    name: 'Zomato',
    package: 'com.application.zomato',
    web: 'https://www.zomato.com',
  ),
  'blinkit': (
    name: 'Blinkit',
    package: 'com.grofers.customerapp',
    web: 'https://blinkit.com',
  ),
  'zepto': (
    name: 'Zepto',
    package: 'com.zeptoconsumerapp',
    web: 'https://www.zeptonow.com',
  ),
  'uber': (name: 'Uber', package: 'com.ubercab', web: 'https://m.uber.com'),
  'ola': (
    name: 'Ola',
    package: 'com.olacabs.customer',
    web: 'https://book.olacabs.com',
  ),
  'rapido': (
    name: 'Rapido',
    package: 'com.rapido.passenger',
    web: 'https://www.rapido.bike',
  ),
  'amazon': (
    name: 'Amazon',
    package: 'in.amazon.mShop.android.shopping',
    web: 'https://www.amazon.in',
  ),
  'flipkart': (
    name: 'Flipkart',
    package: 'com.flipkart.android',
    web: 'https://www.flipkart.com',
  ),
  'myntra': (
    name: 'Myntra',
    package: 'com.myntra.android',
    web: 'https://www.myntra.com',
  ),
  'gpay': (
    name: 'Google Pay',
    package: 'com.google.android.apps.nbu.paisa.user',
    web: 'https://pay.google.com',
  ),
  'google pay': (
    name: 'Google Pay',
    package: 'com.google.android.apps.nbu.paisa.user',
    web: 'https://pay.google.com',
  ),
  'phonepe': (
    name: 'PhonePe',
    package: 'com.phonepe.app',
    web: 'https://www.phonepe.com',
  ),
  'paytm': (
    name: 'Paytm',
    package: 'net.one97.paytm',
    web: 'https://paytm.com',
  ),
  'cred': (
    name: 'CRED',
    package: 'com.dreamplug.androidapp',
    web: 'https://cred.club',
  ),
  'zerodha': (
    name: 'Kite',
    package: 'com.zerodha.kite3',
    web: 'https://kite.zerodha.com',
  ),
  'kite': (
    name: 'Kite',
    package: 'com.zerodha.kite3',
    web: 'https://kite.zerodha.com',
  ),
  'groww': (
    name: 'Groww',
    package: 'com.nextbillion.groww',
    web: 'https://groww.in',
  ),
  'netflix': (
    name: 'Netflix',
    package: 'com.netflix.mediaclient',
    web: 'https://www.netflix.com',
  ),
  'prime video': (
    name: 'Prime Video',
    package: 'com.amazon.avod.thirdpartyclient',
    web: 'https://www.primevideo.com',
  ),
  'hotstar': (
    name: 'Hotstar',
    package: 'in.startv.hotstar',
    web: 'https://www.hotstar.com',
  ),
  'instagram': (
    name: 'Instagram',
    package: 'com.instagram.android',
    web: 'https://www.instagram.com',
  ),
  'linkedin': (
    name: 'LinkedIn',
    package: 'com.linkedin.android',
    web: 'https://www.linkedin.com',
  ),
  'gmail': (
    name: 'Gmail',
    package: 'com.google.android.gm',
    web: 'https://mail.google.com',
  ),
  'photos': (
    name: 'Photos',
    package: 'com.google.android.apps.photos',
    web: 'https://photos.google.com',
  ),
  'gallery': (
    name: 'Photos',
    package: 'com.google.android.apps.photos',
    web: 'https://photos.google.com',
  ),
  'leetcode': (
    name: 'LeetCode',
    package: 'com.leetcode.android',
    web: 'https://leetcode.com',
  ),
  'irctc': (
    name: 'IRCTC',
    package: 'cris.org.in.prs.ima',
    web: 'https://www.irctc.co.in',
  ),
};

class ThingAction {
  const ThingAction(
    this.kind, {
    required this.label,
    this.target,
    this.uri,
    this.app,
  });

  final ThingActionKind kind;

  /// The button's word: "Call", "Message", "Watch", "Directions", "Swiggy".
  final String label;

  /// Who to call, text or email ("mom"); null for the other kinds.
  final String? target;

  /// What opens: a search, a map or a link.
  final Uri? uri;

  /// The app it opens in, when one is named.
  final KnownApp? app;

  @override
  bool operator ==(Object other) =>
      other is ThingAction &&
      other.kind == kind &&
      other.label == label &&
      other.target == target &&
      other.uri == uri &&
      other.app == app;

  @override
  int get hashCode => Object.hash(kind, label, target, uri, app);

  @override
  String toString() =>
      'ThingAction($kind, $label, $target, $uri, ${app?.name})';
}

final _url = RegExp(
  r'https?://[^\s<>"]+|\b(?:t|telegram)\.me/[A-Za-z0-9_+/-]+',
  caseSensitive: false,
);
final _tail = RegExp(
  r'\s+(?:at|on|tomorrow|today|tonight|in|by|before|after|about|re|regarding|for|to|this|next|every|morning|evening|afternoon)\b.*$',
  caseSensitive: false,
);
final _when = RegExp(
  r'\s+(?:at\s+\d+|tomorrow|today|tonight|by\s+\d+|before\s+\d+|after\s+\d+|this\s+(?:morning|evening|afternoon|week)|next\s+\w+|every\s+\w+|(?:in\s+)?the\s+(?:morning|evening|afternoon))\b.*$',
  caseSensitive: false,
);

String _clean(String s) => s
    .replaceAll(RegExp(r'[^\p{L}\p{N}\s.&\x27-]', unicode: true), '')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

/// A person's name after a verb ("text mom at 6" → "mom"), or null when it
/// doesn't read like one.
String? _person(String rest) {
  final name = _clean(rest.replaceFirst(_tail, ''));
  if (name.isEmpty || name.split(' ').length > 3) return null;
  // "the team", "everyone": not one person to reach.
  if (RegExp(
    r'^(?:the|all|everyone|everybody)\b',
    caseSensitive: false,
  ).hasMatch(name)) {
    return null;
  }
  return name;
}

/// What [title] (or a link in [notes]) lets you do, or null for a plain to-do.
ThingAction? thingActionFor(String title, {String? notes}) {
  final t = title.trim();
  final lower = t.toLowerCase();

  final who = callTarget(t);
  if (who != null) {
    return ThingAction(ThingActionKind.call, label: 'Call', target: who);
  }

  final msg = RegExp(
    r'^(?:text|message|msg|whatsapp|ping|wish)\s+(.+)$',
    caseSensitive: false,
  ).firstMatch(t);
  if (msg != null) {
    final name = _person(
      msg
          .group(1)!
          .replaceFirst(
            RegExp(
              r'\s+(?:happy|a\s+happy|good\s+luck|congrats|congratulations|about|re|regarding)\b.*$',
              caseSensitive: false,
            ),
            '',
          ),
    );
    if (name != null) {
      return ThingAction(
        ThingActionKind.message,
        label: 'Message',
        target: name,
      );
    }
  }

  final mail = RegExp(
    r'^(?:e-?mail|mail)\s+(.+)$',
    caseSensitive: false,
  ).firstMatch(t);
  if (mail != null) {
    final name = _person(mail.group(1)!);
    if (name != null && !RegExp(r'\binbox\b').hasMatch(name.toLowerCase())) {
      return ThingAction(ThingActionKind.email, label: 'Email', target: name);
    }
  }

  final link =
      _url.firstMatch(t) ?? (notes == null ? null : _url.firstMatch(notes));
  if (link != null) {
    final raw = link.group(0)!.replaceFirst(RegExp(r'[.,)]+$'), '');
    final uri = Uri.tryParse(
      raw.toLowerCase().startsWith('http') ? raw : 'https://$raw',
    );
    if (uri != null && uri.host.isNotEmpty) {
      final yt = uri.host.contains('youtu');
      return ThingAction(
        ThingActionKind.link,
        label: yt ? 'Watch' : 'Open',
        uri: uri,
      );
    }
  }

  // The app it names, if any ("on Swiggy", "book an Uber").
  KnownApp? app;
  for (final e in knownApps.entries) {
    if (RegExp('\\b${RegExp.escape(e.key)}\\b').hasMatch(lower)) {
      app = e.value;
      break;
    }
  }

  final watch = RegExp(r'^watch\s+(.+)$', caseSensitive: false).firstMatch(t);
  if (watch != null) {
    var q = watch.group(1)!.replaceFirst(_when, '');
    final onYouTube = RegExp(
      r'\s+on\s+(?:youtube|yt)\b.*$',
      caseSensitive: false,
    );
    if (app == null || onYouTube.hasMatch(q)) {
      q = _clean(q.replaceFirst(onYouTube, ''));
      if (q.isNotEmpty) {
        return ThingAction(
          ThingActionKind.watch,
          label: 'Watch',
          uri: Uri.https('www.youtube.com', '/results', {'search_query': q}),
        );
      }
    }
  }

  final listen = RegExp(
    r'^(?:listen\s+to|play)\s+(.+)$',
    caseSensitive: false,
  ).firstMatch(t);
  if (listen != null) {
    final rest = listen.group(1)!;
    final isPlay = lower.startsWith('play');
    final spotify = RegExp(r'\bspotify\b', caseSensitive: false).hasMatch(rest);
    final music = RegExp(
      r'\b(?:song|songs|music|playlist|album|podcast|spotify|youtube|yt music|gaana|jiosaavn)\b',
      caseSensitive: false,
    ).hasMatch(rest);
    // "Play cricket" is a game, not a song.
    if (!isPlay || music) {
      final q = _clean(
        rest
            .replaceFirst(_when, '')
            .replaceFirst(
              RegExp(
                r'\s+on\s+(?:spotify|youtube music|yt music|youtube)\b.*$',
                caseSensitive: false,
              ),
              '',
            ),
      );
      if (q.isNotEmpty) {
        return ThingAction(
          ThingActionKind.listen,
          label: 'Play',
          uri: spotify
              ? Uri.parse('spotify:search:${Uri.encodeComponent(q)}')
              : Uri.https('music.youtube.com', '/search', {'q': q}),
        );
      }
    }
  }

  final go = RegExp(
    r'^(?:go\s+to|drive\s+to|navigate\s+to|head\s+to|visit|reach|pick\s+up\s+.+?\s+from|drop\s+.+?\s+at)\s+(?:the\s+)?(.+)$',
    caseSensitive: false,
  ).firstMatch(t);
  if (go != null && app == null) {
    final place = _clean(go.group(1)!.replaceFirst(_when, ''));
    const notPlaces = {'sleep', 'bed', 'toilet', 'washroom', 'bathroom', 'loo'};
    if (place.isNotEmpty && !notPlaces.contains(place.toLowerCase())) {
      return ThingAction(
        ThingActionKind.directions,
        label: 'Directions',
        uri: Uri.parse('geo:0,0?q=${Uri.encodeComponent(place)}'),
      );
    }
  }

  if (app != null) {
    return ThingAction(
      ThingActionKind.app,
      label: 'Open ${app.name}',
      app: app,
    );
  }
  return null;
}
