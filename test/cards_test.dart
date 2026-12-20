import 'package:open_spark/src/data/cards.dart';
import 'package:test/test.dart';

void main() {
  test('reads charts in the app format and as Chart.js data', () {
    final line =
        CardData.parse(
              'chart',
              '{"type":"line","title":"T","unit":"USD","labels":["a","b","c"],'
                  '"series":[{"name":"S","values":[1,null,"1,200.5"]}]}',
            )!
            as ChartData;
    expect(line.isLine, isTrue);
    expect(line.series.single.values, [1, null, 1200.5]);
    final pie =
        CardData.parse(
              'json',
              '{"type":"pie","data":{"labels":["a","b"],'
                  '"datasets":[{"label":"L","data":[3]}]}}',
            )!
            as ChartData;
    expect(pie.isShare, isTrue);
    expect(pie.series.single.values, [3, null]);
  });

  test('leaves everything else as text', () {
    for (final code in [
      '{"type":"line","labels":["a"],', // Not finished.
      '{"type":"object","properties":{}}',
      '{"type":"bar","labels":[],"series":[]}',
      '{"type":"bar","labels":["a"],"series":[{"values":["x"]}]}',
      '{"type":"bar","labels":["a"],"series":[{"values":[1,2]}]}',
      '{"type":"bar","labels":["a"],"series":['
          '${List.filled(7, '{"values":[1]}').join(',')}]}',
      '[1]',
    ]) {
      expect(CardData.parse('chart', code), isNull, reason: code);
    }
    expect(CardData.parse('dart', '{"type":"bar"}'), isNull);
  });

  test('reads the weather, also when parts are missing', () {
    final weather =
        CardData.parse(
              'weather',
              '{"place":"Singapore","now":{"temperature":26.4},"days":['
                  '{"date":"2026-12-20","low":24,"high":29,"rain":80},'
                  '{"low":1}]}',
            )!
            as WeatherData;
    expect(weather.temperature, 26.4);
    expect(weather.unit, '°C');
    expect(weather.days.single.rain, 80);
    expect(CardData.parse('weather', '{"place":"Singapore"}'), isNull);
  });

  test('tells the model forms that the app can read', () {
    final forms = {
      for (final line in cardHint.split('\n'))
        if (line.indexOf(': {') case final i when i > 0)
          line.substring(0, i): line.substring(i + 2),
    };
    final chart = forms['chart']!
        .replaceFirst(' or "bar" or "pie"', '')
        .replaceFirst('["..."]', '["a","b"]');
    expect(CardData.parse('chart', chart), isA<ChartData>());
    expect(CardData.parse('weather', forms['weather']!), isA<WeatherData>());
  });

  test('formats numbers for reading', () {
    expect(formatNumber(1234567), '1,234,567');
    expect(formatNumber(1234567, compact: true), '1.2M');
    expect(formatNumber(-20000, compact: true), '-20K');
    expect(formatNumber(141.22), '141.2');
    expect(formatNumber(6.74), '6.74');
    expect(formatNumber(0), '0');
    expect(formatNumber(100), '100');
    expect(formatNumber(0.0290), '0.029');
  });

  test('picks round axis steps that cover the data', () {
    expect(axisTicks(0, 100), [0, 50, 100]);
    expect(axisTicks(118, 243), [100, 150, 200, 250]);
    expect(axisTicks(5, 5).first, lessThan(5));
    for (final (low, high) in [(-3.0, 7.0), (0.001, 0.004), (0.0, 9e12)]) {
      final ticks = axisTicks(low, high);
      expect(ticks.first, lessThanOrEqualTo(low));
      expect(ticks.last, greaterThanOrEqualTo(high));
      expect(ticks.length, inInclusiveRange(2, 7));
    }
  });
}
