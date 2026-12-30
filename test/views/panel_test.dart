import 'package:fl_clash/common/xboard.dart';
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

class _PanelApi extends Xboard {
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
  Future<PanelSession> login(String email, String password) async =>
      session = PanelSession(panelHosts.first, 'session-example');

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
      await tester.tap(find.text('退出登录'));
      await tester.pumpAndSettle();
      expect(find.byType(PanelLogin), findsOneWidget);
      expect(restored.session, isNull);
      expect(await const FlutterSecureStorage().readAll(), isEmpty);
    },
  );

  testWidgets('login requires email and password and hides proxy controls', (
    tester,
  ) async {
    final credentials = <String>[];
    await pump(
      tester,
      PanelLogin(
        busy: false,
        submit: (email, password) async {
          credentials.addAll([email, password]);
        },
      ),
      const Size(390, 844),
    );
    expect(find.text('欢迎回来'), findsOneWidget);
    expect(find.text('仪表盘'), findsNothing);
    final login = find.text('登录');
    await tester.ensureVisible(login);
    await tester.tap(login);
    await tester.pumpAndSettle();
    expect(credentials, isEmpty);
    final fields = find.byType(EditableText);
    await tester.enterText(fields.first, 'demo@example.org');
    await tester.enterText(fields.last, ' example ');
    expect(tester.widget<EditableText>(fields.last).obscureText, isTrue);
    await tester.ensureVisible(login);
    await tester.tap(login);
    await tester.pumpAndSettle();
    expect(credentials, ['demo@example.org', ' example ']);
  });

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

  testWidgets(
    'desktop sidebar exposes account features and no configuration imports',
    (tester) async {
      await pump(tester, panel(), const Size(1280, 940));
      expect(find.text('Example'), findsOneWidget);
      expect(find.textContaining('¥12.00'), findsOneWidget);
      for (final item in ['概览与连接', '订阅与账单', '支持与账户', '切换节点', '我的订单']) {
        expect(find.text(item), findsWidgets);
      }
      for (final item in ['网络', 'DNS', 'MITM', '添加配置', '配置文件']) {
        expect(find.text(item), findsNothing);
      }
      await tester.tap(find.text('客户端下载').first);
      await tester.pumpAndSettle();
      expect(find.text('Windows'), findsOneWidget);
      expect(find.text('Android'), findsOneWidget);
    },
  );

  testWidgets('mobile menu opens and back dismisses it', (tester) async {
    await pump(tester, panel(), const Size(375, 760));
    expect(find.text('概览与连接'), findsNothing);
    await tester.tap(find.byType(IconButton).first);
    await tester.pumpAndSettle();
    expect(find.text('概览与连接'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('概览与连接'), findsNothing);
  });

  for (final size in [const Size(390, 844), const Size(1420, 940)]) {
    testWidgets(
      'active subscription shows the dashboard and node picker at $size',
      (tester) async {
        await pump(tester, panel(), size, ready: true);
        expect(find.byType(StatusCard), findsOneWidget);
        expect(find.byType(ProxyGroupsCard), findsOneWidget);
        expect(find.byType(NetworkSpeedCard), findsOneWidget);
        final nodes = find.text('切换节点').last;
        await tester.ensureVisible(nodes);
        await tester.tap(nodes);
        await tester.pumpAndSettle();
        expect(find.byType(ProxiesView), findsOneWidget);
        expect(find.text('添加配置'), findsNothing);
      },
    );
  }
}
