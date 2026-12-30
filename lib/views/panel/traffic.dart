part of 'panel.dart';

class _TrafficView extends StatefulWidget {
  const _TrafficView({required this.records});
  final List<PanelData> records;

  @override
  State<_TrafficView> createState() => _TrafficViewState();
}

class _TrafficViewState extends State<_TrafficView> {
  late final _all = TrafficCandle.aggregate(widget.records);
  late TrafficRange _range = TrafficRange(_all, 90, DateTime.now());

  Widget _summary(BuildContext context) {
    final l = context.appLocalizations;
    final values = [
      (l.panelAccountTraffic, _range.total),
      (l.panelBilled, _range.billed),
      (l.panelAverage, _range.average),
      (l.panelPeak, _range.peak?.close ?? 0),
    ];
    return LayoutBuilder(
      builder: (context, box) {
        final columns = box.maxWidth >= 580 ? 4 : 2;
        return Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final (label, value) in values)
              SizedBox(
                width: (box.maxWidth + 10) / columns - 10,
                child: Card(
                  inert: true,
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 6,
                    children: [
                      Text(
                        label,
                        style: AppTextStyle.footnote.of(context).toLight,
                      ),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          _bytes(value),
                          style: AppTextStyle.title2.of(
                            context,
                            emphasized: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final data = _range.candles;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1000),
        child: PrismListView(
          gap: 14,
          padding: EdgeInsets.fromLTRB(14, 8, 14, 24 + context.bottomInset),
          itemCount: data.length + 3,
          itemBuilder: (context, i) {
            if (i == 0) {
              return SegmentedControl<int>(
                segments: [
                  for (final days in [14, 30, 60, 90])
                    (days, l.panelRange(days)),
                ],
                value: _range.days,
                onChanged: (days) => setState(
                  () => _range = TrafficRange(_all, days, DateTime.now()),
                ),
              );
            }
            if (i == 1) return _summary(context);
            if (i == 2) {
              return data.isEmpty
                  ? Center(child: Text(l.noData))
                  : _CandleChart(key: ValueKey(_range.days), range: _range);
            }
            final day = data[data.length - (i - 2)];
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 4,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          day.label,
                          style: AppTextStyle.subheadline.of(
                            context,
                            emphasized: true,
                          ),
                        ),
                      ),
                      Text(_bytes(day.close)),
                    ],
                  ),
                  Text(
                    '↑ ${_bytes(day.upload)}    ↓ ${_bytes(day.download)}    ${l.panelBilled} ${_bytes(day.billed)}',
                    style: AppTextStyle.footnote.of(context).toLight,
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _CandleChart extends StatefulWidget {
  const _CandleChart({super.key, required this.range});
  final TrafficRange range;
  @override
  State<_CandleChart> createState() => _CandleChartState();
}

class _CandleChartState extends State<_CandleChart> {
  List<TrafficCandle> get data => widget.range.candles;
  late int _index = data.length - 1;

  void _select(int index) {
    final next = index.clamp(0, data.length - 1);
    if (next != _index) setState(() => _index = next);
  }

  String? _description(int index) {
    final candle = data.elementAtOrNull(index);
    return candle == null ? null : '${candle.label} ${_bytes(candle.close)}';
  }

  Widget _plot(BuildContext context) {
    final colors = context.colorScheme;
    final style = AppTextStyle.caption2.of(context).toLight;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 6,
      children: [
        Expanded(
          child: LayoutBuilder(
            builder: (context, box) {
              void point(Offset local) => _select(
                (local.dx / math.max(1, box.maxWidth) * data.length).floor(),
              );
              final ticks = math.min(
                data.length,
                (box.maxWidth / MediaQuery.textScalerOf(context).scale(54))
                    .floor()
                    .clamp(2, 8),
              );
              return Column(
                children: [
                  const SizedBox(height: 8),
                  MouseRegion(
                    onHover: (e) => point(e.localPosition),
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTapUp: (e) => point(e.localPosition),
                      onHorizontalDragUpdate: (e) => point(e.localPosition),
                      child: RepaintBoundary(
                        child: CustomPaint(
                          size: Size(box.maxWidth, 190),
                          painter: _CandlePainter(widget.range, _index, colors),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: ticks == 1
                        ? MainAxisAlignment.center
                        : MainAxisAlignment.spaceBetween,
                    children: [
                      for (var i = 0; i < ticks; i++)
                        Flexible(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              data[(i *
                                          (data.length - 1) /
                                          math.max(1, ticks - 1))
                                      .round()]
                                  .label
                                  .substring(5),
                              style: style,
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              );
            },
          ),
        ),
        SizedBox(
          height: 206,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var i = 4; i >= 0; i--)
                Text(_bytes(widget.range.scale * i / 4), style: style),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final c = data[_index];
    final colors = context.colorScheme;
    final rising = c.close >= c.open;
    final small = AppTextStyle.footnote.of(context);
    return Card(
      inert: true,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 6,
            children: [
              Text(
                c.label,
                style: AppTextStyle.subheadline.of(context, emphasized: true),
              ),
              Text(
                _bytes(c.close),
                style: AppTextStyle.subheadline.of(context, emphasized: true),
              ),
              Text(
                '${rising ? '▲ +' : '▼ '}${c.change.toStringAsFixed(1)}%',
                style: small.copyWith(
                  color: rising ? colors.success : colors.error,
                ),
              ),
            ],
          ),
          Wrap(
            spacing: 12,
            runSpacing: 4,
            children: [
              Text(
                '${l.panelBaseline} ${_bytes(c.open)}',
                style: small.toLight,
              ),
              Text(
                'MA5 ${_bytes(c.ma5)}',
                style: small.copyWith(color: colors.warning),
              ),
            ],
          ),
          Semantics(
            label: l.panelTraffic,
            value: _description(_index),
            increasedValue: _description(_index + 1),
            decreasedValue: _index == 0 ? null : _description(_index - 1),
            onIncrease: _index == data.length - 1
                ? null
                : () => _select(_index + 1),
            onDecrease: _index == 0 ? null : () => _select(_index - 1),
            child: _plot(context),
          ),
          Text(
            '↑ ${_bytes(c.upload)}    ↓ ${_bytes(c.download)}    ${l.panelBilled} ${_bytes(c.billed)}',
            style: small,
          ),
        ],
      ),
    );
  }
}

class _CandlePainter extends CustomPainter {
  const _CandlePainter(this.range, this.selected, this.colors);
  final TrafficRange range;
  final int selected;
  final ColorScheme colors;

  @override
  void paint(Canvas canvas, Size size) {
    final data = range.candles;
    final step = size.width / data.length;
    final width = (step * .58).clamp(1.0, 24.0);
    double y(double value) => size.height * (1 - value / range.scale);
    final grid = Paint()..color = colors.onSurface.withValues(alpha: .12);
    for (var i = 0; i <= 4; i++) {
      final dy = size.height * i / 4;
      canvas.drawLine(Offset(0, dy), Offset(size.width, dy), grid);
    }
    final active = (selected + .5) * step;
    canvas.drawRect(Rect.fromLTWH(selected * step, 0, step, size.height), grid);
    final line = Path();
    final paint = Paint()..strokeWidth = step > 6 ? 1.5 : 1;
    for (final (i, c) in data.indexed) {
      final x = (i + .5) * step;
      paint.color = c.close >= c.open ? colors.successFill : colors.errorFill;
      canvas.drawLine(Offset(x, y(c.high)), Offset(x, y(c.low)), paint);
      final body = Rect.fromCenter(
        center: Offset(x, y((c.open + c.close) / 2)),
        width: width,
        height: math.max(2, (y(c.open) - y(c.close)).abs()),
      );
      canvas.drawPath(
        AppShape.all(math.min(1.5, width / 3)).getOuterPath(body),
        paint,
      );
      if (i == 0) {
        line.moveTo(x, y(c.ma5));
      } else {
        line.lineTo(x, y(c.ma5));
      }
    }
    final mark = Offset(active, y(data[selected].ma5));
    paint
      ..color = colors.onSurfaceVariant.withValues(alpha: .55)
      ..strokeWidth = 1;
    canvas.drawLine(Offset(active, 0), Offset(active, size.height), paint);
    canvas.drawLine(Offset(0, mark.dy), Offset(size.width, mark.dy), paint);
    canvas.drawPath(
      line,
      paint
        ..style = PaintingStyle.stroke
        ..color = colors.warning
        ..strokeWidth = 1.7
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.drawCircle(mark, 3.5, paint..style = PaintingStyle.fill);
  }

  @override
  bool shouldRepaint(_CandlePainter oldDelegate) =>
      oldDelegate.range != range ||
      oldDelegate.selected != selected ||
      oldDelegate.colors != colors;
}
