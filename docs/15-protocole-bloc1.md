# Protocole cryptographique — Bloc 1 (Sentinelle)

## 1. Objectif
Fournir un composant unique (`core/crypto`) permettant le chiffrement de bout en bout entre l'élève et le référent, sans jamais exposer le clair ni l'identité au serveur.

## 2. Primitives (pas de cryptographie maison)
- Échange de clés : X25519
- Messages : chiffrement authentifié (XChaCha20-Poly1305)
- Pièces jointes : chiffrement par blocs authentifiés (`secretstream`)
- Dérivation : HKDF / dérivation dédiée depuis le reçu 128 bits
- Empreinte : BLAKE2b

## 3. Contexte obligatoire (AAD)
Chaque enveloppe lie : `case_id`, `direction`, `seq`, `version`. Toute altération, rejeu ou réordonnancement est rejeté.

## 4. Repli anti-panique (hackathon)
Si la liaison native `libsodium` échoue sur le téléphone de démo, bascule documentée vers un repli AEAD + compteur dans l'AAD (consignée dans un nouvel ADR, sans réécrire l'historique).

## 5. Limites connues v1
- Pas de Double Ratchet / forward secrecy en v1 (rétention courte + rotation annuelle de clé).
- Le reçu de 128 bits est indispensable pour rouvrir le dossier.
