import 'dart:async';

import 'package:fl_clash/common/xboard.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/config/on_demand.dart';
import 'package:fl_clash/views/dashboard/widgets/status_card.dart';
import 'package:fl_clash/views/panel/gate.dart';
import 'package:fl_clash/views/panel/panel.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../helpers/test_app.dart';
import '../helpers/test_profiles.dart';

class _Setup extends SetupAction {
  @override
  Future<bool> setRunning(bool running, {bool initialize = false}) async {
    expect(running, isFalse);
    return true;
  }
}

class _Toggle extends CommonAction {
  int taps = 0;

  @override
  void toggleRunning() => taps++;
}

class _Api extends Xboard {
  Completer<void>? slowInfo;
  PanelData? draft;
  int usage = 128;
  bool revoked = false;
  bool offline = false;
  bool grouped = false;
  @override
  Future<PanelData> request(
    String endpoint, {
    PanelData? body,
    String? method,
    Map<String, String>? query,
  }) async {
    if (endpoint == 'info') await slowInfo?.future;
    if (endpoint.startsWith('rule-studio/')) draft = body;
    if (endpoint == 'sub-tokens' && offline) throw const PanelFailure();
    final value = switch (endpoint) {
      'info' => {'email': 'user@example.org'},
      'getSubscribe' => {
        'plan': null,
        'transfer_enable': 2048,
        'u': 100,
        'd': 200,
      },
      'sub-tokens' => {
        'tokens': [
          {
            'name': 'Tablet',
            'id': 8,
            'status': revoked ? 'revoked' : 'active',
            'transfer_limit': 512,
            'u': 32,
            'd': usage - 32,
            'used': usage,
            'subscribe_url': 'https://net.zdk.cool/sub/tablet',
            'region_badges': [
              {'label': 'Tokyo'},
            ],
          },
          {
            'name': 'Old',
            'id': 9,
            'status': 'expired',
            'subscribe_url': 'https://net.zdk.cool/sub/old',
          },
        ],
      },
      'reset-cards' => {
        'cards': [
          {'id': 3, 'name': 'Bonus'},
        ],
      },
      'knowledge/fetch' =>
        query?['id'] == null
            ? grouped
                  ? {
                      'Start': [
                        {'id': 1, 'title': 'Guide'},
                        {'id': 2, 'title': 'Install'},
                      ],
                      'Account': [
                        {'id': 3, 'title': 'Billing'},
                      ],
                    }
                  : [
                      {'id': 1, 'title': 'Guide', 'category': 'Start'},
                      {'id': 2, 'title': 'Install', 'category': 'Start'},
                      {'id': 3, 'title': 'Billing', 'category': 'Account'},
                    ]
            : {
                'title': 'Guide',
                'body': '''## Getting started

Use **bold** and `inline`.

1. One
2. Two

> Quoted text

```yaml
mode: rule
```

| A | B |
|---|---|
| 1 | 2 |

[Support](/help)''',
              },
      'rule-studio' => {
        'config': {},
        'scenes': [
          {
            'name': 'Video',
            'id': 42,
            'desc': 'Streaming sites',
            'badge': 'Media',
          },
        ],
        'nodes': [
          {'name': 'Tokyo'},
          {'name': 'Paris'},
        ],
      },
      'rule-studio/preview' => {'content': 'mode: rule'},
      _ => null,
    };
    return {'data': value};
  }
}

void main() {
  late _Api api;
  Future<void> pump(
    WidgetTester tester, {
    Size size = const Size(360, 810),
    int? subId,
    String? endpoint,
    Completer<void>? slowInfo,
  }) async {
    api = _Api()..slowInfo = slowInfo;
    FlutterSecureStorage.setMockInitialValues({
      'zd.panel.host': ?endpoint,
      'zd.panel.session': PanelSession(
        endpoint ?? panelHosts.first,
        'example',
        subId: subId,
      ).encode(),
    });
    addTearDown(() => FlutterSecureStorage.setMockInitialValues({}));
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final container = ProviderContainer(
      overrides: [
        sourcePreviewProvider.overrideWith((_, _) async => null),
        profilesProvider.overrideWith(
          () => TestProfiles([
            if (slowInfo != null)
              const Profile(
                id: 123,
                label: 'Zhendong',
                type: ProfileType.url,
                autoUpdate: false,
                autoUpdateDuration: Duration.zero,
                subscriptionInfo: SubscriptionInfo(total: 2048),
              ),
          ]),
        ),
        if (slowInfo != null)
          currentProfileIdProvider.overrideWithBuild((_, _) => 123),
        commonActionProvider.overrideWith(_Toggle.new),
        setupActionProvider.overrideWith(_Setup.new),
        initProvider.overrideWithBuild((_, _) => true),
      ],
    );
    globalState.container = container;
    addTearDown(container.dispose);
    container.read(viewSizeProvider.notifier).value = size;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TestApp(
          locale: const Locale('zh'),
          child: PanelGate(createClient: () => api),
        ),
      ),
    );
    if (slowInfo != null) {
      await tester.pump(const Duration(milliseconds: 300));
    } else {
      await tester.pumpAndSettle();
    }
  }

  Future<void> tap(WidgetTester tester, String label) async {
    final target = find.text(label).last;
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  testWidgets(
    'the cached switch and settings work while the panel is unreachable',
    (tester) async {
      final slow = Completer<void>();
      await pump(tester, slowInfo: slow, subId: 8);
      expect(find.byType(StatusCard), findsOneWidget);
      expect(find.text('本地'), findsOneWidget);
      expect(find.text('主订阅'), findsNothing);
      await tester.tap(find.byTooltip('启动'));
      final action = globalState.container.read(commonActionProvider.notifier);
      expect((action as _Toggle).taps, 1);
      await tester.tap(find.text('设置').last);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('自启动'), findsOneWidget);
      slow.completeError(const PanelFailure());
      await tester.pumpAndSettle();
      expect(globalState.container.read(currentProfileIdProvider), 123);
      await tester.tap(find.text('仪表盘').last);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(StatusCard), findsOneWidget);
      expect(tester.widget<UserPanel>(find.byType(UserPanel)).error, isNotNull);
    },
  );

  testWidgets(
    'an expired session clears the local profile even during a slow refresh',
    (tester) async {
      final slow = Completer<void>();
      await pump(tester, slowInfo: slow);
      expect(find.byType(StatusCard), findsOneWidget);
      api.session = null;
      api.onExpired!();
      slow.complete();
      await tester.pumpAndSettle();
      expect(find.byType(PanelLogin), findsOneWidget);
      expect(globalState.container.read(profilesProvider), isEmpty);
      expect(await const FlutterSecureStorage().readAll(), isEmpty);
    },
  );

  testWidgets(
    'startup switches update the app settings and open Wi-Fi exclusions',
    (tester) async {
      await pump(tester);
      await tap(tester, '设置');
      await tap(tester, '自启动');
      await tap(tester, '自动运行');
      final settings = globalState.container.read(appSettingProvider);
      expect(settings.autoLaunch, isTrue);
      expect(settings.autoRun, isTrue);
      await tap(tester, '按需运行');
      expect(find.byType(OnDemandView), findsOneWidget);
    },
  );

  testWidgets('sub-proxy drives dashboard quota, sharing and timed refresh', (
    tester,
  ) async {
    await pump(tester);
    await tap(tester, '主订阅');
    expect(find.text('Old'), findsNothing);
    await tap(tester, 'Tablet');
    PanelAccount account() =>
        tester.widget<UserPanel>(find.byType(UserPanel)).account;
    expect(account().link, 'https://net.zdk.cool/sub/tablet');
    expect(account().subscriptions!.remaining, 384);
    expect(find.textContaining('Tablet ·'), findsOneWidget);
    final value = await const FlutterSecureStorage().read(
      key: 'zd.panel.session',
    );
    expect(PanelSession.decode(value)?.subId, 8);
    expect(value, isNot(contains('tablet')));
    api.usage = 256;
    await tester.pump(const Duration(hours: 4, minutes: 59));
    expect(account().subscriptions!.remaining, 384);
    await tester.pump(const Duration(minutes: 1));
    await tester.pumpAndSettle();
    expect(account().subscriptions!.remaining, 256);
    api.revoked = true;
    await tester.tap(find.byTooltip('更新'));
    await tester.pumpAndSettle();
    expect(account().link, isNull);
    expect(account().subscriptions!.unavailable, isTrue);
    await tap(tester, '子代理');
    await tap(tester, '主订阅');
    expect(api.session!.subId, isNull);
    expect(account().subscriptions!.remaining, 1748);
  });

  testWidgets('restoring a sub-proxy keeps it on transient token failures', (
    tester,
  ) async {
    await pump(tester, subId: 8);
    expect(find.textContaining('Tablet ·'), findsOneWidget);
    api.offline = true;
    await tester.tap(find.byTooltip('更新'));
    await tester.pumpAndSettle();
    final panel = tester.widget<UserPanel>(find.byType(UserPanel));
    expect(panel.error, isNotNull);
    expect(panel.account.link, 'https://net.zdk.cool/sub/tablet');
    expect(api.session?.subId, 8);
  });

  for (final size in [const Size(360, 810), const Size(1300, 900)]) {
    testWidgets('categories and search narrow down articles at $size', (
      tester,
    ) async {
      await pump(tester, size: size);
      api.grouped = size.width >= 800;
      if (size.width < 800) await tap(tester, '设置');
      await tap(tester, '使用文档');
      expect(find.text('Account'), findsNWidgets(2));
      await tester.tap(find.text('Start').first);
      await tester.pumpAndSettle();
      expect(find.text('Billing'), findsNothing);
      await tester.enterText(find.byType(EditableText), 'INSTALL');
      await tester.pumpAndSettle();
      expect(find.text('Install'), findsOneWidget);
      expect(find.text('Guide'), findsNothing);
    });
  }

  testWidgets('a custom domain restores its own session and dashboard', (
    tester,
  ) async {
    const domain = 'panel.example.org';
    await pump(tester, endpoint: domain);
    expect(api.session?.host, domain);
    expect(find.text(domain), findsOneWidget);
    expect(find.text('Zhendong 代理'), findsNothing);
  });

  testWidgets('article renders selectable Markdown blocks and links', (
    tester,
  ) async {
    await pump(tester);
    for (final label in ['设置', '使用文档', 'Guide']) {
      await tap(tester, label);
    }
    expect(find.text('Getting started'), findsOneWidget);
    expect(find.text('Use bold and inline.'), findsOneWidget);
    expect(find.text('One'), findsOneWidget);
    expect(find.text('Quoted text'), findsOneWidget);
    expect(find.text('mode: rule'), findsOneWidget);
    expect(find.byType(Table), findsOneWidget);
    expect(find.text('Support'), findsOneWidget);
  });

  testWidgets('scene and chain tabs edit one preview and save payload', (
    tester,
  ) async {
    await pump(tester);
    for (final label in ['设置', '分流自定']) {
      await tap(tester, label);
    }
    expect(find.text('Streaming sites'), findsOneWidget);
    for (final label in [
      '路由目标',
      '直连',
      '链式代理',
      '入口节点',
      'Tokyo',
      '出口节点',
      'Paris',
      '添加',
      '预览',
    ]) {
      await tap(tester, label);
    }
    expect(api.draft?['rules_enabled'], 1);
    expect(panelRows(api.draft?['rules']).single['target_type'], 'direct');
    expect(api.draft?['chain_enabled'], 1);
    expect(panelRows(api.draft?['chains']).single['exit_node'], 'Paris');
    expect(find.text('Clash YAML'), findsOneWidget);
    await tap(tester, '保存');
    expect(api.draft?['force_preview'], isNull);
    expect(api.draft?['report_email_enabled'], 1);
  });

  for (final size in [const Size(360, 810), const Size(1300, 940)]) {
    testWidgets('centered titles, reset actions and version details at $size', (
      tester,
    ) async {
      await pump(tester, size: size);
      for (final label in ['仪表盘', '流量明细', '设置']) {
        if (label != '仪表盘') await tap(tester, label);
        final title = find.descendant(
          of: find.byType(NavigationToolbar),
          matching: find.text(label),
        );
        expect(
          tester.getCenter(title).dx,
          closeTo(tester.getCenter(find.byType(NavigationToolbar)).dx, 1),
        );
      }
      await tap(tester, '流量重置卡');
      expect(
        tester.getCenter(find.text('重置')).dx,
        greaterThan(tester.getCenter(find.text('Bonus #3')).dx),
      );
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      globalState.packageInfo = PackageInfo(
        appName: 'zdClash',
        packageName: 'example',
        version: '1.2.3',
        buildNumber: '2',
      );
      await tap(tester, '关于');
      expect(find.text('检查更新'), findsOneWidget);
      expect(find.text('GitHub Releases'), findsOneWidget);
      expect(find.text('v1.2.3'), findsOneWidget);
      expect(find.text('v0.9.7 · 3bd22c49'), findsOneWidget);
      expect(find.textContaining('衍生自开源项目 FlClash'), findsOneWidget);
    });
  }
}
