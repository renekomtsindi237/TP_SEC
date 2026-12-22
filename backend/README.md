# Serveur Sentinelle (Bloc 3)

Le serveur reçoit, conserve et transmet des données **chiffrées** et décide qui peut faire quoi. Il ne lit jamais un message. Le contrat des points d'accès est dans [openapi.json](openapi.json) et dans [docs/16-livraison-blocs-2-3.md](../docs/16-livraison-blocs-2-3.md).

## Lancer

```bash
pip install -r requirements-dev.txt
python -m pytest                      # 124 tests

cp .env.example .env                  # remplir les trois secrets (32 caractères minimum, distincts)
python -m app.cli create-admin admin@exemple.org     # mot de passe demandé, secret TOTP affiché une fois
uvicorn app.main:create_app --factory --port 8000 --no-access-log
```

Sans les trois secrets, le serveur refuse de démarrer. `/docs` et `/openapi.json` sont désactivés sauf `SENTINELLE_ENABLE_DOCS=1`.

Base de démonstration prête à l'emploi (établissement, référent actif, clé de test) : `python tools/seed_demo.py`. Ce script affiche des secrets : démonstration et tests uniquement.

## Trois surfaces séparées

| Surface | Préfixe | Qui | Jeton |
|---|---|---|---|
| Élève | `/v1/public` | anonyme, accès par reçu : `Authorization: Case <case_id>.<lookup_token>` | aucun compte |
| Référent | `/v1/referent` | personnel d'un établissement | JWT, audience `referent`, clé propre |
| Administration | `/v1/admin` | administrateur | JWT, audience `admin`, autre clé |

Aucune route n'est partagée. Un jeton d'une surface est rejeté sur les autres. Les réponses de l'administration n'ont **aucun champ de contenu** (le type de réponse ne les contient pas) : l'administrateur voit des établissements, des comptes, des agrégats et le journal d'audit.

## Ce qui est en place

| Exigence | Mise en œuvre | Test |
|---|---|---|
| Un référent ne voit que son établissement, refus uniforme | dépôt à portée obligatoire, 404 identique que le dossier existe ou non | `test_authorization_matrix.py` |
| Élève limité à son dossier | jeton de reçu haché (SHA-256), comparaison à temps constant | idem |
| Mot de passe et MFA | Argon2id, TOTP obligatoire, fenêtre ±1, anti-rejeu, verrouillage progressif | `test_staff_auth.py` |
| Jetons | accès 10 min, refresh opaque avec rotation et détection de réutilisation (famille révoquée), durée absolue 12 h | idem |
| Anti-abus | limite de débit par IP hachée (sel quotidien, mémoire), preuve de travail à usage unique, JSON ≤ 64 Ko, pièce jointe ≤ 25 Mo, quota 100 Mo par dossier | `test_public_and_abuse.py` |
| Journal d'audit sans contenu | chaîné par hachage, écrit dans la même transaction que l'action (si l'audit échoue, l'action est annulée) | `test_admin_audit_zk.py` |
| Aucune lecture du contenu | un marqueur clair n'existe ni en base, ni dans les fichiers, ni dans les réponses | `test_server_never_sees_plaintext` |
| Injection, traversée de chemin | requêtes paramétrées, noms de fichiers UUID générés, schémas stricts `extra=forbid` | `test_sql_injection_payloads_are_inert`, `test_blob_path_traversal_and_injection` |
| Métadonnées minimales | horodatages arrondis à l'heure, aucune IP stockée, pas de journal d'accès | `test_timestamps_are_rounded_to_the_hour` |
| En-têtes, erreurs | en-têtes de sécurité, `problem+json` générique, pas de bannière serveur, échec fermé | `test_security_headers_and_no_server_banner`, `test_unexpected_error_is_closed_and_generic` |

## Limites connues

- **SQLite par défaut.** Les documents prévoient PostgreSQL avec sécurité par ligne (RLS). Le code passe par SQLAlchemy et devrait fonctionner sur PostgreSQL, mais cela n'a pas été essayé. La protection repose sur le dépôt à portée obligatoire, pas sur la base.
- **TLS non géré ici.** Il se termine devant le serveur (Caddy, nginx, tunnel). L'épinglage de clé est à ajouter côté application quand le certificat de démonstration existera.
- **Limiteur de débit en mémoire**, par processus : plusieurs instances ne partagent pas les compteurs. Derrière un proxy, l'adresse vue est celle du proxy tant que l'en-tête de transfert n'est pas configuré.
- **Une clé publique par établissement.** La rotation de la clé du référent n'est pas implémentée. Un second référent doit activer son compte avec la même clé (409 sinon).
- **Pas de purge automatique** des dossiers (rétention) ni des invitations expirées.
- **Dockerfile et docker-compose non testés** (Docker n'a pas été lancé ici).
- Le temps de réponse n'est pas strictement égalisé entre « existe » et « n'existe pas » ; seule la comparaison du jeton est à temps constant.
