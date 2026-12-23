import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentinelle/platform/platform_bridge.dart';

import 'package:sentinelle/app/app_controller.dart';
import '../support/harness.dart';

Future<void> search(WidgetTester t, String text) async {
  await t.enterText(find.byKey(const Key('front-search')), text);
  await t.testTextInput.receiveAction(TextInputAction.search);
  await t.pumpAndSettle();
}

void main() {
  tipsTests();
  externalTests();
  for (final d in [Disguise.notes, Disguise.weather]) {
    group('déguisement ${d.name}', () {
      testWidgets('le bon code dans la recherche ouvre le coffre', (t) async {
        final h = await Harness.create();
        await h.controller.setDisguise(d);
        await pumpApp(t, h);
        expect(find.byKey(const Key('display')), findsNothing);
        await search(t, '4721');
        expect(find.byKey(const Key('home-new')), findsOneWidget);
      });

      testWidgets('un mauvais code reste une simple recherche, sans message', (t) async {
        final h = await Harness.create();
        await h.controller.setDisguise(d);
        await pumpApp(t, h);
        await search(t, '9999');
        expect(find.byKey(const Key('home-new')), findsNothing);
        expect(find.textContaining(RegExp('coffre|signal|harc|code', caseSensitive: false)), findsNothing);
      });

      testWidgets('le code de contrainte ouvre le coffre leurre', (t) async {
        final h = await Harness.create();
        await h.controller.access.setDuressCode('5555');
        await h.controller.setDisguise(d);
        await pumpApp(t, h);
        await search(t, '5555');
        expect(h.controller.decoy, isTrue);
      });

      testWidgets('le choix est mémorisé et relu au démarrage', (t) async {
        final h = await Harness.create();
        await h.controller.setDisguise(d);
        expect(h.bridge.last, d);
        h.controller.disguise = Disguise.calculator;
        await h.controller.init();
        expect(h.controller.disguise, d);
      });
    });
  }

  testWidgets('voile de confidentialité après une courte pause, retiré au toucher, puis verrouillage', (t) async {
    final h = await Harness.create(inactivity: const Duration(seconds: 30));
    await pumpApp(t, h);
    await unlock(t);
    expect(find.byKey(const Key('privacy-veil')), findsNothing);
    await t.pump(const Duration(seconds: 11));
    expect(find.byKey(const Key('privacy-veil')), findsOneWidget);
    await t.tapAt(const Offset(200, 600));
    await t.pump();
    expect(find.byKey(const Key('privacy-veil')), findsNothing);
    await t.pump(const Duration(seconds: 31));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('display')), findsOneWidget);
  });

  testWidgets('pendant un écran système (sélecteur de fichiers) : ni voile ni verrouillage ; au retour, rien ne reste flou', (t) async {
    // Défaut trouvé sur un vrai téléphone : le voile restait collé après le retour du sélecteur de fichiers.
    final h = await Harness.create(inactivity: const Duration(seconds: 30));
    await pumpApp(t, h);
    await unlock(t);
    final done = Completer<void>();
    final running = h.controller.external(() => done.future);
    await t.pump(const Duration(seconds: 45));
    expect(find.byKey(const Key('privacy-veil')), findsNothing);
    expect(h.controller.phase, Phase.vault);
    done.complete();
    await running;
    await t.pump(const Duration(seconds: 1));
    expect(find.byKey(const Key('privacy-veil')), findsNothing);
    expect(h.controller.phase, Phase.vault);
  });
}

void tipsTests() {
  testWidgets('la carte d\'aide apparaît une fois, puis reste fermée', (t) async {
    final h = await Harness.create();
    await pumpApp(t, h);
    await unlock(t);
    expect(find.byKey(const Key('tips')), findsOneWidget);
    await t.drag(find.byType(ListView), const Offset(0, -400));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('tips-ok')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('tips')), findsNothing);
    expect(await h.store.read('ui.tips_seen'), '1');
  });
}

void externalTests() {
  testWidgets('sélecteur système ouvert : la pause ne verrouille pas ; sinon elle verrouille', (t) async {
    final h = await Harness.create();
    await pumpApp(t, h);
    await unlock(t);
    final release = Completer<void>();
    final pending = h.controller.external(() => release.future);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await t.pump();
    expect(h.controller.phase.name, 'vault');
    release.complete();
    await pending;
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await t.pump();
    expect(h.controller.phase.name, 'calculator');
  });
}
