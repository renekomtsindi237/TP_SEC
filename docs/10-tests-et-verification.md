# 10 — Tests et vérification

Principe du cours : le pentest sert à **trouver les failles avant l'attaquant**. Nous attaquons donc **notre propre application** (boîte blanche en interne, puis boîte grise en répétition). Tout test d'attaque se fait **uniquement sur notre environnement local**.

## 0. État réellement obtenu (23 décembre 2026)

| Vérification | Résultat |
|---|---|
| Tests serveur (`pytest`) | **156 réussis** (autorisations, jetons, entrées hostiles, rotation des clés, alertes) |
| Tests mobiles (`flutter test`) | **136 réussis**, 3 ignorés ; `flutter analyze` sans avertissement ; dont l'épinglage (faux serveur refusé) |
| Tests du chiffrement du navigateur | **7 réussis** (vecteurs communs, trousseau de clés par époque) |
| Parcours de rotation dans un vrai navigateur | **16 contrôles sur 16**, aucune erreur CSP |
| 28 attaques sur le serveur en marche | **28 sur 28 repoussées** ([19](19-essais-attaque.md)) |
| `pip-audit` | 0 vulnérabilité connue (14 trouvées dans Starlette avant mise à jour) |
| `bandit` (niveau moyen et plus) | aucun résultat |
| Essai sur téléphone réel (Redmi Note 13 Pro) et BlueStacks | parcours élève complet, fuite EXIF trouvée puis corrigée |

**Pas fait** : audit externe, `trivy` sur les images, SBOM, test d'intrusion de l'infrastructure AWS, test d'épinglage derrière un proxy d'entreprise. Détail OWASP : [21](21-owasp-top10-2017-2025.md).

## 1. Pyramide de tests

| Niveau | Cible | Outils | Seuil |
|---|---|---|---|
| Unitaires | Domaine (états, policies), crypto | `pytest`, `hypothesis` (propriétés) ; `flutter_test` | ≥ 80 % domain/application |
| Intégration | API + base réelle | `pytest` + `httpx` + PostgreSQL de test (Docker) | Tous les endpoints |
| Contrat | OpenAPI ↔ clients | `schemathesis` | 0 divergence |
| Sécurité | Autorisation, auth, injection, upload | scripts + `sqlmap` + Burp | Tous verts avant gel |
| Mobile | Manifeste, stockage, captures, APK | `adb`, JADX, MobSF, `apktool` | Checklist §4 |
| E2E | Parcours de démo | `integration_test` Flutter | Rejoué avant la démo |

## 2. Matrice d'autorisation automatisée

Un test **paramétré** : une ligne = une combinaison (acteur × ressource × action → statut attendu). Extrait :

| ID | Acteur | Action | Attendu |
|---|---|---|---|
| T-IDOR-01 | Élève A avec le jeton de A | Lire dossier de B | 404 |
| T-IDOR-02 | Référent établissement 1 | Lire dossier de l'établissement 2 | 404 (corps et durée identiques à un dossier inexistant) |
| T-IDOR-03 | Référent | Changer le statut d'un dossier d'un autre établissement | 404, aucun changement en base |
| T-JWT-01 | Jeton expiré | Toute route staff | 401 |
| T-JWT-02 | Jeton `alg: none` / signature altérée | Toute route staff | 401 |
| T-JWT-03 | Jeton **referent** | Route `/admin` | 404/401, jamais 200 |
| T-AUTH-01 | 6 mots de passe faux | Login | Verrouillage progressif ; message identique |
| T-AUTH-02 | Login compte inexistant vs existant | Login | Réponse **et durée** indiscernables |
| T-AUTH-03 | Réutilisation d'un refresh token | Refresh | Famille révoquée |
| T-AUTH-04 | TOTP rejoué | MFA | Refus |
| T-ENUM-01 | `GET /cases/{uuid inconnu}` vs interdit | Public/Référent | Strictement identique |
| T-ADM-01 | Réponse admin | Inspection du schéma | Aucun champ `envelope`, `client_pub`, blob |

## 3. Attaques à rejouer sur notre app (reliées aux modules du cours)

| Module | Attaque | Outil | Résultat attendu |
|---|---|---|---|
| 4 Collecte d'infos | Énumération de chemins, en-têtes, méthodes | `dirb`, `nikto`, `curl -I`, `curl -X OPTIONS/TRACE/PUT` | Rien d'utile ; `TRACE`/`PUT` refusés ; pas de `Server` |
| 5 Fichiers | Path traversal sur `blob_id` (`../../etc/passwd`) | `curl`, Burp | 404, validation d'UUID |
| 5 Upload | Blob géant, faux `Content-Type`, nom piégé | `curl`, Burp | Rejet taille ; nom ignoré ; stocké opaque |
| 6 Commandes | Charges `;`, `|`, `$()` dans tous les champs | Burp Intruder | Aucun effet |
| 7 SQLi | In-band, booléenne, temporelle sur tous les paramètres (`case_id`, `after`, `status`, `cursor`) | `sqlmap`, Burp | Aucune injection ; requêtes paramétrées |
| 8 Authentification | Force brute login, énumération de comptes | `hydra`/script | Verrouillage ; réponses uniformes |
| 9 XSS | `<script>` dans noms d'établissement, statuts, champs admin | Burp | Échappé/rejeté |
| 10 Sessions/CSRF | Requêtes forgées depuis une page tierce | Page HTML locale | Impossible (jeton en en-tête) |
| 12 Mobile | Décompilation de l'APK | **JADX**, `apktool`, `strings` | Pas de secret, URL minimales, code obfusqué |

**Livrable** : un rapport d'une page « Ce que nous avons attaqué, ce qui a tenu, ce que nous avons corrigé » avec 4 à 6 captures. C'est très convaincant devant un jury de chercheurs.

## 4. Tests mobiles

| ID | Test | Procédure | Attendu |
|---|---|---|---|
| T-MOB-01 | Calculatrice exacte | `integration_test` | Résultats corrects, y compris cas limites |
| T-MOB-02 | Mauvais code | Saisir 100 codes | Jamais d'erreur spécifique ; verrouillage progressif |
| T-MOB-03 | Capture d'écran | Dans le coffre | Écran noir/refus |
| T-MOB-04 | Récents | Ouvrir le sélecteur d'apps depuis le coffre | Vignette vide |
| T-MOB-05 | Sauvegarde | `adb backup` | Archive vide |
| T-MOB-06 | Journaux | `adb logcat` pendant usage complet | Aucun contenu, reçu, jeton |
| T-MOB-07 | Fichiers | `adb shell run-as` (build debug) après usage | Aucun clair ; **après effacement** : aucune donnée utile |
| T-MOB-08 | Presse-papiers | Tenter copier/coller | Désactivé |
| T-MOB-09 | Notifications | Recevoir une réponse | Aucune notification côté élève |
| T-MOB-10 | Quitter vite | Chronométrer | < 300 ms ; coffre absent de la pile |
| T-MOB-11 | Trafic | `mitmproxy` avec CA utilisateur | Connexion refusée (épinglage) |
| T-MOB-12 | Manifeste | `apktool d` + lecture | `allowBackup=false`, pas de `debuggable`, composants exportés minimaux |
| T-MOB-13 | Analyse automatique | MobSF | Aucun finding critique non justifié |
| T-MOB-14 | Rétro-ingénierie | JADX | Aucun secret/clé/URL parlante |

## 5. Tests de cryptographie

Voir [05 §10](05-cryptographie.md#10-vérification-de-la-cryptographie). Ajouter un **test de non-régression de format** : un vecteur de test (message, clés fixes, nonce fixe en test uniquement) vérifié dans les deux clients pour éviter qu'une mise à jour de bibliothèque ne casse silencieusement l'interopérabilité.

## 6. Test « zero-knowledge » (la démo reine)

1. Créer un signalement `"Marc me frappe dans les vestiaires"`.
2. Sur le serveur : `SELECT encode(envelope,'hex') FROM messages;` → octets illisibles.
3. `grep -R "Marc" /var/lib/postgresql /blobs /var/log` → **zéro résultat**.
4. Côté référent : le message se déchiffre.

## 7. Analyse statique et chaîne d'approvisionnement (CI)

| Outil | Rôle |
|---|---|
| `ruff`, `mypy --strict` | Qualité et typage Python |
| `bandit`, `semgrep` | SAST (injections, `subprocess`, crypto faible) |
| `pip-audit`, `dart pub outdated` / `osv-scanner` | Vulnérabilités connues |
| `gitleaks` | Secrets dans l'historique |
| `trivy` | Image Docker |
| `flutter analyze` + règle d'import restreignant libsodium à `core/crypto` | Qualité Dart |
| Génération SBOM (`cyclonedx`) | Traçabilité |

## 8. Checklist « avant la démo » (porte S3)

- [ ] `docker compose up` démarre tout sans intervention
- [ ] Matrice d'autorisation : 100 % verte
- [ ] APK **release** signé installé sur le téléphone de démo (pas debug)
- [ ] `FLAG_SECURE` actif ; `allowBackup=false`
- [ ] Données de démo réinitialisées, comptes de démo documentés
- [ ] Preuves (captures `sqlmap`, JADX, `SELECT`) prêtes dans le dossier de présentation
- [ ] Vidéo de secours de 90 s enregistrée
- [ ] Batterie, câble, hotspot, adaptateur HDMI/écran déporté
- [ ] Aucun secret ni jeton réel dans le dépôt
- [ ] Le lien du code est ouvert et accessible au jury
