part of 'panel.dart';

class _PanelProxies extends StatefulWidget {
  const _PanelProxies({required this.api, required this.overview});
  final Xboard api;
  final Future<PanelOverview>? overview;

  @override
  State<_PanelProxies> createState() => _PanelProxiesState();
}

class _PanelProxiesState extends State<_PanelProxies>
    with WidgetsBindingObserver, ActivePollingMixin<_PanelProxies> {
  Map<String, _Server?> _byName = {};
  static final _flag = RegExp(r'^[\u{1F1E6}-\u{1F1FF}]{2}\s*', unicode: true);
  static String _key(String name) =>
      name.trim().replaceFirst(_flag, '').trim().toLowerCase();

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
      final key = _key(node.name);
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

  void _open(_Server node) {
    if (!mounted) return;
    unawaited(
      showSheet<void>(
        context: context,
        builder: (context) => SafeArea(
          top: false,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      context.appLocalizations.panelHistory,
                      style: AppTextStyle.title2.of(context, emphasized: true),
                    ),
                  ),
                  IconButton(
                    tooltip: context.appLocalizations.close,
                    icon: const GlyphIcon(AppGlyphs.close),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _NodeStatus(node: node, expanded: true),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ProxyStatusScope(
    lookup: (name) {
      final server = _byName[_key(name)];
      if (server == null) return null;
      final status = server.node['is_online'];
      return (
        online: status == null ? null : _on(status),
        showHistory: () => _open(server),
      );
    },
    child: const ProxiesView(),
  );
}
