part of 'dto.dart';

@immutable
class ManagedDevice {
  const ManagedDevice({
    required this.id,
    required this.name,
    required this.addresses,
    required this.online,
    required this.expired,
    this.lastSeen,
  });
  final int id;
  final String name;
  final List<String> addresses;
  final bool online;
  final bool expired;
  final DateTime? lastSeen;

  factory ManagedDevice.fromJson(JsonMap json) => ManagedDevice(
    id: json['id'] as int,
    name: json['name'] as String,
    addresses: _strings(json['addresses']),
    online: json['online'] as bool,
    expired: json['expired'] as bool,
    lastSeen: DateTime.tryParse(json['lastSeen'] as String? ?? ''),
  );
}

@immutable
class ManagedDevices {
  const ManagedDevices({
    required this.status,
    this.enabled = false,
    this.limit = 0,
    this.devices = const [],
  });
  final int status;
  final bool enabled;
  final int limit;
  final List<ManagedDevice> devices;

  factory ManagedDevices.fromJson(JsonMap json) => ManagedDevices(
    status: json['status'] as int? ?? 0,
    enabled: json['enabled'] as bool,
    limit: json['limit'] as int,
    devices: _list(json['devices'], ManagedDevice.fromJson),
  );
}

enum MeshState {
  starting,
  needsLogin,
  needsApproval,
  running,
  stopped,
  failed;

  static MeshState parse(Object? name) =>
      _enum(values, name, MeshState.starting);
}

enum MeshPath {
  direct,
  relay,
  peer;

  static MeshPath parse(Object? name) => _enum(values, name, MeshPath.relay);
}

@immutable
class MeshPeer {
  final String id;
  final String name;
  final String dnsName;
  final String publicKey;
  final String user;
  final String curAddr;
  final String relay;
  final String peerRelay;
  final bool active;
  final int sampledAt;
  final List<String> addrs;
  final String os;
  final bool online;
  final bool exitOption;

  /// Unix milliseconds; zero when unknown.
  final int lastSeen;

  /// Unix milliseconds; zero when the key does not expire.
  final int keyExpiry;
  final List<String> routes;
  final List<String> allowedSubnets;
  List<String> get subnets => allowedSubnets.isEmpty ? routes : allowedSubnets;
  final int rx;
  final int tx;

  const MeshPeer({
    required this.id,
    required this.name,
    this.dnsName = '',
    this.publicKey = '',
    this.user = '',
    this.curAddr = '',
    this.relay = '',
    this.peerRelay = '',
    this.active = false,
    this.sampledAt = 0,
    this.addrs = const [],
    this.os = '',
    this.online = false,
    this.exitOption = false,
    this.lastSeen = 0,
    this.keyExpiry = 0,
    this.routes = const [],
    this.allowedSubnets = const [],
    this.rx = 0,
    this.tx = 0,
  });

  factory MeshPeer.fromJson(JsonMap json) => MeshPeer(
    id: json['id'] as String,
    name: json['name'] as String,
    dnsName: json['dnsName'] as String? ?? '',
    publicKey: json['publicKey'] as String? ?? '',
    user: json['user'] as String? ?? '',
    curAddr: json['curAddr'] as String? ?? '',
    relay: json['relay'] as String? ?? '',
    peerRelay: json['peerRelay'] as String? ?? '',
    active: json['active'] as bool? ?? false,
    sampledAt: json['sampledAt'] as int? ?? 0,
    addrs: _strings(json['addrs']),
    os: json['os'] as String,
    online: json['online'] as bool,
    exitOption: json['exitOption'] as bool,
    lastSeen: json['lastSeen'] as int,
    keyExpiry: json['keyExpiry'] as int,
    routes: _strings(json['routes']),
    allowedSubnets: _strings(json['allowedSubnets']),
    rx: json['rx'] as int,
    tx: json['tx'] as int,
  );
}

sealed class MeshLogin {
  const MeshLogin();

  factory MeshLogin.fromJson(JsonMap json) => switch (json['state']) {
    'fetching' => const MeshLoginFetching(),
    'ready' => MeshLoginReady(json['url'] as String),
    'failed' => MeshLoginFailed(json['error'] as String),
    _ => const MeshLoginIdle(),
  };
}

final class MeshLoginIdle extends MeshLogin {
  const MeshLoginIdle();
}

final class MeshLoginFetching extends MeshLogin {
  const MeshLoginFetching();
}

final class MeshLoginReady extends MeshLogin {
  const MeshLoginReady(this.url);

  final String url;
}

final class MeshLoginFailed extends MeshLogin {
  const MeshLoginFailed(this.error);

  final String error;
}

@immutable
class MeshStatus {
  final MeshState state;
  final MeshLogin login;
  final String error;

  /// The tailnet's name.
  final String name;
  final MeshPeer? own;

  /// The `id` of the exit node in use, empty for none.
  final String exitNode;
  final List<MeshPeer> peers;

  const MeshStatus({
    required this.state,
    this.login = const MeshLoginIdle(),
    this.error = '',
    this.name = '',
    this.own,
    this.exitNode = '',
    this.peers = const [],
  });

  factory MeshStatus.fromJson(JsonMap json) => MeshStatus(
    state: MeshState.parse(json['state']),
    login: MeshLogin.fromJson(_map(json['login'])),
    error: json['error'] as String? ?? '',
    name: json['name'] as String,
    own: switch (_optionalMap(json['own'])) {
      final own? => MeshPeer.fromJson(own),
      null => null,
    },
    exitNode: json['exitNode'] as String,
    peers: _list(json['peers'], MeshPeer.fromJson),
  );

  /// The `ComputedName` of Tailscale's `tailcfg.Node.InitDisplayNames`, which
  /// its own clients show: a device shared in from another tailnet keeps its
  /// full name.
  String nameOf(MeshPeer peer) {
    final dns = _trimDot(peer.dnsName);
    if (dns.isEmpty) return peer.name;
    final local = _trimDot(own?.dnsName ?? '');
    if (local.isEmpty) return dns;
    final dot = local.indexOf('.');
    final suffix = '.${dot < 0 ? local : local.substring(dot + 1)}';
    return dns.length > suffix.length && dns.endsWith(suffix)
        ? dns.substring(0, dns.length - suffix.length)
        : dns;
  }

  static String _trimDot(String name) =>
      name.endsWith('.') ? name.substring(0, name.length - 1) : name;

  String get loginUrl => switch (login) {
    MeshLoginReady(:final url) => url,
    _ => '',
  };

  String get loginError => switch (login) {
    MeshLoginFailed(:final error) => error,
    _ => '',
  };

  int get onlineCount => peers.where((peer) => peer.online).length;

  MeshPeer? get exitPeer =>
      peers.where((peer) => peer.id == exitNode).firstOrNull;
}

@immutable
class MeshPingResult {
  final Duration latency;
  final MeshPath path;

  /// The address, relay region or relaying peer, as [path] says.
  final String via;

  const MeshPingResult({
    required this.latency,
    required this.path,
    this.via = '',
  });

  factory MeshPingResult.fromJson(JsonMap json) => MeshPingResult(
    latency: Duration(microseconds: json['latencyUs'] as int),
    path: MeshPath.parse(json['path']),
    via: json['via'] as String,
  );
}
