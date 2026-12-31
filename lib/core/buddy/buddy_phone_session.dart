import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'buddy_agent.dart' show BuddyTurn;

/// Buddy's on-phone conversation (no key, or offline): quick commands and
/// answers about today. Kept outside the screen so going back, switching
/// tabs or opening Buddy again from Home keeps what was said. Plans are
/// written on the plan pad, not here.
class BuddyPhoneSession extends ChangeNotifier {
  /// Quick commands said on the phone, and their answers.
  final turns = <BuddyTurn>[];

  /// Interactive 1-tap action/confirmation pills shown beneath the latest reply.
  List<String> pendingOptions = const [];

  /// Pending quick-add phrase awaiting explicit confirmation before saving.
  String? pendingQuickAddText;

  void say(BuddyTurn turn) {
    turns.add(turn);
    notifyListeners();
  }

  void setOptions(List<String> options, {String? quickAddText}) {
    pendingOptions = options;
    pendingQuickAddText = quickAddText;
    notifyListeners();
  }

  void clearOptions() {
    if (pendingOptions.isEmpty && pendingQuickAddText == null) return;
    pendingOptions = const [];
    pendingQuickAddText = null;
    notifyListeners();
  }
}

/// Lives as long as the app does, so the conversation survives navigation.
/// Widgets listen to it (it is a [Listenable]) for changes.
final buddyPhoneSessionProvider = Provider<BuddyPhoneSession>((ref) {
  final s = BuddyPhoneSession();
  ref.onDispose(s.dispose);
  return s;
});
