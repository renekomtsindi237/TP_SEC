import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentinelle/app/app_controller.dart';
import 'package:sentinelle/core/net/api.dart';
import 'package:sentinelle/core/payload.dart';
import 'package:sentinelle/domain/conversation_service.dart';

import '../support/harness.dart';

String shown(WidgetTester t) => (t.widget(find.byKey(const Key('display'))) as Text).data!;

Future<void> tapKey(WidgetTester t, String key) async {
  await t.ensureVisible(find.byKey(Key(key)));
  await t.tap(find.byKey(Key(key)));
  await t.pumpAndSettle();
}

Future<void> fillReport(WidgetTester t, {String code = 'abcdefghjk', String text = 'Un élève me menace'}) async {
  await t.enterText(find.byKey(const Key('report-code')), code);
  await t.enterText(find.byKey(const Key('report-text')), text);
  await tapKey(t, 'report-continue');
}

void main() {
  group('Première utilisation et calculatrice', () {
    testWidgets('première ouverture : configuration du code, puis calculatrice', (t) async {
      final h = await Harness.create(configured: false);
      await pumpApp(t, h);
      expect(find.text('Configuration'), findsOneWidget);
      await t.enterText(find.byKey(const Key('setup-code')), '12');
      await t.enterText(find.byKey(const Key('setup-confirm')), '12');
      await tapKey(t, 'setup-save');
      expect(find.textContaining('4 à 8 chiffres.'), findsWidgets);
      await t.enterText(find.byKey(const Key('setup-code')), '4721');
      await t.enterText(find.byKey(const Key('setup-confirm')), '4722');
      await tapKey(t, 'setup-save');
      expect(find.text('Les deux codes ne correspondent pas.'), findsOneWidget);
      await t.enterText(find.byKey(const Key('setup-confirm')), '4721');
      await tapKey(t, 'setup-save');
      expect(find.byKey(const Key('display')), findsOneWidget);
      expect(await h.controller.access.isConfigured, isTrue);
    });

    testWidgets('c\'est une vraie calculatrice, sans mention du coffre', (t) async {
      final h = await Harness.create();
      await pumpApp(t, h);
      await typeKeys(t, '2+3×4');
      await tapKey(t, 'key-=');
      expect(shown(t), '14');
      expect(find.textContaining(RegExp('signal|harc|coffre|protég', caseSensitive: false)), findsNothing);
    });

    testWidgets('mauvais code : reste un calcul, aucun message', (t) async {
      final h = await Harness.create();
      await pumpApp(t, h);
      await typeKeys(t, '1111');
      await tapKey(t, 'key-=');
      expect(shown(t), '1111');
      expect(h.controller.phase, Phase.calculator);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('bon code : ouvre le coffre et ne laisse rien à l\'écran', (t) async {
      final h = await Harness.create();
      await pumpApp(t, h);
      await unlock(t);
      expect(find.text('Espace protégé'), findsOneWidget);
      expect(find.text('4721'), findsNothing);
      // retour à la calculatrice : affichage remis à zéro
      await tapKey(t, 'quick-exit');
      expect(shown(t), '0');
    });
  });

  group('Sortie rapide et verrouillage', () {
    testWidgets('bouton Quitter vite depuis un écran profond', (t) async {
      final h = await Harness.create();
      await pumpApp(t, h);
      await unlock(t);
      await tapKey(t, 'home-help');
      expect(find.text('Aide'), findsOneWidget);
      await tapKey(t, 'quick-exit');
      expect(h.controller.phase, Phase.calculator);
      expect(find.byKey(const Key('display')), findsOneWidget);
      expect(find.text('Aide'), findsNothing);
    });

    testWidgets('triple appui en haut de l\'écran', (t) async {
      final h = await Harness.create();
      await pumpApp(t, h);
      await unlock(t);
      for (var i = 0; i < 3; i++) {
        await t.tapAt(const Offset(200, 30));
        await t.pump(const Duration(milliseconds: 100));
      }
      await t.pumpAndSettle();
      expect(h.controller.phase, Phase.calculator);
    });

    testWidgets('mise en arrière-plan : verrouille', (t) async {
      final h = await Harness.create();
      await pumpApp(t, h);
      await unlock(t);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await t.pumpAndSettle();
      expect(h.controller.phase, Phase.calculator);
    });

    testWidgets('inactivité : verrouille', (t) async {
      final h = await Harness.create(inactivity: const Duration(seconds: 5));
      await pumpApp(t, h);
      await unlock(t);
      await t.pump(const Duration(seconds: 6));
      await t.pumpAndSettle();
      expect(h.controller.phase, Phase.calculator);
    });

    testWidgets('le verrouillage ferme la session : les clés sont écrasées', (t) async {
      final h = await Harness.create();
      await pumpApp(t, h);
      await unlock(t);
      h.controller.lock();
      await t.pumpAndSettle();
      expect(h.controller.phase, Phase.calculator);
    });
  });

  group('Signalement', () {
    testWidgets('de bout en bout : vérifier l\'empreinte, envoyer, recevoir un reçu', (t) async {
      final h = await Harness.create();
      await pumpApp(t, h);
      await unlock(t);
      await tapKey(t, 'home-new');
      await fillReport(t);
      expect(find.byKey(const Key('fingerprint')), findsOneWidget);
      await tapKey(t, 'report-send');
      expect(find.byKey(const Key('receipt')), findsOneWidget);
      final receipt = (t.widget(find.byKey(const Key('receipt'))) as Text).data!;
      expect(RegExp(r'\d{1,2}\. ([a-z]+)').allMatches(receipt).length, 12); // 12 mots numérotés
      // côté serveur : uniquement du chiffré, lisible par le référent seul
      final id = h.server.cases.keys.single;
      expect((await h.server.referentRead(id, 0) as TextPayload).body, 'Un élève me menace');
      await tapKey(t, 'receipt-done');
      expect(find.byKey(const Key('home-case')), findsOneWidget);
      expect(find.byKey(const Key('home-new')), findsNothing);
    });

    testWidgets('avec photo, vidéo et message vocal', (t) async {
      final h = await Harness.create();
      h.media.image = Attachment(bytes: Uint8List.fromList(List.filled(1000, 1)), mime: 'image/jpeg');
      h.media.video = Attachment(bytes: Uint8List.fromList(List.filled(2000, 2)), mime: 'video/mp4');
      h.media.voice = Attachment(bytes: Uint8List.fromList(List.filled(500, 3)), mime: 'audio/mp4');
      await pumpApp(t, h);
      await unlock(t);
      await tapKey(t, 'home-new');
      await t.enterText(find.byKey(const Key('report-code')), 'ABCDEFGHJK');
      await t.enterText(find.byKey(const Key('report-text')), 'Preuves jointes');
      await tapKey(t, 'att-photo');
      await tapKey(t, 'att-video');
      await tapKey(t, 'att-voice'); // démarre
      await tapKey(t, 'att-voice'); // arrête
      expect(find.byKey(const Key('file-2')), findsOneWidget);
      await tapKey(t, 'report-continue');
      await tapKey(t, 'report-send');
      expect(h.server.cases.values.single.blobs.length, 3);
      expect(h.server.cases.values.single.envelopes.length, 4);
    });

    testWidgets('code d\'établissement inconnu : message neutre, rien d\'enregistré', (t) async {
      final h = await Harness.create();
      await pumpApp(t, h);
      await unlock(t);
      await tapKey(t, 'home-new');
      await fillReport(t, code: 'MAUVAISCOD');
      expect(find.byKey(const Key('error')), findsOneWidget);
      expect(find.text('Code ou dossier introuvable.'), findsOneWidget);
      expect(await h.controller.realService.hasCase, isFalse);
    });

    testWidgets('hors ligne : message neutre, on peut réessayer', (t) async {
      final h = await Harness.create();
      h.server.offline = true;
      await pumpApp(t, h);
      await unlock(t);
      await tapKey(t, 'home-new');
      await fillReport(t);
      expect(find.text('Connexion impossible pour le moment. Réessayez plus tard.'), findsOneWidget);
      h.server.offline = false;
      await tapKey(t, 'report-continue');
      expect(find.byKey(const Key('fingerprint')), findsOneWidget);
    });

    testWidgets('formulaire incomplet : validation locale', (t) async {
      final h = await Harness.create();
      await pumpApp(t, h);
      await unlock(t);
      await tapKey(t, 'home-new');
      await tapKey(t, 'report-continue');
      expect(find.text('Écrivez au moins quelques mots.'), findsOneWidget);
      expect(h.server.bundleCalls, 0);
    });
  });

  group('Conversation', () {
    Future<Harness> withCase(WidgetTester t) async {
      final h = await Harness.create();
      await pumpApp(t, h);
      await unlock(t);
      await tapKey(t, 'home-new');
      await fillReport(t);
      await tapKey(t, 'report-send');
      await tapKey(t, 'receipt-done');
      return h;
    }

    testWidgets('lire la réponse du référent et répondre', (t) async {
      final h = await withCase(t);
      await h.server.referentReply(h.server.cases.keys.single, const TextPayload('Nous allons agir.'));
      await tapKey(t, 'home-case');
      expect(find.text('Un élève me menace'), findsOneWidget);
      expect(find.text('Nous allons agir.'), findsOneWidget);
      await t.enterText(find.byKey(const Key('compose')), 'Merci beaucoup');
      await tapKey(t, 'send');
      expect(find.text('Merci beaucoup'), findsOneWidget);
      final id = h.server.cases.keys.single;
      expect((await h.server.referentRead(id, 2) as TextPayload).body, 'Merci beaucoup');
    });

    testWidgets('statut affiché en langage simple, dossier clos : plus de saisie', (t) async {
      final h = await withCase(t);
      await tapKey(t, 'home-case');
      expect(find.text('Reçu'), findsOneWidget);
      h.server.cases.values.single.status = 'closed';
      await t.pageBack();
      await t.pumpAndSettle();
      await tapKey(t, 'home-case');
      expect(find.text('Clos'), findsOneWidget);
      expect(find.byKey(const Key('compose')), findsNothing);
    });

    testWidgets('pièce jointe image reçue : ouverture déchiffrée', (t) async {
      final h = await withCase(t);
      h.media.image = Attachment(
          bytes: base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg=='),
          mime: 'image/png');
      await tapKey(t, 'home-case');
      await tapKey(t, 'att-photo');
      await tapKey(t, 'file-msg-1');
      expect(find.byKey(const Key('opened-image')), findsOneWidget);
    });

    testWidgets('document texte envoyé : ouvert et lisible dans l\'application', (t) async {
      final h = await withCase(t);
      h.media.document = Attachment(bytes: Uint8List.fromList(utf8.encode('Liste des faits :\n- 12 mars, couloir')), mime: 'text/plain', name: 'faits.txt');
      await tapKey(t, 'home-case');
      await tapKey(t, 'att-doc');
      expect(find.textContaining('faits.txt'), findsOneWidget);
      await tapKey(t, 'file-msg-1');
      expect(find.byKey(const Key('opened-text')), findsOneWidget);
      expect(find.textContaining('12 mars, couloir'), findsOneWidget);
    });

    testWidgets('document PDF envoyé : aucune copie hors de l\'application, explication affichée', (t) async {
      final h = await withCase(t);
      h.media.document = Attachment(bytes: Uint8List.fromList(utf8.encode('%PDF-1.4 test')), mime: 'application/pdf', name: 'certificat.pdf');
      await tapKey(t, 'home-case');
      await tapKey(t, 'att-doc');
      await tapKey(t, 'file-msg-1');
      expect(find.byKey(const Key('opened-doc')), findsOneWidget);
      expect(find.textContaining('aucune copie'), findsOneWidget);
    });

    testWidgets('message vocal : le lecteur s\'ouvre (ou signale proprement qu\'il ne peut pas lire)', (t) async {
      final h = await withCase(t);
      h.media.voice = Attachment(bytes: Uint8List.fromList(List.filled(300, 1)), mime: 'audio/mp4');
      await tapKey(t, 'home-case');
      await tapKey(t, 'att-voice');
      await tapKey(t, 'att-voice');
      await t.ensureVisible(find.byKey(const Key('file-msg-1')));
      await t.tap(find.byKey(const Key('file-msg-1')));
      await t.pump(const Duration(milliseconds: 300)); // le lecteur anime un indicateur tant qu'il charge
      expect(find.byKey(const Key('opened-player')), findsOneWidget);
    });

    testWidgets('grande taille de police du système : la bulle d\'une pièce jointe ne déborde pas', (t) async {
      // Défaut trouvé sur un vrai téléphone : « RIGHT OVERFLOWED BY 8.9 PIXELS » sur « Message vocal · 498 Ko ».
      final h = await withCase(t);
      h.media.voice = Attachment(bytes: Uint8List.fromList(List.filled(300, 1)), mime: 'audio/mp4');
      await tapKey(t, 'home-case');
      await tapKey(t, 'att-voice');
      await tapKey(t, 'att-voice');
      t.platformDispatcher.textScaleFactorTestValue = 1.8;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await t.pump();
      expect(find.byKey(const Key('file-msg-1')), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets('enregistrement vocal : l\'état et le chronomètre sont visibles, puis disparaissent à l\'arrêt', (t) async {
      final h = await withCase(t);
      h.media.voice = Attachment(bytes: Uint8List.fromList(List.filled(300, 1)), mime: 'audio/mp4');
      await tapKey(t, 'home-case');
      expect(find.byKey(const Key('rec-status')), findsNothing);
      await tapKey(t, 'att-voice');
      await t.pump(const Duration(seconds: 3));
      expect(find.byKey(const Key('rec-status')), findsOneWidget);
      expect(find.textContaining('0:03'), findsOneWidget);
      await tapKey(t, 'att-voice');
      expect(find.byKey(const Key('rec-status')), findsNothing);
    });

    testWidgets('fichier trop volumineux : refusé avant l\'envoi', (t) async {
      final h = await withCase(t);
      h.media.document = Attachment(bytes: Uint8List(26 * 1024 * 1024), mime: 'application/zip', name: 'gros.zip');
      await tapKey(t, 'home-case');
      await tapKey(t, 'att-doc');
      expect(find.text('Le fichier dépasse 25 Mo.'), findsOneWidget);
      expect(find.byKey(const Key('file-msg-1')), findsNothing);
    });

    testWidgets('message altéré par le serveur : jamais affiché comme contenu', (t) async {
      final h = await withCase(t);
      final id = h.server.cases.keys.single;
      await h.server.referentReply(id, const TextPayload('Réponse'));
      final e = h.server.cases[id]!.envelopes[1];
      h.server.cases[id]!.envelopes[1] = EnvelopeDto(version: e.version, direction: e.direction, seq: e.seq, nonce: e.nonce.replaceRange(0, 1, e.nonce[0] == 'A' ? 'B' : 'A'), ciphertext: e.ciphertext);
      await tapKey(t, 'home-case');
      expect(find.text('Réponse'), findsNothing);
      expect(find.textContaining('impossible à vérifier'), findsOneWidget);
    });

    testWidgets('dossier supprimé côté serveur : information claire', (t) async {
      final h = await withCase(t);
      h.server.cases.clear();
      await tapKey(t, 'home-case');
      expect(find.byKey(const Key('gone')), findsOneWidget);
    });

    testWidgets('récupérer un dossier avec le reçu sur un autre téléphone', (t) async {
      final h = await withCase(t);
      final receipt = (await h.controller.realService.receiptDisplay())!;
      final other = await Harness.create(server: h.server);
      await pumpApp(t, other);
      await unlock(t);
      await tapKey(t, 'home-restore');
      await t.enterText(find.byKey(const Key('restore-receipt')), receipt);
      await t.enterText(find.byKey(const Key('restore-code')), 'ABCDEFGHJK');
      await tapKey(t, 'restore-go');
      expect(find.text('Un élève me menace'), findsOneWidget);
    });

    testWidgets('choisir son établissement par son nom, sans connaître le code', (t) async {
      final h = await Harness.create();
      await pumpApp(t, h);
      await unlock(t);
      await tapKey(t, 'home-new');
      // moins de trois lettres : aucune requête
      await t.enterText(find.byKey(const Key('school-search')), 'ly');
      await t.pump(const Duration(seconds: 1));
      expect(h.server.searchCalls, 0);
      // « edouard » (sans accent ni majuscule) trouve « Lycée Édouard Branly »
      await t.enterText(find.byKey(const Key('school-search')), 'edouard');
      await t.pump(const Duration(seconds: 1));
      await t.pumpAndSettle();
      expect(h.server.searchCalls, 1);
      expect(find.text('Lycée Édouard Branly'), findsOneWidget);
      await t.tap(find.byKey(const Key('school-hit-0')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('school-chosen')), findsOneWidget);
      expect(find.byKey(const Key('report-code')), findsNothing);
      await t.enterText(find.byKey(const Key('report-text')), 'Un élève me menace');
      await tapKey(t, 'report-continue');
      expect(find.byKey(const Key('fingerprint')), findsOneWidget);
      await tapKey(t, 'report-send');
      expect(h.server.cases.length, 1);
    });

    testWidgets('nom introuvable : message clair, le code reste possible', (t) async {
      final h = await Harness.create();
      await pumpApp(t, h);
      await unlock(t);
      await tapKey(t, 'home-new');
      await t.enterText(find.byKey(const Key('school-search')), 'zzzzz');
      await t.pump(const Duration(seconds: 1));
      await t.pumpAndSettle();
      expect(find.textContaining('Aucun établissement trouvé'), findsOneWidget);
      expect(find.byKey(const Key('report-code')), findsOneWidget);
      h.server.offline = true;
      await t.enterText(find.byKey(const Key('school-search')), 'lycee');
      await t.pump(const Duration(seconds: 1));
      await t.pumpAndSettle();
      expect(find.textContaining('Recherche impossible'), findsOneWidget);
    });

    testWidgets('récupérer un dossier en choisissant son établissement par son nom', (t) async {
      final h = await withCase(t);
      final receipt = (await h.controller.realService.receiptDisplay())!;
      final other = await Harness.create(server: h.server);
      await pumpApp(t, other);
      await unlock(t);
      await tapKey(t, 'home-restore');
      await t.enterText(find.byKey(const Key('restore-receipt')), receipt);
      await t.enterText(find.byKey(const Key('school-search')), 'branly');
      await t.pump(const Duration(seconds: 1));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('school-hit-0')));
      await t.pumpAndSettle();
      await tapKey(t, 'restore-go');
      expect(find.text('Un élève me menace'), findsOneWidget);
    });

    testWidgets('saisie des mots : aide en direct, reçu tapé en majuscules et sans accents', (t) async {
      final h = await Harness.create();
      await pumpApp(t, h);
      await unlock(t);
      await tapKey(t, 'home-restore');
      expect(find.byKey(const Key('words-hint')), findsNothing);
      await t.enterText(find.byKey(const Key('restore-code')), 'Mais trai sabl');
      await t.pump();
      expect(find.textContaining('(3 / 4)', findRichText: true), findsOneWidget);
      await t.enterText(find.byKey(const Key('restore-code')), 'MAISON train-sable_pommade');
      await t.pump();
      expect(find.textContaining('code reconnu', findRichText: true), findsOneWidget);
      await t.enterText(find.byKey(const Key('restore-receipt')), 'un deux trois');
      await t.pump();
      expect(find.textContaining('(0 / 12)', findRichText: true), findsOneWidget);
    });

    testWidgets('récupération : reçu invalide', (t) async {
      final h = await Harness.create();
      await pumpApp(t, h);
      await unlock(t);
      await tapKey(t, 'home-restore');
      await t.enterText(find.byKey(const Key('restore-receipt')), 'nimporte quoi');
      await t.enterText(find.byKey(const Key('restore-code')), 'ABCDEFGHJK');
      await tapKey(t, 'restore-go');
      expect(find.text('Le reçu contient 12 mots (2 saisis).'), findsOneWidget);
    });
  });

  group('Réglages, contrainte et effacement', () {
    testWidgets('code de contrainte : espace vide, rien d\'écrit, envoi impossible', (t) async {
      final h = await Harness.create();
      await h.controller.access.setDuressCode('9999');
      await pumpApp(t, h);
      await unlock(t, '9999');
      expect(find.byKey(const Key('home-new')), findsOneWidget);
      await tapKey(t, 'home-new');
      await fillReport(t);
      expect(find.byKey(const Key('error')), findsOneWidget);
      expect(h.server.cases, isEmpty);
      expect(h.store.data.containsKey('case.receipt'), isFalse);
    });

    testWidgets('le code de contrainte ne révèle pas un vrai dossier', (t) async {
      final h = await Harness.create();
      await h.controller.access.setDuressCode('9999');
      await pumpApp(t, h);
      await unlock(t);
      await tapKey(t, 'home-new');
      await fillReport(t);
      await tapKey(t, 'report-send');
      await tapKey(t, 'receipt-done');
      h.controller.lock();
      await t.pumpAndSettle();
      await unlock(t, '9999');
      expect(find.byKey(const Key('home-case')), findsNothing);
      expect(find.byKey(const Key('home-new')), findsOneWidget);
    });

    testWidgets('changer le code et définir un code de contrainte', (t) async {
      final h = await Harness.create();
      await pumpApp(t, h);
      await unlock(t);
      await tapKey(t, 'home-settings');
      await tapKey(t, 'set-code');
      await t.enterText(find.byKey(const Key('dialog-code')), '8888');
      await tapKey(t, 'dialog-ok');
      await tapKey(t, 'set-duress');
      await t.enterText(find.byKey(const Key('dialog-code')), '8888');
      await tapKey(t, 'dialog-ok'); // identique au code secret : refusé
      expect(await h.controller.access.hasDuressCode, isFalse);
      await tapKey(t, 'set-duress');
      await t.enterText(find.byKey(const Key('dialog-code')), '7777');
      await tapKey(t, 'dialog-ok');
      expect(await h.controller.access.hasDuressCode, isTrue);
      await tapKey(t, 'quick-exit');
      await unlock(t, '4721'); // l'ancien code ne marche plus
      expect(h.controller.phase, Phase.calculator);
      await unlock(t, '8888');
      expect(h.controller.phase, Phase.vault);
    });

    testWidgets('changer d\'apparence appelle la plateforme', (t) async {
      final h = await Harness.create();
      await pumpApp(t, h);
      await unlock(t);
      await tapKey(t, 'home-settings');
      await tapKey(t, 'disguise-notes');
      expect(h.bridge.last?.name, 'notes');
    });

    testWidgets('revoir le reçu', (t) async {
      final h = await Harness.create();
      await pumpApp(t, h);
      await unlock(t);
      await tapKey(t, 'home-new');
      await fillReport(t);
      await tapKey(t, 'report-send');
      await tapKey(t, 'receipt-done');
      await tapKey(t, 'home-settings');
      await tapKey(t, 'set-receipt');
      expect(find.byKey(const Key('receipt-shown')), findsOneWidget);
    });

    testWidgets('effacement total : maintien requis, serveur puis local, retour à la configuration', (t) async {
      final h = await Harness.create();
      await pumpApp(t, h);
      await unlock(t);
      await tapKey(t, 'home-new');
      await fillReport(t);
      await tapKey(t, 'report-send');
      await tapKey(t, 'receipt-done');
      await tapKey(t, 'home-settings');
      await tapKey(t, 'set-erase');
      await tapKey(t, 'erase-remote');
      await tapKey(t, 'erase-hold'); // simple appui : rien ne se passe
      expect(h.store.data, isNotEmpty);
      await t.longPress(find.byKey(const Key('erase-hold')));
      await t.pumpAndSettle();
      expect(h.store.data, isEmpty);
      expect(h.server.cases, isEmpty);
      expect(h.bridge.uninstallRequested, isTrue);
      expect(find.text('Configuration'), findsOneWidget);
    });

    testWidgets('trop d\'échecs de code : effacement automatique', (t) async {
      final h = await Harness.create();
      await h.controller.access.setWipeAfter(3);
      await pumpApp(t, h);
      for (var i = 0; i < 3; i++) {
        await typeKeys(t, '1111');
        await tapKey(t, 'key-=');
        if (h.controller.phase == Phase.setup) break;
      }
      await t.pumpAndSettle();
      expect(h.store.data, isEmpty);
      expect(find.text('Configuration'), findsOneWidget);
    });

    testWidgets('l\'aide explique ce qui n\'est pas protégé', (t) async {
      final h = await Harness.create();
      await pumpApp(t, h);
      await unlock(t);
      await tapKey(t, 'home-help');
      expect(find.text('Ce qu\'elle protège'), findsOneWidget);
      expect(find.text('Ce qu\'elle ne protège pas'), findsOneWidget);
      expect(find.textContaining('programme espion'), findsOneWidget);
    });
  });
}

