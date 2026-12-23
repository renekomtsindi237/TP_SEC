import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app/app.dart';
import 'app/app_controller.dart';
import 'core/crypto/cryptography_facade.dart';
import 'core/net/api.dart';
import 'core/net/pinned_client.dart';
import 'core/storage/secure_store.dart';
import 'domain/access_control.dart';
import 'domain/conversation_service.dart';
import 'platform/media_picker.dart';
import 'platform/platform_bridge.dart';

/// URL du serveur, fixée à la compilation : --dart-define=API_URL=https://api.exemple-edu.org
const apiUrl = String.fromEnvironment('API_URL', defaultValue: 'https://api.exemple-edu.org');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  final store = KeystoreSecureStore();
  final controller = AppController(
    store: store,
    access: AccessControl(store),
    realService: CaseService(api: HttpSentinelleApi(apiUrl, client: buildHttpClient(apiUrl)), crypto: CryptographyFacade(), store: store),
    media: DeviceMediaPicker(),
    bridge: MethodChannelBridge(),
  );
  await controller.init();
  runApp(SentinelleApp(controller: controller));
}
