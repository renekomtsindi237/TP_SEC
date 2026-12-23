# Protocole de chiffrement et modèle de menace, expliqués

*Synthèse pédagogique du projet Sentinelle (Défi 3, « Alerte en sécurité »). Elle reprend et vulgarise les documents [05 — Cryptographie](05-cryptographie.md) et [02 — Modèle de menace](02-modele-de-menace.md), où se trouve le détail technique.*

## 1. L'idée en trois phrases

1. Quand un élève écrit un signalement, **son téléphone le chiffre avant tout envoi**. Le serveur ne reçoit qu'un message illisible.
2. **Seul le référent** de l'établissement possède la clé qui permet de le lire. Ni le serveur, ni l'hébergeur, ni l'administrateur, ni un pirate qui volerait toute la base de données ne peuvent le déchiffrer.
3. Tout cela repose sur des **outils cryptographiques éprouvés** (libsodium). Nous n'avons inventé aucun algorithme.

> **Image mentale.** Le signalement est une lettre. L'élève la ferme dans un coffre dont **seul le référent a la clé**. Le serveur est un facteur : il transporte le coffre, le range, le remet, mais ne peut pas l'ouvrir et ne sait même pas qui l'a posté.

## 2. Qu'est-ce qui est chiffré, qu'est-ce qui reste visible ?

| Information | État | Explication |
|---|---|---|
| Texte du signalement | **Chiffré** | Illisible hors du téléphone de l'élève et de celui du référent |
| Message vocal, image, vidéo | **Chiffré** (par blocs) | Chaque bloc est protégé ; une troncature ou une altération est détectée |
| Nom, type et taille réelle des fichiers | **Chiffré** | Ils sont placés *à l'intérieur* du message chiffré |
| Heure exacte d'écriture | **Chiffrée** | Le serveur n'a qu'une heure arrondie |
| Identité de l'élève | **Jamais collectée** | Pas de compte, d'e-mail, de numéro de téléphone |
| Établissement concerné | Visible du serveur | Nécessaire pour router le message vers le bon référent |
| Taille approximative | Visible, **par paliers** | Paliers de 512 octets, 2 Kio, 8 Kio, 32 Kio : la longueur exacte est masquée |
| Statut du dossier (reçu, en cours, clos) | Visible du serveur | Utile pour la gestion, sans révéler le contenu |

## 3. « Pas de cryptographie maison » : ce que cela veut dire

**Pourquoi c'est une règle absolue.** Un algorithme de chiffrement qui paraît solide à son auteur peut être cassé en quelques heures par un spécialiste. Les algorithmes dignes de confiance sont ceux que la communauté internationale analyse depuis des années. Inventer le sien, c'est parier la sécurité d'élèves sur un code que personne n'a relu.

**Ce que nous utilisons**, tout vient de la bibliothèque **libsodium** (auditée, utilisée dans de très nombreux produits) :

| Besoin en langage simple | Outil (standard) | Rôle |
|---|---|---|
| Se mettre d'accord sur une clé secrète sans jamais l'envoyer | **X25519** (échange de clés, RFC 7748) | Élève et référent calculent chacun de leur côté le même secret |
| Chiffrer **et** garantir que personne n'a modifié le message | **XChaCha20-Poly1305** (chiffrement authentifié ; variante de ChaCha20-Poly1305, RFC 8439) | Confidentialité + intégrité en une seule opération |
| Chiffrer de gros fichiers morceau par morceau | **secretstream** (libsodium) | Voix, vidéo, images |
| Fabriquer plusieurs clés distinctes à partir d'un secret | **HKDF** (RFC 5869) | Une clé par usage, jamais réutilisée |
| Transformer un mot de passe en clé | **Argon2id** (RFC 9106) | Résiste aux attaques par machines spécialisées |
| Empreinte d'une clé (à comparer à voix haute) | **BLAKE2b** | Détecter une fausse clé |
| Hasard imprévisible | Générateur système sécurisé | Reçu, nonces, clés de fichiers |

**Ce que nous écrivons nous-mêmes** : uniquement l'*assemblage* de ces briques (dans quel ordre, avec quels paramètres). C'est la partie délicate. Pour la contrôler :

- toute la cryptographie passe par **un seul module** (une « façade ») au lieu d'être dispersée dans l'application ;
- chaque propriété est **testée** : aller-retour, altération d'un octet, rejeu d'un message, troncature d'un fichier ;
- le code de chiffrement est **relu par une deuxième personne** avant fusion ;
- **interdits** : MD5, SHA-1, AES-ECB, chiffrement sans authentification, générateur aléatoire ordinaire.

## 4. Le protocole pas à pas

### Les trois idées à comprendre

- **Clé publique / clé privée.** Chaque partie possède deux clés liées. La publique peut être connue de tous ; la privée ne quitte jamais son appareil. Avec la clé privée de l'un et la clé publique de l'autre, **les deux calculent exactement le même secret partagé**, sans jamais l'envoyer.
- **Chiffrement authentifié.** Chaque message est scellé avec une « étiquette ». Si quelqu'un modifie ne serait-ce qu'un octet, l'étiquette ne correspond plus et le message est **rejeté**.
- **Données associées (AAD).** On lie le message à son contexte (quel dossier, quelle direction, quel numéro). Si un serveur malveillant déplace, rejoue ou réordonne des messages, l'étiquette échoue.

### Déroulement d'un signalement

```mermaid
sequenceDiagram
    autonumber
    participant E as Téléphone de l'élève
    participant S as Serveur (ne voit que du chiffré)
    participant R as Téléphone du référent
    Note over R,S: Prérequis : clé publique du référent publiée
    E->>S: Je veux la clé publique de mon établissement
    S-->>E: Clé publique du référent et son empreinte
    E->>E: Crée un reçu secret de 128 bits et en dérive ses clés
    E->>E: Calcule le secret partagé avec la clé publique du référent
    E->>E: Chiffre le message et le complète à une taille fixe
    E->>S: Envoie le message chiffré (aucune identité)
    S->>S: Stocke des octets illisibles
    R->>S: Récupère le dossier
    S-->>R: Message chiffré et clé publique du dossier
    R->>R: Calcule le même secret partagé et déchiffre
    R->>S: Répond (chiffré de la même façon)
    E->>S: Relit la réponse avec son reçu
```

### Les pièces jointes

1. Le téléphone tire une clé aléatoire de fichier (256 bits).
2. Le fichier est découpé en blocs de 64 Ko, chaque bloc chiffré et authentifié ; le dernier porte une balise de fin, donc **un fichier tronqué est détecté**.
3. Les images sont d'abord nettoyées (suppression de la position GPS et des métadonnées) et ré-encodées côté téléphone.
4. La clé du fichier voyage **à l'intérieur du message chiffré**, jamais en clair.
5. Le référent télécharge, vérifie l'empreinte du fichier, déchiffre, puis l'affiche avec un décodeur sûr (jamais « ouvrir avec une autre application »).

### L'anonymat sans compte

L'élève n'a pas de compte. Il a un **reçu secret** de 128 bits (affiché comme 12 mots). De ce reçu dérivent à la fois son « mot de passe » pour accéder au dossier et ses clés de chiffrement. Le serveur ne garde qu'une **empreinte irréversible** de ce mot de passe : même avec toute la base, on ne peut pas se faire passer pour l'élève. **Contrepartie assumée** : perdre le reçu, c'est perdre l'accès au dossier, car « mot de passe oublié » obligerait à connaître l'élève.

## 5. Ce que le protocole garantit, et ce qu'il ne garantit pas

| Propriété | Garantie ? | Comment / pourquoi |
|---|---|---|
| **Confidentialité** du contenu | ✔ Oui | Seul le référent déchiffre ; le serveur est « zero-knowledge » |
| **Intégrité** (rien n'est modifié) | ✔ Oui | Chiffrement authentifié |
| **Pas de rejeu ni de déplacement** | ✔ Oui | Données associées : dossier, direction, numéro d'ordre |
| **Authenticité du référent** | ◐ En grande partie | Empreinte de clé à vérifier hors bande ; limite : au tout premier contact, un serveur actif pourrait tricher si personne ne compare l'empreinte |
| **Anonymat de l'élève** | ✔ Oui, au niveau applicatif | Aucun identifiant collecté ; reste la limite du réseau et du téléphone |
| **Masquage de la taille des messages** | ◐ Partiel | Paliers de remplissage ; une très grosse pièce jointe reste reconnaissable |
| **Secret de transmission parfait** (compromission future sans lecture du passé) | ✘ **Non en v1** | Choix assumé : un mécanisme « Double Ratchet » mal implémenté en une nuit serait pire. Compensation : rétention courte et **rotation des clés du référent par époque avec destruction (livrée)** : une clé volée n'ouvre qu'une époque. Cliquet par message prévu en v2 |
| **Protection d'un téléphone infecté par un espion** | ✘ Non | Hors du pouvoir d'une application |

## 6. Le modèle de menace expliqué

### 6.1 La méthode : quatre questions

Un modèle de menace n'est pas une liste de technologies. Il répond à quatre questions simples :

1. **Qu'est-ce qu'on protège ?** (les actifs)
2. **Contre qui ?** (les adversaires)
3. **Comment pourraient-ils s'y prendre ?** (les scénarios d'attaque)
4. **Que fait-on, et que reste-t-il ?** (les défenses et les limites)

### 6.2 Ce qu'on protège (par ordre de gravité)

| Actif | Pourquoi c'est critique |
|---|---|
| **L'identité du signaleur** | Une révélation entraîne des représailles |
| **Le simple fait qu'il ait signalé** | Même sans contenu, savoir « il a parlé » suffit à le punir |
| **Le contenu** (texte, voix, vidéo) | Intimité de mineurs, éléments de preuve |
| **La clé privée du référent** | Elle ouvre tous les dossiers |
| **Le reçu secret de l'élève** | Seul lien avec son dossier |
| **Les métadonnées** (heures, tailles, IP) | Elles permettent de recouper et de deviner |

### 6.3 Contre qui

| Adversaire | Ce qu'il peut faire | Priorité |
|---|---|---|
| **Le harceleur qui tient le téléphone** | Voir l'écran, ouvrir les applications, fouiller galerie, notifications, applications récentes | **Critique** |
| **Le harceleur sur le Wi-Fi de l'école** | Observer le trafic et les noms de domaines contactés | Haute |
| **Le harceleur utilisateur de la plateforme** | Créer des dossiers, essayer de lire ceux des autres, saturer le service | Haute |
| **L'hébergeur du serveur, curieux ou piraté** | Lire la base, les journaux, les fichiers, modifier le serveur | Haute |
| **Un référent compromis** (proche du harceleur, téléphone volé) | Lire les dossiers de son établissement | Moyenne |
| **Un administrateur malveillant** | Créer de faux comptes, tenter d'insérer une fausse clé | Moyenne |
| **Un pirate extérieur** | Scans, injections, déni de service | Moyenne |
| **Un téléphone rooté ou espionné** | Lire la mémoire et l'écran | **Hors périmètre** |

Chaque adversaire est classé selon ce qu'il peut faire, **pas** selon sa gentillesse supposée : l'hébergeur et l'administrateur sont traités comme des adversaires potentiels, pas comme des alliés.

### 6.4 Où passent les données : les frontières de confiance

```mermaid
flowchart LR
    subgraph T1["Téléphone de l'élève : peut être hostile"]
        A["Application<br/>chiffre et déchiffre"]
    end
    subgraph T2["Réseau : lisible par tiers"]
        N["Wi-Fi / Internet"]
    end
    subgraph T3["Serveur : non fiable pour la confidentialité"]
        B["API et base de données<br/>ne voient que du chiffré"]
    end
    subgraph T4["Téléphone du référent : confiance élevée"]
        C["Application référent<br/>clé privée ici seulement"]
    end
    A -- "message chiffré dans TLS" --> N --> B --> C
```

Règle d'or : **chaque fois que les données franchissent une frontière, elles sont déjà chiffrées.** Si une frontière tombe (réseau espionné, serveur piraté), le contenu reste protégé par les autres couches.

### 6.5 Six scénarios d'attaque racontés

**Scénario 1 — Le harceleur prend le téléphone de la victime.**
*Ce qu'il tente* : regarder l'écran, ouvrir toutes les applications, consulter les notifications et les applications récentes.
*Ce que nous faisons* : l'application ressemble à une calculatrice qui fonctionne vraiment ; le coffre ne s'ouvre qu'avec un code suivi de « = » ; aucune notification vers l'élève ; captures d'écran et vignettes des récents bloquées ; pas de copie vers la galerie ; bouton « Quitter vite » ; effacement qui détruit les clés.
*Ce qui reste* : l'application est **installée** donc détectable dans les paramètres. Nous ne promettons jamais l'invisibilité.

**Scénario 2 — Le harceleur observe le Wi-Fi de l'école.**
*Ce qu'il tente* : lire ce qui circule, ou se faire passer pour le serveur.
*Ce que nous faisons* : connexion chiffrée (TLS) **avec épinglage de l'autorité de certification** : l'application n'accepte que les certificats émis par Let's Encrypt et refuse un faux certificat d'une autre autorité ; en plus, le contenu est déjà chiffré de bout en bout ; messages remplis à taille fixe.
*Ce qui reste* : le nom du domaine contacté peut être vu (domaine neutre choisi).

**Scénario 3 — Le serveur est piraté ou l'hébergeur est curieux.**
*Ce qu'il obtient* : des octets illisibles, des heures arrondies, des statuts. **Pas un seul mot d'un signalement, pas d'identité.**
*Ce que nous faisons* : chiffrement de bout en bout, aucune clé privée côté serveur, base non exposée, aucune donnée sensible dans les journaux.
*Preuve en démo* : interrogation de la base devant le jury, le texte n'apparaît nulle part.

**Scénario 4 — Un élève cherche à lire le dossier d'un autre.**
*Ce qu'il tente* : deviner des identifiants, modifier une adresse, forcer un reçu.
*Ce que nous faisons* : identifiants aléatoires non devinables ; reçu de 128 bits (impossible à deviner) ; refus uniforme « introuvable » pour ne rien révéler ; limitation de débit et preuve de travail ; vérification des droits à trois niveaux indépendants (règle métier, requête, base de données).

**Scénario 5 — Un faux serveur donne au référent une fausse clé publique.**
*Ce qu'il tente* : s'insérer au milieu pour lire les échanges.
*Ce que nous faisons* : l'**empreinte** de la clé du référent est affichée dans l'établissement et comparable par l'élève ; l'application mémorise la clé et alerte si elle change.
*Ce qui reste* : tant que personne ne compare l'empreinte au premier contact, cette attaque est possible. Nous le disons.

**Scénario 6 — Le téléphone du référent est volé ou le référent est malveillant.**
*Ce qu'il obtient* : les dossiers de son établissement, pas ceux des autres.
*Ce que nous faisons* : compte protégé par mot de passe fort **et** code à usage unique (MFA) ; clé privée stockée dans le coffre matériel du téléphone ; journal d'audit des actions ; rotation annuelle de la clé.
*Ce qui reste* : un référent compromis voit son périmètre. Piste : transfert vers un second référent.

### 6.6 La méthode STRIDE en bref

STRIDE passe en revue six familles de menaces sur chaque composant :

| Famille | Question | Exemple chez nous | Défense |
|---|---|---|---|
| **S**poofing (usurpation) | Peut-on se faire passer pour quelqu'un ? | Voler le compte d'un référent | Mot de passe fort + code à usage unique |
| **T**ampering (altération) | Peut-on modifier des données ? | Un serveur altère un message | Chiffrement authentifié |
| **R**epudiation | Peut-on nier une action ? | Un admin nie une suppression | Journal d'audit chaîné |
| **I**nformation disclosure (fuite) | Peut-on lire ce qu'on ne devrait pas ? | Lecture de la base | Chiffrement de bout en bout |
| **D**enial of service | Peut-on empêcher l'usage ? | Inondation de faux dossiers | Limitation de débit, preuve de travail |
| **E**levation of privilege | Peut-on obtenir plus de droits ? | Un référent accède à un autre établissement | Contrôle des droits à trois niveaux |

### 6.7 Les abus possibles du système lui-même

| Abus | Réponse |
|---|---|
| Un harceleur dépose de **faux signalements** contre sa victime | Un signalement est un *témoignage*, jamais un verdict ; aucune sanction automatique ; traitement humain |
| **Spam** pour noyer le référent | Preuve de travail, code d'établissement renouvelé, quotas |
| Une **pièce jointe piégée** envoyée au référent | Formats limités, décodeurs sûrs, aucune ouverture externe |
| Un administrateur invite un **faux référent** | Invitation à usage unique, empreinte de clé à valider par l'établissement |
| **Danger immédiat** (auto-agression) | Procédure d'urgence dans l'application, numéros fournis par l'établissement |

### 6.8 Évaluation des risques

Nous notons chaque risque de 1 à 5 en **probabilité** et en **impact** ; le produit donne le score (méthode qualitative du cours de gestion des risques).

| Risque | Probabilité | Impact | Score | Réponse principale |
|---|---|---|---|---|
| Le harceleur découvre l'application ou le coffre | 4 | 5 | **20** | Déguisement, code, panique, écran protégé |
| Accès d'un utilisateur à un dossier tiers | 4 | 4 | **16** | Contrôles de droits, réponses uniformes, tests automatisés |
| Lecture de la base par l'hébergeur | 3 | 5 | **15** | Chiffrement de bout en bout (l'impact tombe à 1) |
| Spam / inondation | 4 | 3 | 12 | Preuve de travail, quotas |
| Injection ou attaque web | 3 | 4 | 12 | Requêtes paramétrées, validation, analyse statique |
| Référent compromis | 2 | 5 | 10 | MFA, audit |
| Téléphone espionné | 2 | 5 | 10 | Accepté et documenté |
| Corrélation par le réseau | 3 | 3 | 9 | Paliers de taille, domaine neutre |

Règle d'équipe : tout risque noté **12 ou plus** a une défense **testée** avant la démonstration.

## 7. Limites assumées, dites franchement

1. **Le paquet de l'application reste présent** sur le téléphone. Nom et icône neutres, jamais d'invisibilité promise.
2. **Un téléphone infecté** par un logiciel espion contourne tout : hors périmètre.
3. **Les métadonnées réseau** (qu'une connexion a eu lieu) ne sont pas totalement cachées : piste Tor et trafic de couverture.
4. **Pas de secret de transmission parfait en v1** : atténué par la rétention courte et la rotation des clés par époque (une clé volée n'ouvre qu'une époque ; une clé détruite n'ouvre plus rien).
5. **Premier contact** : sans comparaison d'empreinte, un serveur actif pourrait fournir une fausse clé.
6. **Pas d'antivirus côté serveur** : les fichiers étant chiffrés, il ne peut rien analyser. Le contrôle est fait par les applications.

Une sécurité honnête vaut mieux qu'une promesse impossible à tenir.

## 8. Comment nous le prouvons

| Preuve | Ce qu'elle démontre |
|---|---|
| Interrogation de la base devant le jury | Le serveur ne contient aucun clair |
| Test d'altération d'un octet / rejeu d'un message | Le message est rejeté |
| Matrice de droits automatisée | Aucun accès entre établissements |
| `sqlmap`, force brute, jetons falsifiés, décompilation de l'APK avec JADX | Nous avons attaqué notre propre application |
| Capture d'écran refusée, vignette vide, effacement | La furtivité tient à l'écran |

## 9. Glossaire

| Terme | Sens simple |
|---|---|
| **Chiffrement de bout en bout (E2EE)** | Seuls l'expéditeur et le destinataire peuvent lire ; les intermédiaires ne voient que du brouillé |
| **Zero-knowledge** | Le serveur ne sait rien du contenu |
| **Clé publique / privée** | Paire de clés liées : on partage la publique, on garde la privée |
| **X25519** | Méthode moderne pour créer un secret commun à partir de deux paires de clés |
| **AEAD** | Chiffrement qui protège aussi contre la modification |
| **Nonce** | Valeur à usage unique ajoutée à chaque chiffrement |
| **AAD** | Contexte lié au message (dossier, direction, numéro) |
| **HKDF** | Fabrique plusieurs clés distinctes à partir d'un secret |
| **Argon2id** | Transforme un mot de passe en clé en résistant aux attaques massives |
| **Empreinte (fingerprint)** | Résumé court d'une clé, à comparer pour détecter une fausse clé |
| **Épinglage (pinning)** | L'application n'accepte qu'une clé de serveur connue d'avance |
| **MITM** | Attaquant placé au milieu d'une communication |
| **TOFU** | « Trust on first use » : on fait confiance à la première clé vue, puis on alerte si elle change |
| **IDOR** | Accès à la ressource d'un autre en changeant un identifiant |
| **MFA / TOTP** | Seconde preuve d'identité avec un code temporaire |
| **Secret de transmission parfait** | Voler une clé aujourd'hui ne permet pas de lire les échanges passés |
| **STRIDE** | Six familles de menaces : usurpation, altération, répudiation, fuite, déni de service, élévation de privilèges |

## 10. Références

- libsodium : https://doc.libsodium.org
- RFC 7748 (X25519) · RFC 8439 (ChaCha20-Poly1305) · RFC 5869 (HKDF) · RFC 9106 (Argon2) · RFC 6238 (TOTP)
- XChaCha20-Poly1305 : projet de spécification IETF *draft-irtf-cfrg-xchacha*
- OWASP Top 10 (2025), OWASP Mobile Top 10, OWASP MASVS
- Cours « Sécurité des applications web et mobiles » : modules 1, 2, 3, 8, 12
