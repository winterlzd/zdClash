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

  Widget _choose(
    String title,
    Map<String, String> options,
    ValueChanged<String> pick,
  ) => PopupAnchor(
    targetBuilder: (open) => TextButton(
      onPressed: options.isEmpty ? null : open,
      child: Text(title, overflow: TextOverflow.ellipsis),
    ),
    popupBuilder: (_) => PopupMenu(
      items: [
        for (final item in options.entries)
          PopupMenuItem(
            label: item.value,
            onPressed: () => setState(() {
              preview = null;
              pick(item.key);
            }),
          ),
      ],
    ),
  );

  Widget _toggle(bool active, VoidCallback toggle) => TextButton(
    onPressed: () => setState(() {
      preview = null;
      toggle();
    }),
    child: Text(active ? l.enabled : l.disabled),
  );

  Widget _scene(PanelData scene, Map<String, String> targets) {
    final rule = rules[scene['id']]!;
    final target = '${rule['target_type']}:${rule['target_value']}';
    return _Box(
      '${scene['name']}',
      detail: _plain(scene['description'] ?? scene['badge']),
      actions: [
        _toggle(_on(rule['enabled']), () {
          rule['enabled'] = !_on(rule['enabled']);
          if (_on(rule['enabled'])) enabled = true;
        }),
        _choose(targets[target] ?? target, targets, (value) {
          final index = value.indexOf(':');
          rule['target_type'] = value.substring(0, index);
          rule['target_value'] = value.substring(index + 1);
          rule['enabled'] = enabled = true;
        }),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final options = {for (final n in nodes) '${n['name']}': '${n['name']}'};
    final targets = {
      'proxy:proxy': l.proxies,
      'direct:DIRECT': l.direct,
      'reject:REJECT': 'REJECT',
      for (final r in panelRows(widget.data['regions']))
        'region:${r['code']}': '${r['label']}',
      for (final c in chains) 'chain:${c['id']}': '${c['name']}',
      for (final name in options.keys) 'node:$name': name,
    };
    final items = [
      _Box(
        l.panelStudio,
        actions: [
          _toggle(enabled, () => enabled = !enabled),
          TextButton(onPressed: () => _submit(false), child: Text(l.preview)),
          FilledButton(onPressed: () => _submit(true), child: Text(l.save)),
        ],
      ),
      if (preview != null)
        _Box(
          'Clash YAML',
          content: SelectableText(preview!),
          actions: [
            TextButton(
              onPressed: () => setState(() => preview = null),
              child: Text(l.close),
            ),
          ],
        ),
      _Box(
        l.panelChains,
        actions: [
          _toggle(chained, () => chained = !chained),
          _choose(entry ?? '1 · ${l.server}', options, (v) => entry = v),
          _choose(exit ?? '2 · ${l.server}', {
            ...options,
            for (final n in panelRows(widget.data['external_landing_nodes']))
              '${n['name']}': '${n['name']}',
          }, (v) => exit = v),
          TextButton(
            onPressed: entry == exit || entry == null || exit == null
                ? null
                : () => setState(() {
                    chains.add({
                      'id':
                          'chain_${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}',
                      'name': '$entry → $exit',
                      'entry_node': entry,
                      'exit_node': exit,
                      'enabled': true,
                    });
                    chained = true;
                    entry = exit = preview = null;
                  }),
            child: Text(l.add),
          ),
        ],
      ),
      for (final c in chains)
        _Box(
          '${c['name']}',
          actions: [
            _toggle(_on(c['enabled']), () => c['enabled'] = !_on(c['enabled'])),
            TextButton(
              onPressed:
                  rules.values.any(
                    (r) =>
                        r['target_type'] == 'chain' &&
                        r['target_value'] == c['id'],
                  )
                  ? null
                  : () => setState(() {
                      chains.remove(c);
                      preview = null;
                    }),
              child: Text(l.delete),
            ),
          ],
        ),
    ];
    return Column(
      children: [
        if (busy) const LinearProgressIndicator(),
        Expanded(
          child: AbsorbPointer(
            absorbing: busy,
            child: PrismListView(
              padding: const EdgeInsets.all(16),
              gap: 12,
              itemCount: items.length + scenes.length,
              itemBuilder: (_, i) => i < items.length
                  ? items[i]
                  : _scene(scenes[i - items.length], targets),
            ),
          ),
        ),
      ],
    );
  }
}
