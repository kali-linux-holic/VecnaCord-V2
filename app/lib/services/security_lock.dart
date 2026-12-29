import 'dart:convert';
import 'dart:math';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Manages an optional salted device PIN lock stored in platform secure storage
/// (Android Keystore / Windows DPAPI) to prevent unauthorized access to saved
/// Discord sessions and tokens.
class SecurityLockStore {
  static const _hashKey = 'vecnacord_pin_hash_v1';
  static const _saltKey = 'vecnacord_pin_salt_v1';

  final FlutterSecureStorage _storage = const FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );

  Future<bool> hasPin() async {
    try {
      final h = await _storage.read(key: _hashKey);
      return h != null && h.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  Future<void> setPin(String pin) async {
    final rng = Random.secure();
    final saltBytes = List<int>.generate(16, (_) => rng.nextInt(256));
    final salt = base64UrlEncode(saltBytes);
    final hash = _deriveHash(pin.trim(), salt);
    await _storage.write(key: _saltKey, value: salt);
    await _storage.write(key: _hashKey, value: hash);
  }

  Future<bool> verifyPin(String pin) async {
    final salt = await _storage.read(key: _saltKey);
    final expected = await _storage.read(key: _hashKey);
    if (salt == null || expected == null || expected.isEmpty) return false;
    final actual = _deriveHash(pin.trim(), salt);
    return _constantTimeEquals(actual, expected);
  }

  Future<void> clearPin() async {
    await _storage.delete(key: _hashKey);
    await _storage.delete(key: _saltKey);
  }

  String _deriveHash(String pin, String salt) {
    final input = utf8.encode('$salt:$pin:vecnacord_v2');
    final state = List<int>.filled(32, 0);
    for (var i = 0; i < input.length; i++) {
      state[i % 32] ^= input[i];
    }
    for (var round = 0; round < 8192; round++) {
      var acc = (round * 31 + 17) & 0xFF;
      for (var i = 0; i < 32; i++) {
        acc = (acc * 33 + state[i] + i) & 0xFF;
        state[i] = ((state[i] << 3) | (state[i] >> 5)) & 0xFF;
        state[i] ^= acc;
      }
    }
    return base64UrlEncode(state);
  }

  bool _constantTimeEquals(String a, String b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }
}
