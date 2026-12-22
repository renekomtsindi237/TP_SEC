import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

/// Les lecteurs Android ne lisent pas la mémoire : le fichier déchiffré est écrit un instant dans le cache
/// privé de l'application, puis supprimé à la fermeture du lecteur, au verrouillage et au démarrage.
class TempMedia {
  static const prefix = 'sv_';

  static Future<File> write(Uint8List bytes, String extension) async {
    final dir = await getTemporaryDirectory();
    final f = File('${dir.path}/$prefix${DateTime.now().microsecondsSinceEpoch}.$extension');
    await f.writeAsBytes(bytes, flush: true);
    return f;
  }

  static Future<void> delete(File f) async {
    try {
      await f.delete();
    } on FileSystemException {
      // déjà supprimé
    }
  }

  /// Supprime tout reste d'une session précédente.
  static Future<void> purge() async {
    try {
      final dir = await getTemporaryDirectory();
      await for (final e in dir.list()) {
        if (e is File && e.uri.pathSegments.last.startsWith(prefix)) await delete(e);
      }
    } catch (_) {
      // pas de cache disponible (tests)
    }
  }
}
