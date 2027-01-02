import 'dart:io';

import 'package:fl_clash/core/service_probe.dart';
import 'package:fl_clash/features/route_map/dot_map.dart';
import 'package:fl_clash/features/route_map/route_map_card.dart';
import 'package:fl_clash/features/route_map/session.dart';
import 'package:fl_clash/features/route_map/trace.dart';
import 'package:fl_clash/features/route_map/udp_trace.dart';
import 'package:fl_clash/features/route_map/world.dart';
import 'package:fl_clash/models/models.dart' show IpInfo;
import 'package:fl_clash/providers/outbound_ip.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/providers/routed_probe.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_app.dart';

class _Ips extends OutboundIpProbe {
  final watched = <String>{};

  @override
  RoutedProbeState<String, IpInfo> build() => const RoutedProbeState({
    directOutbound: ProbeEntry(
      phase: ProbePhase.fresh,
      value: IpInfo(ip: '1.1.1.1', countryCode: 'AU'),
    ),
    routedOutbound: ProbeEntry(
      phase: ProbePhase.fresh,
      value: IpInfo(ip: '8.8.8.8', countryCode: 'US'),
    ),
  });

  @override
  void watch(String target) => watched.add(target);

  @override
  void unwatch(String target) => watched.remove(target);
}

class _Trace extends Fake implements RouteTrace {
  final targets = <String>[];
  bool cancelled = false;
  @override
  void cancel() => cancelled = true;
  @override
  Future<Hop> locate(Hop hop) async => hop;
  @override
  Stream<Hop> run(InternetAddress target) async* {
    targets.add(target.address);
    yield (ttl: 1, ip: null, point: null, place: null);
    await Future<void>.delayed(const Duration(seconds: 1));
    yield (ttl: 2, ip: target.address, point: null, place: null);
  }
}

void main() {
  final world = World.parse(File('assets/data/world.json').readAsStringSync());

  testWidgets('a node pick replaces the route even if the exit IP is shared', (
    tester,
  ) async {
    final ips = _Ips();
    final container = ProviderContainer(
      overrides: [
        currentProfileIdProvider.overrideWithBuild((_, _) => 1),
        isStartProvider.overrideWithValue(true),
        servicePausedProvider.overrideWithValue(false),
        outboundIpProbeProvider.overrideWith(() => ips),
        routeTrackerProvider.overrideWithBuild((_, _) => const RouteState()),
      ],
    );
    final watch = container.listen(routeSessionProvider, (_, _) {});
    final first = watch.read();
    expect(ips.watched, {directOutbound, routedOutbound});
    expect(first.ready, isTrue);
    container.read(routeTrackerProvider.notifier).markPicked();
    await tester.pump();
    expect(watch.read(), isNot(same(first)));
    watch.close();
    await tester.pump(const Duration(milliseconds: 10));
    container.dispose();
    expect(ips.watched, isEmpty);
  });

  testWidgets('automatically traces settled exits and cancels stale picks', (
    tester,
  ) async {
    final traces = <_Trace>[];
    RouteSession connect(String ip) => RouteSession(
      origin: const IpInfo(ip: '1.1.1.1', countryCode: 'AU'),
      exit: IpInfo(ip: ip, countryCode: 'US'),
      loading: false,
      retry: null,
      create: () {
        final job = _Trace();
        traces.add(job);
        return job;
      },
    );
    final direct = connect('1.1.1.1');
    await tester.pump(const Duration(seconds: 1));
    expect(traces, isEmpty);
    direct.dispose();
    final first = connect('8.8.8.8');
    await tester.pump(const Duration(milliseconds: 500));
    expect(traces.single.targets, ['8.8.8.8']);
    first.dispose();
    expect(traces.single.cancelled, isTrue);
    final rapid = connect('9.9.9.9');
    await tester.pump(const Duration(milliseconds: 100));
    rapid.dispose();
    final latest = connect('8.8.4.4');
    await tester.pump(const Duration(seconds: 2));
    expect(traces, hasLength(2));
    expect(first.hops, hasLength(1));
    expect(latest.hops.last.ip, '8.8.4.4');
    expect(latest.trace, isNull);
    latest.dispose();
  });

  test('maps flags, region codes and translated subscription names', () {
    expect(world.regionOf('🇸🇬 Edge'), 'SG');
    expect(world.regionOf('Tokyo 3'), 'JP');
    expect(world.regionOf('US-02'), 'US');
    expect(world.regionOf('香港 01'), 'HK');
    expect(world.regionOf('巴西'), 'BR');
    expect(world.regionOf('🇳🇿 Auckland'), 'NZ');
    expect(world.regionOf('unmapped'), isNull);
    expect(world.land.length, greaterThan(3000));
  });

  test('only includes selected nodes, and prefers their region metadata', () {
    final regions = world.subscriptionRegions(
      ['[SS] Alpha', '[SS] Beta', '中国香港 01', 'Edge'],
      {
        'Alpha': ['RO'],
        'Other': ['UA'],
        'Edge': ['IE'],
      },
      {'US', 'HK', 'UNKNOWN'},
    );
    expect(regions, {'RO', 'HK', 'IE', 'US'});
  });

  test('parses numbered traceroute replies, including timeouts', () {
    expect(
      parseTraceLine(' 1    <1 ms    2 ms    1 ms  192.168.0.1')?.ip,
      '192.168.0.1',
    );
    expect(parseTraceLine(' 2  2001:db8::1  12.1 ms')?.ip, '2001:db8::1');
    final missing = parseTraceLine(' 3    *   *   *   Request timed out.');
    expect(missing?.ttl, 3);
    expect(missing?.ip, isNull);
    expect(parseTraceLine('Tracing route to 1.2.3.4'), isNull);
  });

  test('private and synthetic addresses stay off the geolocation service', () {
    for (final ip in [
      '127.0.0.1',
      '10.0.0.1',
      '100.64.0.4',
      '192.168.0.1',
      '198.18.0.1',
      '172.31.255.255',
      '::1',
      'fc00::1',
      'fe80::2',
      '2001:db8::1',
    ]) {
      expect(publicAddress(InternetAddress(ip)), isFalse, reason: ip);
    }
    expect(publicAddress(InternetAddress('1.1.1.1')), isTrue);
  });

  test('UDP error queue identifies the responding host on loopback', () async {
    for (final address in [
      InternetAddress.loopbackIPv4,
      InternetAddress.loopbackIPv6,
    ]) {
      final reply = await udpHop(address, 1, cancelled: () => false);
      expect(reply, address);
    }
  }, skip: !Platform.isLinux);

  testWidgets('loads the offline map and fades it on vertical scroll', (
    tester,
  ) async {
    await tester.runAsync(() => World.load);
    await tester.pumpWidget(
      TestApp(
        overrides: [
          currentProfileIdProvider.overrideWithBuild((_, _) => null),
          groupsProvider.overrideWithValue(const []),
        ],
        child: const SingleChildScrollView(
          child: Column(
            children: [
              RouteMapCard(
                editing: false,
                fade: true,
                hints: {},
                includeOverview: false,
                badges: {'JP'},
              ),
              SizedBox(height: 1000),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final map = find.byType(DotMap);
    expect(tester.widget<DotMap>(map).regions, {'JP'});
    final opacity = find
        .ancestor(of: map, matching: find.byType(Opacity))
        .first;
    expect(tester.widget<Opacity>(opacity).opacity, 1);
    await tester.drag(map, const Offset(0, -135));
    await tester.pump();
    expect(tester.widget<Opacity>(opacity).opacity, inExclusiveRange(0, 1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('pans across the date line without rebuilding the map', (
    tester,
  ) async {
    await tester.pumpWidget(
      Center(
        child: SizedBox(
          width: 360,
          child: DotMap(
            world: world,
            regions: const {'JP', 'NZ', 'US'},
            origin: world.regions['JP'],
            exit: world.regions['US'],
            hops: const [],
            accent: const Color(0xff38cb71),
            land: const Color(0xffdddddd),
            editing: false,
          ),
        ),
      ),
    );
    final paint = find.descendant(
      of: find.byType(DotMap),
      matching: find.byType(CustomPaint),
    );
    final before = tester.widget<CustomPaint>(paint).painter;
    await tester.drag(find.byType(DotMap), const Offset(810, 0));
    await tester.pump();
    expect(tester.widget<CustomPaint>(paint).painter, same(before));
    expect(tester.takeException(), isNull);
  });
}
