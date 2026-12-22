import 'dart:convert';
import 'dart:isolate';

import 'package:crypto/crypto.dart';

/// Preuve de travail (hashcash) : trouve `counter` tel que SHA-256("challenge:counter")
/// commence par `bits` zéros. Coûte quelques secondes de calcul pour freiner les créations en masse.
int solvePow(String challenge, int bits) {
  var counter = 0;
  while (true) {
    final d = sha256.convert(utf8.encode('$challenge:$counter')).bytes;
    if (_leadingZeroBits(d) >= bits) return counter;
    counter++;
  }
}

int _leadingZeroBits(List<int> bytes) {
  var n = 0;
  for (final b in bytes) {
    if (b == 0) {
      n += 8;
      continue;
    }
    n += 8 - b.bitLength;
    break;
  }
  return n;
}

/// Calcule hors du fil d'interface pour ne pas figer l'écran.
Future<int> solvePowInBackground(String challenge, int bits) =>
    Isolate.run(() => solvePow(challenge, bits));
