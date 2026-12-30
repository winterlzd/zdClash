part of 'panel.dart';

final _flagPrefix = RegExp(r'^[\u{1F1E6}-\u{1F1FF}]{2}\s*', unicode: true);
String _nodeKey(String name) =>
    name.trim().replaceFirst(_flagPrefix, '').trim().toLowerCase();

String _protocol(String type) => switch (type.toLowerCase()) {
  'hysteria2' || 'hy2' => 'Hysteria2',
  'hysteria' || 'hy' => 'Hysteria',
  'vless' => 'VLESS',
  'vmess' => 'VMess',
  'ss' || 'shadowsocks' => 'Shadowsocks',
  'ssr' || 'shadowsocksr' => 'ShadowsocksR',
  'trojan' => 'Trojan',
  'tuic' => 'TUIC',
  'wireguard' || 'wg' => 'WireGuard',
  _ => type,
};

typedef _Variant = ({Proxy proxy, _Server server});

class _Machine {
  _Machine(this.key, this.name, this.legacy);
  final String key;
  final String name;
  final bool legacy;
  final variants = <String, _Variant>{};

  String get title =>
      legacy && variants.length == 1 ? variants.values.first.server.name : name;

  static final _suffix = RegExp(
    r'^(.+?)[\s|·_/-]+(vless|vmess|hysteria2|hy2|hysteria|hy|trojan|shadowsocks|ss|ssr|tuic|wireguard|wg)$',
    caseSensitive: false,
  );

  static _Machine from(_Server server, String protocol) {
    final node = server.node;
    final tel = server.telemetry;
    final machine = panelMap(tel['machine'] ?? node['machine']);
    final id = int.tryParse(
      '${tel['machine_id'] ?? node['machine_id'] ?? machine['id']}',
    );
    final title =
        (tel['machine_name'] ?? node['machine_name'] ?? machine['name'])
            ?.toString()
            .trim();
    final suffix = _suffix.firstMatch(server.name.trim());
    final base = suffix != null && _protocol(suffix[2]!) == protocol
        ? suffix[1]!.trim()
        : null;
    if (id != null && id > 0) {
      return _Machine(
        'machine:$id',
        title != null && title.isNotEmpty ? title : base ?? server.name,
        false,
      );
    }
    final explicit = [
      tel,
      node,
    ].any((row) => row.containsKey('machine_id') || row.containsKey('machine'));
    if (!explicit && base != null && base.isNotEmpty) {
      return _Machine('legacy:$base', base, true);
    }
    return _Machine('node:${server.name}', server.name, false);
  }

  bool matches(SearchQuery query) => query.matches([
    title,
    ...variants.keys,
    for (final v in variants.values) v.proxy.name,
  ]);

  _Variant variant(String? selected, String? preferred) =>
      variants.values.where((v) => v.proxy.name == selected).firstOrNull ??
      variants[preferred] ??
      variants.values.first;
}

class _PanelProxies extends ConsumerStatefulWidget {
  const _PanelProxies({required this.api, required this.overview});
  final Xboard api;
  final Future<PanelOverview>? overview;

  @override
  ConsumerState<_PanelProxies> createState() => _PanelProxiesState();
}

class _PanelProxiesState extends ConsumerState<_PanelProxies>
    with WidgetsBindingObserver, ActivePollingMixin<_PanelProxies> {
  Map<String, _Server?> _byName = {};
  final _preferred = <(String, String), String>{};

  @override
  Duration get pollInterval => const Duration(seconds: 30);

  @override
  void initState() {
    super.initState();
    widget.overview?.then((overview) {
      if (!mounted || _byName.isNotEmpty) return;
      _index([
        for (final (i, node) in overview.nodes.indexed)
          _Server(node, panelMap(overview.telemetry['${node['id']}']), i),
      ]);
    });
  }

  void _index(List<_Server> nodes) {
    final index = <String, _Server?>{};
    for (final node in nodes) {
      final key = _nodeKey(node.name);
      index[key] = index.containsKey(key) ? null : node;
    }
    setState(() => _byName = index);
  }

  @override
  Future<void> poll(PollGuard isCurrent) async {
    try {
      final result = await _ServerSnapshot.fetch(
        widget.api,
        includeTraffic: false,
      );
      if (isCurrent()) _index(result.nodes);
    } on PanelFailure {
      return;
    }
  }

  void _select(Group group, _Machine machine, String protocol) {
    if (!mounted) return;
    final variant = machine.variants[protocol]!;
    if (group.type != GroupType.Selector && !group.type.isComputedSelected) {
      dialogs.showBanner(
        context.appLocalizations.notSelectedTip,
        level: BannerLevel.warning,
      );
      return;
    }
    setState(() => _preferred[(group.name, machine.key)] = protocol);
    selectGroupProxy(
      ref,
      groupName: group.name,
      groupType: group.type,
      proxyName: variant.proxy.name,
    );
  }

  void _open(Group group, _Machine machine) {
    if (!mounted) return;
    unawaited(
      showSheet<void>(
        context: context,
        builder: (context) => Consumer(
          builder: (context, ref, _) {
            final selected = ref.watch(selectedProxyNameProvider(group.name));
            final variant = machine.variant(
              selected,
              _preferred[(group.name, machine.key)],
            );
            final l = context.appLocalizations;
            return SafeArea(
              top: false,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          l.panelHistory,
                          style: AppTextStyle.title2.of(
                            context,
                            emphasized: true,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: l.close,
                        icon: const GlyphIcon(AppGlyphs.close),
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ],
                  ),
                  if (machine.variants.length > 1)
                    ListItem(
                      title: Text(l.protocol),
                      trailing: ProtocolPicker(
                        protocol: _protocol(variant.proxy.type),
                        options: machine.variants.keys.toList(),
                        select: (value) => _select(group, machine, value),
                        style: AppTextStyle.body.of(context),
                      ),
                    ),
                  const SizedBox(height: 12),
                  _NodeStatus(
                    key: ValueKey(variant.server.id),
                    node: variant.server,
                    expanded: true,
                    title: machine.title,
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Group _project(
    Group group,
    SearchQuery query,
    Map<(String, String), ProxyStatus> statuses,
  ) {
    final selected = ref.watch(selectedProxyNameProvider(group.name));
    final machines = <String, _Machine>{};
    final rows = <Proxy>[];
    final positions = <String, int>{};
    for (final proxy in group.all) {
      final node = _byName[_nodeKey(proxy.name)];
      if (node == null ||
          reservedCustomProxyNames.contains(proxy.name) ||
          GroupTypeExtension.getGroupType(proxy.type) != null) {
        if (query.matches([proxy.name, proxy.type])) rows.add(proxy);
        continue;
      }
      final protocol = _protocol(proxy.type);
      var binding = _Machine.from(node, protocol);
      if (binding.legacy &&
          machines[binding.key]?.variants.containsKey(protocol) == true) {
        binding = _Machine('node:${node.id}', node.name, false);
      }
      final machine = machines.putIfAbsent(binding.key, () => binding);
      if (machine.variants.isEmpty) {
        positions[machine.key] = rows.length;
        rows.add(proxy);
      }
      if (!machine.variants.containsKey(protocol) || selected == proxy.name) {
        machine.variants[protocol] = (proxy: proxy, server: node);
      }
    }
    final hidden = <int>{};
    for (final machine in machines.values) {
      final position = positions[machine.key]!;
      if (query.isNotEmpty && !machine.matches(query)) {
        hidden.add(position);
        continue;
      }
      final variant = machine.variant(
        selected,
        _preferred[(group.name, machine.key)],
      );
      rows[position] = variant.proxy;
      statuses[(group.name, variant.proxy.name)] = _status(
        group,
        machine,
        variant,
      );
    }
    return group.copyWith(
      all: hidden.isEmpty
          ? rows
          : [
              for (final (i, proxy) in rows.indexed)
                if (!hidden.contains(i)) proxy,
            ],
    );
  }

  ProxyStatus _status(Group group, _Machine machine, _Variant variant) {
    final status =
        variant.server.node['is_online'] ??
        variant.server.telemetry['is_online'];
    return (
      title: machine.title,
      online: status == null ? null : _on(status),
      protocol: _protocol(variant.proxy.type),
      options: machine.variants.keys.toList(),
      select: (value) => _select(group, machine, value),
      showHistory: () => _open(group, machine),
    );
  }

  @override
  Widget build(BuildContext context) {
    final query = SearchQuery(ref.watch(queryProvider(QueryTag.proxies)));
    final groups = ref.watch(visibleGroupsStateProvider).value;
    final statuses = <(String, String), ProxyStatus>{};
    final projected = groups
        .map((group) => _project(group, query, statuses))
        .where((g) => query.isEmpty || g.all.isNotEmpty)
        .toList();
    return ProxyStatusScope(
      groups: projected,
      statuses: statuses,
      child: const ProxiesView(),
    );
  }
}
