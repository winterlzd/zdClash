part of 'panel.dart';

String _latency(PanelData telemetry) {
  final latency = panelMap(telemetry['cn_latency']);
  return [
    for (final carrier in ['ct', 'cu', 'cm'])
      if (panelMap(latency[carrier])['ms'] case final ms?)
        '${carrier.toUpperCase()} $ms ms',
  ].join('   ');
}

class PanelOverview {
  const PanelOverview._(
    this.nodes,
    this.telemetry,
    this.days,
    this.tokens,
    this.cards,
    this.wallpaper,
  );

  final List<PanelData> nodes;
  final PanelData telemetry;
  final Map<String, num> days;
  final PanelData tokens;
  final num cards;
  final Uri? wallpaper;

  static Future<PanelOverview> load(Xboard api) async {
    Future<dynamic> optional(String endpoint, [Map<String, String>? query]) =>
        api.get(endpoint, query).catchError((Object _) => null);
    final values = await Future.wait([
      optional('server/fetch'),
      optional('server/telemetry'),
      api
          .get('stat/traffic-history', {'days': '30'})
          .catchError(
            (Object error) =>
                error is PanelExpired ? null : optional('stat/getTrafficLog'),
          ),
      optional('sub-tokens'),
      optional('reset-cards'),
      optional('wallpaper'),
    ]);
    final days = <String, num>{};
    for (final row in panelRows(values[2])) {
      final day = _date(row['record_at']);
      final size = panelNumber(row['u']) + panelNumber(row['d']);
      days[day] = (days[day] ?? 0) + size;
    }
    final url = Uri.tryParse('${panelMap(values[5])['wallpaper_url']}');
    return PanelOverview._(
      panelRows(values[0]),
      panelMap(values[1]),
      days,
      panelMap(panelMap(values[3])['summary']),
      panelNumber(panelMap(values[4])['available_count']),
      url != null &&
              url.scheme == 'https' &&
              url.host.isNotEmpty &&
              url.userInfo.isEmpty
          ? url
          : null,
    );
  }

  Widget _health(AppLocalizations l, _Go go) {
    final online = nodes.where((n) => _on(n['is_online'])).length;
    return _Box(
      '${l.panelServers}    $online / ${nodes.length}',
      detail: nodes.isEmpty ? l.noData : null,
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          for (final node in nodes.take(3))
            Wrap(
              spacing: 12,
              children: [
                Text(
                  '${node['name']}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(_latency(panelMap(telemetry['${node['id']}']))),
              ],
            ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => go(_Page.servers), child: Text(l.view)),
      ],
    );
  }

  Widget _trend(BuildContext context, _Go go) {
    final l = context.appLocalizations;
    final now = DateTime.now();
    final samples = [
      for (var i = 29; i >= 0; i--)
        days[DateTime(
              now.year,
              now.month,
              now.day - i,
            ).toString().substring(0, 10)] ??
            0,
    ];
    final peak = samples.fold<num>(1, math.max);
    final total = samples.fold<num>(0, (a, b) => a + b);
    final color = context.colorScheme.primary;
    return _Box(
      '${l.trafficUsage}   ·   ${l.usageDay} × 30',
      detail: days.isEmpty ? l.noData : _bytes(total),
      content: SizedBox(
        height: 72,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          spacing: 2,
          children: [
            for (final sample in samples)
              Expanded(
                child: Container(
                  height: 2 + 70 * sample / peak,
                  decoration: ShapeDecoration(
                    color: sample > 0
                        ? color
                        : context.colorScheme.onSurfaceVariant,
                    shape: AppShape.all(3),
                  ),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => go(_Page.traffic),
          child: Text(l.panelTraffic),
        ),
      ],
    );
  }

  Widget _summary(AppLocalizations l, _Go go, List<dynamic> stats) => _Box(
    '${l.panelTokens}   ${tokens['active_count'] ?? 0} / ${tokens['total_count'] ?? 0}',
    detail: '${l.usedTraffic}   ${_bytes(tokens['sub_used_bytes'])}',
    actions: [
      TextButton(
        onPressed: () => go(_Page.profile),
        child: Text(l.panelProfile),
      ),
      TextButton(
        onPressed: () => go(_Page.cards),
        child: Text('${l.panelCards}  $cards'),
      ),
      if (stats.length >= 2) ...[
        TextButton(
          onPressed: () => go(_Page.orders),
          child: Text('${l.panelOrders}  ${stats[0]}'),
        ),
        TextButton(
          onPressed: () => go(_Page.tickets),
          child: Text('${l.panelTickets}  ${stats[1]}'),
        ),
      ],
    ],
  );
}
