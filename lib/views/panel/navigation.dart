part of 'panel.dart';

const _tabs = [_Page.dashboard, _Page.proxies, _Page.traffic, _Page.settings];
const _desktopPages = [
  _Page.dashboard,
  _Page.proxies,
  _Page.traffic,
  _Page.servers,
  _Page.studio,
  _Page.docs,
  _Page.assistant,
  _Page.settings,
];

class PanelHostButton extends StatelessWidget {
  const PanelHostButton({super.key, required this.host, required this.select});
  final String host;
  final ValueChanged<String>? select;

  Future<void> _custom(BuildContext context) async {
    if (!context.mounted) return;
    final l = context.appLocalizations;
    final value = await dialogs.showCommonDialog<String>(
      child: InputDialog(
        title: 'Xboard · ${l.domain}',
        value: panelHosts.contains(host) ? '' : host,
        hintText: 'panel.example.com',
        keyboardType: TextInputType.url,
        selectAll: true,
        validator: (v) => panelDomain(v) == null ? l.panelDomainHint : null,
      ),
    );
    final domain = panelDomain(value);
    if (context.mounted && domain != null && domain != host) {
      select?.call(domain);
    }
  }

  @override
  Widget build(BuildContext context) => PopupAnchor(
    targetBuilder: (open) => ListItem(
      onTap: select == null ? null : open,
      leading: const GlyphIcon(AppGlyphs.swap),
      title: Text(context.appLocalizations.panelChangeEndpoint),
      subtitle: Text(host, maxLines: 2, overflow: TextOverflow.ellipsis),
      trailing: const GlyphIcon(AppGlyphs.chevronDown, size: 18),
    ),
    popupBuilder: (_) => PopupMenu(
      items: [
        for (final value in panelHosts)
          PopupMenuItem(
            label: value,
            checked: value == host,
            onPressed: () {
              if (context.mounted && value != host) select?.call(value);
            },
          ),
        PopupMenuItem(
          label: context.appLocalizations.other,
          checked: !panelHosts.contains(host),
          onPressed: () => _custom(context),
        ),
      ],
    ),
  );
}

class _PanelViewport extends StatelessWidget {
  const _PanelViewport({required this.dock, required this.child});
  final Widget? dock;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final showDock = dock != null && keyboard == 0;
    return Padding(
      padding: EdgeInsets.only(bottom: keyboard),
      child: MediaQuery.removeViewInsets(
        context: context,
        removeBottom: true,
        child: Stack(
          fit: StackFit.expand,
          children: [
            BottomInsetScope(
              inset: showDock ? NavigationDock.insetOf(context) : 0,
              child: SafeArea(bottom: !showDock, child: child),
            ),
            if (showDock)
              Positioned(left: 0, right: 0, bottom: 0, child: dock!),
          ],
        ),
      ),
    );
  }
}

class _AssistantButton extends StatelessWidget {
  const _AssistantButton({required this.go});
  final _Go go;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 52,
    child: IconButton.filled(
      tooltip: context.appLocalizations.panelAssistant,
      icon: const GlyphIcon(AppGlyphs.sparkle, fill: 1),
      onPressed: () => go(_Page.assistant),
    ),
  );
}

class _PanelDock extends ConsumerWidget {
  const _PanelDock({required this.page, required this.go});
  final _Page page;
  final _Go go;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.appLocalizations;
    final selected = _tabs.indexOf(page);
    final floating = ref.watch(
      appSettingProvider.select((s) => s.floatingNavigationBar),
    );
    void select(int index) => go(_tabs[index]);
    final items = _tabs.map((tab) => tab.item(l)).toList();
    return SafeArea(
      top: false,
      bottom: false,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: floating
                ? NavigationDock(
                    destinations: [
                      for (final (label, glyph) in items)
                        NavigationDockDestination(glyph: glyph, label: label),
                    ],
                    selectedIndex: selected,
                    onSelected: select,
                  )
                : NavigationBar(
                    destinations: [
                      for (final (i, item) in items.indexed)
                        NavigationDestination(
                          icon: AnimatedGlyph(
                            glyph: item.$2,
                            filled: selected == i,
                          ),
                          label: item.$1,
                        ),
                    ],
                    selectedIndex: selected,
                    onDestinationSelected: select,
                  ),
          ),
          Padding(
            padding: EdgeInsets.only(
              right: 14,
              bottom:
                  NavigationDock.insetOf(context) -
                  NavigationDock.heightOf(context) / 2 -
                  26,
            ),
            child: _AssistantButton(go: go),
          ),
        ],
      ),
    );
  }
}

class _Settings extends StatelessWidget {
  const _Settings({required this.panel, required this.go});
  final UserPanel panel;
  final _Go go;

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final local = panel.account.localProfile != null;
    Widget row(_Page page) {
      final (name, glyph) = page.item(l);
      return ListItem(
        leading: GlyphIcon(glyph),
        title: Text(name),
        trailing: const GlyphIcon(AppGlyphs.chevronForward, size: 16),
        onTap: () => go(page),
      );
    }

    Widget group(List<Widget> children) => Card(
      inert: true,
      padding: EdgeInsets.zero,
      child: Column(mainAxisSize: MainAxisSize.min, children: children),
    );
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(16, 8, 16, 20 + context.bottomInset),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 16,
            children: [
              if (system.isDesktop) group(const [SystemProxyItem(), TUNItem()]),
              group([
                if (!local)
                  ListItem(
                    leading: const GlyphIcon(AppGlyphs.account),
                    title: Text(l.panelProfile),
                    subtitle: Text(panel.account.email),
                    onTap: () => go(_Page.profile),
                  ),
                PanelHostButton(
                  host: panel.api.host,
                  select: panel.busy ? null : panel.selectHost,
                ),
              ]),
              if (!local)
                group([row(_Page.plans), row(_Page.orders), row(_Page.cards)]),
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 6,
                children: [
                  Text(
                    l.startupAndBackground,
                    style: AppTextStyle.headline.of(context),
                  ),
                  group(startupItems(l)),
                  Text(l.autoRunDesc, style: AppTextStyle.footnote.of(context)),
                ],
              ),
              group([
                ListItem.open(
                  leading: const GlyphIcon(AppGlyphs.paintbrush),
                  title: Text(l.theme),
                  widget: const ThemeView(),
                ),
                if (system.isAndroid)
                  ListItem.open(
                    leading: const GlyphIcon(AppGlyphs.appsList),
                    title: Text(l.appAccessControl),
                    widget: const AccessView(),
                  ),
                row(_Page.studio),
                const TailscaleEntry(),
                row(_Page.servers),
              ]),
              group([
                row(_Page.docs),
                if (!local) ...[row(_Page.tickets), row(_Page.invite)],
              ]),
              TextButton(
                onPressed: panel.busy && !local ? null : panel.logout,
                child: Text(l.panelLogout),
              ),
              group([row(_Page.about)]),
            ],
          ),
        ),
      ),
    );
  }
}

class _PanelAbout extends StatelessWidget {
  const _PanelAbout();

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(16, 32, 16, 32 + context.bottomInset),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Column(
            spacing: 12,
            children: [
              Image.asset('assets/images/icon.png', width: 88, height: 88),
              Text(appName, style: AppTextStyle.title1.of(context)),
              Text(
                'v${globalState.packageInfo.version}',
                style: AppTextStyle.subheadline
                    .of(context)
                    .copyWith(color: context.colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 8),
              const _ReleaseControls(),
              Card(
                inert: true,
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 14,
                  children: [
                    Text(l.panelOrigin, style: AppTextStyle.body.of(context)),
                    ListItem(
                      leading: const GlyphIcon(AppGlyphs.code),
                      title: const Text('FlClash'),
                      subtitle: const Text('v0.9.7 · 3bd22c49'),
                      trailing: const GlyphIcon(AppGlyphs.openExternal),
                      onTap: () => dialogs.openUrl(
                        'https://github.com/concord-net/FlClash/tree/3bd22c49',
                      ),
                    ),
                    ListItem(
                      leading: const GlyphIcon(AppGlyphs.rules),
                      title: Text(l.disclaimerLicenseTitle),
                      subtitle: const Text('GNU GPL v3'),
                      trailing: const GlyphIcon(AppGlyphs.openExternal),
                      onTap: () => dialogs.openUrl(
                        'https://www.gnu.org/licenses/gpl-3.0.html',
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

class _ReleaseControls extends ConsumerWidget {
  const _ReleaseControls();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.appLocalizations;
    final release = ref.watch(panelReleaseProvider);
    final update = ref.watch(appUpdateStateProvider);
    final action = ref.read(updateActionProvider.notifier);
    final tag = release.tag;
    final newer =
        tag != null &&
        ReleaseVersion.tryParse(tag)! >
            installedReleaseVersion(globalState.packageInfo.version);
    return Card(
      inert: true,
      padding: const EdgeInsets.all(18),
      child: Column(
        spacing: 12,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (release.failed) Text('${l.updateFailed} · ${l.retry}'),
          if (tag != null && !release.failed)
            Text(newer ? '${l.discoverNewVersion} $tag' : l.checkUpdateError),
          if (release.checking) const LinearProgressIndicator(),
          FilledButton(
            onPressed: release.checking
                ? null
                : () => ref.read(panelReleaseProvider.notifier).check(),
            child: Text(release.checking ? l.loading : l.checkUpdate),
          ),
          if (update case UpdateDownloading(
            :final received,
            :final total,
            :final tag,
          )) ...[
            Text('${l.downloadingUpdate} $tag · ${received.traffic.show}'),
            LinearProgressIndicator(
              value: total > 0 ? (received / total).clamp(0, 1) : null,
            ),
            TextButton(onPressed: action.cancelDownload, child: Text(l.cancel)),
          ] else if (update case UpdateReady(:final tag)) ...[
            FilledButton(
              onPressed: action.install,
              child: Text('${l.installUpdate} $tag'),
            ),
            TextButton(onPressed: action.discard, child: Text(l.delete)),
          ] else if (tag != null)
            TextButton(
              onPressed: update is UpdateIdle ? action.downloadLatest : null,
              child: Text('${l.download} $tag'),
            ),
          TextButton(
            onPressed: () => dialogs.openUrl(
              'https://github.com/$repository/releases/latest',
            ),
            child: const Text('GitHub Releases'),
          ),
        ],
      ),
    );
  }
}
