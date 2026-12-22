// Tests négatifs du Bloc 1, à exécuter contre toute implémentation de CryptoFacade.
//
// État : squelette. Chaque test est déclaré et marqué "skip" tant que
// l'implémentation n'est pas branchée (variable `impl` ci-dessous). Le projet
// n'a pas encore de pubspec.yaml : ces tests n'ont pas été exécutés.
// Le comportement attendu est vérifié en attendant par scripts/crypto_bloc1_check.py
// (maquette de comportement uniquement, pas du chiffrement réel).

import 'package:test/test.dart';

import 'package:sentinelle/core/crypto/crypto_facade.dart';

/// À remplacer par l'adaptateur libsodium (ou le repli de l'ADR-013).
CryptoFacade? impl;

const _todo = 'Implémentation de CryptoFacade non branchée';

void main() {
  final skip = impl == null ? _todo : false;

  group('Messages', () {
    test('un octet altéré dans le texte chiffré est rejeté', () {
      // chiffrer, modifier ciphertext[0], déchiffrer -> CryptoVerificationException
    }, skip: skip);

    test('un nonce altéré est rejeté', () {}, skip: skip);

    test('un contexte (dossier, sens, version) altéré est rejeté', () {
      // changer caseId, direction ou version dans l'enveloppe -> rejet
    }, skip: skip);

    test('rejeu ou réordonnancement : seq différente de celle attendue', () {},
        skip: skip);

    test('mauvaise clé de session -> rejet', () {}, skip: skip);

    test('clé du sens opposé (e2r au lieu de r2e) -> rejet', () {},
        skip: skip);
  });

  group('Pièces jointes', () {
    test('fichier tronqué (dernier bloc retiré) -> rejet', () {}, skip: skip);

    test('blocs réordonnés -> rejet', () {}, skip: skip);

    test('un octet altéré dans un bloc -> rejet', () {}, skip: skip);

    test('mauvaise clé de fichier -> rejet', () {}, skip: skip);

    test('fichier présenté avec un autre caseId -> rejet', () {}, skip: skip);
  });

  group('Dérivation depuis le reçu', () {
    test('mêmes 12 mots donnent le même lookup_token et la même paire', () {},
        skip: skip);

    test('lookup_token est différent de la graine de la paire du dossier',
        () {}, skip: skip);

    test('changer 1 bit de la clé publique change l\'empreinte', () {},
        skip: skip);
  });
}
