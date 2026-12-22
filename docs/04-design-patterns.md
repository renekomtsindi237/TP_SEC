# 04 — Design patterns et principes d'ingénierie

Règle d'équipe : **un pattern n'entre dans le code que s'il résout un problème nommé**, de préférence de sécurité. Les extraits ci-dessous sont des esquisses de conception, pas du code livré.

## 1. Principes (SOLID et au-delà)

| Principe | Application concrète |
|---|---|
| **S**ingle responsibility | Un cas d'usage = une classe (`PostMessage`, `ChangeStatus`) |
| **O**pen/closed | Nouveau déguisement ou nouvelle suite crypto = nouvelle classe, sans toucher l'existant (*Strategy*) |
| **L**iskov | `LocalPrivateBlobStore` et un futur `S3BlobStore` honorent le même contrat de port |
| **I**nterface segregation | Ports étroits : `CaseReader` ≠ `CaseWriter` (un routeur public n'a pas besoin d'écrire un audit) |
| **D**ependency inversion | Le domaine définit les ports ; l'infrastructure les implémente (voir [03](03-architecture.md#3-backend--architecture-hexagonale)) |
| *Least privilege* | Chaque dépendance injectée expose le minimum |
| *Fail-safe defaults* | Toute policy refuse par défaut |
| *Defense in depth* | Autorisation en 3 couches (policy, dépôt, RLS) |
| *Secure by default* | Configuration par défaut = la plus restrictive |
| *Don't trust the caller* | Chaque couche revalide ses entrées |

## 2. Catalogue

### Backend

| Pattern | Où | Problème résolu | Bénéfice sécurité |
|---|---|---|---|
| **Hexagonal / Ports & Adapters** | Toute l'application | Couplage au framework et à la base | Le domaine se teste sans HTTP ni SQL ; les règles d'accès sont isolées |
| **Repository** | `CaseRepository`, `StaffRepository` | Éparpillement du SQL | **Portée imposée** : chaque méthode exige `establishment_id`, impossible d'oublier le filtre (anti-IDOR) |
| **Unit of Work** | `unit_of_work.py` | Écritures partielles | Atomicité : dossier + premier message + audit ensemble ou rien (intégrité) |
| **Dependency Injection** | `Depends(...)` FastAPI | Dépendances globales cachées | Remplacement par des doubles en test ; surface d'auth centralisée |
| **Policy (Specification)** | `CasePolicy.can_read(user, case)` | Règles d'accès dispersées | Un seul endroit audité pour A01 Broken Access Control |
| **State** | `Case.status` + table de transitions | `if` imbriqués | Transitions illégales impossibles ; échec fermé |
| **Command / Use Case** | `application/use_cases/*` | Logique dans les routeurs | Un point d'entrée par intention, journalisable, testable |
| **Domain Events + Observer** | `CaseCreated`, `StatusChanged` → `AuditSink` | Journalisation éparpillée | Audit systématique sans polluer la logique (A09) |
| **Chain of Responsibility** | Middlewares : corrélation → taille max → limite de débit → en-têtes → auth | Contrôles oubliés | Ordre fixe, chaque maillon peut refuser |
| **Strategy** | `PasswordHasher`, `PowVerifier`, `BlobStore` | Variantes d'algorithmes | Agilité cryptographique : changer de paramètres Argon2 sans refonte |
| **Factory** | `TokenFactory` (jetons par audience) | Création incohérente | Impossible d'émettre un jeton `referent` avec la clé `admin` |
| **Adapter** | `Argon2Hasher`, `PyOtpTotp` | Dépendance directe à une lib | Remplacement/maj d'une lib vulnérable localisé (A03) |
| **Facade** | `AuditService`, `AuthService` | API interne complexe | Surface réduite et auditée |
| **Template Method** | Gestion d'erreur commune des routeurs | Duplication | Aucune route ne peut « oublier » le masquage d'erreur |
| **Null Object** | `NullAuditSink` en test | Conditions `if audit:` | Pas de chemin « sans audit » en production |
| **Decorator** | `@rate_limited`, `@requires_role` | Contrôles transverses | Déclaratif, visible en revue de code |

### Mobile

| Pattern | Où | Problème résolu | Bénéfice sécurité |
|---|---|---|---|
| **Facade** | `CryptoFacade` | Appels libsodium dispersés | **Un seul endroit** manipule des clés ; revue de sécurité ciblée |
| **Strategy** | `UnlockStrategy` (code, motif, contrainte), `DisguiseStrategy` (Calculatrice, Notes) | Variantes de furtivité | Ajout d'un déguisement sans toucher au coffre |
| **State** | `VaultState` : Locked → Unlocked → Panic | États implicites | Aucun écran du coffre atteignable en état `Locked` |
| **Command** | `PanicCommand` (quitter, effacer) | Actions d'urgence éparpillées | Un seul chemin d'effacement, testé |
| **Observer / Streams** | Cycle de vie appli (pause) → verrouillage auto | Coffre ouvert en arrière-plan | Verrouillage et vidage mémoire sur `paused` |
| **Repository** | `ReportRepository` (API) | Accès réseau dans l'UI | Jamais de clair persisté par erreur |
| **Interceptor (Decorator)** | Intercepteurs Dio : PoW, jeton, masquage d'erreurs | Réseau incohérent | Épinglage et erreurs génériques partout |
| **Proxy** | `SecureVault` devant Keystore | Accès direct au stockage | Toute lecture de secret passe par un contrôle d'état |
| **Builder** | `EnvelopeBuilder` | Enveloppes mal formées | Le remplissage et l'AAD ne peuvent pas être omis |
| **Adapter** | Plateforme (canal natif alias, FLAG_SECURE) | Code natif dispersé | Surface native minimale et auditée |

## 3. Esquisses

### 3.1 Dépôt à portée imposée (anti-IDOR)

```python
# domain/ports/case_repository.py
class CaseRepository(Protocol):
    async def get_for_referent(self, case_id: CaseId, scope: EstablishmentId) -> Case | None: ...
    async def list_for_referent(self, scope: EstablishmentId, status: Status | None, cursor: Cursor | None) -> Page[CaseSummary]: ...
    async def get_for_student(self, case_id: CaseId, lookup: LookupToken) -> Case | None: ...  # compare des hachages à temps constant
```

Il n'existe **aucune** méthode `get(case_id)` sans portée. Impossible d'écrire un IDOR « par distraction » : l'interface ne le permet pas.

### 3.2 Policy

```python
class CasePolicy:
    def can_read(self, actor: StaffActor, case: Case) -> bool:
        return actor.role is Role.REFERENT and actor.establishment_id == case.establishment_id
    def can_transition(self, actor: StaffActor, case: Case, target: Status) -> bool:
        return self.can_read(actor, case) and case.status.allows(target)
```

Les cas d'usage appellent la policy ; un échec produit un **404 uniforme**, jamais un 403 (pas d'oracle d'existence).

### 3.3 Machine à états

```python
class Status(Enum):
    SUBMITTED = ...
    def allows(self, target): return target in _TRANSITIONS.get(self, frozenset())
```

La table `_TRANSITIONS` est testée exhaustivement (propriété : toute paire non listée est refusée).

### 3.4 Façade crypto (mobile)

```dart
abstract interface class CryptoFacade {
  Future<Receipt> newReceipt();
  Future<Envelope> sealToReferent(Receipt r, Uint8List plaintext, CaseContext ctx);
  Future<Uint8List> openFromReferent(Receipt r, Envelope e, CaseContext ctx);
  Stream<Uint8List> sealAttachment(Stream<List<int>> source, FileKey key);
  Future<void> wipe(); // détruit les clés → crypto-effacement
}
```

Seul ce module importe la bibliothèque libsodium : une règle de lint (`import_restriction`) l'impose.

## 4. Anti-patterns à éviter (revue de code)

| Anti-pattern | Pourquoi c'est interdit ici |
|---|---|
| Accès au dépôt sans portée | IDOR |
| `except Exception: pass` | Échec ouvert (A10) |
| Clé ou secret en dur / dans le dépôt | A02, A04 |
| Journaliser un corps de requête | Fuite de métadonnées (A09) |
| Écrire un clair en cache, fichier temporaire, SharedPreferences | M9 Insecure Data Storage |
| Générer de l'aléa avec `Random()`/`random` | Utiliser `Random.secure()`/`secrets`/libsodium |
| Comparer des secrets avec `==` | Utiliser une comparaison à temps constant |
| « Désactiver temporairement » la validation TLS pour la démo | Faille en production ; utiliser un certificat épinglé de démo |
| Dépendance non épinglée | A03 supply chain |
