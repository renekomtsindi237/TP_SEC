// Interopérabilité Dart (application) <-> Python (console du référent, libsodium).
//
// Génération (après un changement de format) :
//   flutter test test/vectors --dart-define=VECTORS_OUT=../backend/tests/vectors/dart_vectors.json
//   (cd ../backend && python tools/gen_python_vectors.py)
// Vérification : le test « Dart ouvre ce que Python a chiffré » lit python_vectors.json.
// Côté Python, backend/tests/test_interop_dart.py lit dart_vectors.json.

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sentinelle/core/crypto/crypto_facade.dart';
import 'package:sentinelle/core/crypto/cryptography_facade.dart';
import 'package:sentinelle/core/util/b64.dart';

const out = String.fromEnvironment('VECTORS_OUT');
final facade = CryptographyFacade();
final receipt = Uint8List.fromList(List.generate(16, (i) => 0x30 + i));
final referentSecret = Uint8List.fromList(List.generate(32, (i) => 0x80 + i));

String hex(List<int> b) => b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
Uint8List unhex(String h) => Uint8List.fromList([for (var i = 0; i < h.length; i += 2) int.parse(h.substring(i, i + 2), radix: 16)]);

void main() {
  test('génération des vecteurs Dart', () async {
    final material = await facade.deriveFromReceipt(receipt);
    final referent = await facade.keyPairFromSecret(referentSecret);
    final keys = await facade.deriveSessionKeys(
        caseId: material.caseId, ownSecretKey: material.caseKeyPair.secretKey, peerPublicKey: referent.publicKey);
    const plain = '{"v":1,"t":"text","body":"Bonjour éàü ☂"}';
    final env = await facade.encryptMessage(
        context: EnvelopeContext(version: 1, caseId: material.caseId, direction: Direction.e2r, seq: 0),
        sessionKey: keys.keyE2r,
        plaintext: Uint8List.fromList(utf8.encode(plain)));
    final data = Uint8List.fromList(List.generate(200, (i) => (i * 7) % 256));
    final att = await facade.encryptAttachment(plainBytes: data, caseId: material.caseId, chunkSize: 64);
    File(out).writeAsStringSync(const JsonEncoder.withIndent(' ').convert({
      'receipt_hex': hex(receipt),
      'referent_secret_hex': hex(referentSecret),
      'referent_public_hex': hex(referent.publicKey),
      'case_id': material.caseId,
      'client_public_hex': hex(material.caseKeyPair.publicKey),
      'key_e2r_hex': hex(keys.keyE2r),
      'key_r2e_hex': hex(keys.keyR2e),
      'fingerprint': await facade.fingerprint(referent.publicKey),
      'message': {
        'version': 1, 'direction': 'e2r', 'seq': 0, 'nonce': b64e(env.nonce), 'ciphertext': b64e(env.ciphertext),
        'plaintext': plain,
      },
      'attachment': {'file_key_hex': hex(att.fileKey), 'blob_b64': b64e(att.cipherBytes), 'plain_hex': hex(data)},
    }));
  }, skip: out.isEmpty ? 'VECTORS_OUT non fourni' : false);

  test('Dart ouvre ce que Python (libsodium) a chiffré', () async {
    final f = File('../backend/tests/vectors/python_vectors.json');
    if (!f.existsSync()) {
      markTestSkipped('python_vectors.json absent');
      return;
    }
    final v = jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
    final material = await facade.deriveFromReceipt(unhex(v['receipt_hex'] as String));
    expect(material.caseId, v['case_id']);
    final referent = await facade.keyPairFromSecret(unhex(v['referent_secret_hex'] as String));
    expect(hex(referent.publicKey), v['referent_public_hex']);
    final keys = await facade.deriveSessionKeys(
        caseId: material.caseId, ownSecretKey: material.caseKeyPair.secretKey, peerPublicKey: referent.publicKey);
    final m = v['reply'] as Map<String, dynamic>;
    final clear = await facade.decryptMessage(
      envelope: EncryptedEnvelope(
          context: EnvelopeContext(version: 1, caseId: material.caseId, direction: Direction.r2e, seq: m['seq'] as int),
          nonce: b64d(m['nonce'] as String),
          ciphertext: b64d(m['ciphertext'] as String)),
      sessionKey: keys.keyR2e,
      expectedSeq: m['seq'] as int,
    );
    expect(utf8.decode(clear), m['plaintext']);
    final a = v['attachment'] as Map<String, dynamic>;
    final file = await facade.decryptAttachment(
        cipherBytes: b64d(a['blob_b64'] as String), fileKey: unhex(a['file_key_hex'] as String), caseId: material.caseId);
    expect(hex(file), a['plain_hex']);
  });
}
