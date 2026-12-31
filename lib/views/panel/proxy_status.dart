part of 'panel.dart';

final _flagPrefix = RegExp(r'^[\u{1F1E6}-\u{1F1FF}]{2}\s*', unicode: true);
final _subscriptionPrefix = RegExp(
  r'^\[([a-z0-9]+)\]\s*',
  caseSensitive: false,
);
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
  'tsubasa' => 'Tsubasa',
  'wireguard' || 'wg' => 'WireGuard',
  _ => type,
};

final _tagSeparator = RegExp('[^a-z0-9]+');

String _protocolSuffix(_Server server) {
  final tags =
      server.node['protocol_tags'] ?? server.telemetry['protocol_tags'];
  const labels = {
    'brutal': 'Brutal',
    'websocket': 'WebSocket',
    'ws': 'WebSocket',
    'grpc': 'gRPC',
    'httpupgrade': 'HTTPUpgrade',
    'xhttp': 'XHTTP',
    'h2': 'H2',
    'reality': 'Reality',
    'mux': 'MUX',
  };
  for (final source in [tags, server.node['tags'], server.name]) {
    final text = source is List ? source.whereType<String>().join(' ') : source;
    if (text is! String || text.isEmpty) continue;
    final words = text.toLowerCase().split(_tagSeparator);
    for (final entry in labels.entries) {
      if (words.contains(entry.key)) return ' ${entry.value}';
    }
  }
  return '';
}

typedef _Variant = ({Proxy proxy, _Server server, String label});

class _Machine {
  _Machine(this.key, this.title);
  final String key;
  final String title;
  final variants = <String, _Variant>{};

  static final _legacyRoute = RegExp(
    r'^(美国直连|美国优化联通|日本|台湾)(?:-gcp)?(?:[\s|·_/-]+'
    r'(?:vless|hy2|hysteria2|trojan|vmess|ss|tuic|tsubasa)(?:[\s+·_/-]+(?:mux|brutal|tcp|reality|ws|websocket|grpc|xhttp|h2|httpupgrade))*)?$',
  );

  static String? _legacyTitle(String name) {
    final key = _nodeKey(_nodeKey(name).replaceFirst(_subscriptionPrefix, ''));
    if (key == '日本 电信直连') return '日本-GCP';
    final route = _legacyRoute.firstMatch(key)?[1];
    return switch (route) {
      '日本' || '台湾' => '$route-GCP',
      _ => route,
    };
  }

  static ({String key, String title}) bindingOf(_Server server) {
    final independent = (key: 'node:${server.id}', title: server.name);
    for (final row in [server.node, server.telemetry]) {
      if (!row.containsKey('machine_id') && !row.containsKey('machine')) {
        continue;
      }
      final machine = panelMap(row['machine']);
      final id = int.tryParse('${row['machine_id'] ?? machine['id']}');
      if (id == null || id <= 0) return independent;
      final name = (row['machine_name'] ?? machine['name'])?.toString().trim();
      return (
        key: 'machine:$id',
        title: name == null || name.isEmpty ? server.name : name,
      );
    }
    final title = _legacyTitle(server.name);
    return title == null ? independent : (key: 'legacy:$title', title: title);
  }

  void add(Proxy proxy, _Server server) {
    final base = '${_protocol(proxy.type)}${server.protocolSuffix}';
    var label = base;
    for (var n = 2; variants.containsKey(label); n++) {
      label = '$base $n';
    }
    variants[label] = (proxy: proxy, server: server, label: label);
  }

  late final search = SearchQuery.textOf([
    title,
    ...variants.keys,
    for (final v in variants.values) v.proxy.name,
  ]);

  late final options = variants.keys.toList(growable: false);

  _Variant variant(String? selected, String? preferred) =>
      variants.values.where((v) => v.proxy.name == selected).firstOrNull ??
      variants.values.where((v) => v.proxy.name == preferred).firstOrNull ??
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
  var _rows = Expando<List<({Proxy proxy, _Machine? machine})>>();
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
    setState(() {
      _byName = index;
      _rows = Expando();
    });
  }

  _Server? _lookup(Proxy proxy) {
    final key = _nodeKey(proxy.name);
    if (_byName.containsKey(key)) return _byName[key];
    final prefix = _subscriptionPrefix.firstMatch(key);
    if (prefix != null) {
      if (_protocol(prefix[1]!) != _protocol(proxy.type)) return null;
      final bare = _nodeKey(key.substring(prefix.end));
      if (_byName.containsKey(bare)) return _byName[bare];
    }
    if (_Machine._legacyTitle(key) == null) return null;
    return _Server({'name': proxy.name, 'type': proxy.type}, const {}, 0);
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
    setState(() => _preferred[(group.name, machine.key)] = variant.proxy.name);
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
                        protocol: variant.label,
                        options: machine.options,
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

  List<({Proxy proxy, _Machine? machine})> _groupRows(Group group) {
    final machines = <String, _Machine>{};
    final rows = <({Proxy proxy, _Machine? machine})>[];
    for (final proxy in group.all) {
      final node = _lookup(proxy);
      if (node == null ||
          reservedCustomProxyNames.contains(proxy.name) ||
          GroupTypeExtension.getGroupType(proxy.type) != null) {
        rows.add((proxy: proxy, machine: null));
        continue;
      }
      final binding = node.binding;
      final machine = machines.putIfAbsent(binding.key, () {
        final value = _Machine(binding.key, binding.title);
        rows.add((proxy: proxy, machine: value));
        return value;
      });
      machine.add(proxy, node);
    }
    return rows;
  }

  Group _project(
    Group group,
    SearchQuery query,
    Map<(String, String), ProxyStatus> statuses,
  ) {
    final selected = ref.watch(selectedProxyNameProvider(group.name));
    final rows = _rows[group] ??= _groupRows(group);
    final visible = <Proxy>[];
    for (final (:proxy, :machine) in rows) {
      if (machine == null) {
        if (query.matches(proxy.searchFields)) visible.add(proxy);
        continue;
      }
      if (query.isNotEmpty && !query.matchesText(machine.search)) continue;
      final variant = machine.variant(
        selected,
        _preferred[(group.name, machine.key)],
      );
      visible.add(variant.proxy);
      statuses[(group.name, variant.proxy.name)] = _status(
        group,
        machine,
        variant,
      );
    }
    return group.copyWith(all: visible);
  }

  ProxyStatus _status(Group group, _Machine machine, _Variant variant) {
    final status =
        variant.server.node['is_online'] ??
        variant.server.telemetry['is_online'];
    return (
      title: machine.title,
      online: status == null ? null : _on(status),
      protocol: variant.label,
      options: machine.options,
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
