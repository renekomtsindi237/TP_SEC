# 20. Code d'établissement et reçu en mots

Écrit pour : l'équipe et le jury. Une page : pourquoi des mots, comment ça marche, ce que cela change pour la sécurité.

## 1. Le problème

Un élève doit pouvoir **retenir et taper** deux choses : le code de son établissement (au premier signalement) et son reçu (pour retrouver son dossier sur un autre téléphone). Dix caractères au hasard et surtout vingt-six sont difficiles à recopier, à dicter et à retenir, et une seule erreur ne dit pas où elle est.

## 2. Ce qui change

| | Avant | Maintenant |
|---|---|---|
| Code d'établissement | 10 caractères (`59CD6X6MUM`) | **4 mots** (`maison-train-sabler-pommade`) |
| Reçu | 26 caractères base32 | **12 mots** numérotés (128 bits + 4 bits de contrôle) |
| Saisie | casse et séparateurs | casse, **accents**, espaces, tirets, **numéros**, et **4 premières lettres suffisent** par mot |
| Erreur | « reçu invalide » | « le mot n°5 (« xxx ») n'est pas reconnu » ; « 12 mots attendus (3 saisis) » ; « un des mots est faux ou dans le mauvais ordre » |
| Aide | aucune | les mots reconnus s'affichent en direct, avec un compteur (3 / 4) |

Les **anciens formats restent acceptés** (code de 10 caractères, reçu de 26 caractères) : rien à migrer.

## 3. La liste de mots

`backend/app/wordlist_fr.txt` : 2 048 mots (11 bits chacun), copiée dans l'application par `scripts/gen_wordlist.py`. Dérivée de la liste française BIP39 (MIT, voir `wordlist_fr.LICENSE.md`) :

- sans accents, en minuscules, 5 à 8 lettres ;
- **les 4 premières lettres identifient un mot** (vérifié par test) : c'est ce qui rend la saisie tolérante, et la reconnaissance par le serveur et par l'application identique ;
- douze mots remplacés par des mots neutres (`menacer`, `frapper`, `cruel`, `prison`, `danger`…) : ils n'ont pas leur place dans une application contre le harcèlement. Un test interdit leur retour.

## 4. Sécurité : ce qui change, ce qui ne change pas

- **Reçu** : 128 bits d'entropie, exactement comme avant. Les 4 bits ajoutés sont une somme de contrôle (début de SHA-256) qui détecte environ 15 erreurs de mot sur 16 ; elle n'ajoute ni ne retire de secret. La dérivation des clés (`deriveFromReceipt`) est inchangée.
- **Code d'établissement** : 44 bits (4 mots de 11 bits) au lieu de 50. Il ne protège pas de secret : il donne accès à la clé **publique** du référent. Les essais répétés sont limités par adresse (essai B1 : 71 réponses « trop de demandes » sur 80 essais) et l'empreinte de la clé est vérifiée par l'élève avant l'envoi.
- Le serveur ne garde que l'empreinte du code, calculée sur sa **forme canonique** (4 premières lettres de chaque mot) : `Maison TRAIN-sable_Pommade` et `mais trai sabl pomm` donnent la même empreinte.
- Le clavier ne mémorise pas ce qui est tapé (suggestions et apprentissage désactivés).

## 5. Tests

- Serveur : `backend/tests/test_join_code_words.py` (liste valide, mots interdits absents, saisie tolérante, ancien code, parité avec l'application).
- Application : `mobile/test/core/words_test.dart` (liste identique à celle du serveur, 500 reçus aller-retour dont `0x00` et `0xFF`, détection d'un mot changé, messages d'erreur localisés) ; `crypto_negative_cases_test.dart` (ancien reçu toujours lisible) ; `app_flow_test.dart` (aide en direct).

## 6. Limites

- Douze mots restent plus longs à retenir que les quatre du code : c'est le prix de 128 bits. Les écrire sur papier est recommandé (l'écran le dit).
- La liste n'a pas été relue par un locuteur natif au-delà d'un filtre de mots sensibles : à faire avant un déploiement réel.

## Choix de l'établissement par son nom

Le code en mots reste valable, mais l'élève n'est plus obligé de le connaître : il tape les premières lettres du nom de son établissement et touche le résultat.

- `GET /v1/public/establishments/search?q=` : trois lettres au moins, huit résultats au plus, sans accents ni majuscules, limité par IP (30 par minute). Ne renvoie que `id` et `name`, uniquement pour les établissements actifs qui ont un référent. Aucun code, aucune clé, aucune empreinte.
- L'application envoie ensuite `X-Join-Code: est:<identifiant>` à la place du code. Le serveur accepte les deux formes. L'empreinte de la clé du référent reste à comparer avant l'envoi : c'est elle, et non le code, qui protège contre un mauvais destinataire.
- Compromis assumé : le code n'est plus une barrière contre l'envoi de signalements indésirables (spam) vers un référent ; la limite par IP, le renouvellement du code et la possibilité de désactiver un établissement restent les freins. La confidentialité des dossiers ne change pas, elle repose sur le chiffrement.
- Conséquence : la liste des établissements qui utilisent Sentinelle est consultable. C'est peu sensible ; une option « non listé » reste possible (non faite).
