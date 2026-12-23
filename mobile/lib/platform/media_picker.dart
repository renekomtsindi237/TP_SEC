import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import '../core/media_scrub.dart';
import '../domain/conversation_service.dart';

/// Capture de médias. Les fichiers sont lus en mémoire puis supprimés : jamais dans la galerie.
abstract class MediaPicker {
  Future<Attachment?> pickImage();
  Future<Attachment?> pickVideo();
  Future<Attachment?> pickDocument();
  Future<bool> startRecording();
  Future<Attachment?> stopRecording();
  Future<void> cancelRecording();
}

class DeviceMediaPicker implements MediaPicker {
  final _picker = ImagePicker();
  final _recorder = AudioRecorder();
  String? _recordPath;

  Future<Attachment?> _fromXFile(XFile? f, String fallbackMime) async {
    if (f == null) return null;
    final bytes = await f.readAsBytes();
    return Attachment(bytes: scrubMetadata(Uint8List.fromList(bytes)), mime: f.mimeType ?? fallbackMime);
  }

  @override
  Future<Attachment?> pickImage() async =>
      _fromXFile(await _picker.pickImage(source: ImageSource.gallery, imageQuality: 85), 'image/jpeg');

  @override
  Future<Attachment?> pickVideo() async =>
      _fromXFile(await _picker.pickVideo(source: ImageSource.gallery, maxDuration: const Duration(minutes: 2)), 'video/mp4');

  /// Documents : PDF, texte, bureautique, archives. Copie temporaire du sélecteur supprimée après lecture.
  @override
  Future<Attachment?> pickDocument() async {
    final f = await FilePicker.pickFile(type: FileType.any);
    if (f == null || f.path == null) return null;
    final bytes = await File(f.path!).readAsBytes();
    try {
      await FilePicker.clearTemporaryFiles();
    } catch (_) {
      // sans importance : le cache est purgé au verrouillage
    }
    return Attachment(bytes: scrubMetadata(Uint8List.fromList(bytes)), mime: mimeFromName(f.name), name: f.name);
  }

  @override
  Future<bool> startRecording() async {
    if (!await _recorder.hasPermission()) return false;
    final dir = await getTemporaryDirectory(); // cache privé de l'application, pas la galerie
    _recordPath = '${dir.path}/r${DateTime.now().microsecondsSinceEpoch}.m4a';
    await _recorder.start(const RecordConfig(), path: _recordPath!);
    return true;
  }

  @override
  Future<Attachment?> stopRecording() async {
    final path = await _recorder.stop();
    if (path == null) return null;
    final bytes = await File(path).readAsBytes();
    await _delete(path);
    return Attachment(bytes: Uint8List.fromList(bytes), mime: 'audio/mp4');
  }

  @override
  Future<void> cancelRecording() async {
    final path = await _recorder.stop();
    if (path != null) await _delete(path);
  }

  Future<void> _delete(String path) async {
    try {
      await File(path).delete();
    } on FileSystemException {
      // déjà supprimé
    }
  }
}

/// Type MIME d'après l'extension (le serveur ne le voit jamais : il est dans le message chiffré).
String mimeFromName(String name) {
  final ext = name.contains('.') ? name.split('.').last.toLowerCase() : '';
  const known = {
    'pdf': 'application/pdf',
    'txt': 'text/plain',
    'md': 'text/plain',
    'csv': 'text/csv',
    'json': 'application/json',
    'doc': 'application/msword',
    'docx': 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'odt': 'application/vnd.oasis.opendocument.text',
    'xls': 'application/vnd.ms-excel',
    'xlsx': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    'ppt': 'application/vnd.ms-powerpoint',
    'pptx': 'application/vnd.openxmlformats-officedocument.presentationml.presentation',
    'zip': 'application/zip',
    'png': 'image/png',
    'jpg': 'image/jpeg',
    'jpeg': 'image/jpeg',
    'mp4': 'video/mp4',
    'mp3': 'audio/mpeg',
    'm4a': 'audio/mp4',
    'wav': 'audio/wav',
    'webm': 'video/webm',
    'mov': 'video/quicktime',
  };
  return known[ext] ?? 'application/octet-stream';
}
