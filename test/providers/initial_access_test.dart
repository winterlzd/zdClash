import 'dart:async';
import 'dart:convert';

import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _Apps extends SystemAction {
  bool granted = true;
  int loads = 0;
  int requests = 0;
  Completer<List<String>>? scan;

  @override
  Future<bool> isInstalledAppsPermissionGranted() async => granted;

  @override
  Future<bool> requestInstalledAppsPermission() async {
    requests++;
    return granted;
  }

  @override
  Future<List<Package>> getPackages() async {
    loads++;
    return [
      for (final name in ['system', 'domestic', 'other', 'offline'])
        Package(
          packageName: name,
          label: name,
          system: name == 'system',
          internet: name != 'offline',
          lastUpdateTime: 0,
        ),
    ];
  }

  @override
  Future<List<String>> getChinaPackageNames() async =>
      scan?.future ?? ['system', 'domestic', 'offline'];
}

void main() {
  late ProviderContainer container;
  late _Apps apps;
  VpnProps saved() => container.read(vpnSettingProvider);

  setUp(() {
    container = ProviderContainer(
      overrides: [
        systemActionProvider.overrideWith(_Apps.new),
        vpnSettingProvider.overrideWithBuild((_, _) => initialAndroidVpn),
      ],
    );
    addTearDown(container.dispose);
    container.listen(vpnSettingProvider, (_, _) {});
    apps = container.read(systemActionProvider.notifier) as _Apps;
  });

  test('first run uses green, standard glass and proxy group tabs', () {
    final config = Config.realFromJson(null);
    expect(config.themeProps.liquidGlass, LiquidGlassMode.standard);
    expect(config.themeProps.primaryColor, 0xFF34C759);
    expect(config.proxiesStyleProps.type, ProxiesType.tab);
  });

  test('Android uses tunnel DNS without advertising an HTTP proxy', () {
    expect(saved().enable, isTrue);
    expect(saved().allowBypass, isFalse);
    expect(saved().systemProxy, isFalse);
    expect(saved().dnsHijacking, isTrue);
  });

  test('VPN bypass requires an explicit saved setting', () {
    expect(Config.fromJson({}).vpnProps.allowBypass, isFalse);
    expect(VpnProps.fromJson({}).allowBypass, isFalse);
    expect(VpnProps.fromJson({'allowBypass': true}).allowBypass, isTrue);
  });

  test(
    'smart selection uses the visible internet apps once after permission',
    () async {
      apps.granted = false;
      await apps.initializeAccessControl();
      await apps.initializeAccessControl();
      expect(apps.requests, 1);
      expect(saved().smartSelectionPending, isTrue);
      expect(apps.loads, 0);
      apps.granted = true;
      await Future.wait([
        apps.initializeAccessControl(),
        apps.initializeAccessControl(),
      ]);
      final access = saved().accessControlProps;
      expect(access.enable, isTrue);
      expect(access.mode, AccessControlMode.rejectSelected);
      expect(access.rejectList, ['system', 'domestic']);
      expect(access.acceptList, ['other']);
      expect(
        VpnProps.fromJson(
          jsonDecode(jsonEncode(saved())),
        ).smartSelectionPending,
        isFalse,
      );
      container.read(vpnSettingProvider.notifier).value = saved().copyWith(
        accessControlProps: const AccessControlProps(),
      );
      await apps.initializeAccessControl();
      expect(apps.loads, 1);
      expect(saved().accessControlProps.enable, isFalse);
    },
  );

  test(
    'declining the explanation does not read apps or ask on restart',
    () async {
      await apps.initializeAccessControl(confirm: () async => false);
      final restored = VpnProps.fromJson(jsonDecode(jsonEncode(saved())));
      expect(restored.accessControlProps.enable, isFalse);
      expect(restored.smartSelectionPending, isFalse);
      container.read(vpnSettingProvider.notifier).value = restored;
      await apps.initializeAccessControl(
        confirm: () async => fail('asked twice'),
      );
      expect(apps.loads, 0);
      expect(apps.requests, 0);
    },
  );

  test('a manual edit wins over a pending scan', () async {
    final scan = apps.scan = Completer<List<String>>();
    final task = apps.initializeAccessControl();
    await Future<void>.delayed(Duration.zero);
    container.read(vpnSettingProvider.notifier).value = const VpnProps();
    scan.complete(['domestic']);
    await task;
    expect(saved(), const VpnProps());
  });
}
