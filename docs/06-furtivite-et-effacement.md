# 06 — Furtivité et effacement des traces

**Objectif** : qu'un harceleur qui tient le téléphone, regarde l'écran ou observe le Wi-Fi n'apprenne rien d'exploitable.
**Posture** : la furtivité est une **couche de réduction de risque, pas une garantie**. On la complète toujours par le chiffrement (qui, lui, protège même si la furtivité échoue) et par l'honnêteté sur ses limites.

## 1. Les cinq couches

```mermaid
flowchart LR
    L1["1. Apparence<br/>icône et nom neutres"] --> L2["2. Accès<br/>code secret + verrouillage progressif"]
    L2 --> L3["3. Session<br/>aucune fuite d'écran / presse-papiers / notif"]
    L3 --> L4["4. Données locales<br/>chiffrées ou absentes"]
    L4 --> L5["5. Urgence<br/>sortie rapide et effacement"]
```

## 2. Couche 1 — Apparence (déguisement)

| Mesure | Mise en œuvre | Limite |
|---|---|---|
| **Calculatrice fonctionnelle** comme écran d'accueil | Écran Flutter `CalculatorScreen` complet (opérations, historique effaçable) | Une calculatrice qui ne marche pas serait suspecte : elle doit marcher |
| **Nom et icône neutres** | Android `activity-alias` : composants activés/désactivés via `PackageManager.setComponentEnabledSetting` pour passer de « Calculatrice » à « Notes » ou « Météo » | L'app reste listée dans *Paramètres → Applications* (R-01) ; le changement peut fermer l'app quelques secondes |
| **Nom de paquet neutre** | `com.exemple.calc` plutôt que `...harcelement...` | Visible en analyse |
| **Aucune chaîne parlante** dans les ressources non protégées | Textes du coffre chargés seulement après déverrouillage ; obfuscation Dart (`--obfuscate --split-debug-info`) | JADX/strings révèlent encore beaucoup : cf. cours module 12 ; on ne se fie pas à l'obscurité |
| **Pas de « Se connecter avec… »** ni lien store parlant | — | — |

**Stratégie (patron *Strategy*)** : `DisguiseStrategy` { Calculator, Notes, Weather } ; le coffre ne dépend pas du déguisement.

## 3. Couche 2 — Accès

| Mécanisme | Détail |
|---|---|
| **Code secret + `=`** | Sur la calculatrice : saisir `1234=` ouvre le coffre ; tout autre calcul reste un calcul. Aucune indication d'erreur |
| **Verrouillage progressif** | Après 3 échecs : délai 30 s, puis 5 min, puis 1 h (côté appareil, stocké dans Keystore, résistant au redémarrage) |
| **Effacement après N échecs** | Option (par défaut 10) : crypto-effacement total |
| **Code de contrainte** *(Should)* | Un second code ouvre un coffre **leurre vide** ; l'élève peut le montrer sous la menace, le vrai coffre reste invisible |
| **Biométrie** | Optionnelle, **désactivée par défaut** : un harceleur peut forcer l'empreinte d'un élève endormi ou contraint |
| **Auto-verrouillage** | À la mise en arrière-plan (`AppLifecycleState.paused`), à l'extinction d'écran, après 60 s d'inactivité |

## 4. Couche 3 — Aucune fuite pendant l'usage

| Fuite potentielle | Contre-mesure |
|---|---|
| Capture d'écran / enregistrement d'écran / vignette des récents | `WindowManager.LayoutParams.FLAG_SECURE` sur toutes les pages du coffre |
| Presse-papiers | Champs avec `enableInteractiveSelection: false`, pas de « Copier » dans le coffre |
| Clavier : dictionnaire/suggestions mémorisant les mots | `autocorrect: false`, `enableSuggestions: false`, `keyboardType` sécurisé ; **attention** : certains claviers tiers enregistrent malgré tout (risque noté) |
| Notifications | **Aucune** vers l'élève (ni locale ni push). Pas de FCM côté élève |
| Galerie | Les médias capturés vont directement en mémoire/stockage privé de l'app puis chiffrement ; jamais dans `DCIM` |
| Journaux (`logcat`, crash) | Aucun SDK d'analytique/crash ; `debugPrint` interdit en release ; lint dédié |
| Sauvegarde | `android:allowBackup="false"`, `android:fullBackupContent="false"`, `dataExtractionRules` vides |
| Accessibilité/superposition | Vérification d'`overlay` (signal d'alerte, M4/M8) ; message « environnement non sûr » discret |
| Retour arrière (bouton Back) | Empile jamais le coffre au-dessus de la calculatrice ; `popUntil(calculator)` |
| Mémoire | `EphemeralStore` : buffers `Uint8List` écrasés (`sodium_memzero`) à la sortie |

## 5. Couche 4 — Données locales

**Principe : par défaut, rien en clair, presque rien du tout.**

| Donnée | Où | Protection |
|---|---|---|
| Reçu (128 bits) | Android Keystore (`flutter_secure_storage`, `EncryptedSharedPreferences` adossé au Keystore) | Non exportable, détruit au crypto-effacement |
| Fil de messages | **Non conservé** : retéléchargé et déchiffré à la volée | Aucune trace disque |
| Cache optionnel (« conserver ») | Base locale chiffrée (SQLCipher) avec clé dans Keystore | Désactivé par défaut |
| Pièces jointes déchiffrées | Mémoire ou fichier temporaire du cache privé, chiffré et supprimé à la sortie | Pas d'accès par les autres apps |
| Réglages (déguisement, délais) | Stockés *dans* le coffre chiffré | Sinon ils trahissent l'usage |

**Crypto-effacement** : détruire la clé rend les données illisibles instantanément, sans réécrire le stockage flash (impraticable de façon fiable sur mémoire flash/wear-leveling). C'est la seule méthode d'effacement *fiable* sur un téléphone moderne.

## 6. Couche 5 — Urgence

```mermaid
stateDiagram-v2
    [*] --> Calculatrice
    Calculatrice --> Coffre : code + "="
    Coffre --> Calculatrice : Quitter vite (bouton, triple-tap haut d'écran, secousse)
    Coffre --> Calculatrice : paused / inactivité
    Coffre --> Efface : Effacement (confirmation à 2 gestes) / N échecs
    Efface --> Calculatrice : clés détruites
```

| Action | Effet | Délai visé |
|---|---|---|
| **Quitter vite** | Vide la mémoire, retire le coffre de la pile, retour calculatrice | < 300 ms |
| **Effacement total** | Détruit reçu, clés, caches ; réinitialise le déguisement ; propose la désinstallation (`ACTION_DELETE`, l'utilisateur confirme : une app ne peut pas se désinstaller silencieusement) | < 1 s |
| **Retrait côté serveur** | `DELETE /cases/{id}` : supprime messages et blobs chiffrés ; sans le reçu, c'est impossible : d'où l'intérêt de **ne pas détruire le reçu avant** si l'élève veut aussi retirer son dossier | — |

## 7. Furtivité réseau

| Risque | Mesure |
|---|---|
| Lecture du contenu | TLS 1.2+ ; **épinglage de l'autorité de certification** (racines Let's Encrypt, dans le code Dart ; le fichier `network_security_config` seul ne protège pas le client Dart) ; `usesCleartextTraffic=false` ; réseau `network_security_config` strict |
| Domaine révélateur | Domaine neutre (`api.exemple-edu.org`, pas `signalement-harcelement…`) ; le SNI reste visible (risque R-03) |
| Corrélation par taille | Paliers de remplissage ; blocs de pièces jointes de taille fixe |
| Corrélation par heure | Horodatages arrondis côté serveur ; aucune diffusion temps réel élève |
| IP | Non journalisée ; limite de débit sur IP **hachée avec sel quotidien, en mémoire, TTL ≤ 1 h** |
| Wi-Fi hostile | L'app fonctionne aussi en 4G ; message neutre « hors ligne » si échec |

## 8. Ce que la furtivité **ne** garantit **pas**

| Situation | Résultat |
|---|---|
| Le harceleur ouvre *Paramètres → Applications* | Il voit un paquet ; le nom neutre limite la curiosité, ne l'empêche pas |
| Le harceleur installe un spyware / rootkit | Tout est vu, le chiffrement ne sert plus (R-02) |
| Forensic complète de l'appareil | Le paquet et des métadonnées système subsistent (R-01) ; le **contenu** ne subsiste pas après crypto-effacement |
| Le harceleur force l'élève à ouvrir le coffre | Mode contrainte atténue ; l'effacement avant coup reste la meilleure défense |
| Le harceleur voit le code secret saisi | Changer le code ; mode contrainte |

Ces limites doivent apparaître dans l'aide du coffre, en langage simple (« Que protège cette appli ? Que ne protège-t-elle pas ? »).

## 9. Vérification

Voir [10](10-tests-et-verification.md#4-tests-mobiles) : captures d'écran bloquées, `adb backup` vide, `logcat` propre, décompilation JADX sans secret, absence de fichiers en clair dans `/data/data/<pkg>/` après usage et après effacement.
