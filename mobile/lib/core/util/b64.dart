import 'dart:convert';
import 'dart:typed_data';

/// Base64 URL-safe sans remplissage (format du serveur).
String b64e(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');

Uint8List b64d(String s) =>
    Uint8List.fromList(base64Url.decode(s + '=' * ((4 - s.length % 4) % 4)));
