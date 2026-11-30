import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Speaking out loud with the phone's own voice (offline). [speak] returns
/// true once the line has been spoken, false when no voice is available,
/// so callers can fall back to captions only.
abstract class VoiceOutput {
  Future<bool> speak(String text);
  Future<void> stop();
}

class DeviceVoiceOutput implements VoiceOutput {
  DeviceVoiceOutput() {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'done') {
        _waiting.remove(call.arguments as String)?.complete(true);
      }
    });
  }

  static const _channel = MethodChannel('ascent/speech');
  final _waiting = <String, Completer<bool>>{};
  int _n = 0;

  @override
  Future<bool> speak(String text) async {
    final id = 'line_${_n++}';
    final done = Completer<bool>();
    _waiting[id] = done;
    try {
      final ok = await _channel.invokeMethod<bool>('speak', {
        'text': text,
        'id': id,
      });
      if (ok != true) {
        _waiting.remove(id);
        return false;
      }
    } catch (_) {
      _waiting.remove(id);
      return false;
    }
    // Never hang: a generous limit from the length of the line.
    return done.future.timeout(
      Duration(seconds: 4 + text.length ~/ 8),
      onTimeout: () {
        _waiting.remove(id);
        return true;
      },
    );
  }

  @override
  Future<void> stop() async {
    for (final c in _waiting.values) {
      if (!c.isCompleted) c.complete(false);
    }
    _waiting.clear();
    try {
      await _channel.invokeMethod<void>('stop');
    } catch (_) {}
  }
}

/// Overridden in tests with a fake.
final voiceOutputProvider = Provider<VoiceOutput>((ref) => DeviceVoiceOutput());
