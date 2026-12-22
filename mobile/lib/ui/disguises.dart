// Fausses applications fonctionnelles : Notes et Météo. Chacune ouvre le coffre quand le code secret est
// validé dans son champ de recherche (même logique que « = » sur la calculatrice). Un mauvais code n'est
// qu'une recherche sans résultat : aucun message ne signale l'existence d'un coffre.
import 'package:flutter/material.dart';

typedef TryUnlock = Future<bool> Function(String expression);

// ---------------------------------------------------------------- Notes

class NotesFront extends StatefulWidget {
  const NotesFront({super.key, required this.onUnlock});
  final TryUnlock onUnlock;
  @override
  State<NotesFront> createState() => _NotesFrontState();
}

class _NotesFrontState extends State<NotesFront> {
  final _search = TextEditingController();
  final List<(String, String)> _notes = [
    ('Courses', 'Lait, œufs, pain complet, pommes, riz, huile.'),
    ('Maths — chapitre 4', 'Dérivées : (u·v)\' = u\'v + uv\'. Exercices 12 à 18 page 94.'),
    ('Idées d\'exposé', 'Énergies renouvelables, histoire du Cameroun, sport et santé.'),
    ('Anniversaire de Léa', 'Samedi 16 h. Gâteau au chocolat, penser à la carte.'),
    ('Programme sport', 'Lun : course 30 min · Mer : pompes · Ven : vélo.'),
  ];
  String _query = '';

  Future<void> _submit(String v) async {
    final opened = await widget.onUnlock(v.trim());
    if (!mounted) return;
    if (opened) {
      _search.clear();
      setState(() => _query = '');
    } else {
      setState(() => _query = v.trim().toLowerCase());
    }
  }

  void _add() async {
    final title = TextEditingController(), body = TextEditingController();
    final saved = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Nouvelle note'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: title, decoration: const InputDecoration(hintText: 'Titre')),
          TextField(controller: body, maxLines: 4, decoration: const InputDecoration(hintText: 'Texte')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Annuler')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Enregistrer')),
        ],
      ),
    );
    if (saved == true && title.text.trim().isNotEmpty) setState(() => _notes.insert(0, (title.text.trim(), body.text.trim())));
  }

  @override
  Widget build(BuildContext context) {
    final shown = _notes.where((n) => _query.isEmpty || n.$1.toLowerCase().contains(_query) || n.$2.toLowerCase().contains(_query)).toList();
    return Theme(
      data: ThemeData(useMaterial3: true, colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFFF2B01E)), scaffoldBackgroundColor: const Color(0xFFFFFBF0)),
      child: Scaffold(
        appBar: AppBar(title: const Text('Notes', style: TextStyle(fontFamily: 'Roboto', fontWeight: FontWeight.w700)), backgroundColor: const Color(0xFFFFFBF0), surfaceTintColor: Colors.transparent),
        floatingActionButton: FloatingActionButton(key: const Key('notes-add'), onPressed: _add, child: const Icon(Icons.edit_outlined)),
        body: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: TextField(
              key: const Key('front-search'),
              controller: _search,
              autocorrect: false,
              enableSuggestions: false,
              enableIMEPersonalizedLearning: false,
              textInputAction: TextInputAction.search,
              onSubmitted: _submit,
              onChanged: (v) => setState(() => _query = v.trim().toLowerCase()),
              decoration: InputDecoration(
                hintText: 'Rechercher',
                prefixIcon: const Icon(Icons.search),
                filled: true,
                fillColor: const Color(0xFFF3ECD6),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(28), borderSide: BorderSide.none),
              ),
            ),
          ),
          Expanded(
            child: shown.isEmpty
                ? const Center(child: Text('Aucune note', style: TextStyle(color: Colors.black45)))
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 90),
                    itemCount: shown.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (_, i) => Card(
                      elevation: 0,
                      color: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: const BorderSide(color: Color(0xFFEFE6C8))),
                      child: ListTile(title: Text(shown[i].$1, style: const TextStyle(fontWeight: FontWeight.w600)), subtitle: Text(shown[i].$2, maxLines: 2, overflow: TextOverflow.ellipsis)),
                    ),
                  ),
          ),
        ]),
      ),
    );
  }
}

// ---------------------------------------------------------------- Météo

class WeatherFront extends StatefulWidget {
  const WeatherFront({super.key, required this.onUnlock});
  final TryUnlock onUnlock;
  @override
  State<WeatherFront> createState() => _WeatherFrontState();
}

class _WeatherFrontState extends State<WeatherFront> {
  final _search = TextEditingController();
  String _city = 'Yaoundé';

  static const _icons = [Icons.wb_sunny_rounded, Icons.cloud_rounded, Icons.water_drop_rounded, Icons.wb_cloudy_rounded, Icons.thunderstorm_rounded];
  static const _days = ['Lun', 'Mar', 'Mer', 'Jeu', 'Ven'];
  static const _labels = ['Ensoleillé', 'Nuageux', 'Averses', 'Éclaircies', 'Orageux'];

  int get _seed => _city.toLowerCase().codeUnits.fold(7, (a, b) => (a * 31 + b) % 9973);

  Future<void> _submit(String v) async {
    final opened = await widget.onUnlock(v.trim());
    if (!mounted) return;
    if (opened) {
      _search.clear();
    } else if (v.trim().isNotEmpty && !RegExp(r'^\d+$').hasMatch(v.trim())) {
      setState(() => _city = v.trim()[0].toUpperCase() + v.trim().substring(1));
    }
  }

  @override
  Widget build(BuildContext context) {
    final temp = 21 + _seed % 10, kind = _seed % 5;
    return Theme(
      data: ThemeData(useMaterial3: true, brightness: Brightness.dark, colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF3B82F6), brightness: Brightness.dark)),
      child: Scaffold(
        body: Container(
          decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF1E5BD8), Color(0xFF0B1B3F)])),
          child: SafeArea(
            child: ListView(padding: const EdgeInsets.all(20), children: [
              TextField(
                key: const Key('front-search'),
                controller: _search,
                autocorrect: false,
                enableSuggestions: false,
                enableIMEPersonalizedLearning: false,
                textInputAction: TextInputAction.search,
                onSubmitted: _submit,
                decoration: InputDecoration(
                  hintText: 'Rechercher une ville',
                  prefixIcon: const Icon(Icons.search),
                  filled: true,
                  fillColor: Colors.white12,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(28), borderSide: BorderSide.none),
                ),
              ),
              const SizedBox(height: 36),
              Center(child: Text(_city, style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w600))),
              Center(child: Text('$temp°', style: const TextStyle(fontSize: 96, fontWeight: FontWeight.w200))),
              Center(child: Text(_labels[kind], style: const TextStyle(fontSize: 18, color: Colors.white70))),
              const SizedBox(height: 30),
              Container(
                padding: const EdgeInsets.symmetric(vertical: 8),
                decoration: BoxDecoration(color: Colors.white10, borderRadius: BorderRadius.circular(22)),
                child: Column(children: [
                  for (var i = 0; i < 5; i++)
                    ListTile(
                      dense: true,
                      leading: Text(_days[i], style: const TextStyle(fontSize: 16)),
                      title: Align(alignment: Alignment.centerLeft, child: Icon(_icons[(_seed + i * 3) % 5], color: Colors.amber.shade200)),
                      trailing: Text('${temp - 3 + (_seed + i * 5) % 6}° / ${temp - 9 + (_seed + i) % 3}°'),
                    ),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
