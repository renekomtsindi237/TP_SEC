import 'package:flutter/material.dart';

import '../domain/access_control.dart';
import '../platform/platform_bridge.dart';
import 'scope.dart';
import 'vault_screens.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  Disguise _disguise = Disguise.calculator;
  int _wipeAfter = AccessControl.defaultWipeAfter;
  bool _hasDuress = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final c = AppScope.of(context);
    _disguise = c.disguise;
    c.access.wipeAfter.then((v) => mounted ? setState(() => _wipeAfter = v) : null);
    c.access.hasDuressCode.then((v) => mounted ? setState(() => _hasDuress = v) : null);
  }

  Future<String?> _askCode(String title, {String? hint}) {
    final ctl = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: TextField(key: const Key('dialog-code'), controller: ctl, obscureText: true, keyboardType: TextInputType.number, maxLength: 8, autocorrect: false, enableIMEPersonalizedLearning: false, enableSuggestions: false, enableInteractiveSelection: false, decoration: InputDecoration(hintText: hint ?? '4 à 8 chiffres')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Annuler')),
          FilledButton(key: const Key('dialog-ok'), onPressed: () => Navigator.pop(dialogContext, ctl.text), child: const Text('Enregistrer')),
        ],
      ),
    );
  }

  void _snack(String m) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _changeCode() async {
    final code = await _askCode('Nouveau code secret');
    if (code == null || !mounted) return;
    try {
      await AppScope.of(context).access.setCode(code);
      _snack('Code modifié.');
    } catch (e) {
      _snack(friendlyError(e));
    }
  }

  Future<void> _setDuress() async {
    final access = AppScope.of(context).access;
    if (_hasDuress) {
      await access.setDuressCode(null);
      setState(() => _hasDuress = false);
      return _snack('Code de contrainte supprimé.');
    }
    final code = await _askCode('Code de contrainte', hint: 'Différent du code secret');
    if (code == null || !mounted) return;
    try {
      await access.setDuressCode(code);
      setState(() => _hasDuress = true);
      _snack('Ce code ouvre un espace vide.');
    } catch (e) {
      _snack(friendlyError(e));
    }
  }

  Future<void> _showReceipt() async {
    final r = await AppScope.of(context).service.receiptDisplay();
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Votre reçu'),
        content: Text(r ?? 'Aucun dossier sur ce téléphone.', key: const Key('receipt-shown'), style: const TextStyle(fontFamily: 'monospace', fontSize: 18)),
        actions: [TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Fermer'))],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = AppScope.of(context);
    return Scaffold(
      appBar: vaultBar(context, 'Réglages'),
      body: ListView(children: [
        ListTile(key: const Key('set-receipt'), leading: const Icon(Icons.key_rounded), title: const Text('Revoir mon reçu'), onTap: _showReceipt),
        ListTile(key: const Key('set-code'), leading: const Icon(Icons.pin_rounded), title: const Text('Changer le code secret'), onTap: _changeCode),
        ListTile(key: const Key('set-duress'), leading: const Icon(Icons.shield_moon_rounded), title: Text(_hasDuress ? 'Supprimer le code de contrainte' : 'Définir un code de contrainte'), subtitle: const Text('Ouvre un espace vide si on vous force à ouvrir l\'application.'), onTap: _setDuress),
        ListTile(
          leading: const Icon(Icons.timer_outlined),
          title: const Text('Effacement après des essais ratés'),
          subtitle: Text('$_wipeAfter essais de code erronés effacent tout.'),
          trailing: DropdownButton<int>(
            key: const Key('set-wipe'),
            value: const [5, 10, 15, 20].contains(_wipeAfter) ? _wipeAfter : 10,
            items: [for (final n in [5, 10, 15, 20]) DropdownMenuItem(value: n, child: Text("$n"))],
            onChanged: (n) async {
              if (n == null) return;
              await c.access.setWipeAfter(n);
              setState(() => _wipeAfter = n);
            },
          ),
        ),
        const Padding(padding: EdgeInsets.fromLTRB(16, 16, 16, 4), child: Text('Apparence dans la liste des applications', style: TextStyle(fontWeight: FontWeight.w600))),
        RadioGroup<Disguise>(
          groupValue: _disguise,
          onChanged: (d) async {
            if (d == null) return;
            await c.setDisguise(d);
            setState(() => _disguise = d);
          },
          child: Column(children: [
            for (final d in Disguise.values)
              RadioListTile<Disguise>(key: Key('disguise-${d.name}'), value: d, title: Text(const {Disguise.calculator: 'Calculatrice', Disguise.notes: 'Notes', Disguise.weather: 'Météo'}[d]!)),
          ]),
        ),
        const Divider(),
        ListTile(
          key: const Key('set-erase'),
          leading: const Icon(Icons.delete_forever_rounded, color: Colors.red),
          title: const Text('Effacer toutes les traces', style: TextStyle(color: Colors.red)),
          onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const EraseScreen())),
        ),
      ]),
    );
  }
}

class EraseScreen extends StatefulWidget {
  const EraseScreen({super.key});
  @override
  State<EraseScreen> createState() => _EraseScreenState();
}

class _EraseScreenState extends State<EraseScreen> {
  bool _removeRemote = false;
  bool _busy = false;

  Future<void> _erase() async {
    setState(() => _busy = true);
    final c = AppScope.of(context);
    await c.eraseEverything(removeRemote: _removeRemote);
    await c.bridge.requestUninstall();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: vaultBar(context, 'Effacer les traces'),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        const Text('Cela supprime de ce téléphone votre reçu, vos clés et vos réglages. Sans eux, plus rien ne peut être lu, même si une copie existe sur le serveur. C\'est définitif.'),
        const SizedBox(height: 16),
        SwitchListTile(
          key: const Key('erase-remote'),
          contentPadding: EdgeInsets.zero,
          title: const Text('Retirer aussi mon dossier du serveur'),
          subtitle: const Text('Le référent ne pourra plus le lire. Sans cette option, il reste disponible pour lui.'),
          value: _removeRemote,
          onChanged: (v) => setState(() => _removeRemote = v),
        ),
        const SizedBox(height: 16),
        const Text('Maintenez le bouton appuyé pour confirmer.'),
        const SizedBox(height: 8),
        _busy
            ? const Center(child: CircularProgressIndicator())
            : GestureDetector(
                onLongPress: _erase,
                child: FilledButton(
                  key: const Key('erase-hold'),
                  style: FilledButton.styleFrom(backgroundColor: Colors.red),
                  onPressed: () => ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Maintenez appuyé pour effacer.'))),
                  child: const Text('Effacer maintenant'),
                ),
              ),
      ]),
    );
  }
}
