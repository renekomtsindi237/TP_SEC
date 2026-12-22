// Implémentation de CryptoFacade avec le paquet `cryptography` (repli décrit dans l'ADR-013).
// Aucune primitive écrite à la main : X25519, XChaCha20-Poly1305, HKDF-SHA-256 et BLAKE2b
// viennent de la bibliothèque. Seul l'assemblage (contextes, AAD, remplissage, découpage en blocs)
// est écrit ici. Il doit être relu par le responsable du Bloc 1 (voir docs/15).

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

import 'crypto_facade.dart';

const _alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789'; // 32 symboles, sans 0/O/1/I
const paddingBuckets = [512, 2048, 8192, 32768];
const _tagLength = 16;
const _nonceLength = 24;

class CryptographyFacade implements CryptoFacade {
  CryptographyFacade({Random? random}) : _random = random ?? Random.secure();

  final Random _random;
  final _x25519 = X25519();
  final _aead = Xchacha20.poly1305Aead();
  final _hkdf = Hkdf(hmac: Hmac.sha256(), outputLength: 32);
  final _blake = Blake2b().replace(hashLength: 32);

  Uint8List _bytes(int n) => Uint8List.fromList(List.generate(n, (_) => _random.nextInt(256)));

  Future<Uint8List> _derive(Uint8List secret, String info, {List<int> salt = const []}) async {
    final key = await _hkdf.deriveKey(
      secretKey: SecretKey(secret),
      nonce: salt,
      info: utf8.encode(info),
    );
    return Uint8List.fromList(await key.extractBytes());
  }

  Future<KeyPairBytes> _pairFromSeed(Uint8List seed) async {
    final pair = await _x25519.newKeyPairFromSeed(seed);
    final data = await pair.extract();
    final pub = await pair.extractPublicKey();
    return KeyPairBytes(
      publicKey: Uint8List.fromList(pub.bytes),
      secretKey: Uint8List.fromList(await data.extractPrivateKeyBytes()),
    );
  }

  @override
  Future<KeyPairBytes> generateReferentKeyPair() => _pairFromSeed(_bytes(32));

  /// Reconstruit une paire X25519 à partir de sa clé privée (essais d'interopérabilité, console de démonstration).
  Future<KeyPairBytes> keyPairFromSecret(Uint8List secret) => _pairFromSeed(secret);

  @override
  Future<String> fingerprint(Uint8List publicKey) async {
    final hash = await _blake.hash(publicKey);
    final hex = hash.bytes.take(16).map((b) => b.toRadixString(16).padLeft(2, '0')).join().toUpperCase();
    return [for (var i = 0; i < hex.length; i += 4) hex.substring(i, i + 4)].join(' ');
  }

  @override
  Uint8List generateReceipt() => _bytes(16);

  @override
  String receiptToDisplay(Uint8List receipt) {
    if (receipt.length != 16) throw const FormatException('reçu de 16 octets attendu');
    // 128 bits + 2 bits de remplissage = 130 bits = 26 symboles de 5 bits.
    var bits = BigInt.zero;
    for (final b in receipt) {
      bits = (bits << 8) | BigInt.from(b);
    }
    bits = bits << 2;
    final chars = <String>[];
    for (var i = 25; i >= 0; i--) {
      chars.add(_alphabet[((bits >> (5 * i)) & BigInt.from(31)).toInt()]);
    }
    final s = chars.join();
    return [for (var i = 0; i < s.length; i += 4) s.substring(i, min(i + 4, s.length))].join('-');
  }

  @override
  Uint8List receiptFromDisplay(String text) {
    final clean = text.toUpperCase().replaceAll(RegExp(r'[\s-]'), '');
    if (clean.length != 26) throw const FormatException('26 caractères attendus');
    var bits = BigInt.zero;
    for (final ch in clean.split('')) {
      final v = _alphabet.indexOf(ch);
      if (v < 0) throw const FormatException('caractère invalide');
      bits = (bits << 5) | BigInt.from(v);
    }
    if ((bits & BigInt.from(3)) != BigInt.zero) throw const FormatException('reçu invalide');
    bits = bits >> 2;
    final out = Uint8List(16);
    for (var i = 15; i >= 0; i--) {
      out[i] = (bits & BigInt.from(255)).toInt();
      bits = bits >> 8;
    }
    return out;
  }

  @override
  Future<ReceiptMaterial> deriveFromReceipt(Uint8List receipt) async {
    if (receipt.length != 16) throw ArgumentError('reçu de 16 octets attendu');
    final lookup = await _derive(receipt, 'sentinelle/v1/lookup');
    final seed = await _derive(receipt, 'sentinelle/v1/ck-seed');
    final idBytes = await _derive(receipt, 'sentinelle/v1/case-id');
    idBytes[6] = (idBytes[6] & 0x0f) | 0x40; // UUID v4
    idBytes[8] = (idBytes[8] & 0x3f) | 0x80;
    final hex = idBytes.take(16).map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    final caseId = '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-'
        '${hex.substring(16, 20)}-${hex.substring(20, 32)}';
    return ReceiptMaterial(caseId: caseId, lookupToken: lookup, caseKeyPair: await _pairFromSeed(seed));
  }

  @override
  Future<SessionKeys> deriveSessionKeys({
    required String caseId,
    required Uint8List ownSecretKey,
    required Uint8List peerPublicKey,
  }) async {
    final own = SimpleKeyPairData(
      ownSecretKey,
      publicKey: SimplePublicKey(Uint8List(32), type: KeyPairType.x25519),
      type: KeyPairType.x25519,
    );
    final shared = await _x25519.sharedSecretKey(
      keyPair: own,
      remotePublicKey: SimplePublicKey(peerPublicKey, type: KeyPairType.x25519),
    );
    final secret = Uint8List.fromList(await shared.extractBytes());
    final salt = utf8.encode(caseId);
    final e2r = await _derive(secret, 'sentinelle/v1/session-e2r', salt: salt);
    final r2e = await _derive(secret, 'sentinelle/v1/session-r2e', salt: salt);
    wipe(secret);
    return SessionKeys(keyE2r: e2r, keyR2e: r2e);
  }

  List<int> _aad(EnvelopeContext c) =>
      utf8.encode('${c.version}|${c.caseId}|${c.direction.name}|${c.seq}');

  Uint8List _pad(Uint8List plain) {
    final needed = plain.length + 1;
    final bucket = paddingBuckets.firstWhere((b) => b >= needed, orElse: () => -1);
    if (bucket < 0) throw ArgumentError('message trop long (max ${paddingBuckets.last - 1} octets)');
    final out = Uint8List(bucket)..setAll(0, plain);
    out[plain.length] = 0x80;
    return out;
  }

  Uint8List _unpad(List<int> padded) {
    var i = padded.length - 1;
    while (i >= 0 && padded[i] == 0) {
      i--;
    }
    if (i < 0 || padded[i] != 0x80) throw const CryptoVerificationException();
    return Uint8List.fromList(padded.sublist(0, i));
  }

  @override
  Future<EncryptedEnvelope> encryptMessage({
    required EnvelopeContext context,
    required Uint8List sessionKey,
    required Uint8List plaintext,
  }) async {
    final nonce = _bytes(_nonceLength);
    final box = await _aead.encrypt(
      _pad(plaintext),
      secretKey: SecretKey(sessionKey),
      nonce: nonce,
      aad: _aad(context),
    );
    return EncryptedEnvelope(
      context: context,
      nonce: nonce,
      ciphertext: Uint8List.fromList([...box.cipherText, ...box.mac.bytes]),
    );
  }

  @override
  Future<Uint8List> decryptMessage({
    required EncryptedEnvelope envelope,
    required Uint8List sessionKey,
    required int expectedSeq,
  }) async {
    if (envelope.context.seq != expectedSeq) throw const CryptoVerificationException();
    final ct = envelope.ciphertext;
    if (ct.length <= _tagLength || envelope.nonce.length != _nonceLength) {
      throw const CryptoVerificationException();
    }
    try {
      final box = SecretBox(
        ct.sublist(0, ct.length - _tagLength),
        nonce: envelope.nonce,
        mac: Mac(ct.sublist(ct.length - _tagLength)),
      );
      final clear = await _aead.decrypt(box, secretKey: SecretKey(sessionKey), aad: _aad(envelope.context));
      return _unpad(clear);
    } on SecretBoxAuthenticationError {
      throw const CryptoVerificationException();
    } on CryptoVerificationException {
      rethrow;
    } catch (_) {
      throw const CryptoVerificationException();
    }
  }

  // --- Pièces jointes -------------------------------------------------------------------------
  // Format : [version=1][préfixe de nonce, 19 octets] puis, pour chaque bloc, [longueur 4 octets][texte chiffré+tag].
  // Nonce du bloc i = préfixe(19) ‖ drapeau « dernier »(1) ‖ compteur(4). Le dernier bloc porte le drapeau :
  // retirer des blocs ou les réordonner fait échouer l'authentification. L'AAD lie le dossier.

  Uint8List _blockNonce(Uint8List prefix, int index, bool last) {
    final n = Uint8List(_nonceLength)..setAll(0, prefix);
    n[19] = last ? 1 : 0;
    ByteData.view(n.buffer).setUint32(20, index);
    return n;
  }

  List<int> _attAad(String caseId, int index, bool last) =>
      utf8.encode('1|att|$caseId|$index|${last ? 1 : 0}');

  @override
  Future<EncryptedAttachment> encryptAttachment({
    required Uint8List plainBytes,
    required String caseId,
    int chunkSize = 65536,
  }) async {
    final fileKey = _bytes(32);
    final prefix = _bytes(19);
    final out = BytesBuilder()..addByte(1)..add(prefix);
    final total = plainBytes.isEmpty ? 1 : (plainBytes.length + chunkSize - 1) ~/ chunkSize;
    for (var i = 0; i < total; i++) {
      final part = plainBytes.sublist(i * chunkSize, min((i + 1) * chunkSize, plainBytes.length));
      final last = i == total - 1;
      final box = await _aead.encrypt(
        part,
        secretKey: SecretKey(fileKey),
        nonce: _blockNonce(prefix, i, last),
        aad: _attAad(caseId, i, last),
      );
      final frame = [...box.cipherText, ...box.mac.bytes];
      out.add((ByteData(4)..setUint32(0, frame.length)).buffer.asUint8List());
      out.add(frame);
    }
    return EncryptedAttachment(fileKey: fileKey, cipherBytes: out.toBytes());
  }

  @override
  Future<Uint8List> decryptAttachment({
    required Uint8List cipherBytes,
    required Uint8List fileKey,
    required String caseId,
  }) async {
    if (cipherBytes.length < 20 || cipherBytes[0] != 1) throw const CryptoVerificationException();
    final prefix = cipherBytes.sublist(1, 20);
    final frames = <Uint8List>[];
    var pos = 20;
    final view = ByteData.view(cipherBytes.buffer, cipherBytes.offsetInBytes, cipherBytes.length);
    while (pos < cipherBytes.length) {
      if (pos + 4 > cipherBytes.length) throw const CryptoVerificationException();
      final len = view.getUint32(pos);
      pos += 4;
      if (len < _tagLength || pos + len > cipherBytes.length) throw const CryptoVerificationException();
      frames.add(cipherBytes.sublist(pos, pos + len));
      pos += len;
    }
    if (frames.isEmpty) throw const CryptoVerificationException();
    final out = BytesBuilder();
    try {
      for (var i = 0; i < frames.length; i++) {
        final last = i == frames.length - 1;
        final f = frames[i];
        final clear = await _aead.decrypt(
          SecretBox(f.sublist(0, f.length - _tagLength),
              nonce: _blockNonce(prefix, i, last), mac: Mac(f.sublist(f.length - _tagLength))),
          secretKey: SecretKey(fileKey),
          aad: _attAad(caseId, i, last),
        );
        out.add(clear);
      }
    } on SecretBoxAuthenticationError {
      throw const CryptoVerificationException();
    }
    return out.toBytes();
  }

  @override
  void wipe(Uint8List secret) => secret.fillRange(0, secret.length, 0);
}
