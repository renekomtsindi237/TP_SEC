# 07 — API et sécurité du backend (FastAPI)

## 1. Conventions

- Préfixe `/v1`, JSON UTF-8 (sauf blobs : `application/octet-stream`).
- Trois surfaces : `/v1/public` (élève anonyme), `/v1/referent`, `/v1/admin`. Jamais de route partagée entre surfaces.
- Identifiants : UUIDv4 (non séquentiels). Aucune pagination par numéro de page : **curseur opaque**.
- Erreurs : `application/problem+json` (RFC 9457), **messages génériques** ; un `request_id` aléatoire non relié à un utilisateur.
- Schémas Pydantic v2 en mode strict, `extra="forbid"`, longueurs et tailles bornées.

## 2. Endpoints

### 2.1 Public (élève, sans compte)

| Méthode | Route | Auth | Rôle |
|---|---|---|---|
| GET | `/establishments/bundle` (en-tête `X-Join-Code`) | Code d'établissement | Clé publique du référent, empreinte, difficulté PoW |
| POST | `/cases` | Code + PoW | Créer un dossier : `{lookup_token, client_pub, envelope}` → `{case_id}` |
| GET | `/cases/{id}/messages?after=<seq>` | `Case <id>.<token>` | Récupérer les enveloppes |
| POST | `/cases/{id}/messages` | idem | Ajouter une enveloppe |
| POST | `/cases/{id}/attachments` | idem | Téléverser un flux chiffré → `{blob_id}` |
| GET | `/cases/{id}/attachments/{blob_id}` | idem | Télécharger un flux chiffré |
| DELETE | `/cases/{id}` | idem | Retrait du dossier (suppression chiffrée) |

### 2.2 Référent

| Méthode | Route | Rôle |
|---|---|---|
| POST | `/auth/login` | E-mail + mot de passe → défi MFA |
| POST | `/auth/mfa` | Code TOTP → jetons |
| POST | `/auth/refresh` | Rotation du refresh token |
| POST | `/auth/logout` | Révocation de la famille de jetons |
| POST | `/activation` | Jeton d'invitation + mot de passe + enrôlement TOTP + `RK_pub` |
| GET | `/cases?status=&cursor=` | Métadonnées seulement |
| GET | `/cases/{id}` | `client_pub` + enveloppes |
| POST | `/cases/{id}/messages` | Réponse chiffrée |
| PATCH | `/cases/{id}/status` | Transition d'état |
| GET | `/cases/{id}/attachments/{blob_id}` | Blob chiffré |

### 2.3 Administrateur (surface isolée)

| Méthode | Route | Rôle |
|---|---|---|
| POST/GET/PATCH | `/establishments` | Gérer les établissements |
| POST | `/establishments/{id}/join-code:rotate` | Nouveau code d'établissement |
| POST | `/establishments/{id}/referents:invite` | Invitation à usage unique |
| POST | `/referents/{id}:revoke` | Révocation |
| GET | `/stats` | **Agrégats seulement** (nombre de dossiers par statut et par semaine) |
| GET | `/audit?cursor=` | Journal d'audit |

`/stats` renvoie aussi des **compteurs d'alertes sur 24 h** (échecs de connexion, échecs MFA, réutilisations de jeton), sans aucune donnée personnelle.

### 2.4 Clés du référent (surface référent, [22](22-rotation-des-cles.md))

| Méthode | Route | Rôle |
|---|---|---|
| GET | `/v1/referent/keys` | Registre des clés de l'établissement (courante, anciennes, détruites, nombre de dossiers) |
| POST | `/v1/referent/keys/rotate` | Nouvelle clé publique ; **code TOTP frais** ; refus si la clé a déjà existé |
| POST | `/v1/referent/keys/{id}/retire` | Détruire une ancienne clé ; **code TOTP frais** ; refus si dossiers encore ouverts |

Un dossier renvoie la clé de son époque (`referent_pub`) ; répondre à un dossier dont la clé est détruite est refusé (409).

Aucune route admin ne renvoie un `envelope`, un `client_pub` ou un blob. **Le type de réponse admin ne contient pas ces champs** : la garantie est dans les schémas, pas seulement dans le code.

## 3. Matrice d'autorisation

| Ressource / action | Élève (reçu) | Référent (même étab.) | Référent (autre étab.) | Admin | Anonyme |
|---|---|---|---|---|---|
| Créer un dossier | ✔ (code + PoW) | ✘ | ✘ | ✘ | ✘ |
| Lire/écrire son dossier | ✔ | ✘ | ✘ | ✘ | ✘ |
| Lire un dossier de son établissement | ✘ | ✔ | ✘ (404) | ✘ | ✘ |
| Changer le statut | ✘ | ✔ | ✘ (404) | ✘ | ✘ |
| Retirer un dossier | ✔ | ✘ | ✘ | ✘ | ✘ |
| Gérer établissements/comptes | ✘ | ✘ | ✘ | ✔ | ✘ |
| Lire un contenu chiffré | ✘ | ✔ (et seul à le déchiffrer) | ✘ | ✘ | ✘ |

Refus → **404 uniforme et temps de réponse comparable** (pas d'oracle d'existence). Cette matrice devient un **test paramétré** (une ligne = un test) : voir [10](10-tests-et-verification.md#2-matrice-dautorisation-automatisée).

## 4. Authentification du personnel

| Élément | Choix |
|---|---|
| Mot de passe | Argon2id (paramètres réglés pour ≈ 250 ms), politique : ≥ 12 caractères, liste de mots de passe compromis refusés |
| MFA | **TOTP (RFC 6238) obligatoire**, 30 s, fenêtre ±1, anti-rejeu du dernier code ; WebAuthn en feuille de route |
| Jeton d'accès | JWT court (10 min), `alg` figé (EdDSA ou HS256 avec clé forte), `aud` ∈ {referent, admin}, `iss`, `exp`, `jti`, rejet de `alg: none` |
| Jeton de rafraîchissement | Opaque (aléa 256 bits), haché en base, **rotation à chaque usage**, famille de jetons : **réutilisation détectée → révocation de toute la famille** |
| Stockage client | Android Keystore ; jamais dans les préférences en clair ; **en-tête `Authorization`**, pas de cookie → immunité CSRF (cf. cours module 10) |
| Verrouillage | Délai exponentiel par compte et par IP éphémère ; réponse identique que le compte existe ou non |
| Comparaisons | `hmac.compare_digest` / `secrets.compare_digest` partout |
| Session | Durée absolue 12 h ; déconnexion invalide la famille ; changement de mot de passe = révocation globale |

## 5. Limitation de débit et anti-abus

| Cible | Règle (valeurs initiales) |
|---|---|
| `POST /cases` | 3/h par IP éphémère + **preuve de travail** (hashcash, coût réglable ~1–2 s sur mobile) + code d'établissement tournant |
| Auth par reçu | 30/min par `case_id` ; 5 échecs → délai |
| Login staff | 5 échecs → verrouillage progressif |
| Taille de corps | JSON ≤ 64 Ko ; blob ≤ 25 Mo ; quota 100 Mo/dossier |
| Débit global | Protection au proxy (Caddy) et au processus |

Les compteurs d'IP stockent **un hachage salé à rotation quotidienne**, en mémoire (ou Redis avec TTL), jamais dans la base ni les logs.

## 6. Validation et assainissement (modules injection du cours)

| Menace | Mesure |
|---|---|
| **Injection SQL** | SQLAlchemy 2 avec requêtes **paramétrées** ; interdiction de `text()` avec interpolation ; test `sqlmap` en CI de démonstration |
| **Injection de commandes** | Aucun appel `subprocess`/`os.system` ; lint (`bandit B602/B605`) bloquant |
| **Path traversal / inclusion de fichier** | Les noms de fichiers sont **générés par le serveur** (UUID) ; jamais dérivés d'une entrée ; chemins résolus (`resolve()`) et vérifiés dans la racine du stockage |
| **Upload non restreint** | Blobs opaques, `octet-stream`, taille bornée, hors racine web, droits `0640`, jamais exécutés ni servis par un serveur statique (leçon du lab *SecureUploadManager*) |
| **XSS** | API JSON uniquement ; `Content-Type` strict ; `X-Content-Type-Options: nosniff` ; si console admin web : CSP stricte |
| **Désérialisation** | Pydantic uniquement ; pas de `pickle`/`yaml.load` |
| **SSRF** | Aucune requête sortante pilotée par l'utilisateur |
| **XXE** | Aucun XML |
| **Mass assignment** | Schémas d'entrée dédiés, `extra="forbid"` |

## 7. En-têtes et transport

À appliquer au proxy et/ou middleware :

```
Strict-Transport-Security: max-age=63072000; includeSubDomains
X-Content-Type-Options: nosniff
Cache-Control: no-store
Referrer-Policy: no-referrer
Cross-Origin-Resource-Policy: same-origin
Content-Security-Policy: default-src 'none'; frame-ancestors 'none'   (réponses API)
Permissions-Policy: camera=(), microphone=(), geolocation=()
Server:  (supprimé)    X-Powered-By: (absent)
```

TLS 1.2+ (1.3 de préférence), suites modernes uniquement, HSTS. CORS : **désactivé** pour les clients mobiles ; liste blanche stricte pour la console admin web.

## 8. Journalisation et audit (A09)

| Type | Contenu | Exclusions absolues |
|---|---|---|
| **Journal technique** | `request_id`, route, code, durée, version | Corps, en-têtes d'auth, IP, reçus, `lookup_token`, enveloppes |
| **Journal d'audit** (staff) | acteur, action, cible, horodatage ; **chaîné** : `hash_n = H(hash_{n-1} ‖ entrée_n)` | Aucun contenu de dossier |
| **Alertes** | Pics de 4xx/5xx, échecs MFA, réutilisation de refresh token, tentatives sur `/admin` depuis la surface publique | — |

Rétention : technique 30 jours, audit 1 an. Tout cela se justifie dans la [PIA](12-vie-privee-et-conformite.md).

## 9. Durcissement (déploiement)

| Couche | Mesure |
|---|---|
| Conteneur | Image minimale (`python:3.x-slim`), utilisateur non-root, `read_only`, `cap_drop: ALL`, `no-new-privileges`, healthcheck, pas d'outils de debug |
| Secrets | Docker secrets / variables d'environnement hors dépôt ; `.env.example` sans valeur ; `gitleaks` en CI |
| Base | Non publiée ; rôle applicatif sans DDL ; rôle de migration séparé ; **RLS** `USING (establishment_id = current_setting('app.est')::uuid)` pour les rôles staff ; chiffrement disque du volume |
| Blobs | Volume dédié `0700`, propriétaire de l'utilisateur de l'API |
| Réseau | Admin sur port/hôte filtré (VPN ou liste blanche) ; Caddy gère TLS et renouvellement |
| Mises à jour | Dependabot/Renovate, `pip-audit`, `trivy` sur l'image |
| Docs d'API | `/docs` et `/openapi.json` **désactivés en production** |
| Erreurs | Gestionnaire global ; en cas de doute **refus** (échec fermé) |
| Horloge | NTP ; tolérance TOTP bornée |

## 10. Gestion des conditions exceptionnelles (A10:2025)

Chaque cas d'usage définit explicitement : entrée invalide → 422 générique ; base indisponible → 503 sans détail ; échec d'audit → **l'action est annulée** (pas d'action staff sans trace) ; échec de vérification PoW/MFA → refus. Aucun `except` large silencieux. Test : injection de pannes (base coupée, disque plein) vérifiant l'absence de fuite et d'action partielle.
