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
    return HomeRegion(
      key: const ValueKey('home_quick_capture'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          HomeRegionHeader(
            glyph: AscentGlyph.plus,
            title: 'Quick capture',
            tint: t.action,
            subtitle:
                'Type anything: a to-do, a reminder, a thought or an expense. '
                'Ascent puts it in the right place.',
          ),
          const SizedBox(height: 12),
          const CaptureCard(bar: true),
        ],
      ),
    );
  }
}
