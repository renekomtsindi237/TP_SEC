import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentinelle/app/app.dart';
import 'package:sentinelle/app/app_controller.dart';
import 'package:sentinelle/core/crypto/cryptography_facade.dart';
import 'package:sentinelle/core/storage/secure_store.dart';
import 'package:sentinelle/core/util/b64.dart';
import 'package:sentinelle/domain/access_control.dart';
import 'package:sentinelle/domain/conversation_service.dart';
import 'package:sentinelle/platform/media_picker.dart';
import 'package:sentinelle/platform/platform_bridge.dart';

import 'fake_server.dart';

class FastHasher implements CodeHasher {
  @override
  Future<String> hash(String code, Uint8List salt) async => b64e(sha256.convert([...salt, ...utf8.encode(code)]).bytes);
}

class FakeMedia implements MediaPicker {
  Attachment? image;
  Attachment? video;
  Attachment? voice;
  Attachment? document;
  bool recording = false;
  @override
  Future<Attachment?> pickImage() async => image;
  @override
  Future<Attachment?> pickVideo() async => video;
  @override
  Future<Attachment?> pickDocument() async => document;
  @override
  Future<bool> startRecording() async => recording = true;
  @override
  Future<Attachment?> stopRecording() async {
    recording = false;
    return voice;
  }

  @override
  Future<void> cancelRecording() async => recording = false;
}

class Harness {
  Harness(this.server, this.store, this.controller, this.media, this.bridge);
  final FakeServer server;
  final MemorySecureStore store;
  final AppController controller;
  final FakeMedia media;
  final NoopBridge bridge;

  static Future<Harness> create({bool configured = true, String code = '4721', Duration? inactivity, FakeServer? server}) async {
    final srv = server ?? await FakeServer.create();
    final store = MemorySecureStore();
    final access = AccessControl(store, hasher: FastHasher());
    if (configured) await access.setCode(code);
    final media = FakeMedia();
    final bridge = NoopBridge();
    final controller = AppController(
      store: store,
      access: access,
      realService: CaseService(api: srv, crypto: CryptographyFacade(), store: store, powSolver: (c, b) async => 1),
      media: media,
      bridge: bridge,
      inactivity: inactivity ?? const Duration(seconds: 60),
    );
    await controller.init();
    return Harness(srv, store, controller, media, bridge);
  }
}

Future<void> pumpApp(WidgetTester tester, Harness h) async {
  await tester.binding.setSurfaceSize(const Size(400, 1200));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(SentinelleApp(controller: h.controller));
  await tester.pumpAndSettle();
}

Future<void> typeKeys(WidgetTester tester, String keys) async {
  for (final k in keys.split('')) {
    await tester.tap(find.byKey(Key('key-$k')));
    await tester.pump();
  }
}

Future<void> unlock(WidgetTester tester, [String code = '4721']) async {
  await typeKeys(tester, code);
  await tester.tap(find.byKey(const Key('key-=')));
  await tester.pumpAndSettle();
}
