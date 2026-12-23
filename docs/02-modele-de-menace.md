# 02 — Modèle de menace

Méthode : **STRIDE** appliqué à un **diagramme de flux de données**, complété par des **arbres d'attaque**, des **cas d'abus** et une **cotation du risque** (module 2 du cours : analyse qualitative probabilité × impact).

## 1. Actifs à protéger

| ID | Actif | Pourquoi c'est critique | Critères CIA+ |
|---|---|---|---|
| A1 | **Identité de l'élève** (même si jamais collectée) | Représailles | Confidentialité |
| A2 | **Contenu des signalements** (texte, audio, vidéo, image) | Preuve, intimité de mineurs | Confidentialité, Intégrité |
| A3 | **Existence du signalement** (« cet élève a signalé ») | Suffit à déclencher des représailles | Confidentialité |
| A4 | **Clé privée du référent** | Déchiffre tout | Confidentialité |
| A5 | **Reçu secret de l'élève** | Seul lien avec son dossier | Confidentialité |
| A6 | **Comptes staff** (référent, admin) | Accès au back-office | Authenticité |
| A7 | **Disponibilité du service** | Un élève en détresse doit pouvoir signaler | Disponibilité |
| A8 | **Journal d'audit** | Non-répudiation des actions staff | Intégrité |
| A9 | **Métadonnées** (heure, taille, fréquence, IP) | Recoupement et désanonymisation | Confidentialité |

## 2. Adversaires

| ID | Adversaire | Capacités | Motivation | Priorité |
|---|---|---|---|---|
| **H1** | Harceleur avec **accès physique** au téléphone déverrouillé | Voit l'écran, ouvre les apps, fouille la galerie, les notifications, les récents | Découvrir/punir un signalement | **Critique** |
| **H2** | Harceleur **élève sur le même Wi-Fi** | Observe le trafic de l'école, voit les domaines contactés | Idem | Haute |
| **H3** | Harceleur **utilisateur de la plateforme** | Crée des dossiers, tente IDOR, énumération, brute force, spam | Lire les dossiers d'autrui, saturer | Haute |
| **H4** | **Opérateur du serveur curieux ou compromis** | Lit la base, les logs, les blobs, modifie le code serveur | Voir les contenus, substituer des clés | Haute |
| **H5** | **Référent malveillant ou compromis** (proche du harceleur, téléphone volé) | Lit les dossiers de son établissement | Identifier le signaleur, faire fuiter | Moyenne |
| **H6** | **Administrateur malveillant** | Gère comptes et codes | Se faire passer pour un référent, insérer une clé | Moyenne |
| **H7** | **Attaquant externe** Internet | Scan, injection, DoS, vol de dépendances | Opportuniste | Moyenne |
| **H8** | **Analyse forensique** du téléphone saisi (police scolaire, adulte hostile avec outils) | Extraction du stockage | Preuve | Basse (hors périmètre fort) |
| **H9** | **Logiciel espion/rooté** sur le téléphone | Lit la mémoire, enregistre l'écran | Surveillance | Hors périmètre |

## 3. Frontières de confiance et flux (DFD)

```mermaid
flowchart TB
    subgraph TB1["Frontière 1 — Appareil élève (hostile possible : H1, H8, H9)"]
        E["Élève"] --> UI["UI calculatrice / coffre"]
        UI --> CRY["Module crypto (libsodium)"]
        CRY --> KS[("Keystore")]
    end
    subgraph TB2["Frontière 2 — Réseau (H2, H7)"]
        NET["Internet / Wi-Fi école"]
    end
    subgraph TB3["Frontière 3 — Serveur (H4 : non fiable pour la confidentialité)"]
        PX["Reverse proxy Caddy"] --> API["FastAPI"]
        API --> DB[("PostgreSQL : chiffré")]
        API --> BL[("Blobs : chiffrés")]
    end
    subgraph TB4["Frontière 4 — Appareil référent (confiance élevée, H5)"]
        R["Référent"] --> RUI["App référent"] --> RCRY["Crypto + clé privée"]
    end
    CRY -- "F1: enveloppe chiffrée + TLS" --> NET
    NET --> PX
    API -- "F2: enveloppes" --> RUI
    A["Admin (H6)"] -. "F3: gestion comptes, sans contenu" .-> API
```

## 4. STRIDE par composant

| Menace | Cible | Scénario | Contre-mesure | Test |
|---|---|---|---|---|
| **S**poofing | Référent | Vol de mot de passe | Argon2id + **TOTP obligatoire**, verrouillage progressif, jetons liés à l'appareil | T-AUTH-01..05 |
| S | Serveur | Faux serveur (MITM sur Wi-Fi école) | TLS 1.2+ avec **épinglage de l'autorité** dans l'app (seules les racines Let's Encrypt sont acceptées ; un certificat d'une autre autorité est refusé, testé) | T-NET-01 |
| S | Clé du référent | Le serveur/admin substitue sa propre clé publique | **Empreinte vérifiable hors bande** + épinglage au premier usage (TOFU) | T-CRY-04 |
| **T**ampering | Messages | Modification/rejeu/réordonnancement par le serveur | AEAD avec **AAD = (version, id dossier, direction, seq)** | T-CRY-02 |
| T | Statut du dossier | Saut d'état illégal | **Machine à états** validée dans le domaine | T-DOM-01 |
| T | Journal | Effacement d'une action admin | Chaîne de hachage append-only | T-AUD-01 |
| **R**epudiation | Staff | « Ce n'est pas moi qui ai supprimé » | Audit chaîné + MFA + identité nominative | T-AUD-02 |
| **I**nformation disclosure | Contenu | Lecture de la base | E2EE : base = octets opaques | **Démo live** |
| I | Métadonnées | Heure/taille/IP révèlent le signaleur | Horodatage arrondi à l'heure, **remplissage par paliers**, IP non journalisée | T-META-01 |
| I | Énumération | Distinguer « dossier inexistant » de « interdit » | Réponse **404 uniforme**, temps constant | T-ENUM-01 |
| I | Fuite par erreur | Trace de pile, SQL en réponse | Gestionnaire d'exceptions global, `problem+json` générique | T-ERR-01 |
| I | Appareil | Capture d'écran, récents, presse-papiers, sauvegarde | `FLAG_SECURE`, `allowBackup=false`, pas de presse-papiers | T-MOB-03..06 |
| **D**enial of service | API | Inondation de créations de dossiers | Limitation de débit, **preuve de travail**, code d'établissement tournant, quotas de taille | T-DOS-01 |
| D | Stockage | Blob géant | Limite stricte de taille + quota par dossier | T-UP-01 |
| **E**levation of privilege | Autorisation | IDOR : un élève/référent lit un dossier tiers | Portée par établissement **dans le dépôt de données** + policy + RLS | T-IDOR-01..03 |
| E | Audience JWT | Un jeton référent appelle `/admin` | `aud` et clés de signature distinctes par surface | T-JWT-03 |
| E | Injection | SQLi, commande, désérialisation | ORM paramétré, Pydantic strict, aucune exécution shell | T-INJ-01..04 |
| E | Upload | Fichier exécutable stocké puis servi | Blobs **opaques** hors racine web, `octet-stream`, `nosniff`, jamais exécutés | T-UP-02 |

## 5. Arbres d'attaque (objectif : « savoir qu'Aïcha a signalé »)

```
But : H1 découvre que l'élève a signalé
├─ Trouver l'app
│   ├─ Voir l'icône ............................ contré : icône/nom = calculatrice
│   ├─ Liste des apps / Paramètres ............. résiduel : le paquet existe (voir §7)
│   └─ Taper dans la calculatrice .............. contré : calculatrice 100 % fonctionnelle
├─ Ouvrir le coffre
│   ├─ Deviner le code secret .................. contré : verrou progressif + effacement après N échecs
│   └─ Regarder par-dessus l'épaule ............ résiduel : code visible à la saisie → mode contrainte
├─ Lire des traces
│   ├─ Notifications ........................... contré : aucune notification pour l'élève
│   ├─ Galerie / fichiers ...................... contré : captures, audio, vidéo restent en mémoire/stockage privé chiffré
│   ├─ Récents (vignette) ...................... contré : FLAG_SECURE
│   ├─ Presse-papiers .......................... contré : désactivé dans le coffre
│   ├─ Sauvegarde cloud/adb backup ............. contré : allowBackup=false
│   └─ Historique réseau du téléphone .......... résiduel : DNS/Wi-Fi (voir §7)
└─ Intercepter le réseau
    ├─ Lire le contenu ......................... contré : TLS + E2EE
    ├─ Voir le domaine contacté ................ résiduel : domaine neutre, SNI visible
    └─ Corréler heure/volume ................... atténué : paliers de taille, pas de push
```

## 6. Cas d'abus (module « abuse case design »)

| ID | Abus | Atténuation |
|---|---|---|
| AB-01 | Un harceleur crée de **faux signalements** contre sa victime pour la discréditer | Le référent traite chaque signalement comme un témoignage non vérifié ; aucune sanction automatique ; la plateforme n'expose jamais d'« accusé » identifié |
| AB-02 | **Spam** de milliers de dossiers pour noyer le référent | Preuve de travail à la création, limites par IP éphémère, code d'établissement tournant, tri par statut |
| AB-03 | **Force brute** sur le reçu pour lire un dossier | Reçu 128 bits (infaisable) + limitation de débit + verrouillage |
| AB-04 | Le harceleur obtient le **reçu papier** de la victime | Reçu non écrit par défaut ; option de régénération/retrait du dossier côté serveur |
| AB-05 | Un référent proche du harceleur **détourne** un dossier | Feuille de route : escalade vers un second référent ; journal d'audit des lectures |
| AB-06 | L'admin **invite un faux référent** qui lit les nouveaux dossiers | Invitation à usage unique, **empreinte de clé à valider** par l'établissement, double validation (feuille de route) |
| AB-07 | Danger immédiat (auto-agression) signalé | Procédure d'urgence documentée dans le coffre (numéros locaux à renseigner par l'établissement) |
| AB-08 | Pièce jointe **piégée** envoyée au référent | Le client référent ne rend que des formats médias via décodeurs sûrs ; jamais d'« ouvrir avec » |

## 7. Risques résiduels et limites assumées

| Risque | Pourquoi on ne peut pas le supprimer | Mitigation / posture |
|---|---|---|
| **R-01** Présence du paquet APK sur le téléphone | Une app installée est détectable via les paramètres, ADB, l'analyse forensique | Nom et icône neutres ; calculatrice réellement utile ; **ne jamais promettre l'invisibilité** |
| **R-02** Appareil rooté, accessibilité malveillante, spyware | Le système est compromis sous l'app | Hors périmètre ; détection de root = signal d'alerte, pas une garantie (contournable : cf. cours module 12, désassemblage avec JADX) |
| **R-03** Métadonnées réseau (SNI, DNS, volumes) | Le FAI/Wi-Fi voit une connexion | Domaine neutre, paliers de taille, pas de push ; feuille de route : trafic de couverture, Tor |
| **R-04** Pas de secret de transmission parfait en v1 | Clés statiques par dossier | **Rotation de la clé du référent par époque, avec destruction des anciennes clés (livrée, [22](22-rotation-des-cles.md))** : une clé volée n'ouvre qu'une époque ; rétention courte ; feuille de route Double Ratchet ([ADR-004](13-decisions-adr.md), [ADR-014](13-decisions-adr.md)) |
| **R-05** Référent compromis = tout son périmètre lisible | Il est le destinataire légitime | MFA, verrouillage d'appareil, journal des lectures, multi-référents |
| **R-06** Substitution de clé par un serveur actif au premier contact | TOFU | Vérification d'empreinte hors bande (affiche scolaire) |
| **R-07** Pas d'analyse antivirus des pièces jointes côté serveur | Les blobs sont opaques | Traitement côté client référent en bac à sable, formats restreints |
| **R-08** Observation par-dessus l'épaule du code secret | Facteur humain | Mode contrainte, clavier calculatrice, délai avant effacement |

## 8. Cotation (probabilité × impact, échelle 1–5)

| Risque | P | I | Score | Réponse |
|---|---|---|---|---|
| H1 découvre l'app/le coffre | 4 | 5 | **20** | Déguisement + code + panique + FLAG_SECURE |
| H4 lit la base | 3 | 5 | **15** | E2EE (impact réduit à 1) |
| H3 IDOR / énumération | 4 | 4 | **16** | Policies + 404 uniforme + tests automatisés |
| H7 injection/web | 3 | 4 | 12 | ORM, validation, CI SAST |
| H2 corrélation réseau | 3 | 3 | 9 | Paliers, domaine neutre |
| H5 référent compromis | 2 | 5 | 10 | MFA + audit |
| H9 spyware | 2 | 5 | 10 | Accepté, documenté |
| AB-02 spam | 4 | 3 | 12 | PoW + quotas |

Seuil de traitement : tout score ≥ 12 a une contre-mesure **testée** avant la démo.
