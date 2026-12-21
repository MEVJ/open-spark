import 'dart:convert';

/// Something in a reply that the app draws itself, from a code block with the
/// language `chart` or `weather`.
sealed class CardData {
  const CardData();

  /// Null when it isn't complete or makes no sense, so it stays text.
  static CardData? parse(String language, String code) {
    final kind = language.trim().toLowerCase();
    // Models often write chart data as plain JSON.
    if (!const {'chart', 'weather', 'json', 'chartjs'}.contains(kind) ||
        code.length > 60000) {
      return null;
    }
    try {
      final json = jsonDecode(code);
      if (json is! Map) return null;
      return kind == 'weather'
          ? WeatherData._parse(json)
          : ChartData._parse(json);
    } on FormatException {
      return null;
    }
  }
}

double? _number(Object? value) {
  final n = value is num
      ? value.toDouble()
      : value is String
      ? double.tryParse(value.replaceAll(',', ''))
      : null;
  return n != null && n.isFinite ? n : null;
}

String _text(Object? value, [int max = 80]) {
  final text = value == null ? '' : '$value'.trim();
  return text.length > max ? '${text.substring(0, max)}…' : text;
}

class ChartSeries {
  const ChartSeries(this.name, this.values);

  final String name;

  /// One for each label. Null is a gap.
  final List<double?> values;
}

class ChartData extends CardData {
  const ChartData({
    required this.title,
    required this.unit,
    required this.isLine,
    required this.isShare,
    required this.labels,
    required this.series,
  });

  /// More colours than this can't be told apart.
  static const maxSeries = 6;

  final String title;
  final String unit;
  final bool isLine;

  /// Parts of a whole, which a pie would show.
  final bool isShare;
  final List<String> labels;
  final List<ChartSeries> series;

  static ChartData? _parse(Map json) {
    final type = _text(json['type']).toLowerCase();
    const lines = {'line', 'area'};
    const shares = {'pie', 'doughnut', 'donut'};
    const bars = {'bar', 'column', 'horizontalbar'};
    if (![...lines, ...shares, ...bars].contains(type)) return null;

    // Chart.js keeps these one level deeper, under other names.
    final data = json['data'] is Map ? json['data'] as Map : json;
    final rawLabels = data['labels'] ?? data['x'] ?? data['categories'];
    final rawSeries = data['series'] ?? data['datasets'];
    if (rawLabels is! List ||
        rawLabels.isEmpty ||
        rawLabels.length > 1000 ||
        rawSeries is! List) {
      return null;
    }
    final series = <ChartSeries>[];
    for (final item in rawSeries) {
      if (item is! Map) return null;
      final values = item['values'] ?? item['data'];
      if (values is! List || values.length > rawLabels.length) return null;
      final numbers = [
        for (var i = 0; i < rawLabels.length; i++)
          i < values.length ? _number(values[i]) : null,
      ];
      if (numbers.every((v) => v == null)) continue;
      series.add(
        ChartSeries(_text(item['name'] ?? item['label'], 40), numbers),
      );
    }
    if (series.isEmpty || series.length > maxSeries) return null;
    final isShare =
        shares.contains(type) &&
        series.length == 1 &&
        series.single.values.every((v) => v == null || v >= 0);
    return ChartData(
      title: _text(json['title']),
      unit: _text(json['unit'], 12),
      isLine: lines.contains(type) && rawLabels.length > 1,
      isShare: isShare,
      labels: [for (final l in rawLabels) _text(l, 60)],
      series: series,
    );
  }
}

class WeatherDay {
  const WeatherDay(this.date, this.low, this.high, this.condition, this.rain);

  final DateTime? date;
  final double low;
  final double high;
  final String condition;

  /// Chance in percent.
  final double? rain;
}

class WeatherData extends CardData {
  const WeatherData({
    required this.place,
    required this.unit,
    required this.temperature,
    required this.condition,
    required this.days,
    this.feelsLike,
    this.humidity,
    this.wind,
    this.time = '',
  });

  final String place;
  final String unit;
  final double temperature;
  final String condition;
  final double? feelsLike;
  final double? humidity;
  final String? wind;
  final String time;
  final List<WeatherDay> days;

  static WeatherData? _parse(Map json) {
    final now = json['now'];
    if (now is! Map) return null;
    final temperature = _number(now['temperature']);
    if (temperature == null) return null;
    final days = json['days'];
    return WeatherData(
      place: _text(json['place']),
      unit: _text(json['unit'] ?? '°C', 4),
      temperature: temperature,
      condition: _text(now['condition'], 40),
      feelsLike: _number(now['feels_like']),
      humidity: _number(now['humidity']),
      wind: now['wind'] == null ? null : _text(now['wind'], 20),
      time: _text(now['time'], 30),
      days: [
        if (days is List)
          for (final d in days.take(10))
            if (d is Map)
              if ((_number(d['low']), _number(d['high'])) case (
                final low?,
                final high?,
              ))
                WeatherDay(
                  DateTime.tryParse(_text(d['date'])),
                  low,
                  high,
                  _text(d['condition'], 40),
                  _number(d['rain']),
                ),
      ],
    );
  }
}

/// Keeps the web pages behind an answer in their own box.
const sourcesHint =
    'The app shows the web pages from tool results in a box under your answer. '
    'So start with the result, and never write a list of sources, links or '
    'searches. Name a source in a sentence only where it matters.';

/// Tells the model what the app can draw, so that this works with the results
/// of any tool and needs nothing special from a tool server.
const cardHint =
    'This app draws charts and the weather from fenced code blocks that hold '
    'only JSON. Write the lines with the backticks exactly like this:\n'
    '```chart\n{"type":"line" or "bar" or "pie","title":"...","unit":"...",'
    '"labels":["..."],"series":[{"name":"...","values":[1,2]}]}\n```\n'
    '```weather\n{"place":"...","unit":"°C","now":{"time":"2026-01-31T14:00",'
    '"temperature":1,"feels_like":1,"condition":"light rain","humidity":1,'
    '"wind":"1 km/h"},"days":[{"date":"2026-01-31","low":1,"high":1,'
    '"condition":"clear","rain":1}]}\n```\n'
    'Use a chart when numbers are easier to understand that way, with at most '
    '${ChartData.maxSeries} series in the same unit. Use weather when asked '
    'about the weather of a place; "rain" is the chance in percent. Only use '
    'numbers from this chat or from tool results, and leave out what you '
    "don't know. Don't mention these blocks or repeat all their numbers.";

final _bareCard = RegExp(
  r'^[ \t]*(?!```)[`*_]*(?:(chart|weather)[`*_]*[ \t]*:?[`*_]*\s*(?=\{)'
  r'|(?=\{\s*"type"\s*:\s*"(?:line|bar|pie)"))'
  // In the middle of a line, only what can hardly be anything else.
  r'|\bchart[`*_]*[ \t]*:[`*_]*\s*(?=\{\s*"type"\s*:)',
  multiLine: true,
  caseSensitive: false,
);

/// Puts charts and the weather into code blocks where a model forgot to, so
/// that they are drawn and not shown as JSON.
String fenceCards(String markdown) {
  if (!markdown.contains('{')) return markdown;
  final out = StringBuffer();
  var done = 0;
  for (final match in _bareCard.allMatches(markdown)) {
    if (match.start < done) continue;
    final fences = RegExp(
      r'^[ \t]*(?:```|~~~)',
      multiLine: true,
    ).allMatches(markdown.substring(0, match.start));
    if (fences.length.isOdd) continue;
    final kind = match[1]?.toLowerCase() ?? 'chart';
    final end = _endOfObject(markdown, match.end);
    final json = markdown.substring(match.end, end);
    // While it is still being written, the end is missing.
    if (end != null && CardData.parse(kind, json) == null) continue;
    out.write(markdown.substring(done, match.start));
    out.write('\n```$kind\n$json');
    if (end == null) return out.toString();
    out.write('\n```\n');
    done = end + RegExp('^[`*_]*').matchAsPrefix(markdown.substring(end))!.end;
  }
  out.write(markdown.substring(done));
  return out.toString();
}

/// Where the JSON object that begins at [start] ends, or null if it doesn't.
int? _endOfObject(String text, int start) {
  var depth = 0;
  var inString = false;
  for (var i = start; i < text.length; i++) {
    switch (text[i]) {
      case r'\' when inString:
        i++;
      case '"':
        inString = !inString;
      case '{' when !inString:
        depth++;
      case '}' when !inString:
        if (--depth == 0) return i + 1;
    }
  }
  return null;
}

/// Rounds for reading: 1,234.5 or 12.3M.
String formatNumber(double value, {bool compact = false}) {
  final size = value.abs();
  if (compact && size >= 10000) {
    const units = [(1e12, 'T'), (1e9, 'B'), (1e6, 'M'), (1e3, 'K')];
    for (final (limit, letter) in units) {
      if (size >= limit) {
        return '${_trim((value / limit).toStringAsFixed(1))}$letter';
      }
    }
  }
  if (size >= 1e15) return value.toStringAsExponential(2);
  final digits = size >= 1000
      ? 0
      : size >= 100
      ? 1
      : size >= 1
      ? 2
      : 4;
  final parts = _trim(value.toStringAsFixed(digits)).split('.');
  final whole = parts.first.replaceAllMapped(
    RegExp(r'(\d)(?=(\d{3})+$)'),
    (m) => '${m[1]},',
  );
  return parts.length > 1 ? '$whole.${parts[1]}' : whole;
}

String _trim(String number) =>
    number.contains('.') ? number.replaceFirst(RegExp(r'\.?0+$'), '') : number;

/// Round steps for an axis that covers [low] to [high].
List<double> axisTicks(double low, double high, {int count = 4}) {
  if (low == high) {
    final pad = low == 0 ? 1.0 : low.abs() * 0.1;
    low -= pad;
    high += pad;
  }
  final rough = (high - low) / count;
  var power = 1.0;
  while (power * 10 <= rough) {
    power *= 10;
  }
  while (power > rough) {
    power /= 10;
  }
  final times = rough / power;
  final step =
      power *
      (times <= 1
          ? 1
          : times <= 2
          ? 2
          : times <= 5
          ? 5
          : 10);
  final first = (low / step).floor();
  final last = (high / step).ceil();
  return [for (var i = first; i <= last; i++) i * step];
}
