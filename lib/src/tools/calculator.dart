import 'dart:math' as math;

/// Evaluates arithmetic such as `(2 + 3) * sqrt(16) ^ 2`.
/// Throws [FormatException] on anything else.
double calculate(String expression) => _Parser(expression).parse();

class _Parser {
  _Parser(String text) : _s = text.replaceAll(RegExp(r'\s'), '').toLowerCase();

  static final _number = RegExp(r'(\d+\.?\d*|\.\d+)(e[+-]?\d+)?');
  static final _word = RegExp(r'[a-z]+');
  static const _constants = {'pi': math.pi, 'e': math.e};
  static final _functions = <String, double Function(double)>{
    'sqrt': math.sqrt,
    'abs': (x) => x.abs(),
    'ln': math.log,
    'log': (x) => math.log(x) / math.ln10,
    'sin': math.sin,
    'cos': math.cos,
    'tan': math.tan,
    'round': (x) => x.roundToDouble(),
    'floor': (x) => x.floorToDouble(),
    'ceil': (x) => x.ceilToDouble(),
  };

  final String _s;
  int _i = 0;
  int _depth = 0;

  double parse() {
    final value = _sum();
    if (_i < _s.length) throw FormatException('Unexpected "${_s[_i]}"');
    if (!value.isFinite) throw const FormatException('No finite result');
    return value;
  }

  bool _take(String token) {
    if (!_s.startsWith(token, _i)) return false;
    _i += token.length;
    return true;
  }

  double _sum() {
    // Model-written input: refuse nesting that could overflow the stack.
    if (++_depth > 100) throw const FormatException('Too deeply nested');
    var value = _product();
    while (true) {
      if (_take('+')) {
        value += _product();
      } else if (_take('-')) {
        value -= _product();
      } else {
        _depth--;
        return value;
      }
    }
  }

  double _product() {
    var value = _unary();
    while (true) {
      // A lone * only: ** is a power, handled in _power.
      if (_take('*')) {
        value *= _unary();
      } else if (_take('/')) {
        value /= _unary();
      } else if (_take('%')) {
        value %= _unary();
      } else {
        return value;
      }
    }
  }

  double _unary() {
    var sign = 1.0;
    while (true) {
      if (_take('-')) {
        sign = -sign;
      } else if (!_take('+')) {
        return sign * _power();
      }
    }
  }

  double _power() {
    final base = _atom();
    if (!_take('**') && !_take('^')) return base;
    if (++_depth > 100) throw const FormatException('Too deeply nested');
    final value = math.pow(base, _unary()).toDouble();
    _depth--;
    return value;
  }

  double _atom() {
    if (_take('(')) {
      final value = _sum();
      if (!_take(')')) throw const FormatException('Missing ")"');
      return value;
    }
    final number = _number.matchAsPrefix(_s, _i);
    if (number != null) {
      _i = number.end;
      return double.parse(number[0]!);
    }
    final word = _word.matchAsPrefix(_s, _i);
    if (word != null) {
      _i = word.end;
      final name = word[0]!;
      if (_constants[name] case final value?) return value;
      final function = _functions[name];
      if (function != null && _take('(')) {
        final value = _sum();
        if (!_take(')')) throw const FormatException('Missing ")"');
        return function(value);
      }
      throw FormatException('Unknown name "$name"');
    }
    throw const FormatException('Expected a number');
  }
}
