// Outil de capture : génère des images PNG des écrans (sans téléphone ni émulateur).
// Ignoré dans la suite normale. Pour l'exécuter :
//   flutter test test/screens --dart-define=CAPTURE_DIR=../docs/captures
// Les polices Roboto et Material Icons viennent du SDK Flutter (sinon le texte serait des carrés).

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentinelle/platform/platform_bridge.dart';
import 'package:sentinelle/app/app.dart';
import 'package:sentinelle/core/net/api.dart';
import 'package:sentinelle/core/payload.dart';
import 'package:sentinelle/domain/conversation_service.dart';

import '../support/harness.dart';

const outDir = String.fromEnvironment('CAPTURE_DIR');

Future<void> loadFonts() async {
  final dir = '${Platform.environment['FLUTTER_ROOT'] ?? 'E:/flutter'}/bin/cache/artifacts/material_fonts';
  Future<ByteData> read(String f) async => ByteData.sublistView(await File('$dir/$f').readAsBytes());
  final roboto = FontLoader('Roboto');
  for (final f in ['roboto-regular.ttf', 'roboto-medium.ttf', 'roboto-bold.ttf', 'roboto-light.ttf', 'roboto-italic.ttf']) {
    roboto.addFont(read(f));
  }
  await roboto.load();
  final mono = FontLoader('monospace')..addFont(Future.value(ByteData.sublistView(File('C:/Windows/Fonts/consola.ttf').readAsBytesSync())));
  await mono.load();
  final icons = FontLoader('MaterialIcons')..addFont(read('materialicons-regular.otf'));
  await icons.load();
}

Future<void> pumpShot(WidgetTester t, Harness h) async {
  await t.binding.setSurfaceSize(const Size(390, 844));
  addTearDown(() => t.binding.setSurfaceSize(null));
  t.view.devicePixelRatio = 1.0;
  await t.pumpWidget(RepaintBoundary(key: const Key('shot'), child: SentinelleApp(controller: h.controller)));
  await t.pumpAndSettle();
}

Future<void> shot(WidgetTester t, String name) async {
  await t.pump(const Duration(milliseconds: 400));
  final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(const Key('shot')));
  final bytes = await t.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2.5);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    return data!.buffer.asUint8List();
  });
  final f = File('$outDir/$name.png')..createSync(recursive: true);
  f.writeAsBytesSync(bytes!);
}

Future<void> tapKey(WidgetTester t, String key) async {
  await t.ensureVisible(find.byKey(Key(key)));
  await t.tap(find.byKey(Key(key)));
  await t.pumpAndSettle();
}

void main() {
  test('placeholder', () {}, skip: outDir.isEmpty ? 'CAPTURE_DIR non fourni' : false);
  if (outDir.isEmpty) return;

  testWidgets('captures des écrans', (t) async {
    await t.runAsync(loadFonts);

    // Première ouverture
    final fresh = await Harness.create(configured: false);
    await pumpShot(t, fresh);
    await shot(t, '01-configuration-code');

    // Calculatrice
    final h = await Harness.create();
    await pumpShot(t, h);
    await typeKeys(t, '2+3×4');
    await tapKey(t, 'key-=');
    await shot(t, '02-calculatrice');

    // Espace protégé sans dossier
    await unlock(t);
    await shot(t, '03-accueil');

    // Signalement
    await tapKey(t, 'home-new');
    await t.enterText(find.byKey(const Key('report-code')), 'ABCDEFGHJK');
    await t.enterText(find.byKey(const Key('report-text')), 'Depuis deux semaines, un camarade me menace dans les couloirs et m\'envoie des messages.');
    h.media.image = Attachment(bytes: Uint8List.fromList(List.filled(180000, 7)), mime: 'image/jpeg');
    await tapKey(t, 'att-photo');
    await shot(t, '04-signalement-formulaire');

    await tapKey(t, 'report-continue');
    await shot(t, '05-verification-empreinte');

    await tapKey(t, 'report-send');
    await shot(t, '06-recu');
    await tapKey(t, 'receipt-done');
    await shot(t, '07-accueil-avec-dossier');

    // Conversation avec réponse du référent, fichier et message impossible à vérifier
    final id = h.server.cases.keys.single;
    await h.server.referentReply(id, const TextPayload('Merci d\'avoir écrit. Nous prenons cela au sérieux et nous allons agir. Pouvez-vous me dire quand cela a commencé ?'));
    h.server.cases[id]!.status = 'awaiting_student';
    await h.server.referentReply(id, const TextPayload('Réponse altérée'));
    final e = h.server.cases[id]!.envelopes.last;
    h.server.cases[id]!.envelopes[h.server.cases[id]!.envelopes.length - 1] = EnvelopeDto(
        version: e.version, direction: e.direction, seq: e.seq,
        nonce: e.nonce.replaceRange(0, 1, e.nonce[0] == 'A' ? 'B' : 'A'), ciphertext: e.ciphertext);
    await tapKey(t, 'home-case');
    await t.enterText(find.byKey(const Key('compose')), 'C\'est arrivé lundi dernier');
    await shot(t, '08-conversation');
    await tapKey(t, 'quick-exit');
    await unlock(t);

    await tapKey(t, 'home-help');
    await shot(t, '09-aide');
    await t.pageBack();
    await t.pumpAndSettle();

    await tapKey(t, 'home-settings');
    await shot(t, '10-reglages');
    await tapKey(t, 'set-erase');
    await shot(t, '11-effacement');
    await t.pageBack();
    await t.pumpAndSettle();
    await t.pageBack();
    await t.pumpAndSettle();

    // Récupération par reçu (autre téléphone)
    final other = await Harness.create(server: h.server);
    await pumpShot(t, other);
    await unlock(t);
    await tapKey(t, 'home-restore');
    await t.enterText(find.byKey(const Key('restore-receipt')), 'K7Q2-M9XD-4TRB-HW3N-P8ZA-C6VF-ES');
    await t.enterText(find.byKey(const Key('restore-code')), 'ABCDEFGHJK');
    await shot(t, '12-recuperation');

    // Erreur neutre hors ligne
    other.server.offline = true;
    await tapKey(t, 'restore-go');
    await shot(t, '13-erreur-hors-ligne');

    // Déguisements
    final notes = await Harness.create();
    await notes.controller.setDisguise(Disguise.notes);
    await pumpShot(t, notes);
    await shot(t, '14-deguisement-notes');
    final weather = await Harness.create();
    await weather.controller.setDisguise(Disguise.weather);
    await pumpShot(t, weather);
    await shot(t, '15-deguisement-meteo');
  });
}
