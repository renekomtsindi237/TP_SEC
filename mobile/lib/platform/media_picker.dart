import 'dart:io';
import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import '../domain/conversation_service.dart';

/// Capture de médias. Les fichiers sont lus en mémoire puis supprimés : jamais dans la galerie.
abstract class MediaPicker {
  Future<Attachment?> pickImage();
  Future<Attachment?> pickVideo();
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
    return Attachment(bytes: Uint8List.fromList(bytes), mime: f.mimeType ?? fallbackMime);
  }

  @override
  Future<Attachment?> pickImage() async =>
      _fromXFile(await _picker.pickImage(source: ImageSource.gallery, imageQuality: 85), 'image/jpeg');

  @override
  Future<Attachment?> pickVideo() async =>
      _fromXFile(await _picker.pickVideo(source: ImageSource.gallery, maxDuration: const Duration(minutes: 2)), 'video/mp4');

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
