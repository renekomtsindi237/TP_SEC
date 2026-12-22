import 'package:flutter/material.dart';

import '../ui/calculator_screen.dart';
import '../ui/setup_screen.dart';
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
        title: 'Calculatrice',
        debugShowCheckedModeBanner: false,
        home: switch (controller.phase) {
          Phase.setup => SetupScreen(onDone: controller.completeSetup),
          Phase.calculator => CalculatorScreen(onEquals: controller.tryUnlock),
          Phase.vault => VaultShell(controller: controller),
        },
      ),
    );
  }
}
