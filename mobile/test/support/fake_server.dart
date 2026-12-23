// Serveur factice en mémoire : applique les mêmes règles que le vrai (authentification par reçu,
// séquence continue, sens des messages). Sert aux tests d'unité et de widgets.

import 'dart:typed_data';

import 'package:sentinelle/core/crypto/crypto_facade.dart';
import 'package:sentinelle/core/crypto/cryptography_facade.dart';
import 'package:sentinelle/core/net/api.dart';
import 'package:sentinelle/core/payload.dart';
import 'package:sentinelle/core/util/b64.dart';

class FakeCase {
  FakeCase(this.token);
  final String token;
  String status = 'new';
  final List<EnvelopeDto> envelopes = [];
  final Map<String, Uint8List> blobs = {};
  Uint8List? clientPub;
  Uint8List? referentPub; // clé du référent à la création du dossier (époque)
}

class FakeServer implements SentinelleApi {
  FakeServer(this.referent, {this.joinCode = 'ABCDEFGHJK', this.schoolName = 'Lycée Édouard Branly', this.schoolId = '11111111-1111-4111-8111-111111111111'});
  final String schoolName;
  final String schoolId;
  int searchCalls = 0;
  KeyPairBytes referent; // clé courante de l'établissement ; `rotateReferent` la remplace
  final List<KeyPairBytes> _oldKeys = [];
  Future<void> rotateReferent() async {
    _oldKeys.add(referent);
    referent = await CryptographyFacade().generateReferentKeyPair();
  }

  KeyPairBytes _keyFor(FakeCase c) => [referent, ..._oldKeys].firstWhere(
      (k) => c.referentPub == null || b64e(k.publicKey) == b64e(c.referentPub!),
      orElse: () => referent);
  final String joinCode;
  final Map<String, FakeCase> cases = {};
  bool offline = false;
  int bundleCalls = 0;
  int _blob = 0;
  int failNextPostWithConflict = 0;

  static Future<FakeServer> create() async {
    final crypto = CryptographyFacade();
    return FakeServer(await crypto.generateReferentKeyPair());
  }

  void _net() {
    if (offline) throw const OfflineException();
  }

  FakeCase _auth(String caseId, String token) {
    final c = cases[caseId];
    if (c == null || c.token != token) throw const ApiException(404);
    return c;
  }

  @override
  Future<List<EstablishmentHit>> searchEstablishments(String query) async {
    _net();
    searchCalls++;
    String f(String x) => x.toLowerCase().replaceAll('é', 'e').replaceAll('è', 'e');
    return f(query).trim().length >= 3 && f(schoolName).contains(f(query).trim()) ? [EstablishmentHit(id: schoolId, name: schoolName)] : [];
  }

  @override
  Future<Bundle> bundle(String code) async {
    _net();
    bundleCalls++;
    if (code != joinCode && code != 'est:$schoolId') throw const ApiException(404);
    return Bundle(referentPub: b64e(referent.publicKey), powChallenge: 'défi', powBits: 4);
  }

  @override
  Future<void> createCase({
    required String joinCode,
    required String caseId,
    required String lookupToken,
    required String clientPub,
    required EnvelopeDto envelope,
    required String powChallenge,
    required int powCounter,
    String? referentPub,
  }) async {
    _net();
    if (joinCode != this.joinCode && joinCode != 'est:$schoolId') throw const ApiException(404);
    if (cases.containsKey(caseId)) throw const ApiException(409);
    if (envelope.seq != 0 || envelope.direction != 'e2r') throw const ApiException(422);
    cases[caseId] = FakeCase(lookupToken)
      ..clientPub = b64d(clientPub)
      ..referentPub = referentPub != null ? b64d(referentPub) : referent.publicKey
      ..envelopes.add(envelope);
  }

  @override
  Future<MessagesResult> messages(String caseId, String token, {int after = -1}) async {
    _net();
    final c = _auth(caseId, token);
    return MessagesResult(c.status, c.envelopes.where((e) => e.seq > after).toList(),
        referentPub: c.referentPub == null ? null : b64e(c.referentPub!));
  }

  @override
  Future<void> postMessage(String caseId, String token, EnvelopeDto e) async {
    _net();
    final c = _auth(caseId, token);
    if (failNextPostWithConflict > 0) {
      failNextPostWithConflict--;
      // un autre appareil a écrit entre-temps
      c.envelopes.add(e.copyWithSeq(c.envelopes.length));
      throw const ApiException(409);
    }
    if (c.status == 'closed') throw const ApiException(409);
    if (e.direction != 'e2r') throw const ApiException(422);
    if (e.seq != c.envelopes.length) throw const ApiException(409);
    c.envelopes.add(e);
    if (c.status == 'awaiting_student') c.status = 'in_review';
  }

  @override
  Future<String> uploadAttachment(String caseId, String token, Uint8List bytes) async {
    _net();
    final c = _auth(caseId, token);
    final id = 'blob-${_blob++}';
    c.blobs[id] = Uint8List.fromList(bytes);
    return id;
  }

  @override
  Future<Uint8List> downloadAttachment(String caseId, String token, String blobId) async {
    _net();
    final c = _auth(caseId, token);
    final b = c.blobs[blobId];
    if (b == null) throw const ApiException(404);
    return b;
  }

  @override
  Future<void> deleteCase(String caseId, String token) async {
    _net();
    _auth(caseId, token);
    cases.remove(caseId);
  }

  /// Simule le référent : déchiffre le dernier message de l'élève ou répond.
  Future<void> referentReply(String caseId, Payload payload) async {
    final crypto = CryptographyFacade();
    final c = cases[caseId]!;
    final keys = await crypto.deriveSessionKeys(
        caseId: caseId, ownSecretKey: _keyFor(c).secretKey, peerPublicKey: c.clientPub!);
    final seq = c.envelopes.length;
    final env = await crypto.encryptMessage(
      context: EnvelopeContext(version: 1, caseId: caseId, direction: Direction.r2e, seq: seq),
      sessionKey: keys.keyR2e,
      plaintext: payload.encode(),
    );
    c.envelopes.add(EnvelopeDto(
        version: 1, direction: 'r2e', seq: seq, nonce: b64e(env.nonce), ciphertext: b64e(env.ciphertext)));
  }

  Future<Payload> referentRead(String caseId, int seq) async {
    final crypto = CryptographyFacade();
    final c = cases[caseId]!;
    final keys = await crypto.deriveSessionKeys(
        caseId: caseId, ownSecretKey: _keyFor(c).secretKey, peerPublicKey: c.clientPub!);
    final e = c.envelopes[seq];
    final clear = await crypto.decryptMessage(
      envelope: EncryptedEnvelope(
          context: EnvelopeContext(version: 1, caseId: caseId, direction: Direction.e2r, seq: seq),
          nonce: b64d(e.nonce),
          ciphertext: b64d(e.ciphertext)),
      sessionKey: keys.keyE2r,
      expectedSeq: seq,
    );
    return Payload.decode(clear);
  }
}

extension on EnvelopeDto {
  EnvelopeDto copyWithSeq(int s) =>
      EnvelopeDto(version: version, direction: direction, seq: s, nonce: nonce, ciphertext: ciphertext);
}
