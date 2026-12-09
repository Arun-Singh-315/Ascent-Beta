import 'package:flutter/cupertino.dart' show CupertinoActivityIndicator;
import 'package:flutter/material.dart';

import '../../../app/theme/ascent_tokens.dart';
import '../../../app/theme/text_styles.dart';
import '../../../core/services/haptics.dart';
import '../../../shared/icons/app_icons.dart';

/// What letting go of a pull on Home will do.
enum HomePull { none, refresh, capture }

/// The pull distance (logical px) that refreshes, and the longer one that
/// opens capture.
const homePullRefreshAt = 70.0;
const homePullCaptureAt = 150.0;

/// What a pull of [distance] does when released.
HomePull homePullFor(double distance) => distance >= homePullCaptureAt
    ? HomePull.capture
    : distance >= homePullRefreshAt
    ? HomePull.refresh
    : HomePull.none;

/// Pull down on Home: a short pull refreshes, a long pull opens capture
/// with the keyboard up. A quiet label at the top says which one letting go
/// will do, with a haptic tick each time that changes.
///
/// Wraps Home's list, which must use bouncing scroll physics so a pull
/// shows as negative scroll pixels.
class HomePullActions extends StatefulWidget {
  const HomePullActions({
    super.key,
    required this.child,
    required this.onRefresh,
    required this.onCapture,
  });

  final Widget child;
  final Future<void> Function() onRefresh;
  final VoidCallback onCapture;

  @override
  State<HomePullActions> createState() => _HomePullActionsState();
}

class _HomePullActionsState extends State<HomePullActions> {
  final _pull = ValueNotifier<double>(0);
  final _refreshing = ValueNotifier<bool>(false);
  bool _dragging = false;
  HomePull _armed = HomePull.none;

  @override
  void dispose() {
    _pull.dispose();
    _refreshing.dispose();
    super.dispose();
  }

  bool _onScroll(ScrollNotification n) {
    if (n.depth != 0 || n.metrics.axis != Axis.vertical) return false;
    final distance = (n.metrics.minScrollExtent - n.metrics.pixels).clamp(
      0.0,
      double.infinity,
    );
    if (n is ScrollStartNotification) {
      _dragging = n.dragDetails != null;
    } else if (n is ScrollUpdateNotification) {
      if (n.dragDetails != null) {
        _dragging = true;
        _pull.value = distance;
        final next = homePullFor(distance);
        if (next != _armed) {
          if (next != HomePull.none) AscentHaptics.selectionClick();
          _armed = next;
        }
      } else if (_dragging) {
        // The finger lifted; the list springs back from here.
        _release();
      } else {
        _pull.value = distance;
      }
    } else if (n is ScrollEndNotification) {
      if (_dragging) _release();
      _pull.value = 0;
    }
    return false;
  }

  Future<void> _release() async {
    _dragging = false;
    final action = _armed;
    _armed = HomePull.none;
    switch (action) {
      case HomePull.capture:
        AscentHaptics.lightImpact();
        widget.onCapture();
      case HomePull.refresh:
        if (_refreshing.value) return;
        _refreshing.value = true;
        try {
          await widget.onRefresh();
        } finally {
          if (mounted) _refreshing.value = false;
        }
      case HomePull.none:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return NotificationListener<ScrollNotification>(
      onNotification: _onScroll,
      child: Stack(
        children: [
          Positioned.fill(child: widget.child),
          Positioned(
            // Below the live pill, in the gap the pull opens above the date.
            top: MediaQuery.paddingOf(context).top + 48,
            left: 0,
            right: 0,
            child: IgnorePointer(
              child: ListenableBuilder(
                listenable: Listenable.merge([_pull, _refreshing]),
                builder: (context, _) {
                  final refreshing = _refreshing.value;
                  final pull = _pull.value;
                  if (!refreshing && pull <= 8) return const SizedBox.shrink();
                  final mode = homePullFor(pull);
                  final capture = mode == HomePull.capture;
                  final label = refreshing
                      ? 'Refreshing'
                      : switch (mode) {
                          HomePull.capture => 'Release to capture',
                          HomePull.refresh => 'Release to refresh',
                          HomePull.none => 'Pull to refresh',
                        };
                  return Opacity(
                    opacity: refreshing
                        ? 1
                        : (pull / homePullRefreshAt).clamp(0.0, 1.0),
                    child: Center(
                      child: Row(
                        key: const ValueKey('home_pull_label'),
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (refreshing)
                            const CupertinoActivityIndicator(radius: 8)
                          else
                            Icon(
                              capture ? AppIcons.add : AppIcons.arrowDownward,
                              size: 16,
                              color: capture ? t.action : t.labelTertiary,
                            ),
                          const SizedBox(width: 6),
                          Text(
                            label,
                            style: AscentTextStyles.meta.copyWith(
                              color: capture ? t.action : t.labelTertiary,
                              fontWeight: capture ? FontWeight.w600 : null,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}
