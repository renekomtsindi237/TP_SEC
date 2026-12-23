# 08 — Security by design : correspondance avec le cours et l'OWASP

Ce document relie **chaque notion du cours « Sécurité des applications web et mobiles »** à une décision concrète du projet. Il sert de preuve que la sécurité est intégrée dès la conception et non ajoutée après coup.

> **Couverture complète des éditions 2017, 2021 et 2025 du Top 10, de l'API Top 10 2023 et du Mobile Top 10 2024 : voir [21](21-owasp-top10-2017-2025.md).**

## 1. Les critères fondamentaux (cours, chapitre 1)

| Critère | Définition du cours | Réalisation dans Sentinelle |
|---|---|---|
| **Confidentialité** | Données accessibles aux seules personnes autorisées | E2EE : seul le référent déchiffre ; serveur zero-knowledge ; anonymat par conception |
| **Intégrité** | Informations fiables, non corrompues | AEAD (Poly1305) + AAD liant dossier/direction/séquence ; `secretstream` pour les fichiers ; chaîne de hachage de l'audit |
| **Disponibilité** | Accès en temps raisonnable | Limitation de débit, quotas, PoW, timeouts, sauvegardes chiffrées, mode dégradé silencieux |
| **Authenticité** | Véracité de l'origine | Empreinte de clé du référent, TLS épinglé, MFA, jetons liés à l'audience |
| **Non-répudiation** | L'auteur d'une action ne peut la nier | Audit nominatif chaîné des **actions du personnel** (volontairement **pas** pour l'élève : l'anonymat l'exige) |

| Donnée | Cours | Application |
|---|---|---|
| **Données dynamiques** (en transit) | Chiffrer | TLS + E2EE |
| **Données statiques** (au repos) | Chiffrer | Blobs et enveloppes chiffrés ; Keystore ; disque chiffré ; sauvegardes chiffrées |

## 2. Politique de sécurité (cours : types de politiques)

| Type | Où |
|---|---|
| **Prudence** | Back-office : chaque action référencée, auditée |
| **Paranoïaque** | Coffre élève : refus par défaut (pas de capture, pas de sauvegarde, pas de clair, pas de HTTP) |

## 3. Gestion des risques (module 2)

Analyse **qualitative** (probabilité × impact) dans [02 §8](02-modele-de-menace.md#8-cotation-probabilité--impact-échelle-15). Registre vivant à tenir dans `docs/risk-register.md` : une ligne par risque, propriétaire, contre-mesure, test associé, statut.

## 4. SDLC sécurisé (module 3) — portes de qualité

| Phase SDLC | Activité sécurité | Livrable |
|---|---|---|
| Exigences | Cas d'abus, politique de sécurité | [01](01-contexte-et-exigences.md), [02](02-modele-de-menace.md) |
| Conception | Modélisation des menaces, ADR, revue d'architecture | [03](03-architecture.md), [13](13-decisions-adr.md) |
| Implémentation | Standards de code, revue par un pair, SAST (`bandit`, `semgrep`, `flutter analyze`), secrets (`gitleaks`) | PR bloquée si la CI est rouge |
| Vérification | Tests unitaires, d'intégration, de sécurité, DAST léger, revue d'APK | [10](10-tests-et-verification.md) |
| Déploiement | Image durcie, `trivy`, secrets externes | [07 §9](07-api-et-securite-backend.md#9-durcissement-déploiement) |
| Exploitation | Alertes, rotation des clés, plan de réponse | [12](12-vie-privee-et-conformite.md) |

**Définition de « terminé » (DoD)** : fonctionnalité + tests + entrée dans le registre des risques si elle touche une frontière de confiance + revue de sécurité cochée dans la PR.

## 5. OWASP Top 10 **2025** (celui de votre devoir)

| Catégorie | Risque pour Sentinelle | Contre-mesures | Test |
|---|---|---|---|
| **A01 Broken Access Control** (inclut SSRF) | IDOR sur dossiers ; référent d'un autre établissement ; élève lisant un autre dossier | Repository à portée imposée, `CasePolicy`, RLS, 404 uniforme, audiences JWT séparées, aucune requête sortante pilotée | T-IDOR-*, T-JWT-* |
| **A02 Security Misconfiguration** | Docs ouvertes en prod, CORS large, port base exposé, en-têtes manquants, `allowBackup` | Image durcie, `/docs` coupé, CORS désactivé, `network_security_config`, revue de manifeste | `trivy`, `nmap`, `curl -I`, MobSF |
| **A03 Software Supply Chain Failures** | Dépendance Dart/Python compromise | Verrouillage (`pubspec.lock`, `requirements.txt` avec hachages), `pip-audit`, Dependabot, SBOM, peu de dépendances, revue des mises à jour | CI |
| **A04 Cryptographic Failures** | Crypto maison, nonce réutilisé, clés en clair | libsodium uniquement, XChaCha20 (nonce aléatoire), Argon2id, Keystore, séparation de domaines | tests crypto |
| **A05 Injection** (inclut XSS) | SQLi, commande, XSS console | ORM paramétré, aucun shell, Pydantic strict, CSP, sortie échappée | `sqlmap`, `bandit`, tests |
| **A06 Insecure Design** | Compte élève « pratique » qui désanonymise | Modèle de menace, anonymat par conception, minimisation, cas d'abus | revue de conception |
| **A07 Authentication Failures** | Force brute, énumération, jetons faibles | Argon2id, TOTP obligatoire, verrouillage, refresh avec détection de réutilisation | `hydra`/scripts sur notre propre lab |
| **A08 Software or Data Integrity Failures** | Rejeu/altération de messages, mise à jour non signée | AEAD+AAD, hachages de blobs, audit chaîné, APK signé, CI protégée | tests d'altération |
| **A09 Logging & Alerting Failures** | Pas de trace d'une compromission, ou logs qui fuient | Audit staff chaîné, alertes, **interdiction de journaliser des corps** | revue des logs |
| **A10 Mishandling of Exceptional Conditions** | Erreurs verbeuses, échec ouvert | Gestionnaire global, échec fermé, transaction + audit atomiques | injection de pannes |

## 6. OWASP Mobile Top 10 (2024) et module 12

| Catégorie | Application | Mesure |
|---|---|---|
| **M1** Improper Credential Usage | Jetons staff, reçu | Keystore, jamais en clair, pas de secret dans l'APK |
| **M2** Inadequate Supply Chain Security | Paquets Flutter/Gradle | Verrouillage, audit, peu de paquets |
| **M3** Insecure Authentication/Authorization | App référent/admin | MFA, autorisations **côté serveur** (le client n'est jamais une frontière de confiance) |
| **M4** Insufficient Input/Output Validation | Messages et pièces jointes | Validation de format/taille, décodeurs sûrs, ré-encodage des images |
| **M5** Insecure Communication | Réseau | TLS, épinglage, pas de HTTP |
| **M6** Inadequate Privacy Controls | Collecte | Zéro identifiant, zéro analytique, minimisation |
| **M7** Insufficient Binary Protections | Rétro-ingénierie (cours : JADX) | Obfuscation Dart/R8, signature, détection de root comme *signal*; **aucun secret dans le binaire** (la protection du binaire ne remplace jamais le chiffrement) |
| **M8** Security Misconfiguration | Manifeste | `allowBackup=false`, `exported` minimal, pas de `debuggable`, `FLAG_SECURE` |
| **M9** Insecure Data Storage | Stockage local | Aucun clair, Keystore, crypto-effacement |
| **M10** Insufficient Cryptography | Chiffrement | Voir [05](05-cryptographie.md) |

Référentiel complémentaire : **OWASP MASVS** (niveaux L1 et L2, profil *résilience* pour la furtivité) comme liste de contrôle d'audit final.

## 7. Modules du cours → contrôles et tests

| Module | Notion | Dans Sentinelle | Où |
|---|---|---|---|
| 1 | Triade CIA, pentest boîte noire/grise/blanche | On teste notre app en **boîte grise** puis **blanche** | [10](10-tests-et-verification.md) |
| 2 | Risques | Cotation et registre | [02 §8](02-modele-de-menace.md) |
| 3 | SDLC | Portes de qualité | §4 |
| 4 | HTTP, en-têtes, méthodes (TRACE, PUT, OPTIONS) | Liste blanche de méthodes par route ; `TRACE`/`PUT` non routés ; en-têtes de sécurité ; `Server` masqué | [07 §7](07-api-et-securite-backend.md#7-en-têtes-et-transport) |
| 4 | Collecte d'informations (`dirb`, `nikto`) | On les lance contre **nous-mêmes** : aucune route, en-tête ou erreur ne doit trahir plus que nécessaire | [10](10-tests-et-verification.md) |
| 5 | Path traversal, LFI/RFI, upload non restreint | Noms serveur UUID, racine confinée, blobs opaques, aucune inclusion dynamique | [07 §6](07-api-et-securite-backend.md#6-validation-et-assainissement-modules-injection-du-cours) |
| 6 | Injection de commandes | Aucun appel shell | idem |
| 7 | Injection SQL (in-band, aveugle, hors bande), SQLMap | Requêtes paramétrées ; `sqlmap` sur nos endpoints en démo de preuve | idem |
| 8 | Authentification/autorisation (brute force, Hydra, Burp) | Argon2id, MFA, verrouillage, matrice d'autorisation testée | [07 §3–4](07-api-et-securite-backend.md#3-matrice-dautorisation) |
| 9 | XSS (reflected, stored, DOM) | API JSON ; CSP stricte ; console admin sans `innerHTML` ; Flutter ne rend pas de HTML | [07 §6](07-api-et-securite-backend.md) |
| 10 | Gestion de session, CSRF | Jetons dans l'en-tête (pas de cookie) ; si cookie un jour : `HttpOnly`, `Secure`, `SameSite=Strict` + jeton CSRF | [07 §4](07-api-et-securite-backend.md#4-authentification-du-personnel) |
| 11 | XXE, XPath, CMS | Aucun XML, aucun CMS | — |
| 12 | Android, APK, JADX, OWASP Mobile | Revue de notre APK avec JADX ; section 6 | [10 §4](10-tests-et-verification.md#4-tests-mobiles) |

## 8. Principes de conception sécurisée appliqués

| Principe (Saltzer & Schroeder et OWASP) | Illustration |
|---|---|
| Economy of mechanism | Une seule façade crypto, un seul chemin d'effacement |
| Fail-safe defaults | Policies : refus par défaut |
| Complete mediation | Chaque requête passe par auth + policy, sans cache d'autorisation |
| Open design | Protocole public ; la sécurité repose sur les clés, pas sur le secret du design |
| Separation of privilege | Admin sans accès aux contenus ; MFA ; audiences distinctes |
| Least privilege | Rôles BD, `cap_drop`, schémas de réponse minimaux |
| Least common mechanism | Surfaces `/public`, `/referent`, `/admin` découplées |
| Psychological acceptability | Interface calme, discrète, textes clairs (voir design system) |
| Defense in depth | 3 couches d'autorisation ; E2EE + TLS + chiffrement disque |
| Privacy by design / by default | Pas de compte, rétention courte, minimisation |
