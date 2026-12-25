import '../utils/thought_checklist_helper.dart';

/// How bullets of a thought are drawn. A view choice only: the stored text
/// ("☐ item" / "☑ item" / "• item") is never rewritten by switching.
enum BulletStyle {
  /// A circle before each bullet; tapping it ticks the line.
  todo,

  /// A plain bullet, no circle.
  bullet,

  /// Each line as written: tick boxes ("☐", "[ ]") get a circle, plain
  /// bullets ("•", "→", "1.") stay plain. A thought is not a to-do list
  /// unless the user made it one.
  asWritten;

  static BulletStyle? fromStorage(String? value) => switch (value) {
    'todo' => BulletStyle.todo,
    'bullet' => BulletStyle.bullet,
    'asWritten' => BulletStyle.asWritten,
    _ => null,
  };

  /// Whether [line] is drawn with a tick circle in this style.
  bool showsCircle(ThoughtLine line) => switch (this) {
    BulletStyle.todo => line.isItem,
    BulletStyle.bullet => false,
    BulletStyle.asWritten => line.isItem && line.isCheckbox,
  };

  String get storage => name;
}

/// Stored style, falling back to the user's default.
BulletStyle resolveBulletStyle(String? stored, BulletStyle fallback) =>
    BulletStyle.fromStorage(stored) ?? fallback;

/// One non-empty line of a thought.
class ThoughtLine {
  const ThoughtLine({
    required this.text,
    this.itemIndex,
    this.isDone = false,
    this.isHighlighted = false,
    this.glyph,
    this.isCheckbox = false,
  });

  /// Text without its typed marker ("- ", "→ ", "[ ] " ...).
  final String text;

  /// Index among the checklist items of the thought (the index
  /// [ThoughtChecklistHelper.toggleItemDone] expects), or null for plain text.
  final int? itemIndex;
  final bool isDone;
  final bool isHighlighted;

  /// The typed bullet glyph ("→", "•", "-", "1." ...), kept so plain style can
  /// draw the arrow the user chose.
  final String? glyph;

  /// Written as a tick box ("☐", "☑", "[ ]", "[x]").
  final bool isCheckbox;

  bool get isItem => itemIndex != null;
}

final _glyph = RegExp(r'^\s*(-->|->|→|[-*•]|\d{1,3}[.)])(?=\s)');

/// Splits [content] into lines. This is the only place that decides what a
/// bullet is: it reuses [ThoughtChecklistHelper], so card, checklist toggles
/// and conversion always agree.
List<ThoughtLine> parseThoughtLines(String content) {
  final lines = content.split(RegExp(r'\r?\n'));
  final byLine = {
    for (final item in ThoughtChecklistHelper.parseItems(content))
      item.lineIndex: item,
  };
  final out = <ThoughtLine>[];
  for (var i = 0; i < lines.length; i++) {
    final raw = lines[i];
    if (raw.trim().isEmpty) continue;
    final item = byLine[i];
    if (item == null) {
      out.add(ThoughtLine(text: raw.trimRight()));
      continue;
    }
    final glyphRaw = _glyph.firstMatch(item.rawLine)?.group(1);
    final normalizedGlyph = switch (glyphRaw) {
      '-' || '*' => '•',
      '-->' || '->' => '→',
      _ => glyphRaw,
    };
    out.add(
      ThoughtLine(
        text: item.text,
        itemIndex: item.index,
        isDone: item.isDone,
        isHighlighted: item.isHighlighted,
        glyph: normalizedGlyph,
        isCheckbox: ThoughtChecklistHelper.isCheckboxLine(item.rawLine),
      ),
    );
  }
  return out;
}

/// Bullet/checklist items of a thought. Any thought containing at least one
/// item renders its real bullet glyphs/circles so single-item or mixed
/// heading+prose+bullet notes never lose their formatting.
List<ThoughtLine> listItems(String content) {
  final lines = parseThoughtLines(content);
  return lines.where((l) => l.isItem).toList();
}

/// "2/5" for the card footer. When a note mixes plain bullets ("•") with
/// checkboxes ("☐"/"☑"), count ONLY the checkboxes so ticking every box
/// reaches "3/3" instead of getting stuck at "3/6".
String? progressLabel(String content) {
  final items = listItems(content);
  final checks = items.where((l) => l.isCheckbox).toList();
  final tracked = checks.isNotEmpty ? checks : items;
  if (tracked.length < 2) return null;
  final done = tracked.where((l) => l.isDone).length;
  return '$done/${tracked.length}';
}

/// True when every trackable item is ticked (checkboxes when mixed with plain
/// bullets, else all list items).
bool allItemsDone(String content) {
  final items = listItems(content);
  final checks = items.where((l) => l.isCheckbox).toList();
  final tracked = checks.isNotEmpty ? checks : items;
  return tracked.isNotEmpty && tracked.every((l) => l.isDone);
}
