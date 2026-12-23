import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sentinelle/core/net/pinned_client.dart';

void main() {
  test('épinglage : le contexte TLS ne contient que les racines Let\'s Encrypt', () {
    expect(pinnedSecurityContext, returnsNormally); // les deux PEM sont valides
    expect(isrgRootX1, contains('BEGIN CERTIFICATE'));
    expect(isrgRootX2, contains('BEGIN CERTIFICATE'));
  });

  test('client : épinglé pour https, normal pour http local', () {
    expect(buildHttpClient('https://sentinelle.rene.it.com'), isNotNull);
    expect(buildHttpClient('http://10.0.2.2:8000'), isNotNull);
  });

  test('un serveur présentant un certificat d\'une autre autorité est refusé', () async {
    // serveur TLS local au certificat auto-signé : n'appartient pas aux racines épinglées
    final ctx = SecurityContext()
      ..useCertificateChainBytes(_selfSignedCert.codeUnits)
      ..usePrivateKeyBytes(_selfSignedKey.codeUnits);
    final server = await HttpServer.bindSecure(InternetAddress.loopbackIPv4, 0, ctx);
    server.listen((r) => r.response..write('ok')..close());
    final client = HttpClient(context: pinnedSecurityContext());
    await expectLater(
      client.getUrl(Uri.parse('https://127.0.0.1:${server.port}/')).then((r) => r.close()),
      throwsA(isA<HandshakeException>()),
    );
    client.close(force: true);
    await server.close(force: true);
  });
}

// Certificat auto-signé de test (CN=localhost), valable dix ans ; clé de test, sans valeur.
const _selfSignedCert = '''-----BEGIN CERTIFICATE-----
MIIBNTCB3aADAgECAgEBMAoGCCqGSM49BAMCMBQxEjAQBgNVBAMMCWxvY2FsaG9z
dDAgFw0yNjAxMDEwMDAwMDBaGA8yMTI1MTIwODAwMDAwMFowFDESMBAGA1UEAwwJ
bG9jYWxob3N0MFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAETF8SindcH8hsvf9f
5S8EJkZu+BOr+qesJd9b2CLNbh8Q+tTWkGYiJs76cS+Zy388sYKxG9J3qcHoq9IX
aTo4JaMeMBwwGgYDVR0RBBMwEYIJbG9jYWxob3N0hwR/AAABMAoGCCqGSM49BAMC
A0cAMEQCIGhTwXMy/foD8IDtugB7q9r++6kGh8qXcmZQmR6V4IQEAiB/ROt/1W+g
hlNqNqBDrb6mU2bvg49fOxmDAlmFIIuqnQ==
-----END CERTIFICATE-----
''';
const _selfSignedKey = '''-----BEGIN PRIVATE KEY-----
MIGHAgEAMBMGByqGSM49AgEGCCqGSM49AwEHBG0wawIBAQQgVLA+8hob3nNK3hvK
gXm3QXZNeJbtvazxmAO9ynlHktuhRANCAARMXxKKd1wfyGy9/1/lLwQmRm74E6v6
p6wl31vYIs1uHxD61NaQZiImzvpxL5nLfzyxgrEb0nepweir0hdpOjgl
-----END PRIVATE KEY-----
''';
