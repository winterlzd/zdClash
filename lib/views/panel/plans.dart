part of 'panel.dart';

class _Plans extends StatefulWidget {
  const _Plans({
    required this.plans,
    required this.current,
    required this.periods,
    required this.busy,
    required this.purchase,
    required this.gifts,
  });
  final List<PanelData> plans;
  final Object? current;
  final Map<String, String> periods;
  final bool busy;
  final void Function(PanelData, MapEntry<String, String>) purchase;
  final List<Widget> gifts;

  @override
  State<_Plans> createState() => _PlansState();
}

class _PlansState extends State<_Plans> {
  late int _index = math.max(0, widget.plans.indexWhere(_owned));
  String? _period;
  bool _owned(PanelData plan) =>
      widget.current != null && '${plan['id']}' == '${widget.current}';
  AppLocalizations get l => context.appLocalizations;

  List<MapEntry<String, String>> _options(PanelData plan) => [
    for (final entry in widget.periods.entries)
      if (_measurement(plan[entry.key]) != null) entry,
  ];

  MapEntry<String, String>? _price(PanelData plan) {
    final options = _options(plan);
    return options.where((e) => e.key == _period).firstOrNull ??
        options.firstOrNull;
  }

  Widget _tile(int index) {
    final plan = widget.plans[index];
    final period = _price(plan);
    final selected = index == _index;
    return Semantics(
      selected: selected,
      child: Card(
        isSelected: selected,
        fillsSelection: true,
        onPressed: widget.busy
            ? null
            : () => setState(() {
                _index = index;
                _period = period?.key;
              }),
        padding: const EdgeInsets.all(10),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          spacing: 5,
          children: [
            Text(
              '${plan['name']}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyle.subheadline.of(context, emphasized: true),
            ),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                period == null ? '—' : _money(plan[period.key]),
                style: AppTextStyle.title2.of(context, emphasized: true),
              ),
            ),
            Text(
              _owned(plan) ? l.panelCurrentPlan : period?.value ?? l.noData,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyle.footnote.of(context),
            ),
          ],
        ),
      ),
    );
  }

  Widget _tiers() => LayoutBuilder(
    builder: (context, constraints) {
      final scale = MediaQuery.textScalerOf(context).scale(1);
      final width = math.max(128 * scale, (constraints.maxWidth - 24) / 3);
      return SizedBox(
        height: 50 + 78 * scale,
        child: PrismListView(
          scrollDirection: Axis.horizontal,
          controller: _scroll ??= sheetScrollController(
            context,
            initialScrollOffset: math.max(
              0,
              (_index + 0.5) * (width + 12) - constraints.maxWidth / 2,
            ),
          ),
          itemCount: widget.plans.length,
          gap: 12,
          itemExtent: width,
          itemBuilder: (_, i) => _tile(i),
        ),
      );
    },
  );

  ScrollController? _scroll;

  @override
  void dispose() {
    _scroll?.dispose();
    super.dispose();
  }

  Widget _features(PanelData plan, String? selected) {
    final info = _plain(plan['content']).trim();
    final items = [
      if (plan['transfer_enable'] != null)
        '${l.traffic}   ${plan['transfer_enable']} GB',
      if (panelNumber(plan['speed_limit']) > 0)
        '${l.speed}   ${plan['speed_limit']} Mbps',
      if (panelNumber(plan['device_limit']) > 0)
        '${l.meshDevices}   × ${plan['device_limit']}',
      ...info.split('\n').where((line) => line.trim().isNotEmpty),
    ];
    return _Box(
      '${plan['name']}',
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 14,
        children: [
          for (final line in items)
            Row(
              spacing: 12,
              children: [
                Expanded(child: Text(line)),
                GlyphIcon(AppGlyphs.check, color: context.colorScheme.primary),
              ],
            ),
          Text(
            l.panelPrice,
            style: AppTextStyle.subheadline.of(context, emphasized: true),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final option in _options(plan))
                Semantics(
                  selected: selected == option.key,
                  child: Card(
                    onPressed: widget.busy
                        ? null
                        : () => setState(() => _period = option.key),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 9,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 6,
                      children: [
                        if (selected == option.key) const SelectionBadge(),
                        Flexible(
                          child: Text(
                            '${option.value}  ${_money(plan[option.key])}',
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final plan = widget.plans.elementAtOrNull(_index);
    final price = plan == null ? null : _price(plan);
    final available = plan?['capacity_limit'] != 'Sold out' && price != null;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.busy) const LinearProgressIndicator(),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(18),
                children: [
                  Center(
                    child: GlyphIcon(
                      AppGlyphs.sparkle,
                      size: 60,
                      fill: 1,
                      color: context.colorScheme.primary,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    l.panelSelectPlan,
                    textAlign: TextAlign.center,
                    style: AppTextStyle.largeTitle.of(
                      context,
                      emphasized: true,
                    ),
                  ),
                  const SizedBox(height: 24),
                  if (plan == null)
                    Center(child: Text(l.noData))
                  else ...[
                    _tiers(),
                    const SizedBox(height: 16),
                    _features(plan, price?.key),
                  ],
                  for (final gift in widget.gifts) ...[
                    const SizedBox(height: 14),
                    gift,
                  ],
                ],
              ),
            ),
            if (plan != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 8, 18, 16),
                child: FilledButton(
                  onPressed: widget.busy || !available
                      ? null
                      : () => widget.purchase(plan, price),
                  child: Text(
                    available
                        ? '${_owned(plan) ? l.panelRenew : l.panelPlans}   ${_money(plan[price.key])} / ${price.value}'
                        : l.serviceUnavailable,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
