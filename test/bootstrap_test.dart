import 'dart:convert';

import 'package:fl_clash/bootstrap.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const saved = Config(
    themeProps: defaultThemeProps,
    networkProps: NetworkProps(systemProxy: false, pacMode: true),
    patchClashConfig: PatchClashConfig(tun: Tun(enable: true), allowLan: true),
    vpnProps: VpnProps(systemProxy: false),
  );

  test(
    'desktop startup restores both switches without other network overrides',
    () {
      final config = panelStartupConfig(
        Config.fromJson(jsonDecode(jsonEncode(saved))),
        profileId: 42,
        isDesktop: true,
      );
      expect(config.networkProps.systemProxy, isFalse);
      expect(config.patchClashConfig.tun.enable, isTrue);
      expect(config.networkProps.pacMode, isFalse);
      expect(config.patchClashConfig.allowLan, isFalse);
    },
  );

  test('Android keeps its VPN options separate from desktop switches', () {
    final config = panelStartupConfig(saved, profileId: 42, isDesktop: false);
    expect(config.networkProps.systemProxy, defaultNetworkProps.systemProxy);
    expect(config.patchClashConfig.tun, defaultTun);
    expect(config.vpnProps, saved.vpnProps);
  });
}
