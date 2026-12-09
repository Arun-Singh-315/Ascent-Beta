import 'package:flutter/material.dart';

import '../../app/theme/buddy_palette.dart';
import '../../shared/widgets/ascent_backdrop.dart';

/// Wraps a Buddy page in Buddy's own look: its monochrome colours (through
/// the normal roles, so shared widgets follow) over the pearl backdrop.
class BuddyLook extends StatelessWidget {
  const BuddyLook({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: buddyTheme(Theme.of(context)),
      child: AscentBackdrop(tone: BackdropTone.buddy, child: child),
    );
  }
}
