import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/providers/actions/panel_network.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const source = ProfilePreview(
    proxyGroups: [
      OutboundRef(name: 'GLOBAL', type: 'select'),
      OutboundRef(name: 'Auto', type: 'url-test'),
      OutboundRef(name: '主线路 #1', type: 'select'),
    ],
    matchRules: ['MATCH,Auto', 'MATCH,主线路 #1'],
  );
  Map dns(ProfilePreview preview) =>
      panelNetworkPatch(
            preview,
          ).singleWhere((p) => p.path.first == 'dns').value!
          as Map;
  List foreign(ProfilePreview preview) =>
      (dns(preview)['nameserver-policy'] as Map).values.single as List;

  test('bootstrap and domestic fallback use encrypted IP endpoints', () {
    final settings = dns(source);
    expect(settings['enable'], true);
    expect(settings['enhanced-mode'], 'fake-ip');
    expect(settings['nameserver'], [
      'https://dns.alidns.com/dns-query',
      'https://doh.pub/dns-query',
    ]);
    expect(settings['proxy-server-nameserver'], settings['nameserver']);
    expect(settings['fallback-lazy-query'], true);
    expect(settings['fallback'], [
      'https://223.5.5.5/dns-query',
      'https://223.6.6.6/dns-query',
    ]);
    expect(settings['default-nameserver'], settings['fallback']);
    expect(settings['direct-nameserver'], isNull);
    final provider = panelNetworkPatch(source).first;
    expect(
      (settings['nameserver-policy'] as Map).keys.single,
      'rule-set:${provider.path.last}',
    );
    expect((provider.value as Map)['payload'], [
      'NOT,((OR,((GEOSITE,cn),(DOMAIN-SUFFIX,cn),(GEOSITE,private))))',
    ]);
    expect(foreign(source), [
      'https://1.1.1.1/dns-query#${Uri.encodeComponent('主线路 #1')}',
      'https://8.8.8.8/dns-query#${Uri.encodeComponent('主线路 #1')}',
    ]);
  });

  test(
    'direct, invalid or absent exits cannot silently resolve abroad directly',
    () {
      expect(
        foreign(
          const ProfilePreview(
            proxies: [
              OutboundRef(name: 'plain', type: 'direct'),
              OutboundRef(name: 'node', type: 'vless'),
            ],
            matchRules: ['MATCH,DIRECT'],
          ),
        ),
        everyElement(endsWith('#node')),
      );
      expect(
        foreign(
          const ProfilePreview(
            proxyGroups: [OutboundRef(name: 'x&DIRECT', type: 'select')],
          ),
        ),
        ['rcode://refused'],
      );
      expect(foreign(const ProfilePreview()), ['rcode://refused']);
    },
  );

  test('STUN and TURN restrictions are prepended to subscription rules', () {
    final entry = panelNetworkPatch(source).last;
    expect(entry.path, ['rules']);
    expect(entry.op, PatchOp.prepend);
    expect(entry.value, contains('DST-PORT,3478/5349/19302-19309,REJECT-DROP'));
  });
}
