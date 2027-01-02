import 'dart:io';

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

// Maps also shares www.google.com with Search. Only match dedicated hosts.
const _locationRules = [
  'DOMAIN,userlocation.googleapis.com,REJECT',
  'DOMAIN,locationhistory-pa.googleapis.com,REJECT',
  'DOMAIN,locationhistoryaggregates-pa.googleapis.com,REJECT',
  'DOMAIN,maps.google.com,REJECT',
  'DOMAIN,maps.google.cn,REJECT',
  'DOMAIN,googlemaps.com,REJECT',
  'DOMAIN,www.googlemaps.com,REJECT',
  'DOMAIN,maps.google.com.hk,REJECT',
  'DOMAIN,maps.google.com.tw,REJECT',
  'DOMAIN,maps.google.co.jp,REJECT',
  'DOMAIN,maps.google.co.uk,REJECT',
  'DOMAIN,maps.google.de,REJECT',
  'DOMAIN,maps.google.fr,REJECT',
  'DOMAIN,mt0.google.com,REJECT',
  'DOMAIN,mt1.google.com,REJECT',
  'DOMAIN,mt2.google.com,REJECT',
  'DOMAIN,mt3.google.com,REJECT',
  'DOMAIN,maps.googleapis.com,REJECT',
  'DOMAIN,maps-pa.googleapis.com,REJECT',
  'DOMAIN,maps.gstatic.com,REJECT',
  'DOMAIN,maps.app.goo.gl,REJECT',
  'DOMAIN,maps.googleapis.cn,REJECT',
  'DOMAIN,maps.gstatic.cn,REJECT',
  'DOMAIN,streetviewpixels-pa.googleapis.com,REJECT',
];
const _locationPatch = PatchEntry.prepend(['rules'], _locationRules);
const _networkProtectionPatch = PatchEntry.prepend(
  ['rules'],
  [
    ..._locationRules,
    r'DOMAIN-REGEX,(?i)(^|\.)(stun|turn)s?[0-9]*([.-]|$),REJECT',
    'DST-PORT,3478/5349/19302-19309,REJECT-DROP',
  ],
);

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

List<PatchEntry> profileNetworkPatch(ProfilePreview? source, {String? os}) {
  if (source == null) {
    return (os ?? Platform.operatingSystem) == 'android'
        ? const [_networkProtectionPatch]
        : const [_locationPatch];
  }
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
    _networkProtectionPatch,
  ];
}
