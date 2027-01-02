import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:fl_clash/common/xboard.dart';
import 'package:fl_clash/features/route_map/route_map_card.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/ui/ui.dart';
import 'package:fl_clash/views/dashboard/widgets/widgets.dart';
import 'package:fl_clash/views/proxies/proxies.dart';
import 'package:fl_clash/views/panel/gate.dart';
import 'package:fl_clash/views/panel/panel.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_app.dart';
import '../helpers/test_profiles.dart';

class _PanelAdapter extends Fake implements HttpClientAdapter {
  final requests = <String>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? body,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options.uri.path);
    final (status, json) = switch (options.uri.path) {
      '/api/v1/guest/comm/config' => (
        200,
        '{"data":{"is_email_verify":1,"is_invite_force":1,"is_captcha":1}}',
      ),
      '/api/v1/passport/auth/login'
          when panelMap(options.data)['password'] == 'invalid' =>
        (422, '{"errors":{"password":["Invalid credentials"]}}'),
      '/api/v1/passport/auth/login' => (
        200,
        '{"data":{"auth_data":"Bearer sample"}}',
      ),
      '/api/v1/user/info' => (200, '{"data":{"email":"demo@example.org"}}'),
      '/api/v1/user/getSubscribe' => (200, '{"data":{"plan":null}}'),
      _ => (200, '{"data":[]}'),
    };
    return ResponseBody.fromString(
      json,
      status,
      headers: {
        'content-type': ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _PanelApi extends Xboard {
  final credentials = <String>[];
  final requests = <String>[];
  final order = {'trade_no': 'demo', 'status': 0, 'total_amount': 100};

  @override
  Future<PanelData> request(
    String endpoint, {
    PanelData? body,
    String? method,
    Map<String, String>? query,
  }) async {
    expect(endpoint, 'order/checkout');
    expect(body, {'trade_no': 'demo', 'method': 2});
    requests.add(endpoint);
    return {'type': 0, 'data': 'https://example.org/payment'};
  }

  @override
  Future<PanelSession> login(String email, String password) async {
    credentials.addAll([email, password]);
    return session = PanelSession(panelHosts.first, 'session-example');
  }

  @override
  Future<dynamic> get(String endpoint, [Map<String, String>? query]) async {
    if (session == null) throw const PanelExpired();
    requests.add(endpoint);
    return switch (endpoint) {
      'info' => {'email': 'demo@example.org'},
      'getSubscribe' => <String, dynamic>{'plan': null},
      'getStat' => [0, 0, 0],
      'order/fetch' => [order],
      'order/detail' => order,
      'order/getPaymentMethod' => [
        {'id': 2, 'name': 'Pay'},
      ],
      'order/check' => order['status'],
      'server/fetch' => [
        {'id': 2, 'name': 'Test server', 'is_online': true},
      ],
      'server/telemetry' => {
        '2': {
          'cn_latency': {
            'ct': {'ms': 15},
          },
        },
      },
      'sub-tokens' => {
        'summary': {'active_count': 1, 'total_count': 2},
      },
      _ => null,
    };
  }
}

class _ServerApi extends Xboard {
  final requests = <String>[];
  bool offline = false;

  @override
  Future<PanelData> request(
    String endpoint, {
    PanelData? body,
    String? method,
    Map<String, String>? query,
  }) async {
    requests.add(endpoint);
    if (offline) throw const PanelFailure('Service offline');
    return switch (endpoint) {
      'server/fetch' => {
        'data': [
          {
            'id': 1,
            'name': 'Tokyo A',
            'type': 'hysteria',
            'version': 2,
            'is_online': true,
          },
          {
            'id': 2,
            'name': 'Bravo',
            'tags': ['HK'],
            'is_online': true,
          },
          {'id': 3, 'name': 'Tokyo B'},
        ],
      },
      'server/telemetry' => {
        'meta': {
          'network_availability': {'pct': 98.25},
        },
        'data': {
          '1': {
            'cpu': 20,
            'online': 5,
            'health_24h': [
              {'t': 1700000000, 'uptime_pct': 98, 'avg_cpu': 31},
            ],
            'history': [
              {'t': 1700000000, 'cpu': 31},
              {'t': 1700001800, 'cpu': 20},
            ],
            'cn_latency': {
              'ct': {'ms': 42},
              'cm': {'loss': 100},
            },
            'cn_latency_history': [
              {'t': 1700000000, 'ct': 48},
              {'t': 1700001800, 'ct': 42},
            ],
          },
          '2': {
            'cpu': 9,
            'online': 11,
            'cn_latency': {
              'ct': {'ms': 12},
            },
          },
        },
      },
      'server/network-traffic' => {'data': null},
      'server/latency/refresh' when method == 'POST' => {
        'data': {'refreshed': false, 'cooldown_sec': 5},
      },
      _ => throw StateError(endpoint),
    };
  }
}

class _PanelSetup extends SetupAction {
  @override
  Future<bool> setRunning(bool running, {bool initialize = false}) async {
    expect(running, isFalse);
    return true;
  }
}

void main() {
  Future<void> pump(
    WidgetTester tester,
    Widget child,
    Size size, {
    bool ready = false,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final container = ProviderContainer(
      overrides: [
        sourcePreviewProvider.overrideWith((_, _) async => null),
        profilesProvider.overrideWith(TestProfiles.new),
        setupActionProvider.overrideWith(_PanelSetup.new),
      ],
    );
    globalState.container = container;
    addTearDown(container.dispose);
    container.read(viewSizeProvider.notifier).value = size;
    if (child is PanelGate) container.read(initProvider.notifier).value = true;
    if (ready) {
      container
          .read(profilesActionProvider.notifier)
          .putProfile(Profile.normal(label: 'Zhendong'));
      container.read(initProvider.notifier).value = true;
    }
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TestApp(locale: const Locale('zh'), child: child),
      ),
    );
    if (ready) {
      await tester.pump(const Duration(milliseconds: 450));
    } else {
      await tester.pumpAndSettle();
    }
  }

  testWidgets(
    'first boot, login, session restore and logout stay inside the gate',
    (tester) async {
      FlutterSecureStorage.setMockInitialValues({});
      final first = _PanelApi();
      const size = Size(1200, 945);
      await pump(tester, PanelGate(createClient: () => first), size);
      expect(find.byType(PanelLogin), findsOneWidget);
      expect(first.requests, isEmpty);
      final fields = find.byType(EditableText);
      await tester.enterText(fields.first, 'demo@example.org');
      await tester.enterText(fields.last, 'example');
      await tester.tap(find.text('登录'));
      await tester.pumpAndSettle();
      expect(first.requests, contains('getSubscribe'));
      expect(find.byType(UserPanel), findsOneWidget);
      expect(find.text('CT 15 ms'), findsOneWidget);
      expect(find.textContaining('子订阅令牌   1 / 2'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      final restored = _PanelApi();
      await pump(tester, PanelGate(createClient: () => restored), size);
      expect(restored.requests, contains('getSubscribe'));
      await tester.tap(find.text('设置').first);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('退出登录'));
      await tester.tap(find.text('退出登录'));
      await tester.pumpAndSettle();
      expect(find.byType(PanelLogin), findsOneWidget);
      expect(restored.session, isNull);
      expect(await const FlutterSecureStorage().readAll(), isEmpty);
    },
  );

  testWidgets(
    'mobile login handles JSON rejection and retries into the dashboard',
    (tester) async {
      FlutterSecureStorage.setMockInitialValues({});
      addTearDown(() => FlutterSecureStorage.setMockInitialValues({}));
      final adapter = _PanelAdapter();
      final api = Xboard(adapter: adapter);
      await pump(
        tester,
        PanelGate(createClient: () => api),
        const Size(360, 760),
      );
      final fields = find.byType(EditableText);
      await tester.enterText(fields.first, 'demo@example.org');
      Future<void> submit(String password) async {
        await tester.enterText(fields.last, password);
        final login = find.text('登录');
        await tester.ensureVisible(login);
        await tester.tap(login);
        await tester.pumpAndSettle();
      }

      await submit('invalid');
      expect(adapter.requests, ['/api/v1/passport/auth/login']);
      expect(find.text('Invalid credentials'), findsOneWidget);
      expect(await const FlutterSecureStorage().readAll(), isEmpty);
      await submit('example');
      expect(find.byType(UserPanel), findsOneWidget);
      expect(find.byType(PanelLogin), findsNothing);
      expect(adapter.requests, contains('/api/v1/user/getSubscribe'));
      expect(api.session?.authorization, 'Bearer sample');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('login requires email and password and hides proxy controls', (
    tester,
  ) async {
    final api = _PanelApi();
    addTearDown(api.close);
    await pump(
      tester,
      PanelLogin(busy: false, api: api, authenticate: (action) => action()),
      const Size(390, 844),
    );
    expect(find.text('欢迎回来'), findsOneWidget);
    expect(find.text('仪表盘'), findsNothing);
    final login = find.text('登录');
    await tester.ensureVisible(login);
    await tester.tap(login);
    await tester.pumpAndSettle();
    expect(api.credentials, isEmpty);
    final fields = find.byType(EditableText);
    await tester.enterText(fields.first, 'demo@example.org');
    await tester.enterText(fields.last, ' example ');
    expect(tester.widget<EditableText>(fields.last).obscureText, isTrue);
    await tester.ensureVisible(login);
    await tester.tap(login);
    await tester.pumpAndSettle();
    expect(api.credentials, ['demo@example.org', ' example ']);
  });

  testWidgets(
    'native signup and recovery display the verification requirement',
    (tester) async {
      final adapter = _PanelAdapter();
      final api = Xboard(adapter: adapter);
      addTearDown(api.close);
      await pump(
        tester,
        PanelLogin(busy: false, api: api, authenticate: (action) => action()),
        const Size(390, 844),
      );
      Future<void> press(String label) async {
        final target = find.text(label);
        await tester.ensureVisible(target);
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await press('注册账号');
      expect(find.text('邀请码'), findsOneWidget);
      expect(find.text('邮箱验证码'), findsOneWidget);
      expect(find.textContaining('人机验证'), findsOneWidget);
      await press('返回');
      await press('忘记密码？');
      expect(find.text('邀请码'), findsNothing);
      expect(find.text('新密码'), findsOneWidget);
      expect(find.text('邮箱验证码'), findsOneWidget);
      expect(adapter.requests, List.filled(2, '/api/v1/guest/comm/config'));
      expect(tester.takeException(), isNull);
    },
  );

  UserPanel panel({Xboard? client, Future<void> Function()? refresh}) {
    final api = client ?? Xboard();
    addTearDown(api.close);
    return UserPanel(
      api: api,
      busy: false,
      refresh: refresh ?? () async {},
      logout: () async {},
      account: const PanelAccount(
        {'email': 'demo@example.org', 'balance': 1200},
        {
          'plan': {'name': 'Example'},
          'transfer_enable': 1024,
          'u': 30,
          'd': 20,
        },
        [1, 2, 0],
      ),
    );
  }

  testWidgets(
    'node health filters, sorts and preserves the last reading on refresh failure',
    (tester) async {
      final api = _ServerApi();
      await pump(tester, panel(client: api), const Size(1300, 1360));
      Future<void> press(String label) async {
        await tester.tap(find.text(label).first);
        await tester.pumpAndSettle();
      }

      await press('节点状态');
      expect(find.textContaining('98.25%'), findsOneWidget);
      expect(find.textContaining('在线人数  16'), findsOneWidget);
      expect(find.textContaining('CT 27 ms'), findsOneWidget);
      expect(find.textContaining('HYSTERIA2'), findsOneWidget);
      expect(find.text('CM  超时'), findsOneWidget);
      await press('历史记录');
      expect(find.textContaining('42.0–48.0 ms'), findsOneWidget);
      await press('关闭');
      await press('排序 · 默认');
      await press('CT 延迟 ↑');
      Offset pos(String name) => tester.getTopLeft(find.textContaining(name));
      expect(pos('Bravo').dy, pos('Tokyo A').dy);
      expect(pos('Bravo').dx, lessThan(pos('Tokyo A').dx));
      expect(pos('Tokyo B').dy, greaterThan(pos('Tokyo A').dy));
      await press('地区 · 全部');
      await press('🇯🇵 JP (2)');
      expect(find.textContaining('Bravo'), findsNothing);
      await tester.enterText(find.byType(EditableText), 'hysteria');
      await tester.pumpAndSettle();
      expect(find.textContaining('Tokyo B'), findsNothing);
      expect(api.requests, hasLength(3));
      await press('延迟测试');
      expect(find.textContaining('5 秒后重新测速'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      expect(find.textContaining('重新测速'), findsNothing);
      api.offline = true;
      await tester.pump(const Duration(seconds: 30));
      await tester.pumpAndSettle();
      expect(find.textContaining('Service offline'), findsOneWidget);
      expect(find.textContaining('Tokyo A'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      final calls = api.requests.length;
      await tester.pump(const Duration(minutes: 1));
      expect(api.requests, hasLength(calls));
    },
  );

  testWidgets(
    'mobile node status pauses in the background and resumes without losing search',
    (tester) async {
      final api = _ServerApi();
      await pump(tester, panel(client: api), const Size(340, 740));
      await tester.tap(find.text('节点状态').first);
      await tester.pumpAndSettle();
      expect(api.requests, hasLength(3));
      await tester.enterText(find.byType(EditableText), 'Tokyo A');
      await tester.pumpAndSettle();
      expect(find.textContaining('Bravo'), findsNothing);
      expect(find.textContaining('Tokyo A'), findsWidgets);
      final transition = tester.binding.handleAppLifecycleStateChanged;
      transition(AppLifecycleState.inactive);
      transition(AppLifecycleState.hidden);
      transition(AppLifecycleState.paused);
      try {
        await tester.pump(const Duration(minutes: 1));
        expect(api.requests, hasLength(3));
      } finally {
        transition(AppLifecycleState.hidden);
        transition(AppLifecycleState.inactive);
        transition(AppLifecycleState.resumed);
      }
      await tester.pumpAndSettle();
      expect(api.requests, hasLength(6));
      expect(find.textContaining('Bravo'), findsNothing);
      expect(find.textContaining('Tokyo B'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'QR checkout refreshes the account only after payment and never resubmits',
    (tester) async {
      final api = _PanelApi()
        ..session = PanelSession(panelHosts.first, 'session-example');
      var refreshes = 0;
      await pump(
        tester,
        panel(
          client: api,
          refresh: () async {
            refreshes++;
          },
        ),
        const Size(1280, 940),
      );
      for (final text in ['我的订单', '查看', 'Pay  ¥1.00', '确定']) {
        await tester.tap(find.text(text).last);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump(const Duration(milliseconds: 500));
      }
      expect(find.byType(QrCodeView), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
      expect(api.requests, contains('order/check'));
      expect(refreshes, 0);
      api.order['status'] = 3;
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(find.byType(QrCodeView), findsNothing);
      expect(find.text('Example'), findsOneWidget);
      expect(refreshes, 1);
      expect(api.requests.where((e) => e == 'order/checkout'), hasLength(1));
    },
  );

  testWidgets('desktop sidebar starts at the top and exposes panel shortcuts', (
    tester,
  ) async {
    await pump(tester, panel(client: _PanelApi()), const Size(1280, 940));
    expect(find.text('Example'), findsOneWidget);
    expect(find.textContaining('¥12.00'), findsOneWidget);
    final sidebar = find.byType(NavigationSidebar);
    expect(tester.getTopLeft(sidebar).dy, 0);
    expect(tester.getTopLeft(find.text('仪表盘').first).dy, lessThan(120));
    expect(
      tester
          .widget<NavigationSidebar>(sidebar)
          .destinations
          .map((d) => d.label),
      ['仪表盘', '代理', '流量明细', '节点状态', '分流自定', '使用文档', 'AI 助手', '设置'],
    );
    expect(find.text('概览与连接'), findsNothing);
    expect(find.byTooltip('AI 助手'), findsNothing);
    await tester.tap(
      find.descendant(of: sidebar, matching: find.text('AI 助手')),
    );
    await tester.pumpAndSettle();
    expect(find.byType(EditableText), findsOneWidget);
    await tester.tap(find.text('设置').first);
    await tester.pumpAndSettle();
    expect(find.text('我的订单'), findsOneWidget);
    expect(find.text('个人中心'), findsOneWidget);
    for (final item in ['网络', 'DNS', 'MITM', '添加配置', '配置文件']) {
      expect(find.text(item), findsNothing);
    }
    expect(find.text('客户端下载'), findsNothing);
  });

  testWidgets('mobile dock opens settings and returns to dashboard', (
    tester,
  ) async {
    await pump(tester, panel(), const Size(375, 760));
    expect(find.text('概览与连接'), findsNothing);
    expect(find.byType(NavigationDock), findsOneWidget);
    expect(find.text('客户端下载'), findsNothing);
    await tester.tap(find.text('设置').last);
    await tester.pumpAndSettle();
    for (final item in ['购买订阅', '我的订单', '分流自定', '个人中心', '使用文档', '主题']) {
      expect(find.text(item), findsWidgets);
    }
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Example'), findsOneWidget);
  });

  for (final size in [const Size(390, 844), const Size(1420, 940)]) {
    testWidgets(
      'active subscription shows the dashboard and node picker at $size',
      (tester) async {
        await pump(tester, panel(), size, ready: true);
        expect(find.byType(StatusCard), findsOneWidget);
        final map = tester.getRect(find.byType(RouteMapCard));
        final status = tester.getRect(find.byType(StatusCard));
        if (size.width > 1000) {
          expect(map.left, greaterThan(status.right));
          expect(map.top, closeTo(status.top, 1));
        } else {
          expect(map.bottom, lessThan(status.top));
        }
        final subscription = find
            .ancestor(of: find.text('Zhendong 代理'), matching: find.byType(Card))
            .first;
        expect(
          tester.getSize(subscription).width,
          tester.getSize(find.byType(StatusCard)).width,
        );
        expect(
          tester.getBottomLeft(find.byType(StatusCard)).dy,
          lessThan(tester.getTopLeft(find.text('Zhendong 代理')).dy),
        );
        expect(find.byType(ProxyGroupsCard), findsOneWidget);
        expect(find.byType(NetworkSpeedCard), findsOneWidget);
        expect(
          tester.widget<MemoryInfo>(find.byType(MemoryInfo)).summaryOnly,
          isTrue,
        );
        expect(find.text('Zhendong 代理'), findsOneWidget);
        expect(find.text('本机'), findsNothing);
        expect(find.text('切换节点'), findsNothing);
        final nodes = find.text('代理').last;
        await tester.ensureVisible(nodes);
        await tester.tap(nodes);
        await tester.pumpAndSettle();
        expect(find.byType(ProxiesView), findsOneWidget);
        expect(find.text('添加配置'), findsNothing);
      },
    );
  }
}
