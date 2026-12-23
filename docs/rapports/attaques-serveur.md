# Résultats des essais d'attaque automatisés

Cible : `http://localhost:8000` · date : 2026-12-23 01:02 · 28/28 essais tenus.

| # | Attaque tentée | Résultat | Observation |
|---|---|---|---|
| A1 | Sans jeton, toutes les routes protégées refusent | Tenu | 9 routes essayées, anomalies : aucune |
| A2 | IDOR : le référent B ne peut ni lire, ni répondre, ni changer le statut, ni télécharger un dossier de A | Tenu | codes [404, 422, 404, 404], réponse identique à un dossier inexistant : [True, True, True, True] |
| A3 | IDOR : la liste d'un référent ne contient que son établissement | Tenu | B voit 1 dossier(s), dont le sien et aucun de A |
| A4 | Élève : le reçu d'un dossier n'ouvre pas un autre dossier (même réponse que « inexistant ») | Tenu | codes 404/404/404, corps identiques : True |
| A5 | Séparation des surfaces : jeton référent refusé côté admin, jeton admin refusé côté référent | Tenu | référent→admin 401, admin→référent 401, référent crée un établissement 401 |
| A6 | L'administrateur ne peut lire aucun contenu : aucun message, aucune clé, aucun marqueur dans ses réponses | Tenu | champs interdits présents : aucun ; route d'accès au dossier : 404 |
| B1 | Devinette du code d'établissement : réponse uniforme puis limitation (429) | Tenu | 80 codes tirés au hasard : 7×404 identiques, 73×429, 0 succès=True |
| B2 | Devinette du reçu d'un dossier : limitation par dossier, aucun succès | Tenu | 60 reçus faux : [404, 429] ; le vrai reçu pendant l'attaque : 429 |
| B3 | Force brute du mot de passe : verrouillage progressif, même le bon mot de passe est ensuite refusé | Tenu | 9 mauvais mots de passe : [401, 429] ; le bon ensuite : 429 |
| B4 | Force brute du code TOTP : verrouillage du compte, aucun succès | Tenu | 12 codes faux : [401] ; le bon code après verrouillage : 401 |
| B5 | Création de dossiers en rafale : plafond par adresse (429) | Tenu | plafond configurable (SENTINELLE_CASES_PER_HOUR, 3 par défaut hors démonstration) ; couvert par tests/test_public_and_abuse.py |
| C1 | Jetons falsifiés : alg=none, mauvaise signature, rôle modifié, jeton vide ou aléatoire | Tenu | 16 essais, acceptés à tort : aucun |
| C2 | Confusion de jetons : jeton MFA, jeton de rafraîchissement ou jeton d'une autre surface utilisés comme accès | Tenu | {'jeton MFA': 401, 'refresh': 401, 'accès admin': 401} |
| C3 | Rafraîchissement : un jeton déjà utilisé est refusé et révoque toute la famille | Tenu | 1er 200, rejeu 401, jeton enfant après rejeu 401 |
| C4 | Rejeu d'un code TOTP déjà utilisé refusé (le mot de passe est correct, le code est celui d'une connexion réussie) | Tenu | même code rejoué avec un jeton MFA valide : 401 |
| D1 | Injection SQL dans connexion, identifiant de dossier, filtres, curseur, code d'établissement : aucune 5xx, aucune fuite | Tenu | 64 requêtes, anomalies : aucune ; base toujours saine (liste 200) |
| D2 | Traversée de chemin et identifiants de pièces jointes hostiles | Tenu | codes [404] |
| D3 | Charges hostiles : corps énorme, champs en trop (affectation de masse), mauvais types, JSON invalide | Tenu | {'corps 3 Mo': 413, 'champ en trop (role)': 422, 'statut inconnu': 422, 'statut + champ en trop': 422, 'JSON invalide': 422, 'type de contenu faux (pièce jointe)': 415, 'pièce jointe vide': 422, 'e-mail non conforme': 422} |
| D4 | Séquence : rejeu d'une enveloppe, saut de numéro, mauvais sens refusés (409/422) | Tenu | 1re 201, rejeu 409, saut 409, sens inversé 422 |
| D5 | Fausse preuve de travail : défi falsifié, rejoué ou compteur faux refusés | Tenu | codes [403, 403, 404] |
| E1 | En-têtes de sécurité présents et aucune bannière de serveur | Tenu | manquants : aucun, bannière « Server » : absente |
| E2 | Documentation interactive et schéma désactivés ; CORS fermé aux origines étrangères | Tenu | /docs,/redoc,/openapi.json → [404, 404, 404] ; Access-Control-Allow-Origin : absent |
| E3 | Erreurs génériques : pas de trace, de chemin de fichier, de SQL ni de nom de bibliothèque | Tenu | éléments sensibles dans les erreurs : aucun |
| E4 | Pas de fuite d'identité : aucune adresse IP ni agent utilisateur n'est enregistré dans le journal d'audit | Tenu | adresses IP trouvées : aucune |
| F1 | Le texte clair d'un signalement n'apparaît nulle part côté serveur (base, fichiers, journaux) | Tenu | 7 fichier(s) analysé(s), occurrences du marqueur « CANARI-88366B6B5F9E » : 0 |
| F2 | Métadonnées minimales : dates arrondies à l'heure, aucune adresse IP stockée dans la base | Tenu | dates arrondies : True ; adresses IP en base : aucune |
| F3 | Le journal d'audit est chaîné (intact) et ne contient aucun contenu | Tenu | chaîne valide : True, 100 entrée(s) lues |
| F4 | Intégrité de bout en bout : une enveloppe altérée par le serveur est détectée par le référent | Tenu | lecture légitime : True ; octet modifié : refusé ; enveloppe déplacée vers un autre dossier : refusé |
