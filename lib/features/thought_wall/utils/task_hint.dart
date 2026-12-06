import '../../../core/services/quick_add_parser.dart';

/// Verbs that usually start something to do, not something to think about.
const _taskVerbs = {
  'book',
  'buy',
  'call',
  'cancel',
  'check',
  'clean',
  'email',
  'file',
  'finish',
  'fix',
  'get',
  'meet',
  'message',
  'order',
  'pay',
  'pick',
  'prepare',
  'print',
  'renew',
  'reply',
  'return',
  'schedule',
  'send',
  'submit',
  'text',
  'visit',
  'write',
};

/// True when a thought reads like a to-do ("call mom at 6", "pay rent
/// tomorrow"), so Mind can offer "To-do" right on the card. Short, single
/// line and either starts with a task verb or names a day or time.
bool looksLikeTask(String text, {DateTime? now}) {
  final line = text.trim();
  if (line.isEmpty || line.contains('\n') || line.length > 80) return false;
  final first = line
      .split(RegExp(r'\s+'))
      .first
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z]'), '');
  if (_taskVerbs.contains(first)) return true;
  final at = now ?? DateTime.now();
  final parsed = parseQuickAdd(line, at);
  if (parsed.hasTime) return true;
  // "today" is common in reflections ("all good today"); another day isn't.
  final day = parsed.day;
  return day != null &&
      !(day.year == at.year && day.month == at.month && day.day == at.day);
}
