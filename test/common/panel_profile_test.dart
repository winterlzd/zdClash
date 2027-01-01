import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:fl_clash/common/exception.dart';
import 'package:fl_clash/common/panel_subscriptions.dart';
import 'package:fl_clash/common/xboard.dart';
import 'package:fl_clash/core/api/errors.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/actions/panel_profile.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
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
  Uri? lastDownload;
  String config = 'proxies: []';
  Completer<void>? pending;

  @override
  Future<Uint8List> download(Uri source) async {
    lastDownload = source;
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
    'offline startup requires the selected, unexpired local file and session',
    () async {
      FlutterSecureStorage.setMockInitialValues({});
      addTearDown(() => FlutterSecureStorage.setMockInitialValues({}));
      await profiles.synchronize(api, email, subscription);
      final saved = container.read(currentProfileProvider)!;
      Future<int?> restore(Profile profile) =>
          cachedPanelProfileId([profile], saved.id);
      expect(await restore(saved), isNull);
      FlutterSecureStorage.setMockInitialValues({
        'zd.panel.session': api.session!.encode(),
      });
      expect(await restore(saved), saved.id);
      expect(await restore(saved.copyWith(id: 0)), isNull);
      expect(await restore(saved.copyWith(url: 'https://example.org')), isNull);
      expect(
        await restore(
          saved.copyWith(subscriptionInfo: const SubscriptionInfo(expire: 1)),
        ),
        isNull,
      );
      final file = await saved.file;
      await file.writeAsString('');
      expect(await restore(saved), isNull);
      await file.delete();
      expect(await restore(saved), isNull);
    },
  );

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
      container
          .read(profilesProvider.notifier)
          .updateProfile(
            first.id,
            (p) => p.copyWith(
              overrides: p.overrides.copyWith(tailscaleDialerProxy: 'Gateway'),
            ),
          );
      api.config = 'proxies: []\nmode: rule';
      await profiles.synchronize(api, email, subscription);
      expect(setup.applies, 1);
      expect(
        container.read(currentProfileProvider)!.overrides.tailscaleDialerProxy,
        'Gateway',
      );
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
    'rejected routing YAML never replaces the active rules or imports as links',
    () async {
      await profiles.synchronize(api, email, subscription);
      final file = await container.read(currentProfileProvider)!.file;
      final original = await file.readAsString();
      api.config = 'rules: [';
      when(() => mocks.api.checkFile()).thenThrow(
        const CoreMethodException(code: 'rejected', message: 'invalid rules'),
      );
      await expectLater(
        profiles.synchronize(api, email, subscription),
        throwsA(
          isA<MessageException>().having(
            (e) => e.message,
            'message',
            'invalid rules',
          ),
        ),
      );
      expect(await file.readAsString(), original);
      expect(setup.applies, 0);
      verifyNever(() => mocks.api.convertSubscription(any()));
    },
  );

  test(
    'a failed Core apply restores the previous profile and retries the next download',
    () async {
      await profiles.synchronize(api, email, subscription);
      final file = await container.read(currentProfileProvider)!.file;
      final original = await file.readAsString();
      api.config = 'proxies: []\nmode: rule';
      setup.accept = false;
      await expectLater(
        profiles.synchronize(api, email, subscription),
        throwsA(isA<PanelFailure>()),
      );
      expect(await file.readAsString(), original);
      expect(setup.applies, 2);
      setup.accept = true;
      await profiles.synchronize(api, email, subscription);
      expect(setup.applies, 3);
      expect(await file.readAsString(), api.config);
    },
  );

  test(
    'a child uses its own URL and quota, then fails closed on revocation',
    () async {
      const child = {
        'id': 7,
        'name': 'Travel',
        'status': 'active',
        'subscribe_url': 'https://net.zdk.cool/s?token=travel',
        'u': 40,
        'd': 60,
        'used': 100,
        'transfer_limit': 400,
        'expired_at': 4102444800,
      };
      PanelSubscriptions select(PanelData row) => PanelSubscriptions(
        {...subscription, 'u': 100, 'd': 120},
        {
          'tokens': [row],
        },
        7,
      );
      await profiles.synchronize(api, email, subscription);
      final limited = select(child);
      expect(limited.remaining, 300);
      expect(limited.subscription['expired_at'], 4102444800);
      api.config = 'proxies: []\nmode: rule';
      await profiles.synchronize(api, email, limited.subscription);
      expect(api.lastDownload.toString(), child['subscribe_url']);
      expect(setup.applies, 1);
      final profile = container.read(currentProfileProvider)!;
      expect(profile.url, isEmpty);
      expect(profile.subscriptionInfo!.total, 400);
      expect(profile.subscriptionInfo!.upload, 40);
      expect(profile.subscriptionInfo!.download, 60);
      final shared = select({...child, 'transfer_limit': 0});
      expect(shared.used, 100);
      expect(shared.remaining, 804);
      expect(shared.shared, isTrue);
      for (final change in [
        {'status': 'revoked'},
        {'expired_at': 1},
        {'used': 400},
        {'subscribe_url': 'https://example.org/other'},
      ]) {
        final disabled = select({...child, ...change});
        expect(disabled.unavailable, isTrue);
        expect(disabled.subscription['subscribe_url'], isNull);
      }
      await profiles.synchronize(
        api,
        email,
        select({...child, 'status': 'revoked'}).subscription,
      );
      expect(container.read(currentProfileProvider), isNull);
      expect(api.lastDownload.toString(), child['subscribe_url']);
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
