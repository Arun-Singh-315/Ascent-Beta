import 'package:flutter/material.dart';

import '../../../app/theme/ascent_tokens.dart';
import '../../capture/capture_card.dart';
import '../../../shared/widgets/ascent_icon.dart';
import 'home_region.dart';

/// Quick capture as its own section, so a new user knows what the box is
/// for: one place to type anything, and Ascent files it.
class HomeQuickCapture extends StatelessWidget {
  const HomeQuickCapture({super.key});

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    // No box: a header and the input, straight on the page.
    return Padding(
      key: const ValueKey('home_quick_capture'),
      padding: const EdgeInsets.fromLTRB(20, 0, 16, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          HomeRegionHeader(
            glyph: AscentGlyph.plus,
            title: 'Quick capture',
            tint: t.action,
            subtitle: 'Anything, filed for you',
          ),
          const SizedBox(height: 10),
          const CaptureCard(bar: true),
        ],
      ),
    );
  }
}
