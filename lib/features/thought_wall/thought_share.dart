import '../../shared/utils/thought_format.dart';

import '../../core/database/app_database.dart';

/// Formats thought content cleanly for WhatsApp, messages, and external sharing.
String formatThoughtForShare(Thought thought) {
  final buffer = StringBuffer();
  if (thought.promptQuestion != null &&
      thought.promptQuestion!.trim().isNotEmpty &&
      thought.promptQuestion!.trim().toLowerCase() !=
          thought.content.trim().toLowerCase()) {
    buffer.writeln('💭 Prompt: ${thought.promptQuestion!.trim()}\n');
  }
  buffer.writeln('"${ThoughtFormat.plain(thought.content.trim())}"');
  buffer.writeln('\n— Mindspace · Ascent');
  return buffer.toString();
}

/// Formats multiple selected thoughts cleanly for WhatsApp and messaging apps.
String formatMultipleThoughtsForShare(List<Thought> thoughts) {
  if (thoughts.isEmpty) return '';
  if (thoughts.length == 1) {
    return formatThoughtForShare(thoughts.first);
  }

  final buffer = StringBuffer();
  buffer.writeln('✦ MIND SPACE REFLECTIONS ✦');
  buffer.writeln('Ascent · Notes to Myself\n');

  for (int i = 0; i < thoughts.length; i++) {
    final t = thoughts[i];
    buffer.writeln('── [Note ${i + 1}/${thoughts.length}] ──');
    if (t.promptQuestion != null &&
        t.promptQuestion!.trim().isNotEmpty &&
        t.promptQuestion!.trim().toLowerCase() !=
            t.content.trim().toLowerCase()) {
      buffer.writeln('💭 Prompt: ${t.promptQuestion!.trim()}');
    }
    buffer.writeln('"${t.content.trim()}"');
    buffer.writeln();
  }
  buffer.writeln('— Shared from Mindspace · Ascent');
  return buffer.toString().trim();
}
