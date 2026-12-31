part of 'panel.dart';

enum _Module {
  status,
  subscription,
  picker,
  nodes,
  tokens,
  mode,
  groups,
  divider,
  connections,
  speed,
  usage,
  trend,
  services,
  memory;

  bool get required => this == status || this == subscription;

  String label(AppLocalizations l) => switch (this) {
    status => l.status,
    subscription => l.subscriptionInfo,
    picker => l.panelSubProxy,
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
            _Module.status,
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
    final available = {for (final item in defaults) item.name: item};
    order = [
      for (final name in saved) ?available.remove(name),
      ...available.values,
    ];
    hidden = ref.watch(appSettingProvider.select((s) => s.panelHidden));
  }

  final bool wide;
  late final List<_Module> order;
  late final List<String> hidden;
  String get prefix => wide ? 'wide.' : 'compact.';
  bool shown(_Module item) =>
      item.required || !hidden.contains('$prefix${item.name}');
}

class _LayoutEditor extends ConsumerWidget {
  const _LayoutEditor();

  Widget _columnHeader(BuildContext context, String title, {Key? key}) =>
      Padding(
        key: key,
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: Text(title, style: AppTextStyle.headline.of(context)),
      );

  @override
  Widget build(BuildContext context, WidgetRef ref) => LayoutBuilder(
    builder: (context, box) {
      final wide = _wide(context, box);
      final layout = _Layout(ref, wide);
      final order = layout.order;
      final l = context.appLocalizations;
      final settings = ref.read(appSettingProvider.notifier);
      void toggle(_Module item, bool show) {
        final key = '${layout.prefix}${item.name}';
        settings.update(
          (s) => s.copyWith(
            panelHidden: [
              ...s.panelHidden.where((name) => name != key),
              if (!show) key,
            ],
          ),
        );
      }

      void reorder(int from, int to) {
        final names = order.map((item) => item.name).toList();
        names.insert(to, names.removeAt(from));
        settings.update(
          (s) => wide
              ? s.copyWith(panelDesktopOrder: names)
              : s.copyWith(panelMobileOrder: names),
        );
      }

      void reset() => settings.update(
        (s) => s.copyWith(
          panelDesktopOrder: wide ? [] : s.panelDesktopOrder,
          panelMobileOrder: wide ? s.panelMobileOrder : [],
          panelHidden: s.panelHidden
              .where((name) => !name.startsWith(layout.prefix))
              .toList(),
        ),
      );
      Widget row(int index) {
        final item = order[index];
        if (item == _Module.divider) {
          return _columnHeader(
            context,
            l.panelRightColumn,
            key: ValueKey(item),
          );
        }
        return Card(
          key: ValueKey(item),
          inert: true,
          padding: EdgeInsets.zero,
          child: ListItem(
            leading: ReorderDragStartListener(
              index: index,
              child: SortHandle(index: index),
            ),
            title: Text(item.label(l)),
            trailing: item.required
                ? const GlyphIcon(AppGlyphs.lock, size: 18)
                : Switch(
                    value: layout.shown(item),
                    onChanged: (v) => toggle(item, v),
                  ),
          ),
        );
      }

      return Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620),
          child: CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          l.panelLayoutHint,
                          style: AppTextStyle.subheadline.of(context),
                        ),
                      ),
                      TextButton(onPressed: reset, child: Text(l.reset)),
                    ],
                  ),
                ),
              ),
              if (wide)
                SliverToBoxAdapter(
                  child: _columnHeader(context, l.panelLeftColumn),
                ),
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  16,
                  0,
                  16,
                  context.bottomInset + 20,
                ),
                sliver: SliverPrismReorderableList(
                  key: ValueKey(wide),
                  itemCount: order.length,
                  itemBuilder: (_, index) => row(index),
                  proxyDecorator: (_, index, animation) =>
                      commonProxyDecorator(row(index), index, animation),
                  onReorderItem: reorder,
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}
