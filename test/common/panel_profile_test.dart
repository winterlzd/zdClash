import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:fl_clash/common/xboard.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/actions/panel_profile.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../helpers/app_paths.dart';
import '../helpers/core_mocks.dart';
import '../helpers/database.dart';
import '../helpers/test_profiles.dart';

class _Setup extends SetupAction {
  int stops = 0;
  int applies = 0;
  bool accept = true;

  @override
  Future<bool> setRunning(bool running, {bool initialize = false}) async {
    expect(running, isFalse);
    stops++;
    return true;
  }

  @override
  Future<bool> applyProfile({bool silence = false, bool force = false}) async {
    applies++;
    return accept;
  }
}

class _Api extends Xboard {
  String config = 'proxies: []';
  Completer<void>? pending;

  @override
  Future<Uint8List> download(Uri source) async {
    await pending?.future;
    return utf8.encode(config);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const email = 'user@example.org';
  const subscription = {
    'plan': {'name': 'Demo'},
    'subscribe_url': 'https://net.zdk.cool/s?token=testonly',
    'transfer_enable': 1024,
  };
  late ProviderContainer container;
  late PanelProfile profiles;
  late _Setup setup;
  late _Api api;
  late CoreMocks mocks;

  setUp(() async {
    final home = await Directory.systemTemp.createTemp('panel-profiles-');
    addTearDown(() => home.delete(recursive: true));
    await useAppPaths(home);
    mocks = coreMocks();
    when(() => mocks.api.clearEffect(any())).thenAnswer((_) async {});
    setup = _Setup();
    container = ProviderContainer(
      overrides: [
        coreHandlerProvider.overrideWithValue(mocks.controller),
        profilesProvider.overrideWith(TestProfiles.new),
        setupActionProvider.overrideWith(() => setup),
      ],
    );
    addTearDown(container.dispose);
    container.listen(currentProfileIdProvider, (_, _) {});
    profiles = PanelProfile(container);
    api = _Api()..session = const PanelSession('net.zdk.cool', 'example');
    addTearDown(api.close);
  });

  test(
    'a database read during a write cannot bring back an external subscription',
    () async {
      final db = useTestDatabase();
      final external = Profile.normal(
        label: 'Other',
        url: 'https://example.org/feed',
      );
      await db.batch((b) => db.profilesDao.setAllWithBatch(b, [external]));
      final rows = StreamController<List<Profile>>();
      addTearDown(rows.close);
      final scope = ProviderContainer(
        overrides: [
          profilesStreamProvider.overrideWith((_) => rows.stream),
          profilesProvider.overrideWith(PanelProfileStore.new),
        ],
      );
      addTearDown(scope.dispose);
      final store = scope.read(profilesProvider.notifier);
      rows.add([external]);
      await pumpEventQueue();
      expect(scope.read(profilesProvider), isEmpty);
      final landing = Completer<void>();
      final held = db.transaction(() => landing.future);
      final own = external.copyWith(
        id: 42,
        label: 'Zhendong',
        autoUpdate: false,
        url: '',
      );
      store.put(own);
      rows.add([external, own]);
      await pumpEventQueue();
      landing.complete();
      await held;
      await pumpEventQueue();
      expect(await db.profilesDao.query().get(), hasLength(2));
      expect(scope.read(profilesProvider).single.id, own.id);
    },
  );

  test(
    'validated files keep node choices without exposing the subscription URL',
    () async {
      await profiles.synchronize(api, email, subscription);
      final first = container.read(currentProfileProvider)!;
      expect(first.url, isEmpty);
      expect(first.type, ProfileType.url);
      expect(first.trustInbounds, isFalse);
      final file = await first.file;
      expect(await file.readAsString(), api.config);
      container
          .read(profilesActionProvider.notifier)
          .updateCurrentSelectedMap('group', 'Tokyo');
      expect(container.read(profilesProvider).single.selectedMap, {
        'group': 'Tokyo',
      }, reason: 'immediately after picking the node');
      await profiles.synchronize(api, email, {...subscription, 'u': 120});
      expect(container.read(profilesProvider).single.selectedMap, {
        'group': 'Tokyo',
      }, reason: 'after changing only the quota');
      expect(
        container.read(currentProfileProvider)!.subscriptionInfo!.upload,
        120,
      );
      expect(setup.applies, 0);
      api.config = 'proxies: []\nmode: rule';
      await profiles.synchronize(api, email, subscription);
      expect(setup.applies, 1);
      expect(
        container.read(currentProfileProvider)!.selectedMap['group'],
        'Tokyo',
      );
      verify(() => mocks.api.checkFile()).called(2);
      when(() => mocks.api.checkFile()).thenThrow(const FormatException());
      api.config = 'bad';
      await expectLater(
        profiles.synchronize(api, email, subscription),
        throwsA(isA<FormatException>()),
      );
      expect(await file.readAsString(), 'proxies: []\nmode: rule');
    },
  );

  test(
    'a failed Core apply is retried even if the next download is identical',
    () async {
      await profiles.synchronize(api, email, subscription);
      api.config = 'proxies: []\nmode: rule';
      setup.accept = false;
      await expectLater(
        profiles.synchronize(api, email, subscription),
        throwsA(isA<PanelFailure>()),
      );
      setup.accept = true;
      await profiles.synchronize(api, email, subscription);
      expect(setup.applies, 2);
    },
  );

  test('an expired plan stops the proxy and removes the local copy', () async {
    await profiles.synchronize(api, email, subscription);
    final file = await container.read(currentProfileProvider)!.file;
    await profiles.synchronize(api, email, {...subscription, 'expired_at': 1});
    expect(setup.stops, 1);
    expect(container.read(currentProfileProvider), isNull);
    expect(container.read(profilesProvider), isEmpty);
    expect(await file.exists(), isFalse);
  });

  test(
    'changing accounts clears the previous profile even if the new link fails',
    () async {
      await profiles.synchronize(api, email, subscription);
      await expectLater(
        profiles.synchronize(api, 'another@example.org', {
          ...subscription,
          'subscribe_url': 'https://example.org/invalid',
        }),
        throwsA(isA<PanelFailure>()),
      );
      expect(container.read(profilesProvider), isEmpty);
      expect(setup.stops, 1);
    },
  );

  test(
    'a download finishing after logout cannot reactivate the proxy',
    () async {
      api.pending = Completer<void>();
      final download = profiles.synchronize(api, email, subscription);
      api.session = null;
      await profiles.clear();
      api.pending!.complete();
      await download;
      expect(container.read(currentProfileProvider), isNull);
      expect(container.read(profilesProvider), isEmpty);
      verifyNever(() => mocks.api.checkFile());
    },
  );
}
