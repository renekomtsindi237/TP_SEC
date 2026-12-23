import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sentinelle/core/media_scrub.dart';

bool contains(Uint8List b, String s) {
  final n = s.codeUnits;
  for (var i = 0; i + n.length <= b.length; i++) {
    var ok = true;
    for (var k = 0; k < n.length; k++) {
      if (b[i + k] != n[k]) {
        ok = false;
        break;
      }
    }
    if (ok) return true;
  }
  return false;
}

int indexOfBytes(Uint8List b, List<int> n) {
  for (var i = 0; i + n.length <= b.length; i++) {
    var ok = true;
    for (var k = 0; k < n.length; k++) {
      if (b[i + k] != n[k]) {
        ok = false;
        break;
      }
    }
    if (ok) return i;
  }
  return -1;
}

Uint8List u32(int v) => Uint8List.fromList([(v >> 24) & 255, (v >> 16) & 255, (v >> 8) & 255, v & 255]);

Uint8List box(String type, List<int> payload) =>
    Uint8List.fromList([...u32(8 + payload.length), ...type.codeUnits, ...payload]);

void main() {
  group('JPEG', () {
    test('photo réelle (EXIF, GPS, marque, modèle) : tout disparaît, l\'orientation reste', () {
      final src = File('test/fixtures/photo_exif.jpg').readAsBytesSync();
      expect(contains(src, 'MARQUEUR_MAKE'), isTrue);
      expect(contains(src, 'MARQUEUR_MODEL'), isTrue);
      expect(contains(src, 'MARQUEUR_COMMENT'), isTrue);
      final out = scrubMetadata(src);
      for (final m in ['MARQUEUR_MAKE', 'MARQUEUR_MODEL', 'MARQUEUR_COMMENT']) {
        expect(contains(out, m), isFalse, reason: m);
      }
      expect(out[0], 0xFF);
      expect(out[1], 0xD8);
      expect(out.sublist(out.length - 2), [0xFF, 0xD9]);
      // seule l'orientation (6) subsiste dans un EXIF minimal de 34 octets
      final at = indexOfBytes(out, [0xFF, 0xE1, 0x00, 0x22, 0x45, 0x78, 0x69, 0x66]);
      expect(at, greaterThan(0));
      expect(out[at + 29], 6);
      expect(out.length, lessThan(src.length));
      // les données de l'image (à partir du segment de balayage) sont identiques octet pour octet
      final sosSrc = indexOfBytes(src, [0xFF, 0xDA]);
      final sosOut = indexOfBytes(out, [0xFF, 0xDA]);
      expect(out.sublist(sosOut), src.sublist(sosSrc));
    });

    test('sans orientation à corriger, aucun EXIF n\'est recréé', () {
      final sos = [0xFF, 0xDA, 0x00, 0x02, 0x11, 0x22, 0xFF, 0xD9];
      final comment = [0xFF, 0xFE, 0x00, 0x08, ...'SECRET'.codeUnits];
      final jpeg = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x04, 0x4A, 0x46, ...comment, ...sos]);
      final out = scrubMetadata(jpeg);
      expect(contains(out, 'SECRET'), isFalse);
      expect(indexOfBytes(out, [0xFF, 0xE1]), -1);
    });

    test('structure inattendue : fichier inchangé', () {
      final weird = Uint8List.fromList([0xFF, 0xD8, 0x00, 0x01, 0x02, 0x03, 0x04]);
      expect(scrubMetadata(weird), weird);
      final cut = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE1, 0x7F, 0xFF, 0x01]);
      expect(scrubMetadata(cut), cut);
    });
  });

  group('PNG', () {
    Uint8List chunk(String t, List<int> d) => Uint8List.fromList([...u32(d.length), ...t.codeUnits, ...d, 1, 2, 3, 4]);
    test('retire texte, date et EXIF, garde l\'image', () {
      final sig = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];
      final png = Uint8List.fromList([
        ...sig,
        ...chunk('IHDR', List.filled(13, 0)),
        ...chunk('tEXt', 'Author\u0000SECRET'.codeUnits),
        ...chunk('eXIf', 'SECRETEXIF'.codeUnits),
        ...chunk('tIME', List.filled(7, 9)),
        ...chunk('IDAT', [5, 6, 7]),
        ...chunk('IEND', []),
      ]);
      final out = scrubMetadata(png);
      expect(contains(out, 'SECRET'), isFalse);
      expect(contains(out, 'IDAT'), isTrue);
      expect(contains(out, 'IHDR'), isTrue);
      expect(contains(out, 'IEND'), isTrue);
      expect(out.length, lessThan(png.length));
    });
  });

  group('MP4', () {
    test('la position et les étiquettes sont effacées sans déplacer les données', () {
      final xyz = box('\u00a9xyz', '+04.0511+009.7679/'.codeUnits);
      final udta = box('udta', xyz);
      final trakUdta = box('trak', [...box('tkhd', List.filled(20, 0)), ...box('udta', 'SECRETTRAK'.codeUnits)]);
      final moov = box('moov', [...box('mvhd', List.filled(20, 1)), ...trakUdta, ...udta]);
      final mp4 = Uint8List.fromList([...box('ftyp', 'isom'.codeUnits), ...moov, ...box('mdat', [9, 9, 9, 9])]);
      final out = scrubMetadata(mp4);
      expect(out.length, mp4.length); // aucune donnée ne bouge : les positions restent valables
      expect(contains(out, '+04.0511'), isFalse);
      expect(contains(out, 'SECRETTRAK'), isFalse);
      expect(contains(out, 'mvhd'), isTrue);
      expect(contains(out, 'mdat'), isTrue);
      expect(contains(out, 'free'), isTrue);
      expect(out.sublist(out.length - 4), [9, 9, 9, 9]);
    });
  });

  test('autres formats (document, texte) : inchangés', () {
    final pdf = Uint8List.fromList('%PDF-1.4 Author SECRET'.codeUnits);
    expect(scrubMetadata(pdf), pdf);
    final txt = Uint8List.fromList('bonjour'.codeUnits);
    expect(scrubMetadata(txt), txt);
    expect(scrubMetadata(Uint8List(0)), isEmpty);
  });
}
