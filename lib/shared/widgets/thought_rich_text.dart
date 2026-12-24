import 'package:flutter/material.dart';

import '../../app/theme/ascent_tokens.dart';

final _inline = RegExp(r'==(.+?)==|\*\*(.+?)\*\*');
final _heading = RegExp(r'^\s*#{1,3}\s+');
final _bullet = RegExp(r'^\s*([-*•]|-->|->|→)\s+');
final _checkOpen = RegExp(r'^\s*(?:☐|\[\s\])\s+');
final _checkDone = RegExp(r'^\s*(?:☑|✓|\[[xX]\])\s+');

/// Spans for one or more lines of a thought: `==marked==` words get a soft
/// highlighter, `**bold**` words are bold, `# ` lines read as a small heading,
/// and bullets / checkboxes render cleanly with consistent spacing.
TextSpan thoughtSpan(
  BuildContext context,
  String text,
  TextStyle base, {
  bool highlightAll = false,
}) {
  final t = context.tokens;
  final mark = t.mark;
  TextStyle marked(TextStyle s) =>
      s.copyWith(backgroundColor: mark, fontWeight: FontWeight.w600);
  final lineBase = highlightAll ? marked(base) : base;

  final children = <InlineSpan>[];
  final lines = text.split('\n');
  for (final (i, raw) in lines.indexed) {
    if (i > 0) children.add(const TextSpan(text: '\n'));
    var line = raw;
    var style = lineBase;
    final h = _heading.firstMatch(line);
    if (h != null) {
      line = line.substring(h.end);
      style = style.copyWith(
        fontSize: (base.fontSize ?? 15) + 1.5,
        fontWeight: FontWeight.w700,
        height: 1.38,
      );
    } else if (_checkOpen.firstMatch(line) case final m?) {
      line = line.substring(m.end);
      children.add(
        TextSpan(
          text: '○  ',
          style: base.copyWith(
            color: t.labelTertiary,
            fontWeight: FontWeight.w600,
          ),
        ),
      );
    } else if (_checkDone.firstMatch(line) case final m?) {
      line = line.substring(m.end);
      children.add(
        TextSpan(
          text: '●  ',
          style: base.copyWith(color: t.success, fontWeight: FontWeight.w600),
        ),
      );
      style = style.copyWith(
        color: t.labelSecondary,
        decoration: TextDecoration.lineThrough,
      );
    } else if (_bullet.firstMatch(line) case final m?) {
      final glyph = m[1] == '-' || m[1] == '*' ? '•' : m[1]!;
      line = line.substring(m.end);
      children.add(
        TextSpan(
          text: '$glyph  ',
          style: base.copyWith(color: t.think, fontWeight: FontWeight.w700),
        ),
      );
    }
    var at = 0;
    for (final m in _inline.allMatches(line)) {
      if (m.start > at) {
        children.add(TextSpan(text: line.substring(at, m.start), style: style));
      }
      children.add(
        m[1] != null
            ? TextSpan(text: m[1], style: marked(style))
            : TextSpan(
                text: m[2],
                style: style.copyWith(fontWeight: FontWeight.w700),
              ),
      );
      at = m.end;
    }
    if (at < line.length) {
      children.add(TextSpan(text: line.substring(at), style: style));
    }
  }
  return TextSpan(style: base, children: children);
}

/// [Text] for a thought with its light formatting drawn.
class ThoughtRichText extends StatelessWidget {
  const ThoughtRichText(
    this.text, {
    super.key,
    required this.style,
    this.maxLines,
    this.overflow,
    this.highlightAll = false,
  });

  final String text;
  final TextStyle style;
  final int? maxLines;
  final TextOverflow? overflow;

  /// The whole text is marked (a starred checklist line).
  final bool highlightAll;

  @override
  Widget build(BuildContext context) => Text.rich(
    thoughtSpan(context, text, style, highlightAll: highlightAll),
    maxLines: maxLines,
    overflow: overflow,
  );
}
