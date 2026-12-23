# Sentinelle — Alerte en Sécurité

> Application mobile de signalement du harcèlement scolaire, **chiffrée de bout en bout**, **anonyme par défaut**, **furtive** et **zero-knowledge** côté serveur.
> Hackathon « Privacy et Sécurité » — Saint Jean Ingénieur — Défi 3 — Équipe C — finale du 23 décembre 2026.

*Nom de code `Sentinelle` : proposition, à remplacer par le nom d'équipe choisi (voir [plan](docs/09-plan-implementation.md#0-actions-administratives)).*

---

## 1. En une minute

| Question | Réponse |
|---|---|
| **Problème** | Un élève victime ou témoin n'ose pas signaler un harcèlement par peur d'être identifié. |
| **Solution** | Une app qui ressemble à une calculatrice. Un code secret ouvre un « coffre » : signalement chiffré (texte, voix, image, vidéo) vers un référent de l'établissement, anonymat possible, échanges bidirectionnels sécurisés. |
| **Garantie centrale** | Le serveur ne détient **que du chiffré**. Même compromis ou malveillant, il ne peut pas lire un signalement. Seul le référent déchiffre. |
| **Adversaire principal** | Le harceleur : il peut tenir le téléphone de la victime, regarder son écran, observer le Wi-Fi de l'école, ou être lui-même élève avec un compte. |
| **Stack** | Flutter (mobile) · FastAPI (backend) · PostgreSQL · libsodium (cryptographie) · Docker Compose + Caddy (déploiement) |

## 2. Les cinq principes directeurs

1. **Pas de cryptographie maison.** Primitives libsodium uniquement (X25519, XChaCha20-Poly1305, Argon2id, BLAKE2b). Voir [05-cryptographie](docs/05-cryptographie.md).
2. **Le serveur est un adversaire potentiel** (*zero trust*, *zero knowledge*) : il stocke, il route, il ne comprend pas.
3. **Minimiser pour protéger** : ce qu'on ne collecte pas ne peut pas fuir (pas de compte élève, pas d'IP journalisée, horodatages arrondis, pas de SDK d'analytique).
4. **Échouer fermé** : toute erreur, tout doute → refus, réponse générique, aucune fuite d'information (OWASP A10:2025).
5. **Furtivité réaliste** : on réduit les traces, on documente honnêtement ce qu'on ne peut pas cacher ([06-furtivité](docs/06-furtivite-et-effacement.md)).

## 3. Carte de la documentation

Lisez selon votre rôle :

| # | Document | Pour qui | Contenu |
|---|---|---|---|
| 01 | [Contexte et exigences](docs/01-contexte-et-exigences.md) | Tous | Objectifs, personas, user stories, non-objectifs, critères du jury |
| 02 | [Modèle de menace](docs/02-modele-de-menace.md) | Tous, jury | Actifs, adversaires, STRIDE, cas d'abus, risques résiduels |
| 03 | [Architecture](docs/03-architecture.md) | Dev | C4, hexagonal, modèle de données, états d'un dossier |
| 04 | [Design patterns](docs/04-design-patterns.md) | Dev | Quel pattern, où, pourquoi, quel bénéfice sécurité |
| 05 | [Cryptographie](docs/05-cryptographie.md) | Crypto/Mobile | Protocole E2EE, hiérarchie de clés, enveloppes, pièces jointes |
| 06 | [Furtivité et effacement](docs/06-furtivite-et-effacement.md) | Mobile | Déguisement, code secret, panique, stockage local |
| 07 | [API et sécurité backend](docs/07-api-et-securite-backend.md) | Backend | Endpoints, matrice d'autorisation, authentification, durcissement |
| 08 | [Security by design et OWASP](docs/08-securite-by-design-owasp.md) | Tous | Correspondance avec le cours, OWASP Top 10 2025, Mobile Top 10, SDLC |
| 09 | [Plan d'implémentation](docs/09-plan-implementation.md) | Tous | Phases, backlog, rôles, périmètre MVP, plan B |
| 10 | [Tests et vérification](docs/10-tests-et-verification.md) | QA/Tous | Attaques à rejouer sur notre propre app, outils, checklist |
| 11 | [Démo et soutenance](docs/11-demo-et-soutenance.md) | Tous | Script de 6 min, 5 diapositives, questions anticipées |
| 12 | [Vie privée et conformité](docs/12-vie-privee-et-conformite.md) | Tous | Minimisation, rétention, mineurs, cadre légal |
| 13 | [Décisions d'architecture (ADR)](docs/13-decisions-adr.md) | Dev | Le pourquoi de chaque choix structurant |
| 14 | [Synthèse : protocole et menaces expliqués](docs/14-synthese-protocole-et-menaces.md) | Jury, équipe, à partager | Version pédagogique du chiffrement et du modèle de menace (PDF séparé) |
| 15 | [Protocole du bloc 1](docs/15-protocole-bloc1.md) | Crypto, Mobile | Contrat de chiffrement remis aux autres blocs |
| 16 | [Livraison des blocs 2 et 3](docs/16-livraison-blocs-2-3.md) | Tous | Contrats, état, écarts, points ouverts |
| 17 | [Essai Docker + BlueStacks](docs/17-essai-docker-bluestacks.md) | Tous | Lancer la démonstration complète, grille de recette |
| 18 | [Espace du référent](docs/18-espace-referent.md) | Tous, jury | Le référent déchiffre dans son navigateur ; protections de la page |
| 19 | [Essais d'attaque](docs/19-essais-attaque.md) | Jury, équipe | 28 attaques automatisées, examen de l'APK, corrections, points ouverts |
| 20 | [Codes en mots](docs/20-codes-en-mots.md) | Équipe, jury | Code d'établissement (4 mots) et reçu (12 mots) : saisie tolérante, sécurité |
| 21 | [OWASP Top 10 : 2017, 2021, 2025 (+ API 2023, Mobile 2024)](docs/21-owasp-top10-2017-2025.md) | Jury, équipe | Couverture catégorie par catégorie, preuves, failles corrigées, limites |
| 22 | [Rotation des clés du référent](docs/22-rotation-des-cles.md) | Jury, équipe | Époques, destruction, ce que cela apporte et n'apporte pas |
| 23 | [Questions du jury : réponses préparées](docs/23-questions-reponses.md) | Équipe | Les 4 minutes de questions : réponses courtes, preuves, limites |
| — | [Diapositives](docs/soutenance/Sentinelle-Soutenance.pdf) | Jury | 5 diapositives (PowerPoint, PDF, source HTML) |
| — | [CONTRIBUTING](CONTRIBUTING.md) | Dev | Branches, commits, revue, checklist sécurité |

## 3 bis. Lancer et vérifier

```powershell
docker compose up -d --build        # serveur + espace référent + administration
.\scripts\bluestacks.ps1            # APK sur l'émulateur (ou : ouvrir http://localhost:8080 pour le référent seul)
.\scripts\attaques.ps1              # attaques, examen de l'APK, tests du chiffrement du navigateur -> docs/rapports/
cd backend; python -m pytest -q     # 134 tests du serveur
cd mobile;  flutter test            # tests de l'application
node --test referent/tests/crypto.test.mjs   # chiffrement du navigateur contre les vecteurs de l'application
```

Code : https://github.com/renekomtsindi237/TP_SEC · `backend/` serveur FastAPI · `mobile/` application Flutter · `referent/` espace du référent (navigateur) · `scripts/` outils de démonstration et d'essai.

## 4. Vue d'ensemble

```mermaid
flowchart LR
    subgraph Tel["Téléphone de l'élève (zone hostile possible)"]
        Calc["Calculatrice (leurre)"] -->|code secret| Coffre["Coffre : signalement + chat"]
        Coffre --- KS[("Android Keystore<br/>clés non exportables")]
    end
    subgraph Srv["Serveur (non fiable pour la confidentialité)"]
        API["FastAPI<br/>public / referent / admin"] --- DB[("PostgreSQL<br/>chiffré uniquement")]
        API --- BLOB[("Blobs chiffrés<br/>hors racine web")]
    end
    subgraph Ref["Référent (zone de confiance)"]
        RApp["App référent<br/>clé privée sur l'appareil"]
    end
    subgraph Adm["Administrateur"]
        AApp["Console admin<br/>sans accès aux contenus"]
    end
    Coffre == "TLS + épinglage + E2EE" ==> API
    RApp == "TLS + MFA + E2EE" ==> API
    AApp -. "surface séparée + MFA" .-> API
```

## 5. Structure cible du dépôt

```
sentinelle/
├── backend/            FastAPI (hexagonal : domain / application / infrastructure / api)
├── mobile/             Flutter, 3 points d'entrée : student, referent, admin
├── deploy/             docker-compose, Caddyfile, scripts de durcissement
├── docs/               cette documentation
├── .github/workflows/  CI : lint, tests, SAST, audit des dépendances, secrets
├── CONTRIBUTING.md
└── README.md
```

## 6. État d'avancement

| Bloc | État |
|---|---|
| Cadrage, modèle de menace, architecture, protocole | Documenté (ce dépôt) |
| Backend FastAPI | À faire — voir [plan](docs/09-plan-implementation.md) |
| Mobile Flutter | À faire — voir [plan](docs/09-plan-implementation.md) |
| Maquettes Stitch | **À récupérer** : exporter les écrans en images dans `docs/design/` |

## 7. Avertissement honnête

Aucune application ne rend un téléphone physiquement saisi totalement sûr. Ce projet vise à **réduire fortement** la surface d'attaque et à **rendre explicite** ce qui reste exposé. Voir [risques résiduels](docs/02-modele-de-menace.md#7-risques-résiduels-et-limites-assumées).
