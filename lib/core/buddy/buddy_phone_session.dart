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

  void say(BuddyTurn turn) {
    turns.add(turn);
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
