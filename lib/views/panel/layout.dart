part of 'panel.dart';

enum _Module {
  status,
  networkTakeover,
  subscription,
  picker,
  nodes,
  tokens,
  mode,
  groups,
  divider,
  routeMap,
  connections,
  speed,
  usage,
  trend,
  services,
  memory;

  bool get required =>
      this == status || this == subscription || this == divider;

  Glyph get glyph => switch (this) {
    routeMap => AppGlyphs.radar,
    status => AppGlyphs.status,
    subscription => AppGlyphs.profiles,
    picker => AppGlyphs.link,
    networkTakeover => AppGlyphs.shuffle,
    nodes || services => AppGlyphs.radar,
    tokens => AppGlyphs.key,
    mode || divider => AppGlyphs.split,
    groups => AppGlyphs.nodeGroup,
    connections => AppGlyphs.connections,
    speed => AppGlyphs.speed,
    usage || trend => AppGlyphs.dataUsage,
    memory => AppGlyphs.memory,
  };

  String label(AppLocalizations l) => switch (this) {
    routeMap => l.routeMap,
    status => l.status,
    subscription => l.subscriptionInfo,
    picker => l.panelSubProxy,
    networkTakeover => l.networkTakeover,
    nodes => l.panelServers,
    tokens => l.panelTokens,
    mode => l.outboundMode,
    groups => l.proxyGroup,
    divider => l.panelRightColumn,
    connections => l.liveConnections,
    speed => l.networkSpeed,
    usage => l.trafficUsage,
    trend => l.panelAccountTraffic,
    services => l.serviceStatus,
    memory => l.memoryInfo,
  };
}

bool _wide(BuildContext context, BoxConstraints box) =>
    box.maxWidth >= 800 * MediaQuery.textScalerOf(context).scale(1);

class _Layout {
  _Layout(WidgetRef ref, this.wide) {
    final saved = ref.watch(
      appSettingProvider.select(
        (s) => wide ? s.panelDesktopOrder : s.panelMobileOrder,
      ),
    );
    final defaults = wide
        ? _Module.values
        : const [
            _Module.routeMap,
            _Module.status,
            _Module.networkTakeover,
            _Module.subscription,
            _Module.picker,
            _Module.connections,
            _Module.speed,
            _Module.usage,
            _Module.nodes,
            _Module.trend,
            _Module.tokens,
            _Module.mode,
            _Module.groups,
            _Module.services,
            _Module.memory,
          ];
    final available = {
      for (final item in defaults)
        if (item != _Module.networkTakeover || system.isDesktop)
          item.name: item,
    };
    order = [
      for (final name in saved) ?available.remove(name),
      ...available.values,
    ];
    if (saved.isNotEmpty && !saved.contains(_Module.routeMap.name)) {
      order.remove(_Module.routeMap);
      order.insert(
        wide ? order.indexOf(_Module.divider) + 1 : 0,
        _Module.routeMap,
      );
    }
    hidden = ref.watch(appSettingProvider.select((s) => s.panelHidden));
  }

  final bool wide;
  late final List<_Module> order;
  late final List<String> hidden;
  static String _prefix(bool wide) => wide ? 'wide.' : 'compact.';
  bool shown(_Module item) =>
      item.required || !hidden.contains('${_prefix(wide)}${item.name}');

  void save(WidgetRef ref, Iterable<_Module> available, List<_Module> visible) {
    final prefix = _prefix(wide);
    final names = visible.map((item) => item.name).toList();
    // Keep unavailable and hidden modules in their saved slots.
    for (final (index, item) in order.indexed) {
      if (!visible.contains(item)) names.insert(index, item.name);
    }
    final keys = {for (final item in available) '$prefix${item.name}'};
    ref
        .read(appSettingProvider.notifier)
        .update(
          (s) => s.copyWith(
            panelDesktopOrder: wide ? names : s.panelDesktopOrder,
            panelMobileOrder: wide ? s.panelMobileOrder : names,
            panelHidden: [
              ...s.panelHidden.where((key) => !keys.contains(key)),
              for (final item in available)
                if (!visible.contains(item)) '$prefix${item.name}',
            ],
          ),
        );
  }

  static void reset(WidgetRef ref, bool wide) => ref
      .read(appSettingProvider.notifier)
      .update(
        (s) => s.copyWith(
          panelDesktopOrder: wide ? [] : s.panelDesktopOrder,
          panelMobileOrder: wide ? s.panelMobileOrder : [],
          panelHidden: s.panelHidden
              .where((key) => !key.startsWith(_prefix(wide)))
              .toList(),
        ),
      );
}
