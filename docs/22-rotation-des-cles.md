# 22 — Rotation des clés du référent (par époque) et destruction

> **Écrit pour** : l'équipe et le jury. Objectif : **limiter ce qu'une clé corrompue permet de lire**, sans casser la propriété centrale de Sentinelle (l'élève retrouve son dossier avec le seul reçu, sans compte).

## 1. Le problème

Avant : un établissement avait **une seule clé** de référent, pour toute sa vie. Si cette clé fuyait (poste volé, sauvegarde mal protégée, phrase secrète devinée), **tous** les dossiers, passés et futurs, devenaient lisibles par celui qui avait aussi une copie de la base du serveur.

## 2. Ce que nous avons choisi : des « époques »

- Chaque dossier est **lié à la clé en vigueur le jour de sa création** (le serveur mémorise `referent_pub` du dossier ; l'élève l'épingle aussi dans son téléphone).
- Le référent peut faire une **rotation** : nouvelle paire de clés, créée **dans son navigateur**, protégée par sa phrase secrète. Les **nouveaux** dossiers utilisent la nouvelle clé ; les anciens gardent la leur et continuent de fonctionner.
- Le référent garde un **trousseau** (une clé par époque, toutes chiffrées par la même phrase secrète, stockées dans le navigateur, sauvegarde exportable).
- Quand tous les dossiers d'une époque sont **résolus ou clos**, le référent peut **détruire** sa clé : le secret est effacé du navigateur et le serveur enregistre la destruction. Ces dossiers deviennent **illisibles pour tout le monde sauf l'élève** (sa clé de dossier ne dépend pas de celle du référent).
- Rotation et destruction exigent un **code TOTP frais** (réauthentification), sont **consignées dans le journal d'audit chaîné** (`cle.rotation`, `cle.destruction`) et limitées en débit.

```mermaid
flowchart LR
    E1["Époque 1\nclé K1"] -->|rotation| E2["Époque 2\nclé K2"] -->|rotation| E3["Époque 3\nclé K3 (en vigueur)"]
    D1["dossiers créés sous K1"] -.protégés par.-> E1
    D2["dossiers créés sous K2"] -.protégés par.-> E2
    D3["nouveaux dossiers"] -.protégés par.-> E3
    E1 -. "destruction (dossiers tous terminés)" .-> X["secret effacé : D1 illisible pour le référent et pour toute personne qui volerait le trousseau"]
```

## 3. Ce que cela apporte, précisément

| Si l'attaquant obtient… | Avant | Après |
|---|---|---|
| la clé K2 d'une époque (poste volé, phrase devinée) **et** une copie de la base | tous les dossiers | **uniquement** les dossiers de l'époque 2 |
| le trousseau ou la phrase secrète **après destruction** de K1 | tous les dossiers | **aucun** dossier de l'époque 1 (le secret n'existe plus nulle part) |
| la copie de la base seule | rien (chiffré) | rien (chiffré) |
| une clé **déjà détruite** présentée à nouveau | — | refusée : une clé n'est jamais réutilisée, même retirée |

## 4. Ce que cela n'apporte pas (honnêtement)

- **Pas de secret de transmission parfait message par message** (un « cliquet » comme Signal). Nous l'avons écarté : la clé de dossier de l'élève dérive du **reçu** pour permettre la récupération sans compte, donc un cliquet symétrique serait recalculable par quiconque détient le reçu, et n'ajouterait rien contre la fuite de la clé du référent. Un Double Ratchet complet demanderait un état persistant côté référent (le navigateur n'en a pas de fiable) : c'est la feuille de route, décrite dans [05 §9](05-cryptographie.md).
- Une clé volée **avant** sa destruction et utilisée **pendant** son époque reste utilisable pour cette époque. La rotation réduit la portée, elle ne l'annule pas : il faut rouler **avant** d'avoir un doute, ou aussitôt après.
- **Les anciennes sauvegardes du trousseau contiennent encore la clé détruite.** L'interface le rappelle ; il faut les détruire aussi.
- Une nouvelle clé a une **nouvelle empreinte** : l'établissement doit la communiquer (affiche, réunion). L'application de l'élève continue d'afficher l'empreinte à comparer avant l'envoi. Une chaîne de signatures entre époques (clé d'identité stable) est prévue.

## 5. Ce qui change dans le code

| Couche | Changement |
|---|---|
| Serveur | table `referent_keys` (registre des clés publiques : rang, dates, destruction) ; colonne `cases.referent_pub` ; routes `GET /v1/referent/keys`, `POST /v1/referent/keys/rotate`, `POST /v1/referent/keys/{id}/retire` ; le dossier renvoie sa clé (`referent_pub`) à l'élève et au référent ; création de dossier avec clé épinglée (refusée si la clé a été détruite) ; migration automatique et idempotente des bases existantes |
| Navigateur | trousseau v2 (compatible avec l'ancien fichier d'une clé) ; vue « Clés de chiffrement » (liste, rotation, destruction, sauvegarde) ; chaque dossier est ouvert avec la clé de son époque, message clair si elle a été détruite |
| Application | épingle la clé de l'époque à la création ; à la **récupération par reçu**, reprend la clé **du dossier** (et non la clé courante de l'établissement) |
| Tests | 6 serveur (`test_key_rotation.py`), 1 mobile (rotation et récupération), 1 navigateur (trousseau), 1 parcours de bout en bout dans un vrai navigateur (16 vérifications, dont destruction et illisibilité) |

## 6. Mode d'emploi pour un référent

1. Ouvrir **Clés de chiffrement** dans le menu de gauche.
2. **Rotation** : saisir sa phrase secrète et le code d'authentification, puis « Créer une nouvelle clé ». Une sauvegarde du trousseau est téléchargée : la conserver ailleurs. Communiquer la nouvelle empreinte dans l'établissement.
3. **Destruction** (plus tard) : quand tous les dossiers d'une ancienne clé sont terminés, saisir un code frais puis « Détruire définitivement ». Détruire aussi les anciennes sauvegardes.
