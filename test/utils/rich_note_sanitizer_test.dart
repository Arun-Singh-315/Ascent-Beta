import 'package:ascent/core/utils/rich_note_sanitizer.dart';
import 'package:ascent/features/thought_wall/board/thought_lines.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('sanitizeRichNote', () {
    test('strips empty trailing bullets, checkboxes, and headings', () {
      expect(
        sanitizeRichNote('# Review\n• Buy milk\n• \n- \n☐ \n# '),
        '# Review\n• Buy milk',
      );
      expect(sanitizeRichNote('• '), '');
      expect(sanitizeRichNote('[ ]  \n1. \n## '), '');
    });

    test('preserves valid headings, bullets, and single blank paragraphs', () {
      expect(
        sanitizeRichNote('First\n\n\n\nSecond\n• Item 1\n☐ Item 2'),
        'First\n\nSecond\n• Item 1\n☐ Item 2',
      );
    });
  });

  group('listItems', () {
    test('keeps single bullet and mixed heading+bullet notes formatted', () {
      expect(listItems('• Only one bullet'), hasLength(1));
      expect(
        listItems('# Review\nSome context paragraph\n• First point'),
        hasLength(1),
      );
      expect(listItems('Just plain prose'), isEmpty);
    });
  });
}
