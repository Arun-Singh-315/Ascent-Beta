import 'package:intl/intl.dart';

/// Everything Ascent can say in a notification.
enum NotifyKind {
  dose,
  doseAgain,
  water,
  reminder,
  checkIn,
  planStep,
  recap,
  dayCheck,
  followUp,
  promise,
  brief,
  wrap,
  changed,
}

/// One thing a notification is about.
class NotifyItem {
  const NotifyItem(this.title, {this.detail = '', this.note = '', this.at});

  /// The thing itself ("Iron", "Call mom").
  final String title;

  /// A short fact that belongs to the title ("1 tablet", "in 10 min").
  final String detail;

  /// The line under it ("After food").
  final String note;
  final DateTime? at;
}

/// The words of one notification. Several [lines] show as a list.
class NotificationCopy {
  const NotificationCopy(this.title, this.lines, this.summary);
  final String title;
  final List<String> lines;

  /// Its area, beside the app's name ("Care · 8:00 am").
  final String summary;

  String get body => lines.join('\n');
}

const notifyTitleMax = 40;

/// "8:00 am".
String notifyClock(DateTime t) => DateFormat('h:mm a').format(t).toLowerCase();

String _clean(String s) => s.replaceAll(RegExp(r'\s+'), ' ').trim();

String _clip(String s, int max) {
  final runes = _clean(s).runes.toList();
  return runes.length <= max
      ? String.fromCharCodes(runes)
      : '${String.fromCharCodes(runes.take(max - 1)).trimRight()}…';
}

/// "[name] · [fact]" in at most 40 characters: the name gives way first,
/// and a fact that leaves it no room is left out.
String _head(String name, [String fact = '', String join = ' · ']) {
  final f = _clean(fact);
  final room = notifyTitleMax - f.length - join.length;
  return f.isEmpty || room < 12
      ? _clip(name, notifyTitleMax)
      : '${_clip(name, room)}$join$f';
}

/// Facts on one line, empty ones left out.
String _facts(Iterable<String> facts) => [
  for (final f in facts)
    if (f.trim().isNotEmpty) _clean(f),
].join(' · ');

String _count(int n, String one, [String? many]) =>
    '$n ${n == 1 ? one : many ?? '${one}s'}';

/// The one place notification words are written. They talk like a friend
/// who keeps track for you ("Time for your Iron", "Did you take it?"), and
/// still say the facts: what, how much, when. Short (40 characters a title),
/// no emoji, no "Tap to open". [alsoOpen] are doses from earlier that day still open.
/// [redact] hides what it is about (app lock).
NotificationCopy notificationCopyFor(
  NotifyKind kind,
  List<NotifyItem> items, {
  List<NotifyItem> alsoOpen = const [],
  bool redact = false,
}) {
  assert(items.isNotEmpty);
  final one = items.length == 1;
  final first = items.first;
  final at = first.at == null ? '' : notifyClock(first.at!);
  const hidden = 'Open Ascent to see it';

  switch (kind) {
    case NotifyKind.dose || NotifyKind.doseAgain:
      final again = kind == NotifyKind.doseAgain;
      final from = again ? 'From $at' : at;
      return NotificationCopy(
        again
            ? one
                  ? 'Did you take ${_clip(first.title, notifyTitleMax - 15)}?'
                  : 'Did you take your ${items.length} medicines?'
            : one
            ? _head('Time for ${first.title}', first.detail, ', ')
            : 'Time for your ${items.length} medicines',
        [
          if (one)
            again
                ? _facts(['It was due at $at', first.note])
                : _facts([first.note, if (at.isNotEmpty) 'due $at'])
          else ...[
            if (again) from,
            for (final i in items) _facts([i.title, i.detail]),
          ],
          if (alsoOpen.isNotEmpty)
            'Still open: ${[for (final i in alsoOpen.take(3)) '${_clean(i.title)} ${notifyClock(i.at!)}', if (alsoOpen.length > 3) '+${alsoOpen.length - 3} more'].join(', ')}',
        ],
        _facts(['Care', at]),
      );
    case NotifyKind.water:
      return NotificationCopy(_head('Sip some water', first.detail), [
        first.note,
      ], 'Care');
    case NotifyKind.reminder:
      final title = _head(first.title, at);
      // The whole of a long reminder is in the line below.
      final cut = !title.startsWith(_clean(first.title));
      return NotificationCopy(title, [
        cut ? _clean(first.title) : _facts(['It’s time', first.note]),
      ], isMoneyTitle(first.title) ? 'Money' : 'Plan');
    case NotifyKind.checkIn:
      return NotificationCopy(
        'Did ${_clip(first.title, notifyTitleMax - 14)} happen?',
        [
          _facts(['A tap tells me', at]),
        ],
        'Plan',
      );
    case NotifyKind.planStep:
      if (one) {
        return NotificationCopy(
          redact ? 'Next in your plan' : _head(first.title, first.detail, ' '),
          [redact ? hidden : _clean(first.note)],
          'Plan',
        );
      }
      return NotificationCopy('${items.length} plan steps coming up', [
        if (redact)
          'Open Ascent to see them'
        else
          for (final i in items) _clean(i.title),
      ], 'Plan');
    case NotifyKind.recap:
      return NotificationCopy(
        redact ? 'How your plan went' : _head(first.title, first.detail),
        [redact ? hidden : _clean(first.note)],
        'Plan',
      );
    case NotifyKind.dayCheck:
      return NotificationCopy('All good with you?', [
        if (!redact) _clean(first.title),
        'I’ve paused your plan reminders for now',
      ], 'Plan');
    case NotifyKind.followUp:
      if (redact) {
        return const NotificationCopy('Did you get to it?', [hidden], 'Plan');
      }
      return one
          ? NotificationCopy(_head(first.title), [
              _facts(['Did you get to it?', at]),
            ], 'Plan')
          : NotificationCopy('Did you get to these?', [
              for (final i in items) _clean(i.title),
            ], 'Plan');
    case NotifyKind.promise:
      return NotificationCopy(_head(first.title), [
        _clean(first.note),
      ], 'Promise');
    case NotifyKind.brief:
      return NotificationCopy(_head(first.title), [
        for (final i in items.skip(1)) _clean(i.title),
      ], 'Today');
    case NotifyKind.wrap:
      return NotificationCopy('${_count(items.length, 'thing')} still open', [
        if (redact)
          'Open Ascent to see them'
        else
          for (final i in items) _clean(i.title),
      ], 'Today');
    case NotifyKind.changed:
      return NotificationCopy('Your plan changed', [
        _clean(first.title),
      ], 'Plan');
  }
}

final _money = RegExp(
  r'₹|\b(sip|emi|pay|payment|bill|rent|recharge|fees?|tax|premium|invoice|'
  r'electricity|broadband|subscription|renews?|mutual fund|credit card)\b',
  caseSensitive: false,
);

/// Whether a reminder is about paying for something.
bool isMoneyTitle(String title) => _money.hasMatch(title);
