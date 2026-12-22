import 'package:flutter/material.dart';

import '../features/calculator_engine.dart';
import 'theme.dart';

/// Écran d'accueil : une calculatrice qui fonctionne. Aucun élément ne mentionne le coffre.
class CalculatorScreen extends StatefulWidget {
  const CalculatorScreen({super.key, required this.onEquals});

  /// Appelé avec la saisie brute avant tout calcul. Renvoie true si le coffre s'est ouvert.
  final Future<bool> Function(String expression) onEquals;

  @override
  State<CalculatorScreen> createState() => _CalculatorScreenState();
}

class _CalculatorScreenState extends State<CalculatorScreen> {
  final _engine = CalculatorEngine();

  static const _rows = [
    ['C', '±', '%', '÷'],
    ['7', '8', '9', '×'],
    ['4', '5', '6', '-'],
    ['1', '2', '3', '+'],
    ['0', '.', '⌫', '='],
  ];

  Future<void> _tap(String key) async {
    if (key == '=') {
      final opened = await widget.onEquals(_engine.expression);
      if (!mounted) return;
      if (opened) {
        _engine.clear(); // ne laisse aucune trace du code à l'écran
        return;
      }
      setState(_engine.evaluate);
      return;
    }
    setState(() => _engine.press(key));
  }

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: calculatorTheme(),
      child: Scaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(children: [
              Expanded(
                child: Container(
                  alignment: Alignment.bottomRight,
                  padding: const EdgeInsets.symmetric(vertical: 24),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(_engine.display,
                        key: const Key('display'), style: const TextStyle(fontSize: 64, fontWeight: FontWeight.w300)),
                  ),
                ),
              ),
              for (final row in _rows)
                Expanded(
                  flex: 0,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Row(children: [
                      for (final k in row)
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            child: _Key(label: k, onTap: () => _tap(k)),
                          ),
                        ),
                    ]),
                  ),
                ),
            ]),
          ),
        ),
      ),
    );
  }
}

class _Key extends StatelessWidget {
  const _Key({required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isOp = '÷×-+='.contains(label);
    return SizedBox(
      height: 72,
      child: FilledButton(
        key: Key('key-$label'),
        style: FilledButton.styleFrom(
          backgroundColor: isOp ? Tokens.calcOp : Tokens.calcKey,
          foregroundColor: Colors.white,
          shape: const StadiumBorder(),
        ),
        onPressed: onTap,
        child: label == '⌫' ? const Icon(Icons.backspace_outlined, size: 28) : Text(label, style: const TextStyle(fontSize: 28)),
      ),
    );
  }
}
