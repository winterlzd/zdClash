part of 'tailscale.dart';

typedef _Rates = ({int rx, int tx});

class _TrafficSamples extends ValueNotifier<_Sample?> {
  _TrafficSamples(this.node) : super(null);

  final (String, String?) node;
  bool closed = false;

  @override
  void dispose() {
    closed = true;
    super.dispose();
  }
}

class _Sample {
  _Sample(MeshStatus status, _Sample? last) {
    var rx = 0, tx = 0, down = 0, up = 0;
    for (final peer in status.peers) {
      if (peer.sampledAt == 0) continue;
      peers[peer.id] = peer;
      rx += peer.rx;
      tx += peer.tx;
      final before = last?.peers[peer.id];
      final elapsed = peer.sampledAt - (before?.sampledAt ?? 0);
      if (before == null ||
          before.publicKey != peer.publicKey ||
          elapsed <= 0 ||
          peer.rx < before.rx ||
          peer.tx < before.tx) {
        continue;
      }
      final rate = (
        rx: ((peer.rx - before.rx) * 1000 / elapsed).round(),
        tx: ((peer.tx - before.tx) * 1000 / elapsed).round(),
      );
      rates[peer.id] = rate;
      down += rate.rx;
      up += rate.tx;
    }
    total = peers.isEmpty ? null : (rx: rx, tx: tx);
    speed = rates.isEmpty ? null : (rx: down, tx: up);
  }

  final peers = <String, MeshPeer>{};
  final rates = <String, _Rates>{};
  late final _Rates? total;
  late final _Rates? speed;
}

class _Connected extends ConsumerStatefulWidget {
  const _Connected(this.status, {super.key});
  final MeshStatus status;

  @override
  ConsumerState<_Connected> createState() => _ConnectedState();
}

class _ConnectedState extends ConsumerState<_Connected>
    with
        WidgetsBindingObserver,
        ActivePollingMixin<_Connected>,
        RouteMotionHoldMixin<_Connected> {
  late final _samples = _TrafficSamples(widget.status.localNode);

  @override
  Duration get pollInterval => const Duration(seconds: 2);

  @override
  bool get canPoll => super.canPoll && widget.status.peers.isNotEmpty;

  @override
  void didUpdateWidget(_Connected oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.status.peers.isEmpty != widget.status.peers.isEmpty) {
      restartPolling();
    }
  }

  @override
  void didStartPolling() => _samples.value = null;

  @override
  Future<void> poll(PollGuard isCurrent) async {
    final expected = widget.status;
    _Sample? sample;
    try {
      final status = await ref.read(coreHandlerProvider).api.tailnetStatus();
      if (!isCurrent()) return;
      if (status.state == MeshState.running &&
          status.localNode == expected.localNode) {
        sample = _Sample(status, _samples.value);
      }
    } catch (_) {
      if (!isCurrent()) return;
    }
    updateWhenRouteSettled(() {
      if (isCurrent() && identical(expected, widget.status)) {
        _samples.value = sample;
      }
    });
  }

  @override
  void dispose() {
    _samples.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final status = widget.status;
    final managed = ref.watch(
      tailscaleSettingProvider.select((s) => s.managed),
    );
    return ListTextScope(
      scale: ListTextScale.compact,
      child: ArrivalCacheExtentBuilder(
        builder: (cache) => CustomScrollView(
          scrollCacheExtent: cache,
          slivers: [
            SliverPadding(
              padding: context.listInsets.page(
                top: context.contentTopPadding,
                bottom: context.listInsets.margin + context.bottomInset,
              ),
              sliver: SliverMainAxisGroup(
                slivers: [
                  SliverToBoxAdapter(
                    child: _Summary(status, _samples, managed: managed),
                  ),
                  _TailnetDevices(status, _samples),
                  SliverToBoxAdapter(
                    child: generateSection(
                      items: [
                        if (managed)
                          const _ManageDevicesItem()
                        else
                          ListItem(
                            title: Text(
                              context.appLocalizations.tailnetDevicesAdmin,
                            ),
                            trailing: const GlyphIcon(AppGlyphs.link),
                            onTap: () => dialogs.openUrl(
                              'https://login.tailscale.com/admin/machines',
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Totals extends StatelessWidget {
  const _Totals(this.status, this.samples);
  final MeshStatus status;
  final ValueNotifier<_Sample?> samples;

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final colors = context.colorScheme;
    return Card(
      shape: AppShape.all(AppCorner.listGroup),
      padding: LargeCardInsets.narrow,
      child: Column(
        spacing: 10,
        children: [
          Row(
            spacing: 8,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: RecordLabel(
                  label: l.connected,
                  tone: RecordTone.success,
                ),
              ),
              if (status.name.isNotEmpty)
                Expanded(
                  child: Text(
                    status.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyle.headline.of(context),
                  ),
                ),
              Flexible(
                flex: 2,
                child: Text(
                  l.onlineOfTotal(status.onlineCount, status.peers.length),
                  style: context.listCaptionStyle,
                  textAlign: TextAlign.end,
                ),
              ),
            ],
          ),
          RepaintBoundary(
            child: ValueListenableBuilder(
              valueListenable: samples,
              builder: (context, sample, _) {
                final total = status.peers.isEmpty
                    ? (rx: 0, tx: 0)
                    : sample?.total;
                return Row(
                  spacing: 8,
                  children: [
                    for (final (label, bytes, rate, dot) in [
                      (
                        l.tailnetReceive,
                        total?.rx,
                        sample?.speed?.rx,
                        colors.primary,
                      ),
                      (
                        l.tailnetSend,
                        total?.tx,
                        sample?.speed?.tx,
                        DashboardColors.of(context).series2,
                      ),
                    ])
                      Expanded(
                        child: FigureCard(
                          label: label,
                          dot: dot,
                          figure: bytes == null ? '—' : dashboardTraffic(bytes),
                          below: [
                            if (rate != null)
                              Text(
                                '${dashboardTraffic(rate)}/s',
                                style: context.listCaptionStyle.toTabular,
                              ),
                          ],
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
