import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/models/custom_proxy_names.dart';

const _bootstrap = [
  'https://223.5.5.5/dns-query',
  'https://223.6.6.6/dns-query',
];
const _domestic = [
  'https://dns.alidns.com/dns-query',
  'https://doh.pub/dns-query',
];
const _foreign = 'zdClash-foreign-dns';

String? _dnsExit(ProfilePreview source) {
  const localTypes = {'direct', 'reject', 'pass', 'dns'};
  final target = lastMatchTarget(source.matchRules);
  String? first;
  for (final outbound in source.proxyGroups.followedBy(source.proxies)) {
    final name = outbound.name;
    if (name.isEmpty ||
        reservedCustomProxyNames.contains(name) ||
        localTypes.contains(outbound.type.toLowerCase()) ||
        name.contains('&') ||
        name.contains('=') ||
        name == 'RULES') {
      continue;
    }
    if (target == name) return name;
    first ??= name;
  }
  return first;
}

List<PatchEntry> panelNetworkPatch(ProfilePreview source) {
  final exit = _dnsExit(source);
  // Only the main resolver has lazy fallback. Policy matches bypass it.
  return [
    const PatchEntry.replace(
      ['rule-providers', _foreign],
      {
        'type': 'inline',
        'behavior': 'classical',
        'payload': [
          'NOT,((OR,((GEOSITE,cn),(DOMAIN-SUFFIX,cn),(GEOSITE,private))))',
        ],
      },
    ),
    PatchEntry.replace(
      ['dns'],
      {
        'enable': true,
        'enhanced-mode': 'fake-ip',
        'fake-ip-range': '198.18.0.1/16',
        'fake-ip-filter': [
          '+.lan',
          '+.local',
          'localhost',
          '*.msftncsi.com',
          '*.msftconnecttest.com',
        ],
        'default-nameserver': _bootstrap,
        'proxy-server-nameserver': _domestic,
        'nameserver': _domestic,
        'fallback': _bootstrap,
        'fallback-lazy-query': true,
        'fallback-filter': {'geoip': false},
        'nameserver-policy': {
          'rule-set:$_foreign': exit == null
              ? ['rcode://refused']
              : [
                  for (final ip in ['1.1.1.1', '8.8.8.8'])
                    'https://$ip/dns-query#${Uri.encodeComponent(exit)}',
                ],
        },
      },
    ),
    const PatchEntry.prepend(
      ['rules'],
      [
        r'DOMAIN-REGEX,(?i)(^|\.)(stun|turn)s?[0-9]*([.-]|$),REJECT',
        'DST-PORT,3478/5349/19302-19309,REJECT-DROP',
      ],
    ),
  ];
}
