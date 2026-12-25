/// Cleans up rich plain-text notes (Thoughts & Things) before saving so
/// dangling empty bullets, headings, or checkbox markers never get stored
/// when the user selects a format button and leaves the line blank.
String sanitizeRichNote(String raw) {
  final markerOnly = RegExp(
    r'^\s*(?:#{1,6}|>>\s*<<|-->|->|→|(?:[-*•]|\d{1,3}[.)])\s+(?:\[[ xX]?\]|☐|☑|✓)|[-*•]|\d{1,3}[.)]|\[[ xX]?\]|☐|☑|✓|\*{2,}|={2,})\s*$',
  );
  final out = <String>[];
  for (final line in raw.split(RegExp(r'\r?\n'))) {
    final trimmed = line.trim();
    if (trimmed.isEmpty) {
      if (out.isNotEmpty && out.last.isNotEmpty) {
        out.add('');
      }
      continue;
    }
    if (markerOnly.hasMatch(line)) continue;
    out.add(line.trimRight());
  }
  while (out.isNotEmpty && out.first.isEmpty) {
    out.removeAt(0);
  }
  while (out.isNotEmpty && out.last.isEmpty) {
    out.removeLast();
  }
  return out.join('\n');
}
