import 'package:flutter/services.dart';

/// Light formatting for thoughts, stored as plain text so it works offline,
/// survives backups and reads fine anywhere it is not drawn:
///
/// * `• ` bullet line, `☐ ` checklist line, `# ` heading line
/// * `==words==` highlighted, `**words**` bold
///
/// These helpers edit a [TextEditingValue] the way a formatting bar does.
abstract final class ThoughtFormat {
  static const bullet = '• ';
  static const checklist = '☐ ';
  static const heading = '# ';
  static const highlight = '==';
  static const bold = '**';

  /// Any line marker this bar can set (and replaces when switching).
  static final _linePrefix = RegExp(
    r'^(\s*)(#\s|[☐☑]\s|[•\-*]\s|-->\s|->\s|→\s|\d{1,3}[.)]\s)?',
  );

  static ({int start, int end}) _lineAt(String text, int offset) {
    final start = offset == 0 ? 0 : text.lastIndexOf('\n', offset - 1) + 1;
    final nl = text.indexOf('\n', offset);
    return (start: start, end: nl < 0 ? text.length : nl);
  }

  /// The marker that starts the line at the caret ('• ', '☐ ', '# '), or
  /// null. Used to light up the active button.
  static String? lineMarker(TextEditingValue v) {
    final text = v.text;
    final at = v.selection.isValid
        ? v.selection.start.clamp(0, text.length)
        : text.length;
    final line = _lineAt(text, at);
    final m = _linePrefix.firstMatch(text.substring(line.start, line.end));
    final p = m?.group(2);
    if (p == null) return null;
    if (p.startsWith('#')) return heading;
    if (p.startsWith('☐') || p.startsWith('☑')) return checklist;
    return bullet;
  }

  /// Sets [prefix] on every line the selection touches, or removes it when
  /// all of them already have it. Other line markers are replaced.
  static TextEditingValue toggleLine(TextEditingValue v, String prefix) {
    var text = v.text;
    final sel = v.selection.isValid
        ? v.selection
        : TextSelection.collapsed(offset: text.length);
    final from = _lineAt(text, sel.start.clamp(0, text.length)).start;
    final to = _lineAt(text, sel.end.clamp(0, text.length)).end;
    final lines = text.substring(from, to).split('\n');
    final allHave = lines.every((l) => lineMarkerOf(l) == prefix);
    var shift = 0;
    final out = <String>[];
    for (final (i, l) in lines.indexed) {
      final m = _linePrefix.firstMatch(l)!;
      final indent = m.group(1) ?? '';
      final old = m.group(2) ?? '';
      final body = l.substring(m.end);
      // An empty line among several stays empty.
      if (lines.length > 1 && body.trim().isEmpty && old.isEmpty) {
        out.add(l);
        continue;
      }
      final next = allHave ? '$indent$body' : '$indent$prefix$body';
      if (i == 0) shift = next.length - l.length;
      out.add(next);
    }
    final replaced = out.join('\n');
    text = text.replaceRange(from, to, replaced);
    final delta = replaced.length - (to - from);
    final caret = sel.isCollapsed
        ? (sel.start + shift).clamp(from, from + replaced.length)
        : null;
    return TextEditingValue(
      text: text,
      selection: caret != null
          ? TextSelection.collapsed(offset: caret)
          : TextSelection(baseOffset: from, extentOffset: to + delta),
    );
  }

  /// The marker a single line starts with, normalised like [lineMarker].
  static String? lineMarkerOf(String line) => lineMarker(
    TextEditingValue(
      text: line,
      selection: const TextSelection.collapsed(offset: 0),
    ),
  );

  /// Wraps the selection in [mark] ('==' or '**'), or unwraps it when it is
  /// already wrapped. With no selection it marks the word at the caret, or
  /// inserts an empty pair on a blank spot and puts the caret inside.
  static TextEditingValue toggleWrap(TextEditingValue v, String mark) {
    final text = v.text;
    var sel = v.selection.isValid
        ? v.selection
        : TextSelection.collapsed(offset: text.length);
    var start = sel.start.clamp(0, text.length);
    var end = sel.end.clamp(0, text.length);
    if (start == end) {
      // The word around the caret.
      final word = RegExp(r'[^\s]');
      var a = start, b = start;
      while (a > 0 && word.hasMatch(text[a - 1])) {
        a--;
      }
      while (b < text.length && word.hasMatch(text[b])) {
        b++;
      }
      if (a == b) {
        return TextEditingValue(
          text: text.replaceRange(start, end, '$mark$mark'),
          selection: TextSelection.collapsed(offset: start + mark.length),
        );
      }
      start = a;
      end = b;
      sel = TextSelection(baseOffset: a, extentOffset: b);
    }
    final inner = text.substring(start, end);
    // Already wrapped, inside or just outside the selection: unwrap.
    if (inner.length >= mark.length * 2 &&
        inner.startsWith(mark) &&
        inner.endsWith(mark)) {
      final bare = inner.substring(mark.length, inner.length - mark.length);
      return TextEditingValue(
        text: text.replaceRange(start, end, bare),
        selection: TextSelection(
          baseOffset: start,
          extentOffset: start + bare.length,
        ),
      );
    }
    if (start >= mark.length &&
        end + mark.length <= text.length &&
        text.substring(start - mark.length, start) == mark &&
        text.substring(end, end + mark.length) == mark) {
      final t = text
          .replaceRange(end, end + mark.length, '')
          .replaceRange(start - mark.length, start, '');
      return TextEditingValue(
        text: t,
        selection: TextSelection(
          baseOffset: start - mark.length,
          extentOffset: end - mark.length,
        ),
      );
    }
    // Keep spaces outside the marks ("==word== ", not "==word ==").
    final lead = inner.length - inner.trimLeft().length;
    final trail = inner.length - inner.trimRight().length;
    final s = start + lead, e = end - trail;
    if (s >= e) return v;
    final t = text.replaceRange(e, e, mark).replaceRange(s, s, mark);
    return TextEditingValue(
      text: t,
      selection: TextSelection.collapsed(offset: e + mark.length * 2),
    );
  }

  /// Text with every format mark removed, for previews, search, sharing
  /// and screen readers.
  static String plain(String text) => text
      .split('\n')
      .map((l) => l.replaceFirstMapped(RegExp(r'^(\s*)#\s+'), (m) => m[1]!))
      .join('\n')
      .replaceAllMapped(RegExp(r'==(.+?)=='), (m) => m[1]!)
      .replaceAllMapped(RegExp(r'\*\*(.+?)\*\*'), (m) => m[1]!);
}
