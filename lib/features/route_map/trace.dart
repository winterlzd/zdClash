import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:fl_clash/common/request.dart';

import 'udp_trace.dart';

typedef GeoPoint = ({double lon, double lat});
typedef Hop = ({int ttl, String? ip, GeoPoint? point, String? place});

bool publicAddress(InternetAddress address) {
  final bytes = address.rawAddress;
  if (bytes.length == 16) {
    return bytes.first & 0xe0 == 0x20 &&
        !(bytes[0] == 0x20 &&
            bytes[1] == 1 &&
            bytes[2] == 0x0d &&
            bytes[3] == 0xb8);
  }
  final a = bytes[0];
  final b = bytes[1];
  final c = bytes[2];
  return a != 0 &&
      a != 10 &&
      a != 127 &&
      a < 224 &&
      !(a == 100 && b >= 64 && b <= 127) &&
      !(a == 169 && b == 254) &&
      !(a == 172 && b >= 16 && b <= 31) &&
      !(a == 192 && (b == 168 || b == 0 && (c == 0 || c == 2))) &&
      !(a == 198 && (b == 18 || b == 19 || b == 51 && c == 100)) &&
      !(a == 203 && b == 0 && c == 113);
}

Hop? parseTraceLine(String line) {
  final match = RegExp(r'^\s*(\d+)\s+(.+)$').firstMatch(line);
  if (match == null) return null;
  final ttl = int.tryParse(match[1]!);
  if (ttl == null || ttl < 1 || ttl > 30) return null;
  final ip = match[2]!
      .split(RegExp(r'\s+'))
      .map(InternetAddress.tryParse)
      .nonNulls
      .firstOrNull;
  if (ip == null && !line.contains('*')) return null;
  return (ttl: ttl, ip: ip?.address, point: null, place: null);
}

class RouteTrace {
  RouteTrace(this.protect);
  final Future<bool> Function(int) protect;

  final _cancel = CancelToken();
  Process? _process;

  void cancel() {
    _cancel.cancel();
    _process?.kill();
  }

  Future<Hop> locate(Hop hop) async {
    final ip = hop.ip;
    if (ip == null) return hop;
    final address = InternetAddress.tryParse(ip);
    if (address == null || !publicAddress(address)) return hop;
    const timeout = Duration(seconds: 4);
    try {
      final response = await request.dio
          .get<Map<String, dynamic>>(
            'https://api.ip.sb/geoip/${address.address}',
            cancelToken: _cancel,
            options: Options(receiveTimeout: timeout, followRedirects: false),
          )
          .timeout(timeout);
      final data = response.data;
      if (data == null ||
          InternetAddress.tryParse('${data['ip']}') != address) {
        return hop;
      }
      final lat = data['latitude'];
      final lon = data['longitude'];
      if (lat is! num ||
          lon is! num ||
          !lat.isFinite ||
          !lon.isFinite ||
          lat.abs() > 90 ||
          lon.abs() > 180 ||
          lat == 0 && lon == 0) {
        return hop;
      }
      return (
        ttl: hop.ttl,
        ip: ip,
        point: (lon: lon.toDouble(), lat: lat.toDouble()),
        place: [
          data['city'],
          data['country_code'],
        ].whereType<String>().join(' · '),
      );
    } on Exception {
      return hop;
    }
  }

  Stream<Hop> run(InternetAddress target) async* {
    if (!publicAddress(target)) {
      throw const SocketException('Invalid exit address');
    }
    if (Platform.isAndroid || Platform.isLinux) {
      for (var ttl = 1; ttl <= 30 && !_cancel.isCancelled; ttl++) {
        final sender = await udpHop(
          target,
          ttl,
          protect: Platform.isAndroid ? protect : null,
          cancelled: () => _cancel.isCancelled,
        );
        if (_cancel.isCancelled) return;
        yield (ttl: ttl, ip: sender?.address, point: null, place: null);
        if (sender == target) break;
      }
      return;
    }
    final windows = Platform.isWindows;
    final binary = windows
        ? '${Platform.environment['SystemRoot']}\\System32\\tracert.exe'
        : target.type == InternetAddressType.IPv6
        ? '/usr/sbin/traceroute6'
        : '/usr/sbin/traceroute';
    final process = _process = await Process.start(binary, [
      if (windows) ...[
        '-d',
        '-h',
        '30',
        '-w',
        '1000',
      ] else ...[
        '-n',
        '-q',
        '1',
        '-m',
        '30',
        '-w',
        '1',
      ],
      target.address,
    ]);
    unawaited(process.stderr.drain<void>());
    final deadline = Timer(const Duration(seconds: 100), process.kill);
    try {
      if (_cancel.isCancelled) return;
      await for (final line
          in process.stdout
              .transform(const Utf8Decoder(allowMalformed: true))
              .transform(const LineSplitter())) {
        if (_cancel.isCancelled) return;
        if (parseTraceLine(line) case final hop?) yield hop;
      }
      if (await process.exitCode != 0) {
        throw const SocketException('traceroute');
      }
    } finally {
      deadline.cancel();
      process.kill();
      _process = null;
    }
  }
}
