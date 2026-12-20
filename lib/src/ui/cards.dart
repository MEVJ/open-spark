import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../data/cards.dart';
import 'plot.dart';

/// Draws [data] on the device. Nothing is loaded.
class DataCard extends StatelessWidget {
  const DataCard(this.data, {super.key});

  final CardData data;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.symmetric(vertical: 8),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: switch (data) {
        final ChartData chart => _ChartCard(chart),
        final WeatherData weather => _WeatherCard(weather),
      },
    );
  }
}

class _ChartCard extends StatefulWidget {
  const _ChartCard(this.data);

  final ChartData data;

  @override
  State<_ChartCard> createState() => _ChartCardState();
}

class _ChartCardState extends State<_ChartCard> {
  bool _asTable = false;
  int? _selected;

  String _value(double? value) {
    if (value == null) return 'no value';
    final text = formatNumber(value);
    final unit = widget.data.unit;
    return unit.isEmpty
        ? text
        : unit == '%'
        ? '$text%'
        : '$text $unit';
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final theme = Theme.of(context);
    final palette = seriesColors(theme.brightness);
    final isPlain =
        !data.isLine &&
        data.series.length == 1 &&
        data.labels.length <= 12 &&
        data.series.single.values.every((v) => v == null || v >= 0);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                data.title.isEmpty ? 'Chart' : data.title,
                style: theme.textTheme.titleSmall,
              ),
            ),
            IconButton(
              tooltip: _asTable ? 'Show chart' : 'Show numbers',
              visualDensity: VisualDensity.compact,
              icon: Icon(
                _asTable ? Icons.insights_rounded : Icons.table_rows_outlined,
                size: 18,
                color: theme.colorScheme.onSurfaceVariant,
              ),
              onPressed: () => setState(() => _asTable = !_asTable),
            ),
          ],
        ),
        if (_asTable)
          _table(theme)
        else if (isPlain)
          _Bars(data: data, color: palette.first, format: _value)
        else ...[
          _legend(theme, palette),
          Semantics(
            label: 'Chart. Use Show numbers to read the values.',
            child: Plot(
              data: data,
              palette: palette,
              selected: _selected,
              onSelect: (i) {
                if (i != _selected) setState(() => _selected = i);
              },
            ),
          ),
        ],
      ],
    );
  }

  /// Names the colours, and reads out the chosen point. A line starts with its
  /// latest one.
  Widget _legend(ThemeData theme, List<Color> palette) {
    final data = widget.data;
    final quiet = theme.textTheme.bodySmall;
    final index = _selected ?? (data.isLine ? data.labels.length - 1 : null);
    final hasNames = data.series.length > 1;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Wrap(
        spacing: 14,
        runSpacing: 4,
        children: [
          if (index != null)
            Text(data.labels[index], style: quiet)
          else if (data.unit.isNotEmpty)
            Text('In ${data.unit}', style: quiet),
          for (final (i, s) in data.series.indexed)
            if (hasNames || index != null)
              Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 6,
                children: [
                  if (hasNames)
                    Container(
                      width: 10,
                      height: data.isLine ? 3 : 10,
                      decoration: BoxDecoration(
                        color: palette[i],
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  Flexible(
                    child: Text(
                      [
                        if (hasNames) s.name,
                        if (index != null) _value(s.values[index]),
                      ].join(' '),
                      style: quiet?.copyWith(
                        color: theme.colorScheme.onSurface,
                      ),
                    ),
                  ),
                ],
              ),
        ],
      ),
    );
  }

  Widget _table(ThemeData theme) {
    final data = widget.data;
    final quiet = theme.textTheme.bodySmall;
    final ink = quiet?.copyWith(
      color: theme.colorScheme.onSurface,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    Widget cell(String text, TextStyle? style, {bool right = true}) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      child: Text(
        text,
        textAlign: right ? TextAlign.right : TextAlign.left,
        style: style,
      ),
    );
    return ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 280),
      child: SingleChildScrollView(
        primary: false,
        child: SingleChildScrollView(
          primary: false,
          scrollDirection: Axis.horizontal,
          child: Table(
            defaultColumnWidth: const IntrinsicColumnWidth(),
            border: TableBorder(
              horizontalInside: BorderSide(
                color: theme.colorScheme.outlineVariant,
              ),
            ),
            children: [
              TableRow(
                children: [
                  cell('', quiet),
                  for (final s in data.series)
                    cell(
                      s.name.isEmpty ? data.unit : s.name,
                      theme.textTheme.labelMedium,
                    ),
                ],
              ),
              for (final (i, label) in data.labels.indexed)
                TableRow(
                  children: [
                    cell(label, quiet, right: false),
                    for (final s in data.series) cell(_value(s.values[i]), ink),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One row for each label, which leaves room for long names.
class _Bars extends StatelessWidget {
  const _Bars({required this.data, required this.color, required this.format});

  final ChartData data;
  final Color color;
  final String Function(double?) format;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final values = data.series.single.values;
    final total = values.fold<double>(0, (sum, v) => sum + (v ?? 0));
    final longest = values.fold<double>(0, (m, v) => math.max(m, v ?? 0));

    String label(double? value) {
      // One number for each bar: its share, if that is the point.
      if (data.isShare && total > 0 && value != null) {
        return '${formatNumber((value / total * 1000).round() / 10)}%';
      }
      return format(value);
    }

    return Column(
      spacing: 10,
      children: [
        for (final (i, name) in data.labels.indexed)
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 4,
            children: [
              Row(
                spacing: 12,
                children: [
                  Expanded(child: Text(name, style: theme.textTheme.bodySmall)),
                  Text(
                    label(values[i]),
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: theme.colorScheme.onSurface,
                    ),
                  ),
                ],
              ),
              FractionallySizedBox(
                widthFactor: longest == 0 ? 0 : (values[i] ?? 0) / longest,
                child: Container(
                  height: 10,
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: const BorderRadius.horizontal(
                      right: Radius.circular(4),
                    ),
                  ),
                ),
              ),
            ],
          ),
      ],
    );
  }
}

class _WeatherCard extends StatelessWidget {
  const _WeatherCard(this.data);

  final WeatherData data;

  static (IconData, Color) _look(String condition, Brightness brightness) {
    final text = condition.toLowerCase();
    final isDark = brightness == Brightness.dark;
    final sun = Color(isDark ? 0xFFD28E05 : 0xFFB87A00);
    final water = Color(isDark ? 0xFF338CED : 0xFF257DE0);
    final cloud = Color(isDark ? 0xFFA1ABAE : 0xFF6B7579);
    for (final (words, look) in [
      (const ['thunder', 'storm'], (Icons.thunderstorm_outlined, water)),
      (const ['snow', 'sleet', 'ice'], (Icons.ac_unit_rounded, water)),
      (const ['rain', 'drizzle', 'shower'], (Icons.water_drop_outlined, water)),
      (const ['fog', 'mist', 'haze'], (Icons.foggy, cloud)),
      (
        const ['partly', 'mostly clear', 'mainly clear'],
        (Icons.wb_cloudy_outlined, sun),
      ),
      (const ['cloud', 'overcast'], (Icons.cloud_outlined, cloud)),
      (const ['clear', 'sun'], (Icons.wb_sunny_outlined, sun)),
    ]) {
      if (words.any(text.contains)) return look;
    }
    return (Icons.thermostat_rounded, cloud);
  }

  String _day(int i) {
    const names = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    final date = data.days[i].date;
    if (date == null) return 'Day ${i + 1}';
    final now = DateTime.tryParse(data.time);
    final isToday =
        now != null && now.month == date.month && now.day == date.day;
    return isToday ? 'Today' : names[date.weekday - 1];
  }

  static String _degrees(double value) => '${value.round()}°';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final text = theme.textTheme;
    final (icon, color) = _look(data.condition, theme.brightness);
    final condition = data.condition;
    final details = [
      if (data.feelsLike case final v?) 'Feels like ${_degrees(v)}',
      if (data.humidity case final v?) 'Humidity ${v.round()}%',
      if (data.wind case final v?) 'Wind $v',
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (data.place.isNotEmpty) Text(data.place, style: text.titleSmall),
        const SizedBox(height: 8),
        Row(
          spacing: 14,
          children: [
            Icon(icon, size: 42, color: color),
            Text(
              '${data.temperature.round()}${data.unit}',
              style: text.headlineMedium?.copyWith(fontSize: 34),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (condition.isNotEmpty)
                    Text(
                      condition[0].toUpperCase() + condition.substring(1),
                      style: text.titleSmall,
                    ),
                  if (details.isNotEmpty)
                    Text(details.join(' · '), style: text.bodySmall),
                ],
              ),
            ),
          ],
        ),
        if (data.days.isNotEmpty) const SizedBox(height: 8),
        for (final (i, _) in data.days.indexed) ...[
          const Divider(height: 1),
          _dayRow(context, i),
        ],
      ],
    );
  }

  Widget _dayRow(BuildContext context, int i) {
    final theme = Theme.of(context);
    final quiet = theme.textTheme.bodySmall;
    final strong = quiet?.copyWith(color: theme.colorScheme.onSurface);
    final day = data.days[i];
    final low = data.days.map((d) => d.low).reduce(math.min);
    final high = data.days.map((d) => d.high).reduce(math.max);
    final span = high > low ? high - low : 1.0;
    final (icon, color) = _look(day.condition, theme.brightness);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Semantics(
        label:
            '${_day(i)}: ${day.condition}, ${_degrees(day.low)} to '
            '${_degrees(day.high)}',
        excludeSemantics: true,
        child: Row(
          children: [
            SizedBox(width: 52, child: Text(_day(i), style: strong)),
            Icon(icon, size: 19, color: color),
            SizedBox(
              width: 46,
              child: Text(
                day.rain == null ? '' : '${day.rain!.round()}%',
                textAlign: TextAlign.center,
                style: quiet,
              ),
            ),
            SizedBox(
              width: 34,
              child: Text(
                _degrees(day.low),
                textAlign: TextAlign.right,
                style: quiet,
              ),
            ),
            // Where this day lies between the coldest and the warmest.
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: CustomPaint(
                  size: const Size(double.infinity, 6),
                  painter: RangePainter(
                    from: (day.low - low) / span,
                    to: (day.high - low) / span,
                    track: theme.colorScheme.surfaceContainerHigh,
                    fill: seriesColors(theme.brightness)[1],
                  ),
                ),
              ),
            ),
            SizedBox(width: 34, child: Text(_degrees(day.high), style: strong)),
          ],
        ),
      ),
    );
  }
}
