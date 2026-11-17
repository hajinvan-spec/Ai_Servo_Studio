import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

class SignalChart extends StatelessWidget {
  const SignalChart({
    super.key,
    required this.series,
    required this.xUnit,
    required this.label,
  });

  final List<({Color color, List<Offset> points})> series;
  final String xUnit;
  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      image: true,
      label: label,
      child: SizedBox(
        width: double.infinity,
        height: 240,
        child: CustomPaint(
          painter: _SignalPainter(
            series,
            xUnit,
            colors.outlineVariant,
            colors.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

class _SignalPainter extends CustomPainter {
  _SignalPainter(this.series, this.xUnit, this.gridColor, this.labelColor);

  final List<({Color color, List<Offset> points})> series;
  final String xUnit;
  final Color gridColor;
  final Color labelColor;

  @override
  void paint(Canvas canvas, Size size) {
    final plot = Rect.fromLTRB(69, 10, size.width - 31, size.height - 30);
    if (plot.width <= 0 ||
        plot.height <= 0 ||
        series.every((item) => item.points.isEmpty)) {
      return;
    }
    var left = double.infinity;
    var right = double.negativeInfinity;
    var min = double.infinity;
    var max = double.negativeInfinity;
    for (final item in series) {
      if (item.points.isEmpty) continue;
      left = math.min(left, item.points.first.dx);
      right = math.max(right, item.points.last.dx);
      for (final point in item.points) {
        min = math.min(min, point.dy);
        max = math.max(max, point.dy);
      }
    }
    if (max == min) {
      final padding = max.abs() * 0.05 + 0.01;
      min -= padding;
      max += padding;
    }
    if (left == right) right = left + 1;
    final range = max - min;
    if (!range.isFinite || !(right - left).isFinite) return;
    Offset project(Offset point) => Offset(
      plot.left + (point.dx - left) / (right - left) * plot.width,
      plot.bottom - (point.dy - min) / range * plot.height,
    );

    final grid = Paint()..color = gridColor;
    for (var i = 0; i <= 4; i++) {
      final fraction = i / 4;
      final y = plot.bottom - fraction * plot.height;
      canvas.drawLine(Offset(plot.left, y), Offset(plot.right, y), grid);
      _text(
        canvas,
        (min + range * fraction).toStringAsPrecision(3),
        Offset(0, y - 7),
      );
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
    for (final item in series) {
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
    canvas.restore();
  }

  void _text(Canvas canvas, String label, Offset at, {bool centered = false}) {
    final text = TextPainter(
      text: TextSpan(
        text: label,
        style: TextStyle(color: labelColor, fontSize: 10),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    text.paint(canvas, centered ? at.translate(-text.width / 2, 0) : at);
    text.dispose();
  }

  @override
  bool shouldRepaint(covariant _SignalPainter oldDelegate) =>
      series != oldDelegate.series ||
      xUnit != oldDelegate.xUnit ||
      gridColor != oldDelegate.gridColor ||
      labelColor != oldDelegate.labelColor;
}
