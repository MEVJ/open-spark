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
      for (final m in RegExp(r'```(\w+)\n(.*)\n```').allMatches(cardHint))
        m[1]!: m[2]!,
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

  test('finds charts that a model wrote without a code block', () {
    const json =
        '{"type":"bar","title":"Prices","unit":"SGD","labels":["A {new}","B"],'
        '"series":[{"name":"Price","values":[438,498]}]}';
    const fenced = 'Before\n\n\n```chart\n$json\n```\n\n\nAfter';
    for (final text in ['chart: $json', '**chart:** $json', '`chart: $json`']) {
      expect(fenceCards('Before\n\n$text\n\nAfter'), fenced, reason: text);
    }
    expect(fenceCards('Before\n\n$json\n\nAfter'), fenced);
    expect(fenceCards('chart:\n$json'), contains('```chart\n{'));
    expect(
      fenceCards('Here is a chart: $json'),
      contains('Here is a \n```chart'),
    );
    // Still being written.
    expect(fenceCards('chart: {"type":"ba'), '\n```chart\n{"type":"ba');
  });

  test('leaves other text and code blocks alone', () {
    for (final text in [
      'The chart: it shows {two} things.',
      'chart: {"a": 1}',
      '```json\n{"type":"bar","labels":["A"],"series":[{"values":[1]}]}\n```',
      '```chart\n{"type":"bar"}\n```',
      'A\n\n```chart\n{"type":"bar","labels":["A"],"series":[{"values":[1]}]}'
          '\n```\n\n```chart\n{"type":"pie","labels":["A","B"],'
          '"series":[{"values":[1,2]}]}\n```\n\nB',
      '  ```weather\n  {"place":"X","now":{"temperature":1}}\n  ```',
      '```chart\n{"type":"ba',
    ]) {
      expect(fenceCards(text), text);
    }
  });

  test('mends what models get wrong in a chart', () {
    const start = '{"type":"bar","title":"Cheapest plan","labels":["A","B"],';
    for (final code in [
      '$start"series":[{"name":"Price","values":[0,29]}]}',
      '$start"series":[{"name":"Price","values":[0,29]}}',
      '$start"series":[{"name":"Price","values":[0,29]',
      '$start"series":[{"name":"Price","values":[0,29]}]}]}',
      '$start"series":[{"name":"Price","values":[0,29,],},],}',
      '$start"series":[{"name":"Price","values":["\$0","\$29/mo"]}]}',
      '$start"series":[{"name":"Price","values":[\$0,\$29]}]}',
      '$start"series":[{"name":"Price","values":[0, // free\n29]}]}',
      '$start"series":[0,29]}',
      '$start"values":[0,29]}',
      '{"type":"stacked_bar","data":[{"label":"A","value":0},{"label":"B","value":29}]}',
    ]) {
      final card = CardData.parse('chart', code);
      expect(card, isA<ChartData>(), reason: code);
      final chart = card! as ChartData;
      expect(chart.labels, ['A', 'B'], reason: code);
      expect(chart.series.single.values, [0, 29], reason: code);
    }
  });

  test('reads series without the word "values"', () {
    const start =
        '{"type":"bar","title":"Quality vs value rating (out of 5)",'
        '"unit":"score /5","labels":["Twelve Data","Finnhub","Massive"],';
    for (final code in [
      // As a real model wrote it.
      '$start"series":[{"name":"Quality & reliability":[4.5,3.5,4.5]},'
          '{"name":"Value for money":[4.5,4,3]}]}',
      '$start"series":[{"Quality & reliability":[4.5,3.5,4.5]},'
          '{"Value for money":[4.5,4,3]}]}',
      '$start"series":{"Quality & reliability":[4.5,3.5,4.5],'
          '"Value for money":[4.5,4,3]}}',
    ]) {
      final chart = CardData.parseAll('chart', code).single as ChartData;
      expect(
        [for (final s in chart.series) s.name],
        ['Quality & reliability', 'Value for money'],
        reason: code,
      );
      expect(chart.series.first.values, [4.5, 3.5, 4.5]);
      expect(chart.series.last.values, [4.5, 4, 3]);
    }
  });

  test('shows numbers that have no label', () {
    final chart =
        CardData.parse(
              'chart',
              '{"type":"bar","labels":["a"],"series":[{"values":[1,2]}]}',
            )!
            as ChartData;
    expect(chart.labels, ['a', '']);
  });

  test('turns a series for each thing around', () {
    final chart =
        CardData.parse(
              'chart',
              '{"type":"bar","labels":["Price"],"series":['
                  '${[for (var i = 0; i < 8; i++) '{"name":"P$i","values":[$i]}'].join(',')}]}',
            )!
            as ChartData;
    expect(chart.labels, hasLength(8));
    expect(chart.series.single.name, 'Price');
    expect(chart.series.single.values.last, 7);
  });

  test('reads several charts in one block', () {
    const one = '{"type":"bar","labels":["A"],"series":[{"values":[1]}]}';
    expect(CardData.parseAll('chart', '$one\n$one'), hasLength(2));
    expect(CardData.parseAll('chart', '[$one, $one]'), hasLength(2));
    expect(CardData.parseAll('chart', '$one\nwhat'), hasLength(1));
    expect(CardData.parseAll('chart', 'what'), isEmpty);
  });

  test('reads numbers with units', () {
    ChartData chart(String values) =>
        CardData.parse(
              'chart',
              '{"type":"bar","labels":["a","b","c","d"],"series":[{"values":[$values]}]}',
            )!
            as ChartData;
    expect(
      chart(r'"US$1,299.50","1.2M","-5%","unknown"').series.single.values,
      [1299.5, 1.2e6, -5, null],
    );
    expect(chart('"€8","8 credits","19.99–99","~7"').series.single.values, [
      8,
      8,
      19.99,
      7,
    ]);
  });
}
