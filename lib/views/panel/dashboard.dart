part of 'panel.dart';

class _Dashboard extends ConsumerWidget {
  const _Dashboard({required this.account, required this.go});
  final PanelAccount account;
  final _Go go;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ready = ref.watch(currentProfileProvider.select((p) => p != null));
    final l = context.appLocalizations;
    return LayoutBuilder(
      builder: (context, box) {
        final wide =
            box.maxWidth >= 800 * MediaQuery.textScalerOf(context).scale(1);
        Widget pair(Widget first, Widget second, {int span = 1}) => wide
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 14,
                children: [
                  Expanded(flex: span, child: first),
                  Expanded(child: second),
                ],
              )
            : Column(
                spacing: 14,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [first, second],
              );
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 24),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1320),
              child: Column(
                spacing: 14,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  pair(
                    _Subscription(account: account, go: go),
                    Column(
                      spacing: 12,
                      children: [
                        if (ready) const RepaintBoundary(child: StatusCard()),
                        if (ready)
                          const ConnectionStatsCard(connectionsOnly: true),
                        _Box(
                          l.tailnetThisDevice,
                          actions: [
                            FilledButton.icon(
                              icon: const GlyphIcon(AppGlyphs.proxies, fill: 1),
                              label: Text(l.panelNodes),
                              onPressed: ready ? () => go(_Page.proxies) : null,
                            ),
                            TextButton(
                              onPressed: () => go(_Page.clients),
                              child: Text(l.panelClients),
                            ),
                          ],
                        ),
                      ],
                    ),
                    span: box.maxWidth >= 1060 ? 2 : 1,
                  ),
                  if (account.overview case final overview?)
                    FutureBuilder<PanelOverview>(
                      future: overview,
                      builder: (context, snapshot) {
                        final data = snapshot.data;
                        if (snapshot.hasError) return const SizedBox.shrink();
                        if (data == null) {
                          return const LinearProgressIndicator();
                        }
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          spacing: 14,
                          children: [
                            pair(data._health(l, go), data._trend(context, go)),
                            data._summary(l, go, account.stats),
                          ],
                        );
                      },
                    ),
                  if (ready) ...[
                    pair(
                      const RepaintBoundary(child: NetworkSpeedCard()),
                      const RepaintBoundary(child: UsageTodayCard()),
                    ),
                    pair(const OutboundModeCard(), const ProxyGroupsCard()),
                    pair(
                      const RepaintBoundary(child: ServiceStatusCard()),
                      const RepaintBoundary(child: MemoryInfo()),
                    ),
                  ],
                  _Box(
                    l.panelSupport,
                    actions: [
                      for (final p in [
                        _Page.docs,
                        _Page.tickets,
                        _Page.assistant,
                        _Page.profile,
                      ])
                        TextButton(
                          onPressed: () => go(p),
                          child: Text(p.item(l).$1),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _Subscription extends StatelessWidget {
  const _Subscription({required this.account, required this.go});
  final PanelAccount account;
  final _Go go;

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final sub = account.subscription;
    final plan = panelMap(sub['plan'])['name'];
    final reset = panelNumber(sub['reset_day']);
    final expiry = panelNumber(sub['expired_at']);
    final expired =
        expiry > 0 && expiry * 1000 <= DateTime.now().millisecondsSinceEpoch;
    final colors = context.colorScheme;
    return Card(
      inert: true,
      padding: const EdgeInsets.all(20),
      child: Column(
        spacing: 14,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 14,
            runSpacing: 6,
            children: [
              Text(
                '${plan ?? l.panelNoPlan}',
                style: AppTextStyle.subheadline
                    .of(context, emphasized: true)
                    .copyWith(color: colors.primary),
              ),
              if (plan != null)
                Text(
                  expired ? l.panelExpired : l.panelActive,
                  style: TextStyle(
                    color: expired ? colors.error : colors.primary,
                  ),
                ),
              if (reset > 0) Text('${l.panelReset}  $reset'),
            ],
          ),
          Text(
            l.panelBrand,
            style: AppTextStyle.title1.of(context, emphasized: true),
          ),
          Text(
            [
              account.email,
              '${l.panelBalance} ${_money(account.user['balance'])}',
              if (plan != null)
                '${l.expireTime} ${expiry > 0 ? _date(expiry) : l.infiniteTime}',
              if (panelNumber(sub['device_limit']) > 0)
                '${l.meshDevices} × ${sub['device_limit']}',
              if (panelNumber(sub['speed_limit']) > 0)
                '${sub['speed_limit']} Mbps',
            ].join('   ·   '),
            style: AppTextStyle.subheadline.of(context),
          ),
          Wrap(
            spacing: 8,
            children: [
              FilledButton(
                onPressed: () => go(_Page.plans),
                child: Text(plan == null ? l.panelPlans : l.panelRenew),
              ),
              TextButton(
                onPressed: () => go(_Page.servers),
                child: Text(l.panelServers),
              ),
              TextButton(
                onPressed: () => go(_Page.orders),
                child: Text(l.panelOrders),
              ),
            ],
          ),
          _traffic(context, sub, reset),
          if (account.link case final link?) _share(l, link),
        ],
      ),
    );
  }

  Widget _traffic(BuildContext context, PanelData sub, num reset) {
    final l = context.appLocalizations;
    final used = panelNumber(sub['u']) + panelNumber(sub['d']);
    final total = panelNumber(sub['transfer_enable']);
    final remain = math.max(0, total - used);
    return Card(
      inert: true,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          Text(
            '${l.usedTraffic}   ${_bytes(used)} / ${_bytes(total)}',
            style: AppTextStyle.headline.of(context),
          ),
          LinearProgressIndicator(
            value: total <= 0 ? 0 : (used / total).clamp(0, 1),
          ),
          Text(
            '${l.panelRemaining}  ${_bytes(remain)}${reset > 0 ? '   ·   ${l.panelDaily} ${_bytes(remain / reset)}' : ''}',
          ),
          Text('↑ ${_bytes(sub['u'])}     ↓ ${_bytes(sub['d'])}'),
          Wrap(
            children: [
              TextButton(
                onPressed: () => go(_Page.cards),
                child: Text(l.panelCards),
              ),
              TextButton(
                onPressed: () => go(_Page.traffic),
                child: Text(l.panelTraffic),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _share(AppLocalizations l, String link) => Wrap(
    spacing: 8,
    children: [
      TextButton.icon(
        icon: const GlyphIcon(AppGlyphs.copy),
        onPressed: () => dialogs.copy(link),
        label: Text(l.copyLink),
      ),
      TextButton.icon(
        icon: const GlyphIcon(AppGlyphs.qrCode),
        onPressed: () => dialogs.showQrCode(
          title: l.subscriptionInfo,
          data: link,
          message: l.panelSecurity,
        ),
        label: Text(l.qrcode),
      ),
    ],
  );
}
