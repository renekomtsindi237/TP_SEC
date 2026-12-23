import 'dart:typed_data';

import 'package:crypto/crypto.dart' as hash;

import 'wordlist_fr.dart';

/// Minuscules sans accents (œ → oe) : même règle que le serveur (`app/services.py: fold`) et la liste de mots.
String foldFr(String text) {
  const from = 'àâäáãåçéèêëíìîïñóòôöõúùûüýÿœæ';
  const to = 'aaaaaaceeeeiiiinooooouuuuyyoa';
  final b = StringBuffer();
  for (final r in text.toLowerCase().runes) {
    final ch = String.fromCharCode(r);
    final i = from.indexOf(ch);
    if (ch == 'œ') {
      b.write('oe');
    } else if (ch == 'æ') {
      b.write('ae');
    } else {
      b.write(i >= 0 ? to[i] : ch);
    }
  }
  return b.toString();
}

/// Erreur de saisie dont le message est destiné à l'utilisateur (quel mot, combien de mots).
class InputFormatException extends FormatException {
  const InputFormatException(super.message);
}

final Map<String, int> _byPrefix = {for (var i = 0; i < kWords.length; i++) kWords[i].substring(0, 4): i};
final RegExp _letters = RegExp(r'[a-z]+');

/// Mots (en minuscules sans accents) d'une saisie : on ignore espaces, tirets, chiffres et ponctuation.
List<String> wordTokens(String input) => [for (final m in _letters.allMatches(foldFr(input))) m.group(0)!];

/// Indice du mot de la liste reconnu par ses 4 premières lettres, ou -1.
int wordIndex(String token) => token.length < 4 ? -1 : (_byPrefix[token.substring(0, 4)] ?? -1);

final RegExp _legacy = RegExp(r'^[A-Z2-9]{10}$');

/// Ancien code d'établissement de 10 caractères (sans séparateur, en majuscules), ou null.
String? legacyJoinCode(String input) {
  final compact = input.replaceAll(RegExp(r'[\s\-_.]+'), '').toUpperCase();
  return _legacy.hasMatch(compact) ? compact : null;
}

/// Forme envoyée au serveur : ancien code en majuscules, ou quatre mots reconnus joints par « - ».
/// Les mots non reconnus sont conservés tels quels (le serveur répondra « inconnu » sans rien révéler).
String canonicalJoinCode(String input) {
  final t = input.trim();
  if (t.startsWith('est:')) return t; // établissement choisi par son nom
  final legacy = legacyJoinCode(input);
  if (legacy != null) return legacy;
  return wordTokens(input).map((t) {
    final i = wordIndex(t);
    return i < 0 ? t : kWords[i];
  }).join('-');
}

/// Aide à la saisie : pour chaque mot tapé, le mot reconnu ou null.
List<String?> recognizeWords(String input) => [for (final t in wordTokens(input)) wordIndex(t) < 0 ? null : kWords[wordIndex(t)]];

// ---- Reçu : 128 bits + 4 bits de contrôle (début de SHA-256) = 132 bits = 12 mots de 11 bits ----

const int kReceiptWords = 12;

List<String> receiptToWords(Uint8List receipt) {
  if (receipt.length != 16) throw const FormatException('reçu de 16 octets attendu');
  final check = hash.sha256.convert(receipt).bytes[0] >> 4;
  var bits = BigInt.zero;
  for (final b in receipt) {
    bits = (bits << 8) | BigInt.from(b);
  }
  bits = (bits << 4) | BigInt.from(check);
  return [for (var i = kReceiptWords - 1; i >= 0; i--) kWords[((bits >> (11 * i)) & BigInt.from(2047)).toInt()]];
}

/// Lève FormatException avec un message précis (quel mot, combien de mots) : la saisie est tolérante
/// (casse, accents, espaces, tirets, numéros), mais une erreur doit être localisée.
Uint8List receiptFromWords(String input) {
  final tokens = wordTokens(input);
  if (tokens.length != kReceiptWords) {
    throw InputFormatException('Le reçu contient $kReceiptWords mots (${tokens.length} saisis).');
  }
  var bits = BigInt.zero;
  for (var n = 0; n < tokens.length; n++) {
    final i = wordIndex(tokens[n]);
    if (i < 0) throw InputFormatException('Le mot n°${n + 1} (« ${tokens[n]} ») n\'est pas reconnu.');
    bits = (bits << 11) | BigInt.from(i);
  }
  final check = (bits & BigInt.from(15)).toInt();
  bits = bits >> 4;
  final out = Uint8List(16);
  for (var i = 15; i >= 0; i--) {
    out[i] = (bits & BigInt.from(255)).toInt();
    bits = bits >> 8;
  }
  if (hash.sha256.convert(out).bytes[0] >> 4 != check) {
    throw const InputFormatException('Un des mots est faux ou dans le mauvais ordre : vérifiez le reçu.');
  }
  return out;
}

/// Mise en page du reçu : 12 mots numérotés, deux par ligne (facile à recopier et à dicter).
String formatReceiptWords(List<String> words) {
  final lines = <String>[];
  for (var i = 0; i < words.length; i += 2) {
    final left = '${(i + 1).toString().padLeft(2)}. ${words[i].padRight(8)}';
    lines.add(i + 1 < words.length ? '$left  ${(i + 2).toString().padLeft(2)}. ${words[i + 1]}' : left);
  }
  return lines.join('\n');
}
