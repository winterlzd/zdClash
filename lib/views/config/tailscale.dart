import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/form/form.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/dashboard/style.dart';
import 'package:fl_clash/views/dashboard/widgets/tailnet_hero.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

part 'tailscale_devices.dart';
part 'tailscale_traffic.dart';
part 'tailscale_inbound.dart';
part 'tailscale_status.dart';
part 'tailscale_managed.dart';

class _TailnetPane extends StatelessWidget {
  const _TailnetPane({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 840),
      child: child,
    ),
  );
}

Future<void> _updateTailscale(
  WidgetRef ref,
  Object Function(Tailscale) select,
  Tailscale Function(Tailscale) update, {
  TailnetPick? pick,
}) {
  final context = ref.context;
  final l = context.appLocalizations;
  return ref
      .read(setupActionProvider.notifier)
      .updateTailnet(
        select,
        update,
        pick: pick,
        confirm: (state, disabling, identity) async {
          if (!context.mounted) return false;
          final joining =
              state == MeshState.needsLogin ||
              state == MeshState.needsApproval ||
              state == MeshState.starting;
          final text = disabling
              ? l.tailnetStopTip
              : [
                  if (joining)
                    l.tailnetJoinAgain
                  else if (state == MeshState.running)
                    l.tailnetReconnectTip
                  else
                    l.tailnetMayInterrupt,
                  if (identity && !joining) l.tailnetSignInAgain,
                ].join(' ');
          return await dialogs.showMessage(
                context: context,
                title: disabling ? l.tailnetTurnOff : l.tailnetChange,
                message: TextSpan(text: text),
                confirmText: disabling
                    ? l.turnOff
                    : state == MeshState.running
                    ? l.tailnetReconnect
                    : l.save,
                destructive: disabling,
              ) ==
              true;
        },
      );
}

ConfigToggleItem _tailscaleToggle({
  Widget? leading,
  required ConfigLabel title,
  required bool Function(Tailscale state) select,
  required Tailscale Function(Tailscale state, bool value) update,
}) {
  return ConfigToggleItem(
    leading: leading,
    title: title,
    selector: tailscaleSettingProvider.select(select),
    onChanged: (ref, value) =>
        _updateTailscale(ref, select, (state) => update(state, value)),
  );
}

class TailscaleEntry extends StatelessWidget {
  const TailscaleEntry({super.key});

  @override
  Widget build(BuildContext context) {
    return ListItem.open(
      title: Text(context.appLocalizations.tailscale),
      leading: const GlyphIcon(AppGlyphs.computer),
      widget: const TailnetView(),
    );
  }
}

class TailscaleView extends StatelessWidget {
  const TailscaleView({super.key, this.isAndroid});

  final bool? isAndroid;

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    return Scaffold(
      title: l.tailnetSettings,
      body: _TailnetPane(child: _ConnectionSettings(isAndroid: isAndroid)),
    );
  }
}

class _ConnectionSettings extends ConsumerWidget {
  const _ConnectionSettings({this.isAndroid, this.home = false});
  final bool? isAndroid;
  final bool home;

  Future<void> _toggle(WidgetRef ref, bool enable) async {
    final context = ref.context;
    final settings = ref.read(tailscaleSettingProvider);
    var key = settings.authKey;
    if (enable) {
      final profile = ref.read(currentProfileProvider);
      if (profile == null) {
        dialogs.showBanner(
          context.appLocalizations.tailnetProxyNoProfile,
          level: BannerLevel.warning,
        );
        return;
      }
      final targets = tailnetTargetsProvider(profile.id);
      final hold = ref.listenManual(targets, (_, _) {});
      try {
        if (ref.read(targets).hasError) ref.invalidate(targets);
        final names = await ref.read(targets.future);
        if (!context.mounted ||
            ref.read(currentProfileProvider)?.id != profile.id) {
          return;
        }
        if (!names.contains(profile.overrides.tailscaleDialerProxy ?? '')) {
          await _TailnetProxy.choose(ref, profile);
        }
        if (!context.mounted) return;
        final current = ref.read(currentProfileProvider);
        if (current?.id != profile.id ||
            !names.contains(current?.overrides.tailscaleDialerProxy ?? '') ||
            settings != ref.read(tailscaleSettingProvider)) {
          return;
        }
      } catch (_) {
        if (context.mounted) {
          dialogs.showBanner(
            context.appLocalizations.tailnetProxyRequired,
            level: BannerLevel.warning,
          );
        }
        return;
      } finally {
        hold.close();
      }
      if (settings.official && !isTailnetKey(key)) {
        final input = await _AuthKeyItem.request(context);
        if (!context.mounted ||
            input == null ||
            ref.read(currentProfileProvider)?.id != profile.id ||
            settings != ref.read(tailscaleSettingProvider)) {
          return;
        }
        key = input;
      }
    }
    if (context.mounted) {
      await _updateTailscale(
        ref,
        (s) => (s.enable, s.registration),
        (s) => s.copyWith(enable: enable, authKey: s.managed ? '' : key),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.appLocalizations;
    final managed = ref.watch(
      tailscaleSettingProvider.select((s) => s.managed),
    );
    final tun = (isAndroid ?? system.isAndroid)
        ? ref.watch(vpnSettingProvider.select((s) => s.enable))
        : ref.watch(patchClashConfigProvider.select((s) => s.tun.enable));
    return SectionsView(
      bottom: context.listInsets.margin,
      children: [
        generateSection(
          footer: tun ? null : l.meshTunOffNote,
          items: [
            _ServiceItem(managed),
            ConfigToggleItem(
              leading: const GlyphIcon(AppGlyphs.computer),
              title: (l) => l.enableTailscale,
              selector: tailscaleSettingProvider.select((s) => s.enable),
              onChanged: _toggle,
            ),
            if (!home && ref.watch(tailnetLiveProvider)) const _StatusItem(),
          ],
        ),
        if (managed)
          generateSection(
            footer: l.tailnetManagedNote,
            items: [const _ManageDevicesItem()],
          )
        else
          generateSection(
            title: l.tailnetOfficial,
            footer: l.tailnetNotice,
            items: [
              const _AuthKeyItem(),
              ListItem(
                title: Text(l.tailnetKeys),
                trailing: const GlyphIcon(AppGlyphs.link),
                onTap: () => dialogs.openUrl(
                  'https://login.tailscale.com/admin/settings/keys',
                ),
              ),
              ListItem(
                title: Text(l.tailnetWebsite),
                trailing: const GlyphIcon(AppGlyphs.link),
                onTap: () => dialogs.openUrl('https://tailscale.com/'),
              ),
            ],
          ),
        const _TailnetProxy(),
        if (!managed) const _SignOutSection(),
        _AdvancedSettings(managed),
      ],
    );
  }
}

class _AdvancedSettings extends StatefulWidget {
  const _AdvancedSettings(this.managed);
  final bool managed;
  @override
  State<_AdvancedSettings> createState() => _AdvancedSettingsState();
}

class _AdvancedSettingsState extends State<_AdvancedSettings> {
  bool expanded = false;
  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    return Column(
      children: [
        generateSection(
          items: [
            ListItem(
              title: Text(l.tailnetAdvanced),
              trailing: GlyphIcon(
                expanded ? AppGlyphs.chevronDown : AppGlyphs.chevronForward,
              ),
              onTap: () => setState(() => expanded = !expanded),
            ),
          ],
        ),
        if (expanded) ...[
          generateSection(
            title: l.tailnetThisDevice,
            items: [
              const _DeviceName(),
              if (!widget.managed)
                _tailscaleToggle(
                  title: (l) => l.ephemeralDevice,
                  select: (s) => s.ephemeral,
                  update: (s, value) => s.copyWith(ephemeral: value),
                ),
            ],
          ),
          generateSection(
            title: l.tailnetRouting,
            items: [
              _tailscaleToggle(
                title: (l) => l.acceptSubnetRoutes,
                select: (s) => s.acceptRoutes,
                update: (s, value) => s.copyWith(acceptRoutes: value),
              ),
              _tailscaleToggle(
                title: (l) => l.exitNodeLanAccess,
                select: (s) => s.exitNodeAllowLanAccess,
                update: (s, value) => s.copyWith(exitNodeAllowLanAccess: value),
              ),
            ],
          ),
          const _InboundPortsSection(),
        ],
      ],
    );
  }
}

class _StatusItem extends ConsumerWidget {
  const _StatusItem();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final phase = ref.watch(tailnetPhaseProvider);
    final color = switch (phase) {
      TailnetPhase.needsLogin ||
      TailnetPhase.needsApproval => context.colorScheme.warning,
      TailnetPhase.failed => context.colorScheme.error,
      _ => null,
    };
    return ListItem.open(
      title: Text(context.appLocalizations.status),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 4,
        children: [
          Text(
            phase.label,
            style: context.listValueStyle.copyWith(color: color),
          ),
          const GlyphIcon(AppGlyphs.chevronForward),
        ],
      ),
      widget: const TailnetView(fromSettings: true),
    );
  }
}

class _TailnetProxy extends ConsumerWidget {
  const _TailnetProxy({this.inline = false});
  final bool inline;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.appLocalizations;
    final id = ref.watch(currentProfileIdProvider);
    final profile = id == null ? null : ref.watch(profileProvider(id));
    final name =
        profile?.overrides.tailscaleDialerProxy ??
        (inline ? appliedTailnetProxy : null);
    final data = name == null || id == null
        ? null
        : ref.watch(tailnetTargetsProvider(id));
    final missing =
        name != null &&
        (data?.hasError == true || data?.value?.contains(name) == false);
    final style = context.listValueStyle.copyWith(
      color: missing ? context.colorScheme.error : null,
    );
    final label = TooltipLabel(name ?? l.select, style: style, maxLines: 1);
    final row = ListItem(
      title: Text(l.tailnetProxy),
      onTap: profile == null ? null : () => choose(ref, profile),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(child: label),
          const GlyphIcon(AppGlyphs.chevronForward),
        ],
      ),
    );
    if (inline) return row;
    final managed = ref.watch(
      tailscaleSettingProvider.select((s) => s.managed),
    );
    return generateSection(
      footer: profile == null
          ? l.tailnetProxyNoProfile
          : missing || name == null
          ? managed
                ? l.tailnetManagedProxy
                : l.tailnetProxyRequired
          : l.tailnetProxyNote(profile.realLabel),
      items: [profile == null ? Opacity(opacity: 0.38, child: row) : row],
    );
  }

  static Future<void> choose(WidgetRef ref, Profile profile) async {
    final context = ref.context;
    final l = context.appLocalizations;
    final id = profile.id;
    final name = profile.overrides.tailscaleDialerProxy ?? '';
    final targets = tailnetTargetsProvider(id);
    if (ref.read(targets).hasError) ref.invalidate(targets);
    final hold = ref.listenManual(targets, (_, _) {});
    final selected = ref.listenManual(
      currentProfileIdProvider,
      (_, _) => hold.close(),
    );
    final exists = ref.listenManual(profilesProvider, (_, rows) {
      if (rows.getProfile(id) == null) hold.close();
    });
    try {
      final choice = await showNestedSheet<String>(
        context,
        builder: (context) => Consumer(
          builder: (_, ref, _) {
            final data = ref.watch(targets);
            final names = data.value;
            return SelectionSheet<String>(
              title: l.tailnetProxy,
              emptyLabel: ref.watch(tailscaleSettingProvider).managed
                  ? l.tailnetManagedProxy
                  : l.tailnetProxyRequired,
              loadingStatus: data.isLoading
                  ? const NullStatus(
                      illustration: NullStatusIllustration.proxies,
                    )
                  : null,
              sections: [
                if (names != null)
                  for (final (label, items) in [
                    (l.proxyGroup, names.groups),
                    (l.proxies, names.nodes),
                  ])
                    if (items.isNotEmpty)
                      SelectionSection(
                        label: label,
                        items: items.keys.toList(),
                        subtitleBuilder: (_, key) => items[key],
                      ),
              ],
              labelBuilder: (value) => value,
              selectedOf: (_) => name,
              onSelected: Navigator.of(context).pop,
            );
          },
        ),
      );
      if (choice == null ||
          choice.isEmpty ||
          choice == name ||
          hold.closed ||
          !context.mounted) {
        return;
      }
      await _updateTailscale(
        ref,
        (s) => s.enable,
        (s) => s,
        pick: (
          profile: profile,
          name: choice,
          valid: () => context.mounted && !hold.closed,
        ),
      );
    } finally {
      hold.close();
      selected.close();
      exists.close();
    }
  }
}

class _DeviceName extends ConsumerWidget {
  const _DeviceName();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.appLocalizations;
    String select(Tailscale s) => s.hostname;
    final value = ref.watch(tailscaleSettingProvider.select(select));
    final title = l.deviceName;
    final name = ref.watch(tailnetDefaultHostnameProvider).value;
    final hint = name == null || name.isEmpty
        ? l.optional
        : l.optionalUsesNamed(name);
    final empty = name ?? l.optional;
    return ListItem.input(
      title: Text(title),
      trailing: Text(
        value.isEmpty ? empty : value,
        style: context.listValueStyle,
      ),
      dialogTitle: title,
      value: value,
      hintText: hint,
      keyboardType: null,
      validator: (text) {
        final input = text?.trim() ?? '';
        if (input.isEmpty) return null;
        return validateHost(input, l);
      },
      onChanged: (input) {
        if (input == null ||
            !context.mounted ||
            select(ref.read(tailscaleSettingProvider)) != value) {
          return;
        }
        final text = input.trim();
        _updateTailscale(ref, select, (s) => s.copyWith(hostname: text));
      },
    );
  }
}

({Record identity, Record registration, bool retiresKey, CoreApi api})?
_runningNode(WidgetRef ref, MeshStatus? status) {
  final active = appliedTailnet;
  if (active == null ||
      !active.enable ||
      status == null ||
      status.state != MeshState.running) {
    return null;
  }
  final core = ref.read(coreHandlerProvider);
  return (
    registration: active.registration,
    identity: (status.localNode, core.session),
    retiresKey: active.authKey.isNotEmpty && !active.ephemeral,
    api: core.api,
  );
}

class _SignOutSection extends ConsumerWidget {
  const _SignOutSection();

  Future<void> _signOut(BuildContext context, WidgetRef ref) async {
    final l = context.appLocalizations;
    final node = _runningNode(ref, ref.read(tailnetStatusProvider).current);
    if (node == null) return;
    late final ProviderSubscription<AsyncValue<MeshStatus?>> watch;
    watch = ref.listenManual(tailnetStatusProvider, (_, next) {
      if (_runningNode(ref, next.current) != node) watch.close();
    });
    try {
      final confirmed = await dialogs.showMessage(
        context: context,
        title: l.signOut,
        message: TextSpan(
          text: [
            l.signOutTailscaleTip,
            if (node.retiresKey) l.signOutAuthKeyTip,
          ].join('\n\n'),
        ),
        confirmText: l.signOut,
        destructive: true,
      );
      if (confirmed != true ||
          !context.mounted ||
          watch.closed ||
          _runningNode(ref, watch.read().current) != node) {
        return;
      }
    } finally {
      watch.close();
    }
    try {
      await ref
          .read(setupActionProvider.notifier)
          .logoutTailnet(node.api, node.registration);
    } catch (error) {
      dialogs.showBanner(compactError(error), level: BannerLevel.error);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.appLocalizations;
    if (!ref.watch(tailnetEnabledProvider) ||
        ref.watch(tailnetStatusProvider.select((v) => v.current?.state)) !=
            MeshState.running) {
      return const SizedBox.shrink();
    }
    return generateSection(
      last: true,
      items: [
        ListItem(
          title: Text(
            l.signOut,
            style: TextStyle(color: context.colorScheme.error),
          ),
          onTap: () => unawaited(_signOut(context, ref)),
        ),
      ],
    );
  }
}

class _AuthKeyItem extends ConsumerWidget {
  const _AuthKeyItem();

  static Future<String?> request(BuildContext context) async {
    final result = await dialogs.showCommonDialog<String>(
      child: InputDialog(
        title: context.appLocalizations.authKey,
        value: '',
        hintText: 'tskey-auth-…',
        validator: (text) => isTailnetKey(text?.trim() ?? '')
            ? null
            : context.appLocalizations.tailnetSignInDesc,
        obscureText: true,
      ),
    );
    return result?.trim();
  }

  static Future<void> edit(
    BuildContext context,
    WidgetRef ref,
    String value,
  ) async {
    final result = await request(context);
    if (result == null ||
        !context.mounted ||
        !ref.read(tailscaleSettingProvider).official ||
        ref.read(tailscaleSettingProvider).authKey != value) {
      return;
    }
    await _updateTailscale(
      ref,
      (s) => s.authKey,
      (state) => state.copyWith(authKey: result),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final authKey = ref.watch(
      tailscaleSettingProvider.select((state) => state.authKey),
    );
    return ListItem(
      title: Text(context.appLocalizations.authKey),
      trailing: Text(
        authKey.isEmpty ? context.appLocalizations.tailnetRequired : '••••••••',
        style: context.listValueStyle,
      ),
      onTap: () => unawaited(edit(context, ref, authKey)),
    );
  }
}
