import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sentinelle/core/crypto/cryptography_facade.dart';
import 'package:sentinelle/core/net/api.dart';
import 'package:sentinelle/core/payload.dart';
import 'package:sentinelle/core/storage/secure_store.dart';
import 'package:sentinelle/core/util/b64.dart';
import 'package:sentinelle/domain/conversation_service.dart';
import 'package:sentinelle/domain/eraser.dart';

import '../support/fake_server.dart';

Uint8List bytes(String s) => Uint8List.fromList(utf8.encode(s));

Future<(FakeServer, MemorySecureStore, CaseService)> setup() async {
  final server = await FakeServer.create();
  final store = MemorySecureStore();
  final svc = CaseService(
    api: server,
    crypto: CryptographyFacade(),
    store: store,
    powSolver: (c, b) async => 7,
  );
  return (server, store, svc);
}

void main() {
  test('création d\'un signalement : chiffré de bout en bout, reçu rendu', () async {
    final (server, store, svc) = await setup();
    final check = await svc.prepare(' abcdefghjk ');
    expect(check.fingerprint, matches(RegExp(r'^([0-9A-F]{4} ){7}[0-9A-F]{4}$')));
    final receipt = await svc.submit(check, 'Il me harcèle depuis lundi', const []);
    expect(RegExp(r'\d{1,2}\. ([a-z]+)').allMatches(receipt).length, 12); // 12 mots numérotés
    expect(await svc.hasCase, isTrue);

    final caseId = server.cases.keys.single;
    final env = server.cases[caseId]!.envelopes.single;
    // le serveur ne reçoit jamais le clair
    expect(env.ciphertext.contains('harc'), isFalse);
    expect(jsonEncode(env.toJson()).contains('Il me'), isFalse);
    // le référent, lui, lit
    final p = await server.referentRead(caseId, 0) as TextPayload;
    expect(p.body, 'Il me harcèle depuis lundi');
    // rien de lisible sur l'appareil, hors reçu et clé du référent
    expect(store.data.keys.toSet(), {CaseService.kReceipt, CaseService.kReferentPub});
    expect(store.data.values.any((v) => v.contains('harc')), isFalse);
  });

  test('échange de messages et ordre des séquences', () async {
    final (server, _, svc) = await setup();
    await svc.submit(await svc.prepare('ABCDEFGHJK'), 'Premier', const []);
    final id = server.cases.keys.single;
    await server.referentReply(id, const TextPayload('Nous vous écoutons'));
    await svc.sendText('Merci');
    final conv = await svc.refresh();
    expect(conv.messages.map((m) => m.seq), [0, 1, 2]);
    expect(conv.messages.map((m) => m.fromStudent), [true, false, true]);
    expect((conv.messages[1].payload as TextPayload).body, 'Nous vous écoutons');
    expect((conv.messages[2].payload as TextPayload).body, 'Merci');
    expect((await server.referentRead(id, 2) as TextPayload).body, 'Merci');
  });

  test('envoi avec numéro de séquence déjà pris : resynchronisation puis succès', () async {
    final (server, _, svc) = await setup();
    await svc.submit(await svc.prepare('ABCDEFGHJK'), 'Premier', const []);
    server.failNextPostWithConflict = 1;
    await svc.sendText('Second');
    final conv = await svc.refresh();
    expect(conv.messages.length, greaterThanOrEqualTo(3));
  });

  test('pièce jointe : chiffrée avant envoi, ouvrable par l\'élève', () async {
    final (server, _, svc) = await setup();
    final photo = Uint8List.fromList(List.generate(150000, (i) => i % 256));
    await svc.submit(await svc.prepare('ABCDEFGHJK'), 'Voir la photo', [Attachment(bytes: photo, mime: 'image/jpeg', name: 'p.jpg')]);
    final id = server.cases.keys.single;
    final stored = server.cases[id]!.blobs.values.single;
    expect(stored, isNot(equals(photo)));
    expect(stored.length, greaterThan(photo.length)); // blocs + étiquettes d'authentification
    final conv = await svc.refresh();
    final file = conv.messages.last.payload as FilePayload;
    expect(file.mime, 'image/jpeg');
    expect(file.size, photo.length);
    expect(await svc.openFile(file), photo);
  });

  test('pièce jointe altérée sur le serveur : refusée', () async {
    final (server, _, svc) = await setup();
    await svc.submit(await svc.prepare('ABCDEFGHJK'), 'x', [Attachment(bytes: bytes('contenu'), mime: 'audio/mp4')]);
    final id = server.cases.keys.single;
    final blobId = server.cases[id]!.blobs.keys.single;
    server.cases[id]!.blobs[blobId]![25] ^= 1;
    final file = (await svc.refresh()).messages.last.payload as FilePayload;
    expect(svc.openFile(file), throwsA(anything));
  });

  test('message altéré par le serveur : signalé illisible, jamais affiché', () async {
    final (server, _, svc) = await setup();
    await svc.submit(await svc.prepare('ABCDEFGHJK'), 'Premier', const []);
    final id = server.cases.keys.single;
    await server.referentReply(id, const TextPayload('Réponse'));
    final e = server.cases[id]!.envelopes[1];
    final raw = base64Url.decode(e.ciphertext + '=' * ((4 - e.ciphertext.length % 4) % 4));
    raw[3] ^= 1;
    server.cases[id]!.envelopes[1] = EnvelopeDto(
        version: 1, direction: 'r2e', seq: 1, nonce: e.nonce, ciphertext: base64Url.encode(raw).replaceAll('=', ''));
    final conv = await svc.refresh();
    expect(conv.messages[0].unreadable, isFalse);
    expect(conv.messages[1].unreadable, isTrue);
  });

  test('message déplacé (séquence non continue) : illisible', () async {
    final (server, _, svc) = await setup();
    await svc.submit(await svc.prepare('ABCDEFGHJK'), 'Premier', const []);
    final id = server.cases.keys.single;
    await server.referentReply(id, const TextPayload('A'));
    await server.referentReply(id, const TextPayload('B'));
    final list = server.cases[id]!.envelopes;
    list.removeAt(1); // le serveur supprime un message
    final conv = await svc.refresh();
    expect(conv.messages.last.unreadable, isTrue);
  });

  test('récupération sur un autre appareil avec le seul reçu', () async {
    final (server, _, svc) = await setup();
    final receipt = await svc.submit(await svc.prepare('ABCDEFGHJK'), 'Premier', const []);
    await server.referentReply(server.cases.keys.single, const TextPayload('Bonjour'));

    final other = CaseService(api: server, crypto: CryptographyFacade(), store: MemorySecureStore());
    expect(await other.hasCase, isFalse);
    await other.restore(receipt.toLowerCase(), 'abcdefghjk');
    final conv = await other.refresh();
    expect(conv.messages.length, 2);
    expect((conv.messages.first.payload as TextPayload).body, 'Premier');
  });

  test('rotation des clés du référent : un dossier garde la clé de son époque, même à la récupération', () async {
    final (server, store, svc) = await setup();
    final receipt = await svc.submit(await svc.prepare('ABCDEFGHJK'), 'Avant la rotation', const []);
    final oldCase = server.cases.keys.single;
    final oldPub = b64e(server.referent.publicKey);
    await server.rotateReferent();
    expect(b64e(server.referent.publicKey), isNot(oldPub));
    // le dossier existant continue d'échanger avec l'ancienne clé
    await server.referentReply(oldCase, const TextPayload('Réponse sous l\'ancienne clé'));
    await svc.sendText('Toujours là');
    expect(server.cases[oldCase]!.referentPub, equals(b64d(oldPub)));
    // restauration sur un autre appareil après rotation : la clé du DOSSIER est reprise, pas la clé courante
    final other = CaseService(api: server, crypto: CryptographyFacade(), store: MemorySecureStore());
    await other.restore(receipt, 'ABCDEFGHJK');
    final conv = await other.refresh();
    expect(conv.messages.length, 3);
    expect((conv.messages[1].payload as TextPayload).body, 'Réponse sous l\'ancienne clé');
    // un nouveau dossier, lui, est lié à la nouvelle clé
    final other2 = CaseService(api: server, crypto: CryptographyFacade(), store: MemorySecureStore(), powSolver: (c, b) async => 7);
    await other2.submit(await other2.prepare('ABCDEFGHJK'), 'Après la rotation', const []);
    final newCase = server.cases.keys.firstWhere((k) => k != oldCase);
    expect(server.cases[newCase]!.referentPub, equals(server.referent.publicKey));
    expect(((await server.referentRead(newCase, 0)) as TextPayload).body, 'Après la rotation');
    expect(store.data[CaseService.kReferentPub], oldPub);
  });

  test('récupération : reçu faux ou dossier absent', () async {
    final (server, _, svc) = await setup();
    final other = CaseService(api: server, crypto: CryptographyFacade(), store: MemorySecureStore());
    expect(other.restore('pas un reçu', 'ABCDEFGHJK'), throwsFormatException);
    expect(other.restore('AAAA-AAAA-AAAA-AAAA-AAAA-AAAA-AA', 'ABCDEFGHJK'), throwsA(isA<CaseGoneException>()));
    expect(other.restore('AAAA-AAAA-AAAA-AAAA-AAAA-AAAA-AA', 'MAUVAISCOD'), throwsA(isA<ApiException>()));
    expect(await other.hasCase, isFalse);
  });

  test('code d\'établissement inconnu : aucune écriture locale', () async {
    final (_, store, svc) = await setup();
    expect(svc.prepare('INCONNU123'), throwsA(isA<ApiException>()));
    expect(store.data, isEmpty);
  });

  test('hors ligne : exception neutre, rien d\'enregistré', () async {
    final (server, store, svc) = await setup();
    final check = await svc.prepare('ABCDEFGHJK');
    server.offline = true;
    expect(svc.submit(check, 'x', const []), throwsA(isA<OfflineException>()));
    expect(store.data, isEmpty);
  });

  test('validations : message vide, trop long, fichier vide ou trop gros', () async {
    final (_, _, svc) = await setup();
    final check = await svc.prepare('ABCDEFGHJK');
    expect(svc.submit(check, '   ', const []), throwsArgumentError);
    expect(svc.submit(check, 'a' * 40000, const []), throwsArgumentError);
    expect(svc.submit(check, 'ok', [Attachment(bytes: Uint8List(0), mime: 'image/png')]), throwsArgumentError);
    expect(svc.submit(check, 'ok', [Attachment(bytes: Uint8List(maxAttachmentBytes + 1), mime: 'image/png')]), throwsArgumentError);
  });

  test('dossier retiré côté serveur : CaseGoneException', () async {
    final (server, _, svc) = await setup();
    await svc.submit(await svc.prepare('ABCDEFGHJK'), 'x', const []);
    server.cases.clear();
    expect(svc.refresh(), throwsA(isA<CaseGoneException>()));
  });

  test('effacement : serveur d\'abord, puis clés et reçu locaux', () async {
    final (server, store, svc) = await setup();
    await svc.submit(await svc.prepare('ABCDEFGHJK'), 'x', const []);
    await Eraser(store, svc).eraseAll(removeRemote: true);
    expect(server.cases, isEmpty);
    expect(store.data, isEmpty);
    expect(await svc.hasCase, isFalse);
  });

  test('effacement hors ligne : l\'effacement local a quand même lieu', () async {
    final (server, store, svc) = await setup();
    await svc.submit(await svc.prepare('ABCDEFGHJK'), 'x', const []);
    server.offline = true;
    await Eraser(store, svc).eraseAll(removeRemote: true);
    expect(store.data, isEmpty);
    expect(server.cases, isNotEmpty);
  });

  test('coffre leurre : vide, aucune écriture', () async {
    final d = DecoyConversationService();
    expect(await d.hasCase, isFalse);
    expect((await d.refresh()).messages, isEmpty);
    expect(d.sendText('x'), throwsA(isA<OfflineException>()));
  });

  test('contenu clair : format de charge utile', () {
    final t = Payload.decode(const TextPayload('é').encode());
    expect((t as TextPayload).body, 'é');
    final f = Payload.decode(const FilePayload(blobId: 'b', key: 'k', mime: 'video/mp4', size: 3, name: 'n').encode());
    expect((f as FilePayload).isVideo, isTrue);
    for (final bad in ['{}', '{"v":2,"t":"text","body":"x"}', '{"v":1,"t":"zzz"}', 'pas du json', '[]']) {
      expect(() => Payload.decode(bytes(bad)), throwsFormatException);
    }
  });
}
