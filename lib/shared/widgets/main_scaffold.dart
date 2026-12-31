import '../../core/services/haptics.dart';
import 'package:ascent/shared/icons/app_icons.dart';
import 'package:flutter/material.dart';
import '../../features/tour/feature_tour.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme/glass_theme.dart';
import '../../app/theme/home_design.dart';
import '../../app/theme/surface_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/providers/settings_provider.dart';
import 'ascent_snack_bar.dart';
import 'glass_chrome.dart';
import 'live_session_bar.dart';

/// The persistent shell around the five main tabs (docs/PRODUCT.md §4):
/// Home · Things · Assistant (centre) · Mind · You.
///
/// Each tab keeps its own navigation stack via
/// [StatefulShellRoute.indexedStack]. Back from any non-Home tab returns to
/// Home; on Home a second back within two seconds exits the app.
class MainScaffold extends ConsumerStatefulWidget {
  final StatefulNavigationShell shell;

  const MainScaffold({super.key, required this.shell});

  /// Index of the centre Assistant tab.
  static const assistantIndex = 2;

  @override
  ConsumerState<MainScaffold> createState() => _MainScaffoldState();
}

class _MainScaffoldState extends ConsumerState<MainScaffold> {
  DateTime? _lastBackPressTime;

  void _handleBack() {
    if (widget.shell.currentIndex != 0) {
      AscentHaptics.selectionClick();
      widget.shell.goBranch(0);
      return;
    }
    final now = DateTime.now();
    if (_lastBackPressTime == null ||
        now.difference(_lastBackPressTime!) > const Duration(seconds: 2)) {
      _lastBackPressTime = now;
      ScaffoldMessenger.of(context).removeCurrentSnackBar();
      AscentSnackBar.show(
        context,
        message: 'Press back again to exit',
        duration: const Duration(seconds: 2),
      );
      return;
    }
    SystemNavigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final assistantName = ref.watch(assistantNameProvider);
    final tabs = [
      const _TabItem(
        id: 'home',
        icon: AppIcons.home,
        activeIcon: AppIcons.home,
        label: 'Home',
      ),
      const _TabItem(
        id: 'things',
        icon: AppIcons.checkCircleOutline,
        activeIcon: AppIcons.checkCircle,
        label: 'Things',
      ),
      _TabItem(
        id: 'assistant',
        icon: AppIcons.autoAwesome,
        activeIcon: AppIcons.autoAwesome,
        label: assistantName,
      ),
      const _TabItem(
        id: 'mind',
        icon: AppIcons.lightbulbOutline,
        activeIcon: AppIcons.lightbulb,
        label: 'Mind',
      ),
      const _TabItem(
        id: 'you',
        icon: AppIcons.personOutline,
        activeIcon: AppIcons.person,
        label: 'You',
      ),
    ];
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _handleBack();
      },
      child: Scaffold(
        backgroundColor: HomeDesign.of(context).canvas,
        extendBody: true,
        body: widget.shell,
        // A running timer sits right above the tab bar on every tab, so it
        // never runs out of sight (docs/PRODUCT.md §5.2).
        bottomNavigationBar: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const LiveSessionBar(),
            _AscentTabBar(
              currentIndex: widget.shell.currentIndex,
              tabs: tabs,
              onTap: (index) {
                AscentHaptics.selectionClick();
                widget.shell.goBranch(
                  index,
                  initialLocation: index == widget.shell.currentIndex,
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// The floating glass capsule tab bar. Features a gliding spring active pill
/// behind the selected destination while keeping icons and labels crisp and
/// single-line even at `320 px @ 2.0×` text scale.
class _AscentTabBar extends StatelessWidget {
  const _AscentTabBar({
    required this.currentIndex,
    required this.onTap,
    required this.tabs,
  });

  final int currentIndex;
  final ValueChanged<int> onTap;
  final List<_TabItem> tabs;

  @override
  Widget build(BuildContext context) {
    final g = context.glass;
    final dark = g.isDark;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final alignmentX = tabs.length <= 1
        ? 0.0
        : -1.0 + (2.0 * currentIndex) / (tabs.length - 1);

    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppSpace.s12,
        AppSpace.s4,
        AppSpace.s12,
        (bottomInset > 0 ? bottomInset : AppSpace.s10) + AppSpace.s4,
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(28),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: dark ? 0.36 : 0.08),
              blurRadius: 26,
              offset: const Offset(0, 10),
            ),
            BoxShadow(
              color: Colors.black.withValues(alpha: dark ? 0.2 : 0.03),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: GlassChrome(
          key: const ValueKey('ascent_tab_bar'),
          borderRadius: BorderRadius.circular(28),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpace.s6,
            vertical: AppSpace.s6,
          ),
          child: Stack(
            children: [
              // Gliding active destination pill behind the tab row.
              Positioned.fill(
                child: AnimatedAlign(
                  alignment: Alignment(alignmentX, 0),
                  duration: reduceMotion
                      ? Duration.zero
                      : const Duration(milliseconds: 280),
                  curve: Curves.easeOutCubic,
                  child: FractionallySizedBox(
                    widthFactor: 1 / tabs.length,
                    heightFactor: 1,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: g.actionInk.withValues(
                            alpha: dark ? 0.16 : 0.10,
                          ),
                          borderRadius: BorderRadius.circular(22),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Row(
                children: [
                  for (var i = 0; i < tabs.length; i++)
                    Expanded(
                      child: TourTarget(
                        id: 'tab_${tabs[i].id}',
                        child: _TabButton(
                          key: ValueKey('tab_${tabs[i].id}'),
                          item: tabs[i],
                          active: i == currentIndex,
                          centre: i == MainScaffold.assistantIndex,
                          onTap: () => onTap(i),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TabButton extends StatelessWidget {
  const _TabButton({
    super.key,
    required this.item,
    required this.active,
    required this.centre,
    required this.onTap,
  });

  final _TabItem item;
  final bool active;
  final bool centre;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final g = context.glass;
    final fg = active ? g.actionInk : g.inkMuted;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final icon = AnimatedScale(
      scale: active && !reduceMotion ? 1.06 : 1.0,
      duration: reduceMotion
          ? Duration.zero
          : const Duration(milliseconds: 200),
      curve: Curves.easeOutBack,
      child: Icon(
        active ? item.activeIcon : item.icon,
        size: centre ? 22 : 22,
        color: fg,
      ),
    );
    return Semantics(
      button: true,
      selected: active,
      label: item.label,
      excludeSemantics: true,
      child: InkResponse(
        onTap: onTap,
        containedInkWell: true,
        highlightShape: BoxShape.rectangle,
        borderRadius: BorderRadius.circular(22),
        splashColor: g.actionInk.withValues(alpha: 0.08),
        highlightColor: Colors.transparent,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 50),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpace.s4,
                vertical: AppSpace.s4,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (centre && !active)
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: g.actionInk.withValues(alpha: 0.07),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpace.s8,
                          vertical: 1,
                        ),
                        child: icon,
                      ),
                    )
                  else
                    icon,
                  const SizedBox(height: 2),
                  AnimatedDefaultTextStyle(
                    duration: reduceMotion
                        ? Duration.zero
                        : const Duration(milliseconds: 180),
                    style: AscentTextStyles.tabLabel.copyWith(
                      color: fg,
                      fontSize: 11.5,
                      fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                      letterSpacing: active ? -0.1 : 0,
                    ),
                    child: Text(item.label, maxLines: 1, softWrap: false),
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

class _TabItem {
  final IconData icon;
  final IconData activeIcon;
  final String label;
  final String id;

  const _TabItem({
    required this.id,
    required this.icon,
    required this.activeIcon,
    required this.label,
  });
}
