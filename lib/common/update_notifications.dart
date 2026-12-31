import 'dart:async';

import 'package:fl_clash/common/app_localizations.dart';
import 'package:fl_clash/common/constant.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';

class UpdateNotifications {
  final _plugin = FlutterLocalNotificationsPlugin();
  Future<void>? _initializing;
  Future<void>? _permission;
  Future<void> _pending = Future.value();

  Future<void> _initialize() async {
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('ic_service'),
        macOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
        linux: LinuxInitializationSettings(defaultActionName: appName),
        windows: WindowsInitializationSettings(
          appName: appName,
          appUserModelId: 'gay.zhendong.zdclash',
          guid: '1e93ec71-6d35-42cf-8373-851bca8db668',
        ),
      ),
    );
  }

  AndroidFlutterLocalNotificationsPlugin? get _android => _plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();
  MacOSFlutterLocalNotificationsPlugin? get _mac => _plugin
      .resolvePlatformSpecificImplementation<
        MacOSFlutterLocalNotificationsPlugin
      >();

  Future<void> requestOnce() => _permission ??= _ask();

  Future<void> _ask() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool('updatePermissionAsked') == true) return;
      await (_initializing ??= _initialize());
      await _android?.requestNotificationsPermission();
      await _mac?.requestPermissions(alert: true, sound: true, badge: false);
      await prefs.setBool('updatePermissionAsked', true);
    } catch (_) {
      _initializing = null;
    }
  }

  Future<void> announce(String tag) => _pending = _pending.then((_) async {
    try {
      await _permission;
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getString('notifiedRelease') == tag) return;
      await (_initializing ??= _initialize());
      if (await _android?.areNotificationsEnabled() == false) return;
      if (_mac case final mac?) {
        if ((await mac.checkPermissions())?.isEnabled != true) return;
      }
      final l = currentAppLocalizations;
      await _plugin.show(
        id: 9120,
        title: '$appName $tag',
        body: '${l.discoverNewVersion} · ${l.about} → ${l.download}',
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails('zdclash_updates', l.checkUpdate),
          macOS: const DarwinNotificationDetails(),
          linux: const LinuxNotificationDetails(),
          windows: const WindowsNotificationDetails(),
        ),
      );
      await prefs.setString('notifiedRelease', tag);
    } catch (_) {
      _initializing = null;
    }
  });
}
