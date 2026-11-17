import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

class SignalChart extends StatelessWidget {
  const SignalChart({
    super.key,
    required this.series,
    required this.xUnit,
    required this.label,
    this.dark = false,
    this.independentScales = false,
    this.height = 240,
    this.onTimeFraction,
    this.cursorFraction,
  });

  final List<({Color color, List<Offset> points})> series;
  final String xUnit;
  final String label;
  final bool dark;
  final bool independentScales;
  final double height;
  final ValueChanged<double>? onTimeFraction;
  final double? cursorFraction;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final chart = Semantics(
      image: true,
      label: label,
      child: SizedBox(
        width: double.infinity,
        height: height,
        child: CustomPaint(
          painter: _SignalPainter(
            series,
            xUnit,
            dark ? const Color(0xFF5B5B5B) : colors.outlineVariant,
            dark ? Colors.white : colors.onSurfaceVariant,
            independentScales,
            cursorFraction,
          ),
        ),
      ),
    );
    final callback = onTimeFraction;
    if (callback == null || series.isEmpty) return chart;
    return LayoutBuilder(
      builder: (context, size) {
        final axes = independentScales ? series.length : 1;
        final plot = _plotBounds(Size(size.maxWidth, size.maxHeight), axes);
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (event) {
            if (plot.contains(event.localPosition)) {
              callback((event.localPosition.dx - plot.left) / plot.width);
            }
          },
          child: chart,
        );
      },
    );
  }
}

Rect _plotBounds(Size size, int axes) => Rect.fromLTRB(
  math.min(60.0 * axes, size.width * 0.42),
  12,
  size.width - 32,
  size.height - 30,
);

class _SignalPainter extends CustomPainter {
  _SignalPainter(
    this.series,
    this.xUnit,
    this.gridColor,
    this.labelColor,
    this.independentScales,
    this.cursorFraction,
  );

  final List<({Color color, List<Offset> points})> series;
  final String xUnit;
  final Color gridColor;
  final Color labelColor;
  final bool independentScales;
  final double? cursorFraction;

  @override
  void paint(Canvas canvas, Size size) {
    final active = series.where((item) => item.points.isNotEmpty).toList();
    if (active.isEmpty) return;
    final axes = independentScales ? active.length : 1;
    final axisWidth = math.min(60.0, size.width * 0.42 / axes);
    final plot = _plotBounds(size, axes);
    if (plot.width <= 0 || plot.height <= 0) return;

    var left = double.infinity;
    var right = double.negativeInfinity;
    var commonMin = double.infinity;
    var commonMax = double.negativeInfinity;
    final local = <(double, double)>[];
    for (final item in active) {
      left = math.min(left, item.points.first.dx);
      right = math.max(right, item.points.last.dx);
      var min = double.infinity;
      var max = double.negativeInfinity;
      for (final point in item.points) {
        min = math.min(min, point.dy);
        max = math.max(max, point.dy);
      }
      commonMin = math.min(commonMin, min);
      commonMax = math.max(commonMax, max);
      local.add(_extent(min, max));
    }
    if (left == right) right = left + 1;
    final limits = independentScales ? local : [_extent(commonMin, commonMax)];
    if (!(right - left).isFinite ||
        limits.any((e) => !(e.$2 - e.$1).isFinite)) {
      return;
    }

    final grid = Paint()..color = gridColor;
    for (var i = 0; i <= 5; i++) {
      final fraction = i / 5;
      final y = plot.bottom - fraction * plot.height;
      canvas.drawLine(Offset(plot.left, y), Offset(plot.right, y), grid);
      for (final (index, (min, max)) in limits.indexed) {
        _text(
          canvas,
          (min + (max - min) * fraction).toStringAsPrecision(3),
          Offset((index + 1) * axisWidth - 3, y - 7),
          rightAligned: true,
          color: independentScales ? active[index].color : labelColor,
        );
      }
      final x = plot.left + fraction * plot.width;
      canvas.drawLine(Offset(x, plot.top), Offset(x, plot.bottom), grid);
      _text(
        canvas,
        '${(left + (right - left) * fraction).toStringAsPrecision(3)} $xUnit',
        Offset(x, plot.bottom + 7),
        centered: true,
      );
    }

    canvas.save();
    canvas.clipRect(plot.inflate(1));
    for (final (seriesIndex, item) in active.indexed) {
      final (min, max) = limits[independentScales ? seriesIndex : 0];
      Offset project(Offset point) => Offset(
        plot.left + (point.dx - left) / (right - left) * plot.width,
        plot.bottom - (point.dy - min) / (max - min) * plot.height,
      );
      final path = Path();
      var started = false;
      void add(Offset point) {
        if (started) {
          path.lineTo(point.dx, point.dy);
        } else {
          path.moveTo(point.dx, point.dy);
          started = true;
        }
      }

      // Draw both extremes in each pixel column so narrow peaks stay visible.
      int column = -1;
      Offset? top;
      Offset? bottom;
      var topFirst = true;
      for (final value in item.points) {
        final point = project(value);
        final index = (point.dx - plot.left).floor();
        if (index != column) {
          if (top != null) {
            add(topFirst ? top : bottom!);
            if (top != bottom) add(topFirst ? bottom! : top);
          }
          column = index;
          top = bottom = point;
          topFirst = true;
        } else if (point.dy < top!.dy) {
          top = point;
          topFirst = false;
        } else if (point.dy > bottom!.dy) {
          bottom = point;
          topFirst = true;
        }
      }
      if (top != null) {
        add(topFirst ? top : bottom!);
        if (top != bottom) add(topFirst ? bottom! : top);
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = item.color
          ..strokeWidth = 1.5
          ..style = PaintingStyle.stroke,
      );
    }
    if (cursorFraction case final fraction?) {
      final x = plot.left + plot.width * fraction;
      canvas.drawLine(
        Offset(x, plot.top),
        Offset(x, plot.bottom),
        Paint()..color = const Color(0xFFFFCE54),
      );
    }
    canvas.restore();
  }

  (double, double) _extent(double min, double max) {
    if (min != max) return (min, max);
    final padding = max.abs() * 0.05 + 0.01;
    return (min - padding, max + padding);
  }

  void _text(
    Canvas canvas,
    String label,
    Offset at, {
    bool centered = false,
    bool rightAligned = false,
    Color? color,
  }) {
    final text = TextPainter(
      text: TextSpan(
        text: label,
        style: TextStyle(color: color ?? labelColor, fontSize: 10),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    text.paint(
      canvas,
      centered
          ? at.translate(-text.width / 2, 0)
          : rightAligned
          ? at.translate(-text.width, 0)
          : at,
    );
    text.dispose();
  }

  @override
  bool shouldRepaint(covariant _SignalPainter oldDelegate) =>
      series != oldDelegate.series ||
      xUnit != oldDelegate.xUnit ||
      cursorFraction != oldDelegate.cursorFraction ||
      independentScales != oldDelegate.independentScales ||
      gridColor != oldDelegate.gridColor ||
      labelColor != oldDelegate.labelColor;
}
