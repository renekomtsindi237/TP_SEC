# 01 — Contexte et exigences

## 1. Cadre du défi

Source : e-mail du hackathon « Privacy et Sécurité », Défi 3 « Alerte en sécurité ».

- **Problème** : un élève victime ou témoin de harcèlement hésite à signaler par peur d'être identifié.
- **Résultat attendu** : application mobile de signalement chiffré de bout en bout vers un référent de l'établissement, avec anonymat possible et échange sécurisé de messages.
- **Pistes** : protocole éprouvé (pas de cryptographie maison) · pièces jointes chiffrées (son, vidéo) · effacement des traces sur le téléphone · modèle de menace expliqué.
- **Format de la finale (23/12/2026)** : démonstration qui fonctionne, ≤ 5 diapositives, lien vers le code ; 10 min = 6 min de démo + 4 min de questions ; jury de chercheurs.

## 2. Objectifs, non-objectifs, anti-objectifs

**Objectifs**
- O1. Un élève peut signaler sans jamais s'identifier, et recevoir une réponse.
- O2. Aucune donnée lisible côté serveur ni dans les logs.
- O3. Un harceleur qui consulte le téléphone, l'écran ou le réseau n'apprend rien d'exploitable.
- O4. Le référent traite les dossiers de son établissement, et seulement les siens.
- O5. L'administrateur gère la plateforme sans pouvoir lire un seul signalement.
- O6. Chaque choix de sécurité est justifié, traçable, testable et relié au cours.

**Non-objectifs (volontairement exclus)**
- Modération automatique ou sanction automatique : un signalement est un témoignage, jamais une preuve ni un verdict.
- Protection contre un téléphone **rooté et compromis par un logiciel espion** (hors périmètre, documenté).
- Publication sur les stores, support iOS en production (Android d'abord).
- Analyse de contenu par IA côté serveur (incompatible avec le zero-knowledge).

**Anti-objectifs (échecs même si « ça marche »)**
- Un compte élève, un numéro de téléphone, un e-mail ou une IP stockés « pour faciliter ».
- Une notification qui affiche « Signalement envoyé » sur l'écran verrouillé.
- Un message d'erreur qui distingue « code inconnu » de « code incorrect » (énumération).
- Une fonctionnalité de recherche côté serveur dans les messages (casserait le chiffrement).

## 3. Acteurs

| Acteur | Rôle | Confiance |
|---|---|---|
| **Élève victime/témoin** | Signale, échange avec le référent | Utilisateur légitime, appareil potentiellement hostile |
| **Référent** | Reçoit, répond, change le statut des dossiers de son établissement | Confiance élevée, compte fort (MFA), clé privée sur son appareil |
| **Administrateur plateforme** | Crée les établissements, invite/révoque les référents, voit des statistiques agrégées | Confiance limitée : **ne peut pas déchiffrer** |
| **Harceleur** | Adversaire principal | Aucune |
| **Opérateur du serveur** | Héberge | Curieux ou compromis : traité comme adversaire pour la confidentialité |

## 4. Personas

- **Aïcha, 14 ans, victime.** Son harceleur lui prend souvent le téléphone « pour rigoler ». Elle a peur qu'une trace prouve qu'elle a parlé. *Besoin* : rien de suspect à l'écran, sortie instantanée, aucune trace.
- **Kevin, 16 ans, témoin.** Il veut aider sans être catalogué « balance ». *Besoin* : anonymat total, pouvoir joindre une vidéo.
- **Mme Ngo, référente.** Elle gère plusieurs dossiers sensibles. *Besoin* : tri clair, réponse rapide, preuve d'intégrité, pas de fuite si son téléphone est perdu.
- **M. Fotso, administrateur.** Il onboard les établissements. *Besoin* : statistiques, gestion des comptes, jamais les contenus.
- **« Le harceleur » (persona d'attaque).** Élève ou proche, maîtrise basique des téléphones, parfois technophile. Voir le [modèle de menace](02-modele-de-menace.md).

## 5. User stories (MoSCoW)

### Must (démo du 23/12)
| ID | Story | Critère d'acceptation essentiel |
|---|---|---|
| US-01 | En tant qu'élève, je vois une calculatrice fonctionnelle à l'ouverture. | Les calculs sont corrects ; rien n'indique la fonction cachée. |
| US-02 | Je saisis mon code secret suivi de « = » pour ouvrir le coffre. | Mauvais code → simple calcul, aucun message d'erreur spécifique. |
| US-03 | Je crée un signalement anonyme (texte). | Aucun identifiant personnel envoyé ; le serveur ne stocke que du chiffré. |
| US-04 | J'enregistre un message vocal ou j'ajoute une image/vidéo. | Chiffrement client avant envoi ; EXIF supprimé. |
| US-05 | Je consulte les réponses du référent avec mon reçu secret. | Fonctionne sans compte ; le reçu est le seul sésame. |
| US-06 | Un bouton « Quitter vite » me ramène à la calculatrice. | < 300 ms, mémoire vidée, capture récente masquée. |
| US-07 | Je déclenche l'effacement total. | Clés détruites ; les données locales deviennent illisibles. |
| US-08 | En tant que référent, je me connecte avec MFA et vois mes dossiers. | Uniquement ceux de mon établissement. |
| US-09 | Je lis, réponds et change le statut d'un dossier. | Déchiffrement local ; transitions d'état contrôlées. |
| US-10 | En tant qu'admin, j'invite un référent et je fais tourner le code d'établissement. | Aucun accès aux contenus ; action journalisée. |

### Should
US-11 vérification d'empreinte de la clé du référent · US-12 mode contrainte (faux code → coffre leurre) · US-13 retrait du dossier côté serveur par l'élève · US-14 purge automatique après rétention · US-15 déguisement alternatif (Notes, Météo).

### Could / Won't (feuille de route)
Double Ratchet (secret de transmission parfait) · multi-référents avec enveloppe par destinataire · Play Integrity · trafic de couverture · iOS · rapport d'incident chiffré exportable · Tor/VPN guidés.

## 6. Exigences non fonctionnelles

| Domaine | Exigence mesurable |
|---|---|
| Confidentialité | 0 octet de contenu lisible en base, en logs, en sauvegarde (vérifié par requête `SELECT` en démo) |
| Intégrité | Chaque message authentifié (AEAD) et lié à son dossier et son numéro de séquence |
| Disponibilité | Rate limiting, limites de taille, timeouts ; dégradation sans fuite |
| Furtivité | Icône/nom neutres ; aucune notification à contenu ; capture d'écran bloquée dans le coffre |
| Performance | Création d'un signalement texte < 3 s sur 4G ; pièce jointe 10 Mo < 30 s |
| Maintenabilité | Couverture de tests ≥ 80 % sur domain/application ; architecture en couches |
| Accessibilité | Contraste AA, tailles dynamiques, libellés lecteur d'écran (dans le coffre) |
| Traçabilité sécurité | Journal d'audit des actions staff, chaîné par hachage, sans donnée sensible |

## 7. Politique de sécurité retenue

Dans la typologie du cours : **politique de prudence** (chaque action est référencée, journalisée côté staff) pour le back-office, et **politique paranoïaque** pour le coffre élève (tout est refusé par défaut : pas de capture, pas de sauvegarde Android, pas de presse-papiers, pas de réseau en clair).

## 8. Critères d'évaluation probables du jury et notre réponse

| Critère | Notre réponse | Où le prouver |
|---|---|---|
| Démo qui fonctionne | Parcours bout en bout : élève → serveur → référent → réponse | [11](11-demo-et-soutenance.md) |
| Protocole éprouvé | libsodium, aucune primitive maison | [05](05-cryptographie.md) |
| Modèle de menace expliqué | STRIDE + arbres d'attaque + risques résiduels | [02](02-modele-de-menace.md) |
| Pièces jointes chiffrées | Flux `secretstream` par blocs | [05](05-cryptographie.md#6-pièces-jointes) |
| Effacement des traces | Crypto-effacement par destruction de clé | [06](06-furtivite-et-effacement.md) |
| Qualité d'ingénierie | Hexagonal, patterns, tests, CI | [03](03-architecture.md), [04](04-design-patterns.md), [10](10-tests-et-verification.md) |
