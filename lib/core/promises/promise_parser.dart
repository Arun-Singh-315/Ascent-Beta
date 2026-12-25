import 'package:flutter/foundation.dart';

/// Parsed result of whatever raw text the user typed into the Promise box.
/// Preserves the user's words while turning messy lists / bullets / arrows /
/// checkboxes / numbered lines into clean, individually manageable points.
@immutable
class ParsedPromiseDraft {
  const ParsedPromiseDraft({
    required this.heading,
    required this.hasExplicitHeading,
    this.proseNote,
    this.points = const [],
    this.canSplitInline = false,
  });

  /// Display & DB title for the promise.
  final String heading;

  /// True when the user wrote a dedicated heading line (or a single-line vow).
  /// False when every line was a bullet/numbered/checkbox item with no header.
  final bool hasExplicitHeading;

  /// Optional longer narrative paragraph separated cleanly from bullet points.
  final String? proseNote;

  /// Clean individual point strings with typed markers stripped.
  final List<String> points;

  /// True when a single line contains `;` or `|` delimiters so the UI can
  /// quietly offer a 1-tap "Split into points" action without auto-chopping.
  final bool canSplitInline;

  bool get isCluster => points.length >= 2 || (points.isNotEmpty && !hasExplicitHeading);
}

final _bulletPrefixRe = RegExp(
  r'^\s*(?:(?:\[\s?[xX✓]?\s?\])|[☐☑✓✔]|-->|->|→|[-*•◦‣·]|\d{1,3}[.)])\s+',
);

final _inlineSplitRe = RegExp(r'\s*[;|]\s*');

/// True when [line] begins with a bullet, arrow, checkbox, or numbered marker.
bool isMarkedPromiseLine(String line) => _bulletPrefixRe.hasMatch(line);

/// Strips bullet / arrow / checkbox / number markers from a single line.
String stripPromiseMarker(String line) =>
    line.replaceFirst(_bulletPrefixRe, '').trim();

/// Offers a gentle inline split when a user wrote e.g.
/// `No scrolling; read 20 pages; sleep by 11`.
List<String> splitInlinePromiseClauses(String raw) => raw
    .split(_inlineSplitRe)
    .map((e) => stripPromiseMarker(e.trim()))
    .where((e) => e.isNotEmpty)
    .toList();

/// Parses raw freeform user text into a clean, calm promise structure.
///
/// Examples:
/// - `"Sleep before 11"` → single vow (`heading: "Sleep before 11"`, `points: []`).
/// - `"Peaceful nights\n- No phone\n- Read 20 pages\n- Dim lights"` →
///   `heading: "Peaceful nights"`, `points: ["No phone", "Read 20 pages", "Dim lights"]`.
/// - `"- No phone\n- Read 20 pages"` (no header line) →
///   `hasExplicitHeading: false`, `heading: "No phone"`,
///   `points: ["No phone", "Read 20 pages"]`.
/// - `"My vow:\n1. Morning walk\n2. Drink water\n\nI want to feel lighter again."` →
///   `heading: "My vow"`, `points: ["Morning walk", "Drink water"]`,
///   `proseNote: "I want to feel lighter again."`.
ParsedPromiseDraft parsePromiseDraft(String raw) {
  final normalized = raw.replaceAll('\r\n', '\n').trim();
  if (normalized.isEmpty) {
    return const ParsedPromiseDraft(heading: '', hasExplicitHeading: true);
  }

  final rawLines = normalized
      .split('\n')
      .map((l) => l.trim())
      .where((l) => l.isNotEmpty)
      .toList();

  if (rawLines.length == 1) {
    final only = rawLines.first;
    final clean = stripPromiseMarker(only);
    final parts = splitInlinePromiseClauses(clean);
    return ParsedPromiseDraft(
      heading: clean,
      hasExplicitHeading: true,
      canSplitInline: parts.length >= 2,
    );
  }

  final first = rawLines.first;
  final firstIsBullet = isMarkedPromiseLine(first);

  if (firstIsBullet) {
    final pts = <String>[];
    final prose = <String>[];
    for (final line in rawLines) {
      if (isMarkedPromiseLine(line) || line.length <= 120) {
        final cleaned = stripPromiseMarker(line);
        if (cleaned.isNotEmpty) pts.add(cleaned);
      } else {
        prose.add(line);
      }
    }
    final fallbackHeading = pts.isNotEmpty ? pts.first : stripPromiseMarker(first);
    final shortHeading = fallbackHeading.length > 64
        ? '${fallbackHeading.substring(0, 61).trimRight()}…'
        : fallbackHeading;
    return ParsedPromiseDraft(
      heading: shortHeading,
      hasExplicitHeading: false,
      proseNote: prose.isEmpty ? null : prose.join('\n\n'),
      points: pts,
    );
  }

  // First line is a plain heading (strip a trailing colon if it introduces a list).
  var heading = first.endsWith(':') && first.length > 1
      ? first.substring(0, first.length - 1).trim()
      : first;
  if (heading.isEmpty) heading = first;

  final rest = rawLines.sublist(1);
  final anyBullets = rest.any(isMarkedPromiseLine);
  final pts = <String>[];
  final prose = <String>[];

  for (final line in rest) {
    if (isMarkedPromiseLine(line)) {
      final cleaned = stripPromiseMarker(line);
      if (cleaned.isNotEmpty) pts.add(cleaned);
    } else if (!anyBullets) {
      // Plain multi-line input: treat each short line as a selectable point,
      // and very long lines as prose note so journal paragraphs stay readable.
      if (line.length <= 120) {
        pts.add(line);
      } else {
        prose.add(line);
      }
    } else {
      // Mixed prose + bullets: keep trailing/long non-bullet lines as prose note,
      // and short plain lines right inside a list as points.
      if (line.length > 110 || (pts.isNotEmpty && line.endsWith('.') && line.length > 70)) {
        prose.add(line);
      } else {
        pts.add(line);
      }
    }
  }

  // If the heading + single prose note had zero points, fold it cleanly.
  if (pts.isEmpty && prose.isNotEmpty) {
    return ParsedPromiseDraft(
      heading: heading,
      hasExplicitHeading: true,
      proseNote: prose.join('\n\n'),
    );
  }

  return ParsedPromiseDraft(
    heading: heading,
    hasExplicitHeading: true,
    proseNote: prose.isEmpty ? null : prose.join('\n\n'),
    points: pts,
  );
}
