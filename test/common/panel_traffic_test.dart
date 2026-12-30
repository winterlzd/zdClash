import 'package:fl_clash/common/panel_traffic.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  int stamp(int day) => DateTime(2026, 11, day).millisecondsSinceEpoch ~/ 1000;
  test('daily candles use actual traffic and account for different rates', () {
    final candles = TrafficCandle.aggregate([
      {'record_at': stamp(2), 'u': 2, 'd': 48, 'server_rate': 1},
      {'record_at': stamp(1), 'u': '10', 'd': 30, 'server_rate': 2},
      {'record_at': stamp(1), 'u': 10, 'd': 50, 'server_rate': .5},
      {'record_at': null},
    ]);
    expect(candles.length, 2);
    final first = candles.first;
    expect(first.open, 80);
    expect(first.close, 100);
    expect(first.billed, 110);
    expect(first.high, 109);
    expect(first.low, closeTo(74.4, .001));
    expect(first.change, 25);
    expect(candles.last.open, 100);
    expect(candles.last.ma5, 75);
    expect(candles.last.high, 110);
    expect(candles.last.low, 42);
  });

  test('narrow ranges keep previous baseline and MA5 from earlier records', () {
    final days = TrafficCandle.aggregate([
      for (var i = 1; i <= 7; i++) {'record_at': stamp(i), 'd': i * 100},
    ]);
    final range = TrafficRange(days, 2, DateTime(2026, 11, 7, 12));
    expect(range.candles.first.open, 500);
    expect(range.candles.first.ma5, 400);
    expect(range.candles.last.ma5, 500);
    expect(range.average, 650);
    expect(range.peak?.close, 700);
    expect(range.scale, 1048576);
    expect(TrafficRange([], 30, DateTime.now()).average, 0);
  });
}
