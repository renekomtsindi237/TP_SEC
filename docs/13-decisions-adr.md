# 13 — Décisions d'architecture (ADR)

Format : **Contexte → Décision → Alternatives écartées → Conséquences**. Statut : *Accepté* sauf mention contraire. Toute décision modifiée donne lieu à un **nouvel ADR** qui remplace l'ancien (on n'efface pas l'histoire).

---

## ADR-001 — Serveur zero-knowledge par chiffrement de bout en bout
- **Contexte** : le hackathon exige l'E2EE ; le serveur est un adversaire potentiel (H4).
- **Décision** : le serveur ne stocke que des enveloppes AEAD et des blobs chiffrés ; les clés privées ne le quittent jamais.
- **Alternatives** : chiffrement serveur (la clé est chez l'hébergeur : rejeté) ; TLS seul (rejeté).
- **Conséquences** : pas de recherche ni de modération côté serveur ; perte de clé = perte de données (assumé) ; la validation de contenu se déplace vers les clients.

## ADR-002 — libsodium, aucune primitive maison
- **Contexte** : « pas de cryptographie maison ».
- **Décision** : X25519, XChaCha20-Poly1305, `secretstream`, Argon2id, BLAKE2b via libsodium.
- **Alternatives** : AES-GCM + RSA (nonces fragiles, paramètres dangereux) ; Signal/libsignal complet (idéal mais trop lourd pour l'échéance).
- **Conséquences** : dépendance native à valider (spike SP-01) ; repli sur le paquet `cryptography`.

## ADR-003 — Anonymat par reçu dérivé, sans compte
- **Contexte** : toute identité stockée est un risque de désanonymisation.
- **Décision** : un secret de 128 bits dont dérivent le jeton d'accès et la paire de clés du dossier ; le serveur ne garde que le hachage du jeton.
- **Alternatives** : comptes pseudonymes (e-mail/téléphone : lien identifiant, rejeté) ; comptes de l'école (lie l'élève : rejeté).
- **Conséquences** : pas de récupération de mot de passe ; l'élève doit conserver le reçu (ou accepter de le perdre) ; anti-abus par PoW et code d'établissement plutôt que par identité.

## ADR-004 — Pas de secret de transmission parfait en v1
- **Contexte** : le ratchet est complexe ; une implémentation hâtive est un risque.
- **Décision** : clés statiques par dossier + AAD ; rétention courte ; rotation de la clé du référent (devenue « par époque » : voir ADR-014) ; Double Ratchet/MLS en feuille de route.
- **Alternatives** : implémenter un ratchet en une nuit (rejeté : risque de bug cryptographique > bénéfice).
- **Conséquences** : la compromission de la clé du référent expose ses dossiers passés ; limite affichée dans le modèle de menace (R-04).

## ADR-005 — Architecture hexagonale côté backend
- **Décision** : domaine pur, ports et adaptateurs ; règle de dépendance vérifiée en CI.
- **Alternatives** : MVC « fat router » (règles d'accès dispersées : rejeté).
- **Conséquences** : un peu plus de fichiers, beaucoup plus de testabilité et d'audit.

## ADR-006 — Trois surfaces d'API séparées
- **Décision** : `/public`, `/referent`, `/admin` avec audiences et clés JWT distinctes ; admin sur un hôte/port filtré.
- **Alternatives** : un seul routeur avec rôles (une faute d'autorisation expose tout).
- **Conséquences** : duplication limitée de schémas ; réduction forte de l'escalade de privilèges.

## ADR-007 — Flutter, une base de code, trois points d'entrée
- **Décision** : `main_student`, `main_referent`, `main_admin` ; modules partagés (`core/crypto`, `design_system`).
- **Alternatives** : trois applications (coût d'équipe trop élevé) ; référent en web (clé privée dans le navigateur : plus exposée).
- **Conséquences** : le build `student` ne contient pas le code staff (moins de surface d'inspection) ; vérification de taille et de contenu à chaque build.

## ADR-008 — Aucune notification pour l'élève
- **Décision** : pas de FCM/APNs pour l'élève ; la consultation se fait à l'ouverture du coffre.
- **Alternatives** : push générique (fuite d'activité vers Google/Apple, affichage sur écran verrouillé : rejeté).
- **Conséquences** : latence de réponse perçue plus élevée ; compensée par un rafraîchissement à l'ouverture. Le référent, lui, peut recevoir des notifications **sans contenu**.

## ADR-009 — Déguisement par `activity-alias`
- **Décision** : calculatrice fonctionnelle ; libellé et icône modifiables via alias de composants.
- **Alternatives** : app réellement distincte (double maintenance) ; icône masquée (l'app devient introuvable pour l'élève lui-même).
- **Conséquences** : le paquet reste listé dans les paramètres (R-01) ; le changement d'alias peut redémarrer l'app.

## ADR-010 — Jetons dans l'en-tête, pas de cookie
- **Décision** : `Authorization: Bearer …` pour le personnel ; reçu dans un schéma `Case` dédié.
- **Alternatives** : cookies de session (nécessitent protection CSRF et `SameSite`).
- **Conséquences** : immunité CSRF native ; la console web, si elle existe, doit stocker le jeton en mémoire (pas `localStorage`).

## ADR-011 — Métadonnées minimales
- **Décision** : horodatages à l'heure, paliers de taille, IP non journalisée, pas d'analytique.
- **Alternatives** : journaux détaillés « pour le support » (rejeté : fuite).
- **Conséquences** : diagnostic plus difficile ; on s'appuie sur des `request_id` aléatoires et des métriques agrégées.

## ADR-012 — Autorisation en trois couches (policy, dépôt, RLS)
- **Décision** : mêmes règles d'accès appliquées au domaine, aux requêtes, et à la base.
- **Alternatives** : vérification au routeur seulement (une omission = IDOR).
- **Conséquences** : quelques tests redondants volontaires ; RLS en P1.

## ADR-013 — Repli si la liaison libsodium échoue sur le téléphone de démo
- **Contexte** : le choix de la bibliothèque dépend d'un test de faisabilité (spike, étape 0) sur le téléphone réellement utilisé pour la démo. La date de finale est fixe, on ne peut pas se permettre de découvrir un blocage tard.
- **Décision** : le spike est le premier travail du Bloc 1. S'il réussit (X25519, AEAD avec AAD, flux authentifié, HKDF, Argon2id sur l'appareil de démo), on garde libsodium. S'il échoue, on bascule sur une bibliothèque éprouvée équivalente (paquet `cryptography` ou liaison native différente) en conservant l'interface `CryptoFacade` inchangée. Les pièces jointes sont alors découpées en blocs, chacun chiffré par un AEAD avec un compteur et un indicateur « dernier bloc » dans l'AAD, pour garder la détection de troncature et de réordonnancement.
- **Alternatives écartées** : écrire soi-même le chiffrement de flux (contraire à ADR-002) ; reporter la décision après le début du développement des autres blocs (bloque le chemin critique).
- **Conséquences** : le script `scripts/crypto_bloc1_check.py` reste une maquette de comportement, jamais un repli. Les tests négatifs sont communs aux deux implémentations. Le format d'enveloppe porte un numéro de version pour permettre un changement ultérieur.
- **Statut / date / auteur** : proposé, 2026-12-22, à valider par le responsable du Bloc 1.

## ADR-014 — Rotation des clés du référent par époque, avec destruction
- **Contexte** : une clé de référent unique et statique expose tous les dossiers si elle fuit. Un cliquet par message est incompatible avec la récupération par reçu sans compte (la clé de dossier de l'élève dérive du reçu).
- **Décision** : chaque dossier est lié à la clé publique du référent en vigueur à sa création (`cases.referent_pub`) ; registre `referent_keys` ; rotation et destruction exigent un code TOTP frais, sont limitées en débit et inscrites au journal d'audit chaîné ; le référent garde un trousseau chiffré (une clé par époque) dans son navigateur ; une clé n'est jamais réutilisée, même détruite ; la destruction est refusée tant que des dossiers de l'époque sont ouverts.
- **Alternatives écartées** : cliquet par message (incompatible avec la récupération sans compte, état persistant fiable absent du navigateur) ; rotation qui ré-emballe tous les anciens dossiers (le serveur ne peut pas le faire, il ne lit rien) ; rotation annuelle manuelle sans registre (rien n'empêche de réutiliser une clé ni de prouver sa destruction).
- **Conséquences** : une fuite n'expose qu'une époque ; la destruction rend ces dossiers illisibles au référent (pas à l'élève) ; pas de secret par message ; la nouvelle empreinte doit être communiquée hors bande ; les anciennes sauvegardes du trousseau gardent la clé détruite. Détail : [22](22-rotation-des-cles.md).
- **Statut / date / auteur** : livré, 2026-12-23.

## ADR-015 — Épinglage de l'autorité de certification dans le client Dart
- **Contexte** : le client HTTP de Dart ignore le `network_security_config` d'Android ; sans code, l'application acceptait toute autorité installée sur le téléphone.
- **Décision** : `SecurityContext(withTrustedRoots: false)` avec les racines ISRG Root X1 et X2 (Let's Encrypt) embarquées ; désactivable pour le développement seulement (`--dart-define=TLS_PIN=off`).
- **Alternatives écartées** : épingler la clé du certificat feuille (renouvelé tous les 60 à 90 jours, risque de couper l'application) ; ne rien épingler.
- **Conséquences** : un faux certificat d'une autre autorité est refusé (test négatif) ; l'application ne fonctionne plus derrière un proxy qui ouvre le TLS ; si Let's Encrypt change de racine, une mise à jour de l'application est nécessaire.
- **Statut / date / auteur** : livré, 2026-12-23.

## Modèle pour une nouvelle décision

```
## ADR-0NN — Titre
- Contexte :
- Décision :
- Alternatives écartées :
- Conséquences :
- Statut / date / auteur :
```
