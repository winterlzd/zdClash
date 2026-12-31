import 'package:dio/dio.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/update_notifications.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Feed implements HttpClientAdapter {
  String? tag = 'v0.9.12';
  final urls = <Uri>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    urls.add(options.uri);
    if (tag == null) {
      throw DioException.connectionError(
        requestOptions: options,
        reason: 'offline',
      );
    }
    return ResponseBody.fromString(
      '{"tag_name":"$tag"}',
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'background checks coalesce and retain the last stable release offline',
    () async {
      globalState.packageInfo = PackageInfo(
        appName: 'zdClash',
        packageName: 'example',
        version: '0.9.11',
        buildNumber: '1',
      );
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final previous = request.dio.httpClientAdapter;
      addTearDown(() => request.dio.httpClientAdapter = previous);
      final feed = _Feed();
      request.dio.httpClientAdapter = feed;
      final panel = container.read(panelReleaseProvider.notifier);
      await Future.wait([panel.check(), panel.check()]);
      expect(
        feed.urls.single.toString(),
        'https://api.github.com/repos/winterlzd/zdClash/releases/latest',
      );
      for (final tag in [null, 'v0.9.13-pre.1', 'bad']) {
        feed.tag = tag;
        await panel.check();
        expect(container.read(panelReleaseProvider), (
          tag: 'v0.9.12',
          checking: false,
          failed: true,
        ));
      }
      expect(container.read(appUpdateStateProvider), isA<UpdateIdle>());
    },
  );

  test(
    'only manual refresh asks for permission and each release is shown once',
    () async {
      SharedPreferences.setMockInitialValues({});
      AndroidFlutterLocalNotificationsPlugin.registerWith();
      const channel = MethodChannel(
        'dexterous.com/flutter/local_notifications',
      );
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      addTearDown(() {
        messenger.setMockMethodCallHandler(channel, null);
        channel.setMethodCallHandler(null);
        SharedPreferences.setMockInitialValues({});
      });
      var requests = 0;
      final titles = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'requestNotificationsPermission') requests++;
        if (call.method == 'areNotificationsEnabled') return requests > 0;
        if (call.method == 'show') {
          titles.add(call.arguments['title'] as String);
        }
        return true;
      });
      final notifications = UpdateNotifications();
      await notifications.announce('v0.9.12');
      expect(requests, 0);
      expect(titles, isEmpty);
      await Future.wait([
        notifications.requestOnce(),
        notifications.requestOnce(),
      ]);
      await notifications.announce('v0.9.12');
      final restored = UpdateNotifications();
      await restored.requestOnce();
      await restored.announce('v0.9.12');
      await restored.announce('v0.9.13');
      expect(requests, 1);
      expect(titles, ['zdClash v0.9.12', 'zdClash v0.9.13']);
    },
  );
}
