import 'package:flutter/services.dart';

enum Disguise { calculator, notes, weather }

/// Fonctions natives Android : déguisement (nom et icône via activity-alias), désinstallation.
/// FLAG_SECURE (capture d'écran interdite) est posé en natif dès le démarrage, voir MainActivity.kt.
abstract class PlatformBridge {
  Future<void> setDisguise(Disguise d);
  Future<void> requestUninstall();
}

class MethodChannelBridge implements PlatformBridge {
  static const _channel = MethodChannel('org.exemple.calc/platform');

  @override
  Future<void> setDisguise(Disguise d) async {
    try {
      await _channel.invokeMethod('setDisguise', d.name);
    } on MissingPluginException {
      // plateforme sans alias (tests, bureau)
    }
  }

  @override
  Future<void> requestUninstall() async {
    try {
      await _channel.invokeMethod('requestUninstall');
    } on MissingPluginException {
      // idem
    }
  }
}

class NoopBridge implements PlatformBridge {
  Disguise? last;
  bool uninstallRequested = false;
  @override
  Future<void> setDisguise(Disguise d) async => last = d;
  @override
  Future<void> requestUninstall() async => uninstallRequested = true;
}
