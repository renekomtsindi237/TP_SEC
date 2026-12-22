# 11 — Démo et soutenance

Format imposé : **10 minutes = 6 min de démonstration + 4 min de questions**, **5 diapositives maximum**, lien vers le code, démo qui fonctionne.

## 1. Fil rouge de la soutenance

> « Un élève ose parler parce qu'il sait que **personne**, pas même nous, ne peut lire ce qu'il dit, ni prouver qu'il a parlé. »

## 2. Les 5 diapositives

| # | Titre | Contenu | Durée |
|---|---|---|---|
| 1 | **Le problème et l'adversaire** | La peur d'être identifié ; **qui est l'adversaire** (harceleur avec le téléphone en main, sur le Wi-Fi, serveur curieux) ; objectifs | 40 s |
| 2 | **Architecture zero-knowledge** | Schéma : élève → serveur (chiffré seulement) → référent ; l'admin sans accès aux contenus | 40 s |
| 3 | **Cryptographie et furtivité** | libsodium (X25519 + XChaCha20-Poly1305 + secretstream), reçu 128 bits sans compte, 5 couches de furtivité | 50 s |
| 4 | **Nous avons attaqué notre app** | Tableau : SQLi, IDOR, brute force, JWT, JADX → résultat ; captures | 40 s |
| 5 | **Limites assumées et suite** | Ce qu'on ne protège pas (spyware, présence du paquet), Double Ratchet, pilote | 30 s |

(Les diapositives restent courtes ; le détail est dans cette documentation et le dépôt.)

## 3. Script de démonstration (6 min)

| Temps | Action | Message à faire passer |
|---|---|---|
| 0:00–0:30 | Ouvrir le téléphone : **calculatrice**. Calculer `12×7`. | « Rien de suspect : c'est une vraie calculatrice. » |
| 0:30–1:10 | Saisir le code + `=` : le coffre s'ouvre. Rédiger un signalement, ajouter un **message vocal** de 10 s, envoyer. Montrer le **reçu**. | « Aucun compte, aucun e-mail. » |
| 1:10–1:50 | **Écran serveur** : `SELECT … FROM messages` → octets illisibles ; `grep` du texte → 0 résultat. | « Même avec la base entière, on ne lit rien. » |
| 1:50–2:50 | Téléphone référent : login + TOTP, liste, ouvrir le dossier, **déchiffrement local**, lecture du vocal, réponse, passage en « en cours ». | « Seul le référent déchiffre. » |
| 2:50–3:30 | Téléphone élève : rouvrir le coffre avec le reçu, **voir la réponse**. | « Échange bidirectionnel sécurisé. » |
| 3:30–4:10 | Tenter une **capture d'écran** : refusée. Ouvrir les **récents** : vignette vide. Bouton **Quitter vite** : retour calculatrice instantané. | « Pas de trace à l'écran. » |
| 4:10–4:50 | **IDOR** en direct : un autre référent tente d'ouvrir le dossier → 404 uniforme ; `curl` avec jeton referent sur `/admin` → refusé. | « Le serveur refuse par défaut. » |
| 4:50–5:30 | **Effacement total** : clés détruites ; la tentative de rouvrir ne montre rien. Montrer la capture de `JADX` : aucun secret dans l'APK. | « Effacement fiable : on détruit la clé. » |
| 5:30–6:00 | Retour au schéma de menace : ce qui reste exposé (paquet présent, spyware) et la suite. | « Honnêteté sur les limites. » |

**Rôles pendant la démo** : un présente, un manipule le téléphone élève, un manipule le référent/serveur, un surveille le temps et répond à la technique.

## 4. Plan B

| Panne | Réponse |
|---|---|
| Réseau coupé | Serveur sur le portable + hotspot personnel ; **vidéo de 90 s** prête |
| Téléphone qui plante | Émulateur Android déjà démarré, même build |
| Un maillon de la démo casse | Passer à l'étape suivante avec captures préparées ; dire honnêtement ce qui ne marche pas |
| Trop de temps pris | Couper la section IDOR (garder la preuve en slide 4) |

## 5. Questions probables du jury (et réponses)

| Question | Réponse courte |
|---|---|
| **Pourquoi ne pas faire votre propre chiffrement ?** | Le défi l'interdit à juste titre : on **compose** libsodium, primitives auditées, sans en inventer. |
| **Que se passe-t-il si votre serveur est piraté ?** | L'attaquant obtient des octets chiffrés et des métadonnées arrondies. Aucun contenu ni identité. |
| **Un administrateur peut-il lire les signalements ?** | Non : il n'a pas la clé privée et ses schémas de réponse n'incluent aucun contenu. |
| **Et si le serveur donne une fausse clé au référent ?** | Attaque par substitution : atténuée par l'empreinte vérifiable hors bande et l'épinglage ; limite connue (TOFU). |
| **Avez-vous le secret de transmission parfait ?** | Pas en v1 (décision documentée, ADR-004) ; Double Ratchet en feuille de route. Un ratchet fait trop vite serait plus risqué. |
| **Comment éviter les faux signalements/spam ?** | Preuve de travail, code d'établissement tournant, quotas, et traitement humain : un signalement est un témoignage, jamais un verdict. |
| **Comment retrouver son dossier sans compte ?** | Avec le reçu (12 mots) ; le perdre = perdre l'accès (compromis assumé pour l'anonymat). |
| **L'application est-elle invisible ?** | Non, et nous ne le prétendons pas : nom/icône neutres, mais le paquet existe. Le chiffrement protège même si la furtivité échoue. |
| **Que fait le référent s'il perd sa clé ?** | Les dossiers existants sont illisibles (zero-knowledge) ; sauvegarde chiffrée optionnelle ; multi-référents en feuille de route. |
| **Comment traitez-vous un danger immédiat ?** | Procédure d'urgence dans le coffre, numéros locaux fournis par l'établissement ; la plateforme ne remplace pas les services d'urgence. |
| **Pourquoi Flutter/FastAPI ?** | Une base de code mobile ; FastAPI : typage, validation stricte, rapidité de mise en œuvre sécurisée. |
| **Respect de la loi sur les données personnelles ?** | Minimisation, pas d'identifiant, rétention courte ; voir [12](12-vie-privee-et-conformite.md). |
| **Comment avez-vous testé ?** | Matrice d'autorisation automatisée, `sqlmap`, brute force, JWT, JADX : résultats en slide 4. |

## 6. Répétition

- Deux répétitions chronométrées (la seconde sans notes).
- Une personne joue le jury hostile et pose 3 questions pièges.
- Vérifier la lisibilité du texte projeté (police ≥ 24 pt), l'agrandissement du terminal, le contraste.
