// Contrat du composant cryptographique (Bloc 1).
//
// Référence : docs/05-cryptographie.md et docs/15-protocole-bloc1.md.
// Règles : aucune primitive écrite à la main ; l'implémentation s'appuie sur
// une bibliothèque éprouvée (libsodium, ou le repli décrit dans l'ADR-013).
// Les autres blocs dépendent uniquement de ce fichier.

import 'dart:typed_data';

/// Sens d'un message. Valeur incluse dans l'AAD.
enum Direction {
  /// élève vers référent
  e2r,

  /// référent vers élève
  r2e,
}

/// Paire de clés X25519. Les clés sont des Uint8List pour pouvoir être
/// effacées (zéroïsées) après usage, ce qu'une liste d'entiers ordinaire ne garantit pas.
class KeyPairBytes {
  final Uint8List publicKey;
  final Uint8List secretKey;

  const KeyPairBytes({required this.publicKey, required this.secretKey});
}

/// Résultat de la dérivation à partir du reçu de 128 bits.
/// Le lookup_token et la paire du dossier sont dérivés avec des contextes
/// HKDF distincts ("lookup" et "ck-seed") : ils ne doivent jamais être égaux.
class ReceiptMaterial {
  /// Identifiant du dossier (UUID v4 dérivé), pour retrouver le dossier avec le seul reçu.
  final String caseId;

  /// Preuve d'accès au dossier. Le serveur ne stocke que son SHA-256.
  final Uint8List lookupToken;

  /// Paire X25519 du dossier (CK), recalculable depuis le seul reçu.
  final KeyPairBytes caseKeyPair;

  const ReceiptMaterial({
    required this.caseId,
    required this.lookupToken,
    required this.caseKeyPair,
  });
}

/// Clés de session par direction, dérivées par ECDH + HKDF.
class SessionKeys {
  final Uint8List keyE2r;
  final Uint8List keyR2e;

  const SessionKeys({required this.keyE2r, required this.keyR2e});
}

/// Contexte authentifié (AAD) lié à chaque enveloppe : version, dossier,
/// sens et numéro de séquence. Toute modification fait échouer l'ouverture.
class EnvelopeContext {
  final int version;
  final String caseId;
  final Direction direction;
  final int seq;

  const EnvelopeContext({
    required this.version,
    required this.caseId,
    required this.direction,
    required this.seq,
  });
}

class EncryptedEnvelope {
  final EnvelopeContext context;
  final Uint8List nonce;
  final Uint8List ciphertext;

  const EncryptedEnvelope({
    required this.context,
    required this.nonce,
    required this.ciphertext,
  });
}

class EncryptedAttachment {
  /// Clé aléatoire du fichier. Elle voyage dans un message chiffré, jamais
  /// en clair vers le serveur.
  final Uint8List fileKey;

  /// En-tête du flux puis blocs authentifiés ; le dernier porte la balise FINAL.
  final Uint8List cipherBytes;

  const EncryptedAttachment({required this.fileKey, required this.cipherBytes});
}

/// Erreur levée pour toute vérification d'authenticité qui échoue
/// (altération, rejeu, mauvaise clé, troncature). Un seul type, sans détail
/// exploitable par un attaquant.
class CryptoVerificationException implements Exception {
  const CryptoVerificationException();

  @override
  String toString() => 'CryptoVerificationException';
}

abstract class CryptoFacade {
  /// Paire X25519 du référent.
  Future<KeyPairBytes> generateReferentKeyPair();

  /// Empreinte BLAKE2b-256 de la clé publique, affichée en 8 groupes de
  /// 4 caractères pour la vérification hors bande.
  Future<String> fingerprint(Uint8List publicKey);

  /// Tire un reçu aléatoire de 128 bits (CSPRNG du système).
  Uint8List generateReceipt();

  /// Représentation lisible du reçu : 12 mots français (128 bits + 4 bits de contrôle, liste de
  /// 2 048 mots) numérotés, et opération inverse tolérante (casse, accents, espaces, tirets, numéros).
  /// L'ancien format de 26 caractères base32 reste accepté en lecture. Lève FormatException si invalide.
  String receiptToDisplay(Uint8List receipt);
  Uint8List receiptFromDisplay(String text);

  /// Dérive l'identifiant du dossier, le lookup_token et la paire du dossier.
  /// Déterministe : le même reçu donne le même résultat, ce qui permet la
  /// récupération sur un autre appareil avec le seul reçu.
  Future<ReceiptMaterial> deriveFromReceipt(Uint8List receipt);

  /// ECDH + HKDF avec le contexte du dossier. Les deux parties obtiennent
  /// les mêmes clés ; keyE2r et keyR2e sont distinctes.
  Future<SessionKeys> deriveSessionKeys({
    required String caseId,
    required Uint8List ownSecretKey,
    required Uint8List peerPublicKey,
  });

  /// Chiffre un message après remplissage à un palier de taille.
  Future<EncryptedEnvelope> encryptMessage({
    required EnvelopeContext context,
    required Uint8List sessionKey,
    required Uint8List plaintext,
  });

  /// Ouvre un message. Lève CryptoVerificationException si le contexte,
  /// le texte chiffré, le nonce ou la clé ne correspondent pas, ou si
  /// expectedSeq diffère de la séquence portée par l'enveloppe.
  Future<Uint8List> decryptMessage({
    required EncryptedEnvelope envelope,
    required Uint8List sessionKey,
    required int expectedSeq,
  });

  /// Chiffre un fichier par blocs de chunkSize octets (flux authentifié).
  /// caseId est lié au flux pour qu'un fichier ne puisse pas être déplacé
  /// dans un autre dossier.
  Future<EncryptedAttachment> encryptAttachment({
    required Uint8List plainBytes,
    required String caseId,
    int chunkSize = 65536,
  });

  /// Lève CryptoVerificationException si un bloc est altéré, réordonné,
  /// ou si le flux est tronqué (balise FINAL absente).
  Future<Uint8List> decryptAttachment({
    required Uint8List cipherBytes,
    required Uint8List fileKey,
    required String caseId,
  });

  /// Écrase le contenu d'une clé en mémoire.
  void wipe(Uint8List secret);
}
