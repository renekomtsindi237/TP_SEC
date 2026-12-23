# 03 — Architecture

## 1. Contexte système (C4 niveau 1)

```mermaid
flowchart LR
    El(["Élève"]) --> S["Sentinelle"]
    Re(["Référent"]) --> S
    Ad(["Administrateur"]) --> S
    S -. "e-mail d'invitation (sans contenu)" .-> SMTP["Service e-mail"]
    Ha(["Harceleur"]) -. "tente d'intercepter / d'accéder" .-> S
```

## 2. Conteneurs (C4 niveau 2)

```mermaid
flowchart TB
    subgraph Clients["Flutter : une base de code, trois points d'entrée"]
        ST["student : calculatrice + coffre"]
        RF["referent : boîte de dossiers"]
        AD["admin : console (web ou mobile)"]
    end
    subgraph Edge["Bord"]
        CD["Caddy : TLS, HSTS, en-têtes, limite de corps"]
    end
    subgraph Back["FastAPI (3 routeurs séparés)"]
        PUB["/v1/public"]
        REF["/v1/referent"]
        ADM["/v1/admin"]
    end
    PG[("PostgreSQL")]
    FS[("Stockage de blobs privé")]
    ST --> CD
    RF --> CD
    AD --> CD
    CD --> PUB
    CD --> REF
    CD -. "allowlist IP / VPN" .-> ADM
    PUB --> PG
    REF --> PG
    ADM --> PG
    PUB --> FS
    REF --> FS
```

**Séparation des surfaces.** Trois routeurs, trois audiences JWT (`aud`), trois clés de signature, trois jeux de dépendances. L'API admin n'est **pas** exposée sur l'entrée publique : elle écoute sur un autre hôte/port filtré (VPN ou liste blanche d'IP).

## 3. Backend : architecture hexagonale

```
backend/app/
├── domain/                 # Règles métier pures. Aucune dépendance framework.
│   ├── entities/           # Case, Message, Establishment, StaffUser, Blob
│   ├── value_objects/      # CaseId, LookupToken, Fingerprint, Envelope, Status
│   ├── events/             # CaseCreated, MessagePosted, StatusChanged…
│   ├── policies/           # CasePolicy, StaffPolicy (qui peut faire quoi)
│   ├── ports/              # Interfaces : CaseRepository, BlobStore, Clock, AuditSink…
│   └── errors.py           # Erreurs métier typées
├── application/            # Cas d'usage (un fichier = une intention)
│   ├── use_cases/          # CreateCase, PostMessage, ListCases, ChangeStatus, InviteReferent…
│   ├── dto.py              # Commandes/requêtes internes
│   └── unit_of_work.py
├── infrastructure/         # Adaptateurs
│   ├── db/                 # SQLAlchemy 2, dépôts, Alembic, RLS
│   ├── blobs/              # LocalPrivateBlobStore (S3/MinIO plus tard)
│   ├── security/           # Argon2id, JWT, TOTP, PoW, comparaison à temps constant
│   ├── audit/              # Journal chaîné par hachage
│   └── clock.py
├── api/                    # Couche de présentation
│   ├── public/ referent/ admin/   # Routeurs + schémas Pydantic par surface
│   ├── deps.py             # Injection : session, utilisateur, policies
│   ├── middleware.py       # En-têtes, limite de débit, taille, corrélation sans PII
│   └── errors.py           # Gestionnaire global → problem+json générique
└── core/config.py          # Pydantic Settings, secrets via env/Docker secrets
```

**Règle de dépendance** : `api → application → domain ← infrastructure`. Le domaine ne connaît ni FastAPI ni SQLAlchemy. Test : un script CI échoue si `domain/` importe `fastapi` ou `sqlalchemy`.

**Pourquoi c'est de la sécurité et pas du style** : la règle d'accès « un référent ne voit que son établissement » vit dans le **domaine** (une policy) *et* dans le **dépôt** (requête toujours portée par établissement) *et* dans la **base** (RLS). Trois couches indépendantes : une erreur de routeur ne suffit pas à fuiter.

## 4. Mobile : architecture en couches (Clean + Riverpod)

```
mobile/lib/
├── main_student.dart  main_referent.dart  main_admin.dart   # points d'entrée (flavors)
├── core/
│   ├── crypto/          # CryptoFacade (libsodium), Envelope, Padding, KeySchedule
│   ├── storage/         # SecureVault (Keystore), EphemeralStore (mémoire)
│   ├── network/         # client HTTP épinglé sur les racines Let's Encrypt (`pinned_client.dart`) + intercepteurs (PoW, auth, retry sans fuite)
│   ├── security/        # PanicController, ScreenGuard (FLAG_SECURE), RootSignals
│   └── di/              # Providers Riverpod
├── features/
│   ├── disguise/        # Calculatrice, UnlockStrategy, AliasSwitcher
│   ├── report/          # Création, pièces jointes, reçu
│   ├── chat/            # Fil bidirectionnel
│   ├── panic/           # Quitter vite, effacement
│   ├── referent_inbox/  # Liste, détail, réponse, statut
│   └── admin_console/   # Établissements, invitations, stats
└── design_system/       # Tokens issus de Stitch, composants
```

**Règle** : `presentation → domain (use cases) → data (repositories) → core`. Aucune écriture de clair sur disque ; le clair n'existe qu'en mémoire (`EphemeralStore`) et est écrasé à la sortie du coffre.

## 5. Modèle de données serveur

```mermaid
erDiagram
    ESTABLISHMENT ||--o{ STAFF_USER : emploie
    ESTABLISHMENT ||--o{ CASE : reçoit
    CASE ||--o{ MESSAGE : contient
    CASE ||--o{ BLOB : référence
    STAFF_USER ||--o{ REFRESH_TOKEN : détient
    STAFF_USER ||--o{ AUDIT_LOG : produit

    ESTABLISHMENT {
        uuid id PK
        text name
        bytea join_code_hash
        bytea referent_pubkey
        text key_fingerprint
        timestamptz created_at
    }
    STAFF_USER {
        uuid id PK
        uuid establishment_id FK
        text role
        text email
        text password_hash
        bytea totp_secret_enc
        bytea pubkey
        text status
    }
    CASE {
        uuid id PK
        uuid establishment_id FK
        bytea lookup_hash
        bytea client_pubkey
        text status
        timestamptz created_hour
        timestamptz updated_hour
        timestamptz expires_at
    }
    MESSAGE {
        uuid id PK
        uuid case_id FK
        int seq
        text direction
        bytea envelope
        timestamptz created_hour
    }
    BLOB {
        uuid id PK
        uuid case_id FK
        text storage_key
        int size_bytes
        bytea ciphertext_sha256
    }
    REFRESH_TOKEN {
        uuid id PK
        uuid user_id FK
        uuid family_id
        bytea token_hash
        timestamptz expires_at
        bool revoked
    }
    AUDIT_LOG {
        bigint id PK
        uuid actor_id
        text action
        text target
        timestamptz ts
        bytea prev_hash
        bytea hash
    }
```

Points de conception :
- **Aucune colonne en clair pour un contenu** : `envelope` et blobs sont des octets opaques.
- **Pas d'identifiant d'élève** : le dossier n'a que `lookup_hash` (hachage SHA-256 d'un secret à 128 bits).
- **Horodatages arrondis à l'heure** (`*_hour`) pour limiter la corrélation.
- `ciphertext_sha256` : intégrité du blob de bout en bout (vérifiée par le référent via l'enveloppe, pas par confiance au serveur).
- Aucune clé étrangère ne relie un dossier à un utilisateur : il n'y en a pas.

## 6. Cycle de vie d'un dossier (patron *State*)

```mermaid
stateDiagram-v2
    [*] --> SUBMITTED : création (élève)
    SUBMITTED --> ACKNOWLEDGED : référent accuse réception
    ACKNOWLEDGED --> IN_PROGRESS : prise en charge
    IN_PROGRESS --> RESOLVED : clôture
    RESOLVED --> IN_PROGRESS : réouverture
    RESOLVED --> ARCHIVED : rétention atteinte
    ARCHIVED --> PURGED : suppression définitive
    SUBMITTED --> WITHDRAWN : retrait par l'élève
    ACKNOWLEDGED --> WITHDRAWN : retrait par l'élève
    IN_PROGRESS --> WITHDRAWN : retrait par l'élève
    WITHDRAWN --> PURGED
```

Toute transition non listée lève `IllegalTransition` (échec fermé). Les transitions sont portées par l'entité `Case`, pas par le routeur.

## 7. Séquence nominale : création d'un signalement

```mermaid
sequenceDiagram
    autonumber
    actor E as Élève
    participant M as App élève
    participant API as API publique
    participant DB as Base chiffrée
    E->>M: code secret puis "="
    M->>API: GET bundle(code établissement)
    API-->>M: clé publique référent + empreinte (+ difficulté PoW)
    M->>M: génère reçu 128 bits, dérive clés dossier
    M->>M: chiffre message (XChaCha20-Poly1305), remplit à un palier
    M->>M: résout la preuve de travail
    M->>API: POST /cases {lookup_token, client_pub, envelope, pow}
    API->>DB: INSERT (hash du lookup, enveloppe opaque)
    API-->>M: 201 {case_id}
    M-->>E: reçu secret affiché une fois (optionnel)
```

## 8. Déploiement

```mermaid
flowchart LR
    Net((Internet)) --> Caddy
    subgraph Docker["Réseau Docker interne"]
        Caddy --> API["api : uvicorn, non-root, FS en lecture seule"]
        API --> PG[("postgres : non exposé")]
        API --> Vol[("volume blobs 0700")]
    end
    Adm(["Admin via VPN"]) -.-> API2["api-admin : port filtré"]
```

Durcissement : conteneur non-root, `read_only: true`, `cap_drop: [ALL]`, `no-new-privileges`, secrets via Docker secrets, base non publiée, migrations avec un rôle distinct du rôle applicatif (principe du moindre privilège). Détail : [07](07-api-et-securite-backend.md#9-durcissement-déploiement).
