# 19. Essais d'attaque sur notre propre solution (bloc 4)

Écrit pour : le jury et l'équipe. Une page : ce qui a été attaqué, ce qui a tenu, ce qui a été corrigé, ce qui reste ouvert.

Rejouer : `.\scripts\attaques.ps1` (pile Docker démarrée) · rapports bruts dans [rapports/](rapports/) · code : [attack_suite.py](../backend/tools/attack_suite.py), [apk_audit.py](../backend/tools/apk_audit.py).

## 1. Méthode

Boîte noire, par HTTP, contre le serveur **en marche dans Docker** (pas contre le code de test), avec deux établissements d'essai A et B créés pour l'occasion. Les essais de force brute passent en dernier, car ils déclenchent volontairement les limites. Un « marqueur secret » aléatoire est chiffré dans un signalement puis recherché dans tout ce que le serveur stocke. L'application installée est examinée sur le fichier APK, comme le ferait quelqu'un qui le récupère.

## 2. Ce qui a tenu : 28 attaques sur 28 contre le serveur

| Famille | Attaques | Résultat |
|---|---|---|
| **A. Accès** | routes sans jeton ; référent B sur le dossier de A (lire, répondre, changer le statut, télécharger) ; reçu d'un dossier sur un autre ; jeton référent sur la surface admin et l'inverse ; l'administrateur cherche du contenu | Tous refusés. Le dossier d'un autre établissement répond **exactement comme un dossier inexistant** (même code, même corps). L'administrateur ne voit ni message, ni clé, ni marqueur |
| **B. Force brute** | 80 codes d'établissement au hasard ; 60 faux reçus ; 9 mots de passe ; 12 codes TOTP | 0 succès. Réponse uniforme puis limitation (429). Le compte se verrouille : même le **bon** mot de passe est ensuite refusé |
| **C. Jetons** | `alg=none`, signature d'un autre secret, signature retirée, charge modifiée, rôle admin forgé, jeton aléatoire (16 variantes sur 2 surfaces) ; jeton MFA ou de rafraîchissement utilisé comme accès ; rejeu d'un jeton de rafraîchissement ; rejeu d'un code TOTP | Tous refusés ; le rejeu d'un jeton de rafraîchissement révoque toute la famille |
| **D. Entrées hostiles** | 8 charges d'injection SQL dans 8 champs (64 requêtes) ; traversée de chemin ; corps de 3 Mo ; champs en trop ; mauvais types ; rejeu et saut de numéro d'enveloppe ; fausse preuve de travail | Aucune erreur 5xx, base saine, 413/415/422/409 attendus |
| **E. Durcissement** | en-têtes, bannière, documentation, CORS, fuite dans les erreurs, adresses IP dans le journal | Rien d'exposé |
| **F. Zéro connaissance** | recherche du marqueur dans la base et les fichiers (clair, base64, hexadécimal) ; adresses IP en base ; dates ; chaîne d'audit ; enveloppe altérée ou déplacée | **0 occurrence**, 0 adresse IP, dates arrondies à l'heure, chaîne intègre ; l'enveloppe altérée est détectée par le référent |

En complément : 134 tests du serveur (dont la matrice d'autorisation et la protection du serveur web du référent), 108 tests de l'application, 6 tests du chiffrement du navigateur contre les vecteurs de l'application, interopérabilité vérifiée : les messages de l'application sont ouverts par le navigateur, et la réponse écrite dans le navigateur est ouverte par la console Python et par l'application sur l'émulateur.

## 3. Examen de l'application installée (APK release) : 15 contrôles sur 16

Tenus : non débogable, sauvegarde désactivée, trafic en clair interdit, **aucune permission en dehors d'Internet et du micro**, aucun composant exposé en dehors des icônes de lancement, aucune clé du référent ni secret du serveur dans le paquet (11 valeurs recherchées), pas de clé privée ni de jeton en dur, aucune adresse externe, code Dart obfusqué (les noms `CryptographyFacade`, `AppController`, etc. ne sont pas lisibles), nom et identifiant du paquet neutres.

## 4. Ce qui a été corrigé

| Constat | Correction |
|---|---|
| La console de démonstration déchiffrait **côté serveur** avec la clé privée du référent : la confiance reposait sur un conteneur | L'espace du référent déchiffre dans le navigateur ; le conteneur web ne contient aucune clé et son code est testé pour ne jamais la lire ([18](18-espace-referent.md)) |
| L'APK demandait `WAKE_LOCK` et `ACCESS_NETWORK_STATE` (ajoutées par le lecteur vidéo) | Retirées du manifeste (`tools:node="remove"`) ; lecture audio revérifiée sur l'émulateur |
| Deux essais de la batterie étaient mal écrits au départ (comparaison de corps d'erreur contenant un identifiant de requête ; rejeu de code TOTP qui échouait déjà à la première utilisation) | Corrigés ; ils n'avaient révélé aucune faille du serveur |

## 5. Constats acceptés ou ouverts

1. **Signature du paquet** : l'APK est signé avec la clé de débogage. À remplacer par une clé de production avant tout déploiement réel (point « À traiter » du rapport).
2. **Limite par dossier** (essai B2) : le plafond de tentatives est compté par identifiant de dossier. Quelqu'un qui connaîtrait l'identifiant d'un dossier pourrait empêcher son propriétaire de se connecter pendant une minute. L'identifiant dérive du reçu et n'est pas devinable ; risque accepté, noté pour la suite.
3. Le référent **ne peut pas envoyer de fichier** à l'élève (pas de route côté serveur).
4. **Non couvert** : TLS et épinglage de clé (le Docker de démonstration est en HTTP sur le réseau local), PostgreSQL, essai de charge, analyse de la mémoire d'un téléphone en fonctionnement, application installée sur un vrai téléphone, extraction physique, blocage des captures d'écran (le blocage n'existe que sur le build release, qui ne peut pas joindre le serveur de démonstration en HTTP), et tout outil externe de test (`sqlmap`, ZAP, JADX) : nos essais sont ceux de notre propre batterie.
5. L'essai « 28 sur 28 » est un résultat sur **cette configuration de démonstration** : preuve de travail à 12 bits, plafond de 100 dossiers par heure, base SQLite.
