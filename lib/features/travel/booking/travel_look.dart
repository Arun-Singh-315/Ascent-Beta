import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../app/theme/surface_tokens.dart';
import '../../../app/theme/text_styles.dart';
import '../../../app/theme/travel_palette.dart';
import '../../../core/services/haptics.dart';
import '../../../core/travel/ticket_parser.dart';
import '../../../shared/icons/app_icons.dart';

IconData bookingIcon(BookingKind k) => switch (k) {
  BookingKind.train => AppIcons.train,
  BookingKind.flight => AppIcons.flight,
  BookingKind.bus => AppIcons.bus,
  BookingKind.metro => AppIcons.train,
  BookingKind.cab => AppIcons.taxi,
  BookingKind.stay => AppIcons.hotel,
  BookingKind.other => AppIcons.ticket,
};

/// The meaning colours of Travel as a pair: soft fill and its ink.
enum TravelTone {
  sky,
  leaf,
  honey,
  clay;

  (Color, Color) of(BuildContext context) {
    final p = context.travel;
    return switch (this) {
      sky => (p.skyTint, p.skyInk),
      leaf => (p.leafTint, p.leafInk),
      honey => (p.honeyTint, p.honeyInk),
      clay => (p.clayTint, p.clay),
    };
  }
}

TravelTone bookingTone(BookingKind k) => switch (k) {
  BookingKind.stay => TravelTone.leaf,
  BookingKind.other => TravelTone.honey,
  _ => TravelTone.sky,
};

/// Plain white page with a back button, the shape every Travel step shares.
/// Clock and signal icons that can be read on a plain page, light or dark.
class TravelBars extends StatelessWidget {
  const TravelBars({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: Theme.of(context).brightness == Brightness.dark
        ? SystemUiOverlayStyle.light
        : SystemUiOverlayStyle.dark,
    child: child,
  );
}

class TravelPage extends StatelessWidget {
  const TravelPage({
    super.key,
    required this.children,
    this.title,
    this.lead,
    this.footer,
    this.actions = const [],
    this.onBack,
    this.back = true,
    this.controller,
  });
  final String? title, lead;
  final List<Widget> children;
  final Widget? footer;
  final List<Widget> actions;
  final VoidCallback? onBack;

  /// Off where something has ended and its buttons say where to go.
  final bool back;
  final ScrollController? controller;

  @override
  Widget build(BuildContext context) {
    final p = context.travel;
    return TravelBars(
      child: Scaffold(
        backgroundColor: p.page,
        body: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (back || actions.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: AppSpace.s8),
                  child: Row(
                    children: [
                      if (back)
                        TravelRoundButton(
                          icon: AppIcons.arrowBack,
                          label: 'Back',
                          onTap:
                              onBack ?? () => Navigator.of(context).maybePop(),
                        ),
                      const Spacer(),
                      ...actions,
                    ],
                  ),
                ),
              Expanded(
                child: ListView(
                  controller: controller,
                  physics: const BouncingScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(
                    AppSpace.s20,
                    AppSpace.s4,
                    AppSpace.s20,
                    AppSpace.s24,
                  ),
                  children: [
                    if (title != null)
                      Semantics(
                        header: true,
                        child: Text(title!, style: travelTitle(context)),
                      ),
                    if (lead != null) ...[
                      const SizedBox(height: 6),
                      Text(lead!, style: travelBody(context)),
                    ],
                    if (title != null) const SizedBox(height: AppSpace.s16),
                    ...children,
                  ],
                ),
              ),
              if (footer != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpace.s16,
                    AppSpace.s8,
                    AppSpace.s16,
                    AppSpace.s12,
                  ),
                  child: footer,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

TextStyle travelTitle(BuildContext context, {Color? color}) => AscentTextStyles
    .greeting
    .copyWith(color: color ?? context.travel.ink, fontSize: 28, height: 1.14);
TextStyle travelHead(BuildContext context, {double size = 19}) =>
    AscentTextStyles.nowTitle.copyWith(
      color: context.travel.ink,
      fontSize: size,
      height: 1.2,
    );
TextStyle travelBody(BuildContext context) =>
    AscentTextStyles.row.copyWith(color: context.travel.soft, height: 1.4);
TextStyle travelSmall(BuildContext context) =>
    AscentTextStyles.meta.copyWith(color: context.travel.soft, fontSize: 13.5);
TextStyle travelStrong(BuildContext context) =>
    AscentTextStyles.label.copyWith(color: context.travel.ink, fontSize: 15.5);

class TravelRoundButton extends StatelessWidget {
  const TravelRoundButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.onPhoto = false,
  });
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool onPhoto;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: label,
    onPressed: onTap,
    constraints: const BoxConstraints.tightFor(width: 48, height: 48),
    icon: Icon(
      icon,
      size: 23,
      color: onPhoto ? TravelPalette.onPhoto : context.travel.ink,
    ),
  );
}

enum TravelButtonLook { leaf, honey, plain, photo }

/// Travel's pill button. Leaf does it, honey is the other choice.
class TravelButton extends StatelessWidget {
  const TravelButton(
    this.label, {
    super.key,
    required this.onTap,
    this.look = TravelButtonLook.leaf,
    this.icon,
    this.busy = false,
  });
  final String label;
  final VoidCallback? onTap;
  final TravelButtonLook look;
  final IconData? icon;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final p = context.travel;
    final (bg, fg) = switch (look) {
      TravelButtonLook.leaf => (p.leaf, TravelPalette.onLeaf),
      TravelButtonLook.honey => (p.honeyTint, p.honeyInk),
      TravelButtonLook.plain => (p.card, p.ink),
      TravelButtonLook.photo => (
        TravelPalette.onPhoto,
        TravelPalette.light.leafInk,
      ),
    };
    final off = onTap == null && !busy;
    return Opacity(
      opacity: off ? .45 : 1,
      child: Material(
        color: bg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: look == TravelButtonLook.honey
              ? BorderSide(color: p.leafInk.withValues(alpha: 0.24))
              : look == TravelButtonLook.plain
              ? BorderSide(color: p.line)
              : BorderSide.none,
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: busy || off
              ? null
              : () {
                  AscentHaptics.lightImpact();
                  onTap!();
                },
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (busy)
                    SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: fg,
                      ),
                    )
                  else ...[
                    if (icon != null) ...[
                      Icon(icon, size: 17, color: fg),
                      const SizedBox(width: 7),
                    ],
                    Flexible(
                      child: Text(
                        label,
                        textAlign: TextAlign.center,
                        style: AscentTextStyles.label.copyWith(
                          color: fg,
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Two buttons side by side, stacked when the words need more room.
class TravelButtons extends StatelessWidget {
  const TravelButtons(this.children, {super.key});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) {
    final big = MediaQuery.textScalerOf(context).scale(1) > 1.35;
    if (children.length == 1) return children.single;
    if (big) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (i, c) in children.reversed.indexed) ...[
            if (i > 0) const SizedBox(height: 8),
            c,
          ],
        ],
      );
    }
    return Row(
      children: [
        for (final (i, c) in children.indexed) ...[
          if (i > 0) const SizedBox(width: 10),
          Expanded(child: c),
        ],
      ],
    );
  }
}

class TravelIcon extends StatelessWidget {
  const TravelIcon(this.icon, {super.key, required this.tone, this.size = 42});
  final IconData icon;
  final TravelTone tone;
  final double size;

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = tone.of(context);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(size * .33),
      ),
      child: Icon(icon, size: size * .52, color: fg),
    );
  }
}

/// A soft coloured panel for one thing worth saying.
class TravelNote extends StatelessWidget {
  const TravelNote({
    super.key,
    required this.tone,
    required this.child,
    this.onTap,
    this.dashed = false,
  });
  final TravelTone tone;
  final Widget child;
  final VoidCallback? onTap;
  final bool dashed;

  @override
  Widget build(BuildContext context) {
    final p = context.travel;
    final (bg, fg) = tone.of(context);
    final body = Material(
      color: bg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: dashed
            ? BorderSide.none
            : BorderSide(color: p.line.withValues(alpha: 0.85)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: DefaultTextStyle.merge(
            style: TextStyle(color: fg),
            child: child,
          ),
        ),
      ),
    );
    return dashed
        ? CustomPaint(foregroundPainter: DashedBorder(p.honey, 18), child: body)
        : body;
  }
}

class DashedBorder extends CustomPainter {
  const DashedBorder(this.color, this.radius);
  final Color color;
  final double radius;
  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          (Offset.zero & size).deflate(.8),
          Radius.circular(radius),
        ),
      );
    final ink = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;
    for (final m in path.computeMetrics()) {
      for (var d = 0.0; d < m.length; d += 10) {
        canvas.drawPath(m.extractPath(d, d + 5.5), ink);
      }
    }
  }

  @override
  bool shouldRepaint(DashedBorder old) =>
      old.color != color || old.radius != radius;
}

/// A choice pill: honey when chosen.
class TravelChip extends StatelessWidget {
  const TravelChip(
    this.label, {
    super.key,
    required this.onTap,
    this.on = false,
    this.icon,
  });
  final String label;
  final VoidCallback onTap;
  final bool on;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final p = context.travel;
    return Semantics(
      container: true,
      button: true,
      selected: on,
      child: Material(
        color: on ? p.leaf : p.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(color: on ? p.leaf : p.line),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 34),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (icon != null) ...[
                    Icon(
                      icon,
                      size: 15,
                      color: on ? TravelPalette.onLeaf : p.ink,
                    ),
                    const SizedBox(width: 5),
                  ],
                  Flexible(
                    child: Text(
                      label,
                      style: AscentTextStyles.button.copyWith(
                        color: on ? TravelPalette.onLeaf : p.ink,
                        fontSize: 13,
                        fontWeight: on ? FontWeight.w600 : FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Round tick: leaf when done, a fine ring when not.
class TravelTick extends StatelessWidget {
  const TravelTick(this.on, {super.key});
  final bool on;
  @override
  Widget build(BuildContext context) {
    final p = context.travel;
    return AnimatedContainer(
      duration: Duration(
        milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 200,
      ),
      width: 26,
      height: 26,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: on ? p.leafTint : p.card,
        border: Border.all(
          color: on ? p.leafTint : p.soft.withValues(alpha: .5),
        ),
      ),
      child: on ? Icon(AppIcons.check, size: 16, color: p.leafInk) : null,
    );
  }
}

/// A row: icon tile, two lines, and something at the end.
class TravelRow extends StatelessWidget {
  const TravelRow({
    super.key,
    this.leading,
    required this.title,
    this.sub,
    this.end,
    this.onTap,
    this.line = true,
    this.label,
    this.faint = false,
  });
  final Widget? leading, end;
  final String title;
  final String? sub;

  /// A small name above the title ("PNR"), for fields.
  final String? label;

  /// The title is only a prompt to fill something in.
  final bool faint;
  final VoidCallback? onTap;
  final bool line;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: Container(
      constraints: const BoxConstraints(minHeight: 60),
      padding: const EdgeInsets.symmetric(vertical: 9),
      decoration: line
          ? BoxDecoration(
              border: Border(bottom: BorderSide(color: context.travel.line)),
            )
          : null,
      child: Row(
        children: [
          if (leading != null) ...[leading!, const SizedBox(width: 12)],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (label != null) Text(label!, style: travelSmall(context)),
                Text(
                  title,
                  style: faint ? travelBody(context) : travelStrong(context),
                ),
                if (sub != null) Text(sub!, style: travelSmall(context)),
              ],
            ),
          ),
          if (end != null) ...[const SizedBox(width: 10), end!],
        ],
      ),
    ),
  );
}

/// Coloured circle with a person's initial; the same person keeps the same
/// colour through the trip.
class TravelFace extends StatelessWidget {
  const TravelFace(this.name, this.index, {super.key, this.size = 38});
  final String name;
  final int index;
  final double size;
  @override
  Widget build(BuildContext context) {
    final (bg, fg) = const [
      TravelTone.honey,
      TravelTone.clay,
      TravelTone.leaf,
      TravelTone.sky,
    ][index % 4].of(context);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      // The ring keeps the circle visible on a panel of its own colour.
      decoration: BoxDecoration(
        color: bg,
        shape: BoxShape.circle,
        border: Border.all(color: context.travel.card, width: 2),
      ),
      child: Text(
        name.isEmpty ? '?' : name.characters.first.toUpperCase(),
        textScaler: TextScaler.noScaling,
        style: AscentTextStyles.label.copyWith(color: fg),
      ),
    );
  }
}

/// Frosted button over a photo.
class PhotoGlass extends StatelessWidget {
  const PhotoGlass({
    super.key,
    required this.child,
    required this.onTap,
    this.dashed = false,
    this.padding = const EdgeInsets.all(12),
  });
  final Widget child;
  final VoidCallback? onTap;
  final bool dashed;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(22),
    child: BackdropFilter(
      filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
      child: CustomPaint(
        foregroundPainter: dashed
            ? const DashedBorder(TravelPalette.glassEdge, 22)
            : null,
        child: Material(
          color: TravelPalette.glass,
          child: InkWell(
            onTap: onTap,
            child: Container(
              padding: padding,
              decoration: dashed
                  ? null
                  : BoxDecoration(
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(color: TravelPalette.glassEdge),
                    ),
              child: child,
            ),
          ),
        ),
      ),
    ),
  );
}

/// "Opens something", at the end of a row.
class TravelArrow extends StatelessWidget {
  const TravelArrow({super.key});
  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Icon(AppIcons.chevronRight, size: 20, color: context.travel.soft),
  );
}

/// A plain box to type in.
class TravelField extends StatelessWidget {
  const TravelField({
    super.key,
    required this.controller,
    required this.hint,
    this.money = false,
    this.focus = false,
    this.named = false,
    this.id = false,
    this.align = TextAlign.start,
    this.onChanged,
    this.onDone,
  });
  final TextEditingController controller;
  final String hint;
  final bool money, focus;

  /// Keeps [hint] as a small name above what was typed.
  final bool named;

  /// An address like name@bank: no capitals, no guessing.
  final bool id;
  final TextAlign align;
  final ValueChanged<String>? onChanged;
  final VoidCallback? onDone;

  @override
  Widget build(BuildContext context) {
    final p = context.travel;
    OutlineInputBorder edge(Color c, [double w = 1]) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide(color: c, width: w),
    );
    return TextField(
      controller: controller,
      autofocus: focus,
      textAlign: align,
      keyboardType: money
          ? const TextInputType.numberWithOptions(decimal: true)
          : id
          ? TextInputType.emailAddress
          : null,
      autocorrect: !id,
      textCapitalization: id
          ? TextCapitalization.none
          : TextCapitalization.sentences,
      textInputAction: onDone == null ? TextInputAction.next : null,
      onChanged: onChanged,
      onSubmitted: onDone == null ? null : (_) => onDone!(),
      cursorColor: p.leafInk,
      style: travelStrong(context).copyWith(fontSize: 16),
      decoration: InputDecoration(
        hintText: named ? null : hint,
        hintStyle: travelBody(context).copyWith(fontSize: 16),
        labelText: named ? hint : null,
        labelStyle: travelBody(context).copyWith(fontSize: 16),
        floatingLabelStyle: travelSmall(context),
        prefixText: money && align == TextAlign.start ? '₹ ' : null,
        prefixStyle: travelStrong(context).copyWith(fontSize: 16),
        filled: true,
        fillColor: p.wash,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 13,
        ),
        border: edge(p.line),
        enabledBorder: edge(p.line),
        focusedBorder: edge(p.leaf, 1.6),
      ),
    );
  }
}
