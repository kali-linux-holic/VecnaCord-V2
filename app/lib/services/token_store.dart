import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Stores the Discord user token on-device using the platform secure store.
///
/// Android: Android Keystore backed encryption.
/// Windows: DPAPI-encrypted file in the app support directory.
class TokenStore {
  static const String _key = 'vecnacord_discord_token';

  final FlutterSecureStorage _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
    wOptions: WindowsOptions(),
  );

  Future<String?> read() => _storage.read(key: _key);

  Future<void> write(String token) => _storage.write(key: _key, value: token);

  Future<void> clear() => _storage.delete(key: _key);
}
