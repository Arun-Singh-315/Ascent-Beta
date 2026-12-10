import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'settings_provider.dart';

const homeLayoutPreferenceKey = 'ascent_home_layout_v1';

/// The cards a person can show, hide and order on Home, below the header
/// and Now (which always stay at the top), in the default order.
const homeSections = <String, String>{
  'apps': 'Your apps',
  'buddy': 'Buddy',
  'wrapup': 'Evening wrap-up',
  'things': 'Things',
  'thoughts': 'Thoughts',
  'life': 'Life',
  'promises': 'Promises',
  'travel': 'Travel',
  'checkin': 'Evening check-in',
  'vault': 'Vault',
};

/// One line on what each card shows, for Customize Home.
const homeSectionHints = <String, String>{
  'apps': 'A row of shortcuts to the features you use',
  'buddy': 'Plan with your buddy: what’s free, and a tap to start',
  'wrapup': 'After 9 pm: how the day went and a start on tomorrow',
  'things': 'Today’s to-dos, activities and reminders',
  'thoughts': 'Your latest thoughts and a place to write',
  'life': 'Water, medicine, money and the rest of your day',
  'promises': 'The promise you made yourself today',
  'travel': 'A trip that is on or coming up',
  'checkin': 'How the day went, after 5 pm',
  'vault': 'A quick way into your secure notes and cards',
};

/// Older names for the same cards, so saved layouts and the assistant's
/// "hide mind on home" keep working.
const homeSectionAliases = <String, String>{
  'today': 'things',
  'mind': 'thoughts',
  'thought': 'thoughts',
  'shortcuts': 'apps',
};

/// The section id for [name] (an id or an older alias), or null.
String? homeSectionId(String name) {
  final id = homeSectionAliases[name] ?? name;
  return homeSections.containsKey(id) ? id : null;
}

/// Cards Home shows until the person chooses otherwise.
const _defaultVisible = {
  'apps',
  'buddy',
  'wrapup',
  'things',
  'thoughts',
  'life',
  'promises',
  'travel',
};

class HomeLayout {
  HomeLayout({required List<String> order, required Set<String> visible})
    : order = List.unmodifiable(_complete(order)),
      visible = Set.unmodifiable(visible.where(homeSections.containsKey));

  /// Every section exactly once, top to bottom.
  final List<String> order;
  final Set<String> visible;

  /// Shown sections, in order.
  List<String> get shown => order.where(visible.contains).toList();

  static List<String> _complete(List<String> order) {
    final seen = <String>{};
    return [
      for (final id in order)
        if (homeSections.containsKey(id) && seen.add(id)) id,
      for (final id in homeSections.keys)
        if (seen.add(id)) id,
    ];
  }

  factory HomeLayout.defaults() =>
      HomeLayout(order: homeSections.keys.toList(), visible: _defaultVisible);

  HomeLayout copyWith({List<String>? order, Set<String>? visible}) =>
      HomeLayout(order: order ?? this.order, visible: visible ?? this.visible);

  HomeLayout show(String id, bool on) =>
      copyWith(visible: on ? {...visible, id} : ({...visible}..remove(id)));

  /// Moves [id] one place up (-1) or down (+1) among the shown sections,
  /// so a hidden one in between never makes a move look like nothing.
  ///
  /// [skip] leaves out cards that are shown but empty right now (the
  /// evening wrap-up before 9 pm).
  HomeLayout move(String id, int by, {Set<String> skip = const {}}) {
    final shownNow = shown.where((s) => !skip.contains(s)).toList();
    final at = shownNow.indexOf(id);
    final to = at + by;
    if (at < 0 || to < 0 || to >= shownNow.length) return this;
    final other = shownNow[to];
    final next = [...order];
    final a = next.indexOf(id), b = next.indexOf(other);
    next[a] = other;
    next[b] = id;
    return copyWith(order: next);
  }

  Map<String, dynamic> toJson() => {
    'version': 3,
    'order': order,
    'visible': visible.toList(),
    // Cards that existed when this was saved; ones added later get their
    // default visibility instead of starting hidden.
    'known': homeSections.keys.toList(),
  };

  factory HomeLayout.fromJson(Map<String, dynamic> json) {
    final version = json['version'];
    final rawOrder = json['order'], rawVisible = json['visible'];
    if (rawOrder is! List ||
        rawVisible is! List ||
        rawOrder.any((id) => id is! String) ||
        rawVisible.any((id) => id is! String)) {
      throw const FormatException('Invalid Home layout');
    }
    final order = rawOrder.cast<String>();
    final visible = rawVisible.cast<String>().toSet();
    if (version == 3) {
      final known = json['known'] is List
          ? (json['known'] as List).whereType<String>().toSet()
          : order.toSet();
      return HomeLayout(
        order: _withNew(order, known),
        visible: {
          ...visible,
          for (final id in _defaultVisible)
            if (!known.contains(id)) id,
        },
      );
    }
    if (version == 1 || version == 2) return _fromOld(json, visible);
    throw const FormatException('Invalid Home layout');
  }

  /// [order] with cards added since it was saved slotted in at their
  /// default place (after the card they follow by default).
  static List<String> _withNew(List<String> order, Set<String> known) {
    final next = [...order];
    final defaults = homeSections.keys.toList();
    for (final (i, id) in defaults.indexed) {
      if (known.contains(id) || next.contains(id)) continue;
      final before = i == 0 ? null : defaults[i - 1];
      final at = before == null ? -1 : next.indexOf(before);
      next.insert(at + 1, id);
    }
    return next;
  }

  /// Layouts saved before v3. Only Promises, the check-in and Vault were
  /// ever honoured by Home then, so only those choices carry over; the rest
  /// stay as people saw them (shown).
  static HomeLayout _fromOld(Map<String, dynamic> json, Set<String> visible) {
    final shortcuts = json['shortcuts'];
    final vaultAsShortcut =
        shortcuts == null || (shortcuts is List && shortcuts.contains('vault'));
    final hadPromises = (json['order'] as List).contains('promises');
    return HomeLayout(
      order: homeSections.keys.toList(),
      visible: {
        'apps',
        'wrapup',
        'things',
        'thoughts',
        'life',
        'travel',
        if (visible.contains('promises') || !hadPromises) 'promises',
        if (visible.contains('checkin')) 'checkin',
        if (visible.contains('vault') && !vaultAsShortcut) 'vault',
      },
    );
  }
}

class HomeLayoutNotifier extends Notifier<HomeLayout> {
  @override
  HomeLayout build() {
    final raw = ref
        .watch(sharedPreferencesProvider)
        .getString(homeLayoutPreferenceKey);
    if (raw != null) {
      try {
        return HomeLayout.fromJson(jsonDecode(raw) as Map<String, dynamic>);
      } catch (_) {}
    }
    return HomeLayout.defaults();
  }

  /// Applies [layout] at once and saves it on this phone.
  Future<void> save(HomeLayout layout) async {
    state = layout;
    await ref
        .read(sharedPreferencesProvider)
        .setString(homeLayoutPreferenceKey, jsonEncode(layout.toJson()));
  }
}

final homeLayoutProvider = NotifierProvider<HomeLayoutNotifier, HomeLayout>(
  HomeLayoutNotifier.new,
);
