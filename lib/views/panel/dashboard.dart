part of 'panel.dart';

class _Dashboard extends ConsumerWidget {
  const _Dashboard({
    required this.account,
    required this.go,
    required this.select,
  });
  final ValueChanged<int?>? select;
  final PanelAccount account;
  final _Go go;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ready = ref.watch(currentProfileProvider.select((p) => p != null));
    final l = context.appLocalizations;
    final subscription = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 14,
      children: [
        _Subscription(account: account, go: go),
        if (account.subscriptions case final subscriptions?)
          _SubscriptionPicker(
            subscriptions: subscriptions,
            select: select,
            manage: () => go(_Page.profile),
          ),
      ],
    );
    const speed = RepaintBoundary(child: NetworkSpeedCard());
    const usage = RepaintBoundary(child: UsageTodayCard());
    return LayoutBuilder(
      builder: (context, box) {
        final wide =
            box.maxWidth >= 800 * MediaQuery.textScalerOf(context).scale(1);
        Widget pair(Widget first, Widget second) => wide
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 14,
                children: [
                  Expanded(child: first),
                  Expanded(child: second),
                ],
              )
            : Column(
                spacing: 14,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [first, second],
              );
        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(16, 10, 16, 24 + context.bottomInset),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1320),
              child: Column(
                spacing: 14,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (ready && wide)
                    pair(
                      const RepaintBoundary(child: StatusCard()),
                      const ConnectionStatsCard(connectionsOnly: true),
                    )
                  else if (ready)
                    const RepaintBoundary(child: StatusCard()),
                  if (ready && wide)
                    pair(
                      subscription,
                      const Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: 14,
                        children: [speed, usage],
                      ),
                    )
                  else
                    subscription,
                  if (ready && !wide)
                    const ConnectionStatsCard(connectionsOnly: true),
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
                    if (!wide) pair(speed, usage),
                    pair(const OutboundModeCard(), const ProxyGroupsCard()),
                    pair(
                      const RepaintBoundary(child: ServiceStatusCard()),
                      const RepaintBoundary(
                        child: MemoryInfo(summaryOnly: true),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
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
  const _Subscription({required this.account, required this.go});
  final PanelAccount account;
  final _Go go;

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    if (account.localProfile case final profile?) {
      final expiry = profile.subscriptionInfo?.expire ?? 0;
      return _Box(
        l.panelDashboardName,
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
              if (account.subscriptions?.unavailable == true)
                Text(l.panelUnavailable, style: TextStyle(color: colors.error))
              else if (plan != null)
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
            l.panelDashboardName,
            style: AppTextStyle.title2.of(context, emphasized: true),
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
          Text(
            '${l.usedTraffic}   ${_bytes(used)} / ${shared ? l.panelShared : _bytes(total)}',
            style: AppTextStyle.headline.of(context),
          ),
          LinearProgressIndicator(
            value: total <= 0
                ? 0
                : ((shared ? total - remain : used) / total).clamp(0, 1),
          ),
          Text(
            '${l.panelRemaining}  ${_bytes(remain)}${reset > 0 ? '   ·   ${l.panelDaily} ${_bytes(remain / reset)}' : ''}',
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
