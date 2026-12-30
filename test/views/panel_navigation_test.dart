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
  List<PanelData> nodes = [
    {'name': 'Tokyo', 'id': 1, 'is_online': true},
    {'name': 'JP link', 'id': 2, 'is_online': false},
  ];
  bool bound = true;
  List<PanelData> records = [];
  @override
  Stream<String> chat(List<PanelData> messages) async* {
    yield 'Quick ';
    yield 'reply';
  }

  @override
  Future<PanelData> request(
    String endpoint, {
    PanelData? body,
    String? method,
    Map<String, String>? query,
  }) async {
    final value = switch (endpoint) {
      'ai/config' => {
        'quick_prompts': ['Check connection'],
      },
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
  late _Api api;
  late _Switch action;

  Future<void> pump(
    WidgetTester tester, {
    bool proxies = false,
    bool gate = false,
    List<Proxy>? choices,
  }) async {
    api = _Api();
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
        tester.widget<EditableText>(find.byType(EditableText)).controller.text,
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

  testWidgets('long pressing the original proxy card opens its telemetry', (
    tester,
  ) async {
    await pump(tester, proxies: true);
    await press(tester, '代理');
    final card = find.byType(ProxyCard).first;
    expect(find.byType(ProxyCard), findsOneWidget);
    expect(find.text('Tokyo edge'), findsOneWidget);
    expect(find.text('JP link'), findsNothing);
    expect(find.bySemanticsLabel(RegExp('可用')), findsWidgets);
    await tester.longPress(card);
    await tester.pumpAndSettle();
    expect(find.textContaining('13.0–25.0 %'), findsOneWidget);
    expect(find.text('添加到本地代理'), findsNothing);
    await press(tester, 'VLESS');
    await press(tester, 'Hysteria2');
    expect(action.calls, [('Main', 'JP link')]);
    expect(find.textContaining('71.0–71.0 %'), findsOneWidget);
    expect(find.textContaining('13.0–25.0 %'), findsNothing);
  });

  testWidgets(
    'card selects the underlying protocol and keeps one machine per group',
    (tester) async {
      await pump(tester, proxies: true);
      await press(tester, '代理');
      final options = tester
          .widget<ProtocolPicker>(find.byType(ProtocolPicker))
          .options;
      await press(tester, 'VLESS');
      expect(find.text('JP link'), findsNothing);
      await press(tester, 'Hysteria2');
      expect(action.calls, [('Main', 'JP link')]);
      expect(find.byType(ProxyCard), findsOneWidget);
      expect(
        tester.widget<ProxyCard>(find.byType(ProxyCard)).proxy.name,
        'JP link',
      );
      expect(find.text('Hysteria2'), findsOneWidget);
      await tester.tap(find.text('Tokyo edge'));
      await tester.pumpAndSettle();
      expect(action.calls.last, ('Main', 'JP link'));
      globalState.container
              .read(queryProvider(QueryTag.proxies).notifier)
              .value =
          'edge';
      await tester.pumpAndSettle();
      expect(find.byType(ProxyCard), findsOneWidget);
      expect(
        tester.widget<ProtocolPicker>(find.byType(ProtocolPicker)).options,
        same(options),
      );
      api.bound = false;
      await tester.pump(const Duration(seconds: 31));
      await tester.pumpAndSettle();
      expect(find.text('Tokyo edge'), findsNothing);
      globalState.container
              .read(queryProvider(QueryTag.proxies).notifier)
              .value =
          '';
      await tester.pumpAndSettle();
      expect(find.byType(ProxyCard), findsNWidgets(2));
    },
  );

  testWidgets('unknown routes and explicit bindings stay independent', (
    tester,
  ) async {
    await pump(
      tester,
      proxies: true,
      choices: const [
        Proxy(name: 'West vless', type: 'Vless'),
        Proxy(name: 'West hy2', type: 'Hysteria2'),
        Proxy(name: '美国直连 vless', type: 'Vless'),
        Proxy(name: '美国直连 hy2', type: 'Hysteria2'),
        Proxy(name: 'DIRECT', type: 'Direct'),
      ],
    );
    api.bound = false;
    api.nodes = [
      {'id': 1, 'name': 'West vless'},
      {'id': 2, 'name': 'West hy2'},
      {'id': 3, 'name': '美国直连 vless', 'machine_id': 9, 'machine_name': 'North'},
      {'id': 4, 'name': '美国直连 hy2', 'machine_id': null},
    ];
    await press(tester, '代理');
    expect(find.byType(ProxyCard), findsNWidgets(5));
    for (final name in [
      'West vless',
      'West hy2',
      'North',
      '美国直连 hy2',
      'DIRECT',
    ]) {
      expect(find.text(name), findsOneWidget);
    }
  });

  testWidgets(
    'machine names survive unrelated node labels and a single protocol',
    (tester) async {
      await pump(
        tester,
        proxies: true,
        choices: const [
          Proxy(name: '日本 电信直连', type: 'Vless'),
          Proxy(name: '日本 hy2', type: 'Hysteria2'),
          Proxy(name: '台湾 vless', type: 'Vless'),
          Proxy(name: '[vless]美国直连 vless', type: 'Vless'),
          Proxy(name: '美国直连 vless MUX + Brutal', type: 'Vless'),
          Proxy(name: '美国直连 hy2', type: 'Hysteria2'),
        ],
      );
      api.bound = false;
      api.nodes = [
        {
          'id': 1,
          'name': '日本 电信直连',
          'machine_id': 11,
          'machine_name': '日本-GCP',
        },
        {
          'id': 2,
          'name': '日本 hy2',
          'machine_id': '11',
          'machine_name': '日本-GCP',
        },
        {
          'id': 3,
          'name': '台湾 vless',
          'machine_id': 12,
          'machine_name': '台湾-GCP',
        },
        {
          'id': 4,
          'name': '美国直连 vless',
          'machine_id': 13,
          'machine_name': '美国直连',
        },
        {
          'id': 5,
          'name': '美国直连 vless MUX + Brutal',
          'machine_id': 13,
          'machine_name': '美国直连',
        },
        {'id': 6, 'name': '美国直连 hy2', 'machine_id': 13, 'machine_name': '美国直连'},
      ];
      await press(tester, '代理');
      expect(find.byType(ProxyCard), findsNWidgets(3));
      for (final name in ['日本-GCP', '台湾-GCP', '美国直连']) {
        expect(find.text(name), findsOneWidget);
      }
      for (final node in api.nodes) {
        expect(find.text(node['name'] as String), findsNothing);
      }
      final japan = find.ancestor(
        of: find.text('日本-GCP'),
        matching: find.byType(ProxyCard),
      );
      await tester.tap(
        find.descendant(of: japan, matching: find.text('VLESS')),
      );
      await tester.pumpAndSettle();
      await press(tester, 'Hysteria2');
      expect(action.calls, [('Main', '日本 hy2')]);
      expect(find.byType(ProxyCard), findsNWidgets(3));
      await tester.longPress(find.text('日本-GCP'));
      await tester.pumpAndSettle();
      expect(find.textContaining('71.0–71.0 %'), findsOneWidget);
      for (final node in api.nodes) {
        node.remove('machine_id');
        node.remove('machine_name');
      }
      await tester.binding.handlePopRoute();
      await tester.pump(const Duration(seconds: 31));
      await tester.pumpAndSettle();
      expect(find.byType(ProxyCard), findsNWidgets(3));
      for (final name in ['日本-GCP', '台湾-GCP', '美国直连']) {
        expect(find.text(name), findsOneWidget);
      }
    },
  );

  testWidgets('subscription alone keeps both US routes and Brutal choices', (
    tester,
  ) async {
    const routes = ['美国直连', '美国优化联通'];
    await pump(
      tester,
      proxies: true,
      choices: [
        for (final route in routes) ...[
          Proxy(name: '🇺🇸 $route vless', type: 'Vless'),
          Proxy(
            name: '[vless]🇺🇸 $route vless MUX + Brutal TCP',
            type: 'Vless',
          ),
          Proxy(name: '$route hy2', type: 'Hysteria2'),
        ],
      ],
    );
    api.nodes = [];
    await press(tester, '代理');
    expect(find.byType(ProxyCard), findsNWidgets(2));
    for (final route in routes) {
      final card = find.ancestor(
        of: find.text(route),
        matching: find.byType(ProxyCard),
      );
      await tester.tap(find.descendant(of: card, matching: find.text('VLESS')));
      await tester.pumpAndSettle();
      await press(tester, 'VLESS Brutal');
      expect(action.calls.last, (
        'Main',
        '[vless]🇺🇸 $route vless MUX + Brutal TCP',
      ));
    }
  });

  testWidgets('VLESS transports stay selectable within each bound machine', (
    tester,
  ) async {
    const names = ['美国直连', '美国优化联通'];
    const variants = ['vless', 'vless MUX + Brutal', 'vless B', 'vless C'];
    await pump(
      tester,
      proxies: true,
      choices: [
        for (final name in names)
          for (final suffix in variants)
            Proxy(name: '$name $suffix', type: 'Vless'),
      ],
    );
    api.bound = false;
    api.nodes = [
      for (final (machine, name) in names.indexed)
        for (final (i, suffix) in variants.indexed)
          {
            'id': machine * 4 + i + 1,
            'name': '$name $suffix',
            'machine_id': machine + 11,
            'machine_name': name,
            if (i == 0) 'protocol_tags': ['Reality'],
            if (i == 1 && machine == 0) 'protocol_tags': ['Brutal', 'Reality'],
            if (i >= 2) 'tags': ['ws'],
          },
    ];
    await press(tester, '代理');
    expect(find.byType(ProxyCard), findsNWidgets(2));
    Future<void> choose(String machine, String from, String to) async {
      final card = find.ancestor(
        of: find.text(machine),
        matching: find.byType(ProxyCard),
      );
      await tester.tap(find.descendant(of: card, matching: find.text(from)));
      await tester.pumpAndSettle();
      await press(tester, to);
      expect(
        find.descendant(of: card, matching: find.text(to)),
        findsOneWidget,
      );
    }

    for (final name in names) {
      await choose(name, 'VLESS Reality', 'VLESS Brutal');
      expect(action.calls.last, ('Main', '$name vless MUX + Brutal'));
    }
    await choose(names.first, 'VLESS Brutal', 'VLESS WebSocket');
    expect(action.calls.last, ('Main', '美国直连 vless B'));
    await choose(names.first, 'VLESS WebSocket', 'VLESS WebSocket 2');
    expect(action.calls.last, ('Main', '美国直连 vless C'));
    await tester.longPress(find.text(names.first));
    await tester.pumpAndSettle();
    await press(tester, 'VLESS WebSocket 2');
    await press(tester, 'VLESS Reality');
    expect(action.calls.last, ('Main', '美国直连 vless'));
  });

  testWidgets('distinct machine IDs keep identical server titles separate', (
    tester,
  ) async {
    await pump(tester, proxies: true);
    api.bound = false;
    api.nodes = [
      {'id': 1, 'name': 'Tokyo', 'machine_id': 1, 'machine_name': 'Edge'},
      {'id': 2, 'name': 'JP link', 'machine_id': 2, 'machine_name': 'Edge'},
    ];
    await press(tester, '代理');
    expect(find.text('Edge'), findsNWidgets(2));
    expect(find.byType(ProxyCard), findsNWidgets(2));
  });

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

  testWidgets('empty traffic history keeps the range selector', (tester) async {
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
