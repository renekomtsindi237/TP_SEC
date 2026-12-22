# Alerte en sécurité : document de travail de l'équipe C

Hackathon « Privacy et Sécurité », Saint Jean Ingénieur, campus d'Eyang. Finale le mercredi 23 décembre 2026.

Équipe : René Alban Komtsindi, Loïc Dongmo Tsabou, Deve Keloko Nanfack, Alain Mengue Nga Mbida.

Version du 22 décembre 2026.

## 1. Le défi

Notre équipe a reçu le défi 3, « Alerte en sécurité ». Le problème posé est le suivant : un élève victime ou témoin de harcèlement hésite à le signaler parce qu'il a peur d'être identifié.

Le résultat attendu est une application mobile qui permet un signalement chiffré de bout en bout vers un référent de l'établissement, avec un anonymat possible et un échange sécurisé de messages. Les organisateurs suggèrent quatre pistes : un protocole de chiffrement éprouvé (pas de cryptographie maison), des pièces jointes chiffrées (son, vidéo), l'effacement des traces sur le téléphone et un modèle de menace expliqué.

Le jour de la finale, chaque équipe dispose de dix minutes : six minutes de démonstration et quatre minutes de questions. Il faut présenter une démonstration qui fonctionne, un support de cinq diapositives au plus et le lien vers le code.

## 2. Ce que nous voulons réaliser

Une application qui permet à un élève de signaler un harcèlement sans que personne puisse savoir qu'il l'a fait. Le signalement est lu uniquement par le référent de l'établissement, qui peut répondre. L'élève et le référent échangent ensuite des messages, avec possibilité de joindre un enregistrement vocal, une image ou une vidéo.

Le système comporte trois espaces :

- l'espace de l'élève, sur téléphone ;
- l'espace du référent, qui reçoit et traite les signalements de son établissement ;
- l'espace d'administration, qui crée les établissements et les comptes des référents, sans jamais voir le contenu des signalements.

L'application doit rester discrète : si le harceleur prend le téléphone de la victime, il ne doit rien y trouver qui l'alerte, et il ne doit accéder à aucune donnée. Les maquettes d'interface sont celles réalisées sur Stitch.

Ce que nous ne faisons pas : décider d'une sanction, ou considérer un signalement comme une preuve. Un signalement est un témoignage que le référent traite. Nous ne prétendons pas non plus protéger un téléphone déjà infecté par un logiciel espion.

## 3. Le chiffrement

Le principe est simple. Le message est chiffré sur le téléphone de l'élève avant d'être envoyé. Il n'est déchiffré que sur l'appareil du référent. Le serveur ne reçoit et ne conserve que des données illisibles. Un pirate qui volerait toute la base de données, ou un hébergeur curieux, n'y lirait rien.

Nous n'inventons aucun algorithme. Nous utilisons des algorithmes publics et reconnus, fournis par une bibliothèque cryptographique établie : un échange de clés de type X25519, un chiffrement authentifié (ChaCha20-Poly1305 ou équivalent), une dérivation de clés HKDF et, pour transformer un mot de passe en clé, Argon2id. Ce que nous écrivons nous-mêmes se limite à l'enchaînement de ces briques. C'est la partie la plus délicate, donc elle est confiée à une seule personne, testée et relue par une autre.

Quelques règles du protocole :

- Le référent crée sa paire de clés sur son propre appareil. Sa clé privée n'en sort jamais. Son empreinte de clé est communiquée dans l'établissement pour que l'élève puisse la comparer.
- Chaque message est authentifié et lié à son dossier, à son sens (élève vers référent ou l'inverse) et à son numéro d'ordre. Un message modifié, rejoué ou déplacé est rejeté.
- Les pièces jointes sont chiffrées sur le téléphone, par morceaux, avant l'envoi. Les images sont nettoyées de leurs métadonnées (position, appareil).
- L'élève n'a pas de compte. Il reçoit un code secret de dossier, long et aléatoire, qui lui sert à retrouver ses échanges. Le serveur n'en garde qu'une empreinte. Perdre ce code revient à perdre l'accès au dossier : c'est le prix de l'anonymat.
- Les tailles de messages sont arrondies à des paliers et les heures sont arrondies à l'heure, pour limiter les recoupements.

Une limite connue de la première version : si la clé privée d'un référent était volée plus tard, les échanges passés de ses dossiers pourraient être lus. Nous la compensons par une conservation courte des dossiers et un changement de clé chaque année. Une amélioration est prévue pour une version ultérieure.

## 4. Modèle de menace

Un modèle de menace répond à quatre questions : que protège-t-on, contre qui, comment pourrait-on nous attaquer, et que faisons-nous.

Ce que nous protégeons, par ordre d'importance : l'identité de l'élève, le fait même qu'il ait signalé, le contenu de son signalement, la clé privée du référent, le code secret de l'élève, et les informations annexes (heures, tailles, adresse réseau) qui permettraient de deviner qui a parlé.

Ceux dont nous nous méfions : le harceleur qui tient le téléphone de la victime, le harceleur qui observe le réseau de l'école, un élève qui utilise l'application pour lire les dossiers des autres, l'hébergeur du serveur (curieux ou piraté), un référent ou un administrateur malveillant, et un pirate extérieur. Nous considérons le serveur comme un adversaire possible : c'est pour cela que tout est chiffré avant d'y arriver.

| Situation | Ce que l'attaquant pourrait obtenir | Notre réponse |
|---|---|---|
| Le harceleur prend le téléphone | Découvrir que l'élève a signalé | Écran d'accueil banal, accès par code, aucune notification, captures d'écran bloquées, sortie rapide, effacement des clés |
| Le harceleur observe le Wi-Fi | Lire les échanges ou usurper le serveur | Connexion chiffrée avec vérification du serveur, contenu déjà chiffré de bout en bout |
| Le serveur est piraté | Le contenu des signalements | Il ne contient que des données illisibles et aucune identité |
| Un élève cherche les dossiers des autres | Lire un dossier qui n'est pas le sien | Identifiants impossibles à deviner, mêmes réponses d'erreur quel que soit le cas, limitation du nombre d'essais, droits vérifiés côté serveur |
| Un faux serveur substitue une clé | Lire les échanges au milieu | Empreinte de clé à comparer, alerte si la clé change |
| Un référent est compromis | Lire les dossiers de son établissement | Authentification à deux facteurs, journal des actions, changement annuel de clé |
| Faux signalements ou spam | Discréditer quelqu'un, noyer le référent | Preuve de travail à la création, quotas, traitement humain de chaque dossier |

Ce que nous ne pouvons pas empêcher, et que nous disons ouvertement : l'application installée reste visible dans la liste des applications du téléphone ; un téléphone infecté par un logiciel espion contourne tout ; le réseau peut voir qu'une connexion a eu lieu, même sans en lire le contenu.

## 5. Répartition du travail

Le travail est découpé en quatre blocs. Chaque bloc a un responsable. Ce document fixe ce que chaque bloc doit livrer et ce qu'il attend des autres. Il ne dit pas comment chacun doit s'y prendre : le choix des méthodes et des outils appartient à la personne responsable, en accord avec l'équipe.

### Bloc 1. Protocole de chiffrement et gestion des clés

Responsable : ______________________

Ce bloc définit et fournit tout ce qui touche au chiffrement.

Livrables :
- une description écrite du protocole (une à deux pages) ;
- un composant de chiffrement que les autres blocs peuvent utiliser : chiffrer et déchiffrer un message, chiffrer et déchiffrer un fichier, créer et vérifier les clés, produire le code secret de dossier ;
- des essais de chiffrement : message modifié, message rejoué, fichier tronqué, mauvaise clé ;
- la partie « chiffrement » de la présentation.

Ce bloc fournit son composant aux blocs 2, 3 et 4. Il convient avec le bloc 3 du format des messages échangés avec le serveur.

### Bloc 2. Application de l'élève

Responsable : ______________________

Ce bloc couvre tout ce que voit et fait l'élève.

Livrables :
- l'écran d'accueil discret et l'accès protégé ;
- la création d'un signalement (texte, voix, image ou vidéo) ;
- la consultation des réponses du référent ;
- la sortie rapide et l'effacement des traces ;
- un écran d'aide qui explique en termes simples ce que l'application protège et ce qu'elle ne protège pas ;
- la mise en forme d'après les maquettes Stitch.

Ce bloc utilise le composant de chiffrement du bloc 1 et les points d'accès du bloc 3. Il fournit la partie « élève » de la démonstration.

### Bloc 3. Serveur et administration

Responsable : ______________________

Ce bloc reçoit, conserve et transmet les données chiffrées, et décide qui a le droit de faire quoi.

Livrables :
- le service qui reçoit, stocke et restitue les messages et fichiers chiffrés ;
- les comptes des référents et de l'administrateur, avec une authentification renforcée ;
- les règles d'accès : un référent ne voit que son établissement, l'administrateur ne voit aucun contenu, un élève n'accède qu'à son propre dossier ;
- les protections contre les abus (limitation du nombre de requêtes, taille maximale des envois) ;
- un journal des actions du personnel, sans aucun contenu de signalement ;
- l'espace d'administration : création d'un établissement, invitation d'un référent, changement du code d'établissement ;
- la description des points d'accès du serveur, à remettre aux autres blocs dès le début ;
- l'environnement qui sert à la démonstration.

### Bloc 4. Espace du référent, vérification et présentation

Responsable : ______________________

Ce bloc couvre l'outil du référent, les essais de sécurité et la préparation de la finale.

Livrables :
- l'espace du référent : connexion, liste des dossiers, lecture, réponse, changement de statut ;
- des essais d'attaque sur notre propre solution (accès au dossier d'un autre, devinette de codes, injection, jetons falsifiés, examen de l'application installée) et un compte rendu d'une page sur ce qui a tenu et ce qui a été corrigé ;
- les cinq diapositives et le script de démonstration de six minutes ;
- la mise en forme finale de la documentation et le lien vers le code ;
- l'organisation des répétitions.

Ce bloc utilise le composant de chiffrement du bloc 1 et les points d'accès du bloc 3.

### Ce qui est commun

Tous relisent le modèle de menace. Les parties sensibles (chiffrement, droits d'accès) sont relues par un autre membre que leur auteur avant d'être intégrées. Tous participent aux répétitions.

### Qui attend quoi de qui

| Bloc | Attend de | Fournit à |
|---|---|---|
| 1. Chiffrement | Bloc 3 : format des échanges | Blocs 2, 3 et 4 : le composant de chiffrement |
| 2. Application élève | Blocs 1 et 3 | Démonstration (côté élève) |
| 3. Serveur et administration | Bloc 1 : format des messages | Blocs 2 et 4 : points d'accès et environnement de démonstration |
| 4. Référent, essais, présentation | Blocs 1, 2 et 3 | Jury : diapositives, compte rendu d'essais, lien du code |

## 6. Étapes jusqu'à la finale

La finale commence à 13h30 le 23 décembre, avec accueil à 8h30 et séminaire le matin. Le temps de préparation est très court, donc le travail doit avancer par étapes simples.

1. Mise d'accord initiale : le format des échanges entre l'application et le serveur (blocs 1 et 3) et les maquettes à suivre (blocs 2 et 4). Tant que ce point n'est pas réglé, les blocs se gênent.
2. Premier parcours complet : un signalement est créé sur le téléphone de l'élève, stocké par le serveur, ouvert par le référent, qui répond. Même s'il est inachevé, ce parcours doit exister tôt.
3. Périmètre de démonstration complet : toutes les fonctions prévues pour la démonstration fonctionnent.
4. Arrêt des nouveautés : on ne fait plus que corriger, tester et répéter.
5. Répétitions : au moins deux, chronométrées, la seconde sans notes.

Si le temps manque, ce que nous gardons dans tous les cas : le chiffrement de bout en bout, les règles d'accès, la sortie rapide, et la démonstration que la base du serveur ne contient rien de lisible. Ce que nous abandonnons en premier : la vidéo, puis l'espace d'administration.

## 7. Points à décider ensemble

Ce document ne fixe pas les choix techniques. L'équipe doit encore décider :

- les technologies de l'application mobile et du serveur, le type de base de données et l'hébergement ;
- les outils de travail commun (dépôt du code, messagerie, suivi des tâches) ;
- le responsable de chaque bloc ;
- le nom de l'équipe ;
- où et comment la démonstration sera exécutée le jour J, en évitant de dépendre du réseau du campus.

## 8. Démarches à vérifier

- Confirmer par e-mail la composition de l'équipe et son nom. La date limite indiquée était le lundi 21 décembre : si le message n'est pas parti, il faut l'envoyer sans attendre.
- Rendre accessible au jury le lien vers le code.
- Exporter les écrans Stitch en images pour que tous les blocs travaillent à partir des mêmes maquettes.
- Prévoir le matériel de démonstration : un téléphone, un appareil de secours, un ordinateur pour le serveur, un moyen de connexion personnel.
