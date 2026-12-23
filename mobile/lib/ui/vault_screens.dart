import 'dart:async';

import 'package:flutter/material.dart';

import '../app/app_controller.dart';
import '../core/net/api.dart' show EstablishmentHit;
import '../core/payload.dart';
import '../domain/conversation_service.dart';
import 'guard.dart';
import 'media_viewer.dart';
import 'scope.dart';
import 'settings_screen.dart';
import 'theme.dart';
import '../core/words.dart';
import '../core/wordlist_fr.dart';

/// Racine du coffre : son propre Navigator, détruit en bloc au verrouillage.
class VaultShell extends StatelessWidget {
  const VaultShell({super.key, required this.controller});
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    return AppScope(
      controller: controller,
      child: VaultGuard(
        controller: controller,
        child: Theme(
          data: vaultTheme(),
          child: Navigator(onGenerateRoute: (_) => MaterialPageRoute(builder: (_) => const HomeScreen())),
        ),
      ),
    );
  }
}

PreferredSizeWidget vaultBar(BuildContext context, String title, {List<Widget> actions = const []}) => AppBar(
      title: Text(title),
      actions: [...actions, QuickExitButton(controller: AppScope.of(context))],
    );

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  Future<bool>? _has;
  bool _showTips = false;
  static const _kTips = 'ui.tips_seen';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final c = AppScope.of(context);
    _has = c.service.hasCase;
    if (!c.decoy) {
      c.store.read(_kTips).then((v) {
        if (mounted && v == null) setState(() => _showTips = true);
      });
    }
  }

  Future<void> _dismissTips() async {
    await AppScope.of(context).store.write(_kTips, '1');
    if (mounted) setState(() => _showTips = false);
  }

  void _go(Widget screen) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen)).then((_) => setState(() {
            _has = AppScope.of(context).service.hasCase;
          }));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: vaultBar(context, 'Espace protégé'),
      body: FutureBuilder<bool>(
        future: _has,
        builder: (context, snap) {
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final has = snap.data!;
          return ListView(padding: const EdgeInsets.all(20), children: [
            const Text('Vous n\'êtes pas seul(e).', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700, color: Tokens.ink)),
            const SizedBox(height: 8),
            const Text('Ce que vous écrivez ici est chiffré sur votre téléphone. Seule la personne référente de votre établissement peut le lire.'),
            const SizedBox(height: 20),
            if (!has) ...[
              _Tile(key: const Key('home-new'), icon: Icons.edit_note_rounded, title: 'Faire un signalement', subtitle: 'Texte, voix, photo ou vidéo. Vous pouvez rester anonyme.', onTap: () => _go(const NewReportScreen())),
              _Tile(key: const Key('home-restore'), icon: Icons.key_rounded, title: 'J\'ai déjà un reçu', subtitle: 'Retrouver un dossier sur ce téléphone.', onTap: () => _go(const RestoreScreen())),
            ] else
              _Tile(key: const Key('home-case'), icon: Icons.forum_rounded, title: 'Mon dossier', subtitle: 'Lire les réponses et écrire.', onTap: () => _go(const ConversationScreen())),
            _Tile(key: const Key('home-help'), icon: Icons.help_outline_rounded, title: 'Que protège cette application ?', subtitle: 'Ce qu\'elle fait, et ce qu\'elle ne fait pas.', onTap: () => _go(const HelpScreen())),
            _Tile(key: const Key('home-settings'), icon: Icons.tune_rounded, title: 'Réglages et effacement', subtitle: 'Code, apparence, effacer les traces.', onTap: () => _go(const SettingsScreen())),
            const SizedBox(height: 4),
            if (_showTips)
              Card(
                key: const Key('tips'),
                color: const Color(0xFFE6F4F1),
                margin: const EdgeInsets.only(bottom: 16),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Text('Trois choses à savoir', style: TextStyle(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 8),
                    const Text('1. Pour quitter tout de suite : touchez ✕ ou appuyez trois fois en haut de l\'écran.'),
                    const SizedBox(height: 4),
                    const Text('2. Pour revenir : tapez votre code, puis « = ».'),
                    const SizedBox(height: 4),
                    const Text('3. Après l\'envoi, notez votre reçu : sans lui, personne ne peut retrouver votre dossier.'),
                    Align(alignment: Alignment.centerRight, child: TextButton(key: const Key('tips-ok'), onPressed: _dismissTips, child: const Text('Compris'))),
                  ]),
                ),
              ),
          ]);
        },
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({super.key, required this.icon, required this.title, required this.subtitle, required this.onTap});
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Card(
        margin: const EdgeInsets.only(bottom: 12),
        child: ListTile(
          contentPadding: const EdgeInsets.all(16),
          leading: Icon(icon, size: 32, color: Tokens.accent),
          title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
          subtitle: Text(subtitle),
          onTap: onTap,
        ),
      );
}

String _kb(int bytes) => bytes < 1024 ? '$bytes o' : bytes < 1048576 ? '${(bytes / 1024).round()} Ko' : '${(bytes / 1048576).toStringAsFixed(1)} Mo';

/// Sélecteur de pièces jointes partagé par le signalement et la conversation.
class AttachmentBar extends StatefulWidget {
  const AttachmentBar({super.key, required this.onAdd});
  final void Function(Attachment) onAdd;
  @override
  State<AttachmentBar> createState() => _AttachmentBarState();
}

class _AttachmentBarState extends State<AttachmentBar> {
  bool _recording = false;
  Timer? _tick;
  int _seconds = 0;

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  Future<void> _run(Future<Attachment?> Function() pick) async {
    try {
      final a = await AppScope.of(context).external(pick);
      if (a != null && a.bytes.length > 25 * 1024 * 1024) throw ArgumentError('Le fichier dépasse 25 Mo.');
      if (a != null) widget.onAdd(a);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(friendlyError(e))));
    }
  }

  Future<void> _toggleRecord() async {
    final media = AppScope.of(context).media;
    if (!_recording) {
      final ok = await AppScope.of(context).external(media.startRecording);
      if (!mounted) return;
      _tick?.cancel();
      setState(() {
        _recording = ok;
        _seconds = 0;
      });
      if (ok) _tick = Timer.periodic(const Duration(seconds: 1), (_) => mounted ? setState(() => _seconds++) : null);
      return;
    }
    _tick?.cancel();
    setState(() => _recording = false);
    await _run(media.stopRecording);
  }

  String get _clock => '${_seconds ~/ 60}:${(_seconds % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final media = AppScope.of(context).media;
    // Grande police du système : deux colonnes au lieu de quatre, tuiles plus basses, pour que rien ne soit tronqué.
    final big = MediaQuery.textScalerOf(context).scale(16) > 21;
    final tiles = <Widget>[
      _AttachTile(key: const Key('att-photo'), icon: Icons.photo_camera_back_rounded, label: 'Photo', hint: 'Ajouter une photo', compact: big, onTap: () => _run(media.pickImage)),
      _AttachTile(key: const Key('att-video'), icon: Icons.videocam_rounded, label: 'Vidéo', hint: 'Ajouter une vidéo', compact: big, onTap: () => _run(media.pickVideo)),
      _AttachTile(key: const Key('att-doc'), icon: Icons.attach_file_rounded, label: 'Document', hint: 'Ajouter un document', compact: big, onTap: () => _run(media.pickDocument)),
      _AttachTile(
        key: const Key('att-voice'),
        icon: _recording ? Icons.stop_rounded : Icons.mic_rounded,
        label: _recording ? 'Arrêter' : 'Voix',
        hint: _recording ? 'Arrêter l\'enregistrement' : 'Enregistrer un message vocal',
        active: _recording,
        compact: big,
        onTap: _toggleRecord,
      ),
    ];
    final cols = big ? 2 : 4;
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (_recording)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Semantics(
            liveRegion: true,
            child: Row(children: [
              const Icon(Icons.fiber_manual_record_rounded, color: Colors.red, size: 14),
              const SizedBox(width: 8),
              Flexible(child: Text('Enregistrement en cours · $_clock', key: const Key('rec-status'), style: const TextStyle(fontWeight: FontWeight.w600))),
            ]),
          ),
        ),
      for (var i = 0; i < tiles.length; i += cols)
        Padding(
          padding: EdgeInsets.only(bottom: i + cols < tiles.length ? 8 : 0),
          child: IntrinsicHeight(
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (var j = i; j < i + cols && j < tiles.length; j++) ...[
                if (j > i) const SizedBox(width: 8),
                Expanded(child: tiles[j]),
              ],
            ]),
          ),
        ),
    ]);
  }
}

/// Grande tuile tactile : icône au-dessus du libellé, au moins 64 px de haut.
class _AttachTile extends StatelessWidget {
  const _AttachTile({super.key, required this.icon, required this.label, required this.hint, required this.onTap, this.active = false, this.compact = false});
  final bool compact;
  final IconData icon;
  final String label;
  final String hint;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final color = active ? Colors.red.shade700 : Tokens.accent;
    return Semantics(
      button: true,
      label: hint,
      excludeSemantics: true,
      child: Material(
        color: active ? Colors.red.shade50 : Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Tokens.radius), side: BorderSide(color: active ? Colors.red.shade200 : const Color(0xFFDDE6E9))),
        child: InkWell(
          borderRadius: BorderRadius.circular(Tokens.radius),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: compact ? 52 : 68),
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: compact ? 6 : 10, horizontal: 6),
              child: compact
                  ? Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Icon(icon, size: 24, color: color),
                      const SizedBox(width: 8),
                      Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: color))),
                    ])
                  : Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Icon(icon, size: 28, color: color),
                      const SizedBox(height: 4),
                      Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: color)),
                    ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// Choix de l'établissement par son nom : recherche après trois lettres (avec une courte pause), liste de
/// résultats à toucher. Le choix est rendu sous la forme « est:identifiant » que le serveur accepte à la
/// place du code ; l'élève peut aussi saisir le code à la place.
class SchoolPicker extends StatefulWidget {
  const SchoolPicker({super.key, required this.onChanged});
  final ValueChanged<String?> onChanged;
  @override
  State<SchoolPicker> createState() => _SchoolPickerState();
}

class _SchoolPickerState extends State<SchoolPicker> {
  final _q = TextEditingController();
  Timer? _debounce;
  List<EstablishmentHit> _hits = const [];
  EstablishmentHit? _chosen;
  bool _searching = false;
  bool _failed = false;
  int _seq = 0;

  @override
  void dispose() {
    _debounce?.cancel();
    _q.dispose();
    super.dispose();
  }

  void _typed(String value) {
    _debounce?.cancel();
    if (value.trim().length < 3) {
      setState(() {
        _hits = const [];
        _failed = false;
        _searching = false;
      });
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 450), () => _search(value.trim()));
  }

  Future<void> _search(String value) async {
    final mine = ++_seq;
    setState(() {
      _searching = true;
      _failed = false;
    });
    try {
      final hits = await AppScope.of(context).service.searchEstablishments(value);
      if (mounted && mine == _seq) setState(() => _hits = hits);
    } catch (_) {
      if (mounted && mine == _seq) {
        setState(() {
          _hits = const [];
          _failed = true;
        });
      }
    } finally {
      if (mounted && mine == _seq) setState(() => _searching = false);
    }
  }

  void _choose(EstablishmentHit hit) {
    setState(() {
      _chosen = hit;
      _hits = const [];
    });
    widget.onChanged(hit.ref);
  }

  void _clear() {
    setState(() {
      _chosen = null;
      _q.clear();
    });
    widget.onChanged(null);
  }

  @override
  Widget build(BuildContext context) {
    final chosen = _chosen;
    if (chosen != null) {
      return Card(
        key: const Key('school-chosen'),
        child: ListTile(
          leading: const Icon(Icons.check_circle_rounded, color: Colors.green),
          title: Text(chosen.name),
          trailing: TextButton(key: const Key('school-clear'), onPressed: _clear, child: const Text('Changer')),
        ),
      );
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      TextField(
        key: const Key('school-search'),
        controller: _q,
        onChanged: _typed,
        textCapitalization: TextCapitalization.none,
        autocorrect: false,
        enableIMEPersonalizedLearning: false,
        enableSuggestions: false,
        decoration: const InputDecoration(labelText: 'Nom de votre établissement', hintText: 'Tapez les premières lettres', prefixIcon: Icon(Icons.search_rounded)),
      ),
      if (_searching) const Padding(padding: EdgeInsets.only(top: 8), child: LinearProgressIndicator()),
      if (_failed) const Padding(padding: EdgeInsets.only(top: 8), child: Text('Recherche impossible pour le moment. Saisissez le code à la place.')),
      if (!_searching && !_failed && _hits.isEmpty && _q.text.trim().length >= 3)
        const Padding(padding: EdgeInsets.only(top: 8), child: Text('Aucun établissement trouvé. Essayez un autre mot du nom, ou saisissez le code.')),
      for (var i = 0; i < _hits.length; i++)
        ListTile(key: Key('school-hit-$i'), dense: true, leading: const Icon(Icons.school_outlined), title: Text(_hits[i].name), onTap: () => _choose(_hits[i])),
    ]);
  }
}

class NewReportScreen extends StatefulWidget {
  const NewReportScreen({super.key});
  @override
  State<NewReportScreen> createState() => _NewReportScreenState();
}

class _NewReportScreenState extends State<NewReportScreen> {
  final _code = TextEditingController();
  final _text = TextEditingController();
  String? _school; // « est:identifiant » si l'établissement a été choisi par son nom
  final List<Attachment> _files = [];
  ReportCheck? _check;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _code.dispose();
    _text.dispose();
    super.dispose();
  }

  Future<void> _verify() async {
    if (_text.text.trim().isEmpty) return setState(() => _error = 'Écrivez au moins quelques mots.');
    if (_school == null && _code.text.trim().isEmpty) return setState(() => _error = 'Choisissez votre établissement ou saisissez son code.');
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final check = await AppScope.of(context).service.prepare(_school ?? _code.text);
      if (mounted) setState(() => _check = check);
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _send() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final receipt = await AppScope.of(context).service.submit(_check!, _text.text, _files);
      if (!mounted) return;
      Navigator.of(context).pushReplacement(MaterialPageRoute<void>(builder: (_) => ReceiptScreen(receipt: receipt)));
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final check = _check;
    return Scaffold(
      appBar: vaultBar(context, 'Signalement'),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        if (check == null) ...[
          const Text('Votre établissement', style: TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          SchoolPicker(onChanged: (v) => setState(() => _school = v)),
          if (_school == null) ...[
            const SizedBox(height: 12),
            const Text('ou, si vous avez le code :'),
            const SizedBox(height: 6),
            TextField(key: const Key('report-code'), controller: _code, textCapitalization: TextCapitalization.none, keyboardType: TextInputType.visiblePassword, autocorrect: false, enableIMEPersonalizedLearning: false, enableSuggestions: false, decoration: const InputDecoration(hintText: 'Quatre mots, affichés dans votre établissement')),
          ],
          if (_school == null) WordsHint(controller: _code, expected: 4),
          const SizedBox(height: 20),
          const Text('Que s\'est-il passé ?', style: TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          TextField(key: const Key('report-text'), controller: _text, minLines: 5, maxLines: 10, maxLength: 4000, autocorrect: false, enableIMEPersonalizedLearning: false, enableSuggestions: false, enableInteractiveSelection: false, decoration: const InputDecoration(hintText: 'Écrivez avec vos mots. Vous pouvez ne pas donner votre nom.')),
          const SizedBox(height: 8),
          AttachmentBar(onAdd: (a) => setState(() => _files.add(a))),
          for (var i = 0; i < _files.length; i++)
            ListTile(
              key: Key('file-$i'),
              dense: true,
              leading: const Icon(Icons.attach_file_rounded),
              title: Text('${_files[i].name ?? _files[i].mime} · ${_kb(_files[i].bytes.length)}'),
              trailing: IconButton(icon: const Icon(Icons.delete_outline_rounded), onPressed: () => setState(() => _files.removeAt(i))),
            ),
        ] else ...[
          const Text('Vérifiez que vous parlez à la bonne personne', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          const Text('Comparez cette empreinte avec celle affichée dans votre établissement. Si elle est différente, n\'envoyez rien.'),
          const SizedBox(height: 16),
          Card(child: Padding(padding: const EdgeInsets.all(20), child: Text(check.fingerprint, key: const Key('fingerprint'), textAlign: TextAlign.center, style: const TextStyle(fontSize: 20, fontFamily: 'monospace', letterSpacing: 1.5)))),
        ],
        if (_error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_error!, key: const Key('error'), style: const TextStyle(color: Colors.red))),
        const SizedBox(height: 20),
        if (_busy) const Center(child: CircularProgressIndicator()) else if (check == null) FilledButton(key: const Key('report-continue'), onPressed: _verify, child: const Text('Continuer')) else ...[
          FilledButton(key: const Key('report-send'), onPressed: _send, child: const Text('Elle correspond : envoyer')),
          const SizedBox(height: 8),
          TextButton(key: const Key('report-send-anyway'), onPressed: _send, child: const Text('Je ne peux pas vérifier maintenant : envoyer')),
          TextButton(onPressed: () => setState(() => _check = null), child: const Text('Retour')),
        ],
      ]),
    );
  }
}

/// Aide à la saisie des mots : montre en direct les mots reconnus (4 premières lettres suffisent).
class WordsHint extends StatelessWidget {
  const WordsHint({super.key, required this.controller, required this.expected, this.legacyOk = false});
  final TextEditingController controller;
  final int expected;
  final bool legacyOk;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: controller,
      builder: (context, value, _) {
        final text = value.text;
        if (text.trim().isEmpty) return const SizedBox.shrink();
        if (legacyJoinCode(text) != null || (legacyOk && RegExp(r'^[A-Za-z2-9\s-]{26,40}$').hasMatch(text.trim()) && text.replaceAll(RegExp(r'[\s-]'), '').length == 26)) {
          return const Padding(padding: EdgeInsets.only(top: 6), child: Text('Ancien format reconnu.', key: Key('words-hint')));
        }
        final tokens = wordTokens(text);
        final spans = <InlineSpan>[];
        var ok = 0;
        for (var i = 0; i < tokens.length; i++) {
          final w = wordIndex(tokens[i]);
          if (i > 0) spans.add(const TextSpan(text: ' · '));
          if (w >= 0) {
            ok++;
            spans.add(TextSpan(text: kWords[w], style: const TextStyle(fontWeight: FontWeight.w600, color: Tokens.accent)));
          } else {
            spans.add(TextSpan(text: tokens[i].length < 4 ? '…' : '?', style: TextStyle(color: tokens[i].length < 4 ? Colors.grey : Colors.red.shade700, fontWeight: FontWeight.w600)));
          }
        }
        final done = ok == expected && tokens.length == expected;
        return Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text.rich(
            TextSpan(children: [...spans, TextSpan(text: done ? '   ✓ ${expected == kReceiptWords ? 'reçu complet' : 'code reconnu'}' : '   ($ok / $expected)', style: TextStyle(color: done ? Tokens.accent : Colors.grey.shade700))]),
            key: const Key('words-hint'),
          ),
        );
      },
    );
  }
}

class ReceiptScreen extends StatelessWidget {
  const ReceiptScreen({super.key, required this.receipt});
  final String receipt;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: vaultBar(context, 'Votre reçu'),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        const Text('Votre signalement est envoyé.', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
        const SizedBox(height: 12),
        const Text('Voici votre reçu. C\'est la seule clé pour retrouver votre dossier, par exemple sur un autre téléphone. '
            'Nous ne connaissons pas votre identité : personne ne peut vous le redonner.'),
        const SizedBox(height: 16),
        Card(child: Padding(padding: const EdgeInsets.all(20), child: Text(receipt, key: const Key('receipt'), style: const TextStyle(fontSize: 19, fontFamily: 'monospace', height: 1.6)))),
        const SizedBox(height: 12),
        const Text('Ce sont 12 mots, dans cet ordre. Notez-les sur papier et cachez-les, ou apprenez-les par cœur. Ne les photographiez pas et ne les envoyez à personne. Majuscules et accents n\'ont pas d\'importance.'),
        const SizedBox(height: 24),
        FilledButton(key: const Key('receipt-done'), onPressed: () => Navigator.of(context).popUntil((r) => r.isFirst), child: const Text('J\'ai noté mon reçu')),
      ]),
    );
  }
}

class RestoreScreen extends StatefulWidget {
  const RestoreScreen({super.key});
  @override
  State<RestoreScreen> createState() => _RestoreScreenState();
}

class _RestoreScreenState extends State<RestoreScreen> {
  final _receipt = TextEditingController();
  final _code = TextEditingController();
  String? _school;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _receipt.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _restore() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await AppScope.of(context).service.restore(_receipt.text, _school ?? _code.text);
      if (mounted) Navigator.of(context).pushReplacement(MaterialPageRoute<void>(builder: (_) => const ConversationScreen()));
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: vaultBar(context, 'Retrouver mon dossier'),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        TextField(key: const Key('restore-receipt'), controller: _receipt, textCapitalization: TextCapitalization.none, keyboardType: TextInputType.multiline, minLines: 3, maxLines: 6, autocorrect: false, enableIMEPersonalizedLearning: false, enableSuggestions: false, decoration: const InputDecoration(labelText: 'Reçu (12 mots)', hintText: 'Tapez vos 12 mots, dans l\'ordre')),
        WordsHint(controller: _receipt, expected: kReceiptWords, legacyOk: true),
        const SizedBox(height: 12),
        SchoolPicker(onChanged: (v) => setState(() => _school = v)),
        if (_school == null) ...[
          const SizedBox(height: 12),
          TextField(key: const Key('restore-code'), controller: _code, textCapitalization: TextCapitalization.none, keyboardType: TextInputType.visiblePassword, autocorrect: false, enableIMEPersonalizedLearning: false, enableSuggestions: false, decoration: const InputDecoration(labelText: 'ou code de l\'établissement (4 mots)')),
          WordsHint(controller: _code, expected: 4),
        ],
        if (_error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_error!, key: const Key('error'), style: const TextStyle(color: Colors.red))),
        const SizedBox(height: 20),
        _busy ? const Center(child: CircularProgressIndicator()) : FilledButton(key: const Key('restore-go'), onPressed: _restore, child: const Text('Retrouver')),
      ]),
    );
  }
}

const _statusLabels = {
  'new': 'Reçu',
  'in_review': 'En cours d\'examen',
  'awaiting_student': 'Une réponse vous attend',
  'resolved': 'Traité',
  'closed': 'Clos',
};

class ConversationScreen extends StatefulWidget {
  const ConversationScreen({super.key});
  @override
  State<ConversationScreen> createState() => _ConversationScreenState();
}

class _ConversationScreenState extends State<ConversationScreen> {
  final _input = TextEditingController();
  Conversation? _conv;
  String? _error;
  bool _sending = false;
  bool _gone = false;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
    _poll = Timer.periodic(const Duration(seconds: 20), (_) => _load(silent: true));
  }

  @override
  void dispose() {
    _poll?.cancel();
    _input.dispose();
    super.dispose();
  }

  Future<void> _load({bool silent = false}) async {
    try {
      final c = await AppScope.of(context).service.refresh();
      if (mounted) {
        setState(() {
          _conv = c;
          _error = null;
        });
      }
    } on CaseGoneException {
      if (mounted) setState(() => _gone = true);
    } catch (e) {
      if (mounted && !silent) setState(() => _error = friendlyError(e));
    }
  }

  Future<void> _do(Future<void> Function() action) async {
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await action();
      await _load();
    } on CaseGoneException {
      if (mounted) setState(() => _gone = true);
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _sendText() async {
    final text = _input.text;
    if (text.trim().isEmpty) return;
    _input.clear();
    await _do(() => AppScope.of(context).service.sendText(text));
  }

  Future<void> _open(FilePayload f) async {
    try {
      final bytes = await AppScope.of(context).service.openFile(f);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(f.isImage ? 'Image' : f.isVideo ? 'Vidéo' : f.isAudio ? 'Message vocal' : (f.name ?? 'Document')),
          content: SizedBox(width: double.maxFinite, child: mediaContent(f, bytes)),
          actions: [TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Fermer'))],
        ),
      );
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Ce fichier n\'a pas pu être vérifié et n\'est pas ouvert.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final conv = _conv;
    return Scaffold(
      appBar: vaultBar(context, 'Mon dossier'),
      body: _gone
          ? const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('Ce dossier n\'existe plus. Vous pouvez effacer les traces dans les réglages.', key: Key('gone'), textAlign: TextAlign.center)))
          : Column(children: [
              if (conv != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                  child: Align(alignment: Alignment.centerLeft, child: Chip(key: const Key('status'), avatar: const Icon(Icons.info_outline_rounded, size: 18), label: Text(_statusLabels[conv.status] ?? conv.status))),
                ),
              Expanded(
                child: conv == null
                    ? const Center(child: CircularProgressIndicator())
                    : ListView(padding: const EdgeInsets.all(16), children: [for (final m in conv.messages) _Bubble(m, onOpen: _open)]),
              ),
              if (_error != null) Padding(padding: const EdgeInsets.all(8), child: Text(_error!, key: const Key('error'), style: const TextStyle(color: Colors.red))),
              if (conv?.status != 'closed')
                SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                    child: Column(children: [
                      Align(alignment: Alignment.centerLeft, child: AttachmentBar(onAdd: (a) => _do(() => AppScope.of(context).service.sendFile(a)))),
                      Row(children: [
                        Expanded(child: TextField(key: const Key('compose'), controller: _input, minLines: 1, maxLines: 4, autocorrect: false, enableIMEPersonalizedLearning: false, enableSuggestions: false, enableInteractiveSelection: false, decoration: const InputDecoration(hintText: 'Votre message'))),
                        const SizedBox(width: 8),
                        IconButton.filled(key: const Key('send'), onPressed: _sending ? null : _sendText, icon: const Icon(Icons.send_rounded)),
                      ]),
                    ]),
                  ),
                ),
            ]),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble(this.m, {required this.onOpen});
  final ChatMessage m;
  final void Function(FilePayload) onOpen;

  @override
  Widget build(BuildContext context) {
    final mine = m.fromStudent;
    final p = m.payload;
    Widget content;
    if (p == null) {
      content = const Text('Message impossible à vérifier. Il n\'est pas affiché.', style: TextStyle(fontStyle: FontStyle.italic));
    } else if (p is TextPayload) {
      content = Text(p.body);
    } else {
      final f = p as FilePayload;
      content = InkWell(
        key: Key('file-msg-${m.seq}'),
        onTap: () => onOpen(f),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(f.isImage ? Icons.image_rounded : f.isVideo ? Icons.videocam_rounded : f.isAudio ? Icons.mic_rounded : Icons.description_rounded),
          const SizedBox(width: 8),
          // Flexible : avec une grande taille de police du système, le texte passe à la ligne au lieu de déborder.
          Flexible(child: Text('${f.name ?? (f.isImage ? 'Image' : f.isVideo ? 'Vidéo' : f.isAudio ? 'Message vocal' : 'Document')} · ${_kb(f.size)}')),
        ]),
      );
    }
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        key: Key('msg-${m.seq}'),
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(12),
        constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.78),
        decoration: BoxDecoration(color: p == null ? Colors.grey.shade300 : mine ? Tokens.accent.withValues(alpha: 0.14) : Colors.white, borderRadius: BorderRadius.circular(Tokens.radius)),
        child: content,
      ),
    );
  }
}

class HelpScreen extends StatelessWidget {
  const HelpScreen({super.key});

  Widget _h(String t) => Padding(padding: const EdgeInsets.only(top: 20, bottom: 6), child: Text(t, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: vaultBar(context, 'Aide'),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        const Text('En termes simples.', style: TextStyle(fontSize: 16)),
        _h('Ce qu\'elle protège'),
        const Text('• Vos messages, vos photos, vos vidéos et vos messages vocaux sont chiffrés sur votre téléphone avant d\'être envoyés. Le serveur ne peut pas les lire.\n'
            '• Seule la personne référente de votre établissement peut les ouvrir.\n'
            '• Vous pouvez ne jamais donner votre nom. Le serveur ne vous connaît pas.\n'
            '• L\'application ressemble à une calculatrice. Il faut votre code pour entrer.\n'
            '• Les captures d\'écran sont bloquées. Aucune notification n\'est envoyée.\n'
            '• Vous pouvez tout effacer de ce téléphone en quelques secondes.'),
        _h('Ce qu\'elle ne protège pas'),
        const Text('• Si quelqu\'un a installé un programme espion sur votre téléphone, il peut tout voir. Dans ce cas, utilisez un autre appareil.\n'
            '• Si quelqu\'un vous force à ouvrir l\'application, il verra son contenu. Le code de contrainte (dans les réglages) ouvre un espace vide à la place.\n'
            '• Quelqu\'un qui regarde la liste des applications peut voir qu\'elle est installée. Son nom est neutre, mais elle est là.\n'
            '• Les photos et les vidéos sont nettoyées de leur lieu, de leur date et du modèle de téléphone avant l\'envoi. Les documents (PDF, Word…) gardent leurs propriétés, par exemple le nom de l\'auteur : vérifiez-les.\n'
            '• Le fait de se connecter à Internet laisse une trace chez votre opérateur, même si le contenu reste illisible.\n'
            '• Si vous perdez votre reçu et ce téléphone, personne ne peut vous redonner l\'accès à votre dossier.'),
        _h('En cas de danger immédiat'),
        const Text('Parlez à un adulte de confiance ou appelez les secours. Cette application ne remplace pas une aide en urgence.'),
        _h('Quitter vite'),
        const Text('Le bouton ✕ en haut, ou trois appuis rapides en haut de l\'écran, ramène tout de suite à la calculatrice.'),
      ]),
    );
  }
}
