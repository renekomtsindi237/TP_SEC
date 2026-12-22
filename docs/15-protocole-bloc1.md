# Protocole cryptographique — Bloc 1 (Sentinelle)

Note courte pour les autres blocs. Le détail est dans [05-cryptographie.md](05-cryptographie.md) ; le contrat de code est dans `mobile/lib/core/crypto/crypto_facade.dart`.

## 1. Objectif
Fournir un composant unique (`core/crypto`) permettant le chiffrement de bout en bout entre l'élève et le référent, sans jamais exposer le clair ni l'identité au serveur.

## 2. Primitives (pas de cryptographie maison)
- Échange de clés : X25519
- Messages : chiffrement authentifié (XChaCha20-Poly1305)
- Pièces jointes : flux de blocs authentifiés (`secretstream`)
- Dérivation : HKDF avec un contexte distinct par usage (`lookup`, `ck-seed`, `session-e2r`, `session-r2e`)
- Reçu : 128 bits aléatoires, représentés en 12 mots
- Empreinte : BLAKE2b-256

## 3. Ce que le contrat expose
| Besoin | Opération de `CryptoFacade` |
|---|---|
| Clé du référent et sa vérification | `generateReferentKeyPair`, `fingerprint` |
| Reçu de l'élève | `generateReceipt`, `receiptToWords`, `receiptFromWords` |
| Accès au dossier sans compte | `deriveFromReceipt` (lookup_token et paire du dossier) |
| Clés de conversation | `deriveSessionKeys` (une clé par sens) |
| Messages | `encryptMessage`, `decryptMessage` |
| Pièces jointes | `encryptAttachment`, `decryptAttachment` (liées au dossier) |
| Effacement mémoire | `wipe` |

Toute vérification qui échoue lève la même exception, `CryptoVerificationException`, sans détail.

## 4. Contexte authentifié (AAD)
Chaque enveloppe lie la version, l'identifiant du dossier, le sens (`e2r` ou `r2e`) et le numéro de séquence. Une altération, un déplacement vers un autre dossier, un changement de sens, un rejeu ou un réordonnancement est rejeté. Les pièces jointes sont liées au dossier.

## 5. Repli
Le premier travail du Bloc 1 est un test de faisabilité sur le téléphone de démo. En cas d'échec, on bascule sur une autre bibliothèque éprouvée sans changer le contrat. Voir l'ADR-013. Le script Python du dépôt est une maquette de comportement et ne peut pas servir de repli.

## 6. Tests négatifs obligatoires
Altération (texte, nonce, contexte), rejeu, mauvaise clé, clé du mauvais sens, troncature, réordonnancement et altération de bloc pour les pièces jointes, dérivation déterministe du reçu, séparation des domaines. Squelette Dart : `mobile/test/crypto/crypto_negative_cases_test.dart`. Maquette exécutable : `python scripts/crypto_bloc1_check.py`.

## 7. Limites connues v1
- Pas de Double Ratchet ni de secret de transmission parfait en v1 (ADR-004).
- Le reçu de 128 bits est indispensable pour rouvrir le dossier ; le perdre fait perdre l'accès.
- Les tests Dart ne sont pas encore exécutables : il manque le `pubspec.yaml` et l'adaptateur.

## Matrice de traçabilité (Bloc 1)
- Contrat : `mobile/lib/core/crypto/crypto_facade.dart` (`Direction`, `ReceiptMaterial`, `SessionKeys`, `EnvelopeContext`, `EncryptedAttachment`, `CryptoVerificationException`).
- Tests Dart : `mobile/test/crypto/crypto_negative_cases_test.dart` (14 cas en `skip` tant que `pubspec.yaml` et l'adaptateur `libsodium` / repli ADR-013 ne sont pas branchés).
- Maquette logique : `scripts/crypto_bloc1_check.py` (11 tests OK dans `.venv`, comportement uniquement, pas de chiffrement réel).
