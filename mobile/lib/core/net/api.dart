import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

class ApiException implements Exception {
  const ApiException(this.status);
  final int status;
  bool get isNotFound => status == 404;
  bool get isConflict => status == 409;
  @override
  String toString() => 'ApiException($status)';
}

/// Le réseau est indisponible (ou le serveur injoignable). Message neutre côté interface.
class OfflineException implements Exception {
  const OfflineException();
}

class EstablishmentHit {
  const EstablishmentHit({required this.id, required this.name});
  final String id;
  final String name;

  /// Référence envoyée à la place du code : le serveur la reconnaît au préfixe « est: ».
  String get ref => 'est:$id';
}

class Bundle {
  const Bundle({required this.referentPub, required this.powChallenge, required this.powBits});
  final String referentPub; // base64url
  final String powChallenge;
  final int powBits;
}

class EnvelopeDto {
  const EnvelopeDto({
    required this.version,
    required this.direction,
    required this.seq,
    required this.nonce,
    required this.ciphertext,
  });
  final int version;
  final String direction; // e2r | r2e
  final int seq;
  final String nonce; // base64url
  final String ciphertext; // base64url

  Map<String, Object?> toJson() => {
        'version': version,
        'direction': direction,
        'seq': seq,
        'nonce': nonce,
        'ciphertext': ciphertext,
      };

  factory EnvelopeDto.fromJson(Map<String, Object?> m) => EnvelopeDto(
        version: m['version'] as int,
        direction: m['direction'] as String,
        seq: m['seq'] as int,
        nonce: m['nonce'] as String,
        ciphertext: m['ciphertext'] as String,
      );
}

class MessagesResult {
  const MessagesResult(this.status, this.envelopes, {this.referentPub});
  final String status;
  final List<EnvelopeDto> envelopes;

  /// Clé du référent qui protège CE dossier (celle de l'époque de sa création), après rotation éventuelle.
  final String? referentPub;
}

/// Points d'accès élève du serveur (docs/07 §2.1, backend/openapi.json).
abstract class SentinelleApi {
  Future<List<EstablishmentHit>> searchEstablishments(String query);
  Future<Bundle> bundle(String joinCode);
  Future<void> createCase({
    required String joinCode,
    required String caseId,
    required String lookupToken,
    required String clientPub,
    required EnvelopeDto envelope,
    required String powChallenge,
    required int powCounter,
    String? referentPub,
  });
  Future<MessagesResult> messages(String caseId, String lookupToken, {int after = -1});
  Future<void> postMessage(String caseId, String lookupToken, EnvelopeDto envelope);
  Future<String> uploadAttachment(String caseId, String lookupToken, Uint8List bytes);
  Future<Uint8List> downloadAttachment(String caseId, String lookupToken, String blobId);
  Future<void> deleteCase(String caseId, String lookupToken);
}

class HttpSentinelleApi implements SentinelleApi {
  HttpSentinelleApi(this.baseUrl, {http.Client? client}) : _http = client ?? http.Client();

  final String baseUrl;
  final http.Client _http;

  Uri _u(String path, [Map<String, String>? q]) =>
      Uri.parse('$baseUrl/v1/public$path').replace(queryParameters: q);

  Map<String, String> _auth(String caseId, String token) => {'Authorization': 'Case $caseId.$token'};

  Future<http.Response> _send(Future<http.Response> Function() call) async {
    final http.Response r;
    try {
      r = await call().timeout(const Duration(seconds: 30));
    } catch (_) {
      throw const OfflineException();
    }
    if (r.statusCode >= 400) throw ApiException(r.statusCode);
    return r;
  }

  Map<String, Object?> _json(http.Response r) =>
      jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, Object?>;

  @override
  Future<List<EstablishmentHit>> searchEstablishments(String query) async {
    final r = await _send(() => _http.get(_u('/establishments/search', {'q': query})));
    final list = jsonDecode(utf8.decode(r.bodyBytes)) as List<Object?>;
    return [for (final m in list.cast<Map<String, Object?>>()) EstablishmentHit(id: m['id'] as String, name: m['name'] as String)];
  }

  @override
  Future<Bundle> bundle(String joinCode) async {
    final r = await _send(() => _http.get(_u('/establishments/bundle'), headers: {'X-Join-Code': joinCode}));
    final m = _json(r);
    return Bundle(
      referentPub: m['referent_pub'] as String,
      powChallenge: m['pow_challenge'] as String,
      powBits: m['pow_bits'] as int,
    );
  }

  @override
  Future<void> createCase({
    required String joinCode,
    required String caseId,
    required String lookupToken,
    required String clientPub,
    required EnvelopeDto envelope,
    required String powChallenge,
    required int powCounter,
    String? referentPub,
  }) async {
    await _send(() => _http.post(
          _u('/cases'),
          headers: {'X-Join-Code': joinCode, 'Content-Type': 'application/json'},
          body: jsonEncode({
            'case_id': caseId,
            'lookup_token': lookupToken,
            'client_pub': clientPub,
            'referent_pub': ?referentPub,
            'envelope': envelope.toJson(),
            'pow': {'challenge': powChallenge, 'counter': powCounter},
          }),
        ));
  }

  @override
  Future<MessagesResult> messages(String caseId, String lookupToken, {int after = -1}) async {
    final r = await _send(() => _http.get(_u('/cases/$caseId/messages', {'after': '$after'}),
        headers: _auth(caseId, lookupToken)));
    final m = _json(r);
    return MessagesResult(
      m['status'] as String,
      [for (final e in m['envelopes'] as List) EnvelopeDto.fromJson((e as Map).cast<String, Object?>())],
      referentPub: m['referent_pub'] as String?,
    );
  }

  @override
  Future<void> postMessage(String caseId, String lookupToken, EnvelopeDto envelope) async {
    await _send(() => _http.post(_u('/cases/$caseId/messages'),
        headers: {..._auth(caseId, lookupToken), 'Content-Type': 'application/json'},
        body: jsonEncode(envelope.toJson())));
  }

  @override
  Future<String> uploadAttachment(String caseId, String lookupToken, Uint8List bytes) async {
    final r = await _send(() => _http.post(_u('/cases/$caseId/attachments'),
        headers: {..._auth(caseId, lookupToken), 'Content-Type': 'application/octet-stream'}, body: bytes));
    return _json(r)['blob_id'] as String;
  }

  @override
  Future<Uint8List> downloadAttachment(String caseId, String lookupToken, String blobId) async {
    final r = await _send(
        () => _http.get(_u('/cases/$caseId/attachments/$blobId'), headers: _auth(caseId, lookupToken)));
    return r.bodyBytes;
  }

  @override
  Future<void> deleteCase(String caseId, String lookupToken) async {
    await _send(() => _http.delete(_u('/cases/$caseId'), headers: _auth(caseId, lookupToken)));
  }
}
