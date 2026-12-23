# 17 — Essai complet : Docker + BlueStacks

Écrit pour : l'équipe, pour répéter la démonstration des Blocs 1, 2 et 3 sur un poste Windows.

## 1. Ce que Docker démarre

| Service | Rôle | Adresse |
|---|---|---|
| `api` | Serveur FastAPI (Bloc 3). Au premier démarrage : secrets aléatoires, base, établissement, référent et administrateur de démonstration. | `0.0.0.0:8000` |
| `console` | Serveur web du **Bloc 4** : sert l'espace du référent (le déchiffrement se fait dans le navigateur, [18](18-espace-referent.md)) et la page d'administration `/admin` (établissements, invitations, statistiques, journal d'audit). | `http://localhost:8080` (poste local seulement) |

Les deux conteneurs tournent sans droits (`cap_drop: ALL`, système de fichiers en lecture seule, utilisateur non root). Les données sont dans le volume `sentinelle_data` (`docker compose down -v` remet tout à zéro).

**Limite assumée.** Le fichier `/data/demo.json` contient la clé privée du référent de démonstration, que le mode démonstration (`DEMO_MODE=1`) charge **dans le navigateur** par un bouton. En production, la clé est créée dans le navigateur du référent à l'activation et ne quitte jamais son appareil. Le conteneur web, lui, ne lit pas cette clé et ne déchiffre rien (test `test_console_never_loads_the_referent_private_key`).

## 2. Lancer

```powershell
powershell -ExecutionPolicy Bypass -File scripts\bluestacks.ps1
```

Le script démarre Docker, compile l'APK de débogage avec l'adresse du PC (`API_URL`), l'installe dans BlueStacks par adb, puis affiche le **code d'établissement** et l'**empreinte** à comparer. Options : `-Ip`, `-SkipInstall`, `-SkipDocker`.

Si l'installation par adb échoue : glisser `mobile\build\app\outputs\flutter-apk\app-debug.apk` dans la fenêtre BlueStacks. Si l'application n'atteint pas le serveur : ouvrir le port 8000 dans le pare-feu Windows (commande affichée par le script).

## 3. Scénario de recette

| # | Action | Résultat attendu | Vérifié sur BlueStacks |
|---|---|---|---|
| 1 | Premier lancement : choisir un code (ex. 4721) | Écran de configuration puis calculatrice | oui |
| 2 | Taper `4721` puis `=` | Le coffre s'ouvre | oui |
| 3 | Faire un signalement : code d'établissement + texte | Écran d'empreinte identique à celle du badge de l'espace référent | oui |
| 4 | « Elle correspond : envoyer » | Reçu de 26 caractères affiché | oui |
| 5 | Espace référent (bouton « compte de démonstration ») → ouvrir le dossier | Texte déchiffré dans le navigateur | oui |
| 6 | Espace référent → statut « en cours », répondre | Réponse (chiffrée par le navigateur) visible dans « Mon dossier » sur le téléphone, puce « En cours d'examen » | oui ([capture 21](captures/21-reponse-du-navigateur-sur-le-telephone.png)) |
| 7 | ✕ (sortie rapide) | Retour immédiat à la calculatrice | oui |
| 8 | Réglages → apparence « Notes » | Écran Notes crédible, icône et nom du lanceur changés | oui |
| 9 | Notes : taper `4721` dans Rechercher, valider | Le coffre s'ouvre ; un autre nombre = simple recherche | oui |
| 10 | Document texte (Document > Downloads) | Contenu lu dans l'application ; déchiffré à la demande dans l'espace référent | oui |
| 10b | Fichier son (.wav) | Lecteur dans l'application (0:03, revérifié après retrait de deux permissions) ; lecteur dans l'espace référent | oui |
| 10c | Photo, vidéo, voix (micro) | Image affichée, vidéo/audio lus | non (galerie et micro de l'émulateur vides) |
| 11 | Récupération par reçu sur un autre appareil | Dossier retrouvé | non (couvert par les tests automatisés) |
| 12 | Code de contrainte, effacement après N échecs, effacement total | Coffre leurre, remise à zéro | non (couvert par les tests automatisés) |
| 13 | `http://localhost:8080/admin` | Statistiques, journal, nouveau code et invitation d'un référent (affichés une fois) | partiellement (API validée, page non parcourue à l'écran) |
| 14 | Activation d'un référent invité (jeton d'invitation, clé créée dans le navigateur, code TOTP), verrouillage, déverrouillage par phrase secrète | Espace de travail ouvert, clé sauvegardée chiffrée | oui, dans un navigateur (non sur le téléphone, sans objet) |

## 3 bis. Fichiers

| Type | Envoi | Lecture dans l'application | Dans l'espace référent |
|---|---|---|---|
| Texte | oui (4000 caractères) | oui | oui |
| Image | galerie | affichée | affichée |
| Vidéo | galerie, 2 min | lecteur | lecteur |
| Voix, fichier audio | micro ou document | lecteur | lecteur |
| Document texte, CSV, JSON | sélecteur de fichiers | affiché | téléchargement |
| PDF, Word, Excel, archives… | sélecteur de fichiers | **non affiché** (aucune copie hors de l'application) | téléchargement |

- Limite : 25 Mo par fichier (refus avant l'envoi).
- Le lecteur Android ne lit pas la mémoire : le fichier déchiffré est écrit dans le cache privé de l'application, supprimé à la fermeture du lecteur, au verrouillage et au démarrage.
- Pendant qu'un écran système est ouvert (galerie, fichiers, permission micro), le verrouillage automatique à la mise en pause est suspendu ; sinon l'application se verrouillait et perdait la pièce jointe. Il reprend dès le retour.
- Le référent ne peut pas encore envoyer de fichier à l'élève : l'API Bloc 3 n'a pas de dépôt de pièce jointe côté référent.

## 4. Format téléphone

L'application est verrouillée en **portrait** et son contenu ne dépasse jamais 480 px de large (colonne centrée sur tablette ou grand écran). Le script règle BlueStacks en 1080×1920, densité 420 (`adb shell wm size reset` et `wm density reset` pour revenir en arrière). Si BlueStacks s'ouvre quand même en paysage : Paramètres BlueStacks > Affichage > Portrait.

La première ouverture du coffre affiche, sous les actions, une carte « Trois choses à savoir » (sortie rapide, retour, reçu), fermée une fois pour toutes par « Compris ».

## 5. Mode furtif

- **Trois apparences fonctionnelles** : calculatrice, Notes (recherche + notes), Météo (recherche de ville + prévisions). Le code se tape dans le champ de recherche ou sur « = ».
- **Icône et nom du lanceur** changés avec l'apparence (trois icônes distinctes). Le titre dans les applications récentes suit.
- **Voile de confidentialité** : l'écran du coffre est flouté après un tiers du délai d'inactivité, retiré au toucher ; verrouillage complet ensuite.
- **Absente de la liste des applications récentes** (`excludeFromRecents`), orientation portrait imposée.
- **Clavier** : correction, suggestions et apprentissage personnalisé désactivés sur tous les champs sensibles (code, signalement, message, reçu, recherche).
- Déjà présents : sortie rapide (✕, triple appui en haut), verrouillage à la mise en arrière-plan, effacement après N échecs, code de contrainte, `FLAG_SECURE`.

`FLAG_SECURE` est **désactivé dans les builds de débogage uniquement** pour pouvoir capturer l'écran pendant les essais ; la version diffusée le garde.

Non fait : sortie par secousse (nécessite une dépendance de capteurs), historique leurre dans la calculatrice.

## 6. Contrôles automatisés

- Interopérabilité Dart ↔ Python (libsodium) : `backend/tests/test_interop_dart.py` et `mobile/test/vectors/` ; vecteurs dans `backend/tests/vectors/` (régénérer : voir l'en-tête du test Dart).
- `cd backend && python -m pytest -q` ; `cd mobile && flutter test`.
- Test contre un vrai serveur : `mobile/test/live/` (`--dart-define=KEEP_CASE=true` laisse le dossier visible dans l'espace référent). Le plafond de 3 dossiers par heure et par IP s'applique : en démo il est relevé à 100 (`SENTINELLE_CASES_PER_HOUR`).
