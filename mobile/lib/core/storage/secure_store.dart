import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Stockage clé-valeur protégé (Android Keystore). Rien d'autre n'est écrit sur le disque.
abstract class SecureStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);

  /// Crypto-effacement : supprime toutes les valeurs.
  Future<void> clear();
}

class KeystoreSecureStore implements SecureStore {
  KeystoreSecureStore()
      : _s = const FlutterSecureStorage(
          aOptions: AndroidOptions(resetOnError: true),
        );
  final FlutterSecureStorage _s;

  @override
  Future<String?> read(String key) => _s.read(key: key);
  @override
  Future<void> write(String key, String value) => _s.write(key: key, value: value);
  @override
  Future<void> delete(String key) => _s.delete(key: key);
  @override
  Future<void> clear() => _s.deleteAll();
}

class MemorySecureStore implements SecureStore {
  final Map<String, String> data = {};
  @override
  Future<String?> read(String key) async => data[key];
  @override
  Future<void> write(String key, String value) async => data[key] = value;
  @override
  Future<void> delete(String key) async => data.remove(key);
  @override
  Future<void> clear() async => data.clear();
}
