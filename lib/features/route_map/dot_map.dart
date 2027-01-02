import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import 'trace.dart';
import 'world.dart';

class DotMap extends StatefulWidget {
  const DotMap({
    super.key,
    required this.world,
    required this.regions,
    required this.origin,
    required this.exit,
    required this.hops,
    required this.accent,
    required this.land,
    required this.editing,
  });

  final World world;
  final Set<String> regions;
  final GeoPoint? origin;
  final GeoPoint? exit;
  final List<Hop> hops;
  final Color accent;
  final Color land;
  final bool editing;

  @override
  State<DotMap> createState() => _DotMapState();
}

class _DotMapState extends State<DotMap> {
  final offset = ValueNotifier<double>(0);

  @override
  void dispose() {
    offset.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AspectRatio(
    aspectRatio: 2,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onHorizontalDragUpdate: widget.editing
          ? null
          : (event) {
              offset.value =
                  (offset.value + event.delta.dx / context.size!.width) % 1;
            },
      child: RepaintBoundary(
        child: CustomPaint(painter: _WorldPainter(widget, offset)),
      ),
    ),
  );
}

class _WorldPainter extends CustomPainter {
  _WorldPainter(this.map, this.offset) : super(repaint: offset);

  final DotMap map;
  final ValueNotifier<double> offset;

  @override
  void paint(Canvas canvas, Size size) {
    final width = size.width;
    if (size.isEmpty) return;
    final unit = width / 160;
    final primary = map.accent;
    final originColor = Color.lerp(primary, const Color(0xff38bdf8), .9)!;
    final land = Paint()
      ..strokeWidth = .68
      ..strokeCap = StrokeCap.round
      ..color = map.land.withValues(alpha: .33);
    final glow = Paint();
    final pen = Paint();
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    Offset project(GeoPoint point) => Offset(
      (point.lon + 180) / 360 * width,
      (90 - point.lat) / 180 * size.height,
    );

    void marker(GeoPoint point, Color color, double radius) {
      final center = project(point);
      canvas.drawCircle(
        center,
        radius * 2.2,
        glow..color = color.withValues(alpha: .18),
      );
      canvas.drawCircle(center, radius, pen..color = color);
    }

    void connect(GeoPoint from, GeoPoint to, {required bool measured}) {
      final a = project(from);
      final b = project(to);
      final dx = (b.dx - a.dx + width / 2) % width - width / 2;
      final end = Offset(a.dx + dx, b.dy);
      final top = math.max(2.0, (a.dy + b.dy) / 2 - dx.abs() * .36);
      final path = Path()
        ..moveTo(a.dx, a.dy)
        ..quadraticBezierTo(a.dx + dx / 2, top, end.dx, end.dy);
      line
        ..color = primary.withValues(alpha: measured ? .95 : .58)
        ..strokeWidth = measured ? 1.8 : 1.3;
      if (measured) {
        canvas.drawPath(path, line);
      } else {
        for (final metric in path.computeMetrics()) {
          for (var d = 0.0; d < metric.length; d += 7) {
            canvas.drawPath(metric.extractPath(d, d + 3), line);
          }
        }
      }
    }

    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.translate(width * offset.value, 0);
    for (var copy = -2; copy <= 1; copy++) {
      canvas.save();
      canvas.translate(copy * width, 0);
      if (copy == -1 || copy == 0) {
        canvas.save();
        canvas.translate(0, 5 / 180 * size.height);
        canvas.scale(unit);
        canvas.drawRawPoints(ui.PointMode.points, map.world.land, land);
        canvas.restore();
        for (final code in map.regions) {
          if (map.world.regions[code] case final point?) {
            marker(point, primary, unit.clamp(2.4, 3.7));
          }
        }
      }
      var previous = map.origin;
      var previousTtl = 0;
      for (final hop in map.hops) {
        final point = hop.point;
        if (point == null) continue;
        if (previous != null) {
          connect(
            previous,
            point,
            measured: previousTtl > 0 && hop.ttl == previousTtl + 1,
          );
        }
        marker(point, primary, 2);
        previous = point;
        previousTtl = hop.ttl;
      }
      if (map.exit case final end?) {
        if (previous != null && previous != end) {
          connect(previous, end, measured: false);
        }
        marker(end, primary, 4.6);
        canvas.drawCircle(
          project(end),
          2,
          pen..color = const Color(0xffffffff),
        );
      }
      if (map.origin case final start?) marker(start, originColor, 4);
      canvas.restore();
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_WorldPainter oldDelegate) => map != oldDelegate.map;
}
