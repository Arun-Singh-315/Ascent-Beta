import 'package:flutter/material.dart';

import '../../app/theme/buddy_palette.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/widgets/ascent_backdrop.dart';

/// Wraps a Buddy page in Buddy's own look: its monochrome colours (through
/// the normal roles, so shared widgets follow) over the pearl backdrop.
class BuddyLook extends StatelessWidget {
  const BuddyLook({super.key, required this.child, this.backdrop = true});
  final Widget child;

  /// False inside panels, which bring their own surface.
  final bool backdrop;

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: buddyTheme(Theme.of(context)),
      child: backdrop
          ? AscentBackdrop(tone: BackdropTone.buddy, child: child)
          : child,
    );
  }
}

/// Buddy's small round mark: sky to mint to peach, with a sparkle. Used for
/// its avatar on Home and beside its answers.
class BuddyMark extends StatelessWidget {
  const BuddyMark({super.key, this.size = 36});
  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      width: size,
      height: size,
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: BuddyPalette.mark,
        ),
      ),
      child: Icon(
        AppIcons.autoAwesome,
        size: size * .5,
        color: BuddyPalette.onAction,
      ),
    ),
  );
}
