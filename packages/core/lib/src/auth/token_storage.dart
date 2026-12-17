import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Persists the JWT in the platform keychain / keystore.
class TokenStorage {
  TokenStorage({FlutterSecureStorage? storage, this.key = 'tazu.jwt'})
    : _storage = storage ?? const FlutterSecureStorage();

  /// Keeps the token in memory only (tests).
  TokenStorage.memory({this.key = 'tazu.jwt'}) : _storage = null;

  final FlutterSecureStorage? _storage;
  final String key;
  String? _cached;

  Future<String?> read() async => _cached ??= await _storage?.read(key: key);

  Future<void> write(String token) async {
    _cached = token;
    await _storage?.write(key: key, value: token);
  }

  Future<void> clear() async {
    _cached = null;
    await _storage?.delete(key: key);
  }
}
