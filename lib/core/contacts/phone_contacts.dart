import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// A person and one number.
typedef PhoneContact = ({String name, String phone});

/// "Call mom", "phone Rahul at 6", "ring dad tomorrow": the name to call,
/// or null when the to-do isn't a call.
String? callTarget(String title) {
  final m = RegExp(
    r'^\s*(?:call|phone|ring|dial)\s+(?:up\s+)?(.+?)'
    r'(?:\s+(?:at|on|tomorrow|today|tonight|in|by|before|after|about|re|regarding|for|to|and|this|next|every|morning|evening|afternoon)\b.*)?\s*$',
    caseSensitive: false,
  ).firstMatch(title);
  if (m == null) return null;
  var name = m.group(1)!.trim();
  name = name.replaceAll(RegExp(r'[^\p{L}\p{N}\s.\x27-]', unicode: true), '');
  name = name.trim();
  if (name.isEmpty || name.split(RegExp(r'\s+')).length > 3) return null;
  return name;
}

/// Words a contact may be saved under, for family names people type.
List<String> contactSearchWords(String name) {
  final n = name.toLowerCase().trim();
  const family = <String, List<String>>{
    'mom': ['mom', 'mummy', 'mumma', 'mum', 'maa', 'mother', 'amma', 'mommy'],
    'dad': ['dad', 'papa', 'pappa', 'daddy', 'father', 'pitaji', 'appa'],
    'bro': ['bro', 'bhai', 'bhaiya', 'brother'],
    'sis': ['sis', 'didi', 'sister', 'behen'],
  };
  for (final e in family.entries) {
    if (e.key == n || e.value.contains(n)) return e.value;
  }
  return [n];
}

/// The phone's contacts and calling. Swapped out in tests.
class PhoneContacts {
  const PhoneContacts();
  static const _channel = MethodChannel('ascent/contacts');

  Future<bool> granted() async {
    try {
      return await _channel.invokeMethod<bool>('granted') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Android's own prompt; true when allowed.
  Future<bool> request() async {
    try {
      return await _channel.invokeMethod<bool>('request') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Contacts matching [name] (with family aliases), best first.
  Future<List<PhoneContact>> search(String name, {int limit = 6}) async {
    try {
      final rows = await _channel.invokeListMethod<Map>('search', {
        'words': contactSearchWords(name),
        'limit': limit,
      });
      return [
        for (final r in rows ?? const <Map>[])
          (name: '${r['name']}', phone: '${r['phone']}'),
      ];
    } catch (_) {
      return const [];
    }
  }

  /// The phone's own contact picker (needs no permission).
  Future<PhoneContact?> pick() async {
    try {
      final r = await _channel.invokeMapMethod<String, dynamic>('pick');
      final phone = '${r?['phone'] ?? ''}'.trim();
      if (r == null || phone.isEmpty) return null;
      return (name: '${r['name'] ?? ''}'.trim(), phone: phone);
    } catch (_) {
      return null;
    }
  }

  /// Calls the number ("called"), or opens the dialer with it ("dialer").
  Future<String> call(String phone) async {
    try {
      return await _channel.invokeMethod<String>('call', {'phone': phone}) ??
          'none';
    } catch (_) {
      return 'none';
    }
  }
}

final phoneContactsProvider = Provider<PhoneContacts>(
  (_) => const PhoneContacts(),
);
