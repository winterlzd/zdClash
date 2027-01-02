part of 'panel.dart';

const _carriers = ['ct', 'cu', 'cm'];

num? _measurement(Object? value) {
  final n = num.tryParse('$value');
  return n != null && n.isFinite && n >= 0 ? n : null;
}

String _clock(Object? seconds) {
  final t = _measurement(seconds);
  if (t == null || t > 8640000000000) return '—';
  final date = DateTime.fromMillisecondsSinceEpoch((t * 1000).round());
  return '${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
}

class _Server {
  _Server(this.node, this.telemetry, this.index);
  final PanelData node;
  final PanelData telemetry;
  final int index;
  String get name => '${node['name']}';
  String get id => '${node['id'] ?? name}';
  late final binding = _Machine.bindingOf(this);
  late final protocolSuffix = _protocolSuffix(this);
  late final region = _region();
  late final probes = panelMap(telemetry['cn_latency']);
  late final search =
      '$name $region ${node['type'] ?? ''} ${node['tags'] ?? ''}'.toLowerCase();

  String _region() {
    const regions = [
      'us',
      'jp',
      'tw',
      'hk',
      'sg',
      'kr',
      'in',
      'cn',
      'gb',
      'de',
      'fr',
      'nl',
      'ca',
      'au',
      'tr',
      'ar',
      'ru',
      'my',
      'th',
      'vn',
      'ph',
      'id',
      'br',
    ];
    if (node['tags'] case final List tags) {
      for (final tag in tags) {
        final code = '$tag'.trim().toLowerCase();
        if (code == 'uk') return 'gb';
        if (regions.contains(code)) return code;
      }
    }
    final lower = name.toLowerCase();
    for (final code in regions) {
      if (lower.contains(code.countryFlagEmoji)) return code;
    }
    const names = {
      'hk': ['香港', 'hong kong'],
      'tw': ['台湾', 'taipei', 'taiwan'],
      'us': [
        '美国',
        'united states',
        'los angeles',
        'san jose',
        'seattle',
        'new york',
      ],
      'jp': ['日本', 'japan', 'tokyo', 'osaka'],
      'sg': ['新加坡', 'singapore'],
      'kr': ['韩国', 'korea', 'seoul'],
      'id': ['印度尼西亚', 'indonesia'],
      'in': ['印度', 'india', 'mumbai'],
      'cn': ['中国', 'china', '大陆'],
      'gb': ['英国', 'london'],
      'de': ['德国', 'frankfurt'],
      'fr': ['法国', 'paris'],
      'nl': ['荷兰', 'amsterdam'],
      'ca': ['加拿大', 'canada'],
      'au': ['澳大利亚', '澳洲', 'sydney'],
      'tr': ['土耳其', 'turkey'],
      'ru': ['俄罗斯', 'russia'],
    };
    for (final entry in names.entries) {
      if (entry.value.any(lower.contains)) return entry.key;
    }
    return '';
  }

  num? metric(String key) => _measurement(
    key == 'cpu' ? telemetry['cpu'] : panelMap(probes[key])['ms'],
  );
}

class _ServerSnapshot {
  const _ServerSnapshot(this.nodes, this.meta, this.traffic);
  final List<_Server> nodes;
  final PanelData meta;
  final PanelData traffic;

  static Future<_ServerSnapshot> fetch(
    Xboard api, {
    bool includeTraffic = true,
  }) async {
    Future<PanelData> optional(String endpoint) async {
      try {
        return await api.request(endpoint);
      } on PanelExpired {
        rethrow;
      } on PanelFailure {
        return {};
      }
    }

    final data = await Future.wait([
      api.request('server/fetch'),
      optional('server/telemetry'),
      if (includeTraffic) optional('server/network-traffic'),
    ]);
    final telemetry = panelMap(data[1]['data']);
    return _ServerSnapshot(
      [
        for (final (index, node) in panelRows(data.first['data']).indexed)
          _Server(node, panelMap(telemetry['${node['id']}']), index),
      ],
      panelMap(data[1]['meta']),
      includeTraffic ? panelMap(data.last['data']) : {},
    );
  }

  List<String> summary(AppLocalizations l) {
    final availability = _measurement(
      panelMap(meta['network_availability'])['pct'],
    );
    final counts = nodes
        .map((n) => _measurement(n.telemetry['online']))
        .nonNulls;
    final averages = <String>[];
    for (final carrier in _carriers) {
      final samples = nodes.map((n) => n.metric(carrier)).nonNulls.toList();
      if (samples.isEmpty) continue;
      final mean = samples.reduce((a, b) => a + b) / samples.length;
      averages.add('${carrier.toUpperCase()} ${mean.round()} ms');
    }
    return [
      if (availability != null)
        '${l.panelAvailability}  ${availability.toStringAsFixed(2)}%',
      if (counts.isNotEmpty)
        '${l.panelOnline}  ${counts.reduce((a, b) => a + b)}',
      if (averages.isNotEmpty) '${l.panelAvgDelay}  ${averages.join('   ')}',
      if (traffic['total_bytes_per_second'] != null)
        '${l.networkSpeed}  ${_bytes(traffic['total_bytes_per_second'])}/s   ↑ ${_bytes(traffic['out_bytes_per_second'])}/s   ↓ ${_bytes(traffic['in_bytes_per_second'])}/s',
      if (traffic['reporting'] != null && traffic['machines'] != null)
        '${l.server}  ${traffic['reporting']} / ${traffic['machines']}    ${_clock(traffic['updated_at'])}',
    ];
  }
}

class _Servers extends StatefulWidget {
  const _Servers({required this.api, required this.go, required this.revision});
  final Xboard api;
  final _Go go;
  final int revision;
  @override
  State<_Servers> createState() => _ServersState();
}

class _ServersState extends State<_Servers>
    with WidgetsBindingObserver, ActivePollingMixin<_Servers> {
  _ServerSnapshot? _snapshot;
  Object? _error;
  String _filter = '';
  String _region = '';
  String _sort = '';
  String? _expanded;
  bool _testing = false;
  Timer? _cooldown;
  int _seconds = 0;
  AppLocalizations get l => context.appLocalizations;

  @override
  Duration get pollInterval => const Duration(seconds: 30);

  @override
  void didUpdateWidget(_Servers oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.revision != widget.revision) restartPolling();
  }

  @override
  void dispose() {
    _cooldown?.cancel();
    super.dispose();
  }

  @override
  Future<void> poll(PollGuard isCurrent) async {
    try {
      final next = await _ServerSnapshot.fetch(widget.api);
      if (!isCurrent()) return;
      setState(() {
        _snapshot = next;
        _error = null;
        if (!next.nodes.any((n) => n.region == _region)) _region = '';
      });
    } catch (error) {
      if (isCurrent()) setState(() => _error = error);
    }
  }

  Future<void> _probe() async {
    if (_testing || _seconds > 0) return;
    setState(() => _testing = true);
    try {
      final response = await widget.api.request(
        'server/latency/refresh',
        method: 'POST',
      );
      if (!mounted) return;
      final data = panelMap(response['data']);
      if (_on(data['refreshed'])) {
        restartPolling();
      } else {
        _seconds = (_measurement(data['cooldown_sec']) ?? 60).ceil().clamp(
          1,
          86400,
        );
        _cooldown = Timer(
          Duration(seconds: _seconds),
          () => setState(() => _seconds = 0),
        );
      }
    } catch (error) {
      if (mounted) {
        dialogs.showBanner(
          panelError(context, error),
          level: BannerLevel.error,
        );
      }
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  Widget _menu(
    String title,
    String selected,
    Map<String, String> options,
    ValueChanged<String> onChange,
  ) => PopupAnchor(
    targetBuilder: (open) => TextButton(
      onPressed: open,
      child: Text('$title · ${options[selected]}'),
    ),
    popupBuilder: (_) => PopupMenu(
      items: [
        for (final entry in options.entries)
          PopupMenuItem(
            label: entry.value,
            checked: selected == entry.key,
            onPressed: () {
              if (mounted) setState(() => onChange(entry.key));
            },
          ),
      ],
    ),
  );

  Widget _header(_ServerSnapshot snapshot) {
    final nodes = snapshot.nodes;
    final counts = <String, int>{};
    for (final n in nodes) {
      if (n.region.isNotEmpty) counts[n.region] = (counts[n.region] ?? 0) + 1;
    }
    return _Box(
      '${l.panelServers}   ${nodes.where((n) => _on(n.node['is_online'])).length} / ${nodes.length}',
      content: Wrap(
        spacing: 24,
        runSpacing: 8,
        children: [
          for (final metric in snapshot.summary(l))
            Text(
              metric,
              style: AppTextStyle.subheadline
                  .of(context)
                  .copyWith(color: context.colorScheme.onSurfaceVariant),
            ),
          if (_seconds > 0) Text(l.panelProbeRetry(_seconds)),
        ],
      ),
      actions: [
        FilledButton(
          onPressed: () => widget.go(_Page.proxies),
          child: Text(l.panelNodes),
        ),
        TextButton(
          onPressed: _testing || _seconds > 0 ? null : _probe,
          child: Text(_testing ? l.loading : l.delayTest),
        ),
        if (counts.isNotEmpty)
          _menu(l.panelRegions, _region, {
            '': l.connectionsAll,
            for (final e in counts.entries)
              e.key:
                  '${e.key.countryFlagEmoji} ${e.key.toUpperCase()} (${e.value})',
          }, (v) => _region = v),
        _menu(l.sort, _sort, {
          '': l.defaultText,
          for (final c in _carriers) c: '${c.toUpperCase()} ${l.delay} ↑',
          'cpu': 'CPU ↑',
        }, (v) => _sort = v),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final snapshot = _snapshot;
    final nodes =
        snapshot?.nodes
            .where(
              (n) =>
                  (_region.isEmpty || _region == n.region) &&
                  n.search.contains(_filter),
            )
            .toList() ??
        [];
    if (_sort.isNotEmpty) {
      nodes.sort((a, b) {
        final order = (a.metric(_sort) ?? double.infinity).compareTo(
          b.metric(_sort) ?? double.infinity,
        );
        return order == 0 ? a.index.compareTo(b.index) : order;
      });
    }
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1200),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextField(
                decoration: InputDecoration(hintText: l.search),
                onChanged: (v) =>
                    setState(() => _filter = v.trim().toLowerCase()),
              ),
            ),
            if (_error != null)
              TextButton(
                onPressed: restartPolling,
                child: Text('${panelError(context, _error)}   ${l.retry}'),
              ),
            if (snapshot == null && _error == null)
              const LinearProgressIndicator(),
            if (snapshot != null)
              Expanded(
                child: LayoutBuilder(
                  builder: (context, box) =>
                      _cards(snapshot, nodes, _wide(context, box)),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _cards(_ServerSnapshot snapshot, List<_Server> nodes, bool wide) {
    Widget card(_Server node) => _NodeStatus(
      node: node,
      expanded: _expanded == node.id,
      toggle: () =>
          setState(() => _expanded = _expanded == node.id ? null : node.id),
    );
    final rows = wide ? (nodes.length + 1) ~/ 2 : nodes.length;
    return PrismListView(
      padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + context.bottomInset),
      gap: 12,
      itemCount: math.max(1, rows) + 1,
      itemBuilder: (_, i) {
        if (i == 0) return _header(snapshot);
        if (nodes.isEmpty) return Center(child: Text(l.noData));
        if (!wide) return card(nodes[i - 1]);
        final left = (i - 1) * 2;
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 12,
          children: [
            Expanded(child: card(nodes[left])),
            Expanded(
              child: left + 1 < nodes.length
                  ? card(nodes[left + 1])
                  : const SizedBox.shrink(),
            ),
          ],
        );
      },
    );
  }
}

class _NodeStatus extends StatelessWidget {
  const _NodeStatus({
    super.key,
    required this.node,
    required this.expanded,
    this.toggle,
    this.title,
  });
  final String? title;
  final _Server node;
  final bool expanded;
  final VoidCallback? toggle;

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final tel = node.telemetry;
    final online = _on(node.node['is_online']);
    final protocol = '${node.node['type'] ?? ''}'.toUpperCase();
    final flag = node.region.countryFlagEmoji;
    final slots = panelRows(tel['health_24h']);
    final load = panelRows(tel['history']);
    final latency = panelRows(tel['cn_latency_history']);
    final hasDetails =
        slots.isNotEmpty || load.isNotEmpty || latency.isNotEmpty;
    return _Box(
      title ??
          (flag.isEmpty || node.name.contains(flag)
              ? node.name
              : '$flag  ${node.name}'),
      detail: [
        if (node.node['is_online'] != null)
          online ? l.serviceAvailable : l.serviceUnavailable,
        if (protocol.isNotEmpty)
          protocol == 'HYSTERIA' && panelNumber(node.node['version']) == 2
              ? 'HYSTERIA2'
              : protocol,
        '${node.node['rate'] ?? 1}×',
        if (tel['online'] != null) '${l.panelOnline} ${tel['online']}',
        if (tel['cpu'] != null) 'CPU ${tel['cpu']}%',
        if (tel['mem'] != null) 'RAM ${tel['mem']}%',
      ].join('   ·   '),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          if (tel['uptime_24h'] != null || slots.isNotEmpty)
            Text(
              '${l.panelAvailability}  ${tel['uptime_24h'] == null ? '—' : '${tel['uptime_24h']}%'}',
            ),
          if (slots.isNotEmpty)
            _HealthStrip(key: ValueKey(node.id), slots: slots),
          if (node.probes.isNotEmpty)
            Wrap(
              spacing: 18,
              runSpacing: 8,
              children: [
                for (final carrier in _carriers) _carrier(context, carrier),
              ],
            ),
          if (expanded && !hasDetails) Text('${l.panelHistory} · ${l.noData}'),
          if (expanded && hasDetails) ...[
            for (final key in ['cpu', 'mem'])
              _History(samples: load, field: key, unit: '%'),
            for (final key in _carriers)
              _History(samples: latency, field: key, unit: 'ms'),
            if (load.isEmpty && latency.isEmpty)
              _History(samples: slots, field: 'uptime_pct', unit: '%'),
          ],
        ],
      ),
      actions: [
        if (hasDetails && toggle != null)
          TextButton(
            onPressed: toggle,
            child: Text(expanded ? l.close : l.panelHistory),
          ),
      ],
    );
  }

  Widget _carrier(BuildContext context, String key) {
    final l = context.appLocalizations;
    final sample = panelMap(node.probes[key]);
    final loss = _measurement(sample['loss']);
    final ms = node.metric(key);
    final value = ms != null
        ? '${ms.round()} ms'
        : loss == 100
        ? l.timeout
        : '—';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${key.toUpperCase()}  $value',
          style: AppTextStyle.subheadline.of(context, emphasized: true),
        ),
        if (sample['city'] case final String city)
          Text(city, style: AppTextStyle.footnote.of(context)),
        if (loss != null && loss > 0)
          Text(
            '${l.panelLoss} $loss%',
            style: AppTextStyle.footnote
                .of(context)
                .copyWith(color: context.colorScheme.error),
          ),
      ],
    );
  }
}

class _HealthStrip extends StatefulWidget {
  const _HealthStrip({super.key, required this.slots});
  final List<PanelData> slots;
  @override
  State<_HealthStrip> createState() => _HealthStripState();
}

class _HealthStripState extends State<_HealthStrip> {
  int? _index;
  @override
  Widget build(BuildContext context) {
    final colors = context.colorScheme;
    final l = context.appLocalizations;
    final slots = widget.slots;
    final index = _index?.clamp(0, slots.length - 1);
    final selected = index == null ? null : slots[index];
    final detail = selected == null
        ? null
        : [
            _clock(selected['t']),
            if (selected['uptime_pct'] == null)
              l.noData
            else
              '${selected['uptime_pct']}%',
            if (selected['avg_cpu'] != null) 'CPU ${selected['avg_cpu']}%',
            if (selected['max_online'] != null)
              '${l.panelOnline} ${selected['max_online']}',
          ].join('   ·   ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          label: [l.panelAvailability, ?detail].join('  '),
          onIncrease: () => setState(
            () => _index = math.min(slots.length - 1, (index ?? -1) + 1),
          ),
          onDecrease: () =>
              setState(() => _index = math.max(0, (index ?? slots.length) - 1)),
          child: LayoutBuilder(
            builder: (_, constraints) {
              void select(Offset point) {
                if (constraints.maxWidth <= 0) return;
                final next = (point.dx / constraints.maxWidth * slots.length)
                    .floor()
                    .clamp(0, slots.length - 1);
                if (next != _index) setState(() => _index = next);
              }

              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapUp: (event) => select(event.localPosition),
                onHorizontalDragUpdate: (event) => select(event.localPosition),
                child: CustomPaint(
                  size: Size(constraints.maxWidth, 32),
                  painter: _HealthPainter([
                    for (final slot in slots)
                      switch (_measurement(slot['uptime_pct'])) {
                        null => colors.onSurfaceVariant.withValues(alpha: 0.25),
                        >= 95 => colors.successFill,
                        >= 50 => colors.warningFill,
                        _ => colors.errorFill,
                      },
                  ], index),
                ),
              );
            },
          ),
        ),
        if (detail != null)
          Text(detail, style: AppTextStyle.footnote.of(context)),
      ],
    );
  }
}

class _HealthPainter extends CustomPainter {
  const _HealthPainter(this.colors, this.selected);
  final List<Color> colors;
  final int? selected;
  @override
  void paint(Canvas canvas, Size size) {
    final step = size.width / colors.length;
    final paint = Paint();
    final shape = AppShape.all(2);
    for (final (i, color) in colors.indexed) {
      final rect = Rect.fromCenter(
        center: Offset((i + 0.5) * step, size.height / 2),
        width: math.max(step * 0.7, step - 2),
        height: i == selected ? 28 : 18,
      );
      canvas.drawPath(shape.getOuterPath(rect), paint..color = color);
    }
  }

  @override
  bool shouldRepaint(_HealthPainter oldDelegate) =>
      selected != oldDelegate.selected || colors != oldDelegate.colors;
}

class _History extends StatelessWidget {
  const _History({
    required this.samples,
    required this.field,
    required this.unit,
  });
  final List<PanelData> samples;
  final String field;
  final String unit;

  @override
  Widget build(BuildContext context) {
    final values = [
      for (final s in samples) _measurement(s[field])?.toDouble(),
    ];
    final recorded = values.nonNulls.toList();
    if (recorded.isEmpty) return const SizedBox.shrink();
    final label = field == 'uptime_pct'
        ? context.appLocalizations.panelAvailability
        : field.toUpperCase();
    final top = unit == '%' ? 100.0 : math.max(1.0, recorded.reduce(math.max));
    final color = context.colorScheme.primary;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 4,
      children: [
        Text(
          '$label   ${recorded.reduce(math.min)}–${recorded.reduce(math.max)} $unit   ·   ${_clock(samples.first['t'])}–${_clock(samples.last['t'])}',
          style: AppTextStyle.footnote.of(context),
        ),
        SizedBox(
          height: 40,
          child: CustomPaint(painter: _TrendPainter(values, top, color)),
        ),
      ],
    );
  }
}

class _TrendPainter extends CustomPainter {
  const _TrendPainter(this.values, this.scale, this.color);
  final List<double?> values;
  final double scale;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2;
    Offset? last;
    for (final (i, v) in values.indexed) {
      if (v == null) {
        last = null;
        continue;
      }
      final x = values.length == 1 ? 0.5 : i / (values.length - 1);
      final point = Offset(
        2 + x * (size.width - 4),
        2 + (1 - (v / scale).clamp(0, 1)) * (size.height - 4),
      );
      if (last != null) canvas.drawLine(last, point, paint);
      canvas.drawCircle(point, 1.5, paint);
      last = point;
    }
  }

  @override
  bool shouldRepaint(_TrendPainter oldDelegate) =>
      values != oldDelegate.values ||
      scale != oldDelegate.scale ||
      color != oldDelegate.color;
}
