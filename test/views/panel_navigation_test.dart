import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:fl_clash/common/xboard.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/route_map/route_map_card.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/ui/ui.dart';
import 'package:fl_clash/views/dashboard/edit.dart';
import 'package:fl_clash/views/dashboard/widgets/widgets.dart';
import 'package:fl_clash/views/panel/gate.dart';
import 'package:fl_clash/views/panel/panel.dart';
import 'package:fl_clash/views/proxies/card.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart'
    show FlutterSecureStorage;
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../helpers/test_app.dart';
import '../helpers/test_profiles.dart';

part 'panel_proxy_cases.dart';
part 'panel_chat_cases.dart';

class _Api extends Xboard {
  List<PanelData> nodes = [
    {'name': 'Tokyo', 'id': 1, 'is_online': true},
    {'name': 'JP link', 'id': 2, 'is_online': false},
  ];
  bool bound = true;
  List<PanelData> records = [];
  final prompts = <ChatRequest>[];
  final chatConfig = <String, dynamic>{};
  Stream<ChatEvent>? reply;
  String? undone;
  int refreshes = 0;
  @override
  Stream<ChatEvent> chat(ChatRequest request) {
    prompts.add(request);
    return reply ??
        Stream.fromIterable(const [
          ChatEvent(text: 'Quick '),
          ChatEvent(text: 'reply'),
        ]);
  }

  @override
  Future<PanelData> request(
    String endpoint, {
    PanelData? body,
    String? method,
    Map<String, String>? query,
  }) async {
    if (endpoint == 'ai/routing/undo') undone = body?['id'] as String?;
    final value = switch (endpoint) {
      'ai/config' => {
        'quick_prompts': ['Check connection'],
        ...chatConfig,
      },
      'ai/routing/undo' => {'id': null, 'message': 'Restored'},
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
      'stat/traffic-history' => records,
      'server/fetch' => nodes,
      'server/telemetry' => {
        '1': {
          if (bound) ...{'machine_id': 4, 'machine_name': 'Tokyo edge'},
          'history': [
            {'t': 1700000000, 'cpu': 13},
            {'t': 1700001000, 'cpu': 25},
          ],
        },
        '2': {
          if (bound) ...{'machine_id': '4', 'machine_name': 'Tokyo edge'},
          'history': [
            {'t': 1700001000, 'cpu': 71},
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

class _Switch extends ProxiesAction {
  final calls = <(String, String)>[];
  @override
  void changeProxyDebounce(String groupName, String proxyName) {
    calls.add((groupName, proxyName));
    ref
        .read(profilesActionProvider.notifier)
        .updateCurrentSelectedMap(groupName, proxyName);
  }
}

class _Setup extends SetupAction {
  @override
  Future<bool> setRunning(bool running, {bool initialize = false}) async =>
      !running;
}

void main() {
  final panel = _PanelHarness();
  panel.navigationCases();
  panel.chatCases();
  panel.proxyCases();
  testWidgets('desktop proxy and TUN switch independently across views', (
    tester,
  ) async {
    await panel.pump(tester, proxies: true);
    final container = globalState.container;
    container.listen(configProvider, (_, _) {});
    (bool, bool) settings() => (
      container.read(networkSettingProvider).systemProxy,
      container.read(patchClashConfigProvider).tun.enable,
    );

    Future<void> toggle(String label) async {
      final target = find.text(label);
      await tester.ensureVisible(target);
      await tester.tap(target);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }

    expect(find.byType(NetworkTakeoverCard), findsOneWidget);
    expect(settings(), (true, false));
    await toggle('虚拟网卡');
    expect(settings(), (true, true));

    const wide = Size(1420, 980);
    tester.view.physicalSize = wide;
    container.read(viewSizeProvider.notifier).value = wide;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(NetworkTakeoverTile), findsNWidgets(2));
    await toggle('系统代理');
    expect(settings(), (false, true));

    await panel.press(tester, '设置');
    await panel.press(tester, '虚拟网卡');
    expect(settings(), (false, false));
    await panel.press(tester, '系统代理');
    expect(settings(), (true, false));
  });
  testWidgets(
    'reduced motion keeps the dashboard in place and resize ends editing',
    (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await panel.pump(tester, proxies: true);
      await tester.pumpAndSettle();
      final status = find.byType(StatusCard);
      final before = tester.getRect(status);
      await tester.tap(find.byTooltip('编辑'));
      await tester.pumpAndSettle();
      expect(tester.getRect(status), before);
      expect(find.byType(DashboardEditSway), findsNothing);
      await tester.tap(find.byTooltip('完成'));
      await tester.pump();
      await tester.tap(find.byTooltip('编辑'));
      await tester.pump();
      tester.view.physicalSize = const Size(1450, 980);
      globalState.container.read(viewSizeProvider.notifier).value = const Size(
        1450,
        980,
      );
      await tester.pumpAndSettle();
      expect(find.byTooltip('编辑'), findsOneWidget);
      expect(find.byTooltip('完成'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
  for (final wide in [false, true]) {
    testWidgets('dashboard order and visibility at wide=$wide', (tester) async {
      await panel.pump(tester, proxies: true);
      final container = globalState.container;
      container.listen(appSettingProvider, (_, _) {});
      Future<void> settleEdit() async {
        for (var i = 0; i < 12; i++) {
          await tester.pump(const Duration(milliseconds: 80));
        }
      }

      if (wide) {
        tester.view.physicalSize = const Size(1420, 980);
        container.read(viewSizeProvider.notifier).value = const Size(1420, 980);
        await settleEdit();
      }

      final status = find.byType(StatusCard);
      final subscription = find.ancestor(
        of: find.text('Standard'),
        matching: find.byType(DashboardEditSway),
      );
      final connections = find.byType(ConnectionStatsCard);
      await tester.tap(find.byTooltip('编辑'));
      await settleEdit();
      expect(find.byType(SortHandle), findsNothing);
      expect(subscription, findsOneWidget);
      expect(find.byTooltip('移除 订阅信息'), findsNothing);
      final map = find.byType(RouteMapCard);
      final start = tester.getCenter(status);
      final destination = wide
          ? tester.getRect(connections).topCenter +
                Offset(0, tester.getSize(status).height / 2)
          : tester.getRect(map).topCenter +
                Offset(0, tester.getSize(status).height / 2);
      final drag = await tester.startGesture(
        start,
        kind: wide ? PointerDeviceKind.mouse : PointerDeviceKind.touch,
      );
      await tester.pump(const Duration(milliseconds: 600));
      await drag.moveTo(Offset.lerp(start, destination, 0.25)!);
      await tester.pump();
      await drag.moveTo(destination);
      await tester.pump(const Duration(milliseconds: 400));
      await drag.up();
      await settleEdit();
      if (wide) {
        expect(
          tester.getCenter(status).dx,
          greaterThan(tester.getCenter(subscription).dx),
        );
      } else {
        expect(tester.getCenter(status).dy, lessThan(tester.getCenter(map).dy));
      }
      final remove = find.byTooltip('移除 实时连接');
      await tester.ensureVisible(remove);
      await tester.tap(remove);
      await settleEdit();
      expect(connections, findsNothing);
      final s = container.read(appSettingProvider);
      expect(
        (wide ? s.panelDesktopOrder : s.panelMobileOrder).first,
        wide ? 'networkTakeover' : 'status',
      );
      expect(wide ? s.panelMobileOrder : s.panelDesktopOrder, isEmpty);
      expect(s.panelHidden, hasLength(1));
      expect(AppSettingProps.fromJson(jsonDecode(jsonEncode(s))), s);
      if (wide) {
        expect(
          s.panelDesktopOrder.indexOf('status'),
          greaterThan(s.panelDesktopOrder.indexOf('divider')),
        );
      }
      await tester.tap(find.byTooltip('完成'));
      await settleEdit();
      expect(find.byType(DashboardEditSway), findsNothing);
      expect(connections, findsNothing);
      await tester.tap(find.byTooltip('编辑'));
      await settleEdit();
      final add = find.byType(DashboardAddRow);
      await tester.ensureVisible(add);
      await tester.tap(add);
      await settleEdit();
      expect(connections, findsOneWidget);
      expect(container.read(appSettingProvider).panelHidden, isEmpty);
      await tester.tap(find.text('重置'));
      await settleEdit();
      await tester.binding.handlePopRoute();
      await settleEdit();
      expect(find.byTooltip('编辑'), findsOneWidget);
      expect(container.read(appSettingProvider).panelHidden, isEmpty);
      expect(container.read(appSettingProvider).panelDesktopOrder, isEmpty);
      expect(container.read(appSettingProvider).panelMobileOrder, isEmpty);
      expect(tester.takeException(), isNull);
    });
    testWidgets(
      'personal center separates account and expandable details at wide=$wide',
      (tester) async {
        await panel.pump(tester);
        if (wide) {
          tester.view.physicalSize = const Size(1420, 980);
          globalState.container.read(viewSizeProvider.notifier).value =
              const Size(1420, 980);
          await tester.pumpAndSettle();
        }
        await panel.press(tester, '设置');
        await panel.press(tester, '个人中心');
        expect(find.text('登录与安全'), findsOneWidget);
        expect(find.text('Standard'), findsOneWidget);
        expect(find.textContaining('请妥善保管'), findsNothing);
        await panel.press(tester, '子订阅令牌');
        expect(find.textContaining('请妥善保管'), findsOneWidget);
        await panel.press(tester, '子订阅令牌');
        expect(find.textContaining('请妥善保管'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }
}

class _PanelHarness {
  late _Api api;
  late _Switch action;

  Future<void> pump(
    WidgetTester tester, {
    bool proxies = false,
    bool gate = false,
    List<Proxy>? choices,
  }) async {
    api = _Api();
    globalState.packageInfo = PackageInfo(
      appName: 'zdClash',
      packageName: 'example',
      version: '1.2.3',
      buildNumber: '4',
    );
    action = _Switch();
    addTearDown(api.close);
    const size = Size(360, 760);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final profile = Profile.normal().copyWith(currentGroupName: 'Main');
    final groups = [
      Group(
        name: 'Main',
        type: GroupType.Selector,
        hidden: false,
        now: 'Tokyo',
        all:
            choices ??
            const [
              Proxy(name: 'Tokyo', type: 'Vless'),
              Proxy(name: 'JP link', type: 'Hysteria2'),
            ],
      ),
    ];
    final container = ProviderContainer(
      overrides: [
        sourcePreviewProvider.overrideWith((_, _) async => null),
        profilesProvider.overrideWith(
          () => TestProfiles(proxies ? [profile] : []),
        ),
        initProvider.overrideWithBuild((_, _) => true),
        setupActionProvider.overrideWith(_Setup.new),
        if (proxies) ...[
          proxiesActionProvider.overrideWith(() => action),
          proxiesStyleSettingProvider.overrideWithBuild(
            (_, _) => Config.realFromJson(null).proxiesStyleProps,
          ),
          currentProfileIdProvider.overrideWithBuild((_, _) => profile.id),
          currentGroupsStateProvider.overrideWithValue(
            GroupsState(value: groups),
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
                  refresh: () async {
                    api.refreshes++;
                  },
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

  void navigationCases() {
    testWidgets(
      'Tailscale starts with device management and offers official keys',
      (tester) async {
        await pump(tester);
        await press(tester, '设置');
        await press(tester, 'Tailscale');
        expect(find.text('启用 Tailscale'), findsOneWidget);
        expect(find.text('管理设备'), findsOneWidget);
        expect(find.text('认证密钥'), findsNothing);
        await press(tester, '服务');
        await press(tester, 'Tailscale 官方');
        expect(find.text('认证密钥'), findsOneWidget);
        expect(find.text('Tailscale 官网'), findsOneWidget);
        expect(
          find.text('tailscale 服务费用需用户自行承担，密钥不会上传到 Zhendong 的服务器'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'AI composer stays above keyboard and returns to the active tab',
      (tester) async {
        await pump(tester);
        await press(tester, '设置');
        await tester.tap(find.byTooltip('AI 助手'));
        await tester.pumpAndSettle();
        expect(find.byType(LiquidGlass), findsWidgets);
        expect(find.byType(GooPane), findsWidgets);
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
      'assistant prompts fill the composer and the reply streams into one bubble',
      (tester) async {
        await pump(tester);
        await tester.tap(find.byTooltip('AI 助手'));
        await tester.pumpAndSettle();
        await press(tester, 'Check connection');
        expect(
          tester
              .widget<EditableText>(find.byType(EditableText))
              .controller
              .text,
          'Check connection',
        );
        await tester.tap(find.byTooltip('发送'));
        await tester.pumpAndSettle();
        expect(find.text('Quick reply'), findsOneWidget);
        expect(find.text('Check connection'), findsOneWidget);
        await tester.tap(find.byTooltip('删除'));
        await tester.pumpAndSettle();
        expect(find.text('Quick reply'), findsNothing);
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

    testWidgets('traffic candles respond to scrubbing and changing range', (
      tester,
    ) async {
      await pump(tester);
      final now = DateTime.now();
      api.records = [
        for (final days in [19, 2, 1])
          {
            'record_at':
                DateTime(
                  now.year,
                  now.month,
                  now.day - days,
                ).millisecondsSinceEpoch ~/
                1000,
            'u': days * 1048576,
            'd': 1048576,
            'server_rate': 2,
          },
      ];
      await press(tester, '流量明细');
      expect(find.text('25 MB'), findsOneWidget);
      expect(find.text('50 MB'), findsOneWidget);
      expect(find.text('MA5 8.3 MB'), findsOneWidget);
      final plot = find.byWidgetPredicate(
        (w) => w is CustomPaint && w.size.height == 190,
      );
      await tester.dragFrom(tester.getCenter(plot), const Offset(-130, 0));
      await tester.pumpAndSettle();
      expect(find.text('MA5 20 MB'), findsOneWidget);
      await press(tester, '14 天');
      expect(find.text('5 MB'), findsOneWidget);
      expect(find.text('10 MB'), findsOneWidget);
      expect(find.text('MA5 8.3 MB'), findsOneWidget);
    });

    testWidgets('empty traffic history keeps the range selector', (
      tester,
    ) async {
      await pump(tester);
      await press(tester, '流量明细');
      await press(tester, '30 天');
      expect(find.textContaining('MA5'), findsNothing);
      expect(find.text('0 B'), findsWidgets);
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
      expect(find.text('切换服务端点'), findsOneWidget);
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
        expect(find.text(panelHosts.first), findsOneWidget);
        await press(tester, '切换服务端点');
        await press(tester, '其他');
        final field = find.descendant(
          of: find.byType(InputDialog),
          matching: find.byType(EditableText),
        );
        await tester.enterText(field, 'https://Panel.Example.org/');
        await press(tester, '提交');
        expect(api.session, isNotNull);
        await press(tester, '确定');
        expect(find.byType(PanelLogin), findsOneWidget);
        expect(api.session, isNull);
        expect(api.host, 'panel.example.org');
        expect(await const FlutterSecureStorage().readAll(), {
          'zd.panel.host': 'panel.example.org',
        });
      },
    );
  }
}
