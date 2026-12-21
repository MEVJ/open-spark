import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../data/cards.dart';

/// Flat colours that start with the app's own. In this order, neighbours can
/// also be told apart with colour blindness, on the cards' background.
List<Color> seriesColors(Brightness brightness) =>
    brightness == Brightness.light
    ? const [
        Color(0xFF01907E),
        Color(0xFFD46A34),
        Color(0xFF3463A6),
        Color(0xFFBB8A1B),
        Color(0xFF954886),
        Color(0xFF57914A),
      ]
    : const [
        Color(0xFF38B2A2),
        Color(0xFFCA653C),
        Color(0xFF5181C7),
        Color(0xFFBE9436),
        Color(0xFFAA5995),
        Color(0xFF5C9B56),
      ];

/// Lines or grouped columns on one axis. Touch or point at it to choose a value.
class Plot extends StatelessWidget {
  const Plot({
    super.key,
    required this.data,
    required this.palette,
    required this.selected,
    required this.onSelect,
  });

  static const _height = 210.0;

  final ChartData data;
  final List<Color> palette;
  final int? selected;
  final ValueChanged<int?> onSelect;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final values = [
      for (final s in data.series) ...s.values.whereType<double>(),
    ];
    var low = values.reduce(math.min);
    var high = values.reduce(math.max);
    if (!data.isLine) {
      // Columns only compare fairly from zero.
      low = math.min(low, 0);
      high = math.max(high, 0);
    }
    final ticks = axisTicks(low, high);
    final style = theme.textTheme.bodySmall!.copyWith(fontSize: 11);
    final scaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3);

    TextPainter write(String text) => TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: 90);

    final tickLabels = [
      for (final t in ticks) write(formatNumber(t, compact: true)),
    ];
    final left = tickLabels.map((t) => t.width).reduce(math.max) + 8;

    return LayoutBuilder(
      builder: (context, space) {
        final area = Rect.fromLTRB(left, 8, space.maxWidth - 8, _height - 22);
        final slot = area.width / (data.labels.length - (data.isLine ? 1 : 0));
        void select(Offset at) {
          final place = (at.dx - area.left) / slot;
          final i = data.isLine ? place.round() : place.floor();
          onSelect(i.clamp(0, data.labels.length - 1));
        }

        return MouseRegion(
          onHover: (e) => select(e.localPosition),
          onExit: (_) => onSelect(null),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (d) => select(d.localPosition),
            onHorizontalDragUpdate: (d) => select(d.localPosition),
            child: CustomPaint(
              size: Size(space.maxWidth, _height),
              painter: _PlotPainter(
                data: data,
                palette: palette,
                selected: selected,
                ticks: ticks,
                tickLabels: tickLabels,
                area: area,
                slot: slot,
                write: write,
                grid: colors.outlineVariant,
                axis: colors.outline,
                background: colors.surfaceContainerLow,
              ),
            ),
          ),
        );
      },
    );
  }
}

class _PlotPainter extends CustomPainter {
  _PlotPainter({
    required this.data,
    required this.palette,
    required this.selected,
    required this.ticks,
    required this.tickLabels,
    required this.area,
    required this.slot,
    required this.write,
    required this.grid,
    required this.axis,
    required this.background,
  });

  final ChartData data;
  final List<Color> palette;
  final int? selected;
  final List<double> ticks;
  final List<TextPainter> tickLabels;
  final Rect area;
  final double slot;
  final TextPainter Function(String) write;
  final Color grid;
  final Color axis;
  final Color background;

  double _x(int i) => area.left + slot * (data.isLine ? i : i + 0.5);

  double _y(double value) =>
      area.bottom -
      (value - ticks.first) / (ticks.last - ticks.first) * area.height;

  @override
  void paint(Canvas canvas, Size size) {
    final hair = Paint()
      ..color = grid
      ..strokeWidth = 1;
    final strong = Paint()
      ..color = axis
      ..strokeWidth = 1;
    for (final (i, tick) in ticks.indexed) {
      final y = _y(tick);
      canvas.drawLine(Offset(area.left, y), Offset(area.right, y), hair);
      final label = tickLabels[i];
      label.paint(
        canvas,
        Offset(area.left - 8 - label.width, y - label.height / 2),
      );
    }
    _drawLabels(canvas, size);
    if (data.isLine) {
      if (selected case final i?) {
        canvas.drawLine(
          Offset(_x(i), area.top),
          Offset(_x(i), area.bottom),
          strong,
        );
      }
      _drawLines(canvas);
    } else {
      _drawColumns(canvas);
      final zero = _y(0);
      canvas.drawLine(
        Offset(area.left, zero),
        Offset(area.right, zero),
        strong,
      );
    }
  }

  /// As many as fit. Lines always show where they end.
  void _drawLabels(Canvas canvas, Size size) {
    final y = area.bottom + 6;
    var count = data.labels.length;
    var end = size.width;
    if (data.isLine) {
      final last = write(data.labels.last);
      end -= last.width;
      last.paint(canvas, Offset(end, y));
      end -= 10;
      count--;
    }
    var free = 0.0;
    for (var i = 0; i < count; i++) {
      // Hundreds of labels that won't fit needn't be measured.
      if (_x(i) < free) continue;
      final text = write(data.labels[i]);
      final start = math.max(0.0, _x(i) - text.width / 2);
      if (start < free || start + text.width > end) continue;
      text.paint(canvas, Offset(start, y));
      free = start + text.width + 12;
    }
  }

  void _drawLines(Canvas canvas) {
    for (final (s, series) in data.series.indexed) {
      final path = Path();
      var isDrawing = false;
      final values = series.values;
      for (final (i, value) in values.indexed) {
        if (value == null) {
          isDrawing = false;
        } else if (isDrawing) {
          path.lineTo(_x(i), _y(value));
        } else {
          path.moveTo(_x(i), _y(value));
          // A line needs two points, so one between gaps gets a dot.
          if (i + 1 == values.length || values[i + 1] == null) {
            canvas.drawCircle(
              Offset(_x(i), _y(value)),
              4,
              Paint()..color = palette[s],
            );
          }
          isDrawing = true;
        }
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = palette[s]
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    }
    final marked = selected ?? data.labels.length - 1;
    for (final (s, series) in data.series.indexed) {
      if (series.values[marked] case final value?) {
        final at = Offset(_x(marked), _y(value));
        canvas
          ..drawCircle(at, 6, Paint()..color = background)
          ..drawCircle(at, 4, Paint()..color = palette[s]);
      }
    }
  }

  void _drawColumns(Canvas canvas) {
    final count = data.series.length;
    final gap = slot > 12.0 * count ? 2.0 : 0.0;
    final width = (slot * 0.72 / count - gap).clamp(1.0, 24.0);
    final zero = _y(0);
    if (selected case final i?) {
      canvas.drawRect(
        Rect.fromLTWH(_x(i) - slot / 2, area.top, slot, area.height),
        Paint()..color = grid.withValues(alpha: 0.5),
      );
    }
    for (final (s, series) in data.series.indexed) {
      final paint = Paint()..color = palette[s];
      for (final (i, value) in series.values.indexed) {
        if (value == null || value == 0) continue;
        final left = _x(i) + (s - count / 2) * (width + gap) + gap / 2;
        final y = _y(value);
        final round = Radius.circular(
          math.min(4, math.min(width / 2, (y - zero).abs())),
        );
        final isUp = value > 0;
        canvas.drawRRect(
          RRect.fromLTRBAndCorners(
            left,
            math.min(y, zero),
            left + width,
            math.max(y, zero),
            topLeft: isUp ? round : Radius.zero,
            topRight: isUp ? round : Radius.zero,
            bottomLeft: isUp ? Radius.zero : round,
            bottomRight: isUp ? Radius.zero : round,
          ),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_PlotPainter old) =>
      old.selected != selected ||
      old.data != data ||
      old.palette != palette ||
      old.area != area;
}

/// A rounded part of a rounded track. [from] and [to] lie between 0 and 1.
class RangePainter extends CustomPainter {
  const RangePainter({
    required this.from,
    required this.to,
    required this.track,
    required this.fill,
  });

  final double from;
  final double to;
  final Color track;
  final Color fill;

  @override
  void paint(Canvas canvas, Size size) {
    final height = size.height;
    void bar(double start, double end, Color color) => canvas.drawRRect(
      RRect.fromLTRBR(start, 0, end, height, Radius.circular(height / 2)),
      Paint()..color = color,
    );
    bar(0, size.width, track);
    final start = math.max(
      0.0,
      math.min(from * size.width, size.width - height),
    );
    bar(start, math.max(start + height, to * size.width), fill);
  }

  @override
  bool shouldRepaint(RangePainter old) =>
      old.from != from || old.to != to || old.track != track;
}
