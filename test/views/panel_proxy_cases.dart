part of 'panel_navigation_test.dart';

extension on _PanelHarness {
  void proxyCases() {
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
        {
          'id': 3,
          'name': '美国直连 vless',
          'machine_id': 9,
          'machine_name': 'North',
        },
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
          {
            'id': 6,
            'name': '美国直连 hy2',
            'machine_id': 13,
            'machine_name': '美国直连',
          },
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
        expect(find.byType(ProxyCard), findsNWidgets(6));
        expect(find.text('日本-GCP'), findsNothing);
        expect(find.text('日本 电信直连'), findsOneWidget);
      },
    );

    testWidgets('subscription names alone never create machine bindings', (
      tester,
    ) async {
      await pump(
        tester,
        proxies: true,
        choices: const [
          Proxy(name: '🇺🇸 美国直连 vless', type: 'Vless'),
          Proxy(name: '[vless]🇺🇸 美国直连 vless MUX + Brutal TCP', type: 'Vless'),
          Proxy(name: '美国直连 hy2', type: 'Hysteria2'),
        ],
      );
      api.nodes = [];
      await press(tester, '代理');
      expect(find.byType(ProxyCard), findsNWidgets(3));
      expect(find.text('美国直连'), findsNothing);
    });

    testWidgets(
      'Xboard bindings track Tsubasa, new nodes and machine renames',
      (tester) async {
        await pump(
          tester,
          proxies: true,
          choices: const [
            Proxy(name: '美国 2', type: 'Vless'),
            Proxy(name: '美国 2 Hysteria2', type: 'Hysteria2'),
            Proxy(name: '美国 2 Tsubasa', type: 'Tsubasa'),
            Proxy(name: 'New line', type: 'Trojan'),
          ],
        );
        api.bound = false;
        api.nodes = [
          for (final (id, name, type) in [
            (2, '美国 2', 'vless'),
            (46, '美国 2 Hysteria2', 'hysteria'),
            (47, '美国 2 Tsubasa', 'tsubasa'),
          ])
            {
              'id': id,
              'name': name,
              'type': type,
              'machine_id': 4,
              'machine_name': '美国服务器',
              'protocol_tags': [if (id == 2) 'Reality'],
            },
        ];
        await press(tester, '代理');
        expect(find.byType(ProxyCard), findsNWidgets(2));
        expect(find.text('美国服务器'), findsOneWidget);
        expect(find.text('美国 2'), findsNothing);
        await press(tester, 'VLESS Reality');
        await press(tester, 'Tsubasa');
        expect(action.calls.last, ('Main', '美国 2 Tsubasa'));
        api.nodes.add({
          'id': 88,
          'name': 'New line',
          'type': 'trojan',
          'machine_id': 4,
        });
        for (final node in api.nodes) {
          node['machine_name'] = 'Edge A';
        }
        await tester.pump(const Duration(seconds: 31));
        await tester.pumpAndSettle();
        expect(find.byType(ProxyCard), findsOneWidget);
        expect(find.text('Edge A'), findsOneWidget);
        expect(
          tester.widget<ProtocolPicker>(find.byType(ProtocolPicker)).options,
          ['VLESS Reality', 'Hysteria2', 'Tsubasa', 'Trojan'],
        );
        await press(tester, 'Tsubasa');
        await press(tester, 'Trojan');
        expect(action.calls.last, ('Main', 'New line'));
      },
    );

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
              if (i == 1) 'protocol_tags': ['Brutal', 'Reality'],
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

    testWidgets('ambiguous and incomplete bindings cannot absorb a proxy', (
      tester,
    ) async {
      await pump(
        tester,
        proxies: true,
        choices: const [
          Proxy(name: 'Line', type: 'Vless'),
          Proxy(name: 'line', type: 'Hysteria2'),
          Proxy(name: 'Stale', type: 'Trojan'),
          Proxy(name: 'Duplicate', type: 'Vless'),
          Proxy(name: 'Unnamed', type: 'Tsubasa'),
        ],
      );
      api.bound = false;
      api.nodes = [
        for (final (id, name, type) in [
          (1, 'Line', 'vless'),
          (2, 'line', 'hysteria'),
          (3, 'Stale', 'tsubasa'),
          (4, 'Duplicate', 'vless'),
          (5, 'Duplicate', 'vless'),
          (6, 'Unnamed', 'tsubasa'),
        ])
          {
            'id': id,
            'name': name,
            'type': type,
            if (id == 2) 'version': 2,
            'machine_id': 9,
            if (id != 6) 'machine_name': 'Edge',
          },
      ];
      await press(tester, '代理');
      expect(find.byType(ProxyCard), findsNWidgets(4));
      for (final title in ['Edge', 'Stale', 'Duplicate', 'Unnamed']) {
        expect(find.text(title), findsOneWidget);
      }
    });
  }
}
