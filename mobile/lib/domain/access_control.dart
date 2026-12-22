// Accès au coffre par code secret saisi sur la calculatrice (docs/06 §3).
// Principes : le code n'est jamais stocké en clair (Argon2id + sel) ; verrouillage progressif
// persistant ; effacement après N échecs ; code de contrainte qui ouvre un coffre leurre ;
// aucun message d'erreur : un mauvais code reste un simple calcul.

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

import '../core/storage/secure_store.dart';
import '../core/util/b64.dart';

enum AccessOutcome { real, duress, none, locked, wiped }

abstract class CodeHasher {
  Future<String> hash(String code, Uint8List salt);
}

class Argon2CodeHasher implements CodeHasher {
  Argon2CodeHasher({this.memoryKib = 8192, this.iterations = 3});
  final int memoryKib;
  final int iterations;

  @override
  Future<String> hash(String code, Uint8List salt) async {
    final algo = Argon2id(parallelism: 1, memory: memoryKib, iterations: iterations, hashLength: 32);
    final key = await algo.deriveKeyFromPassword(password: code, nonce: salt);
    return b64e(await key.extractBytes());
  }
}

bool looksLikeCode(String expression) => RegExp(r'^\d{4,8}$').hasMatch(expression);

Duration lockDelay(int failures) {
  if (failures < 3) return Duration.zero;
  if (failures < 6) return const Duration(seconds: 30);
  if (failures < 9) return const Duration(minutes: 5);
  return const Duration(hours: 1);
}

class AccessControl {
  AccessControl(this._store, {CodeHasher? hasher, DateTime Function()? now, Random? random})
      : _hasher = hasher ?? Argon2CodeHasher(),
        _now = now ?? DateTime.now,
        _random = random ?? Random.secure();

  final SecureStore _store;
  final CodeHasher _hasher;
  final DateTime Function() _now;
  final Random _random;

  static const kSalt = 'access.salt';
  static const kHash = 'access.hash';
  static const kDuress = 'access.duress';
  static const kFailures = 'access.failures';
  static const kLockedUntil = 'access.locked_until';
  static const kWipeAfter = 'access.wipe_after';
  static const defaultWipeAfter = 10;

  Future<bool> get isConfigured async => await _store.read(kHash) != null;

  Future<int> get failures async => int.tryParse(await _store.read(kFailures) ?? '') ?? 0;
  Future<int> get wipeAfter async => int.tryParse(await _store.read(kWipeAfter) ?? '') ?? defaultWipeAfter;

  Future<void> setWipeAfter(int n) async => _store.write(kWipeAfter, '${n.clamp(3, 30)}');

  Uint8List _salt() => Uint8List.fromList(List.generate(16, (_) => _random.nextInt(256)));

  static bool validCode(String code) => RegExp(r'^\d{4,8}$').hasMatch(code);

  Future<void> setCode(String code) async {
    if (!validCode(code)) throw ArgumentError('Le code doit contenir de 4 à 8 chiffres.');
    final salt = _salt();
    await _store.write(kSalt, b64e(salt));
    await _store.write(kHash, await _hasher.hash(code, salt));
    await _store.write(kFailures, '0');
    await _store.delete(kLockedUntil);
  }

  /// Code de contrainte : doit différer du vrai code.
  Future<void> setDuressCode(String? code) async {
    if (code == null) {
      await _store.delete(kDuress);
      return;
    }
    if (!validCode(code)) throw ArgumentError('Le code doit contenir de 4 à 8 chiffres.');
    if (await _matches(code, kHash)) throw ArgumentError('Le code de contrainte doit être différent.');
    await _store.write(kDuress, await _hasher.hash(code, b64d((await _store.read(kSalt))!)));
  }

  Future<bool> get hasDuressCode async => await _store.read(kDuress) != null;

  Future<bool> _matches(String code, String hashKey) async {
    final stored = await _store.read(hashKey);
    final salt = await _store.read(kSalt);
    if (stored == null || salt == null) return false;
    final candidate = await _hasher.hash(code, b64d(salt));
    return _constantTimeEquals(utf8.encode(candidate), utf8.encode(stored));
  }

  static bool _constantTimeEquals(List<int> a, List<int> b) {
    var diff = a.length ^ b.length;
    for (var i = 0; i < min(a.length, b.length); i++) {
      diff |= a[i] ^ b[i];
    }
    return diff == 0;
  }

  Future<bool> get isLocked async {
    final raw = await _store.read(kLockedUntil);
    if (raw == null) return false;
    return DateTime.fromMillisecondsSinceEpoch(int.parse(raw)).isAfter(_now());
  }

  /// Évalue une saisie suivie de « = ». `onWipe` est appelé quand le seuil d'échecs est atteint.
  Future<AccessOutcome> attempt(String expression, {required Future<void> Function() onWipe}) async {
    if (!looksLikeCode(expression) || !await isConfigured) return AccessOutcome.none;
    if (await isLocked) return AccessOutcome.locked;
    if (await _matches(expression, kHash)) {
      await _store.write(kFailures, '0');
      return AccessOutcome.real;
    }
    if (await _matches(expression, kDuress)) return AccessOutcome.duress;
    final n = await failures + 1;
    await _store.write(kFailures, '$n');
    final delay = lockDelay(n);
    if (delay > Duration.zero) {
      await _store.write(kLockedUntil, '${_now().add(delay).millisecondsSinceEpoch}');
    }
    if (n >= await wipeAfter) {
      await onWipe();
      return AccessOutcome.wiped;
    }
    return AccessOutcome.none;
  }
}
