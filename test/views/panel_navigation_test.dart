import 'package:fl_clash/common/xboard.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/ui/ui.dart';
import 'package:fl_clash/views/panel/gate.dart';
import 'package:fl_clash/views/panel/panel.dart';
import 'package:fl_clash/views/proxies/card.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_app.dart';
import '../helpers/test_profiles.dart';

class _Api extends Xboard {
  @override
  Future<PanelData> request(
    String endpoint, {
    PanelData? body,
    String? method,
    Map<String, String>? query,
  }) async {
    final value = switch (endpoint) {
      'plan/fetch' => [
        {
          'name': 'Standard',
          'id': 1,
          'month_price': 1000,
          'transfer_enable': 50,
        },
        {
          'name': 'Plus',
          'id': 2,
          'month_price': 2500,
          'year_price': 24000,
          'transfer_enable': 150,
        },
      ],
      'server/fetch' => [
        {'name': 'Tokyo', 'id': 1, 'is_online': true},
      ],
      'server/telemetry' => {
        '1': {
          'history': [
            {'t': 1700000000, 'cpu': 13},
            {'t': 1700001000, 'cpu': 25},
          ],
        },
      },
      'info' => {'email': 'demo@example.org'},
      'getSubscribe' => {'plan': null},
      _ => null,
    };
    return {'data': value};
  }
}

class _Setup extends SetupAction {
  @override
  Future<bool> setRunning(bool running, {bool initialize = false}) async =>
      !running;
}

void main() {
  late _Api api;

  Future<void> pump(
    WidgetTester tester, {
    bool proxies = false,
    bool gate = false,
  }) async {
    api = _Api();
    addTearDown(api.close);
    const size = Size(360, 760);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final profile = Profile.normal().copyWith(currentGroupName: 'Main');
    const groups = [
      Group(
        name: 'Main',
        type: GroupType.Selector,
        hidden: false,
        now: 'Tokyo',
        all: [Proxy(name: 'Tokyo', type: 'Vless')],
      ),
    ];
    final container = ProviderContainer(
      overrides: [
        profilesProvider.overrideWith(
          () => TestProfiles(proxies ? [profile] : []),
        ),
        initProvider.overrideWithBuild((_, _) => true),
        setupActionProvider.overrideWith(_Setup.new),
        if (proxies) ...[
          proxiesStyleSettingProvider.overrideWithBuild(
            (_, _) => Config.realFromJson(null).proxiesStyleProps,
          ),
          currentProfileIdProvider.overrideWithBuild((_, _) => profile.id),
          currentGroupsStateProvider.overrideWithValue(
            const GroupsState(value: groups),
          ),
          groupsProvider.overrideWithValue(groups),
        ],
      ],
    );
    globalState.container = container;
    addTearDown(container.dispose);
    container.read(viewSizeProvider.notifier).value = size;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TestApp(
          liquidGlass: LiquidGlassQuality.standard,
          locale: const Locale('zh'),
          child: gate
              ? PanelGate(createClient: () => api)
              : UserPanel(
                  api: api,
                  busy: false,
                  refresh: () async {},
                  logout: () async {},
                  account: const PanelAccount(
                    {'email': 'demo@example.org', 'plan_id': 1},
                    {
                      'plan': {'name': 'Standard'},
                    },
                    [],
                  ),
                ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 500));
  }

  Future<void> press(WidgetTester tester, String text) async {
    final target = find.text(text).last;
    await tester.ensureVisible(target);
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  testWidgets(
    'AI composer stays above keyboard and returns to the active tab',
    (tester) async {
      await pump(tester);
      await press(tester, '设置');
      await tester.tap(find.byTooltip('AI 助手'));
      await tester.pumpAndSettle();
      final input = find.byType(EditableText);
      await tester.showKeyboard(input);
      tester.view.viewInsets = const FakeViewPadding(bottom: 318);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();
      expect(tester.getBottomLeft(input).dy, lessThan(760 - 318));
      expect(find.byType(NavigationDock), findsNothing);
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('分流自定'), findsOneWidget);
    },
  );

  testWidgets(
    'selecting a tier and period updates benefits and checkout total',
    (tester) async {
      await pump(tester);
      await press(tester, '设置');
      await press(tester, '购买订阅');
      expect(find.text('当前套餐'), findsOneWidget);
      expect(find.textContaining('50 GB'), findsOneWidget);
      await press(tester, 'Plus');
      expect(find.textContaining('150 GB'), findsOneWidget);
      await press(tester, '月 × 12  ¥240.00');
      expect(find.textContaining('购买订阅   ¥240.00'), findsOneWidget);
    },
  );

  testWidgets('long pressing the original proxy card opens its telemetry', (
    tester,
  ) async {
    await pump(tester, proxies: true);
    await press(tester, '代理');
    final card = find.byType(ProxyCard).first;
    expect(find.byType(ProxyCard), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('可用')), findsWidgets);
    await tester.longPress(card);
    await tester.pumpAndSettle();
    expect(find.textContaining('13.0–25.0 %'), findsOneWidget);
    expect(find.text('添加到本地代理'), findsNothing);
  });

  testWidgets('the chosen login domain survives rebuilding the gate', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({});
    addTearDown(() => FlutterSecureStorage.setMockInitialValues({}));
    await pump(tester, gate: true);
    await tester.pumpAndSettle();
    await press(tester, 'net.math-academy.top');
    await press(tester, 'net.zdk.cool');
    expect(api.host, 'net.zdk.cool');
    await tester.pumpWidget(const SizedBox.shrink());
    await pump(tester, gate: true);
    await tester.pumpAndSettle();
    expect(api.host, 'net.zdk.cool');
    expect(find.text('net.zdk.cool'), findsOneWidget);
  });

  testWidgets(
    'switching domains from settings requires consent and clears the old session',
    (tester) async {
      FlutterSecureStorage.setMockInitialValues({
        'zd.panel.session': PanelSession(panelHosts.first, 'sample').encode(),
      });
      addTearDown(() => FlutterSecureStorage.setMockInitialValues({}));
      await pump(tester, gate: true);
      await tester.pumpAndSettle();
      await press(tester, '设置');
      await press(tester, panelHosts.first);
      await press(tester, 'net.zhendong.gay');
      expect(api.session, isNotNull);
      await press(tester, '确定');
      expect(find.byType(PanelLogin), findsOneWidget);
      expect(api.session, isNull);
      expect(api.host, 'net.zhendong.gay');
      expect(await const FlutterSecureStorage().readAll(), {
        'zd.panel.host': 'net.zhendong.gay',
      });
    },
  );
}
