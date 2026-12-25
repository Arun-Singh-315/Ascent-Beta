import 'package:flutter/foundation.dart';

/// Kind of line detected while typing or rendering a promise.
enum PromiseLineKind { plain, bullet, checkbox, checkboxDone, numbered }

/// One parsed display line for live typing preview.
@immutable
class PromisePreviewLine {
  const PromisePreviewLine({
    required this.kind,
    required this.text,
    this.marker,
  });

  final PromiseLineKind kind;
  final String text;
  final String? marker;
}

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

  bool get isCluster =>
      points.length >= 2 || (points.isNotEmpty && !hasExplicitHeading);
}

// Matches "-- ", "--- ", "— ", "– ", "- ", "* ", "• ", "-> ", "--> ", "→ ",
// "[ ] ", "[x] ", "☐ ", "☑ ", "1. ", "1) " — including "--word" with no space.
final _bulletPrefixRe = RegExp(
  r'^\s*(?:(?:\[\s?[xX✓]?\s?\])\s*|[☐☑✓✔]\s*|-->\s*|->\s*|→\s*|-{1,3}\s*|[—–*•◦‣·]\s*|\d{1,3}[.)]\s+)',
);
final _checkboxDoneRe = RegExp(r'^\s*(?:\[[xX✓]\]|[☑✓✔])\s*');
final _checkboxOpenRe = RegExp(r'^\s*(?:\[\s?\]|☐)\s*');
final _numberedRe = RegExp(r'^\s*(\d{1,3}[.)])\s+');
final _inlineSplitRe = RegExp(r'\s*[;|]\s*');

/// True when [line] begins with a bullet, dash (`-`/`--`/`—`), arrow, checkbox,
/// or numbered marker.
bool isMarkedPromiseLine(String line) {
  final trimmed = line.trimLeft();
  if (trimmed.isEmpty) return false;
  // Avoid mistaking a negative number like "-5" or "-2.5" for a bullet.
  if (RegExp(r'^-\d').hasMatch(trimmed)) return false;
  return _bulletPrefixRe.hasMatch(trimmed);
}

/// Strips bullet / dash (`-`, `--`, `—`) / arrow / checkbox / number markers.
String stripPromiseMarker(String line) {
  final trimmed = line.trimLeft();
  if (!isMarkedPromiseLine(trimmed)) return trimmed.trim();
  return trimmed.replaceFirst(_bulletPrefixRe, '').trim();
}

/// Offers a gentle inline split when a user wrote e.g.
/// `No scrolling; read 20 pages; sleep by 11`.
List<String> splitInlinePromiseClauses(String raw) => raw
    .split(_inlineSplitRe)
    .map((e) => stripPromiseMarker(e.trim()))
    .where((e) => e.isNotEmpty)
    .toList();

/// Produces clean structured preview lines for real-time display while typing.
List<PromisePreviewLine> parsePromisePreviewLines(String raw) {
  final normalized = raw.replaceAll('\r\n', '\n').trim();
  if (normalized.isEmpty) return const [];
  final lines = normalized.split('\n');
  final out = <PromisePreviewLine>[];
  for (final l in lines) {
    final t = l.trim();
    if (t.isEmpty) continue;
    if (_checkboxDoneRe.hasMatch(t)) {
      out.add(
        PromisePreviewLine(
          kind: PromiseLineKind.checkboxDone,
          text: t.replaceFirst(_checkboxDoneRe, '').trim(),
        ),
      );
    } else if (_checkboxOpenRe.hasMatch(t)) {
      out.add(
        PromisePreviewLine(
          kind: PromiseLineKind.checkbox,
          text: t.replaceFirst(_checkboxOpenRe, '').trim(),
        ),
      );
    } else if (_numberedRe.hasMatch(t)) {
      final m = _numberedRe.firstMatch(t)!;
      out.add(
        PromisePreviewLine(
          kind: PromiseLineKind.numbered,
          marker: m.group(1),
          text: t.replaceFirst(_numberedRe, '').trim(),
        ),
      );
    } else if (isMarkedPromiseLine(t)) {
      out.add(
        PromisePreviewLine(
          kind: PromiseLineKind.bullet,
          text: stripPromiseMarker(t),
        ),
      );
    } else {
      out.add(PromisePreviewLine(kind: PromiseLineKind.plain, text: t));
    }
  }
  return out;
}

/// Parses raw freeform user text into a clean, calm promise structure.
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
    final fallbackHeading =
        pts.isNotEmpty ? pts.first : stripPromiseMarker(first);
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
      if (line.length <= 120) {
        pts.add(line);
      } else {
        prose.add(line);
      }
    } else {
      if (line.length > 110 ||
          (pts.isNotEmpty && line.endsWith('.') && line.length > 70)) {
        prose.add(line);
      } else {
        pts.add(line);
      }
    }
  }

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
