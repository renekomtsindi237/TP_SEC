// ignore_for_file: prefer_initializing_formals
// Cas d'usage de l'élève : créer un signalement, lire et répondre, joindre des fichiers.
// Tout est chiffré ici, sur l'appareil, avant d'atteindre le réseau (Bloc 1 : CryptoFacade).
// Les messages ne sont jamais écrits sur le disque : ils sont relus et déchiffrés à la demande.

import 'dart:convert';
import 'dart:typed_data';

import '../core/crypto/crypto_facade.dart';
import '../core/net/api.dart';
import '../core/net/pow.dart';
import '../core/payload.dart';
import '../core/storage/secure_store.dart';
import '../core/util/b64.dart';
import '../core/words.dart';

const maxTextBytes = 30000;
const maxAttachmentBytes = 20 * 1024 * 1024;

class Attachment {
  const Attachment({required this.bytes, required this.mime, this.name});
  final Uint8List bytes;
  final String mime;
  final String? name;
}

class ChatMessage {
  const ChatMessage({required this.seq, required this.fromStudent, this.payload});
  final int seq;
  final bool fromStudent;

  /// null = message impossible à vérifier (altéré ou clé incorrecte) ; jamais affiché comme du contenu.
  final Payload? payload;
  bool get unreadable => payload == null;
}

class Conversation {
  const Conversation(this.status, this.messages);
  final String status;
  final List<ChatMessage> messages;
}

class ReportCheck {
  const ReportCheck({required this.joinCode, required this.bundle, required this.fingerprint});
  final String joinCode;
  final Bundle bundle;

  /// Empreinte de la clé du référent, à comparer avec celle affichée dans l'établissement.
  final String fingerprint;
}

class CaseGoneException implements Exception {
  const CaseGoneException();
}

abstract class ConversationService {
  Future<bool> get hasCase;
  Future<List<EstablishmentHit>> searchEstablishments(String query);
  Future<ReportCheck> prepare(String joinCode);
  Future<String> submit(ReportCheck check, String text, List<Attachment> attachments);
  Future<Conversation> refresh();
  Future<void> sendText(String text);
  Future<void> sendFile(Attachment attachment);
  Future<Uint8List> openFile(FilePayload file);
  Future<String?> receiptDisplay();
  Future<void> restore(String receiptText, String joinCode);
  Future<void> deleteRemote();

  /// Efface les clés et données déchiffrées gardées en mémoire.
  void close();
}

class CaseService implements ConversationService {
  CaseService({
    required SentinelleApi api,
    required CryptoFacade crypto,
    required SecureStore store,
    Future<int> Function(String challenge, int bits) powSolver = solvePowInBackground,
  })  : _api = api,
        _crypto = crypto,
        _store = store,
        _solve = powSolver;

  final SentinelleApi _api;
  final CryptoFacade _crypto;
  final SecureStore _store;
  final Future<int> Function(String, int) _solve;

  static const kReceipt = 'case.receipt';
  static const kReferentPub = 'case.referent_pub';

  _Session? _session;
  int _lastSeq = -1;

  @override
  Future<bool> get hasCase async => await _store.read(kReceipt) != null;

  @override
  Future<List<EstablishmentHit>> searchEstablishments(String query) => _api.searchEstablishments(query);

  @override
  Future<ReportCheck> prepare(String joinCode) async {
    final code = canonicalJoinCode(joinCode);
    final bundle = await _api.bundle(code);
    final fp = await _crypto.fingerprint(b64d(bundle.referentPub));
    return ReportCheck(joinCode: code, bundle: bundle, fingerprint: fp);
  }

  Future<_Session> _open(Uint8List receipt, Uint8List referentPub) async {
    final material = await _crypto.deriveFromReceipt(receipt);
    final keys = await _crypto.deriveSessionKeys(
      caseId: material.caseId,
      ownSecretKey: material.caseKeyPair.secretKey,
      peerPublicKey: referentPub,
    );
    return _Session(material, keys);
  }

  Future<_Session> _current() async {
    final cached = _session;
    if (cached != null) return cached;
    final receipt = await _store.read(kReceipt);
    final pub = await _store.read(kReferentPub);
    if (receipt == null || pub == null) throw StateError('aucun dossier');
    return _session = await _open(b64d(receipt), b64d(pub));
  }

  void _checkText(String text) {
    final n = utf8.encode(text).length;
    if (text.trim().isEmpty) throw ArgumentError('Le message est vide.');
    if (n > maxTextBytes) throw ArgumentError('Le message est trop long.');
  }

  void _checkAttachment(Attachment a) {
    if (a.bytes.isEmpty) throw ArgumentError('Le fichier est vide.');
    if (a.bytes.length > maxAttachmentBytes) throw ArgumentError('Le fichier est trop volumineux.');
  }

  Future<EnvelopeDto> _seal(_Session s, Direction dir, int seq, Payload payload) async {
    final ctx = EnvelopeContext(version: 1, caseId: s.material.caseId, direction: dir, seq: seq);
    final env = await _crypto.encryptMessage(
      context: ctx,
      sessionKey: s.keys.keyE2r,
      plaintext: payload.encode(),
    );
    return EnvelopeDto(
      version: 1,
      direction: 'e2r',
      seq: seq,
      nonce: b64e(env.nonce),
      ciphertext: b64e(env.ciphertext),
    );
  }

  @override
  Future<String> submit(ReportCheck check, String text, List<Attachment> attachments) async {
    _checkText(text);
    attachments.forEach(_checkAttachment);
    final receipt = _crypto.generateReceipt();
    final session = await _open(receipt, b64d(check.bundle.referentPub));
    final first = await _seal(session, Direction.e2r, 0, TextPayload(text));
    final counter = await _solve(check.bundle.powChallenge, check.bundle.powBits);
    await _api.createCase(
      joinCode: check.joinCode,
      caseId: session.material.caseId,
      lookupToken: b64e(session.material.lookupToken),
      clientPub: b64e(session.material.caseKeyPair.publicKey),
      envelope: first,
      powChallenge: check.bundle.powChallenge,
      powCounter: counter,
      referentPub: check.bundle.referentPub, // épingle la clé de l'époque : une rotation ultérieure ne casse rien
    );
    await _store.write(kReceipt, b64e(receipt));
    await _store.write(kReferentPub, check.bundle.referentPub);
    _session = session;
    _lastSeq = 0;
    for (final a in attachments) {
      await sendFile(a);
    }
    return _crypto.receiptToDisplay(receipt);
  }

  Future<void> _sync(_Session s) async {
    final res = await _api.messages(s.material.caseId, b64e(s.material.lookupToken), after: _lastSeq);
    if (res.envelopes.isNotEmpty) _lastSeq = res.envelopes.last.seq;
  }

  Future<void> _post(Payload payload) async {
    final s = await _current();
    final token = b64e(s.material.lookupToken);
    for (var attempt = 0; attempt < 2; attempt++) {
      await _sync(s);
      final env = await _seal(s, Direction.e2r, _lastSeq + 1, payload);
      try {
        await _api.postMessage(s.material.caseId, token, env);
        _lastSeq = env.seq;
        return;
      } on ApiException catch (e) {
        if (e.isNotFound) throw const CaseGoneException();
        if (!e.isConflict || attempt == 1) rethrow; // numéro de séquence pris : on resynchronise une fois
      }
    }
  }

  @override
  Future<void> sendText(String text) async {
    _checkText(text);
    await _post(TextPayload(text));
  }

  @override
  Future<void> sendFile(Attachment a) async {
    _checkAttachment(a);
    final s = await _current();
    final sealed = await _crypto.encryptAttachment(plainBytes: a.bytes, caseId: s.material.caseId);
    final blobId = await _api.uploadAttachment(s.material.caseId, b64e(s.material.lookupToken), sealed.cipherBytes);
    await _post(FilePayload(blobId: blobId, key: b64e(sealed.fileKey), mime: a.mime, size: a.bytes.length, name: a.name));
    _crypto.wipe(sealed.fileKey);
  }

  @override
  Future<Conversation> refresh() async {
    final s = await _current();
    final MessagesResult res;
    try {
      res = await _api.messages(s.material.caseId, b64e(s.material.lookupToken));
    } on ApiException catch (e) {
      if (e.isNotFound) throw const CaseGoneException();
      rethrow;
    }
    final out = <ChatMessage>[];
    for (var i = 0; i < res.envelopes.length; i++) {
      final dto = res.envelopes[i];
      final dir = dto.direction == 'e2r' ? Direction.e2r : Direction.r2e;
      Payload? payload;
      try {
        final clear = await _crypto.decryptMessage(
          envelope: EncryptedEnvelope(
            context: EnvelopeContext(version: dto.version, caseId: s.material.caseId, direction: dir, seq: dto.seq),
            nonce: b64d(dto.nonce),
            ciphertext: b64d(dto.ciphertext),
          ),
          sessionKey: dir == Direction.e2r ? s.keys.keyE2r : s.keys.keyR2e,
          expectedSeq: i, // la séquence doit être continue : un message retiré ou déplacé est détecté
        );
        payload = Payload.decode(clear);
      } on CryptoVerificationException {
        payload = null;
      } on FormatException {
        payload = null;
      }
      out.add(ChatMessage(seq: dto.seq, fromStudent: dir == Direction.e2r, payload: payload));
    }
    if (res.envelopes.isNotEmpty) _lastSeq = res.envelopes.last.seq;
    return Conversation(res.status, out);
  }

  @override
  Future<Uint8List> openFile(FilePayload file) async {
    final s = await _current();
    final cipher = await _api.downloadAttachment(s.material.caseId, b64e(s.material.lookupToken), file.blobId);
    return _crypto.decryptAttachment(cipherBytes: cipher, fileKey: b64d(file.key), caseId: s.material.caseId);
  }

  @override
  Future<String?> receiptDisplay() async {
    final r = await _store.read(kReceipt);
    return r == null ? null : _crypto.receiptToDisplay(b64d(r));
  }

  @override
  Future<void> restore(String receiptText, String joinCode) async {
    final receipt = _crypto.receiptFromDisplay(receiptText); // FormatException si invalide
    final bundle = await _api.bundle(canonicalJoinCode(joinCode));
    var session = await _open(receipt, b64d(bundle.referentPub));
    var pub = bundle.referentPub;
    try {
      final res = await _api.messages(session.material.caseId, b64e(session.material.lookupToken));
      // Après une rotation, la clé courante de l'établissement n'est plus celle de ce dossier : on prend celle du dossier.
      final own = res.referentPub;
      if (own != null && own != pub) {
        pub = own;
        session = await _open(receipt, b64d(pub));
      }
    } on ApiException catch (e) {
      if (e.isNotFound) throw const CaseGoneException();
      rethrow;
    }
    await _store.write(kReceipt, b64e(receipt));
    await _store.write(kReferentPub, pub);
    _session = session;
    _lastSeq = -1;
  }

  @override
  Future<void> deleteRemote() async {
    final s = await _current();
    await _api.deleteCase(s.material.caseId, b64e(s.material.lookupToken));
  }

  @override
  void close() {
    final s = _session;
    if (s != null) {
      _crypto.wipe(s.keys.keyE2r);
      _crypto.wipe(s.keys.keyR2e);
      _crypto.wipe(s.material.caseKeyPair.secretKey);
      _crypto.wipe(s.material.lookupToken);
    }
    _session = null;
    _lastSeq = -1;
  }
}

class _Session {
  _Session(this.material, this.keys);
  final ReceiptMaterial material;
  final SessionKeys keys;
}

/// Coffre leurre (code de contrainte) : paraît vide et fonctionnel, ne touche à aucune donnée réelle.
class DecoyConversationService implements ConversationService {
  @override
  Future<bool> get hasCase async => false;
  @override
  Future<List<EstablishmentHit>> searchEstablishments(String query) async => const [];
  @override
  Future<ReportCheck> prepare(String joinCode) async => throw const OfflineException();
  @override
  Future<String> submit(ReportCheck c, String t, List<Attachment> a) async => throw const OfflineException();
  @override
  Future<Conversation> refresh() async => const Conversation('new', []);
  @override
  Future<void> sendText(String text) async => throw const OfflineException();
  @override
  Future<void> sendFile(Attachment a) async => throw const OfflineException();
  @override
  Future<Uint8List> openFile(FilePayload f) async => throw const OfflineException();
  @override
  Future<String?> receiptDisplay() async => null;
  @override
  Future<void> restore(String r, String j) async => throw const OfflineException();
  @override
  Future<void> deleteRemote() async {}
  @override
  void close() {}
}
