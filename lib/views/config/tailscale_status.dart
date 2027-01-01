part of 'tailscale.dart';

void openTailnet(BuildContext context) => unawaited(
  showNestedExtend<void>(context, builder: (_) => const TailnetView()),
);

class TailnetView extends ConsumerWidget {
  const TailnetView({super.key, this.fromSettings = false});

  final bool fromSettings;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
    title: context.appLocalizations.tailscale,
    iconActions: [
      if (!fromSettings && ref.watch(tailnetPhaseProvider) != TailnetPhase.off)
        IconButtonData(
          glyph: AppGlyphs.settings,
          tooltip: context.appLocalizations.tailnetSettings,
          onPressed: () =>
              unawaited(pushNestedPage<void>(context, const TailscaleView())),
        ),
    ],
    body: _TailnetPane(child: _TailnetBody(fromSettings)),
  );
}

class _TailnetBody extends ConsumerWidget {
  const _TailnetBody(this.fromSettings);

  final bool fromSettings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final phase = ref.watch(tailnetPhaseProvider);
    if (phase != TailnetPhase.connected) {
      return Column(
        children: [
          Expanded(
            child: phase == TailnetPhase.off
                ? const _ConnectionSettings(home: true)
                : _ConnectionPrompt(phase, fromSettings),
          ),
          const _SavedExit(),
        ],
      );
    }
    final status = ref.watch(tailnetStatusProvider).current;
    return status == null
        ? const SizedBox.shrink()
        : _Connected(status, key: ValueKey(status.localNode));
  }
}

class _SavedExit extends ConsumerWidget {
  const _SavedExit();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.appLocalizations;
    final saved = ref.watch(tailscaleSettingProvider.select((s) => s.exitNode));
    if (saved.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: context.listInsets.page(
        bottom: context.listInsets.margin + context.bottomInset,
      ),
      child: generateGroup([
        ListItem(
          title: Text(l.tailnetSavedExit(saved)),
          trailing: Text(l.clearText, style: context.listValueStyle),
          onTap: () {
            if (ref.read(tailscaleSettingProvider).exitNode == saved) {
              _updateTailscale(
                ref,
                (s) => s.exitNode,
                (s) => s.copyWith(exitNode: ''),
              );
            }
          },
        ),
      ]),
    );
  }
}

class _ConnectionPrompt extends ConsumerWidget {
  const _ConnectionPrompt(this.phase, this.fromSettings);

  final TailnetPhase phase;
  final bool fromSettings;

  void _openSettings(BuildContext context) {
    if (fromSettings) {
      Navigator.of(context).pop();
    } else {
      unawaited(pushNestedPage<void>(context, const TailscaleView()));
    }
  }

  Widget _prompt(
    BuildContext context, {
    required TailnetPhase scene,
    required String label,
    required String description,
    bool stopped = false,
    Widget? action,
  }) => Align(
    alignment: const Alignment(0, -0.2),
    child: SingleChildScrollView(
      padding: context.listInsets.page(
        top: context.contentTopPadding,
        bottom: context.bottomInset + context.listInsets.margin,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TailnetScene(
            phase: scene,
            stopped: stopped,
            ring: context.surfaceLevel.colorOf(context.colorScheme),
          ),
          const SizedBox(height: infoSectionSpacing),
          Text(
            label,
            textAlign: TextAlign.center,
            style: AppTextStyle.headline.of(context),
          ),
          const SizedBox(height: infoSectionContentGap),
          Text(
            description,
            textAlign: TextAlign.center,
            style: AppTextStyle.subheadline
                .of(context)
                .copyWith(color: context.colorScheme.onSurfaceVariant),
          ),
          if (action != null) ...[
            const SizedBox(height: infoSectionSpacing),
            action,
          ],
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.appLocalizations;
    final snapshot = ref.watch(tailnetStatusProvider);
    final status = snapshot.current;
    final stopped = status?.state == MeshState.stopped;
    TonalButton button(String label, VoidCallback onPressed) => TonalButton(
      size: TonalButtonSize.bar,
      label: label,
      onPressed: onPressed,
    );

    final managed = ref.watch(
      tailscaleSettingProvider.select((s) => s.managed),
    );
    if (managed &&
        phase == TailnetPhase.failed &&
        status?.state == MeshState.needsLogin) {
      final code = ref.watch(tailnetRegistrationProvider).value;
      return _prompt(
        context,
        scene: phase,
        label: l.tailnetLoginFailed,
        description: _managedError(l, code),
        action: Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: WrapAlignment.center,
          children: [
            if (code == 409)
              button(l.tailnetManage, () => _openDevices(context)),
            button(l.retry, () => unawaited(_retryRegistration(ref))),
          ],
        ),
      );
    }
    return switch (phase) {
      TailnetPhase.needsLogin => _prompt(
        context,
        scene: phase,
        label: status?.loginError.isNotEmpty == true
            ? l.tailnetLoginFailed
            : l.needsSignIn,
        description: l.tailnetSignInDesc,
        action: button(
          l.authKey,
          () => unawaited(
            _AuthKeyItem.edit(
              context,
              ref,
              ref.read(tailscaleSettingProvider).authKey,
            ),
          ),
        ),
      ),
      TailnetPhase.idle => _prompt(
        context,
        scene: phase,
        label: l.notRunning,
        description: l.tailnetStartHint,
      ),
      TailnetPhase.needsApproval => _prompt(
        context,
        scene: phase,
        label: l.tailnetApprovalTitle,
        description: [
          if (status != null && status.name.isNotEmpty) status.name,
          l.tailnetApprovalDesc,
        ].join('\n'),
      ),
      TailnetPhase.suspended => _prompt(
        context,
        scene: TailnetPhase.idle,
        label: l.suspended,
        description: l.tailnetSuspendedDesc,
      ),
      _ when snapshot.hasError || stopped => _prompt(
        context,
        scene: stopped ? TailnetPhase.idle : TailnetPhase.failed,
        stopped: stopped,
        label: stopped ? l.disconnected : l.tailnetWatchFailed,
        description: l.tailnetRetryHint,
        action: button(l.retry, () => ref.invalidate(tailnetStatusProvider)),
      ),
      TailnetPhase.failed => _prompt(
        context,
        scene: phase,
        label: l.tailnetFailedTitle,
        description: managed
            ? status == null
                  ? l.tailnetManagedProxy
                  : l.tailnetManagedFailure
            : status == null
            ? l.tailnetProxyRequired
            : l.tailnetFailureHint,
        action: button(l.openSettings, () => _openSettings(context)),
      ),
      _ when ref.watch(coreStatusProvider) != CoreStatus.connected => _prompt(
        context,
        scene: TailnetPhase.idle,
        label: l.tailnetWaiting,
        description: l.tailnetStartHint,
      ),
      _ => _prompt(
        context,
        scene: status == null ? TailnetPhase.idle : phase,
        label: l.connecting,
        description: l.tailnetConnectingDesc,
      ),
    };
  }
}

class _Summary extends StatelessWidget {
  const _Summary(this.status, this.samples, {required this.managed});
  final bool managed;
  final MeshStatus status;
  final _TrafficSamples samples;

  @override
  Widget build(BuildContext context) {
    final own = status.own;
    final l = context.appLocalizations;
    return Column(
      children: [
        _Totals(status, samples),
        generateSection(
          title: l.tailnetThisDevice,
          footer: [
            if (status.exitNode.isNotEmpty) l.meshExitNodeNote,
            managed ? l.tailnetManagedPathNote : l.tailnetPathNote,
          ].join(' '),
          items: [
            if (own != null)
              ListItem(
                leading: const GlyphIcon(AppGlyphs.computer),
                title: Text(status.nameOf(own)),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final address in own.addrs)
                      Text(address, style: context.listCaptionStyle.toTabular),
                  ],
                ),
                trailing: const GlyphIcon(AppGlyphs.chevronForward),
                onTap: () => unawaited(
                  showNestedSheet<void>(
                    context,
                    builder: (_) =>
                        _PeerSheet(id: own.id, local: true, samples: samples),
                  ),
                ),
              ),
            const _TailnetProxy(inline: true),
            _ExitNodeItem(status),
          ],
        ),
      ],
    );
  }
}

class _ExitNodeItem extends ConsumerWidget {
  const _ExitNodeItem(this.status);
  final MeshStatus status;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.appLocalizations;
    final saved = ref.watch(tailscaleSettingProvider.select((s) => s.exitNode));
    final pending = ref.watch(tailnetExitProvider);
    final actual = status.exitPeer;
    final candidates = status.peers.where(
      (p) => p.exitOption && p.online && p.addrs.isNotEmpty,
    );
    final byId = {for (final p in candidates) p.id: p};
    final names = <String>{};
    final duplicate = {
      for (final p in byId.values)
        if (!names.add(status.nameOf(p))) status.nameOf(p),
    };
    final mismatch =
        saved.isNotEmpty &&
        saved != actual?.name &&
        !(actual?.addrs.contains(saved) ?? false);
    final current = status.exitNode.isNotEmpty
        ? status.exitNode
        : mismatch
        ? null
        : '';
    String label(String? id) {
      if (id == '') return l.tailnetNoExit;
      final p = byId[id];
      if (p == null) {
        return actual == null ? l.tailnetUnavailable : status.nameOf(actual);
      }
      final name = status.nameOf(p);
      return duplicate.contains(name) ? '$name (${p.addrs.first})' : name;
    }

    final title = Text(l.exitNode);
    const icon = GlyphIcon(AppGlyphs.swap);
    if (pending != null || byId.isEmpty && current == '') {
      return ListItem(
        leading: icon,
        title: title,
        subtitle: pending == null
            ? null
            : Text(
                l.tailnetSwitching(pending.isEmpty ? l.tailnetNoExit : pending),
              ),
        trailing: pending == null
            ? Text(l.tailnetNoCandidates)
            : Row(
                mainAxisSize: MainAxisSize.min,
                spacing: infoSectionContentGap,
                children: [
                  Flexible(child: Text(label(current))),
                  const ActivityIndicator(),
                ],
              ),
      );
    }
    final node = _runningNode(ref, status);
    return ListItem<String?>.options(
      leading: icon,
      title: title,
      subtitle: mismatch ? Text(l.tailnetSavedExit(saved)) : null,
      value: current,
      options: ['', ...byId.keys],
      textBuilder: label,
      onChanged: (id) {
        if (id == null ||
            id == current && !mismatch ||
            !context.mounted ||
            node == null) {
          return;
        }
        final latest = ref.read(tailnetStatusProvider).current;
        if (_runningNode(ref, latest) != node ||
            latest?.exitNode != status.exitNode ||
            ref.read(tailscaleSettingProvider).exitNode != saved) {
          return;
        }
        unawaited(ref.read(tailnetExitProvider.notifier).select(byId[id]));
      },
    );
  }
}
