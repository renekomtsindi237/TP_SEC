// Essai de bout en bout contre le VRAI serveur FastAPI (Bloc 3). Ignoré sans variables d'environnement.
//
//   cd backend && python tools/seed_demo.py > seed.json      (avec les variables SENTINELLE_*)
//   uvicorn app.main:create_app --factory --port 8765 &
//   cd ../mobile && flutter test test/live \
//     --dart-define=LIVE_API=http://127.0.0.1:8765 --dart-define-from-file=../backend/seed.json
//
// Le test joue l'élève (CaseService) ET le référent (API référent + même module de chiffrement).

import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:sentinelle/core/crypto/crypto_facade.dart';
import 'package:sentinelle/core/crypto/cryptography_facade.dart';
import 'package:sentinelle/core/net/api.dart';
import 'package:sentinelle/core/payload.dart';
import 'package:sentinelle/core/storage/secure_store.dart';
import 'package:sentinelle/core/util/b64.dart';
import 'package:sentinelle/domain/conversation_service.dart';

const api = String.fromEnvironment('LIVE_API');
const joinCode = String.fromEnvironment('join_code');
const email = String.fromEnvironment('referent_email');
const password = String.fromEnvironment('referent_password');
const totpSecret = String.fromEnvironment('referent_totp_secret');
const referentSecret = String.fromEnvironment('referent_secret_key');

String totp(String base32, DateTime now) {
  const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';
  var bits = 0, value = 0;
  final key = <int>[];
  for (final c in base32.toUpperCase().split('')) {
    value = (value << 5) | alphabet.indexOf(c);
    bits += 5;
    if (bits >= 8) {
      key.add((value >> (bits - 8)) & 255);
      bits -= 8;
    }
  }
  final counter = now.millisecondsSinceEpoch ~/ 1000 ~/ 30;
  final msg = ByteData(8)..setUint64(0, counter);
  final h = Hmac(sha1, key).convert(msg.buffer.asUint8List()).bytes;
  final o = h.last & 0xf;
  final n = ((h[o] & 0x7f) << 24) | (h[o + 1] << 16) | (h[o + 2] << 8) | h[o + 3];
  return (n % 1000000).toString().padLeft(6, '0');
}

void main() {
  final enabled = api.isNotEmpty && joinCode.isNotEmpty;

  test('élève et référent de bout en bout sur le vrai serveur', () async {
    final crypto = CryptographyFacade();
    final student = CaseService(api: HttpSentinelleApi(api), crypto: crypto, store: MemorySecureStore());

    // 1. L'élève crée un signalement avec une pièce jointe
    final check = await student.prepare(joinCode);
    expect(check.fingerprint, isNotEmpty);
    final photo = Uint8List.fromList(List.generate(70000, (i) => i % 251));
    final receipt = await student.submit(
        check, 'Message chiffré de test', [Attachment(bytes: photo, mime: 'image/jpeg', name: 'preuve.jpg')]);
    expect(receipt, matches(RegExp(r'^([A-Z2-9]{4}-){6}[A-Z2-9]{2}$')));

    // 2. Le référent se connecte (mot de passe + TOTP) et lit
    final h = http.Client();
    Future<Map<String, dynamic>> post(String path, Map body, {String? token}) async {
      final r = await h.post(Uri.parse('$api$path'),
          headers: {'Content-Type': 'application/json', if (token != null) 'Authorization': 'Bearer $token'},
          body: jsonEncode(body));
      expect(r.statusCode, lessThan(300), reason: '$path ${r.body}');
      return r.body.isEmpty ? {} : jsonDecode(r.body) as Map<String, dynamic>;
    }

    Future<dynamic> get(String path, String token) async {
      final r = await h.get(Uri.parse('$api$path'), headers: {'Authorization': 'Bearer $token'});
      expect(r.statusCode, 200, reason: '$path ${r.body}');
      return path.contains('attachments') ? r.bodyBytes : jsonDecode(r.body);
    }

    final login = await post('/v1/referent/auth/login', {'email': email, 'password': password});
    final tokens = await post('/v1/referent/auth/mfa',
        {'mfa_token': login['mfa_token'], 'code': totp(totpSecret, DateTime.now().toUtc())});
    final access = tokens['access_token'] as String;

    final list = await get('/v1/referent/cases', access) as Map;
    final mine = (list['items'] as List).firstWhere((c) => (c as Map)['message_count'] == 2, orElse: () => null);
    expect(mine, isNotNull);
    final caseId = (mine as Map)['case_id'] as String;
    final detail = await get('/v1/referent/cases/$caseId', access) as Map;

    final keys = await crypto.deriveSessionKeys(
        caseId: caseId, ownSecretKey: b64d(referentSecret), peerPublicKey: b64d(detail['client_pub'] as String));
    Future<Payload> open(Map e, int seq) async => Payload.decode(await crypto.decryptMessage(
          envelope: EncryptedEnvelope(
              context: EnvelopeContext(version: 1, caseId: caseId, direction: Direction.e2r, seq: seq),
              nonce: b64d(e['nonce'] as String),
              ciphertext: b64d(e['ciphertext'] as String)),
          sessionKey: keys.keyE2r,
          expectedSeq: seq,
        ));
    final envs = detail['envelopes'] as List;
    expect(((await open(envs[0] as Map, 0)) as TextPayload).body, 'Message chiffré de test');
    final file = (await open(envs[1] as Map, 1)) as FilePayload;
    expect(file.mime, 'image/jpeg');
    final blob = await get('/v1/referent/cases/$caseId/attachments/${file.blobId}', access) as Uint8List;
    expect(await crypto.decryptAttachment(cipherBytes: blob, fileKey: b64d(file.key), caseId: caseId), photo);

    // 3. Le référent répond et change le statut ; l'élève lit
    final reply = await crypto.encryptMessage(
        context: EnvelopeContext(version: 1, caseId: caseId, direction: Direction.r2e, seq: 2),
        sessionKey: keys.keyR2e,
        plaintext: const TextPayload('Nous avons bien reçu votre message.').encode());
    await post('/v1/referent/cases/$caseId/messages', {
      'version': 1, 'direction': 'r2e', 'seq': 2, 'nonce': b64e(reply.nonce), 'ciphertext': b64e(reply.ciphertext)
    }, token: access);
    final st = await h.patch(Uri.parse('$api/v1/referent/cases/$caseId/status'),
        headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer $access'},
        body: jsonEncode({'status': 'in_review'}));
    expect(st.statusCode, 200);

    final conv = await student.refresh();
    expect(conv.status, 'in_review');
    expect(conv.messages.length, 3);
    expect((conv.messages[2].payload as TextPayload).body, 'Nous avons bien reçu votre message.');
    expect(await student.openFile(conv.messages[1].payload as FilePayload), photo);

    // 4. L'élève répond, puis retire son dossier ; le serveur ne le connaît plus
    await student.sendText('Merci');
    expect((await student.refresh()).messages.length, 4);
    if (const bool.fromEnvironment("KEEP_CASE")) return; // laisse le dossier visible dans la console de démonstration
    await student.deleteRemote();
    expect(student.refresh(), throwsA(isA<CaseGoneException>()));
    h.close();
  }, skip: enabled ? false : 'LIVE_API et les variables du seed ne sont pas fournies');
}
