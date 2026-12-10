import 'package:flutter/material.dart';

import '../../app/theme/ascent_tokens.dart';

final _inline = RegExp(r'==(.+?)==|\*\*(.+?)\*\*');
final _heading = RegExp(r'^\s*#\s+');

/// Spans for one or more lines of a thought: `==marked==` words get a soft
/// highlighter, `**bold**` words are bold, and `# ` lines read as a small
/// heading. Text with no marks comes back as one plain span.
TextSpan thoughtSpan(
  BuildContext context,
  String text,
  TextStyle base, {
  bool highlightAll = false,
}) {
  final mark = context.tokens.mark;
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
        fontSize: (base.fontSize ?? 15) + 2,
        fontWeight: FontWeight.w700,
        height: 1.3,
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
