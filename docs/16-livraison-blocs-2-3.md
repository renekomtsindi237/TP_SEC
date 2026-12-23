# 16. Livraison des blocs 2 et 3 : contrats et état

Document pour les quatre membres de l'équipe. Il décrit ce qui est livré, les formats que les autres blocs doivent respecter, comment le vérifier, et ce qui reste ouvert.

Code : `backend/` (bloc 3, FastAPI) et `mobile/` (bloc 2, Flutter). Détails d'exécution dans [backend/README.md](../backend/README.md) et [mobile/README.md](../mobile/README.md).

## 1. État

| | Livré | Vérifié par |
|---|---|---|
| Serveur | trois surfaces, authentification du personnel avec TOTP, règles d'accès, anti-abus, audit chaîné, administration | 124 tests automatisés |
| Application élève | calculatrice, code secret, signalement texte, photo, vidéo et voix, conversation, récupération par reçu, sortie rapide, effacement, aide, réglages | 92 tests automatisés et 1 essai de bout en bout contre le vrai serveur |
| Chiffrement | adaptateur `CryptographyFacade` du contrat du bloc 1 (repli de l'ADR-013) | 29 tests négatifs |

Non vérifié : exécution sur un téléphone, build Android, Docker, PostgreSQL, maquettes Stitch.

## 2. Ce que doit respecter le bloc 4 (espace du référent)

**Authentification.** `POST /v1/referent/auth/login` puis `/auth/mfa` (code TOTP), ensuite `Authorization: Bearer <jeton>`. Activation d'un compte invité : `POST /v1/referent/activation` (jeton d'invitation, mot de passe, clé publique X25519 en base64url), puis `/activation/confirm` avec un code TOTP.

**Clé du référent.** Paire X25519 générée sur l'appareil du référent. Seule la clé publique est envoyée, à l'activation. Une seule clé par établissement.

**Ouvrir un dossier.** `GET /v1/referent/cases/{id}` renvoie `client_pub` et les enveloppes. Les clés de session se dérivent ainsi, de chaque côté :

1. `secret = X25519(clé privée du référent, client_pub)`
2. `clé élève vers référent = HKDF-SHA256(secret, sel = case_id en UTF-8, info = "sentinelle/v1/session-e2r")`, 32 octets
3. `clé référent vers élève = HKDF-SHA256(secret, sel = case_id, info = "sentinelle/v1/session-r2e")`

**Enveloppe.** JSON `{version: 1, direction: "e2r" | "r2e", seq, nonce, ciphertext}`, nonce de 24 octets et texte chiffré en base64url sans remplissage. Chiffrement XChaCha20-Poly1305. Données authentifiées (AAD) : le texte `"<version>|<case_id>|<direction>|<seq>"`. Le texte clair est complété à 512, 2048, 8192 ou 32768 octets (octet `0x80` puis des zéros). La séquence `seq` commence à 0 et est continue pour tout le dossier, tous sens confondus ; le serveur refuse toute autre valeur (409).

**Contenu clair d'un message.** JSON, défini dans `mobile/lib/core/payload.dart` :

```
{"v":1,"t":"text","body":"..."}
{"v":1,"t":"file","blob":"<uuid>","key":"<base64url 32 octets>","mime":"image/jpeg","size":123,"name":"..."}
```

**Pièces jointes.** Flux en blocs de 64 Kio : un octet de version (1), un préfixe de nonce de 19 octets, puis pour chaque bloc 4 octets de longueur et le texte chiffré avec son étiquette. Nonce du bloc = préfixe, un octet « dernier bloc », compteur sur 4 octets. AAD = `"1|att|<case_id>|<indice>|<dernier>"`. La clé du fichier est aléatoire et ne voyage que dans le message chiffré. La troncature, le réordonnancement et le déplacement vers un autre dossier échouent.

**Répondre.** `POST /v1/referent/cases/{id}/messages` avec `direction: "r2e"` et la séquence suivante. **Statuts** : `new`, `in_review`, `awaiting_student`, `resolved`, `closed` ; transitions autorisées dans `backend/app/domain.py` (409 sinon). Une réponse de l'élève ramène `awaiting_student` à `in_review`.

**Empreinte de la clé du référent**, à afficher à l'établissement : BLAKE2b-256 de la clé publique, 16 premiers octets en hexadécimal majuscule, par groupes de 4 caractères séparés par une espace.

## 3. Écarts avec les documents 05 et 15, à valider par le bloc 1

| Document | Prévu | Réalisé | Raison |
|---|---|---|---|
| Reçu | 12 mots | **12 mots** (liste de 2 048 mots, voir [doc 20](20-codes-en-mots.md)) ; l'ancien format de 26 caractères reste lisible | liste dérivée de BIP39 (MIT) |
| Identifiant de dossier | non précisé | dérivé du reçu (UUID v4) | retrouver le dossier avec le seul reçu |
| Séquence | 0 pour le premier message | idem, mais continue sur tout le dossier | contrôle simple côté serveur |
| `deriveSessionKeys` | paramètre `isStudent` | supprimé | les deux côtés dérivent les mêmes deux clés |
| `fingerprint` | synchrone | asynchrone | la bibliothèque est asynchrone |
| Lookup token | « jamais stocké » | jamais stocké côté serveur (seul son SHA-256 l'est) ; recalculé sur l'appareil | conforme |

L'assemblage cryptographique (contextes, AAD, remplissage, découpage des fichiers) est écrit dans `cryptography_facade.dart`. Les primitives viennent de la bibliothèque, mais l'assemblage doit être relu par le responsable du bloc 1 avant toute présentation au jury.

## 4. Ce qui reste ouvert

1. Compiler et lancer l'application sur le téléphone de démonstration ; vérifier `FLAG_SECURE`, les aliases de déguisement, l'absence de sauvegarde.
2. Intégrer les maquettes Stitch (exporter les écrans dans `docs/design/`).
3. ~~Lecteur audio et vidéo~~ : livré (voir [17](17-essai-docker-bluestacks.md)).
4. TLS et épinglage de clé ; choix de l'hébergement de démonstration.
5. PostgreSQL avec RLS, rotation de la clé du référent, purge par rétention.
6. ~~L'espace du référent (bloc 4)~~ : livré, voir [18](18-espace-referent.md).
7. ~~Tests d'attaque du bloc 4~~ : livrés, voir [19](19-essais-attaque.md).
8. Le référent ne peut pas envoyer de pièce jointe à l'élève (pas de route côté serveur).
