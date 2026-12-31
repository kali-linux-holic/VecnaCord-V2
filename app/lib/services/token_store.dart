import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Stores optional legacy Discord token & Zero-Token browser session state
/// on-device using encrypted platform storage.
///
/// Android: Android Keystore backed encryption.
/// Windows: DPAPI-encrypted file in the app support directory.
class TokenStore {
  static const String _key = 'vecnacord_discord_token';
  static const String _explicitKey = 'vecnacord_explicit_token_v1';
  static const String _webSessionKey = 'vecnacord_web_session_v1';
  static const String _migratedKey = 'vecnacord_ztoken_migrated_v220';

  final FlutterSecureStorage _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
    wOptions: WindowsOptions(),
  );

  /// Migrates pre-v2.2.0 auto-captured tokens once so Gmail/Passkey users
  /// switch cleanly to Zero-Token Native Browser Session mode without stale
  /// 401 tokens forcing legacy token scripts.
  Future<void> migrateZeroTokenIfNeeded() async {
    final migrated = await _storage.read(key: _migratedKey);
    if (migrated == '1') return;
    final explicit = await _storage.read(key: _explicitKey);
    if (explicit != '1') {
      await _storage.delete(key: _key);
    }
    await _storage.write(key: _migratedKey, value: '1');
  }

  Future<String?> read() => _storage.read(key: _key);

  Future<void> write(String token, {bool explicit = false}) async {
    await _storage.write(key: _key, value: token);
    if (explicit) {
      await _storage.write(key: _explicitKey, value: '1');
    }
  }

  Future<bool> readWebSessionActive() async =>
      (await _storage.read(key: _webSessionKey)) == '1';

  Future<void> setWebSessionActive(bool active) async {
    if (active) {
      await _storage.write(key: _webSessionKey, value: '1');
    } else {
      await _storage.delete(key: _webSessionKey);
    }
  }

  Future<void> clear() async {
    await _storage.delete(key: _key);
    await _storage.delete(key: _explicitKey);
    await _storage.delete(key: _webSessionKey);
  }
}
