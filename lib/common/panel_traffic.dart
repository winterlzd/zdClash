import 'dart:math' as math;

import 'xboard.dart';

class TrafficCandle {
  const TrafficCandle(
    this.date,
    this.upload,
    this.download,
    this.billed,
    this.open,
    this.ma5,
  );

  final DateTime date;
  final double upload, download, billed, open, ma5;
  double get close => upload + download;
  double get change => open > 0 ? (close - open) * 100 / open : 0;
  String get label => date.toIso8601String().substring(0, 10);

  // The panel estimates the wicks from daily totals, not intraday samples.
  double get high =>
      math.max(open, close) +
      math.max(upload * .45, math.max((close - open).abs() * .2, close * .06));
  double get low {
    final bottom = math.min(open, close);
    return math.max(
      0,
      bottom -
          math.max(
            (close - billed).abs() * .5,
            math.max((close - open).abs() * .16, bottom * .07),
          ),
    );
  }

  static List<TrafficCandle> aggregate(List<PanelData> records) {
    final daily = <DateTime, (double, double, double)>{};
    double amount(Object? raw) {
      final n = double.tryParse('$raw');
      return n != null && n.isFinite && n > 0 ? n : 0;
    }

    for (final row in records) {
      final seconds = amount(row['record_at']);
      if (seconds <= 0 || seconds > 253402300799) continue;
      final time = DateTime.fromMillisecondsSinceEpoch(seconds.toInt() * 1000);
      final day = DateTime(time.year, time.month, time.day);
      final (up, down, billed) = daily[day] ?? (0.0, 0.0, 0.0);
      final u = amount(row['u']);
      final d = amount(row['d']);
      final rate = amount(row['server_rate']);
      daily[day] = (
        up + u,
        down + d,
        billed + (u + d) * (rate == 0 ? 1 : rate),
      );
    }
    final result = <TrafficCandle>[];
    for (final date in daily.keys.toList()..sort()) {
      final (u, d, billed) = daily[date]!;
      final open =
          result.lastOrNull?.close ??
          (d > 0 ? d : (u + d) * .85).roundToDouble();
      final count = math.min(result.length, 4);
      var sum = u + d;
      for (var i = result.length - count; i < result.length; i++) {
        sum += result[i].close;
      }
      result.add(TrafficCandle(date, u, d, billed, open, sum / (count + 1)));
    }
    return result;
  }
}

class TrafficRange {
  TrafficRange(List<TrafficCandle> all, this.days, DateTime now) {
    final cutoff = now.subtract(Duration(days: days));
    final start = all.indexWhere((c) => !c.date.isBefore(cutoff));
    candles = all.sublist(start < 0 ? math.max(0, all.length - days) : start);
    for (final c in candles) {
      total += c.close;
      billed += c.billed;
      if (peak == null || peak!.close < c.close) peak = c;
    }
  }

  final int days;
  late final List<TrafficCandle> candles;
  double total = 0, billed = 0;
  TrafficCandle? peak;
  double get average => candles.isEmpty ? 0 : total / candles.length;

  late final double scale = _scale();
  double _scale() {
    final maxValue = candles.fold<double>(
      0,
      (v, c) => math.max(v, math.max(c.high, c.ma5)),
    );
    final raw = math.max(1048576.0, maxValue * 1.05);
    var unit = 1048576.0;
    while (raw >= unit * 1024 && unit < 1099511627776) {
      unit *= 1024;
    }
    final target = raw / unit / 4;
    const steps = <double>[
      .25,
      .5,
      1,
      1.5,
      2,
      2.5,
      3,
      4,
      5,
      6,
      8,
      10,
      12,
      15,
      20,
      25,
      30,
      40,
      50,
      60,
      80,
      100,
      120,
      150,
      200,
      250,
      300,
      400,
      500,
      600,
      800,
      1024,
    ];
    return 4 *
        unit *
        steps.firstWhere((s) => s >= target, orElse: target.ceilToDouble);
  }
}
