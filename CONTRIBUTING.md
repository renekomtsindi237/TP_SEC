# Contribuer à Sentinelle

Bienvenue dans l'équipe C. Ce guide rend la collaboration prévisible : tout le monde sait où écrire, comment relire, quand fusionner.

## 1. Avant de commencer

1. Lire le [README](README.md), puis [01](docs/01-contexte-et-exigences.md), [02](docs/02-modele-de-menace.md) et [03](docs/03-architecture.md).
2. Lire la section de votre rôle dans [09](docs/09-plan-implementation.md#1-rôles-proposés).
3. Prendre une tâche du backlog ; la mettre « en cours » avant de coder.

## 2. Règles d'or

- **Pas de cryptographie maison.** Toute opération de clé passe par `core/crypto` (mobile) ou `infrastructure/security` (backend).
- **Aucun secret dans Git**, même « temporaire » (clé, jeton, mot de passe, certificat privé).
- **Jamais de journalisation** de corps de requête, jeton, reçu, enveloppe, IP.
- **Échec fermé** : en cas de doute, refuser.
- **Aucune méthode de dépôt sans portée** (`scope` / `establishment_id`).
- **Le client n'est jamais une frontière de confiance** : tout contrôle est refait côté serveur.

## 3. Branches et commits

- `main` protégée. Branches courtes : `feat/BE-03-cases`, `fix/MB-05-flag-secure`, `docs/adr-013`.
- Commits **conventionnels** : `feat:`, `fix:`, `docs:`, `test:`, `refactor:`, `chore:`, `security:`.
- Une PR = une intention, idéalement < 400 lignes.

## 4. Pull request : liste de contrôle

```
- [ ] La CI est verte (lint, tests, bandit/semgrep, pip-audit, gitleaks, flutter analyze)
- [ ] Tests ajoutés ou mis à jour (dont un test négatif : « ça doit être refusé »)
- [ ] Aucun secret, aucune donnée réelle
- [ ] Aucun log de donnée sensible
- [ ] Touche une frontière de confiance ? Registre des risques / modèle de menace mis à jour
- [ ] Touche `core/crypto`, l'authentification ou l'autorisation ? Relue par une 2e personne
- [ ] Documentation / ADR mis à jour si une décision change
```

## 5. Revue de code (grille rapide)

| Question | |
|---|---|
| L'entrée est-elle validée (type, longueur, format) ? | |
| Que se passe-t-il si cela échoue ? Y a-t-il fuite d'information ? | |
| Qui peut appeler ce code, avec quelle autorisation ? | |
| Quelles données traversent cette frontière ? Sont-elles chiffrées ? | |
| Ce changement ajoute-t-il une dépendance ? Est-elle justifiée et verrouillée ? | |
| Peut-on le tester sans réseau ni base réelle ? | |

## 6. Style et outils

- **Python** : `ruff`, `mypy --strict`, `pytest`. Types partout, pas de `Any` sans justification.
- **Dart** : `flutter analyze` strict, `dart format`. Pas de `print`/`debugPrint` en release.
- **Structure** : respecter la règle de dépendance ([03 §3](docs/03-architecture.md#3-backend--architecture-hexagonale)).
- **Langue** : documentation en français ; identifiants de code en anglais.

## 7. Environnement local (cible)

```bash
# backend + base + proxy
docker compose -f deploy/docker-compose.yml up --build

# tests backend
cd backend && pytest -q

# mobile (élève)
cd mobile && flutter run -t lib/main_student.dart --flavor student
```

*(Ces commandes seront valides une fois l'étape S0 terminée.)*

## 8. Signaler une vulnérabilité

Vous trouvez une faille dans notre propre code ? Ouvrez une **issue privée** ou prévenez l'équipe directement ; ne la décrivez pas dans un canal public avant correction. Ajoutez une entrée au registre des risques.

## 9. Communication

- Décisions structurantes → **ADR** ([13](docs/13-decisions-adr.md)).
- Point de synchronisation court à chaque étape (S0 à S4) : *qu'ai-je fait, qu'est-ce qui me bloque, de quoi ai-je besoin*.
- Le lien du code, les rôles et la répartition des tâches doivent rester à jour dans le plan.
