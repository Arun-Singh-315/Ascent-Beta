import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'home_widget_sync.dart';

/// The home-screen widgets Ascent offers, in the order they're shown.
enum HomeWidgetKind {
  now('Now', 'What to do now, and what comes next', '4 × 2'),
  today('Today', 'Today’s things at a glance', '4 × 3'),
  water('Water', 'Water today, with +250 ml in one tap', '2 × 2'),
  capture('Capture', 'Add anything in one tap', '4 × 1');

  const HomeWidgetKind(this.title, this.description, this.size);
  final String title, description, size;
}

/// Asks the launcher to place a widget ("Add widget?") and reads which ones
/// are already on the home screen. Android only; elsewhere nothing is
/// supported.
class HomeWidgetPins {
  const HomeWidgetPins([this._channel = homeWidgetChannel]);
  final MethodChannel _channel;

  static bool get _android => !kIsWeb && Platform.isAndroid;

  /// Whether the launcher shows its own "Add widget?" prompt for apps.
  Future<bool> canPin() async {
    if (!_android) return false;
    try {
      return await _channel.invokeMethod<bool>('canPin') ?? false;
    } on PlatformException {
      return false;
    }
  }

  /// Kinds already on the home screen.
  Future<Set<HomeWidgetKind>> placed() async {
    if (!_android) return {};
    try {
      final names = await _channel.invokeListMethod<String>('placed') ?? [];
      return {
        for (final k in HomeWidgetKind.values)
          if (names.contains(k.name)) k,
      };
    } on PlatformException {
      return {};
    }
  }

  /// Shows the prompt. False when the launcher said no or can't.
  Future<bool> pin(HomeWidgetKind kind) async {
    if (!_android) return false;
    try {
      return await _channel.invokeMethod<bool>('pin', {'kind': kind.name}) ??
          false;
    } on PlatformException {
      return false;
    }
  }
}

final homeWidgetPinsProvider = Provider<HomeWidgetPins>(
  (ref) => const HomeWidgetPins(),
);
