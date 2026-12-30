import 'package:fl_clash/common/xboard.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/panel/gate.dart';
import 'package:fl_clash/views/panel/panel.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../helpers/test_app.dart';
import '../helpers/test_profiles.dart';

class _Api extends Xboard {
  PanelData? draft;
  int usage = 128;
  bool revoked = false;
  bool offline = false;
  @override
  Future<PanelData> request(
    String endpoint, {
    PanelData? body,
    String? method,
    Map<String, String>? query,
  }) async {
    if (endpoint.startsWith('rule-studio/')) draft = body;
    if (endpoint == 'sub-tokens' && offline) throw const PanelFailure();
    final value = switch (endpoint) {
      'info' => {'email': 'user@example.org'},
      'getSubscribe' => {'transfer_enable': 2048, 'u': 100, 'd': 200},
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
            ? [
                {'id': 1, 'title': 'Guide'},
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
  }) async {
    api = _Api();
    FlutterSecureStorage.setMockInitialValues({
      'zd.panel.session': PanelSession(
        panelHosts.first,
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
        profilesProvider.overrideWith(TestProfiles.new),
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
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String label) async {
    final target = find.text(label).last;
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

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
    await tester.pump(const Duration(minutes: 20));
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

  testWidgets('article renders selectable Markdown blocks and links', (
    tester,
  ) async {
    await pump(tester);
    for (final label in ['设置', '使用文档', '查看']) {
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
      expect(find.text('v1.2.3'), findsOneWidget);
      expect(find.text('v0.9.7 · 3bd22c49'), findsOneWidget);
      expect(find.textContaining('衍生自开源项目 FlClash'), findsOneWidget);
    });
  }
}
