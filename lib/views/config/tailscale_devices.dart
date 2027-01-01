part of 'tailscale.dart';

const _pingTimeout = Duration(seconds: 5);

DateTime _time(int millis) => DateTime.fromMillisecondsSinceEpoch(millis);

class _TailnetDevices extends StatelessWidget {
  const _TailnetDevices(this.status, this.samples);
  final MeshStatus status;
  final _TrafficSamples samples;

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final names = {
      for (final peer in status.peers) peer.id: status.nameOf(peer),
    };
    final peers = [...status.peers]
      ..sort((a, b) {
        final order = names[a.id]!.toLowerCase().compareTo(
          names[b.id]!.toLowerCase(),
        );
        return order != 0 ? order : a.id.compareTo(b.id);
      });
    if (peers.isEmpty) {
      return SliverToBoxAdapter(
        child: generateSection(
          title: l.meshDevices,
          items: [ListItem(title: Text(l.tailnetEmpty))],
        ),
      );
    }
    final online = peers.where((p) => p.online).toList();
    final offline = peers.where((p) => !p.online).toList();
    Widget row(MeshPeer peer) => _PeerItem(
      peer: peer,
      name: names[peer.id]!,
      isExit: peer.id == status.exitNode,
      samples: samples,
      key: ValueKey(peer.id),
    );
    return SliverMainAxisGroup(
      slivers: [
        generateSliverSection(
          title: l.onlineDevices(online.length),
          items: online,
          itemBuilder: row,
        ),
        generateSliverSection(
          title: l.offlineDevices(offline.length),
          items: offline,
          itemBuilder: row,
          last: true,
        ),
      ],
    );
  }
}

class _PeerItem extends StatelessWidget {
  const _PeerItem({
    required this.samples,
    required this.peer,
    required this.name,
    required this.isExit,
    super.key,
  });

  final _TrafficSamples samples;
  final MeshPeer peer;
  final String name;
  final bool isExit;

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final address = peer.addrs.firstOrNull;
    final badge = isExit
        ? l.tailnetCurrentExit
        : peer.exitOption
        ? l.tailnetExitOption
        : peer.subnets.isEmpty
        ? null
        : l.tailnetRouteCount(peer.subnets.length);
    return ListItem(
      title: Row(
        spacing: 6,
        children: [
          Flexible(
            child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
          if (badge != null)
            Flexible(
              child: RecordLabel(
                label: badge,
                tone: isExit ? RecordTone.success : RecordTone.neutral,
              ),
            ),
        ],
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (address != null)
            Text(address, style: context.listCaptionStyle.toTabular),
          if (peer.online) _LivePeer(peer, samples),
        ],
      ),
      trailing: peer.online && address != null
          ? _PingItem(
              address,
              compact: true,
              key: ValueKey((peer.id, address, peer.publicKey)),
            )
          : const GlyphIcon(AppGlyphs.chevronForward),
      onTap: () => unawaited(
        showNestedSheet<void>(
          context,
          builder: (_) => _PeerSheet(id: peer.id, samples: samples),
        ),
      ),
    );
  }
}

String _path(AppLocalizations l, MeshPeer peer) {
  if (peer.sampledAt == 0) return l.unknown;
  if (!peer.active) return l.tailnetIdlePath;
  if (peer.curAddr.isNotEmpty) return l.direct;
  if (peer.peerRelay.isNotEmpty) return l.pingViaPeer(peer.peerRelay);
  if (peer.relay.isNotEmpty) return l.pingRelayed(peer.relay);
  return l.unknown;
}

class _LivePeer extends StatelessWidget {
  const _LivePeer(this.peer, this.samples, {this.details = false});
  final MeshPeer peer;
  final ValueNotifier<_Sample?> samples;
  final bool details;

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: ValueListenableBuilder(
      valueListenable: samples,
      builder: (context, sample, _) {
        final l = context.appLocalizations;
        final latest = sample?.peers[peer.id];
        final matches = latest != null && latest.publicKey == peer.publicKey;
        final current = matches ? latest : peer;
        final rate = matches ? sample?.rates[peer.id] : null;
        final style = context.listCaptionStyle.toTabular;
        if (details) {
          return Column(
            children: [
              if (peer.online)
                DetailRow.text(title: l.status, value: _path(l, current)),
              if (current.curAddr.isNotEmpty)
                DetailRow.text(
                  title: l.tailnetEndpoint,
                  value: current.curAddr,
                  copyable: true,
                ),
              if (current.relay.isNotEmpty)
                DetailRow.text(title: 'DERP', value: current.relay),
              for (final (label, bytes, speed) in [
                (l.tailnetReceive, current.rx, rate?.rx),
                (l.tailnetSend, current.tx, rate?.tx),
              ])
                DetailRow.text(
                  title: label,
                  value: [
                    current.sampledAt == 0 ? '—' : dashboardTraffic(bytes),
                    if (speed != null) '${dashboardTraffic(speed)}/s',
                  ].join('  '),
                ),
            ],
          );
        }
        return Wrap(
          spacing: 8,
          children: [
            Text(
              _path(l, current),
              style: style.copyWith(
                color: current.active ? context.colorScheme.primary : null,
              ),
            ),
            if (rate != null) ...[
              Text('↓ ${dashboardTraffic(rate.rx)}/s', style: style),
              Text('↑ ${dashboardTraffic(rate.tx)}/s', style: style),
            ],
          ],
        );
      },
    ),
  );
}

class _PeerSheet extends ConsumerWidget {
  const _PeerSheet({
    required this.id,
    required this.samples,
    this.local = false,
  });

  final String id;
  final _TrafficSamples samples;
  final bool local;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appLocalizations = context.appLocalizations;
    final status = ref.watch(tailnetStatusProvider).current;
    final peer = local
        ? status?.own
        : status?.peers.where((item) => item.id == id).firstOrNull;
    if (samples.closed ||
        status == null ||
        status.state != MeshState.running ||
        status.localNode != samples.node ||
        peer == null ||
        peer.id != id) {
      return DetailSheet(
        title: appLocalizations.meshDevices,
        child: Center(child: Text(appLocalizations.tailnetPeerGone)),
      );
    }
    final dnsName = peer.dnsName.endsWith('.')
        ? peer.dnsName.substring(0, peer.dnsName.length - 1)
        : peer.dnsName;
    final address = peer.addrs.firstOrNull;
    final name = status.nameOf(peer);
    final switching = ref.watch(tailnetExitProvider) != null;
    return DetailSheet(
      title: name,
      child: Builder(
        builder: (context) => SectionsView(
          children: [
            if (!local)
              generateSection(
                items: [
                  _LivePeer(peer, samples, details: true),
                  if (peer.online && address != null)
                    _PingItem(
                      address,
                      key: ValueKey((address, peer.publicKey)),
                    ),
                  if (peer.exitOption && peer.online && address != null ||
                      status.exitNode == id)
                    ListItem.toggle(
                      title: Text(appLocalizations.exitNode),
                      value: status.exitNode == id,
                      onChanged: switching
                          ? null
                          : (use) => unawaited(
                              ref
                                  .read(tailnetExitProvider.notifier)
                                  .select(use ? peer : null),
                            ),
                    ),
                ],
              ),
            generateSection(
              last: !local,
              items: [
                for (final (label, value) in [
                  (appLocalizations.deviceName, name),
                  if (peer.name.isNotEmpty && peer.name != name)
                    (appLocalizations.tailnetHost, peer.name),
                  for (final addr in peer.addrs)
                    (appLocalizations.address, addr),
                  if (peer.user.isNotEmpty)
                    (appLocalizations.account, peer.user),
                ])
                  DetailRow.text(title: label, value: value, copyable: true),
                if (peer.exitOption && !peer.online && status.exitNode != id)
                  DetailRow.text(
                    title: appLocalizations.exitNode,
                    value: appLocalizations.tailnetExitOption,
                  ),
                if (dnsName.isNotEmpty)
                  DetailRow.stacked(
                    title: 'MagicDNS',
                    value: dnsName,
                    copyable: true,
                  ),
                if (peer.os.isNotEmpty)
                  DetailRow.text(
                    title: appLocalizations.system,
                    value: peer.os,
                  ),
                if (peer.subnets.isNotEmpty)
                  DetailRow.stacked(
                    title: appLocalizations.subnetRoutes,
                    value: peer.subnets.join('\n'),
                    copyable: true,
                  ),
                if (!peer.online && peer.lastSeen > 0)
                  DetailRow.text(
                    title: appLocalizations.status,
                    value: appLocalizations.lastSeenAt(
                      _time(peer.lastSeen).show,
                    ),
                  ),
                if (peer.keyExpiry > 0)
                  DetailRow.text(
                    title: appLocalizations.keyExpiry,
                    value: _time(peer.keyExpiry).show,
                  ),
                if (peer.publicKey.isNotEmpty)
                  DetailRow.stacked(
                    title: appLocalizations.publicKey,
                    value: peer.publicKey,
                    copyable: true,
                  ),
              ],
            ),
            if (local) const _SignOutSection(),
          ],
        ),
      ),
    );
  }
}

class _PingItem extends ConsumerStatefulWidget {
  const _PingItem(this.address, {this.compact = false, super.key});
  final bool compact;

  final String address;

  @override
  ConsumerState<_PingItem> createState() => _PingItemState();
}

class _PingItemState extends ConsumerState<_PingItem> {
  var _pinging = false;
  MeshPingResult? _result;
  String? _error;

  Future<void> _ping() async {
    if (_pinging) {
      return;
    }
    setState(() => _pinging = true);
    MeshPingResult? result;
    String? error;
    try {
      result = await ref
          .read(coreHandlerProvider)
          .api
          .pingPeer(widget.address, timeout: _pingTimeout);
    } catch (e) {
      error = compactError(e);
    }
    if (!mounted) {
      return;
    }
    setState(() {
      _pinging = false;
      _result = result;
      _error = error;
    });
  }

  String? get _label {
    final result = _result;
    if (result == null) {
      return _error;
    }
    final appLocalizations = context.appLocalizations;
    final path = switch (result.path) {
      MeshPath.direct => appLocalizations.direct,
      MeshPath.relay => appLocalizations.pingRelayed(result.via),
      MeshPath.peer => appLocalizations.pingViaPeer(result.via),
    };
    return '$path ${result.latency.inMilliseconds} ms';
  }

  @override
  Widget build(BuildContext context) {
    final label = _label;
    if (widget.compact) {
      final l = context.appLocalizations;
      return ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 104),
        child: TextButton(
          onPressed: _pinging ? null : () => unawaited(_ping()),
          child: _pinging
              ? const ActivityIndicator(size: 18)
              : Text(
                  _error == null ? label ?? l.delayTest : l.delayFailed,
                  style: AppTextStyle.footnote
                      .of(context, emphasized: true)
                      .toTabular,
                  textAlign: TextAlign.center,
                ),
        ),
      );
    }
    return ListItem(
      title: Text(context.appLocalizations.ping),
      subtitle: label == null ? null : Text(label),
      trailing: _pinging
          ? const ActivityIndicator(size: 20)
          : const GlyphIcon(AppGlyphs.radar),
      onTap: () => unawaited(_ping()),
    );
  }
}
