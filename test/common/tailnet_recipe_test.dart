import 'dart:convert';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/core_compose.dart';

void main() {
  group('the tailnet setting', () {
    Future<Map<String, dynamic>> composed(Tailscale tailscale) =>
        composedWithPatch(
          {
            'proxies': [
              {
                'name': 'node',
                'type': 'socks5',
                'server': '192.0.2.1',
                'port': 1080,
              },
            ],
            'mesh': {
              'tailscale': {'enable': true, 'auth-key': 'from-the-profile'},
            },
            'rules': ['MATCH,DIRECT'],
          },
          addedRules: const [
            Rule(
              ruleAction: RuleAction.DOMAIN_SUFFIX,
              content: 'ts.net',
              ruleTarget: tailscaleOutbound,
            ),
            Rule(
              ruleAction: RuleAction.DOMAIN_SUFFIX,
              content: 'corp.example',
              ruleTarget: 'Office',
              customExit: true,
            ),
          ],
          exitTargets: const {'Office': tailscaleOutbound},
          overrides: const ProfileOverrides(tailscaleDialerProxy: 'node'),
          tailscale: tailscale,
        );

    test(
      'managed joins require an eligible profile and never export a key',
      () {
        const stale = Tailscale(
          authKey: 'tskey-auth-secret',
          enable: true,
          ephemeral: true,
          controlUrl: zhendongControl,
        );
        expect(stale.localSettings.authKey, isEmpty);
        expect(stale.localSettings.ephemeral, isFalse);
        expect(const Tailscale().localSettings.managed, isTrue);
        const existing = Tailscale(authKey: 'tskey-auth-test', enable: true);
        expect(existing.localSettings, existing);
        expect(stale.canJoin('DIRECT'), isFalse);
        Recipe recipe(int? id) => const Recipe(source: 'test').withPatch(
          recipePatchOf(
            PatchInputs(
              patchConfig: const PatchClashConfig(),
              defaultUA: 'test',
              appendSystemDns: false,
              overrides: const ProfileOverrides(tailscaleDialerProxy: 'edge'),
              managedProfileId: id,
              tailscale: stale,
            ),
          ),
          hostEffects: false,
        );
        expect(recipe(null).joinsManagedTailnet, isFalse);
        expect(recipe(7).joinsManagedTailnet, isTrue);
        final document = jsonEncode(recipe(7).toJson());
        expect(document, contains('tailscale/zhendong-7'));
        expect(document, isNot(contains('tskey-auth-')));
        expect(document, isNot(contains('auth-key')));
        expect(document, contains('"proxy-only":true'));
        expect(document, contains('"dialer-proxy":"edge"'));
      },
    );

    test('Tailscale upstream only accepts static targets by category', () {
      const excluded = [
        '',
        ' ',
        'TAILSCALE',
        'DIRECT',
        'PASS',
        'PASS-RULE',
        'COMPATIBLE',
        'REJECT',
        'REJECT-DROP',
        'REJECT-NO-DROP',
        'REJECT-TINYGIF',
        'REJECT-IMG',
        'REJECT-DICT',
        'REJECT-ARRAY',
        'REJECT-200',
        'REJECT-VIDEO',
      ];
      for (final explicit in [true, false]) {
        final raw = {
          'proxies': [
            {'name': 'local', 'type': 'direct'},
            {'name': 'fallback', 'type': 'Compatible'},
            for (final name in [...excluded, 'GLOBAL', 'X'])
              {'name': name, 'type': 'ss'},
          ],
          'proxy-groups': [
            for (final name in [...excluded, if (explicit) 'GLOBAL', 'G'])
              {'name': name, 'type': 'select'},
          ],
          'proxy-providers': {
            'remote': {'type': 'file', 'path': 'x'},
          },
        };
        final targets = tailnetProxiesOf(raw);
        expect(targets.nodes, {'X': 'ss'});
        expect(targets.groups, {
          if (explicit) 'GLOBAL': 'select',
          'G': 'select',
        });
      }
    });

    composedTest(
      'dials through the picked group and refuses a profile without it',
      () async {
        const inputs = PatchInputs(
          patchConfig: PatchClashConfig(),
          overrides: ProfileOverrides(tailscaleDialerProxy: 'Exit'),
          appendSystemDns: false,
          defaultUA: 'FlClash-Test',
          tailscale: Tailscale(authKey: 'tskey-auth-sample', enable: true),
        );
        Future<Object?> dialerOf(List<String> groups) async =>
            (await composedByCore({
              'proxy-groups': [
                for (final name in groups)
                  {
                    'name': name,
                    'type': 'select',
                    'proxies': ['DIRECT'],
                  },
              ],
            }, recipePatchOf(inputs)))['mesh']['tailscale']['dialer-proxy'];

        expect(await dialerOf(['Exit']), 'Exit');
        await expectLater(
          dialerOf(['Other']),
          refusedWith('mesh.tailscale dialer-proxy [Exit] not found'),
        );
        expect(
          jsonEncode(recipePatchOf(inputs).last),
          contains('"dialer-proxy":"Exit"'),
        );
      },
    );

    composedTest(
      'off leaves no mesh section and no rule that needs one',
      () async {
        final config = await composed(const Tailscale());

        expect(config.containsKey('mesh'), isFalse);
        expect(config['rules'], ['MATCH,DIRECT']);
      },
    );

    composedTest(
      'missing credentials, custom control or no proxy keep the mesh off',
      () async {
        const valid = Tailscale(enable: true, authKey: 'tskey-auth-sample');
        for (final invalid in [
          valid.copyWith(authKey: ''),
          valid.copyWith(controlUrl: 'https://other.example'),
        ]) {
          final config = await composed(invalid);
          expect(config.containsKey('mesh'), isFalse);
          expect(config['rules'], ['MATCH,DIRECT']);
          expect(invalid.localSettings.enable, isFalse);
          expect(invalid.localSettings.authKey, isEmpty);
        }
        for (final name in [null, '', 'DIRECT', 'COMPATIBLE']) {
          final config = await composedWithPatch(
            {},
            tailscale: valid,
            overrides: ProfileOverrides(tailscaleDialerProxy: name),
          );
          expect(config.containsKey('mesh'), isFalse);
        }
      },
    );

    composedTest('on replaces the mesh section the profile brought', () async {
      final config = await composed(
        const Tailscale(
          authKey: 'tskey-auth-sample',
          enable: true,
          hostname: 'laptop',
          acceptRoutes: true,
        ),
      );

      expect(config['mesh'], {
        'tailscale': {
          'enable': true,
          'accept-routes': true,
          'ephemeral': false,
          'exit-node-allow-lan-access': false,
          'hostname': 'laptop',
          'control-url': tailscaleControl,
          'proxy-only': true,
          'dialer-proxy': 'node',
          'auth-key': 'tskey-auth-sample',
        },
      });
      expect(config['rules'], [
        'DOMAIN-SUFFIX,ts.net,TAILSCALE',
        'DOMAIN-SUFFIX,corp.example,TAILSCALE',
        'MATCH,DIRECT',
      ]);
    });
  });
}
