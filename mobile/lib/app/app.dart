import 'package:flutter/material.dart';

import '../platform/platform_bridge.dart';
import '../ui/calculator_screen.dart';
import '../ui/disguises.dart';
import '../ui/setup_screen.dart';
import '../ui/theme.dart';
import '../ui/vault_screens.dart';
import 'app_controller.dart';

class SentinelleApp extends StatelessWidget {
  const SentinelleApp({super.key, required this.controller});
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => MaterialApp(
        // Nom neutre : c'est ce que voit le sélecteur d'applications récentes.
        title: const {Disguise.calculator: 'Calculatrice', Disguise.notes: 'Notes', Disguise.weather: 'Météo'}[controller.disguise]!,
        debugShowCheckedModeBanner: false,
        // Format téléphone partout : sur un écran large (tablette, émulateur), le contenu reste une colonne étroite.
        builder: (context, child) => ColoredBox(
          color: const Color(0xFF0B0F13),
          child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 480), child: child)),
        ),
        home: switch (controller.phase) {
          Phase.setup => Theme(data: vaultTheme(), child: SetupScreen(onDone: controller.completeSetup)),
          Phase.calculator => switch (controller.disguise) {
            Disguise.calculator => CalculatorScreen(onEquals: controller.tryUnlock),
            Disguise.notes => NotesFront(onUnlock: controller.tryUnlock),
            Disguise.weather => WeatherFront(onUnlock: controller.tryUnlock),
          },
          Phase.vault => VaultShell(controller: controller),
        },
      ),
    );
  }
}
