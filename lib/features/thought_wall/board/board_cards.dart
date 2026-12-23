import 'package:ascent/shared/icons/app_icons.dart';
import 'package:flutter/material.dart';

import '../../../app/theme/glass_theme.dart';
import '../../../app/theme/mindspace_palette.dart';
import '../../../core/database/app_database.dart';
import 'board_logic.dart';

/// Accent colour for a thought, from the Mindspace hues.
///
/// Moods keep a meaning (idea amber, win sage, future rose, notes to self
/// violet). Other thoughts take their space's colour, so a space reads as
/// one group; loose thoughts rotate gently so the wall has variety.
Color boardAccentFor(AscentGlass g, Thought thought) {
  final dark = g.isDark;
  switch (thought.mood) {
    case 'idea':
      return MindspacePalette.amber(dark);
    case 'win':
      return MindspacePalette.sage(dark);
    case 'future':
      return MindspacePalette.rose(dark);
    case 'me_to_me':
    case 'promise':
      return MindspacePalette.violet(dark);
  }
  if (thought.category != wallCategoryKey) {
    return spaceAccentFor(g, thought.category);
  }
  return MindspacePalette.hue(thought.id.abs(), dark: dark);
}

/// Accent colour for a space, stable for the same space key.
Color spaceAccentFor(AscentGlass g, String key) =>
    MindspacePalette.hue(stableHash(key), dark: g.isDark);

/// Small glyph for non-plain moods, so colour is never the only signal.
IconData? boardMoodIcon(String mood) => switch (mood) {
  'idea' => AppIcons.lightbulbOutline,
  'win' => AppIcons.emojiEvents,
  'future' => AppIcons.schedule,
  'me_to_me' => AppIcons.personOutline,
  'promise' => AppIcons.handshake,
  _ => null,
};
