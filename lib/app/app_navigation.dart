import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

/// Root locations of the five main tabs, in tab-bar order (docs/PRODUCT.md §4).
class AscentTabs {
  AscentTabs._();

  static const home = '/home';
  static const things = '/things';
  static const assistant = '/ai-assistant';
  static const mind = '/thought-wall';
  static const you = '/you';

  static const roots = [home, things, assistant, mind, you];

  /// The tab index whose root matches [location]'s path, or null.
  static int? indexOf(String location) {
    final path = Uri.tryParse(location)?.path;
    final index = roots.indexOf(path ?? '');
    return index < 0 ? null : index;
  }
}

/// Old links to the retired task board (`/today?task=12`, still inside saved
/// alarms and chats) as the Things link they mean. Anything else unchanged.
String currentLocation(String location) {
  final uri = Uri.tryParse(location);
  if (uri == null || uri.path != '/today') return location;
  final task = uri.queryParameters['task'];
  return Uri(
    path: AscentTabs.things,
    queryParameters: task == null ? null : {'focus': task},
  ).toString();
}

/// Opens any in-app location the right way.
///
/// A tab root must be opened with `go` so the shell switches tabs; pushing it
/// would stack the page inside the current tab and leave the wrong tab
/// selected. Everything else is pushed so back returns to where the user was.
///
/// A tab link to one item (`/things?focus=12`, `/thought-wall?thought=3`) is
/// stamped, so tapping the same item again finds and lights it again.
extension AscentRouterNavigation on GoRouter {
  void open(String location, {Object? extra}) {
    location = currentLocation(location);
    if (AscentTabs.indexOf(location) != null) {
      final toItem = const {
        'focus',
        'thought',
      }.any(Uri.parse(location).queryParameters.containsKey);
      go(
        location,
        extra: extra ?? (toItem ? DateTime.now().microsecondsSinceEpoch : null),
      );
    } else {
      push(location, extra: extra);
    }
  }
}

extension AscentContextNavigation on BuildContext {
  void open(String location, {Object? extra}) =>
      GoRouter.of(this).open(location, extra: extra);
}
