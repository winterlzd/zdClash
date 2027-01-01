import 'package:fl_clash/common/xboard.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/config/tailscale.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:prism_ui/prism_ui.dart' show InputDialog, Switch;

import '../helpers/core_mocks.dart';
import '../helpers/test_app.dart';
import '../helpers/test_profiles.dart';

const _profile = Profile(
  id: 81,
  type: ProfileType.url,
  label: 'Zhendong',
  autoUpdate: false,
  autoUpdateDuration: Duration.zero,
  overrides: ProfileOverrides(tailscaleDialerProxy: 'Edge A'),
);

void main() {
  late CoreMocks core;
  late List<Object?> sent;

  setUp(() {
    core = coreMocks();
    sent = [];
    String? device = 'laptop';
    when(
      () => core.api.managedDevices(
        proxy: 'Edge A',
        panelHost: 'net.zdk.cool',
        authorization: 'session',
        marker: null,
        operation: any(named: 'operation'),
      ),
    ).thenAnswer((invocation) async {
      final op = invocation.namedArguments[#operation] as Map;
      sent.add(op);
      switch (op['action']) {
        case 'rename':
          device = op['name'] as String;
        case 'delete':
          device = null;
      }
      return ManagedDevices(
        status: 200,
        enabled: true,
        limit: 2,
        devices: [
          if (device case final String name)
            ManagedDevice(
              id: 5,
              name: name,
              addresses: const ['100.64.0.42'],
              online: true,
              expired: false,
            ),
        ],
      );
    });
  });

  Future<ProviderContainer> pump(
    WidgetTester tester, {
    Size size = const Size(390, 844),
    Widget child = const TailnetView(),
    bool started = false,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(
      overrides: [
        coreHandlerProvider.overrideWithValue(core.controller),
        tailnetDefaultHostnameProvider.overrideWith((_) async => 'desk'),
        initProvider.overrideWithBuild((_, _) => true),
        coreStatusProvider.overrideWithBuild((_, _) => CoreStatus.connected),
        currentProfileIdProvider.overrideWithBuild((_, _) => _profile.id),
        profilesProvider.overrideWith(() => TestProfiles([_profile])),
        isStartProvider.overrideWithValue(started),
        tailnetTargetsProvider.overrideWith(
          (_, _) async => (
            groups: <String, String>{},
            nodes: {'Edge A': 'tsubasa', 'Edge B': 'vless'},
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    globalState.container = container;
    container.read(viewSizeProvider.notifier).update((_) => size);
    container
        .read(managedSessionProvider.notifier)
        .bind(_profile.id, const PanelSession('net.zdk.cool', 'session'));
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TestApp(locale: const Locale('en'), child: child),
      ),
    );
    await tester.pumpAndSettle();
    return container;
  }

  String? hintOfDialog(WidgetTester tester) =>
      tester.widget<InputDialog>(find.byType(InputDialog)).hintText;

  testWidgets(
    'managed service is first and only the official service asks for a key',
    (tester) async {
      final container = await pump(tester, size: const Size(800, 1600));
      expect(container.read(tailscaleSettingProvider).enable, isFalse);
      expect(find.text('Control server'), findsNothing);
      expect(find.text('Sign in with a browser'), findsNothing);
      expect(container.read(tailscaleSettingProvider).managed, isTrue);
      expect(find.text('Zhendong Proxy'), findsOneWidget);
      expect(find.text('Manage devices'), findsOneWidget);
      expect(find.text('Get an auth key'), findsNothing);
      await tester.tap(find.text('Service'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tailscale').last);
      await tester.pumpAndSettle();
      expect(container.read(tailscaleSettingProvider).official, isTrue);
      expect(find.text('Tailscale website'), findsOneWidget);
      expect(find.text('Get an auth key'), findsOneWidget);
      expect(find.textContaining('never uploaded to Zhendong'), findsOneWidget);
      expect(find.text('Required'), findsOneWidget);
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      expect(hintOfDialog(tester), 'tskey-auth-…');
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(container.read(tailscaleSettingProvider).enable, isFalse);
      expect(find.text('Device name'), findsNothing);
      await tester.tap(find.text('Advanced settings'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Device name'));
      await tester.pumpAndSettle();
      expect(hintOfDialog(tester), 'Optional, empty uses desk');
    },
  );

  testWidgets('the default service enables with the chosen node and no key', (
    tester,
  ) async {
    final container = await pump(tester);
    expect(find.text('Zhendong Proxy'), findsOneWidget);
    expect(find.text('Auth key'), findsNothing);
    await tester.tap(find.text('Upstream proxy'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edge B'));
    await tester.pumpAndSettle();
    expect(
      container.read(currentProfileProvider)?.overrides.tailscaleDialerProxy,
      'Edge B',
    );
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(find.byType(EditableText), findsNothing);
    final setting = container.read(tailscaleSettingProvider);
    expect(setting.managed, isTrue);
    expect(setting.enable, isTrue);
    expect(setting.authKey, isEmpty);
    expect(sent, isEmpty);
  });

  testWidgets('a wide desktop centers the Tailscale settings', (tester) async {
    await pump(
      tester,
      size: const Size(1800, 980),
      child: const TailscaleView(),
    );
    final left = tester.getTopLeft(find.text('Service')).dx;
    final right = tester.getTopRight(find.byType(Switch)).dx;
    expect(left, greaterThanOrEqualTo(480));
    expect(right, lessThanOrEqualTo(1320));
    expect(right - left, greaterThan(640));
  });

  testWidgets('device changes require a valid label and confirmation', (
    tester,
  ) async {
    await pump(tester, started: true);
    await tester.tap(find.text('Manage devices'));
    await tester.pumpAndSettle();
    expect(find.text('laptop'), findsOneWidget);
    expect(find.textContaining('100.64.0.42'), findsOneWidget);
    expect(find.textContaining('1/2'), findsOneWidget);
    await tester.tap(find.byTooltip('Rename'));
    await tester.pumpAndSettle();
    final input = find.byType(EditableText);
    await tester.enterText(input, 'invalid.name');
    await tester.tap(find.text('Submit'));
    await tester.pumpAndSettle();
    expect(input, findsOneWidget);
    expect(sent, [
      {'action': 'list'},
    ]);
    await tester.enterText(input, 'desk-1');
    await tester.tap(find.text('Submit'));
    await tester.pumpAndSettle();
    expect(find.text('desk-1'), findsOneWidget);
    await tester.tap(find.byTooltip('Remove'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('desk-1'), findsOneWidget);
    await tester.tap(find.byTooltip('Remove'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();
    expect(find.text('desk-1'), findsNothing);
    expect(sent, [
      {'action': 'list'},
      {'action': 'rename', 'device': 5, 'name': 'desk-1'},
      {'action': 'list'},
      {'action': 'delete', 'device': 5},
      {'action': 'list'},
    ]);
  });
}
