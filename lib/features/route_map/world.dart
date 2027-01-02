import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/services.dart';

import 'trace.dart';

class World {
  World._(this.land, this.regions, this.names);

  static World? _cached;
  static World? get cached => _cached;
  static final load = rootBundle
      .loadString('assets/data/world.json')
      .then((text) => _cached = parse(text));

  final Float32List land;
  final Map<String, GeoPoint> regions;
  final Map<String, String> names;

  static World parse(String text) {
    final data = jsonDecode(text) as Map;
    final regions = <String, GeoPoint>{};
    final names = <String, String>{};
    for (final entry in (data['regions'] as Map).entries) {
      final code = entry.key as String;
      final row = entry.value as List;
      regions[code] = (
        lon: (row[0] as num).toDouble(),
        lat: (row[1] as num).toDouble(),
      );
      for (final name in row.skip(2).whereType<String>()) {
        names[name.toLowerCase()] = code;
      }
    }
    names.addAll(const {
      '中国香港': 'HK',
      '中国台湾': 'TW',
      '中国澳门': 'MO',
      'tokyo': 'JP',
      'osaka': 'JP',
      'seoul': 'KR',
      'taipei': 'TW',
      'london': 'GB',
      'frankfurt': 'DE',
      'amsterdam': 'NL',
      'paris': 'FR',
      'new york': 'US',
      'los angeles': 'US',
      'seattle': 'US',
      'san jose': 'US',
      'sydney': 'AU',
      'mumbai': 'IN',
      'singapore': 'SG',
      'korea': 'KR',
      '东京': 'JP',
      '大阪': 'JP',
      '首尔': 'KR',
      '台北': 'TW',
      '新加坡': 'SG',
      '澳洲': 'AU',
      '伦敦': 'GB',
      '法兰克福': 'DE',
      '纽约': 'US',
      '洛杉矶': 'US',
      '西雅图': 'US',
      '大陆': 'CN',
    });
    final grid = data['land'] as List;
    final land = Float32List(grid.length);
    for (var i = 0; i < grid.length; i++) {
      land[i] = (grid[i] as num).toDouble() + .5;
    }
    return World._(land, regions, names);
  }

  static final _flag = RegExp(r'[\u{1F1E6}-\u{1F1FF}]{2}', unicode: true);
  static final _code = RegExp(r'(?:^|[^a-zA-Z])([a-zA-Z]{2})(?![a-zA-Z])');
  late final _name = RegExp(
    (names.keys.toList()..sort((a, b) => b.length.compareTo(a.length)))
        .map(
          (s) => s.startsWith(RegExp('[a-z]'))
              ? '\\b${RegExp.escape(s)}\\b'
              : RegExp.escape(s),
        )
        .join('|'),
  );

  static final _prefix = RegExp(
    r'^\[(?:hy2?|vless|ss|vmess|trojan|tuic|socks|anytls)\]\s*',
    caseSensitive: false,
  );

  Set<String> subscriptionRegions(
    Iterable<String> nodes,
    Map<String, List<String>> hints,
    Set<String> badges,
  ) {
    final result = badges.where(regions.containsKey).toSet();
    for (final node in nodes) {
      final name = node.replaceFirst(_prefix, '').trim();
      final tags = hints[node] ?? hints[name] ?? const <String>[];
      final hint = tags
          .map((s) => s.trim().toUpperCase())
          .where(regions.containsKey)
          .firstOrNull;
      final code = hint ?? regionOf(name);
      if (code != null) result.add(code);
    }
    return result;
  }

  String? regionOf(String name) {
    final flag = _flag.firstMatch(name)?[0];
    if (flag != null) {
      final code = String.fromCharCodes(
        flag.runes.map((c) => c - 0x1f1e6 + 65),
      );
      if (regions.containsKey(code)) return code;
    }
    final match = _name.firstMatch(name.toLowerCase());
    if (match != null) return names[match[0]];
    for (final m in _code.allMatches(name)) {
      final code = m[1]!.toUpperCase();
      if (code == 'UK') return 'GB';
      if (regions.containsKey(code)) return code;
    }
    return null;
  }
}
