import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/panel_storage.dart';
import 'package:fl_clash/common/xboard.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

const _origin = 'https://net.zhendong.gay';

int panelProfileId(String email, {String? host}) {
  final origin = host == null || panelHosts.contains(host)
      ? _origin
      : 'https://$host';
  final digest = sha256.convert(utf8.encode('$origin/$email'));
  return int.parse(digest.toString().substring(0, 15), radix: 16);
}

bool isPanelProfile(Profile p) =>
    p.type == ProfileType.url &&
    p.url.isEmpty &&
    !p.autoUpdate &&
    !p.trustInbounds &&
    p.scriptId == null &&
    p.label == 'Zhendong';

List<Profile> panelProfiles(List<Profile> rows) =>
    rows.where(isPanelProfile).toList();

Future<int?> cachedPanelProfileId(List<Profile> rows, int? selected) async {
  if (rows.length != 1) return null;
  final profile = rows.single;
  if (!isPanelProfile(profile) || profile.id != selected) return null;
  final info = profile.subscriptionInfo;
  if (info == null ||
      info.expire > 0 &&
          info.expire * 1000 <= DateTime.now().millisecondsSinceEpoch) {
    return null;
  }
  try {
    if (await (await profile.file).length() == 0) return null;
  } on FileSystemException {
    return null;
  }
  try {
    return await PanelStorage.session() == null ? null : profile.id;
  } catch (_) {
    return null;
  }
}

class PanelProfileStore extends Profiles {
  @override
  List<Profile> visible(List<Profile> rows) => panelProfiles(rows);
}

class PanelProfile {
  PanelProfile(this.container);
  final ProviderContainer container;
  Future<void> _pending = Future.value();
  bool _retryApply = false;

  Future<void> _queue(Future<void> Function() run) {
    final result = _pending.then((_) => run());
    _pending = result.catchError((Object _) {});
    return result;
  }

  Future<void> clear() => _queue(_clear);

  Future<void> _clear() async {
    final setup = container.read(setupActionProvider.notifier);
    _retryApply = false;
    container.read(managedSessionProvider.notifier).clear();
    final settings = container.read(tailscaleSettingProvider);
    if (settings.managed && settings.enable) {
      container.read(tailscaleSettingProvider.notifier).value = settings
          .copyWith(enable: false, exitNode: '');
    }
    container.read(currentProfileIdProvider.notifier).value = null;
    try {
      await setup.setRunning(false);
    } finally {
      await Future.wait([
        if (system.isAndroid)
          preferences.saveShareState(container.read(sharedStateProvider)),
        for (final p in panelProfiles(container.read(profilesProvider)))
          container.read(profilesActionProvider.notifier).deleteProfile(p.id),
      ]);
    }
  }

  Future<void> synchronize(Xboard api, String email, PanelData sub) async {
    final session = api.session;
    if (session == null) throw const PanelExpired();
    final id = panelProfileId(email, host: session.host);
    if (container.read(profilesProvider).any((p) => p.id != id)) {
      await clear();
      if (api.session != session) return;
    }
    final url = sub['subscribe_url'];
    final expiry = panelNumber(sub['expired_at']);
    if (url == null ||
        url == '' ||
        sub['plan'] == null ||
        (expiry > 0 &&
            expiry * 1000 <= DateTime.now().millisecondsSinceEpoch)) {
      if (container.read(profilesProvider).isNotEmpty) await clear();
      return;
    }
    final uri = panelSubscription(url as String, endpoint: session.host);
    final bytes = await api.download(uri);
    await _queue(() async {
      if (api.session != session) return;
      final profile = Profile(
        id: id,
        // Retain the Core's subscription restrictions without persisting the token URL.
        type: ProfileType.url,
        label: 'Zhendong',
        autoUpdate: false,
        autoUpdateDuration: defaultUpdateDuration,
        subscriptionInfo: SubscriptionInfo(
          upload: panelNumber(sub['u']).toInt(),
          download: panelNumber(sub['d']).toInt(),
          total: panelNumber(sub['transfer_enable']).toInt(),
          expire: expiry.toInt(),
        ),
      );
      final wasSelected = container.read(currentProfileIdProvider) == id;
      final file = await profile.file;
      final previous = wasSelected && await file.exists()
          ? await file.readAsBytes()
          : null;
      if (wasSelected && !_retryApply && listEquals(previous, bytes)) {
        if (api.session != session) return;
        container
            .read(profilesProvider.notifier)
            .updateProfile(
              id,
              (p) => p.copyWith(subscriptionInfo: profile.subscriptionInfo),
            );
        return;
      }
      final core = container.read(coreHandlerProvider);
      final saved = await profile.saveFile(
        bytes,
        validate: (path, _) => core.validateConfig(path),
        onWrite: () {
          if (api.session != session) throw const PanelExpired();
        },
      );
      final latest = container.read(profilesProvider).getProfile(id);
      if (api.session != session) {
        await (await profile.file).safeDelete();
        return;
      }
      container
          .read(profilesActionProvider.notifier)
          .putProfile(
            saved.copyWith(
              overrides: latest?.overrides ?? saved.overrides,
              currentGroupName: latest?.currentGroupName,
              selectedMap: latest?.selectedMap ?? const {},
              unfoldSet: latest?.unfoldSet ?? const {},
            ),
          );
      if (wasSelected) {
        await _apply(
          latest,
          previous,
          bytes,
          () =>
              api.session == session &&
              container.read(currentProfileIdProvider) == id,
        );
      }
    });
  }

  Future<void> _apply(
    Profile? latest,
    List<int>? previous,
    List<int> candidate,
    bool Function() current,
  ) async {
    _retryApply = true;
    final setup = container.read(setupActionProvider.notifier);
    try {
      if (!await setup.applyProfile(force: true)) {
        throw const PanelFailure();
      }
      _retryApply = false;
    } catch (_) {
      if (latest == null ||
          previous == null ||
          previous.isEmpty ||
          !current()) {
        rethrow;
      }
      final file = await latest.file;
      if (!listEquals(await file.readAsBytes(), candidate) || !current()) {
        rethrow;
      }
      await file.safeWriteAsBytes(previous);
      if (!current()) rethrow;
      container
          .read(profilesProvider.notifier)
          .updateProfile(
            latest.id,
            (p) => p.copyWith(
              subscriptionInfo: latest.subscriptionInfo,
              lastUpdateDate: latest.lastUpdateDate,
            ),
          );
      // A failed setup may have replaced the running profile with an empty one.
      _retryApply = !await setup.applyProfile(force: true, silence: true);
      rethrow;
    }
  }
}
