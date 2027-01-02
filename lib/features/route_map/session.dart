import 'dart:async';
import 'dart:io';

import 'package:fl_clash/core/service_probe.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/outbound_ip.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/providers/routed_probe.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'trace.dart';

final _endpointProbe = Provider.autoDispose((ref) {
  final probe = ref.read(outboundIpProbeProvider.notifier);
  probe.watch(directOutbound);
  probe.watch(routedOutbound);
  ref.onDispose(() {
    probe.unwatch(directOutbound);
    probe.unwatch(routedOutbound);
  });
  return probe;
});

final routeSessionProvider = Provider.autoDispose((ref) {
  final active =
      ref.watch(currentProfileIdProvider) != null &&
      ref.watch(isStartProvider) &&
      !ref.watch(servicePausedProvider);
  final probe = active ? ref.watch(_endpointProbe) : null;
  if (active) {
    ref.watch(routeTrackerProvider.select((r) => r.picks));
  }
  final entries = active
      ? ref.watch(
          outboundIpProbeProvider.select(
            (state) =>
                (state.entryOf(directOutbound), state.entryOf(routedOutbound)),
          ),
        )
      : null;
  final origin = entries?.$1;
  final exit = entries?.$2;
  final session = RouteSession(
    origin: origin?.value,
    exit: exit?.value,
    loading:
        active &&
        [
          origin,
          exit,
        ].any((e) => e?.phase == ProbePhase.empty || e?.isLoading == true),
    retry: probe == null
        ? null
        : () => probe.refresh(const [directOutbound, routedOutbound]),
    create: () =>
        RouteTrace(ref.read(systemActionProvider.notifier).protectTraceSocket),
  );
  ref.onDispose(session.dispose);
  return session;
});

class RouteSession extends ChangeNotifier {
  RouteSession({
    required this.origin,
    required this.exit,
    required this.loading,
    required this.retry,
    required this.create,
  }) {
    if (ready) _start = Timer(const Duration(milliseconds: 450), run);
  }

  final IpInfo? origin;
  final IpInfo? exit;
  final bool loading;
  final VoidCallback? retry;
  final RouteTrace Function() create;
  bool get ready =>
      !loading && origin != null && exit != null && origin!.ip != exit!.ip;
  Timer? _start;
  RouteTrace? trace;
  final hops = <Hop>[];
  GeoPoint? start;
  GeoPoint? end;
  bool failed = false;

  @override
  void dispose() {
    _start?.cancel();
    trace?.cancel();
    trace = null;
    super.dispose();
  }

  void _update(VoidCallback update) {
    update();
    notifyListeners();
  }

  void stop() {
    _start?.cancel();
    trace?.cancel();
    _update(() => trace = null);
  }

  Future<void> run() async {
    if (!ready || trace != null) return;
    _start?.cancel();
    final origin = this.origin!;
    final exit = this.exit!;
    final job = create();
    final positions = <String, Future<Hop>>{};
    _update(() {
      trace = job;
      failed = false;
      start = end = null;
      hops.clear();
    });
    Future<Hop> locate(Hop hop) async {
      if (hop.ip == null) return hop;
      final found = await (positions[hop.ip!] ??= job.locate(hop));
      return (ttl: hop.ttl, ip: hop.ip, point: found.point, place: found.place);
    }

    Future<void> endpoints() async {
      final located = await Future.wait([
        for (final ip in [origin.ip, exit.ip])
          locate((ttl: 0, ip: ip, point: null, place: null)),
      ]);
      if (trace == job) {
        _update(() {
          start = located.first.point;
          end = located.last.point;
        });
      }
    }

    final pending = [endpoints()];
    try {
      final target = InternetAddress.tryParse(exit.ip);
      if (target == null) throw const SocketException('Invalid IP');
      await for (final hop in job.run(target)) {
        if (trace != job) return;
        final index = hops.length;
        _update(() => hops.add(hop));
        pending.add(
          locate(hop).then((located) {
            if (trace == job) _update(() => hops[index] = located);
          }),
        );
      }
      await Future.wait(pending);
      if (trace == job && hops.isEmpty) failed = true;
    } on Exception {
      if (trace == job) failed = true;
    } finally {
      job.cancel();
      if (trace == job) _update(() => trace = null);
    }
  }
}
