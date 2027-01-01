part of 'backup_action_test.dart';

void _tailnetBackupCases(
  ProviderContainer Function() buildContainer,
  BackupAction Function(ProviderContainer) actionOf,
  Map<String, Object?> Function(ProviderContainer) configMapOf,
  Future<String> Function(BackupAction) backupToKept,
) {
  test('the Tailscale auth key stays out of the archive', () async {
    final source = buildContainer();
    const secret = 'tskey-auth-test';
    source.read(tailscaleSettingProvider.notifier).value = const Tailscale(
      enable: true,
      authKey: secret,
    );
    final file = File(await backupToKept(actionOf(source)));
    final archive = ZipDecoder().decodeBytes(await file.readAsBytes());
    final config = archive.findFile(configJsonName)!;
    expect(utf8.decode(config.content), isNot(contains(secret)));
  });

  test('a restore cannot enroll another device or switch services', () async {
    final source = buildContainer();
    source.read(tailscaleSettingProvider.notifier).value = defaultTailscale
        .copyWith(enable: true, exitNode: '100.64.0.1');
    for (final local in [
      defaultTailscale,
      const Tailscale(enable: true, authKey: 'tskey-auth-local'),
    ]) {
      final target = buildContainer();
      target.read(tailscaleSettingProvider.notifier).value = local;
      await actionOf(target).applyRestore(
        MigrationData(configMap: configMapOf(source)),
        RestoreOption.all,
      );
      expect(target.read(tailscaleSettingProvider), local);
    }
  });

  test('keeps this device\'s Tailscale inbound ports', () async {
    const theirs = TailscaleInbound(tcp: [22], udp: [53]);
    const own = TailscaleInbound(tcp: [8080]);
    final source = buildContainer();
    source.read(tailscaleSettingProvider.notifier).value = const Tailscale(
      enable: true,
      inbound: theirs,
    );
    final configMap = configMapOf(source);

    for (final (kept, key) in [
      (own, 'tskey-auth-example'),
      (const TailscaleInbound(), ''),
    ]) {
      final target = buildContainer();
      target.read(tailscaleSettingProvider.notifier).value = Tailscale(
        inbound: kept,
        authKey: key,
      );

      await actionOf(
        target,
      ).applyRestore(MigrationData(configMap: configMap), RestoreOption.all);

      expect(target.read(tailscaleSettingProvider).enable, key.isNotEmpty);
      expect(target.read(tailscaleSettingProvider).authKey, key);
      expect(target.read(tailscaleSettingProvider).inbound, kept);
    }
  });
}
