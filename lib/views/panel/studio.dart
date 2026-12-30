part of 'panel.dart';

class _Studio extends StatefulWidget {
  const _Studio({required this.data, required this.panel});
  final PanelData data;
  final UserPanel panel;

  @override
  State<_Studio> createState() => _StudioState();
}

class _StudioState extends State<_Studio> {
  late final config = panelMap(widget.data['config']);
  late final scenes = panelRows(widget.data['scenes']);
  late final nodes = panelRows(widget.data['nodes']);
  late final rules = {
    for (final r in panelRows(config['rules'])) r['scene_id']: PanelData.of(r),
  };
  late final chains = panelRows(config['chains']).map(PanelData.of).toList();
  late bool enabled = _on(config['rules_enabled']);
  late bool chained = _on(config['chain_enabled']);
  String? entry;
  String? exit;
  String? preview;
  bool busy = false;
  bool showChains = false;
  AppLocalizations get l => context.appLocalizations;

  @override
  void initState() {
    super.initState();
    for (final s in scenes) {
      rules.putIfAbsent(
        s['id'],
        () => {
          'scene_id': s['id'],
          'enabled': false,
          'target_type': s['default_target_type'] ?? 'proxy',
          'target_value': s['default_target_value'] ?? 'proxy',
        },
      );
    }
  }

  Future<void> _submit(bool save) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final result = await widget.panel.api.request(
        save ? 'rule-studio/save' : 'rule-studio/preview',
        body: {
          'rules_enabled': enabled ? 1 : 0,
          'chain_enabled': chained ? 1 : 0,
          'rules': rules.values.toList(),
          'chains': chains,
          if (save)
            'report_email_enabled': config['report_email_enabled'] == 0 ? 0 : 1,
          if (!save) ...{'format': 'clashmeta', 'force_preview': true},
        },
      );
      if (!mounted) return;
      if (save) {
        dialogs.showBanner(l.done);
        await widget.panel.refresh();
      } else {
        preview = panelMap(result['data'])['content'] as String?;
      }
    } catch (error) {
      if (mounted) {
        dialogs.showBanner(
          panelError(context, error),
          level: BannerLevel.error,
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void _edit(VoidCallback change) => setState(() {
    preview = null;
    change();
  });

  Widget _choose(
    String title,
    String? selected,
    Map<String, String> options,
    ValueChanged<String> pick,
  ) => PopupAnchor(
    targetBuilder: (open) => Card(
      onPressed: options.isEmpty ? null : open,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        spacing: 10,
        children: [
          Flexible(
            child: Text(
              title,
              style: AppTextStyle.footnote
                  .of(context)
                  .copyWith(color: context.colorScheme.onSurfaceVariant),
            ),
          ),
          Expanded(
            flex: 2,
            child: Text(
              options[selected] ?? selected ?? l.select,
              textAlign: TextAlign.end,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyle.subheadline
                  .of(context, emphasized: true)
                  .copyWith(color: context.colorScheme.primary),
            ),
          ),
          const GlyphIcon(AppGlyphs.chevronDown, size: 14),
        ],
      ),
    ),
    popupBuilder: (_) => PopupMenu(
      items: [
        for (final item in options.entries)
          PopupMenuItem(
            label: item.value,
            checked: selected == item.key,
            onPressed: () => _edit(() => pick(item.key)),
          ),
      ],
    ),
  );

  Widget _scene(PanelData scene, Map<String, String> targets) {
    final rule = rules[scene['id']]!;
    final target = '${rule['target_type']}:${rule['target_value']}';
    final description = _plain(scene['desc'] ?? scene['description']);
    final name = '${scene['name']}';
    return Card(
      inert: true,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          Row(
            spacing: 10,
            children: [
              if (scene['icon'] case final String icon
                  when icon.isNotEmpty && icon.length < 12)
                Text(icon, style: AppTextStyle.title2.of(context)),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name, style: AppTextStyle.headline.of(context)),
                    if (scene['badge'] case final String badge
                        when badge.isNotEmpty)
                      Text(
                        badge,
                        style: AppTextStyle.footnote
                            .of(context)
                            .copyWith(color: context.colorScheme.primary),
                      ),
                  ],
                ),
              ),
              Switch(
                value: _on(rule['enabled']),
                semanticLabel: name,
                onChanged: (v) => _edit(() {
                  rule['enabled'] = v;
                  if (v) enabled = true;
                }),
              ),
            ],
          ),
          if (description.isNotEmpty)
            Text(
              description,
              style: AppTextStyle.subheadline
                  .of(context)
                  .copyWith(color: context.colorScheme.onSurfaceVariant),
            ),
          _choose(l.panelTarget, target, targets, (value) {
            final index = value.indexOf(':');
            rule['target_type'] = value.substring(0, index);
            rule['target_value'] = value.substring(index + 1);
            rule['enabled'] = enabled = true;
          }),
        ],
      ),
    );
  }

  late final options = {for (final n in nodes) '${n['name']}': '${n['name']}'};
  Map<String, String> get targets => {
    'proxy:proxy': l.proxies,
    'direct:DIRECT': l.direct,
    'reject:REJECT': l.captureBlocked,
    for (final r in panelRows(widget.data['regions']))
      'region:${r['code']}': '${r['flag'] ?? ''} ${r['label']}'.trim(),
    for (final c in chains) 'chain:${c['id']}': '${c['name']}',
    for (final name in options.keys) 'node:$name': name,
  };

  Widget _builder() => Card(
    inert: true,
    padding: const EdgeInsets.all(16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        _choose(l.panelEntry, entry, options, (v) => entry = v),
        const GlyphIcon(AppGlyphs.arrowDown, size: 16),
        _choose(l.panelExit, exit, {
          ...options,
          for (final n in panelRows(widget.data['external_landing_nodes']))
            '${n['name']}': '${n['name']}',
        }, (v) => exit = v),
        TextButton.icon(
          icon: const GlyphIcon(AppGlyphs.add),
          onPressed: entry == exit || entry == null || exit == null
              ? null
              : () => _edit(() {
                  chains.add({
                    'id':
                        'chain_${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}',
                    'name': '$entry → $exit',
                    'entry_node': entry,
                    'exit_node': exit,
                    'enabled': true,
                  });
                  chained = true;
                  entry = exit = null;
                }),
          label: Text(l.add),
        ),
      ],
    ),
  );

  Widget _chain(PanelData c) {
    final inUse = rules.values.any(
      (r) => r['target_type'] == 'chain' && r['target_value'] == c['id'],
    );
    final name = '${c['name']}';
    final route = '${c['entry_node']} → ${c['exit_node']}';
    return Card(
      inert: true,
      child: ListItem(
        title: Text(name),
        subtitle: route == name ? null : Text(route),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Switch(
              value: _on(c['enabled']),
              semanticLabel: name,
              onChanged: (v) => _edit(() {
                c['enabled'] = v;
                if (v) chained = true;
              }),
            ),
            IconButton(
              tooltip: l.delete,
              icon: const GlyphIcon(AppGlyphs.delete),
              onPressed: inUse ? null : () => _edit(() => chains.remove(c)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _master() {
    final items = showChains ? chains : rules.values;
    final count = items.where((r) => _on(r['enabled'])).length;
    final title = showChains ? l.panelChains : l.panelScenes;
    return Card(
      inert: true,
      child: ListItem(
        leading: GlyphIcon(
          showChains ? AppGlyphs.link : AppGlyphs.split,
          color: context.colorScheme.primary,
        ),
        title: Text(title, style: AppTextStyle.headline.of(context)),
        subtitle: Text('${l.enabled}  $count / ${items.length}'),
        trailing: Switch(
          semanticLabel: title,
          value: showChains ? chained : enabled,
          onChanged: (v) => _edit(() {
            if (showChains) {
              chained = v;
            } else {
              enabled = v;
            }
          }),
        ),
      ),
    );
  }

  Widget _list() {
    final choices = targets;
    return PrismListView(
      key: ValueKey(showChains),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      gap: 12,
      itemCount: showChains
          ? chains.length + 2
          : math.max(1, scenes.length) + 1,
      itemBuilder: (_, i) {
        if (i == 0) return _master();
        if (showChains) return i == 1 ? _builder() : _chain(chains[i - 2]);
        if (scenes.isEmpty) return Center(child: Text(l.noData));
        return _scene(scenes[i - 1], choices);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: AbsorbPointer(
          absorbing: busy,
          child: Column(
            children: [
              if (busy) const LinearProgressIndicator(),
              if (preview == null)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 6,
                  ),
                  child: SegmentedControl<bool>(
                    segments: [(false, l.panelScenes), (true, l.panelChains)],
                    value: showChains,
                    onChanged: (v) => setState(() => showChains = v),
                  ),
                )
              else
                Text('Clash YAML', style: AppTextStyle.headline.of(context)),
              Expanded(
                child: preview == null
                    ? _list()
                    : SingleChildScrollView(
                        padding: const EdgeInsets.all(16),
                        child: SelectableText(
                          preview!,
                          style: AppTextStyle.footnote
                              .of(context)
                              .copyWith(fontFamily: 'monospace'),
                        ),
                      ),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(
                  16,
                  8,
                  16,
                  16 + context.bottomInset,
                ),
                child: Row(
                  spacing: 12,
                  children: [
                    Expanded(
                      child: TextButton(
                        onPressed: preview == null
                            ? () => _submit(false)
                            : () => setState(() => preview = null),
                        child: Text(preview == null ? l.preview : l.close),
                      ),
                    ),
                    Expanded(
                      child: FilledButton(
                        onPressed: () => _submit(true),
                        child: Text(l.save),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
