import 'package:fl_clash/common/xboard.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

abstract final class PanelStorage {
  static const _vault = FlutterSecureStorage(
    mOptions: MacOsOptions(usesDataProtectionKeychain: false),
  );
  static const _key = 'zd.panel.session';
  static const _hostKey = 'zd.panel.host';

  static Future<PanelSession?> session() async =>
      PanelSession.decode(await _vault.read(key: _key), endpoint: await host());
  static Future<void> save(PanelSession session) =>
      _vault.write(key: _key, value: session.encode());
  static Future<void> clear() => _vault.delete(key: _key);
  static Future<String?> host() => _vault.read(key: _hostKey);
  static Future<void> saveHost(String host) =>
      _vault.write(key: _hostKey, value: host);
}
