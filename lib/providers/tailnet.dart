import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/xboard.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/plugins/app.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/banner.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'action.dart';
import 'app.dart';
import 'config.dart';
import 'core.dart';
import 'state.dart';

part 'generated/tailnet.g.dart';
part 'managed_tailnet.dart';

@riverpod
bool tailnetEnabled(Ref ref) {
  return ref.watch(tailscaleSettingProvider.select((state) => state.enable));
}

/// The outbounds the Core adds for the joined networks.
@riverpod
List<String> meshOutbounds(Ref ref) {
  return meshOutboundsOf(ref.watch(tailnetEnabledProvider));
}

@riverpod
List<String> ruleBaseTargets(Ref ref) {
  return [...RuleTarget.baseTargetNames, ...ref.watch(meshOutboundsProvider)];
}

@Riverpod(keepAlive: true)
Future<String> tailnetDefaultHostname(Ref ref) async {
  return defaultTailscaleHostname(await readDeviceNames());
}

extension TailnetSnapshot on AsyncValue<MeshStatus?> {
  MeshStatus? get current => isLoading || hasError ? null : value;
}

extension TailnetNode on MeshStatus {
  (String, String?) get localNode => (name, own?.id);
}

extension TailnetConfig on Tailscale {
  (String, String, bool) get registration => (controlUrl, authKey, ephemeral);
  Tailscale get withoutInbound => copyWith(inbound: const TailscaleInbound());
  Tailscale get nodeSettings => withoutInbound.copyWith(exitNode: '');
}

Tailscale? get appliedTailnet => switch (globalState.appliedConfig) {
  AppliedRunning(:final built) => built.inputs.$2.tailscale,
  _ => null,
};

String? get appliedTailnetProxy => switch (globalState.appliedConfig) {
  AppliedRunning(:final via) => via,
  _ => null,
};

@riverpod
bool tailnetApplied(Ref ref) {
  final wanted = ref.watch(
    tailscaleSettingProvider.select((s) => s.nodeSettings),
  );
  final applied = globalState.appliedConfig;
  if (applied is! AppliedRunning) return false;
  final (profile, settings, _) = applied.built.inputs;
  if (wanted.managed &&
      (applied.via == null ||
          applied.via != profile.overrides.tailscaleDialerProxy ||
          profile.profileId != ref.watch(currentProfileIdProvider))) {
    return false;
  }
  return wanted.canJoin(profile.overrides.tailscaleDialerProxy) &&
      settings.tailscale.nodeSettings == wanted;
}

@riverpod
Stream<MeshStatus?> tailnetStatus(Ref ref) {
  final settings = ref.watch(
    tailscaleSettingProvider.select((s) => s.nodeSettings),
  );
  if (!settings.enable ||
      !ref.watch(isStartProvider) ||
      ref.watch(coreStatusProvider) != CoreStatus.connected ||
      !ref.watch(tailnetAppliedProvider)) {
    return Stream.value(null);
  }
  return ref.watch(coreHandlerProvider).api.watchTailnet();
}

@Riverpod(keepAlive: true)
class TailnetExit extends _$TailnetExit {
  @override
  String? build() => null;

  Future<void> select(MeshPeer? peer) async {
    if (state != null) return;
    state = peer == null
        ? ''
        : ref.read(tailnetStatusProvider).current?.nameOf(peer) ?? peer.name;
    try {
      final applied = await ref
          .read(setupActionProvider.notifier)
          .selectTailnetExit(peer);
      if (!applied) {
        dialogs.showBanner(
          currentAppLocalizations.tailnetCheckExit,
          level: BannerLevel.warning,
        );
      }
    } catch (error) {
      dialogs.showBanner(compactError(error), level: BannerLevel.error);
    } finally {
      if (ref.mounted) state = null;
    }
  }
}

@riverpod
TailnetPhase tailnetPhase(Ref ref) {
  if (!ref.watch(tailnetEnabledProvider)) {
    return TailnetPhase.off;
  }
  if (!ref.watch(isStartProvider)) {
    return TailnetPhase.idle;
  }
  final status = ref.watch(tailnetStatusProvider);
  if (status.hasError) return TailnetPhase.failed;
  if (status.current == null) {
    final proxy = ref.watch(
      currentProfileProvider.select((p) => p?.overrides.tailscaleDialerProxy),
    );
    final settings = ref.watch(tailscaleSettingProvider);
    if (!settings.canJoin(proxy) ||
        settings.managed &&
            !ref.watch(tailnetAppliedProvider) &&
            ref.watch(coreStatusProvider) == CoreStatus.connected &&
            appliedTailnet?.managed == true &&
            appliedTailnet?.enable == true) {
      return TailnetPhase.failed;
    }
  }
  return switch (status.current?.state) {
    null || MeshState.starting || MeshState.stopped =>
      ref.watch(servicePausedProvider)
          ? TailnetPhase.suspended
          : TailnetPhase.connecting,
    MeshState.needsLogin when ref.watch(tailscaleSettingProvider).managed =>
      switch (ref.watch(tailnetRegistrationProvider).value) {
        null || 200 => TailnetPhase.connecting,
        _ => TailnetPhase.failed,
      },
    MeshState.needsLogin
        when isTailnetKey(ref.watch(tailscaleSettingProvider).authKey) &&
            (status.current?.login is MeshLoginIdle ||
                status.current?.login is MeshLoginFetching) =>
      TailnetPhase.connecting,
    MeshState.needsLogin => TailnetPhase.needsLogin,
    MeshState.needsApproval => TailnetPhase.needsApproval,
    MeshState.running => TailnetPhase.connected,
    MeshState.failed => TailnetPhase.failed,
  };
}

@riverpod
bool tailnetLive(Ref ref) {
  final phase = ref.watch(tailnetPhaseProvider);
  return phase != TailnetPhase.off &&
      phase != TailnetPhase.idle &&
      ref.watch(heldCoreStatusProvider) != CoreStatus.disconnected;
}
