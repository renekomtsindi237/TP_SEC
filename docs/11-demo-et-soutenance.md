# 11 — Démo et soutenance

Format imposé : **10 minutes = 6 min de démonstration + 4 min de questions**, **5 diapositives maximum**, lien vers le code, démo qui fonctionne.

## 1. Fil rouge de la soutenance

> « Un élève ose parler parce qu'il sait que **personne**, pas même nous, ne peut lire ce qu'il dit, ni prouver qu'il a parlé. »

## 2. Les 5 diapositives

Fichiers : [Sentinelle-Soutenance.pptx](soutenance/Sentinelle-Soutenance.pptx) (le texte à dire est dans les notes du présentateur), [Sentinelle-Soutenance.pdf](soutenance/Sentinelle-Soutenance.pdf), source [diapositives.html](soutenance/diapositives.html) (flèches pour avancer, `f` plein écran). Les images sont des captures de la page HTML ; pour modifier un texte : éditer le HTML, refaire les captures, `python scripts/build_slides.py`.

| # | Titre | Contenu | Durée |
|---|---|---|---|
| 1 | **Le problème et l'adversaire** | Phrase d'accroche ; trois adversaires ; nos garanties | 40 s |
| 2 | **Architecture « zéro connaissance »** | élève → serveur (chiffré) ← référent ; trois surfaces ; reçu de 12 mots | 40 s |
| 3 | **Cryptographie et furtivité** | X25519, HKDF, XChaCha20-Poly1305 ; cinq couches de furtivité ; interopérabilité Dart/Python/JavaScript | 50 s |
| 4 | **Nous avons attaqué notre solution** | 28/28 attaques, 15/16 contrôles de l'APK, 248 tests, 0 clair côté serveur ; tableau d'attaques | 40 s |
| 5 | **Limites assumées et suite** | ce que nous ne protégeons pas ; Double Ratchet, TLS, audit ; lien du code | 30 s |

## 3. Script de démonstration (6 min)

Préparation (avant l'entrée en salle) : voir §6. Écrans : **A** émulateur BlueStacks (téléphone élève), **B** navigateur sur `http://localhost:8080` (espace référent), **C** terminal PowerShell dans `e:\sec`.

| Temps | Écran | Action | Message à faire passer |
|---|---|---|---|
| 0:00–0:30 | A | Le téléphone affiche la **calculatrice** (ou les Notes). Calculer `12×7`. | « Rien de suspect : une vraie calculatrice. » |
| 0:30–1:10 | A | Saisir le code puis `=` : le coffre s'ouvre. Rédiger un signalement contenant un mot repérable (« camarade »), joindre le document `faits.txt`, envoyer. Montrer le **reçu**. | « Aucun compte, aucun e-mail. » |
| 1:10–1:50 | C | `.\scripts\demo-base.ps1 -Mot camarade` : octets illisibles, **0 occurrence** du mot en clair, base64 et hexadécimal. | « Même avec toute la base, on ne lit rien. » |
| 1:50–2:50 | B | **Bouton « compte de démonstration »**, connexion + code, ouvrir le dossier : texte et document **déchiffrés dans le navigateur** ; montrer l'empreinte de la clé (identique à celle du téléphone) ; répondre ; passer en « En cours ». | « Seul le référent déchiffre, et sa clé ne quitte pas son navigateur. » |
| 2:50–3:30 | A | Ouvrir « Mon dossier » : **la réponse écrite dans le navigateur s'affiche** sur le téléphone. | « Échange bidirectionnel, deux implémentations différentes, mêmes octets. » |
| 3:30–4:10 | A | Bouton **✕** (sortie rapide) : retour à l'écran de façade en un geste ; rouvrir demande le code. | « Pas de trace à l'écran. » |
| 4:10–4:50 | C | `docker compose cp api:/data/demo.json $env:TEMP\demo.json` (une fois, avant), puis `python backend\tools\attack_suite.py --demo-json $env:TEMP\demo.json --only A2,C1,D1` (≈ 20 s) : IDOR, jetons falsifiés, injections. Montrer la ligne A2 : « réponse identique à un dossier inexistant ». | « Le serveur refuse par défaut. » |
| 4:50–5:30 | A, C | Téléphone : Réglages > **Effacer** : la clé est détruite. Terminal : afficher le rapport `docs\rapports\apk.md` (aucun secret dans l'APK, code obfusqué). | « Effacer = détruire la clé. » |
| 5:30–6:00 | — | Retour à la diapositive 5 : ce qui reste exposé et la suite. | « Honnêteté sur les limites. » |

**Ce que la démonstration ne montre pas, et qu'il ne faut pas prétendre** : le refus de capture d'écran et la vignette vide des applications récentes (réglés sur le build release, qui ne peut pas joindre le serveur de démonstration en HTTP : à montrer par le code ou à ne pas montrer) ; l'enregistrement au micro et la photo depuis la galerie (non essayés sur l'émulateur : joindre un fichier à la place).

**Rôles** : un présente, un manipule le téléphone (écran A), un manipule le navigateur et le terminal (B et C), un surveille le temps et répond à la technique.

## 4. Plan B

| Panne | Réponse |
|---|---|
| Réseau coupé | tout est local (Docker + émulateur sur la même machine) ; le téléphone joint l'adresse IP de la machine : si elle a changé, relancer `scripts\bluestacks.ps1` |
| L'émulateur plante | le relancer, puis `scripts\bluestacks.ps1` (réinstalle l'APK et remet le format smartphone) |
| Docker ne démarre pas | `docker compose up -d --build` ; sinon montrer les rapports de `docs\rapports` et les captures de `docs\captures` |
| Un maillon de la démo casse | passer à l'étape suivante avec les captures (`docs/captures/20-…` et `21-…` : espace référent et réponse reçue sur le téléphone) ; dire honnêtement ce qui ne marche pas |
| Trop de temps pris | couper l'étape 4:10 (garder le tableau de la diapositive 4) |

## 5. Questions probables du jury (et réponses)

| Question | Réponse courte |
|---|---|
| **Pourquoi ne pas faire votre propre chiffrement ?** | Le défi l'interdit à juste titre : on **compose** libsodium, primitives auditées, sans en inventer. |
| **Que se passe-t-il si votre serveur est piraté ?** | L'attaquant obtient des octets chiffrés et des métadonnées arrondies. Aucun contenu ni identité. |
| **Un administrateur peut-il lire les signalements ?** | Non : il n'a pas la clé privée et ses schémas de réponse n'incluent aucun contenu. |
| **Et si le serveur donne une fausse clé au référent ?** | Attaque par substitution : atténuée par l'empreinte vérifiable hors bande et par la clé **épinglée dans le dossier** à sa création ; limite connue (TOFU) : la première clé doit être vérifiée hors bande. |
| **Avez-vous le secret de transmission parfait ?** | Pas message par message (ADR-004). Livré : **rotation des clés du référent par époque avec destruction** (ADR-014) : une clé volée n'ouvre qu'une époque. Double Ratchet en feuille de route. |
| **Comment éviter les faux signalements/spam ?** | Preuve de travail, code d'établissement tournant, quotas, et traitement humain : un signalement est un témoignage, jamais un verdict. |
| **Comment retrouver son dossier sans compte ?** | Avec le reçu (12 mots) ; le perdre = perdre l'accès (compromis assumé pour l'anonymat). |
| **L'application est-elle invisible ?** | Non, et nous ne le prétendons pas : nom/icône neutres, mais le paquet existe. Le chiffrement protège même si la furtivité échoue. |
| **Que fait le référent s'il perd sa clé ?** | Les dossiers existants sont illisibles (zero-knowledge) ; sauvegarde chiffrée optionnelle ; multi-référents en feuille de route. |
| **Comment traitez-vous un danger immédiat ?** | Procédure d'urgence dans le coffre, numéros locaux fournis par l'établissement ; la plateforme ne remplace pas les services d'urgence. |
| **Pourquoi Flutter/FastAPI ?** | Une base de code mobile ; FastAPI : typage, validation stricte, rapidité de mise en œuvre sécurisée. |
| **Respect de la loi sur les données personnelles ?** | Minimisation, pas d'identifiant, rétention courte ; voir [12](12-vie-privee-et-conformite.md). |
| **Comment avez-vous testé ?** | 28 attaques automatisées sur le serveur en marche (28 sur 28 repoussées), 299 tests (156 + 136 + 7), `pip-audit` à 0, matrice OWASP : [19](19-essais-attaque.md), [21](21-owasp-top10-2017-2025.md). |

> Les réponses détaillées et préparées pour les 4 minutes de questions sont dans [23](23-questions-reponses.md).

## 6. Organisation des répétitions et jour de la finale

La finale commence à 13 h 30 le 23 décembre (accueil à 8 h 30, séminaire le matin).

| Quand | Quoi | Qui |
|---|---|---|
| Avant le séminaire | **Préparation de l'environnement** : `docker compose up -d --build` ; `.\scripts\bluestacks.ps1` ; ouvrir `http://localhost:8080` ; ouvrir la diapositive 1 en plein écran ; ranger les fenêtres (A, B, C) ; faire **un signalement d'essai** pour vérifier de bout en bout | celui qui tient A et C |
| Pause du matin | **Répétition 1**, chronométrée, avec le script et les notes | toute l'équipe |
| Après le déjeuner (≈ 12 h 15) | **Répétition 2**, chronométrée, **sans notes** ; un membre joue le jury hostile et pose trois questions du §5 | toute l'équipe |
| 13 h 00 | Dernière vérification : Docker vert, émulateur à la bonne résolution, code et empreinte sous les yeux, une seconde pile de captures prête | A + C |

À contrôler à chaque répétition : le texte est lisible au fond de la salle (taille ≥ 24 pt ou page agrandie à 150 %), le terminal est agrandi, le temps total ≤ 6 min, aucun mot de passe ni secret n'apparaît à l'écran en dehors de ceux de la démonstration.
