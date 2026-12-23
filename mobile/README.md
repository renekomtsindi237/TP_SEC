# Application de l'élève (Bloc 2)

Application mobile (Flutter). Elle ressemble à une calculatrice qui fonctionne ; le code secret suivi de « = » ouvre l'espace protégé. Tout est chiffré sur l'appareil avant d'atteindre le réseau. Description complète : [docs/16-livraison-blocs-2-3.md](../docs/16-livraison-blocs-2-3.md).

```bash
flutter pub get
flutter analyze
flutter test                                   # 92 tests, aucun réseau
flutter run --dart-define=API_URL=http://10.0.2.2:8000     # émulateur, serveur local en débogage
```

Essai de bout en bout contre le vrai serveur : voir l'en-tête de [test/live/live_server_test.dart](test/live/live_server_test.dart).

## Organisation

| Dossier | Rôle |
|---|---|
| `lib/core/crypto` | contrat `CryptoFacade` (Bloc 1) et son adaptateur `CryptographyFacade` |
| `lib/core/net` | client du serveur, preuve de travail |
| `lib/core/storage` | stockage protégé par le Keystore |
| `lib/domain` | cas d'usage (créer, lire, répondre, effacer), contrôle d'accès, effacement |
| `lib/features` | moteur de la calculatrice |
| `lib/ui` | écrans ; `theme.dart` rassemble les jetons de design |
| `lib/platform` | pont Android (déguisement, désinstallation), photo, vidéo, voix |
| `android/` | `FLAG_SECURE`, aliases de déguisement, sauvegardes coupées, trafic en clair interdit |

## Ce qui n'est pas fait ou pas vérifié

- **Aucun APK n'a été compilé ni lancé sur un téléphone.** Les 92 tests tournent sur la machine de développement. Le code natif Android (`MainActivity.kt`, manifeste, aliases, `FLAG_SECURE`) n'a donc jamais été exécuté.
- **Les maquettes Stitch n'ont pas pu être lues** (projet privé). L'interface est sobre ; ses valeurs sont dans `lib/ui/theme.dart`.
- **Lecture audio et vidéo** : les fichiers sont chiffrés, envoyés, reçus et déchiffrés, mais aucun lecteur n'est intégré. Les images s'affichent.
- **Épinglage** : en `https`, l'application n'accepte que les racines Let's Encrypt (`lib/core/net/pinned_client.dart`) ; elle ne fonctionne donc pas derrière un proxy qui intercepte le TLS. Version diffusée construite avec `--obfuscate --split-debug-info`.
- **Les icônes** des déguisements Notes et Météo sont celles de l'application : seul le nom change.
- La sortie « secousse » n'est pas implémentée ; le bouton ✕ et le triple appui en haut de l'écran le sont.
- Pas de mode hors ligne : les messages ne sont jamais écrits sur le disque.
