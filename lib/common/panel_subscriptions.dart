import 'dart:math' as math;

import 'package:fl_clash/common/xboard.dart';

class PanelSubscriptions {
  PanelSubscriptions(this.main, PanelData data, this.id, {this.endpoint}) {
    for (final row in panelRows(data['tokens'])) {
      final key = int.tryParse('${row['id']}');
      if (key == null || key <= 0 || row['status'] != 'active') continue;
      final expiry = panelNumber(row['expired_at']);
      final limit = panelNumber(row['transfer_limit']);
      if (expiry > 0 &&
              expiry * 1000 <= DateTime.now().millisecondsSinceEpoch ||
          limit > 0 && _used(row) >= limit) {
        continue;
      }
      try {
        panelSubscription('${row['subscribe_url']}', endpoint: endpoint);
        choices[key] = row;
      } on PanelFailure {
        continue;
      }
    }
  }

  final String? endpoint;
  final PanelData main;
  final int? id;
  final choices = <int, PanelData>{};
  PanelData? get token => choices[id];
  bool get unavailable => id != null && token == null;
  bool get shared =>
      token != null && panelNumber(token!['transfer_limit']) == 0;

  static num _used(PanelData row) => row['used'] == null
      ? panelNumber(row['u']) + panelNumber(row['d'])
      : panelNumber(row['used']);

  num get used => _used(token ?? main);
  num get remaining {
    final available = math.max(
      0,
      panelNumber(main['transfer_enable']) - _used(main),
    );
    if (token == null || shared) return available;
    return math.min(
      available,
      math.max(0, panelNumber(token!['transfer_limit']) - used),
    );
  }

  PanelData get subscription {
    if (id == null) return main;
    final row = token;
    if (row == null) return {...main, 'subscribe_url': null};
    final expiry = panelNumber(row['expired_at']);
    final parentExpiry = panelNumber(main['expired_at']);
    return {
      ...main,
      'subscribe_url': row['subscribe_url'],
      'u': panelNumber(row['u']),
      'd': panelNumber(row['d']),
      if (!shared) 'transfer_enable': row['transfer_limit'],
      if (expiry > 0 && (parentExpiry <= 0 || expiry < parentExpiry))
        'expired_at': expiry,
    };
  }
}
