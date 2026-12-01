import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../providers/settings_provider.dart';

/// Seals and opens small secrets with the phone's Android Keystore.
abstract class SecretBox {
  Future<String> seal(String plain);
  Future<String> open(String sealed);
}

class KeystoreSecretBox implements SecretBox {
  static const _channel = MethodChannel('ascent/secure');

  @override
  Future<String> seal(String plain) async =>
      (await _channel.invokeMethod<String>('seal', {'text': plain}))!;

  @override
  Future<String> open(String sealed) async =>
      (await _channel.invokeMethod<String>('open', {'text': sealed}))!;
}

/// Overridden in tests with a fake.
final secretBoxProvider = Provider<SecretBox>((ref) => KeystoreSecretBox());

const _keyPref = 'buddy_key_sealed_v1';

/// The user's own Anthropic API key. Only the sealed form is stored; the
/// key itself is opened in memory when the buddy needs it.
class BuddyKeyStore {
  BuddyKeyStore(this._prefs, this._box);
  final SharedPreferences _prefs;
  final SecretBox _box;

  bool get hasKey => _prefs.getString(_keyPref) != null;

  Future<void> save(String key) async =>
      _prefs.setString(_keyPref, await _box.seal(key.trim()));

  Future<String?> read() async {
    final sealed = _prefs.getString(_keyPref);
    if (sealed == null) return null;
    try {
      return await _box.open(sealed);
    } catch (_) {
      return null;
    }
  }

  Future<void> clear() => _prefs.remove(_keyPref);
}

final buddyKeyStoreProvider = Provider<BuddyKeyStore>(
  (ref) => BuddyKeyStore(
    ref.watch(sharedPreferencesProvider),
    ref.watch(secretBoxProvider),
  ),
);
