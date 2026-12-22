// État global : calculatrice (verrouillé) ou coffre (réel ou leurre). Un seul endroit décide
// de ce qui est visible ; verrouiller remplace l'écran racine, ce qui détruit toute la pile du coffre.

import 'package:flutter/foundation.dart';

import '../core/storage/secure_store.dart';
import '../domain/access_control.dart';
import '../domain/conversation_service.dart';
import '../domain/eraser.dart';
import '../platform/media_picker.dart';
import '../platform/platform_bridge.dart';
import '../platform/temp_media.dart';

enum Phase { setup, calculator, vault }

class AppController extends ChangeNotifier {
  AppController({
    required this.store,
    required this.access,
    required this.realService,
    required this.media,
    required this.bridge,
    this.inactivity = const Duration(seconds: 60),
  });

  final SecureStore store;
  final AccessControl access;
  final ConversationService realService;
  final MediaPicker media;
  final PlatformBridge bridge;
  final Duration inactivity;

  Phase phase = Phase.calculator;
  Disguise disguise = Disguise.calculator;
  static const kDisguise = 'ui.disguise';
  bool decoy = false;
  final ConversationService _decoy = DecoyConversationService();

  ConversationService get service => decoy ? _decoy : realService;

  Future<void> init() async {
    TempMedia.purge(); // sans attendre : ne doit jamais retarder le démarrage
    phase = await access.isConfigured ? Phase.calculator : Phase.setup;
    final saved = await store.read(kDisguise);
    disguise = Disguise.values.firstWhere((d) => d.name == saved, orElse: () => Disguise.calculator);
    notifyListeners();
  }

  /// Change l'apparence : icône et nom dans le lanceur (Android) et écran d'accueil.
  Future<void> setDisguise(Disguise d) async {
    await bridge.setDisguise(d);
    await store.write(kDisguise, d.name);
    disguise = d;
    notifyListeners();
  }

  Future<void> completeSetup(String code) async {
    await access.setCode(code);
    phase = Phase.calculator;
    notifyListeners();
  }

  /// Appelé quand l'utilisateur appuie sur « = ». Renvoie true si le coffre s'est ouvert.
  Future<bool> tryUnlock(String expression) async {
    final outcome = await access.attempt(expression, onWipe: _wipe);
    switch (outcome) {
      case AccessOutcome.real:
        decoy = false;
        phase = Phase.vault;
      case AccessOutcome.duress:
        decoy = true;
        phase = Phase.vault;
      case AccessOutcome.wiped:
        phase = Phase.setup;
      case AccessOutcome.none:
      case AccessOutcome.locked:
        return false;
    }
    notifyListeners();
    return outcome != AccessOutcome.wiped;
  }

  int _external = 0;

  /// Vrai pendant qu'un écran système (galerie, sélecteur de fichiers, permission micro) est ouvert à la
  /// demande de l'utilisateur : l'application passe alors en pause sans que ce soit une fuite.
  bool get externalActive => _external > 0;

  Future<T> external<T>(Future<T> Function() action) async {
    _external++;
    try {
      return await action();
    } finally {
      _external--;
    }
  }

  /// Sortie rapide : vide la mémoire et revient à la calculatrice (< 300 ms, aucune attente réseau).
  void lock() {
    if (phase != Phase.vault) return;
    realService.close();
    TempMedia.purge();
    decoy = false;
    phase = Phase.calculator;
    notifyListeners();
  }

  Future<void> _wipe() => Eraser(store, realService).eraseAll();

  /// Effacement total demandé par l'utilisateur.
  Future<void> eraseEverything({bool removeRemote = false}) async {
    await Eraser(store, realService).eraseAll(removeRemote: removeRemote);
    decoy = false;
    phase = Phase.setup;
    notifyListeners();
  }
}
