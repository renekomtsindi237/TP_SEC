# 05 — Cryptographie et protocole E2EE

> **Règle d'or : aucune primitive maison.** Tout vient de **libsodium** (via `sodium_libs` côté Flutter, `PyNaCl` pour les vérifications côté serveur). Nous **composons** des primitives éprouvées, nous n'en inventons pas. Cette composition est la partie risquée : elle est donc minimale, documentée et testée.

*Statut : conception v1. Le choix précis de la bibliothèque Flutter est à valider dans le spike de l'étape 0 (compilation sur votre version de Flutter) ; repli : paquet `cryptography`, qui ne fournit pas `secretstream` (voir §6).*

## 1. Primitives

| Besoin | Primitive | Pourquoi |
|---|---|---|
| Échange de clés | **X25519** (ECDH) via `crypto_kx` / `crypto_box` | Standard, rapide, sans paramètre dangereux |
| Chiffrement authentifié | **XChaCha20-Poly1305** (AEAD) | Nonce de 24 octets : tirage aléatoire sûr, pas de compteur à synchroniser |
| Flux de fichiers | **`crypto_secretstream_xchacha20poly1305`** | Blocs authentifiés, détection de troncature/réordonnancement |
| Dérivation | **HKDF** (HMAC-SHA-256) ou BLAKE2b avec contexte | Séparation de domaines |
| Mot de passe → clé | **Argon2id** (`crypto_pwhash`) | Résistant GPU, recommandé OWASP |
| Empreinte | **BLAKE2b-256** (`crypto_generichash`) | Rapide, sans extension de longueur |
| Aléa | `randombytes_buf` (libsodium) | CSPRNG du système |
| Signature (feuille de route) | Ed25519 | Journal, annuaire de clés |

Interdits : MD5, SHA-1, AES-ECB, RSA-PKCS1v1.5, `Random()`, tout chiffrement sans authentification, toute dérivation « maison ».

## 2. Hiérarchie de clés

```mermaid
flowchart TD
    subgraph Eleve["Côté élève"]
        R["reçu 128 bits (aléa)"] -->|HKDF 'lookup'| LT["lookup_token : preuve d'accès au dossier"]
        R -->|HKDF 'ck-seed'| CKS["graine"] --> CK["Paire X25519 du dossier (CK_pub, CK_priv)"]
    end
    subgraph Referent["Côté référent"]
        RK["Paire X25519 d'identité (RK_pub, RK_priv)\ngénérée sur son appareil"]
    end
    CK & RK -->|"ECDH + HKDF (contexte = id dossier)"| SK["clés de session : k_e→r et k_r→e"]
    SK --> MSG["chiffrement des messages (AEAD)"]
    FK["clé de fichier aléatoire 256 bits"] --> ATT["chiffrement des pièces jointes (secretstream)"]
    FK -.->|"transportée dans une enveloppe de message"| MSG
```

| Clé | Générée par | Stockée | Durée de vie |
|---|---|---|---|
| **Reçu** (128 bits) | App élève au premier signalement | Keystore (chiffré, non exportable). Affichage optionnel *une fois* sous forme de 12 mots | Vie du dossier |
| **lookup_token** | Dérivée du reçu | Jamais stocké : recalculé | — |
| **CK** (paire dossier) | Dérivée du reçu (permet la **récupération sur un nouvel appareil** avec le seul reçu) | Mémoire seulement | Vie du dossier |
| **RK** (paire référent) | App référent à l'activation | Keystore ; sauvegarde optionnelle chiffrée par phrase de passe (Argon2id) | Rotation à la demande, par époque ([22](22-rotation-des-cles.md)) |
| **Clés de session** | Dérivées (ECDH+HKDF) | Mémoire | Par dossier et par direction |
| **FK** (fichier) | Aléa par pièce jointe | Dans l'enveloppe chiffrée du message | Par fichier |

**Séparation des domaines** : chaque HKDF utilise un `info` distinct (`"sentinelle/v1/lookup"`, `".../ck-seed"`, `".../session-e2r"`, `".../session-r2e"`). Une clé n'est jamais réutilisée dans deux rôles.

## 3. Enveloppe de message

Le serveur ne voit qu'une structure opaque :

```
Envelope v1
├─ v        : 1                      (octet)
├─ nonce    : 24 octets aléatoires
└─ ct       : AEAD( padded(plaintext) ), AAD = v ‖ case_id ‖ dir ‖ seq
```

- **AAD** : lie le message à son dossier, sa direction (`e2r`/`r2e`) et son numéro de séquence → un serveur malveillant ne peut ni **rejouer**, ni **déplacer** un message vers un autre dossier, ni **réordonner**, ni **échanger les directions** sans que l'authentification échoue.
- **Séquence** : monotone, assignée par le serveur *mais vérifiée par le client* (trous ou doublons = alerte « intégrité du fil »).
- **Remplissage (padding)** : le clair est complété (`sodium_pad`) jusqu'au palier supérieur parmi **{512 B, 2 KiB, 8 KiB, 32 KiB}** pour masquer la longueur réelle. Au-delà, découpage en messages.
- **Contenu clair** (JSON binaire minimal, ex. CBOR) : `{type, texte | ref_pièce_jointe, horodatage_client_facultatif}`. L'horodatage exact reste *à l'intérieur* du chiffré.

## 4. Flux : création du dossier

```mermaid
sequenceDiagram
    autonumber
    participant S as App élève
    participant API as Serveur
    participant R as App référent
    Note over R,API: Prérequis : le référent a enregistré RK_pub, empreinte affichée à l'école
    S->>API: bundle(code établissement)
    API-->>S: RK_pub + empreinte
    S->>S: reçu = aléa(16), lookup = HKDF(reçu), CK = paire(HKDF(reçu))
    S->>S: vérifie l'empreinte (si l'élève l'a comparée), épingle RK_pub
    S->>S: (k_e→r, k_r→e) = ECDH(CK_priv, RK_pub) + HKDF
    S->>S: env = AEAD(k_e→r, padded(msg), AAD(case,e2r,0))
    S->>API: POST cases {lookup, CK_pub, env, PoW}
    API->>API: stocke SHA256(lookup), CK_pub, env
    R->>API: GET cases/{id}
    API-->>R: CK_pub + enveloppes
    R->>R: (k_e→r, k_r→e) = ECDH(RK_priv, CK_pub) + HKDF
    R->>R: ouvre env (AAD vérifiée)
```

Les deux parties calculent les **mêmes** clés de session sans jamais les transmettre : `ECDH(CK_priv, RK_pub) = ECDH(RK_priv, CK_pub)`.

## 5. Authentification de l'élève sans compte

Le serveur ne connaît pas l'élève. Il connaît `SHA256(lookup_token)`. Pour lire ou écrire dans son dossier, l'app envoie `Authorization: Case <case_id>.<lookup_token>` ; le serveur hache et compare **à temps constant**.

- `lookup_token` dérive d'un reçu à 128 bits : infaisable à deviner ; une fuite de la base ne donne pas le jeton (seulement son hachage, non inversible à cette entropie).
- Récupérer un dossier sur un nouvel appareil = ressaisir les 12 mots. **Aucun compte, aucun e-mail, aucun numéro.**
- Compromis assumé : perdre le reçu = perdre l'accès au dossier (pas de « mot de passe oublié », car cela impliquerait de connaître l'élève).

## 6. Pièces jointes

1. L'app génère `FK` (256 bits).
2. Lecture par blocs de **64 KiB** → `crypto_secretstream` (chaque bloc authentifié, balise `FINAL` en fin : la troncature est détectée).
3. Envoi du flux chiffré : `POST /attachments`, `Content-Type: application/octet-stream`.
4. Un message chiffré transporte `{blob_id, FK, taille_claire, sha256 du chiffré, type_média_déclaré}`.
5. Le référent télécharge, **vérifie le SHA-256**, déchiffre en flux, affiche via un décodeur sûr.

Avant chiffrement, **côté client** : suppression EXIF/GPS des images, ré-encodage des images (supprime les polyglottes, cf. niveau *High* de votre lab d'upload), limite de taille (vidéo ≈ 25 Mo en v1), validation de type par signature réelle et non par extension (leçon du lab `SecureUploadManager`).

> Le serveur ne peut pas inspecter le contenu : **la validation de type est donc déplacée vers le client expéditeur et le client destinataire**, le serveur imposant seulement taille, quota et opacité (voir risque R-07).

## 7. Cycle de vie des clés du référent

| Étape | Détail |
|---|---|
| **Invitation** | L'admin crée une invitation à usage unique (jeton aléatoire, expiration 48 h) |
| **Activation** | Le référent définit son mot de passe, enrôle le TOTP, l'app génère **RK** localement ; `RK_pub` est publiée ; **RK_priv ne quitte jamais l'appareil** |
| **Vérification** | L'empreinte (BLAKE2b-256 de `RK_pub`, affichée en 8 groupes de 4 caractères) est lue à voix haute / imprimée sur l'affiche de l'établissement. L'élève peut la comparer |
| **Sauvegarde** | Facultative : export `RK_priv` chiffré (Argon2id + XChaCha20-Poly1305) sur support choisi par le référent |
| **Rotation** | **Implémentée** ([22](22-rotation-des-cles.md)) : nouvelle paire par époque, dossiers liés à la clé de leur époque, destruction d'une ancienne clé quand ses dossiers sont terminés ; code TOTP frais exigé, journal d'audit |
| **Révocation** | L'admin désactive le compte ; le serveur retire la clé publique des nouveaux bundles. Les dossiers existants sont à ré-emballer (feuille de route : multi-destinataires) |
| **Perte** | Sans sauvegarde, les dossiers existants sont illisibles : **comportement voulu** (zero-knowledge), à expliquer aux référents |

## 8. Menaces cryptographiques et réponses

| Menace | Réponse |
|---|---|
| Serveur remplace `RK_pub` par la sienne (MITM actif) | Empreinte hors bande ; épinglage TOFU ; alerte si la clé change |
| Serveur rejoue/échange/réordonne des messages | AAD (dossier, direction, seq) + séquence vérifiée |
| Réutilisation de nonce | XChaCha20 : nonces aléatoires de 24 octets (probabilité de collision négligeable) |
| Fuite de la clé privée du référent | Impact : dossiers de ce référent lisibles (**pas de secret de transmission parfait en v1**) → la rotation par époque limite l'impact aux dossiers de l'époque concernée, et la destruction de la clé les rend illisibles pour le référent ; rétention courte ; feuille de route Double Ratchet |
| Canal auxiliaire par la taille | Remplissage par paliers ; pièces jointes découpées en blocs fixes |
| Entropie faible du reçu | 128 bits CSPRNG ; jamais de reçu choisi par l'utilisateur |
| Sauvegarde du référent attaquée hors ligne | Argon2id + phrase de passe longue imposée (mesure de force) |

## 9. Évolution : secret de transmission parfait (feuille de route)

> **Mis à jour** : la rotation des clés **par époque** est livrée ([22](22-rotation-des-cles.md)). Elle limite la portée d'une fuite de clé, mais ne remplace pas un secret de transmission parfait par message, décrit ci-dessous.

La v1 dérive des clés statiques par dossier : si `RK_priv` fuit, les messages passés sont lisibles. La v2 introduira un **Double Ratchet** (ou **MLS**/`libsignal` si l'intégration Flutter le permet) pour un secret de transmission parfait et une sécurité post-compromission. Choix assumé en v1 : **simplicité et correction d'abord** ; une implémentation de ratchet faite en une nuit serait un risque plus grand que l'absence de la propriété. Détail : [ADR-004](13-decisions-adr.md).

## 10. Vérification de la cryptographie

| Test | Objectif |
|---|---|
| **Aller-retour** élève→référent→élève | Fonctionnel |
| **Altération** d'un octet de `ct`, de `nonce`, de l'AAD | Doit échouer à l'ouverture |
| **Rejeu** vers un autre dossier / une autre direction / un autre `seq` | Doit échouer |
| **Troncature** d'un flux de pièce jointe | `secretstream` doit lever une erreur |
| **Empreinte** : changer 1 bit de `RK_pub` | Empreinte différente |
| **Déterminisme de dérivation** : mêmes 12 mots → mêmes `lookup` et `CK` | Récupération sur un nouvel appareil |
| **Isolation** : `lookup_token` ≠ graine `CK` | Séparation de domaines |
| **Revue** | Une seule personne n'écrit pas *et* ne relit pas `core/crypto/` |
