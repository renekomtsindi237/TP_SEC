class KeyPairBytes {
  final List<int> publicKey;
  final List<int> secretKey;

  const KeyPairBytes({required this.publicKey, required this.secretKey});
}

class ReceiptBundle {
  final String receiptSecret;
  final List<int> authTokenHash;
  final List<int> caseKeySeed;

  const ReceiptBundle({
    required this.receiptSecret,
    required this.authTokenHash,
    required this.caseKeySeed,
  });
}

class EncryptedEnvelope {
  final int version;
  final String caseId;
  final String direction;
  final int seq;
  final List<int> nonce;
  final List<int> ciphertext;

  const EncryptedEnvelope({
    required this.version,
    required this.caseId,
    required this.direction,
    required this.seq,
    required this.nonce,
    required this.ciphertext,
  });
}

class EncryptedBlobResult {
  final List<int> fileKey;
  final List<int> cipherBytes;

  const EncryptedBlobResult({
    required this.fileKey,
    required this.cipherBytes,
  });
}

abstract class CryptoFacade {
  Future<KeyPairBytes> generateReferentKeyPair();
  String fingerprint(List<int> publicKey);

  ReceiptBundle generateReceiptBundle();

  Future<EncryptedEnvelope> encryptMessage({
    required String caseId,
    required String direction,
    required int seq,
    required List<int> senderPrivateKey,
    required List<int> recipientPublicKey,
    required List<int> plaintext,
  });

  Future<List<int>> decryptMessage({
    required EncryptedEnvelope envelope,
    required List<int> recipientPrivateKey,
    required List<int> senderPublicKey,
  });

  Future<EncryptedBlobResult> encryptAttachmentChunks({
    required List<int> plainBytes,
    int chunkSize = 65536,
  });

  Future<List<int>> decryptAttachmentChunks({
    required List<int> cipherBytes,
    required List<int> fileKey,
  });
}
