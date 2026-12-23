# Examen statique de l'APK

Fichier : `app-release.apk` (release) · 15/16 contrôles tenus, 1 point(s) ouvert(s).

| # | Contrôle | Résultat | Observation |
|---|---|---|---|
| P1 | Application non débogable (adb run-as, jdb impossibles) | Tenu | debuggable=absent |
| P2 | Sauvegarde automatique désactivée (rien d'extractible par adb backup / cloud) | Tenu | allowBackup=false |
| P3 | Trafic en clair interdit | Tenu | usesCleartextTraffic=false |
| P4 | Permissions minimales (Internet et micro seulement) | Tenu | autres permissions : aucune |
| P5 | Composants exposés : seulement les alias d'icône de lancement | Tenu | composants exportés : aucun |
| P6 | Pas d'accès aux liens profonds ni de vérification d'URL (rien ne révèle l'usage) | Tenu | aucune intention VIEW déclarée |
| P7 | Pas de mode test (testOnly) | Tenu | testOnly=None |
| S1 | Aucun secret du serveur ni du référent dans le paquet | Tenu | 11 valeurs recherchées dans 25 fichiers, trouvées : aucune |
| S2 | Pas de clé privée, jeton, clé d'API ni mot de passe en dur | Tenu | motifs trouvés : aucun |
| R1 | Aucune adresse en clair (http://) codée en dur hors schémas techniques | Tenu | adresses http:// : aucune |
| R2 | Adresses externes inattendues (traqueurs, statistiques) | Tenu | aucune |
| O1 | Code Dart obfusqué : les noms de classes et de fonctions sensibles ne sont pas lisibles | Tenu | noms lisibles : aucun |
| N1 | Nom, icône et identifiant du paquet neutres (rien ne révèle l'usage) | Tenu | identifiant org.exemple.calc ; nom affiché ['Calculatrice'] |
| N2 | Libellés de lancement des déguisements neutres | Tenu | non lisible |
| N3 | Aucun fichier du paquet ne porte un nom qui trahit l'usage | Tenu | aucun |
| G1 | Paquet signé avec une clé de production (pas la clé de débogage) | À traiter | signataire : CN=Android Debug, O=Android, C=US — clé de débogage : à remplacer avant tout déploiement réel |
