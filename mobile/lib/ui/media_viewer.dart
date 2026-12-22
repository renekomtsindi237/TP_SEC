// Lecture audio/vidéo et affichage de documents, dans l'application seulement.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../core/payload.dart';
import '../platform/temp_media.dart';

String _kb(int bytes) => bytes < 1024 ? '$bytes o' : bytes < 1048576 ? '${(bytes / 1024).round()} Ko' : '${(bytes / 1048576).toStringAsFixed(1)} Mo';

bool isTextDocument(FilePayload f) => f.mime.startsWith('text/') || f.mime == 'application/json';

/// Contenu du dialogue d'ouverture d'un fichier déjà déchiffré.
Widget mediaContent(FilePayload f, Uint8List bytes) {
  if (f.isImage) return Image.memory(bytes, key: const Key('opened-image'));
  if (f.isVideo || f.isAudio) return MediaPlayerView(key: const Key('opened-player'), bytes: bytes, audio: f.isAudio, mime: f.mime);
  if (isTextDocument(f)) {
    return SingleChildScrollView(child: SelectableText(utf8.decode(bytes, allowMalformed: true), key: const Key('opened-text')));
  }
  return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, key: const Key('opened-doc'), children: [
    Row(children: [const Icon(Icons.description_outlined, size: 36), const SizedBox(width: 12), Expanded(child: Text(f.name ?? 'Document', style: const TextStyle(fontWeight: FontWeight.w600)))]),
    const SizedBox(height: 8),
    Text('${f.mime} · ${_kb(bytes.length)}'),
    const SizedBox(height: 12),
    const Text('Ce type de document n\'est pas affiché dans l\'application, pour ne laisser aucune copie sur le téléphone. La personne référente peut le lire.'),
  ]);
}

class MediaPlayerView extends StatefulWidget {
  const MediaPlayerView({super.key, required this.bytes, required this.audio, required this.mime});
  final Uint8List bytes;
  final bool audio;
  final String mime;
  @override
  State<MediaPlayerView> createState() => _MediaPlayerViewState();
}

class _MediaPlayerViewState extends State<MediaPlayerView> {
  VideoPlayerController? _c;
  File? _file;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    try {
      final ext = widget.mime.contains('mpeg') ? 'mp3' : widget.audio ? 'm4a' : 'mp4';
      _file = await TempMedia.write(widget.bytes, ext);
      final c = VideoPlayerController.file(_file!);
      await c.initialize();
      c.addListener(() {
        if (mounted) setState(() {});
      });
      if (!mounted) {
        await c.dispose();
        return;
      }
      setState(() => _c = c);
      await c.play();
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  void dispose() {
    _c?.dispose();
    final f = _file;
    if (f != null) TempMedia.delete(f);
    super.dispose();
  }

  String _t(Duration d) => '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    if (_failed) return const Text('Ce fichier ne peut pas être lu sur cet appareil.', key: Key('player-error'));
    final c = _c;
    if (c == null) return const SizedBox(height: 80, child: Center(child: CircularProgressIndicator()));
    final v = c.value;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      if (!widget.audio) AspectRatio(aspectRatio: v.aspectRatio == 0 ? 16 / 9 : v.aspectRatio, child: VideoPlayer(c)) else const Icon(Icons.graphic_eq_rounded, size: 72),
      VideoProgressIndicator(c, allowScrubbing: true),
      Row(children: [
        IconButton(key: const Key('player-toggle'), icon: Icon(v.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded), onPressed: () => v.isPlaying ? c.pause() : c.play()),
        Text('${_t(v.position)} / ${_t(v.duration)}'),
      ]),
    ]);
  }
}
