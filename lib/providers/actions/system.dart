part of '../action.dart';

@Riverpod(keepAlive: true)
class SystemAction extends _$SystemAction {
  CoreController get _core => ref.read(coreHandlerProvider);

  SystemExitCoordinator? _exitCoordinator;

  @override
  void build() {}

  Future<bool> protectTraceSocket(int fd) async =>
      await app?.methodChannel.invokeMethod<bool>('protectTraceSocket', fd) ==
      true;

  Future<List<Package>> getPackages() async {
    final packages = await app?.getPackages() ?? [];
    if (!listEquals(packages, ref.read(packagesProvider))) {
      ref.read(packagesProvider.notifier).value = packages;
    }
    return ref.read(packagesProvider);
  }

  Future<List<String>> getChinaPackageNames() async {
    return await app?.getChinaPackageNames() ?? [];
  }

  Future<void>? _initialSelection;

  Future<void> initializeAccessControl({Future<bool> Function()? confirm}) =>
      _initialSelection ??= _selectInstalledApps(
        confirm,
      ).whenComplete(() => _initialSelection = null);

  Future<void> _selectInstalledApps(Future<bool> Function()? confirm) async {
    final initial = ref.read(vpnSettingProvider);
    if (!initial.smartSelectionPending ||
        !initial.accessControlProps.enable ||
        initial.accessControlProps.hasPackages) {
      return;
    }
    try {
      if (!initial.installedAppsRequested) {
        final approved = confirm == null || await confirm();
        if (!ref.mounted) return;
        final current = ref.read(vpnSettingProvider);
        if (!current.smartSelectionPending ||
            current.accessControlProps != initial.accessControlProps) {
          return;
        }
        ref.read(vpnSettingProvider.notifier).value = current.copyWith(
          installedAppsRequested: true,
          smartSelectionPending: approved,
          accessControlProps: current.accessControlProps.copyWith(
            enable: approved,
          ),
        );
        if (!approved) return;
      }
      if (!await isInstalledAppsPermissionGranted()) {
        if (!ref.mounted ||
            initial.installedAppsRequested ||
            !await requestInstalledAppsPermission()) {
          return;
        }
      }
      if (!ref.mounted) return;
      final packages = await getPackages();
      if (packages.isEmpty || !ref.mounted) return;
      final domestic = await getChinaPackageNames();
      if (!ref.mounted) return;
      final current = ref.read(vpnSettingProvider);
      if (!current.smartSelectionPending ||
          current.accessControlProps != initial.accessControlProps) {
        return;
      }
      final selection = current.accessControlProps.intelligentSelection(
        packages,
        domestic,
      );
      ref.read(vpnSettingProvider.notifier).value = current.copyWith(
        accessControlProps: selection,
        smartSelectionPending: false,
      );
    } catch (error) {
      commonPrint.log(
        'App selection failed: ${error.runtimeType}',
        logLevel: LogLevel.warning,
      );
    }
  }

  Future<bool> isInstalledAppsPermissionGranted() async {
    return await app?.isInstalledAppsPermissionGranted() ?? true;
  }

  Future<bool> requestInstalledAppsPermission() async {
    return await app?.requestInstalledAppsPermission() ?? false;
  }

  Future<bool> requestLocalNetworkPermission() async {
    return await app?.requestLocalNetworkPermission() ?? true;
  }

  Future<bool?> openAppSettings() async {
    return app?.openAppSettings();
  }

  Future<bool?> openCertificateSettings({bool userCredentials = false}) async {
    return app?.openCertificateSettings(userCredentials: userCredentials);
  }

  Future<void> handleExit([bool needSave = true]) {
    ref.read(runClockProvider.notifier).endFeedForExit();
    final coordinator = _exitCoordinator ??= SystemExitCoordinator(
      watchdogDuration: exitWatchdogDuration,
      // sing-box's FatalStopTimeout, which bounds its whole close, the system
      // proxy reset included.
      restoreDeadline: const Duration(seconds: 10),
      restoreSystemProxy: restoreSystemProxy,
      closeWindow: closeWindow,
      closeCore: closeCore,
      exitApplication: exitApplication,
    );
    return coordinator.exit(cleanup: () => cleanupExitResources(needSave));
  }

  @protected
  Duration get exitWatchdogDuration => const Duration(seconds: 3);

  @protected
  Future<void> cleanupExitResources(bool needSave) async {
    final saveOperation = needSave ? _savePreferencesSafely() : null;
    final tray = trayPort;
    if (tray != null) {
      await tray.shutdown().onError<Object>((error, stackTrace) {
        commonPrint.log(
          'Tray shutdown failed: ${compactError(error)}',
          logLevel: LogLevel.error,
        );
      });
    }
    await Future.wait([?saveOperation, bootGuard.markClosed()]);
  }

  @protected
  Future<void> restoreSystemProxy() async {
    await systemProxyQueue?.close();
  }

  Future<void> _savePreferencesSafely() async {
    try {
      await savePreferences();
    } catch (error) {
      commonPrint.log(
        'Preferences save failed: ${compactError(error)}',
        logLevel: LogLevel.error,
      );
    }
  }

  @protected
  Future<void> savePreferences() async {
    final port = windowPort;
    if (port != null) {
      try {
        final current = ref.read(windowSettingProvider);
        final geometry = await port.captureNormalGeometry(current);
        if (geometry != null) {
          ref.read(windowSettingProvider.notifier).value = geometry;
        }
      } catch (error) {
        commonPrint.log(
          'Window geometry capture failed: ${compactError(error)}',
          logLevel: LogLevel.warning,
        );
      }
    }
    await preferences.saveConfig(ref.read(configProvider));
  }

  @protected
  Future<void> closeWindow() async {
    await windowPort?.close();
  }

  @protected
  Future<void> closeCore() async {
    await ref.read(usageActionProvider.notifier).collectLast();
    await _core.close();
    commonPrint.log('exit');
  }

  @protected
  Future<void> exitApplication() async {
    await system.exit();
    windowPort?.forceExit();
  }

  Future<void> handleClose([bool exit = true]) async {
    if (ref.read(appSettingProvider).minimizeOnExit || !exit) {
      if (system.isDesktop) {
        await _savePreferencesSafely();
      }
      await app?.moveTaskToBack();
      await windowPort?.hide();
    } else {
      await handleExit();
    }
  }

  Future<void> updateVisible() async {
    await windowPort?.toggle();
  }

  void updateTun() {
    ref
        .read(setupActionProvider.notifier)
        .setTun(!ref.read(patchClashConfigProvider).tun.enable);
  }

  void updateSystemProxy() {
    ref
        .read(networkSettingProvider.notifier)
        .update((state) => state.copyWith(systemProxy: !state.systemProxy));
  }

  Future<void> copyProxyEnv() async {
    final port = ref.read(
      patchClashConfigProvider.select((state) => state.mixedPort),
    );
    await Clipboard.setData(
      ClipboardData(text: proxyEnvCommand(port, isWindows: system.isWindows)),
    );
  }

  void updateAutoLaunch() {
    ref
        .read(appSettingProvider.notifier)
        .update((state) => state.copyWith(autoLaunch: !state.autoLaunch));
  }

  /// Logs a tray the platform refuses rather than throwing, as the first
  /// show at startup has no caller to report to.
  Future<void> updateTray() async {
    try {
      await trayPort?.update(
        trayState: ref.read(trayStateProvider),
        traffic: ref.read(
          trafficsProvider.select(
            (state) => state.list.safeLast(const Traffic()),
          ),
        ),
        read: globalState.container.read,
      );
    } catch (error) {
      commonPrint.log(
        'Tray operation failed: ${compactError(error)}',
        logLevel: LogLevel.error,
      );
    }
  }

  Future<void> updateLocalIp() async {
    await Future.delayed(commonDuration);
    ref.read(localIpProvider.notifier).value = await getLocalIpAddress();
  }
}
