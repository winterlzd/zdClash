part of 'panel.dart';

String _levelName(AppLocalizations l, String? level) => switch (level) {
  'low' => l.aiLow,
  'medium' => l.aiMedium,
  'high' => l.aiHigh,
  'xhigh' => l.aiMax,
  _ => '',
};

String _effortLabel(AppLocalizations l, String level) =>
    level == 'none' ? l.aiOff : '${l.aiEffort} · ${_levelName(l, level)}';

class _ChatEffort extends StatefulWidget {
  const _ChatEffort({
    required this.model,
    required this.levels,
    required this.selected,
    required this.onChanged,
  });
  final String model;
  final List<String> levels;
  final String selected;
  final ValueChanged<String> onChanged;

  @override
  State<_ChatEffort> createState() => _ChatEffortState();
}

class _ChatEffortState extends State<_ChatEffort>
    with TickerProviderStateMixin {
  int get _last => widget.levels.length - 1;
  late int _index = widget.levels.indexOf(widget.selected);
  late final _position = AnimationController(
    vsync: this,
    value: _index / _last,
  );
  late final _clock = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 30),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _clock.value = 0;
      _position.value = _index / _last;
    } else if (!_clock.isAnimating) {
      _clock.repeat();
    }
  }

  @override
  void dispose() {
    _clock.dispose();
    _position.dispose();
    super.dispose();
  }

  void _drag(double x, double width) {
    final t = ((x - 14) / math.max(1, width - 28)).clamp(0.0, 1.0);
    _position.value = t;
    final index = (t * _last).round();
    if (index != _index) setState(() => _index = index);
  }

  void _snap(int index) {
    final i = index.clamp(0, _last);
    setState(() => _index = i);
    if (MediaQuery.disableAnimationsOf(context)) {
      _position.value = i / _last;
    } else {
      unawaited(
        _position.animateTo(
          i / _last,
          duration: const Duration(milliseconds: 260),
          curve: const Cubic(.2, 1.4, .35, 1),
        ),
      );
    }
    widget.onChanged(widget.levels[i]);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final label = _effortLabel(l, widget.levels[_index]);
    return Column(
      mainAxisSize: MainAxisSize.min,
      spacing: 4,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          spacing: 6,
          children: [
            Flexible(
              child: Text(
                widget.model,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyle.subheadline.of(context, emphasized: true),
              ),
            ),
            Flexible(
              child: Text(
                label,
                style: AppTextStyle.footnote
                    .of(context)
                    .copyWith(color: context.colorScheme.onSurfaceVariant),
              ),
            ),
          ],
        ),
        Semantics(
          slider: true,
          label: l.aiEffort,
          value: label,
          increasedValue: _index < _last
              ? _effortLabel(l, widget.levels[_index + 1])
              : null,
          decreasedValue: _index > 0
              ? _effortLabel(l, widget.levels[_index - 1])
              : null,
          onIncrease: _index == _last ? null : () => _snap(_index + 1),
          onDecrease: _index == 0 ? null : () => _snap(_index - 1),
          child: CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
                  _snap(_index - 1),
              const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
                  _snap(_index + 1),
            },
            child: Focus(
              autofocus: true,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final width = constraints.maxWidth;
                  return GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    excludeFromSemantics: true,
                    onTapUp: (event) => _snap(
                      ((event.localPosition.dx - 14) *
                              _last /
                              math.max(1, width - 28))
                          .round(),
                    ),
                    onHorizontalDragStart: (event) =>
                        _drag(event.localPosition.dx, width),
                    onHorizontalDragUpdate: (event) =>
                        _drag(event.localPosition.dx, width),
                    onHorizontalDragEnd: (_) => _snap(_index),
                    onHorizontalDragCancel: () =>
                        _snap(widget.levels.indexOf(widget.selected)),
                    child: RepaintBoundary(
                      child: CustomPaint(
                        size: Size(width, 44),
                        painter: _EffortPainter(
                          _clock,
                          _position,
                          widget.levels[_index],
                          _last,
                          context.colorScheme.onSurface,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _EffortPainter extends CustomPainter {
  _EffortPainter(this.clock, this.position, this.level, this.stops, this.ink)
    : super(repaint: Listenable.merge([clock, position]));
  final Animation<double> clock;
  final Animation<double> position;
  final String level;
  final int stops;
  final Color ink;
  static const _white = Color(0xffffffff);
  static const _beams = {
    'none': [Color(0xff8d9dbb), Color(0xffa9c8de)],
    'low': [Color(0xff248bff), Color(0xff00d6ab), Color(0xff4dcdf9)],
    'medium': [
      Color(0xff91c5ff),
      Color(0xff7141eb),
      Color(0xffad72ff),
      Color(0xff706fff),
    ],
    'high': [
      Color(0xff6352ff),
      Color(0xffed37b5),
      Color(0xffff6e55),
      Color(0xffffbb70),
    ],
    'xhigh': [
      Color(0xff3a57ec),
      Color(0xff9a28da),
      Color(0xffff1c62),
      Color(0xffff9c07),
      Color(0xfffff3ac),
      Color(0xffed3e60),
    ],
  };

  @override
  void paint(Canvas canvas, Size size) {
    final time = clock.value * 30;
    final span = math.max(0.0, size.width - 28);
    final x = 14 + span * position.value;
    final rect = Rect.fromLTWH(0, 10, size.width, 24);
    final track = RSuperellipse.fromRectAndRadius(
      rect,
      const Radius.circular(AppCorner.full),
    );
    final colors = _beams[level]!;
    canvas.drawRSuperellipse(
      track,
      Paint()..color = ink.withValues(alpha: .09),
    );
    canvas.save();
    canvas.clipRSuperellipse(track);
    if (level != 'none') {
      canvas.clipRect(Rect.fromLTRB(0, 10, x, 34));
      final shift =
          (1 - math.cos(time * math.pi / (level == 'xhigh' ? 1.1 : 3))) * .35;
      canvas.drawRect(
        rect,
        Paint()
          ..shader = LinearGradient(
            colors: colors,
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ).createShader(Rect.fromLTWH(-x * shift, 10, x * 1.7, 24)),
      );
    }
    _particles(canvas, level == 'none' ? size.width : x, time);
    canvas.restore();
    for (var i = 0; i <= stops; i++) {
      final dx = 14 + span * i / stops;
      canvas.drawCircle(
        Offset(dx, 22),
        2,
        Paint()..color = (dx < x ? _white : ink).withValues(alpha: .4),
      );
    }
    canvas.translate(x, 22);
    canvas.drawCircle(
      Offset.zero,
      21,
      Paint()
        ..shader = RadialGradient(
          colors: [colors[1], colors[1].withValues(alpha: 0)],
        ).createShader(const Rect.fromLTWH(-21, -21, 42, 42)),
    );
    canvas.drawCircle(Offset.zero, 14, Paint()..color = _white);
    _thumb(canvas, colors, time);
  }

  void _particles(Canvas canvas, double width, double time) {
    final paint = Paint();
    if (level == 'none') {
      final t = time / 3 % 1;
      paint
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = ink.withValues(alpha: .24 + .4 * math.sin(t * math.pi));
      for (var i = 0; i < 3; i++) {
        final x = width * .2 + i * 14 + 20 * t;
        final y = 24 - 9 * t - i;
        canvas.drawPath(
          Path()
            ..moveTo(x, y)
            ..relativeLineTo(6, 0)
            ..relativeLineTo(-6, 6)
            ..relativeLineTo(6, 0),
          paint,
        );
      }
      return;
    }
    for (var i = 0; i < 20; i++) {
      final t =
          (time + i * .37) /
          (level == 'high' || level == 'xhigh' ? 1.4 : 2.1) %
          1;
      final alpha = math.sin(t * math.pi);
      final x = (i * 37 + 3) % 100 * width / 100;
      final y = 12.0 + (i * 53 + 12) % 20;
      paint.color = _white.withValues(alpha: alpha);
      switch (level) {
        case 'low':
          paint
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1;
          canvas.drawCircle(
            Offset(x + t * 8, y + 20 - t * 40),
            1.5 + i % 3,
            paint,
          );
        case 'high':
          final p = Offset(x + 160 * t - 80, y + 10 - t * 20);
          canvas.drawLine(
            p,
            p + const Offset(26, -4),
            paint..strokeWidth = 1.4,
          );
        case 'xhigh':
          canvas.drawCircle(
            Offset.lerp(Offset(width / 2, 22), Offset(x, y), t * t)!,
            .6 + 2 * t,
            paint,
          );
        default:
          final p = Offset(x, y);
          canvas.drawCircle(
            p,
            4 * alpha,
            paint..color = _white.withValues(alpha: .2 * alpha),
          );
          canvas.drawCircle(
            p,
            .6 + (i % 4 + 1) * .48 * alpha,
            paint..color = _white.withValues(alpha: .2 + .8 * alpha),
          );
      }
    }
  }

  void _thumb(Canvas canvas, List<Color> colors, double time) {
    const rect = Rect.fromLTWH(-8, -8, 16, 16);
    final paint = Paint()
      ..shader = LinearGradient(
        colors: colors,
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ).createShader(rect);
    if (level == 'none') {
      canvas.drawCircle(Offset.zero, 8, paint);
      canvas.drawCircle(const Offset(3, -2), 7, Paint()..color = _white);
    } else if (level == 'low') {
      canvas.drawCircle(
        Offset.zero,
        7,
        paint
          ..shader = const RadialGradient(
            center: Alignment(-.3, -.4),
            radius: .7,
            colors: [_white, Color(0xff29d8c8), Color(0xff2587e4)],
          ).createShader(rect),
      );
    } else if (level == 'high') {
      canvas.drawPath(
        Path()
          ..moveTo(3, -9)
          ..lineTo(-7, 1)
          ..lineTo(-1, 1)
          ..lineTo(-3, 9)
          ..lineTo(7, -1)
          ..lineTo(1, -1)
          ..close(),
        paint,
      );
    } else {
      final n = level == 'xhigh' ? 8 : 4;
      canvas.rotate(2 * math.pi * time / (n == 4 ? 5 : 2.3));
      final star = Path()..moveTo(8, 0);
      for (var i = 1; i < 2 * n; i++) {
        final a = math.pi * i / n;
        final r = i.isEven ? 8 : 3;
        star.lineTo(math.cos(a) * r, math.sin(a) * r);
      }
      canvas.drawPath(star..close(), paint);
    }
  }

  @override
  bool shouldRepaint(_EffortPainter oldDelegate) =>
      oldDelegate.level != level ||
      oldDelegate.stops != stops ||
      oldDelegate.ink != ink;
}
