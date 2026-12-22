import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentinelle/core/storage/secure_store.dart';
import 'package:sentinelle/core/util/b64.dart';
import 'package:sentinelle/domain/access_control.dart';

class FastHasher implements CodeHasher {
  @override
  Future<String> hash(String code, Uint8List salt) async => b64e(sha256.convert([...salt, ...utf8.encode(code)]).bytes);
}

void main() {
  late MemorySecureStore store;
  late DateTime clock;
  late AccessControl ac;
  var wiped = 0;

  setUp(() async {
    store = MemorySecureStore();
    clock = DateTime(2026, 12, 23, 9);
    wiped = 0;
    ac = AccessControl(store, hasher: FastHasher(), now: () => clock);
    await ac.setCode('4721');
  });

  Future<AccessOutcome> go(String expr) => ac.attempt(expr, onWipe: () async {
        wiped++;
        await store.clear();
      });

  test('le bon code ouvre ; le code n\'est jamais stocké en clair', () async {
    expect(await go('4721'), AccessOutcome.real);
    expect(store.data.values.any((v) => v.contains('4721')), isFalse);
  });

  test('un calcul ordinaire n\'est jamais pris pour une tentative', () async {
    for (final e in ['2+2', '12×3', '99', '123456789', '', '47.21', '-4721']) {
      expect(await go(e), AccessOutcome.none, reason: e);
    }
    expect(await ac.failures, 0);
  });

  test('mauvais codes : verrouillage progressif 30 s, 5 min, 1 h', () async {
    for (var i = 0; i < 3; i++) {
      expect(await go('1111'), AccessOutcome.none);
    }
    expect(await ac.isLocked, isTrue);
    expect(await go('4721'), AccessOutcome.locked); // même le bon code est refusé pendant le délai
    clock = clock.add(const Duration(seconds: 31));
    expect(await ac.isLocked, isFalse);
    expect(await go('4721'), AccessOutcome.real);
    expect(await ac.failures, 0);
  });

  test('barème des délais', () {
    expect(lockDelay(2), Duration.zero);
    expect(lockDelay(3), const Duration(seconds: 30));
    expect(lockDelay(6), const Duration(minutes: 5));
    expect(lockDelay(9), const Duration(hours: 1));
  });

  test('le verrouillage survit au redémarrage (état persistant)', () async {
    for (var i = 0; i < 3; i++) {
      await go('1111');
    }
    final reopened = AccessControl(store, hasher: FastHasher(), now: () => clock);
    expect(await reopened.isLocked, isTrue);
  });

  test('effacement après N échecs', () async {
    await ac.setWipeAfter(5);
    var last = AccessOutcome.none;
    for (var i = 0; i < 5; i++) {
      clock = clock.add(const Duration(hours: 2));
      last = await go('1111');
    }
    expect(last, AccessOutcome.wiped);
    expect(wiped, 1);
    expect(store.data, isEmpty);
    expect(await ac.isConfigured, isFalse);
  });

  test('code de contrainte : ouvre le leurre sans compter d\'échec', () async {
    await ac.setDuressCode('9999');
    expect(await go('9999'), AccessOutcome.duress);
    expect(await ac.failures, 0);
    expect(await go('4721'), AccessOutcome.real);
    await ac.setDuressCode(null);
    expect(await go('9999'), AccessOutcome.none);
  });

  test('le code de contrainte doit différer du code secret ; les codes invalides sont refusés', () async {
    expect(ac.setDuressCode('4721'), throwsArgumentError);
    expect(ac.setCode('12'), throwsArgumentError);
    expect(ac.setCode('abcd'), throwsArgumentError);
    expect(ac.setCode('123456789'), throwsArgumentError);
  });

  test('sans configuration : aucune ouverture', () async {
    final fresh = AccessControl(MemorySecureStore(), hasher: FastHasher());
    expect(await fresh.attempt('4721', onWipe: () async {}), AccessOutcome.none);
  });

  test('Argon2id réel : bon code accepté, mauvais refusé, sel aléatoire', () async {
    final s1 = MemorySecureStore();
    final real = AccessControl(s1, hasher: Argon2CodeHasher(memoryKib: 1024, iterations: 1));
    await real.setCode('5555');
    expect(await real.attempt('5555', onWipe: () async {}), AccessOutcome.real);
    expect(await real.attempt('5556', onWipe: () async {}), AccessOutcome.none);
    final s2 = MemorySecureStore();
    await AccessControl(s2, hasher: Argon2CodeHasher(memoryKib: 1024, iterations: 1)).setCode('5555');
    expect(s1.data[AccessControl.kHash], isNot(s2.data[AccessControl.kHash]));
  });
}
