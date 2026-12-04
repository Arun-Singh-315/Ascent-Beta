import 'package:flutter/material.dart';

/// A rounded, tinted square with an icon: how a feature, place kind or
/// category is marked in rows and headers. 34 px in rows, 44 px for heroes;
/// the glyph is a little over half the tile.
class IconTile extends StatelessWidget {
  const IconTile({
    super.key,
    required this.icon,
    required this.tint,
    this.size = 34,
  });

  final IconData icon;
  final Color tint;
  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: tint.withValues(alpha: .14),
        borderRadius: BorderRadius.circular(size * .3),
      ),
      child: Icon(icon, size: size * .56, color: tint),
    ),
  );
}
