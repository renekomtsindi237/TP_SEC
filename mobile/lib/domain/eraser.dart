// Effacement des traces (docs/06 §6). Crypto-effacement : supprimer les clés et le reçu rend
// les données serveur illisibles pour toujours, sans réécrire la mémoire flash.

import '../core/storage/secure_store.dart';
import 'conversation_service.dart';

class Eraser {
  Eraser(this._store, this._service);
  final SecureStore _store;
  final ConversationService _service;

  /// `removeRemote` : retire aussi le dossier du serveur. À faire AVANT d'effacer le reçu :
  /// sans reçu, plus personne ne peut supprimer le dossier. Un échec réseau n'empêche pas l'effacement local.
  Future<void> eraseAll({bool removeRemote = false}) async {
    if (removeRemote && await _service.hasCase) {
      try {
        await _service.deleteRemote();
      } catch (_) {
        // hors ligne : le dossier reste côté serveur, la rétention le supprimera
      }
    }
    _service.close();
    await _store.clear();
  }
}
