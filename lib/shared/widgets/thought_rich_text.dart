import 'package:flutter/material.dart';

import '../../app/theme/ascent_tokens.dart';

final _inline = RegExp(r'==([^=]+?)==|\*\*([^*]+?)\*\*');
final _heading = RegExp(r'^\s*#{1,6}\s+');
final _section = RegExp(r'^\s*>>\s*(.+?)\s*<<\s*$');
final _checkOpen = RegExp(r'^\s*(?:(?:[-*•]|\d{1,3}[.)])\s+)?(?:☐|\[\s\])\s+');
final _checkDone = RegExp(
  r'^\s*(?:(?:[-*•]|\d{1,3}[.)])\s+)?(?:☑|✓|\[[xX]\])\s+',
);
final _numbered = RegExp(r'^\s*(\d{1,3}[.)])\s+');
final _bullet = RegExp(r'^\s*([-*•]|-->|->|→)\s+');

/// Inline-only span builder (`==highlight==`, `**bold**`). Safe for block text
/// that already had its leading marker stripped (never draws a second glyph).
TextSpan thoughtInlineSpan(
  BuildContext context,
  String line,
  TextStyle base, {
  bool highlightAll = false,
}) {
  final t = context.tokens;
  final mark = t.mark;
  TextStyle marked(TextStyle s) =>
      s.copyWith(backgroundColor: mark, fontWeight: FontWeight.w600);
  final style = highlightAll ? marked(base) : base;
  final children = <InlineSpan>[];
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
  return TextSpan(style: style, children: children);
}

/// Spans for one or more lines of a thought: `==marked==` words get a soft
/// highlighter, `**bold**` words are bold, `# `–`###### ` lines read as headings,
/// `>> Section <<` renders as an uppercase section label, and combined
/// `- [ ]` / `- [x]`, checkboxes, bullets, arrows and numbered lists render cleanly.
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
  final lines = text.split(RegExp(r'\r?\n'));
  for (final (i, raw) in lines.indexed) {
    if (i > 0) children.add(const TextSpan(text: '\n'));
    var line = raw;
    var style = lineBase;
    if (_section.firstMatch(line) case final sec?) {
      line = sec.group(1)!.toUpperCase();
      style = style.copyWith(
        fontSize: ((base.fontSize ?? 15) - 2.5).clamp(10, 14),
        fontWeight: FontWeight.w700,
        letterSpacing: 0.7,
        color: t.labelSecondary,
      );
    } else if (_heading.firstMatch(line) case final h?) {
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
          text: '☐  ',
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
          text: '☑  ',
          style: base.copyWith(color: t.success, fontWeight: FontWeight.w600),
        ),
      );
      style = style.copyWith(
        color: t.labelSecondary,
        decoration: TextDecoration.lineThrough,
      );
    } else if (_numbered.firstMatch(line) case final m?) {
      final numGlyph = m.group(1)!;
      line = line.substring(m.end);
      children.add(
        TextSpan(
          text: '$numGlyph  ',
          style: base.copyWith(color: t.think, fontWeight: FontWeight.w600),
        ),
      );
    } else if (_bullet.firstMatch(line) case final m?) {
      final rawGlyph = m[1]!;
      final glyph = switch (rawGlyph) {
        '-' || '*' => '•',
        '-->' || '->' => '→',
        _ => rawGlyph,
      };
      line = line.substring(m.end);
      children.add(
        TextSpan(
          text: '$glyph  ',
          style: base.copyWith(color: t.think, fontWeight: FontWeight.w700),
        ),
      );
    }
    children.add(thoughtInlineSpan(context, line, style));
  }
  return TextSpan(style: base, children: children);
}

/// Structured multi-block Mindspace renderer with **real hanging indents**
/// and consistent pixel alignment across mixed bullets, checkboxes, numbers,
/// arrows, headings, sections and blank paragraph breaks (used in Read Mode &
/// Space view so thoughts never lose their beauty).
class ThoughtBlockView extends StatelessWidget {
  const ThoughtBlockView(
    this.text, {
    super.key,
    required this.style,
  });

  final String text;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final lines = text.split(RegExp(r'\r?\n'));
    final widgets = <Widget>[];
    for (final raw in lines) {
      if (raw.trim().isEmpty) {
        if (widgets.isNotEmpty) widgets.add(const SizedBox(height: 8));
        continue;
      }
      if (_section.firstMatch(raw) case final sec?) {
        widgets.add(
          Padding(
            padding: const EdgeInsets.only(top: 6, bottom: 2),
            child: Text(
              sec.group(1)!.toUpperCase(),
              style: style.copyWith(
                fontSize: ((style.fontSize ?? 15) - 2.5).clamp(10, 14),
                fontWeight: FontWeight.w700,
                letterSpacing: 0.7,
                color: t.labelSecondary,
              ),
            ),
          ),
        );
      } else if (_heading.firstMatch(raw) case final h?) {
        widgets.add(
          Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 2),
            child: Text.rich(
              thoughtInlineSpan(
                context,
                raw.substring(h.end),
                style.copyWith(
                  fontSize: (style.fontSize ?? 15) + 1.5,
                  fontWeight: FontWeight.w700,
                  height: 1.38,
                ),
              ),
            ),
          ),
        );
      } else if (_checkOpen.firstMatch(raw) case final m?) {
        widgets.add(
          _AlignedRow(
            leading: Icon(
              Icons.check_box_outline_blank_rounded,
              size: 16,
              color: t.labelTertiary,
            ),
            child: Text.rich(
              thoughtInlineSpan(context, raw.substring(m.end), style),
            ),
          ),
        );
      } else if (_checkDone.firstMatch(raw) case final m?) {
        widgets.add(
          _AlignedRow(
            leading: Icon(
              Icons.check_box_rounded,
              size: 16,
              color: t.success,
            ),
            child: Text.rich(
              thoughtInlineSpan(
                context,
                raw.substring(m.end),
                style.copyWith(
                  color: t.labelSecondary,
                  decoration: TextDecoration.lineThrough,
                ),
              ),
            ),
          ),
        );
      } else if (_numbered.firstMatch(raw) case final m?) {
        widgets.add(
          _AlignedRow(
            leading: Text(
              m.group(1)!,
              style: style.copyWith(
                color: t.think,
                fontWeight: FontWeight.w600,
              ),
            ),
            child: Text.rich(
              thoughtInlineSpan(context, raw.substring(m.end), style),
            ),
          ),
        );
      } else if (_bullet.firstMatch(raw) case final m?) {
        final glyph = switch (m[1]!) {
          '-' || '*' => '•',
          '-->' || '->' => '→',
          _ => m[1]!,
        };
        widgets.add(
          _AlignedRow(
            leading: Text(
              glyph,
              style: style.copyWith(
                color: t.think,
                fontWeight: FontWeight.w700,
              ),
            ),
            child: Text.rich(
              thoughtInlineSpan(context, raw.substring(m.end), style),
            ),
          ),
        );
      } else {
        widgets.add(Text.rich(thoughtInlineSpan(context, raw, style)));
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: widgets,
    );
  }
}

class _AlignedRow extends StatelessWidget {
  const _AlignedRow({required this.leading, required this.child});
  final Widget leading;
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 1.5),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 24,
          height: 22,
          child: Center(child: leading),
        ),
        const SizedBox(width: 4),
        Expanded(child: child),
      ],
    ),
  );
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
