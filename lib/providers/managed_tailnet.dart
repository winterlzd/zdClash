part of 'tailnet.dart';

typedef ManagedIdentity = ({int profileId, PanelSession session});

@Riverpod(keepAlive: true)
class ManagedSession extends _$ManagedSession {
  @override
  ManagedIdentity? build() => null;

  void bind(int profileId, PanelSession session) {
    if (state?.profileId == profileId && state?.session == session) return;
    state = (profileId: profileId, session: session);
  }

  void clear() => state = null;
}

final class ManagedClient {
  ManagedClient(this._api, this._session, this.proxy);

  final CoreApi _api;
  final PanelSession _session;
  final String proxy;

  Future<ManagedDevices> send(JsonMap operation) async {
    try {
      return await _api.managedDevices(
        proxy: proxy,
        panelHost: _session.host,
        authorization: _session.authorization,
        marker: _session.marker,
        operation: operation,
      );
    } catch (_) {
      return const ManagedDevices(status: 503);
    }
  }
}

@riverpod
ManagedClient? managedClient(Ref ref) {
  if (!ref.watch(tailscaleSettingProvider.select((s) => s.managed)) ||
      !ref.watch(isStartProvider) ||
      ref.watch(coreStatusProvider) != CoreStatus.connected) {
    return null;
  }
  final identity = ref.watch(managedSessionProvider);
  final (profileId, proxy) = ref.watch(
    currentProfileProvider.select(
      (p) => (p?.id, p?.overrides.tailscaleDialerProxy),
    ),
  );
  if (identity == null ||
      identity.profileId != profileId ||
      proxy == null ||
      !isTailnetProxy(proxy)) {
    return null;
  }
  return ManagedClient(
    ref.watch(coreHandlerProvider).api,
    identity.session,
    proxy,
  );
}

String? headscaleRequestId(String url) {
  const prefix = '$zhendongControl/register/';
  if (!url.startsWith(prefix)) return null;
  final id = url.substring(prefix.length);
  return RegExp(r'^hskey-authreq-[a-zA-Z0-9_-]{24}$').hasMatch(id) ? id : null;
}

@riverpod
Future<int?> tailnetRegistration(Ref ref) async {
  if (!ref.watch(
        tailscaleSettingProvider.select((s) => s.enable && s.managed),
      ) ||
      !ref.watch(tailnetAppliedProvider)) {
    return null;
  }
  final login = ref.watch(
    tailnetStatusProvider.select((snapshot) {
      final status = snapshot.current;
      if (status?.state != MeshState.needsLogin) return null;
      return switch (status?.login) {
        MeshLoginReady(:final url) => (url, null),
        MeshLoginFailed(error: 'managed device requires re-enrollment') => (
          null,
          404,
        ),
        MeshLoginFailed() => (null, 410),
        _ => null,
      };
    }),
  );
  if (login == null) return null;
  if (login.$2 != null) return login.$2;
  final authId = headscaleRequestId(login.$1!);
  if (authId == null) return 410;
  final client = ref.watch(managedClientProvider);
  if (client == null) return 401;
  if (client.proxy != appliedTailnetProxy) return null;
  final result = await client.send({'action': 'register', 'authId': authId});
  if (ref.mounted && result.status == 200) {
    ref.invalidate(managedDeviceListProvider);
  }
  return result.status;
}

@riverpod
Future<ManagedDevices?> managedDeviceList(Ref ref) async =>
    ref.watch(managedClientProvider)?.send(const {'action': 'list'});
