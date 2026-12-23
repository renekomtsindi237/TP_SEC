// Tests négatifs du Bloc 1, exécutés contre CryptographyFacade (repli ADR-013).
// Tout autre adaptateur de CryptoFacade doit passer les mêmes tests : remplacer `impl`.

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sentinelle/core/crypto/crypto_facade.dart';
import 'package:sentinelle/core/crypto/cryptography_facade.dart';

final CryptoFacade impl = CryptographyFacade();
Uint8List u(String s) => Uint8List.fromList(utf8.encode(s));
Matcher get rejected => throwsA(isA<CryptoVerificationException>());

Future<({EnvelopeContext ctx, Uint8List key, EncryptedEnvelope env})> sealed({
  int seq = 1,
  Direction dir = Direction.e2r,
  String caseId = 'CASE-1',
  String text = 'bonjour',
}) async {
  final key = Uint8List.fromList(List.generate(32, (i) => i));
  final ctx = EnvelopeContext(version: 1, caseId: caseId, direction: dir, seq: seq);
  final env = await impl.encryptMessage(context: ctx, sessionKey: key, plaintext: u(text));
  return (ctx: ctx, key: key, env: env);
}

EncryptedEnvelope tweak(EncryptedEnvelope e,
    {EnvelopeContext? ctx, Uint8List? nonce, Uint8List? ciphertext}) =>
    EncryptedEnvelope(
        context: ctx ?? e.context, nonce: nonce ?? e.nonce, ciphertext: ciphertext ?? e.ciphertext);

EnvelopeContext ctxWith(EnvelopeContext c,
        {int? version, String? caseId, Direction? direction, int? seq}) =>
    EnvelopeContext(
        version: version ?? c.version,
        caseId: caseId ?? c.caseId,
        direction: direction ?? c.direction,
        seq: seq ?? c.seq);

void main() {
  group('Messages', () {
    test('aller-retour nominal', () async {
      final s = await sealed(text: 'alerte confidentielle');
      final clear = await impl.decryptMessage(envelope: s.env, sessionKey: s.key, expectedSeq: 1);
      expect(utf8.decode(clear), 'alerte confidentielle');
    });

    test('un octet altéré dans le texte chiffré est rejeté', () async {
      final s = await sealed();
      final ct = Uint8List.fromList(s.env.ciphertext)..[0] ^= 1;
      expect(impl.decryptMessage(envelope: tweak(s.env, ciphertext: ct), sessionKey: s.key, expectedSeq: 1), rejected);
    });

    test('un octet altéré dans le tag est rejeté', () async {
      final s = await sealed();
      final ct = Uint8List.fromList(s.env.ciphertext)..[ct0(s.env)] ^= 1;
      expect(impl.decryptMessage(envelope: tweak(s.env, ciphertext: ct), sessionKey: s.key, expectedSeq: 1), rejected);
    });

    test('un nonce altéré est rejeté', () async {
      final s = await sealed();
      final n = Uint8List.fromList(s.env.nonce)..[0] ^= 1;
      expect(impl.decryptMessage(envelope: tweak(s.env, nonce: n), sessionKey: s.key, expectedSeq: 1), rejected);
    });

    for (final c in <String, EnvelopeContext Function(EnvelopeContext)>{
      'dossier': (c) => ctxWith(c, caseId: 'CASE-2'),
      'sens': (c) => ctxWith(c, direction: Direction.r2e),
      'version': (c) => ctxWith(c, version: 2),
    }.entries) {
      test('un contexte (${c.key}) altéré est rejeté', () async {
        final s = await sealed();
        expect(
            impl.decryptMessage(envelope: tweak(s.env, ctx: c.value(s.ctx)), sessionKey: s.key, expectedSeq: 1),
            rejected);
      });
    }

    test('rejeu ou réordonnancement : séquence inattendue', () async {
      final s = await sealed(seq: 1);
      expect(impl.decryptMessage(envelope: s.env, sessionKey: s.key, expectedSeq: 2), rejected);
    });

    test('séquence modifiée dans l\'enveloppe : rejetée par l\'AAD', () async {
      final s = await sealed(seq: 1);
      expect(
          impl.decryptMessage(envelope: tweak(s.env, ctx: ctxWith(s.ctx, seq: 2)), sessionKey: s.key, expectedSeq: 2),
          rejected);
    });

    test('mauvaise clé de session -> rejet', () async {
      final s = await sealed();
      final other = Uint8List.fromList(List.generate(32, (i) => 255 - i));
      expect(impl.decryptMessage(envelope: s.env, sessionKey: other, expectedSeq: 1), rejected);
    });

    test('deux chiffrements du même message donnent des textes différents', () async {
      final a = await sealed();
      final b = await sealed();
      expect(a.env.ciphertext, isNot(equals(b.env.ciphertext)));
    });

    test('remplissage : la taille ne révèle que le palier', () async {
      final short = await sealed(text: 'a');
      final mid = await sealed(text: 'a' * 300);
      final big = await sealed(text: 'a' * 600);
      expect(short.env.ciphertext.length, mid.env.ciphertext.length);
      expect(big.env.ciphertext.length, greaterThan(mid.env.ciphertext.length));
    });

    test('message trop long refusé', () async {
      final key = Uint8List(32);
      final ctx = const EnvelopeContext(version: 1, caseId: 'c', direction: Direction.e2r, seq: 0);
      expect(impl.encryptMessage(context: ctx, sessionKey: key, plaintext: Uint8List(40000)), throwsArgumentError);
    });
  });

  group('Pièces jointes', () {
    final data = Uint8List.fromList(List.generate(200, (i) => i % 251));
    Future<EncryptedAttachment> enc() => impl.encryptAttachment(plainBytes: data, caseId: 'CASE-1', chunkSize: 64);

    test('aller-retour nominal (plusieurs blocs, fichier vide, un seul bloc)', () async {
      final a = await enc();
      expect(await impl.decryptAttachment(cipherBytes: a.cipherBytes, fileKey: a.fileKey, caseId: 'CASE-1'), data);
      final empty = await impl.encryptAttachment(plainBytes: Uint8List(0), caseId: 'c');
      expect(await impl.decryptAttachment(cipherBytes: empty.cipherBytes, fileKey: empty.fileKey, caseId: 'c'), isEmpty);
    });

    List<Uint8List> frames(Uint8List c) {
      final out = <Uint8List>[];
      var pos = 20;
      final v = ByteData.view(c.buffer, c.offsetInBytes, c.length);
      while (pos < c.length) {
        final len = v.getUint32(pos);
        out.add(c.sublist(pos, pos + 4 + len));
        pos += 4 + len;
      }
      return out;
    }

    Uint8List join(Uint8List c, List<Uint8List> fs) =>
        Uint8List.fromList([...c.sublist(0, 20), for (final f in fs) ...f]);

    test('fichier tronqué (dernier bloc retiré) -> rejet', () async {
      final a = await enc();
      final fs = frames(a.cipherBytes);
      expect(fs.length, greaterThan(2));
      expect(impl.decryptAttachment(cipherBytes: join(a.cipherBytes, fs.sublist(0, fs.length - 1)), fileKey: a.fileKey, caseId: 'CASE-1'), rejected);
    });

    test('blocs réordonnés -> rejet', () async {
      final a = await enc();
      final fs = frames(a.cipherBytes);
      final swapped = [fs[1], fs[0], ...fs.sublist(2)];
      expect(impl.decryptAttachment(cipherBytes: join(a.cipherBytes, swapped), fileKey: a.fileKey, caseId: 'CASE-1'), rejected);
    });

    test('un octet altéré dans un bloc -> rejet', () async {
      final a = await enc();
      final c = Uint8List.fromList(a.cipherBytes)..[30] ^= 1;
      expect(impl.decryptAttachment(cipherBytes: c, fileKey: a.fileKey, caseId: 'CASE-1'), rejected);
    });

    test('coupure au milieu d\'un bloc -> rejet', () async {
      final a = await enc();
      final c = a.cipherBytes.sublist(0, a.cipherBytes.length - 5);
      expect(impl.decryptAttachment(cipherBytes: c, fileKey: a.fileKey, caseId: 'CASE-1'), rejected);
    });

    test('mauvaise clé de fichier -> rejet', () async {
      final a = await enc();
      expect(impl.decryptAttachment(cipherBytes: a.cipherBytes, fileKey: Uint8List(32), caseId: 'CASE-1'), rejected);
    });

    test('fichier présenté avec un autre dossier -> rejet', () async {
      final a = await enc();
      expect(impl.decryptAttachment(cipherBytes: a.cipherBytes, fileKey: a.fileKey, caseId: 'CASE-2'), rejected);
    });

    test('entrées dégénérées -> rejet', () async {
      final k = Uint8List(32);
      for (final bad in [Uint8List(0), Uint8List(5), Uint8List(20), Uint8List.fromList([2, ...List.filled(30, 0)])]) {
        expect(impl.decryptAttachment(cipherBytes: bad, fileKey: k, caseId: 'c'), rejected);
      }
    });
  });

  group('Dérivation depuis le reçu', () {
    test('mêmes données de reçu donnent les mêmes dossier, jeton et paire', () async {
      final r = impl.generateReceipt();
      final a = await impl.deriveFromReceipt(r);
      final b = await impl.deriveFromReceipt(Uint8List.fromList(r));
      expect(a.caseId, b.caseId);
      expect(a.lookupToken, b.lookupToken);
      expect(a.caseKeyPair.publicKey, b.caseKeyPair.publicKey);
      expect(RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$').hasMatch(a.caseId), isTrue);
    });

    test('reçus différents -> dossiers différents', () async {
      final a = await impl.deriveFromReceipt(impl.generateReceipt());
      final b = await impl.deriveFromReceipt(impl.generateReceipt());
      expect(a.caseId, isNot(b.caseId));
      expect(a.lookupToken, isNot(b.lookupToken));
    });

    test('le lookup_token est différent de la graine de la paire (séparation des domaines)', () async {
      final a = await impl.deriveFromReceipt(impl.generateReceipt());
      expect(a.lookupToken, isNot(a.caseKeyPair.secretKey));
      expect(a.lookupToken, isNot(a.caseKeyPair.publicKey));
    });

    test('affichage du reçu : 12 mots, aller-retour, tolérance à la casse, aux accents et aux séparateurs', () {
      final r = impl.generateReceipt();
      final shown = impl.receiptToDisplay(r);
      expect(RegExp(r'^( ?\d{1,2}\. [a-z]+ *\n?){12}$').hasMatch(shown), isTrue, reason: shown);
      expect(impl.receiptFromDisplay(shown), r);
      expect(impl.receiptFromDisplay(shown.toUpperCase().replaceAll('\n', ' - ')), r);
      expect(impl.receiptFromDisplay(shown.replaceAll(RegExp(r'\d+\.'), '').replaceAll(RegExp(r'\s+'), '   ')), r);
    });

    test('affichage du reçu : l\'ancien format de 26 caractères reste accepté', () {
      final r = Uint8List.fromList(List.generate(16, (i) => i * 7 + 3));
      // même calcul que l'ancienne représentation (128 bits + 2 bits de remplissage, base32)
      const alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
      var bits = BigInt.zero;
      for (final b in r) {
        bits = (bits << 8) | BigInt.from(b);
      }
      bits = bits << 2;
      final old = [for (var i = 25; i >= 0; i--) alphabet[((bits >> (5 * i)) & BigInt.from(31)).toInt()]].join();
      expect(impl.receiptFromDisplay(old), r);
      expect(impl.receiptFromDisplay(old.toLowerCase()), r);
    });

    test('affichage du reçu : entrées invalides refusées', () {
      for (final bad in ['', 'ABC', 'O' * 26, '1' * 26, 'A' * 27, 'ZZZZ-ZZZZ-ZZZZ-ZZZZ-ZZZZ-ZZZZ-ZZ', 'un deux trois']) {
        expect(() => impl.receiptFromDisplay(bad), throwsFormatException);
      }
    });

    test('clés de session : mêmes des deux côtés, une par sens', () async {
      final referent = await impl.generateReferentKeyPair();
      final student = await impl.deriveFromReceipt(impl.generateReceipt());
      final s = await impl.deriveSessionKeys(
          caseId: student.caseId, ownSecretKey: student.caseKeyPair.secretKey, peerPublicKey: referent.publicKey);
      final r = await impl.deriveSessionKeys(
          caseId: student.caseId, ownSecretKey: referent.secretKey, peerPublicKey: student.caseKeyPair.publicKey);
      expect(s.keyE2r, r.keyE2r);
      expect(s.keyR2e, r.keyR2e);
      expect(s.keyE2r, isNot(s.keyR2e));
      final other = await impl.deriveSessionKeys(
          caseId: 'autre', ownSecretKey: student.caseKeyPair.secretKey, peerPublicKey: referent.publicKey);
      expect(other.keyE2r, isNot(s.keyE2r));
    });

    test('empreinte : stable, groupée, change si 1 bit change', () async {
      final k = Uint8List.fromList(List.generate(32, (i) => i));
      final f = await impl.fingerprint(k);
      expect(RegExp(r'^([0-9A-F]{4} ){7}[0-9A-F]{4}$').hasMatch(f), isTrue);
      expect(await impl.fingerprint(Uint8List.fromList(k)), f);
      final k2 = Uint8List.fromList(k)..[0] ^= 1;
      expect(await impl.fingerprint(k2), isNot(f));
    });

    test('wipe écrase la clé', () {
      final k = Uint8List.fromList([1, 2, 3]);
      impl.wipe(k);
      expect(k, [0, 0, 0]);
    });
  });
}

int ct0(EncryptedEnvelope e) => e.ciphertext.length - 1; // dernier octet = fin du tag
