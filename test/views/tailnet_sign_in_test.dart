import 'dart:async';

import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/providers/mitm.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/config/tailscale.dart';
import 'package:fl_clash/views/dashboard/widgets/live_status.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:prism_ui/banner.dart';

import '../helpers/core_mocks.dart';
import '../helpers/host_scaffold.dart';
import '../helpers/test_app.dart';
import '../helpers/test_profiles.dart';

const _link = 'https://login.example.com/a/1';
const _newLink = 'https://login.example.com/a/2';

MeshStatus _needsLogin([MeshLogin login = const MeshLoginIdle()]) =>
    MeshStatus(state: MeshState.needsLogin, login: login);

void main() {
  late CoreMocks core;
  late StreamController<MeshStatus> statuses;
  late List<Uri> opened;

  setUp(() {
    core = coreMocks();
    statuses = StreamController<MeshStatus>.broadcast();
    addTearDown(statuses.close);
    opened = [];
    const channel = MethodChannel('plugins.flutter.io/url_launcher');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'launch');
      opened.add(Uri.parse(call.arguments['url'] as String));
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    when(() => core.api.loginTailnet()).thenAnswer((_) async {});
  });

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
  }

  Future<void> report(WidgetTester tester, MeshStatus status) async {
    statuses.add(status);
    await settle(tester);
  }

  Future<ProviderContainer> pump(
    WidgetTester tester,
    Widget child, {
    MeshStatus? first,
  }) async {
    when(() => core.api.watchTailnet()).thenAnswer(
      (_) => (() async* {
        yield first ?? _needsLogin();
        yield* statuses.stream;
      })(),
    );
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(
      overrides: [
        coreHandlerProvider.overrideWithValue(core.controller),
        separateCoreProvider.overrideWithValue(false),
        profilesProvider.overrideWith(() => TestProfiles([])),
        mitmModulesToAgreeProvider.overrideWith((ref) => []),
        tailnetDefaultHostnameProvider.overrideWith((_) async => 'mi-11'),
        isStartProvider.overrideWithValue(true),
        tailnetAppliedProvider.overrideWithValue(true),
      ],
    );
    addTearDown(container.dispose);
    globalState.container = container;
    container.listen(appSettingProvider, (_, _) {});
    container.read(coreStatusProvider.notifier).value = CoreStatus.connected;
    container
        .read(tailscaleSettingProvider.notifier)
        .update((state) => state.copyWith(enable: true, controlUrl: ''));
    container
        .read(viewSizeProvider.notifier)
        .update((_) => const Size(800, 1600));
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: HostApp(
          navigatorKey: globalState.navigatorKey,
          locale: const Locale('en'),
          builder: (context, navigator) => wrapAppScopes(
            context,
            BannerHost(stacked: false, topInset: 0, child: navigator!),
          ),
          home: child,
        ),
      ),
    );
    await settle(tester);
    return container;
  }

  testWidgets('a stored official key stays in progress until checked', (
    tester,
  ) async {
    final container = await pump(tester, const TailnetView());
    container
        .read(tailscaleSettingProvider.notifier)
        .update((s) => s.copyWith(authKey: 'tskey-auth-example'));
    for (final login in [const MeshLoginIdle(), const MeshLoginFetching()]) {
      await report(tester, _needsLogin(login));
      expect(find.text('Auth key'), findsNothing);
      expect(container.read(tailnetPhaseProvider), TailnetPhase.connecting);
    }
    await report(tester, _needsLogin(const MeshLoginFailed('invalid key')));
    expect(find.text('Auth key'), findsOneWidget);
    expect(opened, isEmpty);
  });

  testWidgets('a login challenge accepts only a masked auth key', (
    tester,
  ) async {
    await pump(
      tester,
      const TailnetView(),
      first: _needsLogin(const MeshLoginReady(_link)),
    );
    expect(find.text(_link), findsNothing);
    await tester.tap(find.text('Auth key'));
    await settle(tester);
    final field = find.byType(EditableText);
    expect(tester.widget<EditableText>(field).obscureText, isTrue);
    for (final text in [
      '',
      'tskey-api-invalid',
      'tskey-auth-',
      'tskey-auth-bad key',
    ]) {
      await tester.enterText(field, text);
      await tester.tap(find.text('Submit'));
      await settle(tester);
      expect(field, findsOneWidget);
    }
    await tester.tap(find.text('Cancel'));
    await settle(tester);
    await report(tester, _needsLogin(const MeshLoginReady(_newLink)));
    expect(opened, isEmpty);
    verifyNever(() => core.api.loginTailnet());
  });

  testWidgets('the home diagram opens the status page during login', (
    tester,
  ) async {
    await pump(
      tester,
      const HostScaffold(
        body: Align(
          alignment: Alignment.topRight,
          child: SizedBox(height: 44, child: LiveStatusButton()),
        ),
      ),
    );
    await tester.tap(find.byTooltip('Live status'));
    await settle(tester);
    await tester.tap(
      find
          .byWidgetPredicate(
            (w) =>
                w is Semantics && w.properties.label == 'View Tailscale status',
          )
          .hitTestable(),
    );
    await settle(tester);
    expect(find.byType(TailnetView), findsOneWidget);
    verifyNever(() => core.api.loginTailnet());
  });

  testWidgets('the home card opens the key prompt', (tester) async {
    await pump(
      tester,
      const HostScaffold(
        body: Align(
          alignment: Alignment.topRight,
          child: SizedBox(height: 44, child: LiveStatusButton()),
        ),
      ),
    );
    await tester.tap(find.byTooltip('Live status'));
    await settle(tester);

    await tester.tap(find.text('Auth key').hitTestable());
    await settle(tester);
    expect(find.byType(TailnetView), findsOneWidget);
    verifyNever(() => core.api.loginTailnet());
    expect(opened, isEmpty);
  });
}
