import 'package:flutter/material.dart';

import '../domain/access_control.dart';

class SetupScreen extends StatefulWidget {
  const SetupScreen({super.key, required this.onDone});
  final Future<void> Function(String code) onDone;

  @override
  State<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends State<SetupScreen> {
  final _code = TextEditingController();
  final _confirm = TextEditingController();
  String? _error;
  bool _busy = false;

  Future<void> _save() async {
    if (!AccessControl.validCode(_code.text)) {
      return setState(() => _error = 'Le code doit contenir de 4 à 8 chiffres.');
    }
    if (_code.text != _confirm.text) return setState(() => _error = 'Les deux codes ne correspondent pas.');
    setState(() {
      _busy = true;
      _error = null;
    });
    await widget.onDone(_code.text);
  }

  @override
  void dispose() {
    _code.dispose();
    _confirm.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Configuration')),
      body: ListView(padding: const EdgeInsets.all(24), children: [
        const Text('Choisissez un code secret de 4 à 8 chiffres.',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        const Text('Pour ouvrir l\'espace protégé, vous taperez ce code sur la calculatrice, puis « = ». '
            'Tout autre calcul reste un simple calcul. Ne choisissez pas une date que votre entourage connaît.'),
        const SizedBox(height: 24),
        TextField(
          key: const Key('setup-code'),
          controller: _code,
          obscureText: true,
          keyboardType: TextInputType.number,
          enableSuggestions: false,
          autocorrect: false, enableIMEPersonalizedLearning: false,
          enableInteractiveSelection: false,
          maxLength: 8,
          decoration: const InputDecoration(labelText: 'Code secret'),
        ),
        const SizedBox(height: 8),
        TextField(
          key: const Key('setup-confirm'),
          controller: _confirm,
          obscureText: true,
          keyboardType: TextInputType.number,
          enableSuggestions: false,
          autocorrect: false, enableIMEPersonalizedLearning: false,
          enableInteractiveSelection: false,
          maxLength: 8,
          decoration: const InputDecoration(labelText: 'Confirmer le code'),
        ),
        if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, style: const TextStyle(color: Colors.red))),
        const SizedBox(height: 16),
        FilledButton(key: const Key('setup-save'), onPressed: _busy ? null : _save, child: const Text('Enregistrer')),
      ]),
    );
  }
}
