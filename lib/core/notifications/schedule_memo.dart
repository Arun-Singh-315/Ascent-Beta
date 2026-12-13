/// What this run of the app last told Android about each alert id, so a
/// resync that changes nothing costs nothing (each schedule or cancel is a
/// round trip to Android's main thread, and the notification plugin
/// rewrites its whole saved list every time).
///
/// Only ever trusted for what this process did itself: it starts empty,
/// and is cleared on resume (a notification button may have changed things
/// from the background) and by any path it doesn't track.
///
/// Resyncs clear a whole range of ids and then fill some of them again.
/// Inside a batch, cancels wait until the end and are dropped for ids that
/// were filled again, so an unchanged alert is neither cancelled nor set.
class ScheduleMemo {
  final _scheduled = <int, String>{};
  final _absent = <int>{};
  final _deferred = <int>{};
  var _depth = 0;

  /// Whether [id] needs scheduling for [signature] (it isn't already).
  bool needsSchedule(int id, String signature) => _scheduled[id] != signature;

  void scheduled(int id, String signature) {
    _scheduled[id] = signature;
    _absent.remove(id);
  }

  /// Whether [id] needs cancelling (it isn't already known to be gone).
  bool needsCancel(int id) => !_absent.contains(id);

  void cancelled(int id) {
    _absent.add(id);
    _scheduled.remove(id);
  }

  /// [id] is about to be set: a cancel waiting in the batch is dropped.
  void filling(int id) => _deferred.remove(id);

  /// Something else touched [id]: the next schedule or cancel goes through.
  void forget(int id) {
    _deferred.remove(id);
    _absent.remove(id);
    _scheduled.remove(id);
  }

  void beginBatch() => _depth++;

  /// Holds a cancel of [id] until the batch ends; false outside a batch.
  bool defer(int id) {
    if (_depth == 0) return false;
    _deferred.add(id);
    return true;
  }

  /// Ends a batch; when the last one ends, the cancels still owed.
  List<int> endBatch() {
    if (_depth > 0) _depth--;
    if (_depth > 0) return const [];
    final owed = _deferred.toList();
    _deferred.clear();
    return owed;
  }

  void clear() {
    _absent.clear();
    _scheduled.clear();
  }
}
