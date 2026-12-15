import '../../core/services/haptics.dart';
import 'package:ascent/shared/icons/app_icons.dart';
import 'package:ascent/app/theme/surface_tokens.dart';
import 'package:ascent/app/theme/text_styles.dart';
import 'package:ascent/shared/widgets/app_surfaces.dart';
import 'package:flutter/material.dart';
import 'ascent_backdrop.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme/glass_theme.dart';
import 'feature_guide.dart';
import 'glass_surface.dart';

/// The unified Liquid Glass page scaffold for Ascent.
///
/// Wraps any screen in the signature Ascent atmospheric background
/// (deep obsidian base + dual ambient glows), with a translucent,
/// haptic-enabled glass header that seamlessly matches the Home screen.
class AscentScaffold extends StatelessWidget {
  final String? title;
  final Widget? titleWidget;
  final String? subtitle;
  final List<Widget>? actions;
  final Widget? leading;
  final bool showBackButton;
  final VoidCallback? onBack;
  final Widget body;
  final Widget? floatingActionButton;
  final FloatingActionButtonLocation? floatingActionButtonLocation;
  final Widget? bottomNavigationBar;

  /// A flat canvas shared by the page and app bar when supplied.
  final Color? backgroundColor;

  /// The backdrop painted behind the screen when [backgroundColor] is not
  /// set: [BackdropTone.calm] by default, so no screen sits on flat grey.
  final BackdropTone? backdrop;
  final PreferredSizeWidget? bottom;
  final bool showFeatureHelp;
  final bool safeAreaTop;
  final bool safeAreaBottom;

  /// Shows [title] as an iOS large title above the body that collapses into
  /// the nav bar as the body scrolls (root tabs, docs/PRODUCT.md §4).
  final bool largeTitle;

  const AscentScaffold({
    super.key,
    this.title,
    this.titleWidget,
    this.subtitle,
    this.actions,
    this.leading,
    this.showBackButton = true,
    this.onBack,
    required this.body,
    this.floatingActionButton,
    this.floatingActionButtonLocation,
    this.bottomNavigationBar,
    this.backgroundColor,
    this.backdrop,
    this.bottom,
    this.showFeatureHelp = true,
    this.safeAreaTop = true,
    this.safeAreaBottom = true,
    this.largeTitle = false,
  });

  @override
  Widget build(BuildContext context) {
    if (largeTitle && title != null && titleWidget == null) {
      return _LargeTitleScaffold(scaffold: this);
    }
    return _buildScaffold(context);
  }

  Widget _buildScaffold(
    BuildContext context, {
    Widget? collapsedTitle,
    Widget? bodyOverride,
  }) {
    final titleWidget = collapsedTitle ?? this.titleWidget;
    final body = bodyOverride ?? this.body;
    // Without a colour of its own, the screen sits on a soft backdrop.
    final painted = backgroundColor == null;
    final bg = painted ? Colors.transparent : backgroundColor!;

    final scaffold = Scaffold(
      backgroundColor: bg,
      extendBodyBehindAppBar: false,
      floatingActionButton: floatingActionButton,
      floatingActionButtonLocation: floatingActionButtonLocation,
      bottomNavigationBar: bottomNavigationBar,
      appBar:
          (title != null ||
              titleWidget != null ||
              leading != null ||
              (actions != null && actions!.isNotEmpty))
          ? AscentAppBar(
              backgroundColor: painted ? Colors.transparent : backgroundColor,
              title: title,
              titleWidget: titleWidget,
              subtitle: subtitle,
              leading: leading,
              actions: [
                ...?actions,
                if (title == 'Settings')
                  IconButton(
                    tooltip: 'Replay guided tour',
                    icon: const Icon(AppIcons.tour),
                    onPressed: () => showAscentTour(context),
                  ),
                if (showFeatureHelp && guideFor(title) != null)
                  IconButton(
                    tooltip: 'How this works',
                    icon: const Icon(AppIcons.helpOutline),
                    onPressed: () => showFeatureGuide(context, title!),
                  ),
              ],
              showBackButton: showBackButton,
              onBack: onBack,
              bottom: bottom,
            )
          : null,
      body: SafeArea(
        top: safeAreaTop && (title == null && titleWidget == null),
        bottom: safeAreaBottom,
        child: ColoredBox(
          color: bg,
          child: FeatureGuideHost(feature: title, child: body),
        ),
      ),
    );
    if (!painted) return scaffold;
    return AscentBackdrop(tone: backdrop ?? BackdropTone.calm, child: scaffold);
  }
}

class _LargeTitleScaffold extends StatefulWidget {
  const _LargeTitleScaffold({required this.scaffold});

  final AscentScaffold scaffold;

  @override
  State<_LargeTitleScaffold> createState() => _LargeTitleScaffoldState();
}

class _LargeTitleScaffoldState extends State<_LargeTitleScaffold> {
  /// 0 = large title fully shown, 1 = collapsed into the nav bar.
  final _collapse = ValueNotifier<double>(0);

  @override
  void dispose() {
    _collapse.dispose();
    super.dispose();
  }

  bool _onScroll(ScrollNotification n) {
    if (n.depth == 0 && n.metrics.axis == Axis.vertical) {
      _collapse.value = (n.metrics.pixels / _collapseDistance).clamp(0.0, 1.0);
    }
    return false;
  }

  static const _collapseDistance = 52.0;

  @override
  Widget build(BuildContext context) {
    final s = widget.scaffold;
    final g = context.glass;
    final title = s.title!;
    final collapsedTitle = ValueListenableBuilder<double>(
      valueListenable: _collapse,
      builder: (context, value, _) => Opacity(
        opacity: value,
        child: ExcludeSemantics(
          excluding: value < .5,
          child: Text(
            title,
            style: AscentTextStyles.listRowTitle.copyWith(color: g.ink),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ),
    );
    final header = ValueListenableBuilder<double>(
      valueListenable: _collapse,
      builder: (context, value, child) => ClipRect(
        child: Align(
          alignment: Alignment.bottomLeft,
          heightFactor: 1 - value,
          child: Opacity(opacity: 1 - value, child: child),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpace.s16,
          AppSpace.s0,
          AppSpace.s16,
          AppSpace.s8,
        ),
        child: Semantics(
          header: true,
          child: Align(
            alignment: Alignment.centerLeft,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                title,
                key: const ValueKey('large_title'),
                style: AscentTextStyles.largeTitle.copyWith(color: g.ink),
                maxLines: 1,
              ),
            ),
          ),
        ),
      ),
    );
    return s._buildScaffold(
      context,
      collapsedTitle: collapsedTitle,
      bodyOverride: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          Expanded(
            child: NotificationListener<ScrollNotification>(
              onNotification: _onScroll,
              child: s.body,
            ),
          ),
        ],
      ),
    );
  }
}

/// A liquid glass app bar that provides a frosted translucent look,
/// tactile back pill button, and unified typography.
class AscentAppBar extends StatelessWidget implements PreferredSizeWidget {
  final Color? backgroundColor;
  final String? title;
  final Widget? titleWidget;
  final String? subtitle;
  final Widget? leading;
  final List<Widget>? actions;
  final bool showBackButton;
  final VoidCallback? onBack;
  final PreferredSizeWidget? bottom;

  const AscentAppBar({
    super.key,
    this.backgroundColor,
    this.title,
    this.titleWidget,
    this.subtitle,
    this.leading,
    this.actions,
    this.showBackButton = true,
    this.onBack,
    this.bottom,
  });

  @override
  Size get preferredSize =>
      Size.fromHeight(kToolbarHeight + (bottom?.preferredSize.height ?? 0.0));

  @override
  Widget build(BuildContext context) {
    final g = context.glass;

    Widget? leadingWidget = leading;
    if (leadingWidget == null && showBackButton) {
      leadingWidget = _LiquidBackButton(onPressed: onBack);
    }

    Widget? headerTitle = titleWidget;
    if (headerTitle == null && title != null) {
      headerTitle = FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title!,
              style: AscentTextStyles.displaySmall
                  .copyWith(color: g.ink, letterSpacing: -0.3)
                  .merge(AppTypeRoles.typeRole69),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            if (subtitle != null && subtitle!.isNotEmpty) ...[
              const SizedBox(height: 1),
              Text(
                subtitle!,
                style: AscentTextStyles.caption.copyWith(color: g.inkMuted),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ],
        ),
      );
    }

    return AppBar(
      systemOverlayStyle:
          (Theme.of(context).brightness == Brightness.dark
                  ? SystemUiOverlayStyle.light
                  : SystemUiOverlayStyle.dark)
              .copyWith(statusBarColor: Colors.transparent),
      backgroundColor:
          backgroundColor ??
          ((Theme.of(context).brightness == Brightness.dark)
              ? g.bg.withValues(alpha: .85)
              : Colors.transparent),
      flexibleSpace:
          backgroundColor != null ||
              (Theme.of(context).brightness == Brightness.dark)
          ? null
          : const GlassSurface(
              enableBlur: true,
              radius: 0,
              padding: EdgeInsets.zero,
              child: SizedBox.expand(),
            ),
      elevation: 0,
      scrolledUnderElevation: 0,
      leading: leadingWidget,
      leadingWidth: 54,
      title: headerTitle,
      actions: [...?actions, const SizedBox(width: 8)],
      bottom: bottom,
      centerTitle: false,
    );
  }
}

class _LiquidBackButton extends StatelessWidget {
  final VoidCallback? onPressed;

  const _LiquidBackButton({this.onPressed});

  @override
  Widget build(BuildContext context) {
    final g = context.glass;

    return Center(
      child: AppTag(
        width: 36,
        height: 36,
        nightDecoration: BoxDecoration(
          color: g.fill,
          shape: BoxShape.circle,
          border: Border.all(color: g.edge, width: AppBorderScale.w0point9),
        ),
        child: Material(
          color: AppPalette.transparent,
          child: AppTapArea(
            customBorder: const CircleBorder(),
            onTap: () {
              AscentHaptics.lightImpact();
              if (onPressed != null) {
                onPressed!();
              } else if (context.canPop()) {
                context.pop();
              } else {
                context.go('/home');
              }
            },
            child: Center(
              child: Icon(AppIcons.arrowBack, size: 18, color: g.ink),
            ),
          ),
        ),
      ),
    );
  }
}
