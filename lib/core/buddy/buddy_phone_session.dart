import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'buddy_agent.dart' show BuddyTurn;
import 'local_planner.dart';

/// Buddy's on-phone conversation (no key, or offline), kept outside the
/// screen so going back, switching tabs or opening Buddy again from Home
/// never throws away a plan you were shaping.
class BuddyPhoneSession extends ChangeNotifier {
  /// The plan being shaped on the phone, when there is one.
  LocalPlanner? planner;

  /// What each on-phone plan version added, by plan id, for Undo.
  final added = <String, Map<String, dynamic>>{};

  /// Quick commands said on the phone, and their answers.
  final turns = <BuddyTurn>[];

  /// The plan id the person last added, so the screen can offer next steps.
  String? lastAdded;

  /// The newest plan, when it hasn't been added yet: Home offers to carry on.
  Map<String, dynamic>? get openPlan {
    final p = planner;
    if (p == null || p.plan == null || added.containsKey(p.planId)) {
      return null;
    }
    return p.plan;
  }

  void start(LocalPlanner p) {
    planner = p;
    lastAdded = null;
    notifyListeners();
  }

  void end() {
    planner = null;
    lastAdded = null;
    notifyListeners();
  }

  void markAdded(String id, Map<String, dynamic> receipt) {
    added[id] = receipt;
    lastAdded = id;
    notifyListeners();
  }

  void unmarkAdded(String id) {
    added.remove(id);
    if (lastAdded == id) lastAdded = null;
    notifyListeners();
  }

  void say(BuddyTurn turn) {
    turns.add(turn);
    notifyListeners();
  }

  /// Something changed inside [planner].
  void touch() => notifyListeners();
}

/// Lives as long as the app does, so the conversation survives navigation.
/// Widgets listen to it (it is a [Listenable]) for changes.
final buddyPhoneSessionProvider = Provider<BuddyPhoneSession>((ref) {
  final s = BuddyPhoneSession();
  ref.onDispose(s.dispose);
  return s;
});
