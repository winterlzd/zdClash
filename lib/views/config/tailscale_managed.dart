part of 'tailscale.dart';

class _ServiceItem extends ConsumerWidget {
  const _ServiceItem(this.managed);
  final bool managed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.appLocalizations;
    String label(bool value) =>
        value ? l.panelDashboardName : l.tailnetOfficial;
    return ListItem(
      title: Text(l.tailnetService),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: TooltipLabel(
              label(managed),
              style: context.listValueStyle,
              maxLines: 1,
            ),
          ),
          const GlyphIcon(AppGlyphs.chevronForward),
        ],
      ),
      onTap: () async {
        final selected = await showNestedSheet<bool>(
          context,
          builder: (context) => SelectionSheet<bool>(
            title: l.tailnetService,
            sections: const [
              SelectionSection(items: [true, false]),
            ],
            labelBuilder: label,
            selectedOf: (_) => managed,
            onSelected: Navigator.of(context).pop,
          ),
        );
        if (selected == null ||
            selected == managed ||
            !context.mounted ||
            ref.read(tailscaleSettingProvider).managed != managed) {
          return;
        }
        await _updateTailscale(
          ref,
          (s) => s.registration,
          (s) => s.copyWith(
            controlUrl: selected ? zhendongControl : tailscaleControl,
            authKey: '',
            enable: false,
            ephemeral: false,
            exitNode: '',
          ),
        );
      },
    );
  }
}

String _managedError(AppLocalizations l, int? code) => switch (code) {
  401 => l.panelSession,
  402 || 403 => l.tailnetAccountUnavailable,
  404 => l.tailnetPeerGone,
  409 => l.tailnetDeviceLimit,
  422 => l.tailnetDeviceNameHint,
  null => l.tailnetManageHint,
  _ => l.tailnetManagedFailure,
};

Future<void> _retryRegistration(WidgetRef ref) async {
  final code = ref.read(tailnetRegistrationProvider).value;
  if (code == 410 || code == 404) {
    try {
      await ref.read(coreHandlerProvider).api.loginTailnet();
    } catch (_) {
      if (ref.context.mounted) {
        dialogs.showBanner(
          ref.context.appLocalizations.tailnetManagedFailure,
          level: BannerLevel.error,
        );
      }
    }
  } else {
    ref.invalidate(tailnetRegistrationProvider);
  }
}

void _openDevices(BuildContext context) =>
    unawaited(pushNestedPage<void>(context, const _ManagedDevicesView()));

class _ManageDevicesItem extends StatelessWidget {
  const _ManageDevicesItem();

  @override
  Widget build(BuildContext context) => ListItem(
    title: Text(context.appLocalizations.tailnetManage),
    trailing: const GlyphIcon(AppGlyphs.chevronForward),
    onTap: () => _openDevices(context),
  );
}

class _ManagedDevicesView extends ConsumerStatefulWidget {
  const _ManagedDevicesView();

  @override
  ConsumerState<_ManagedDevicesView> createState() => _ManagedDevicesState();
}

class _ManagedDevicesState extends ConsumerState<_ManagedDevicesView> {
  bool _busy = false;
  static final _label = RegExp(r'^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$');

  Future<void> _edit(ManagedDevice device, {required bool remove}) async {
    if (_busy) return;
    final client = ref.read(managedClientProvider);
    if (client == null) return;
    final l = context.appLocalizations;
    String? name;
    if (remove) {
      final confirmed = await dialogs.showMessage(
        context: context,
        title: device.name,
        message: TextSpan(text: l.tailnetDeviceDelete),
        confirmText: l.remove,
        destructive: true,
      );
      if (confirmed != true) return;
    } else {
      name = (await dialogs.showCommonDialog<String>(
        child: InputDialog(
          title: l.rename,
          value: device.name,
          hintText: l.deviceName,
          validator: (value) => _label.hasMatch(value?.trim() ?? '')
              ? null
              : l.tailnetDeviceNameHint,
        ),
      ))?.trim();
      if (name == null || name == device.name) return;
    }
    if (!mounted || _busy || ref.read(managedClientProvider) != client) return;
    final own = ref.read(tailnetStatusProvider).current?.own;
    final local = own != null && device.addresses.any(own.addrs.contains);
    setState(() => _busy = true);
    try {
      final result = await client.send({
        'action': remove ? 'delete' : 'rename',
        'device': device.id,
        'name': ?name,
      });
      if (!mounted || ref.read(managedClientProvider) != client) return;
      if (result.status != 200) {
        dialogs.showBanner(
          _managedError(l, result.status),
          level: BannerLevel.error,
        );
      } else if (remove && local) {
        ref
            .read(tailscaleSettingProvider.notifier)
            .update((s) => s.copyWith(enable: false, exitNode: ''));
      } else if (remove && ref.read(tailnetRegistrationProvider).value == 409) {
        ref.invalidate(tailnetRegistrationProvider);
      }
      ref.invalidate(managedDeviceListProvider);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(managedDeviceListProvider);
    final devices = data.value;
    final l = context.appLocalizations;
    final busy = data.isLoading || _busy;
    void refresh() => ref.invalidate(managedDeviceListProvider);
    return Scaffold(
      title: l.tailnetManage,
      isLoading: busy,
      iconActions: [
        if (!busy)
          IconButtonData(
            glyph: AppGlyphs.refresh,
            tooltip: l.update,
            onPressed: refresh,
          ),
      ],
      body: _TailnetPane(
        child: devices == null || devices.status != 200
            ? data.isLoading
                  ? const SizedBox.shrink()
                  : SectionsView(
                      children: [
                        generateSection(
                          footer: _managedError(l, devices?.status),
                          items: [
                            ListItem(title: Text(l.retry), onTap: refresh),
                          ],
                        ),
                      ],
                    )
            : _list(devices),
      ),
    );
  }

  Widget _list(ManagedDevices result) {
    final l = context.appLocalizations;
    final devices = result.devices;
    final active = devices.where((device) => !device.expired).length;
    final quota = result.limit > 0 ? '$active/${result.limit}' : '$active';
    final local = ref.watch(
      tailnetStatusProvider.select((s) => s.current?.own),
    );
    Widget row(ManagedDevice device) {
      final here = local != null && device.addresses.any(local.addrs.contains);
      final status = device.expired
          ? l.tailnetExpired
          : device.online
          ? l.connected
          : device.lastSeen == null
          ? l.disconnected
          : l.lastSeenAt(device.lastSeen!.toLocal().show);
      return ListItem(
        key: ValueKey(device.id),
        title: Text(device.name),
        subtitle: Text(
          [
            if (here) l.tailnetThisDevice,
            status,
            ...device.addresses,
          ].join('\n'),
          style: context.listCaptionStyle.toTabular,
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              tooltip: l.rename,
              icon: const GlyphIcon(AppGlyphs.edit),
              onPressed: _busy ? null : () => _edit(device, remove: false),
            ),
            IconButton(
              tooltip: l.remove,
              icon: const GlyphIcon(AppGlyphs.delete),
              onPressed: _busy ? null : () => _edit(device, remove: true),
            ),
          ],
        ),
      );
    }

    return ArrivalCacheExtentBuilder(
      builder: (cache) => CustomScrollView(
        scrollCacheExtent: cache,
        slivers: [
          SliverPadding(
            padding: context.listInsets.page(
              top: context.contentTopPadding,
              bottom: context.bottomInset + context.listInsets.margin,
            ),
            sliver: SliverMainAxisGroup(
              slivers: [
                if (!result.enabled || devices.isEmpty)
                  SliverToBoxAdapter(
                    child: generateSection(
                      items: [
                        ListItem(
                          title: Text(
                            result.enabled
                                ? l.noData
                                : l.tailnetAccountUnavailable,
                          ),
                        ),
                      ],
                    ),
                  ),
                if (devices.isNotEmpty)
                  generateSliverSection(
                    title: [l.meshDevices, quota].join('  '),
                    items: devices,
                    itemBuilder: row,
                    last: true,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
