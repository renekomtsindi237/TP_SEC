# 09 — Plan d'implémentation

> **Contrainte structurante** : la finale a lieu le **23 décembre 2026 à 13h30** ; nous sommes le 22. Le plan comporte donc **deux horizons** : (A) un **MVP démontrable** livré à temps, (B) la **vision complète** documentée et planifiée. Rien de ce qui est dans (B) ne doit mettre (A) en danger.

## 0. Actions administratives

- [ ] **Confirmer l'équipe et le nom par e-mail** : l'échéance était le **lundi 21 décembre**. Si ce n'est pas fait, le faire **immédiatement** (équipe C : René Alban Komtsindi, Loïc Dongmo Tsabou, Deve Keloko Nanfack, Alain Mengue Nga Mbida).
- [ ] Choisir un nom d'équipe (propositions : *Sentinelle*, *Écho*, *Chuchote*).
- [ ] Exporter les écrans Stitch en images → `docs/design/` (le lien Stitch demande une session Google).
- [ ] Créer le dépôt Git (lien de code exigé par le jury), privé jusqu'à la démo, public ensuite si l'équipe le souhaite.
- [ ] Prévoir le matériel de démo : un téléphone Android physique + un émulateur de secours, un portable serveur, un point d'accès Wi-Fi/4G personnel (ne pas dépendre du Wi-Fi du campus).

## 1. Rôles proposés

| Rôle | Responsabilité principale | Secondaire |
|---|---|---|
| **R1 — Crypto & noyau mobile** | `core/crypto`, protocole, Keystore, tests crypto | Revue de sécurité des PR |
| **R2 — UX mobile & furtivité** | Calculatrice, coffre, flux de signalement, Quitter vite, effacement, fidélité Stitch | Accessibilité |
| **R3 — Backend & DevSecOps** | FastAPI, base, authentification staff, Docker/Caddy, CI | Rate limiting |
| **R4 — Référent/Admin, QA sécurité, docs & soutenance** | App référent/admin, matrice d'autorisation, tests d'attaque, 5 diapositives, script de démo | Registre des risques |

Règle des « quatre yeux » : **personne ne fusionne seul du code de `core/crypto/`, `infrastructure/security/` ou de l'autorisation**.

## 2. Périmètre : coupe MoSCoW

| Priorité | Contenu | Critère |
|---|---|---|
| **P0 (démo)** | Calculatrice + code secret · création de signalement texte chiffré · reçu · fil bidirectionnel · app référent (login+TOTP, liste, lecture, réponse, statut) · serveur zero-knowledge · Quitter vite · effacement · `FLAG_SECURE` · rate limiting + PoW · matrice d'autorisation testée · une pièce jointe **vocale** chiffrée | La démo de 6 min passe de bout en bout |
| **P1 (si le temps le permet)** | Image/vidéo · console admin minimale (invitation, rotation du code) · empreinte vérifiable · mode contrainte · verrouillage progressif · audit chaîné | — |
| **P2 (feuille de route)** | Double Ratchet · multi-référents · WebAuthn · Play Integrity · trafic de couverture · iOS · Tor | Documenté, non démontré |

**Ligne de coupe** : à H-4 avant la finale, on **gèle** les fonctionnalités et on ne fait plus que stabiliser, tester, répéter.

## 3. Plan séquencé

Les durées sont des budgets indicatifs ; `H` = heure de la finale (13h30 le 23/12).

| Étape | Quand | Livrables | Porte de sortie |
|---|---|---|---|
| **S0 — Alignement et spikes** | ce soir, ~2 h | Dépôt, CI minimale, contrats d'API (OpenAPI figé), spike **libsodium sous Flutter** (chiffrer/déchiffrer un message), spike **FastAPI + PostgreSQL** (docker compose up) | Chaque rôle peut travailler sans attendre les autres |
| **S1 — Colonne vertébrale verticale** | nuit/matin, ~6 h | Un signalement texte chiffré va de l'app élève au serveur, est lu et déchiffré par l'app référent, réponse reçue | Parcours nominal fonctionne même moche |
| **S2 — Sécurité et furtivité** | ~4 h | Auth staff + TOTP, autorisations, rate limit + PoW, en-têtes, calculatrice, FLAG_SECURE, Quitter vite, effacement, vocal chiffré | Matrice d'autorisation verte |
| **S3 — Gel et preuves** | H-4 → H-2 | Gel des fonctionnalités, tests d'attaque (cf. [10](10-tests-et-verification.md)), captures/preuves, build APK signé, données de démo | Checklist « avant la démo » cochée |
| **S4 — Répétition** | H-2 → H | 2 répétitions chronométrées, plan B prêt, 5 diapositives finales | 6 minutes pile |

> Si vous disposez de **moins** de temps que cela, supprimez d'abord le vocal, puis le TOTP **(le garder au moins côté serveur)**, mais **jamais** : E2EE, autorisations, FLAG_SECURE, Quitter vite, démonstration « la base est illisible ».

## 4. Backlog détaillé

| ID | Tâche | Rôle | P | Critères d'acceptation |
|---|---|---|---|---|
| **SP-01** | Spike libsodium Flutter | R1 | P0 | Aller-retour chiffré sur téléphone physique |
| **SP-02** | Spike FastAPI+PG via Docker | R3 | P0 | `GET /healthz` répond ; migration Alembic appliquée |
| **API-01** | Contrat OpenAPI figé (public/referent/admin) | R3+R4 | P0 | Schémas stricts publiés dans `docs/openapi/` |
| **BE-01** | Domaine : `Case`, `Message`, états, policies | R3 | P0 | Tests de transitions exhaustifs |
| **BE-02** | Dépôts SQLAlchemy à portée imposée + migrations | R3 | P0 | Aucune méthode sans `scope` |
| **BE-03** | `POST/GET /public/cases*` + auth par reçu + PoW | R3 | P0 | Test IDOR vert |
| **BE-04** | Auth staff : Argon2id, TOTP, JWT, refresh avec rotation | R3 | P0 | Réutilisation de refresh → famille révoquée |
| **BE-05** | Routes référent + `PATCH status` | R3 | P0 | Matrice d'autorisation verte |
| **BE-06** | Blobs privés + quota | R3 | P0 | Upload > limite rejeté ; fichier hors racine web |
| **BE-07** | Middlewares : en-têtes, taille, rate limit, erreurs génériques | R3 | P0 | `curl -I` conforme ; erreur sans trace |
| **BE-08** | Audit chaîné + admin minimal | R3 | P1 | Altération détectée |
| **BE-09** | RLS PostgreSQL | R3 | P1 | Requête sans contexte renvoie 0 ligne |
| **CR-01** | `CryptoFacade` : reçu, dérivations, enveloppe, AAD, padding | R1 | P0 | Tests §10 de [05](05-cryptographie.md) verts |
| **CR-02** | `secretstream` pour pièces jointes | R1 | P0 | Troncature détectée |
| **CR-03** | Empreinte de clé + épinglage TOFU | R1 | P1 | Changement de clé → alerte |
| **MB-01** | Calculatrice fonctionnelle | R2 | P0 | Calculs exacts ; pas de fuite |
| **MB-02** | Déverrouillage par code + `=` | R2 | P0 | Mauvais code = calcul |
| **MB-03** | Flux de signalement (texte) + affichage du reçu | R2 | P0 | Parcours en < 5 taps |
| **MB-04** | Fil bidirectionnel (récupération par reçu) | R2 | P0 | Réponse du référent visible |
| **MB-05** | `FLAG_SECURE`, `allowBackup=false`, `network_security_config`, épinglage | R2+R1 | P0 | Capture noire ; `adb backup` vide |
| **MB-06** | Quitter vite + verrouillage auto + effacement | R2 | P0 | < 300 ms ; clés détruites |
| **MB-07** | Message vocal chiffré | R2+R1 | P0/P1 | Lecture côté référent |
| **MB-08** | Alias d'activité (changement d'icône/nom) | R2 | P1 | Libellé/icône changent |
| **MB-09** | Mode contrainte, verrouillage progressif | R2 | P1 | Coffre leurre vide |
| **RF-01** | App référent : login + TOTP | R4 | P0 | Jetons stockés dans Keystore |
| **RF-02** | Boîte de dossiers + détail + réponse + statut | R4 | P0 | Déchiffrement local |
| **RF-03** | Génération/publication de `RK` à l'activation | R4+R1 | P0 | Clé privée non exportée |
| **AD-01** | Console admin : invitation, rotation du code, stats | R4 | P1 | Aucun contenu exposé (test de schéma) |
| **QA-01** | Matrice d'autorisation paramétrée | R4 | P0 | Toutes les lignes vertes |
| **QA-02** | Attaques : SQLi, brute force, JWT, IDOR, upload, APK/JADX | R4 | P0 | Rapport d'1 page avec captures |
| **DO-01** | `docker-compose` + Caddy + durcissement | R3 | P0 | Démarrage en 1 commande |
| **DO-02** | CI : lint, tests, `bandit`, `pip-audit`, `gitleaks`, `flutter analyze` | R3 | P0 | PR bloquée si rouge |
| **DOC-01** | 5 diapositives + script 6 min | R4 | P0 | Répété 2 fois |
| **DOC-02** | Registre des risques tenu à jour | R4 | P1 | Chaque risque ≥ 12 a un test |

## 5. Dépendances critiques

```mermaid
flowchart LR
    SP01["SP-01 spike libsodium"] --> CR01["CR-01 CryptoFacade"]
    SP02["SP-02 spike backend"] --> BE01["BE-01..03"]
    API01["API-01 contrat"] --> BE03["BE-03"]
    API01 --> MB03["MB-03"]
    CR01 --> MB03
    CR01 --> RF02["RF-02"]
    BE03 --> MB04["MB-04"]
    BE04["BE-04 auth staff"] --> RF01["RF-01"]
    RF03["RF-03 clé référent"] --> MB03
    MB03 --> DEMO(["Démo"])
    RF02 --> DEMO
    QA01["QA-01"] --> DEMO
```

Chemin critique : **SP-01 → CR-01 → MB-03/RF-02 → démo**. Si le spike libsodium échoue, **bascule immédiate** sur le paquet `cryptography` (X25519 + XChaCha20-Poly1305 + HKDF + Argon2id disponibles) et **report** de `secretstream` : les pièces jointes sont alors chiffrées en blocs AEAD indépendants avec compteur dans l'AAD. Décision prise à H-18, pas plus tard.

## 6. Registre des risques du projet

| Risque | P | I | Réponse |
|---|---|---|---|
| Le spike libsodium/Flutter échoue | 3 | 5 | Repli `cryptography` (ci-dessus) |
| Réseau instable le jour J | 4 | 5 | Serveur local + hotspot ; vidéo de secours ; émulateur |
| Dérive de périmètre | 4 | 4 | Ligne de coupe H-4 ; revue à chaque étape |
| Intégration élève/référent tardive | 3 | 5 | S1 est une tranche verticale **avant** tout le reste |
| Pièces jointes lourdes plantent la démo | 3 | 3 | Vocal court (< 20 s), fichier de test < 1 Mo |
| Une personne indisponible | 2 | 4 | Binômes sur crypto et backend ; docs partagées |
| Fuite d'un secret dans Git | 2 | 5 | `gitleaks`, `.env.example`, clés de démo jetables |

## 7. Stratégie de branches et d'intégration

- Trunk-based léger : `main` protégée, branches courtes `feat/<id>-court`, PR petites, **CI verte obligatoire**.
- Intégration continue sur la tranche verticale : `main` doit toujours pouvoir lancer la démo (build APK + `docker compose up`).
- Voir [CONTRIBUTING](../CONTRIBUTING.md).

## 8. Après le hackathon (feuille de route)

| Horizon | Contenu |
|---|---|
| T+1 mois | Double Ratchet, multi-référents, WebAuthn, audit externe de `core/crypto` |
| T+3 mois | Pilote avec un établissement, analyse d'impact (PIA) formelle, procédure d'urgence avec l'école |
| T+6 mois | iOS, Play Integrity, trafic de couverture, hébergement souverain, modèle économique/gouvernance |
