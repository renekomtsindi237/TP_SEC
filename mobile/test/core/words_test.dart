import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sentinelle/core/wordlist_fr.dart';
import 'package:sentinelle/core/words.dart';

void main() {
  test('la liste de l\'application est identique à celle du serveur', () {
    final server = File('../backend/app/wordlist_fr.txt').readAsStringSync().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    expect(kWords, server);
  });

  test('liste : 2048 mots, 5 à 8 lettres, 4 premières lettres toutes distinctes', () {
    expect(kWords.length, 2048);
    expect(kWords.toSet().length, 2048);
    expect(kWords.map((w) => w.substring(0, 4)).toSet().length, 2048);
    expect(kWords.every((w) => RegExp(r'^[a-z]{5,8}$').hasMatch(w)), isTrue);
    for (final banned in ['menacer', 'frapper', 'cruel', 'prison', 'danger', 'pleurer', 'hurler', 'bataille', 'folie']) {
      expect(kWords.contains(banned), isFalse, reason: banned);
    }
  });

  test('foldFr : accents et ligatures', () {
    expect(foldFr('Épée Œuvre Garçon Noël'), 'epee oeuvre garcon noel');
  });

  group('code d\'établissement', () {
    test('saisie tolérante : même forme canonique (parité avec le serveur)', () {
      // Les mêmes entrées et la même forme à 4 lettres sont vérifiées côté serveur (test_join_code_words.py).
      const attendu = 'mais-trai-sabl-pomm';
      String prefixes(String c) => c.split('-').map((t) => t.substring(0, 4)).join('-');
      for (final v in ['maison train sabler pommade', 'Maison  TRAIN-sable_Pommade', ' mais trai sabl pomm ', 'MAISON-TRAIN-SABLER-POMMADE']) {
        expect(prefixes(canonicalJoinCode(v)), attendu, reason: v);
      }
      expect(canonicalJoinCode('mais trai sabl pomm'), 'maison-train-sabler-pommade');
    });

    test('ancien code de 10 caractères : accepté, normalisé en majuscules', () {
      expect(canonicalJoinCode('59cd-6x6m-um'), '59CD6X6MUM');
      expect(canonicalJoinCode(' abcd efgh jk '), 'ABCDEFGHJK');
    });

    test('mots inconnus conservés tels quels (le serveur répondra « introuvable »)', () {
      expect(canonicalJoinCode('maison zzzzzz'), 'maison-zzzzzz');
      expect(recognizeWords('maison zzzzzz tr'), ['maison', null, null]);
    });
  });

  group('reçu en 12 mots', () {
    final rnd = Random(7);
    Uint8List random16() => Uint8List.fromList(List.generate(16, (_) => rnd.nextInt(256)));

    test('aller-retour sur 500 reçus, y compris 0x00 et 0xFF', () {
      final cases = [Uint8List(16), Uint8List.fromList(List.filled(16, 255)), for (var i = 0; i < 500; i++) random16()];
      for (final r in cases) {
        final words = receiptToWords(r);
        expect(words.length, 12);
        expect(receiptFromWords(formatReceiptWords(words)), r);
        expect(receiptFromWords(words.join(' ').toUpperCase()), r);
        expect(receiptFromWords(words.map((w) => w.substring(0, 4)).join('-')), r, reason: '4 lettres par mot suffisent');
      }
    });

    test('un mot changé est détecté par la somme de contrôle (≈ 15 fois sur 16)', () {
      var detected = 0;
      const tries = 320;
      for (var i = 0; i < tries; i++) {
        final words = receiptToWords(random16());
        final k = rnd.nextInt(12);
        final other = kWords[(kWords.indexOf(words[k]) + 1 + rnd.nextInt(2046)) % 2048];
        final changed = [...words]..[k] = other;
        try {
          receiptFromWords(changed.join(' '));
        } on InputFormatException {
          detected++;
        }
      }
      expect(detected / tries, greaterThan(0.9)); // l'échec restant tombe sur un autre reçu valide
    });

    test('messages précis : nombre de mots, mot inconnu avec sa position', () {
      expect(() => receiptFromWords('maison train'), throwsA(isA<InputFormatException>().having((e) => e.message, 'message', 'Le reçu contient 12 mots (2 saisis).')));
      final words = receiptToWords(random16());
      final bad = [...words]..[4] = 'zzzzzz';
      expect(() => receiptFromWords(bad.join(' ')), throwsA(isA<InputFormatException>().having((e) => e.message, 'message', contains('n°5'))));
    });

    test('le reçu n\'est jamais le même d\'un tirage à l\'autre', () {
      expect(receiptToWords(random16()).join(), isNot(receiptToWords(random16()).join()));
    });
  });
}
