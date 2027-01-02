part of 'panel.dart';

const _dashboardGap = 14.0;

class _RouteMonitor extends ConsumerWidget {
  const _RouteMonitor({required this.wide, required this.child});
  final bool wide;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final key = '${_Layout._prefix(wide)}${_Module.routeMap.name}';
    final hidden = ref.watch(
      appSettingProvider.select((s) => s.panelHidden.contains(key)),
    );
    if (!hidden) {
      ref.watch(routeSessionProvider.select((_) => true));
    }
    return child;
  }
}

class _Dashboard extends ConsumerWidget {
  const _Dashboard({
    required this.host,
    required this.wide,
    required this.editing,
    required this.onDone,
    required this.account,
    required this.go,
    required this.select,
  });
  final bool wide;
  final bool editing;
  final String host;
  final VoidCallback onDone;
  final ValueChanged<int?>? select;
  final PanelAccount account;
  final _Go go;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ready = ref.watch(currentProfileProvider.select((p) => p != null));
    final layout = _Layout(ref, wide);
    return FutureBuilder<PanelOverview>(
      future: account.overview,
      builder: (context, snapshot) {
        final l = context.appLocalizations;
        final overview = account.overview == null ? null : snapshot.data;
        final cards = <_Module, Widget>{
          _Module.subscription: _Subscription(
            account: account,
            go: go,
            title: panelHosts.contains(host) ? l.panelDashboardName : host,
          ),
          if (account.subscriptions case final subscriptions?)
            _Module.picker: _SubscriptionPicker(
              subscriptions: subscriptions,
              select: select,
              manage: () => go(_Page.profile),
            ),
          if (ready) ...{
            _Module.routeMap: RouteMapCard(
              editing: editing,
              fade: !wide && layout.order.first == _Module.routeMap,
              includeOverview: account.subscriptions?.id == null,
              hints: {
                for (final node in overview?.nodes ?? const <PanelData>[])
                  if (node['name'] case final String name)
                    name.trim(): [
                      if (node['country_code'] case final String code) code,
                      if (node['region_code'] case final String code) code,
                      if (node['tags'] case final List tags)
                        ...tags.whereType<String>(),
                    ],
              },
              badges: {
                for (final row in panelRows(
                  account.subscriptions?.token?['region_badges'],
                ))
                  '${row['code']}'.toUpperCase(),
              },
            ),
            _Module.status: const StatusCard(),
            if (system.isDesktop)
              _Module.networkTakeover: const _NetworkTakeover(),
            _Module.connections: const ConnectionStatsCard(
              connectionsOnly: true,
            ),
            _Module.speed: const NetworkSpeedCard(),
            _Module.usage: const UsageTodayCard(),
            _Module.mode: const OutboundModeCard(),
            _Module.groups: const ProxyGroupsCard(),
            _Module.services: const ServiceStatusCard(),
            _Module.memory: const MemoryInfo(summaryOnly: true),
          },
          if (overview != null) ...{
            _Module.nodes: overview._health(l, go),
            _Module.trend: overview._trend(context, go),
            _Module.tokens: overview._summary(l, go, account.stats),
          },
        };
        return LayoutBuilder(
          builder: (context, box) => _cards(
            context,
            box.maxHeight,
            ref,
            layout,
            cards,
            snapshot.connectionState == ConnectionState.waiting &&
                overview == null,
          ),
        );
      },
    );
  }

  Widget _cards(
    BuildContext context,
    double height,
    WidgetRef ref,
    _Layout layout,
    Map<_Module, Widget> cards,
    bool loading,
  ) {
    final visible = [
      for (final item in layout.order)
        if (item == _Module.divider ||
            (cards.containsKey(item) && layout.shown(item)))
          item,
    ];
    final split = visible.indexOf(_Module.divider);
    final columns =
        wide && (editing || (split > 0 && split < visible.length - 1));
    if (!columns) visible.remove(_Module.divider);
    final l = context.appLocalizations;
    final padding = EdgeInsets.fromLTRB(16, 10, 16, 24 + context.bottomInset);
    final firstPage =
        !wide &&
        !editing &&
        visible.length > 2 &&
        visible[0] == _Module.routeMap &&
        visible[1] == _Module.status;
    final controls = firstPage && visible[2] == _Module.networkTakeover;
    final leading = firstPage
        ? visible.take(controls ? 3 : 2).toList()
        : const <_Module>[];
    if (firstPage) visible.removeRange(0, leading.length);
    return SingleChildScrollView(
      padding:
          padding - DashboardEditBadge.room.resolve(Directionality.of(context)),
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: (columns ? 1200 : 640) + DashboardEditBadge.overhang,
          ),
          child: Column(
            spacing: 12,
            children: [
              if (loading) const LinearProgressIndicator(),
              if (firstPage)
                Padding(
                  padding: DashboardEditBadge.room,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: math.max(0, height - padding.vertical),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: _dashboardGap,
                      children: [
                        for (final item in leading)
                          RepaintBoundary(child: cards[item]),
                        Center(
                          child: GlyphIcon(
                            AppGlyphs.chevronDown,
                            size: 18,
                            color: context.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              DashboardCardFlow<_Module>(
                key: ValueKey(wide),
                widgets: visible,
                available: cards.keys,
                divider: columns ? _Module.divider : null,
                gap: _dashboardGap,
                editing: editing,
                revealPadding: padding,
                cardBuilder: (item, {required editing}) =>
                    RepaintBoundary(child: cards[item]),
                removable: (item) => !item.required,
                label: (item) => item.label(l),
                addRow: (item, add) => DashboardAddRow(
                  label: item.label(l),
                  glyph: item.glyph,
                  onAdd: add,
                ),
                settings: (item) =>
                    item == _Module.status ? const StatusSettingsBadge() : null,
                onDone: onDone,
                onChanged: (shown) => layout.save(ref, cards.keys, shown),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NetworkTakeover extends StatelessWidget {
  const _NetworkTakeover();

  @override
  Widget build(BuildContext context) {
    final scale = math.max(1.0, MediaQuery.textScalerOf(context).scale(1));
    final density = DashboardDensity.of(ViewScope.sizeOf(context) / scale);
    if (!density.isDesktop) return const NetworkTakeoverCard();
    return DashboardDensityScope(
      density: density,
      scale: scale,
      child: SizedBox(
        height: DashboardRowHeights(density, scale).control,
        child: DashboardWidget.networkTakeover.gridCard(gap: _dashboardGap),
      ),
    );
  }
}

class _SubscriptionPicker extends StatelessWidget {
  const _SubscriptionPicker({
    required this.subscriptions,
    required this.select,
    required this.manage,
  });
  final PanelSubscriptions subscriptions;
  final ValueChanged<int?>? select;
  final VoidCallback manage;

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final token = subscriptions.token;
    final regions = panelRows(
      token?['region_badges'],
    ).map((r) => '${r['flag'] ?? ''} ${r['label'] ?? r['code']}').join(' · ');
    final label = subscriptions.unavailable
        ? l.panelUnavailable
        : token?['name']?.toString() ?? l.panelMain;
    return PopupAnchor(
      targetBuilder: (open) => Card(
        inert: true,
        padding: EdgeInsets.zero,
        child: ListItem(
          leading: const GlyphIcon(AppGlyphs.link),
          title: Text(l.panelSubProxy),
          subtitle: Text([label, if (regions.isNotEmpty) regions].join(' · ')),
          trailing: const GlyphIcon(AppGlyphs.chevronDown, size: 18),
          onTap: select == null ? null : open,
        ),
      ),
      popupBuilder: (_) => PopupMenu(
        items: [
          for (final id in <int?>[null, ...subscriptions.choices.keys])
            PopupMenuItem(
              label: id == null
                  ? l.panelMain
                  : '${subscriptions.choices[id]!['name']}',
              checked: id == subscriptions.id,
              onPressed: () {
                if (context.mounted && subscriptions.id != id) select?.call(id);
              },
            ),
          PopupMenuItem(
            label: l.panelTokens,
            section: const PopupMenuSection(),
            glyph: AppGlyphs.settings,
            onPressed: manage,
          ),
        ],
      ),
    );
  }
}

class _Subscription extends StatelessWidget {
  const _Subscription({
    required this.account,
    required this.go,
    required this.title,
  });
  final String title;
  final PanelAccount account;
  final _Go go;

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    if (account.localProfile case final profile?) {
      final expiry = profile.subscriptionInfo?.expire ?? 0;
      return _Box(
        title,
        detail: [
          l.local,
          if (profile.lastUpdateDate case final updated?)
            '${l.lastUpdated} ${_date(updated.millisecondsSinceEpoch ~/ 1000)}',
          if (expiry > 0) '${l.expireTime} ${_date(expiry)}',
        ].join('   ·   '),
      );
    }
    final sub = account.subscription;
    final plan = panelMap(sub['plan'])['name'];
    final reset = panelNumber(sub['reset_day']);
    final expiry = panelNumber(sub['expired_at']);
    final expired =
        expiry > 0 && expiry * 1000 <= DateTime.now().millisecondsSinceEpoch;
    final colors = context.colorScheme;
    return Card(
      inert: true,
      padding: const EdgeInsets.all(16),
      child: Column(
        spacing: 8,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: AppTextStyle.title2.of(context, emphasized: true)),
          Text(
            account.email,
            style: AppTextStyle.subheadline
                .of(context)
                .copyWith(color: colors.onSurfaceVariant),
          ),
          const SizedBox(height: 2),
          Wrap(
            spacing: 12,
            runSpacing: 6,
            children: [
              Text(
                '${plan ?? l.panelNoPlan}',
                style: AppTextStyle.subheadline
                    .of(context, emphasized: true)
                    .copyWith(color: colors.primary),
              ),
              if (account.subscriptions?.unavailable == true)
                Text(l.panelUnavailable, style: TextStyle(color: colors.error))
              else if (plan != null)
                Text(
                  expired ? l.panelExpired : l.panelActive,
                  style: TextStyle(
                    color: expired ? colors.error : colors.primary,
                  ),
                ),
            ],
          ),
          Wrap(
            spacing: 24,
            runSpacing: 10,
            children: [
              _Metric(l.panelBalance, _money(account.user['balance'])),
              if (plan != null)
                _Metric(
                  l.expireTime,
                  expiry > 0 ? _date(expiry) : l.infiniteTime,
                ),
              if (reset > 0) _Metric(l.panelReset, '$reset'),
              if (panelNumber(sub['device_limit']) > 0)
                _Metric(l.meshDevices, '${sub['device_limit']}'),
              if (panelNumber(sub['speed_limit']) > 0)
                _Metric(l.networkSpeed, '${sub['speed_limit']} Mbps'),
            ],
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
          if (account.subscriptions?.unavailable != true)
            _traffic(context, sub, reset),
          if (account.link case final link?) _share(l, link),
        ],
      ),
    );
  }

  Widget _traffic(BuildContext context, PanelData sub, num reset) {
    final l = context.appLocalizations;
    final subscriptions = account.subscriptions;
    final used =
        subscriptions?.used ?? panelNumber(sub['u']) + panelNumber(sub['d']);
    final shared = subscriptions?.shared ?? false;
    final total = panelNumber(sub['transfer_enable']);
    final remain = subscriptions?.remaining ?? math.max(0, total - used);
    return Card(
      inert: true,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 12,
            children: [
              Text(l.usedTraffic, style: AppTextStyle.headline.of(context)),
              Text(
                '${_bytes(used)} / ${shared ? l.panelShared : _bytes(total)}',
                style: AppTextStyle.headline.of(context),
              ),
            ],
          ),
          LinearProgressIndicator(
            value: total <= 0
                ? 0
                : ((shared ? total - remain : used) / total).clamp(0, 1),
          ),
          Wrap(
            spacing: 24,
            runSpacing: 8,
            children: [
              _Metric(l.panelRemaining, _bytes(remain)),
              if (reset > 0) _Metric(l.panelDaily, _bytes(remain / reset)),
            ],
          ),
          if (subscriptions?.token == null ||
              subscriptions?.token?['u'] != null &&
                  subscriptions?.token?['d'] != null)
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
