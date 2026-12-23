import 'dart:typed_data';

/// Retire les métadonnées d'identification d'un média AVANT son chiffrement et son envoi.
///
/// Pourquoi : une photo de téléphone porte le modèle de l'appareil, la date et souvent la position GPS ;
/// une vidéo peut porter la position (étiquette « ©xyz »). Pour quelqu'un qui veut rester anonyme, c'est
/// une fuite : le référent (ou quiconque verrait le fichier) pourrait remonter à l'élève.
///
/// - JPEG : supprime EXIF/XMP (APP1), IPTC (APP13), commentaires et autres segments d'application ;
///   garde le profil de couleur et l'orientation (recréée dans un EXIF minimal, sans autre donnée).
/// - PNG : supprime eXIf, tEXt, zTXt, iTXt, tIME.
/// - MP4/MOV/M4A : remplace par un bloc vide les blocs `udta`, `meta` et `uuid` (même taille, donc les
///   positions des données ne bougent pas et la lecture reste intacte).
/// - Autre format, ou structure inattendue : renvoie le fichier inchangé (on ne casse jamais un fichier).
///
/// Limite assumée : les documents (PDF, Word…) gardent leurs propriétés (auteur, logiciel). L'application
/// ne les modifie pas (ni ne le prétend : voir l'écran « Que protège cette application ? »).
Uint8List scrubMetadata(Uint8List b) {
  try {
    if (b.length > 4 && b[0] == 0xFF && b[1] == 0xD8) return _scrubJpeg(b);
    if (b.length > 8 && b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47) return _scrubPng(b);
    if (b.length > 12 && b[4] == 0x66 && b[5] == 0x74 && b[6] == 0x79 && b[7] == 0x70) return _scrubMp4(b);
  } on RangeError {
    return b;
  }
  return b;
}

// ---------------------------------------------------------------- JPEG

bool _startsWith(Uint8List b, int at, List<int> prefix) {
  if (at + prefix.length > b.length) return false;
  for (var i = 0; i < prefix.length; i++) {
    if (b[at + i] != prefix[i]) return false;
  }
  return true;
}

const _exifId = [0x45, 0x78, 0x69, 0x66, 0, 0]; // « Exif\0\0 »
const _iccId = [0x49, 0x43, 0x43, 0x5F, 0x50, 0x52, 0x4F, 0x46, 0x49, 0x4C, 0x45, 0]; // « ICC_PROFILE\0 »

Uint8List _scrubJpeg(Uint8List b) {
  final kept = <Uint8List>[];
  var i = 2;
  int? orientation;
  Uint8List? tail;
  while (i + 2 <= b.length) {
    if (b[i] != 0xFF) return b; // structure inattendue
    final m = b[i + 1];
    if (m == 0xFF) {
      i++;
      continue; // octet de bourrage
    }
    if (m == 0xD9 || m == 0xDA) {
      tail = Uint8List.sublistView(b, i); // données de l'image jusqu'à la fin : intactes
      break;
    }
    if ((m >= 0xD0 && m <= 0xD7) || m == 0x01) {
      kept.add(Uint8List.sublistView(b, i, i + 2));
      i += 2;
      continue;
    }
    if (i + 4 > b.length) return b;
    final len = (b[i + 2] << 8) | b[i + 3];
    if (len < 2 || i + 2 + len > b.length) return b;
    final seg = Uint8List.sublistView(b, i, i + 2 + len);
    final isApp = m >= 0xE0 && m <= 0xEF;
    var keep = true;
    if (m == 0xFE) keep = false; // commentaire
    if (isApp && m != 0xE0 && m != 0xEE) {
      // APP0 (JFIF) et APP14 (Adobe : nécessaire aux couleurs) restent ; le profil ICC aussi
      keep = m == 0xE2 && _startsWith(seg, 4, _iccId);
    }
    if (m == 0xE1 && _startsWith(seg, 4, _exifId)) orientation ??= _exifOrientation(seg);
    if (keep) kept.add(seg);
    i += 2 + len;
  }
  if (tail == null) return b;
  final out = BytesBuilder(copy: false)..add(const [0xFF, 0xD8]);
  final exif = (orientation != null && orientation != 1) ? _minimalExif(orientation) : null;
  var placed = exif == null;
  for (final seg in kept) {
    out.add(seg);
    if (!placed && seg.length > 1 && seg[1] == 0xE0) {
      out.add(exif!);
      placed = true;
    }
  }
  if (!placed) out.add(exif!);
  out.add(tail);
  return out.toBytes();
}

int? _exifOrientation(Uint8List seg) {
  const tiff = 10; // 2 (marqueur) + 2 (longueur) + 6 (« Exif\0\0 »)
  if (seg.length < tiff + 8) return null;
  final big = seg[tiff] == 0x4D; // « MM »
  int u16(int at) => big ? (seg[at] << 8) | seg[at + 1] : (seg[at + 1] << 8) | seg[at];
  int u32(int at) => big
      ? (seg[at] << 24) | (seg[at + 1] << 16) | (seg[at + 2] << 8) | seg[at + 3]
      : (seg[at + 3] << 24) | (seg[at + 2] << 16) | (seg[at + 1] << 8) | seg[at];
  final ifd = tiff + u32(tiff + 4);
  if (ifd + 2 > seg.length) return null;
  final n = u16(ifd);
  for (var k = 0; k < n; k++) {
    final e = ifd + 2 + 12 * k;
    if (e + 12 > seg.length) return null;
    if (u16(e) == 0x0112) {
      final v = u16(e + 8);
      return (v >= 1 && v <= 8) ? v : null;
    }
  }
  return null;
}

/// EXIF réduit à la seule orientation, pour que la photo reste à l'endroit.
Uint8List _minimalExif(int orientation) => Uint8List.fromList([
      0xFF, 0xE1, 0x00, 0x22, // marqueur APP1, longueur 34
      0x45, 0x78, 0x69, 0x66, 0x00, 0x00, // « Exif »
      0x4D, 0x4D, 0x00, 0x2A, 0x00, 0x00, 0x00, 0x08, // TIFF, grand-boutiste, IFD en 8
      0x00, 0x01, // une entrée
      0x01, 0x12, 0x00, 0x03, 0x00, 0x00, 0x00, 0x01, 0x00, orientation, 0x00, 0x00, // orientation
      0x00, 0x00, 0x00, 0x00, // pas d'autre IFD
    ]);

// ---------------------------------------------------------------- PNG

Uint8List _scrubPng(Uint8List b) {
  const drop = {'eXIf', 'tEXt', 'zTXt', 'iTXt', 'tIME'};
  final out = BytesBuilder(copy: false)..add(Uint8List.sublistView(b, 0, 8));
  var i = 8;
  while (i + 12 <= b.length) {
    final len = (b[i] << 24) | (b[i + 1] << 16) | (b[i + 2] << 8) | b[i + 3];
    final end = i + 12 + len;
    if (len < 0 || end > b.length) return b;
    final type = String.fromCharCodes(b.sublist(i + 4, i + 8));
    if (!drop.contains(type)) out.add(Uint8List.sublistView(b, i, end));
    i = end;
  }
  if (i != b.length) return b;
  return out.toBytes();
}

// ---------------------------------------------------------------- MP4 / MOV / M4A

Uint8List _scrubMp4(Uint8List src) {
  final b = Uint8List.fromList(src);
  _walkBoxes(b, 0, b.length, 0, topLevel: true);
  return b;
}

String _type(Uint8List b, int at) => String.fromCharCodes(b.sublist(at + 4, at + 8));

void _walkBoxes(Uint8List b, int start, int end, int depth, {bool topLevel = false}) {
  var i = start;
  while (i + 8 <= end) {
    var size = (b[i] << 24) | (b[i + 1] << 16) | (b[i + 2] << 8) | b[i + 3];
    var header = 8;
    if (size == 1) {
      if (i + 16 > end) return;
      size = 0;
      for (var k = 8; k < 16; k++) {
        size = (size << 8) | b[i + k];
      }
      header = 16;
    } else if (size == 0) {
      size = end - i;
    }
    if (size < header || i + size > end) return;
    final t = _type(b, i);
    final blank = t == 'udta' || t == 'meta' || (topLevel && t == 'uuid');
    if (blank) {
      for (var k = i + 8; k < i + size; k++) {
        b[k] = 0;
      }
      b[i + 4] = 0x66; // « free »
      b[i + 5] = 0x72;
      b[i + 6] = 0x65;
      b[i + 7] = 0x65;
    } else if ((t == 'moov' || t == 'trak') && depth < 3) {
      _walkBoxes(b, i + header, i + size, depth + 1);
    }
    i += size;
  }
}
