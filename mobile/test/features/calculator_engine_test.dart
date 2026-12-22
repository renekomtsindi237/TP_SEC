import 'package:flutter_test/flutter_test.dart';
import 'package:sentinelle/features/calculator_engine.dart';

String calc(String keys) {
  final e = CalculatorEngine();
  for (final k in keys.split('')) {
    e.press(k);
  }
  return e.evaluate();
}

void main() {
  test('opérations de base et priorités', () {
    expect(calc('2+3×4'), '14');
    expect(calc('10÷4'), '2.5');
    expect(calc('7-10'), '-3');
    expect(calc('1.5+1.5'), '3');
    expect(calc('0.1+0.2'), '0.3');
    expect(calc('50%'), '0.5');
    expect(calc('200×10%'), '20');
  });

  test('erreurs', () {
    expect(calc('5÷0'), 'Erreur');
    expect(calc('5+'), 'Erreur');
  });

  test('saisie : opérateurs remplacés, nombres négatifs, un seul point', () {
    expect(calc('5+×3'), '15');
    expect(calc('-5+8'), '3');
    expect(calc('1.2.3'), '1.23');
  });

  test('un nombre isolé est renvoyé tel quel (un code mal saisi reste un nombre)', () {
    expect(calc('4721'), '4721');
  });

  test('enchaînement après un résultat et effacement', () {
    final e = CalculatorEngine();
    for (final k in '2+2'.split('')) {
      e.press(k);
    }
    e.evaluate();
    e.press('+');
    e.press('1');
    expect(e.evaluate(), '5');
    e.press('C');
    expect(e.display, '0');
    expect(e.expression, '');
  });

  test('retour arrière et changement de signe', () {
    final e = CalculatorEngine();
    for (final k in '123'.split('')) {
      e.press(k);
    }
    e.press('⌫');
    expect(e.expression, '12');
    e.press('±');
    expect(e.expression, '-12');
    e.press('±');
    expect(e.expression, '12');
  });

  test('longueur bornée', () {
    final e = CalculatorEngine();
    for (var i = 0; i < 100; i++) {
      e.press('9');
    }
    expect(e.expression.length, 40);
  });
}
