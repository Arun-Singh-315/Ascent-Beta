import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:encrypt/encrypt.dart' as enc;
import 'package:shared_preferences/shared_preferences.dart';

import '../buddy/buddy_key.dart' show SecretBox;

/// Seals message text before it is stored, and opens it to re-parse.
abstract class FinCipher {
  String seal(String plain);
  String open(String stored);
}

/// No encryption (tests).
class PlainFinCipher implements FinCipher {
  const PlainFinCipher();
  @override
  String seal(String plain) => plain;
  @override
  String open(String stored) => stored;
}

/// AES-256-GCM with a random 96-bit nonce per message. Stored as
/// `g1:nonce:ciphertext` (base64); anything without the prefix is read as
/// plain text (rows written before encryption).
class AesFinCipher implements FinCipher {
  AesFinCipher(Uint8List key)
    : _enc = enc.Encrypter(enc.AES(enc.Key(key), mode: enc.AESMode.gcm));
  final enc.Encrypter _enc;
  static final _rnd = Random.secure();

  @override
  String seal(String plain) {
    final iv = enc.IV(
      Uint8List.fromList(List.generate(12, (_) => _rnd.nextInt(256))),
    );
    return 'g1:${iv.base64}:${_enc.encrypt(plain, iv: iv).base64}';
  }

  @override
  String open(String stored) {
    if (!stored.startsWith('g1:')) return stored;
    final parts = stored.split(':');
    return _enc.decrypt64(parts[2], iv: enc.IV.fromBase64(parts[1]));
  }
}

const _keyPref = 'fin_text_key_sealed_v1';

/// The data key for message text: made once, kept only sealed by the
/// phone's Keystore, opened into memory when the engine starts.
Future<FinCipher> loadFinCipher(SharedPreferences prefs, SecretBox box) async {
  final sealed = prefs.getString(_keyPref);
  if (sealed != null) {
    return AesFinCipher(base64Decode(await box.open(sealed)));
  }
  final rnd = Random.secure();
  final key = Uint8List.fromList(List.generate(32, (_) => rnd.nextInt(256)));
  await prefs.setString(_keyPref, await box.seal(base64Encode(key)));
  return AesFinCipher(key);
}
