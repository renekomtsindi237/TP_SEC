# Liste de mots `wordlist_fr.txt`

Dérivée de la liste française de BIP39 (dépôt `trezor/python-mnemonic`, licence MIT,
Copyright (c) 2013-2016 Pavol Rusnak) :

- accents retirés (œ → oe), tout en minuscules ;
- 12 mots remplacés par des mots neutres (`menacer`, `frapper`, `cruel`, `prison`, `danger`… n'ont pas leur place
  dans une application contre le harcèlement) ;
- propriétés conservées : 2 048 mots uniques, 5 à 8 lettres, **4 premières lettres toutes distinctes**
  (un mot se reconnaît dès 4 lettres, ce qui rend la saisie tolérante).

Cette liste est copiée telle quelle dans l'application (`mobile/lib/core/wordlist_fr.dart`, généré par
`scripts/gen_wordlist.py`) ; un test vérifie qu'elles sont identiques.
