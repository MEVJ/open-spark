import 'package:open_spark/src/tools/calculator.dart';
import 'package:open_spark/src/tools/tools.dart';
import 'package:test/test.dart';

void main() {
  test('calculates', () {
    expect(calculate('2 + 3 * 4'), 14);
    expect(calculate('(2+3)*sqrt(16)'), 20);
    expect(calculate('-2^2'), -4);
    expect(calculate('2**3**2'), 512);
    expect(calculate('2^-1'), 0.5);
    expect(calculate('10 % 4 - -1'), 3);
    expect(calculate('1.5e3'), 1500);
  });

  test('rejects bad input', () {
    for (final bad in ['', '2+', '(1', '1/0', 'foo(1)', '2 2 +', '(' * 5000]) {
      expect(() => calculate(bad), throwsFormatException, reason: bad);
    }
  });

  test('tool failures become text for the model', () {
    expect(runTool('calculator', '{"expression":"6*7"}'), '42');
    expect(runTool('calculator', 'not json'), startsWith('Error'));
    expect(runTool('calculator', '{}'), startsWith('Error'));
    expect(runTool('nope', '{}'), startsWith('Error'));
    expect(runTool('current_time', ''), contains('UTC'));
  });
}
