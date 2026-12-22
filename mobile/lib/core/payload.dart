// Contenu clair d'un message, chiffré avant envoi. Le serveur ne le voit jamais.
// Ce format est partagé avec l'espace du référent (Bloc 4) : ne pas le modifier sans l'équipe.
//   {"v":1,"t":"text","body":"..."}
//   {"v":1,"t":"file","blob":"<uuid>","key":"<b64url 32 octets>","mime":"image/jpeg","size":123,"name":"..."}

import 'dart:convert';
import 'dart:typed_data';

sealed class Payload {
  const Payload();

  Uint8List encode() => Uint8List.fromList(utf8.encode(jsonEncode(toJson())));
  Map<String, Object?> toJson();

  static Payload decode(Uint8List bytes) {
    try {
      final m = jsonDecode(utf8.decode(bytes)) as Map<String, Object?>;
      if (m['v'] != 1) throw const FormatException('version');
      switch (m['t']) {
        case 'text':
          return TextPayload(m['body'] as String);
        case 'file':
          return FilePayload(
            blobId: m['blob'] as String,
            key: m['key'] as String,
            mime: m['mime'] as String,
            size: m['size'] as int,
            name: m['name'] as String?,
          );
      }
    } on FormatException {
      rethrow;
    } catch (_) {
      // type ou champ inattendu
    }
    throw const FormatException('contenu non reconnu');
  }
}

class TextPayload extends Payload {
  const TextPayload(this.body);
  final String body;

  @override
  Map<String, Object?> toJson() => {'v': 1, 't': 'text', 'body': body};
}

class FilePayload extends Payload {
  const FilePayload({
    required this.blobId,
    required this.key,
    required this.mime,
    required this.size,
    this.name,
  });
  final String blobId;
  final String key;
  final String mime;
  final int size;
  final String? name;

  bool get isImage => mime.startsWith('image/');
  bool get isVideo => mime.startsWith('video/');
  bool get isAudio => mime.startsWith('audio/');

  @override
  Map<String, Object?> toJson() => {
        'v': 1,
        't': 'file',
        'blob': blobId,
        'key': key,
        'mime': mime,
        'size': size,
        if (name != null) 'name': name,
      };
}
