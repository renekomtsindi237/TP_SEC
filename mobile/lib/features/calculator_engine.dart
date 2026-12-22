// Moteur de la calculatrice : fonctionnelle, car une fausse calculatrice éveillerait les soupçons.
// Pas d'eval : analyseur descendant récursif (nombres, + - × ÷, %, parenthèses non gérées).

class CalculatorEngine {
  String _expr = '';
  String _display = '0';
  bool _justEvaluated = false;

  /// Saisie brute (chiffres et opérateurs) : sert à reconnaître le code secret.
  String get expression => _expr;
  String get display => _display;

  void clear() {
    _expr = '';
    _display = '0';
    _justEvaluated = false;
  }

  static const _ops = {'+', '-', '×', '÷'};

  void press(String key) {
    if (key == 'C') return clear();
    if (key == '⌫') {
      if (_justEvaluated) return clear();
      if (_expr.isNotEmpty) _expr = _expr.substring(0, _expr.length - 1);
      return _show();
    }
    if (key == '=') return;
    if (key == '±') return _negate();
    final isOp = _ops.contains(key);
    if (_justEvaluated) {
      if (!isOp) _expr = '';
      _justEvaluated = false;
    }
    if (isOp) {
      if (_expr.isEmpty) {
        if (key == '-') _expr = '-';
        return _show();
      }
      if (_ops.contains(_expr[_expr.length - 1])) {
        _expr = _expr.substring(0, _expr.length - 1);
      }
    }
    if (key == '.' && _currentNumber().contains('.')) return;
    if (_expr.length >= 40) return;
    _expr += key;
    _show();
  }

  String _currentNumber() {
    final m = RegExp(r'[-0-9.]*$').firstMatch(_expr);
    return m?.group(0) ?? '';
  }

  void _negate() {
    final m = RegExp(r'(-?[0-9.]*%?)$').firstMatch(_expr);
    final tail = m?.group(0) ?? '';
    if (tail.isEmpty) return;
    final head = _expr.substring(0, _expr.length - tail.length);
    final flipped = tail.startsWith('-') ? tail.substring(1) : '-$tail';
    _expr = head + flipped;
    _show();
  }

  void _show() {
    _display = _expr.isEmpty ? '0' : _expr;
  }

  /// Évalue et affiche. Renvoie le résultat affiché.
  String evaluate() {
    if (_expr.isEmpty) return _display;
    final value = _Parser(_expr).parse();
    _display = value == null ? 'Erreur' : _format(value);
    _expr = value == null ? '' : _display;
    _justEvaluated = true;
    return _display;
  }

  static String _format(double v) {
    if (v.isNaN || v.isInfinite) return 'Erreur';
    if (v == v.roundToDouble() && v.abs() < 1e15) return v.round().toString();
    var s = v.toStringAsPrecision(10);
    if (s.contains('e')) return v.toStringAsExponential(5);
    if (s.contains('.')) s = s.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
    return s;
  }
}

class _Parser {
  _Parser(this.s);
  final String s;
  int i = 0;

  double? parse() {
    try {
      final v = _expr();
      return i == s.length ? v : null;
    } on FormatException {
      return null;
    }
  }

  double _expr() {
    var v = _term();
    while (i < s.length && (s[i] == '+' || s[i] == '-')) {
      final op = s[i++];
      final r = _term();
      v = op == '+' ? v + r : v - r;
    }
    return v;
  }

  double _term() {
    var v = _unary();
    while (i < s.length && (s[i] == '×' || s[i] == '÷')) {
      final op = s[i++];
      final r = _unary();
      if (op == '÷' && r == 0) throw const FormatException('div0');
      v = op == '×' ? v * r : v / r;
    }
    return v;
  }

  double _unary() {
    if (i < s.length && s[i] == '-') {
      i++;
      return -_unary();
    }
    return _number();
  }

  double _number() {
    final m = RegExp(r'[0-9]*\.?[0-9]+|[0-9]+\.').matchAsPrefix(s, i);
    if (m == null) throw const FormatException('nombre');
    i = m.end;
    var v = double.parse(m.group(0)!.endsWith('.') ? '${m.group(0)}0' : m.group(0)!);
    while (i < s.length && s[i] == '%') {
      i++;
      v /= 100;
    }
    return v;
  }
}
