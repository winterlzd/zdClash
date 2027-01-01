import 'dart:async';

import 'package:fl_clash/common/xboard.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../helpers/applied.dart';
import '../helpers/core_mocks.dart';
import '../helpers/test_profiles.dart';

const _profile = Profile(
  id: 81,
  label: 'Zhendong',
  type: ProfileType.url,
  autoUpdate: false,
  autoUpdateDuration: Duration.zero,
  overrides: ProfileOverrides(tailscaleDialerProxy: 'edge'),
);
const _request = 'hskey-authreq-0123456789abcdefghijklmn';
const _url = '$zhendongControl/register/$_request';
const _identity = PanelSession('net.zdk.cool', 'cookie', marker: 'nonce');

void main() {
  test('only a request on the managed control port can be registered', () {
    expect(headscaleRequestId(_url), _request);
    for (final url in [
      'https://example.org/register/$_request',
      'https://net.zhendong.gay/register/$_request',
      '$zhendongControl@other.example/register/$_request',
      '$zhendongControl/register/other',
      '$_url#fragment',
      '$_url?continue=true',
      '$_url/extra',
    ]) {
      expect(headscaleRequestId(url), isNull);
    }
  });

  test(
    'managed service offers eligible nodes independently of groups',
    () async {
      final preview = ProfilePreview.fromJson({
        'digest': 'abc',
        'proxies': [
          {'name': 'edge', 'type': 'tsubasa', 'managedTailnet': true},
          {'name': 'unknown', 'type': 'vless'},
          {'name': 'DIRECT', 'type': 'direct', 'managedTailnet': true},
        ],
        'proxyGroups': [
          {'name': 'group', 'type': 'select', 'managedTailnet': true},
        ],
        'rules': 1,
        'matchRules': <String>[],
      });
      final container = ProviderContainer(
        overrides: [
          profilesProvider.overrideWith(() => TestProfiles([_profile])),
          sourcePreviewProvider.overrideWith((_, _) async => preview),
        ],
      );
      addTearDown(container.dispose);
      final names = await container.read(tailnetTargetsProvider(81).future);
      expect(names.nodes, {'edge': 'tsubasa'});
      expect(names.groups, isEmpty);
      expect(
        (await container.read(tailnetTargetsProvider(100).future)).nodes,
        isEmpty,
      );
    },
  );

  test(
    'registration waits for the correct account and coalesces updates',
    () async {
      final core = coreMocks();
      final events = StreamController<MeshStatus>();
      addTearDown(events.close);
      final sent = <Object?>[];
      when(
        () => core.api.managedDevices(
          proxy: 'edge',
          panelHost: _identity.host,
          authorization: _identity.authorization,
          marker: 'nonce',
          operation: any(named: 'operation'),
        ),
      ).thenAnswer((call) async {
        sent.add(call.namedArguments[#operation]);
        return ManagedDevices(status: sent.length == 1 ? 409 : 200);
      });
      final container = ProviderContainer(
        overrides: [
          coreHandlerProvider.overrideWithValue(core.controller),
          coreStatusProvider.overrideWithBuild((_, _) => CoreStatus.connected),
          tailscaleSettingProvider.overrideWithBuild(
            (_, _) => defaultTailscale.copyWith(enable: true),
          ),
          currentProfileIdProvider.overrideWithBuild((_, _) => 81),
          profilesProvider.overrideWith(() => TestProfiles([_profile])),
          tailnetAppliedProvider.overrideWithValue(true),
          isStartProvider.overrideWithValue(true),
          tailnetStatusProvider.overrideWith((_) => events.stream),
        ],
      );
      addTearDown(container.dispose);
      final old = globalState.appliedConfig;
      addTearDown(() => globalState.appliedConfig = old);
      globalState.appliedConfig = AppliedRunning(appliedKey, (
        counts: (groups: 0, proxies: 1, rules: 1),
        inputs: (
          const SetupState(
            profileId: 81,
            profileLastUpdateDate: null,
            profileType: ProfileType.url,
            rules: [],
            proxyGroups: [],
            addedRules: [],
            script: null,
            overrides: ProfileOverrides(tailscaleDialerProxy: 'edge'),
          ),
          container.read(configInputsProvider),
          const CoreOptions(testUrl: 'https://example.org'),
        ),
      ), 'edge');
      final session = container.read(managedSessionProvider.notifier);
      session.bind(82, _identity);
      container.listen(tailnetRegistrationProvider, (_, _) {});
      const ready = MeshStatus(
        state: MeshState.needsLogin,
        login: MeshLoginReady(_url),
      );
      events.add(ready);
      await container.pump();
      expect(await container.read(tailnetRegistrationProvider.future), 401);
      expect(sent, isEmpty);
      session.bind(81, _identity);
      expect(await container.read(tailnetRegistrationProvider.future), 409);
      expect(container.read(tailnetPhaseProvider), TailnetPhase.failed);
      events.add(ready);
      await container.pump();
      expect(sent, [
        {'action': 'register', 'authId': _request},
      ]);
      container.invalidate(tailnetRegistrationProvider);
      expect(await container.read(tailnetRegistrationProvider.future), 200);
      expect(sent, hasLength(2));
      expect(container.read(tailnetPhaseProvider), TailnetPhase.connecting);
      events.add(const MeshStatus(state: MeshState.running));
      await container.pump();
      expect(container.read(tailnetPhaseProvider), TailnetPhase.connected);
      events.add(
        const MeshStatus(
          state: MeshState.needsLogin,
          login: MeshLoginFailed('managed device requires re-enrollment'),
        ),
      );
      await container.pump();
      expect(await container.read(tailnetRegistrationProvider.future), 404);
      expect(sent, hasLength(2));
      session.clear();
      expect(container.read(managedClientProvider), isNull);
    },
  );
}
