// GENERATED CODE - DO NOT MODIFY BY HAND

part of '../tailnet.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(tailnetEnabled)
final tailnetEnabledProvider = TailnetEnabledProvider._();

final class TailnetEnabledProvider extends $FunctionalProvider<bool, bool, bool>
    with $Provider<bool> {
  TailnetEnabledProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'tailnetEnabledProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$tailnetEnabledHash();

  @$internal
  @override
  $ProviderElement<bool> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  bool create(Ref ref) {
    return tailnetEnabled(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(bool value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<bool>(value),
    );
  }
}

String _$tailnetEnabledHash() => r'e8ecc083913e6f24a28d3cbf92bd76cc1207094c';

/// The outbounds the Core adds for the joined networks.

@ProviderFor(meshOutbounds)
final meshOutboundsProvider = MeshOutboundsProvider._();

/// The outbounds the Core adds for the joined networks.

final class MeshOutboundsProvider
    extends $FunctionalProvider<List<String>, List<String>, List<String>>
    with $Provider<List<String>> {
  /// The outbounds the Core adds for the joined networks.
  MeshOutboundsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'meshOutboundsProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$meshOutboundsHash();

  @$internal
  @override
  $ProviderElement<List<String>> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  List<String> create(Ref ref) {
    return meshOutbounds(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(List<String> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<List<String>>(value),
    );
  }
}

String _$meshOutboundsHash() => r'7ae4e74db20df21346d051caa0a97d397444b15d';

@ProviderFor(ruleBaseTargets)
final ruleBaseTargetsProvider = RuleBaseTargetsProvider._();

final class RuleBaseTargetsProvider
    extends $FunctionalProvider<List<String>, List<String>, List<String>>
    with $Provider<List<String>> {
  RuleBaseTargetsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'ruleBaseTargetsProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$ruleBaseTargetsHash();

  @$internal
  @override
  $ProviderElement<List<String>> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  List<String> create(Ref ref) {
    return ruleBaseTargets(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(List<String> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<List<String>>(value),
    );
  }
}

String _$ruleBaseTargetsHash() => r'7db071bb11a2d79ce95a48f428cc3da193d6364e';

@ProviderFor(tailnetDefaultHostname)
final tailnetDefaultHostnameProvider = TailnetDefaultHostnameProvider._();

final class TailnetDefaultHostnameProvider
    extends $FunctionalProvider<AsyncValue<String>, String, FutureOr<String>>
    with $FutureModifier<String>, $FutureProvider<String> {
  TailnetDefaultHostnameProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'tailnetDefaultHostnameProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$tailnetDefaultHostnameHash();

  @$internal
  @override
  $FutureProviderElement<String> $createElement($ProviderPointer pointer) =>
      $FutureProviderElement(pointer);

  @override
  FutureOr<String> create(Ref ref) {
    return tailnetDefaultHostname(ref);
  }
}

String _$tailnetDefaultHostnameHash() =>
    r'f40ee5238b95e9bfe3168ec16d2465c9dcc6f0f1';

@ProviderFor(tailnetApplied)
final tailnetAppliedProvider = TailnetAppliedProvider._();

final class TailnetAppliedProvider extends $FunctionalProvider<bool, bool, bool>
    with $Provider<bool> {
  TailnetAppliedProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'tailnetAppliedProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$tailnetAppliedHash();

  @$internal
  @override
  $ProviderElement<bool> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  bool create(Ref ref) {
    return tailnetApplied(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(bool value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<bool>(value),
    );
  }
}

String _$tailnetAppliedHash() => r'fe8a8d63d258be2fae5b4731d70ffa4fdfb97636';

@ProviderFor(tailnetStatus)
final tailnetStatusProvider = TailnetStatusProvider._();

final class TailnetStatusProvider
    extends
        $FunctionalProvider<
          AsyncValue<MeshStatus?>,
          MeshStatus?,
          Stream<MeshStatus?>
        >
    with $FutureModifier<MeshStatus?>, $StreamProvider<MeshStatus?> {
  TailnetStatusProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'tailnetStatusProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$tailnetStatusHash();

  @$internal
  @override
  $StreamProviderElement<MeshStatus?> $createElement(
    $ProviderPointer pointer,
  ) => $StreamProviderElement(pointer);

  @override
  Stream<MeshStatus?> create(Ref ref) {
    return tailnetStatus(ref);
  }
}

String _$tailnetStatusHash() => r'ff304d55742184f977e6d3f830bd55baf26dbf76';

@ProviderFor(TailnetExit)
final tailnetExitProvider = TailnetExitProvider._();

final class TailnetExitProvider
    extends $NotifierProvider<TailnetExit, String?> {
  TailnetExitProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'tailnetExitProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$tailnetExitHash();

  @$internal
  @override
  TailnetExit create() => TailnetExit();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(String? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<String?>(value),
    );
  }
}

String _$tailnetExitHash() => r'9004c639b698316061b199f6e9e89199cfefd7bf';

abstract class _$TailnetExit extends $Notifier<String?> {
  String? build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<String?, String?>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<String?, String?>,
              String?,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

@ProviderFor(tailnetPhase)
final tailnetPhaseProvider = TailnetPhaseProvider._();

final class TailnetPhaseProvider
    extends $FunctionalProvider<TailnetPhase, TailnetPhase, TailnetPhase>
    with $Provider<TailnetPhase> {
  TailnetPhaseProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'tailnetPhaseProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$tailnetPhaseHash();

  @$internal
  @override
  $ProviderElement<TailnetPhase> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  TailnetPhase create(Ref ref) {
    return tailnetPhase(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(TailnetPhase value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<TailnetPhase>(value),
    );
  }
}

String _$tailnetPhaseHash() => r'4d763ed8dbc2dc64515f84462e32d5516db1f78d';

@ProviderFor(tailnetLive)
final tailnetLiveProvider = TailnetLiveProvider._();

final class TailnetLiveProvider extends $FunctionalProvider<bool, bool, bool>
    with $Provider<bool> {
  TailnetLiveProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'tailnetLiveProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$tailnetLiveHash();

  @$internal
  @override
  $ProviderElement<bool> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  bool create(Ref ref) {
    return tailnetLive(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(bool value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<bool>(value),
    );
  }
}

String _$tailnetLiveHash() => r'7649f71454c6d043c56af22aa56dbb93e06a19e1';

@ProviderFor(ManagedSession)
final managedSessionProvider = ManagedSessionProvider._();

final class ManagedSessionProvider
    extends $NotifierProvider<ManagedSession, ManagedIdentity?> {
  ManagedSessionProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'managedSessionProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$managedSessionHash();

  @$internal
  @override
  ManagedSession create() => ManagedSession();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(ManagedIdentity? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<ManagedIdentity?>(value),
    );
  }
}

String _$managedSessionHash() => r'fcd532e7a15e31dede9c2a5bac3728c04ea08783';

abstract class _$ManagedSession extends $Notifier<ManagedIdentity?> {
  ManagedIdentity? build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<ManagedIdentity?, ManagedIdentity?>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<ManagedIdentity?, ManagedIdentity?>,
              ManagedIdentity?,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

@ProviderFor(managedClient)
final managedClientProvider = ManagedClientProvider._();

final class ManagedClientProvider
    extends $FunctionalProvider<ManagedClient?, ManagedClient?, ManagedClient?>
    with $Provider<ManagedClient?> {
  ManagedClientProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'managedClientProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$managedClientHash();

  @$internal
  @override
  $ProviderElement<ManagedClient?> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  ManagedClient? create(Ref ref) {
    return managedClient(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(ManagedClient? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<ManagedClient?>(value),
    );
  }
}

String _$managedClientHash() => r'210d39f4fc0a94e977014a04683a9f349714d5d3';

@ProviderFor(tailnetRegistration)
final tailnetRegistrationProvider = TailnetRegistrationProvider._();

final class TailnetRegistrationProvider
    extends $FunctionalProvider<AsyncValue<int?>, int?, FutureOr<int?>>
    with $FutureModifier<int?>, $FutureProvider<int?> {
  TailnetRegistrationProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'tailnetRegistrationProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$tailnetRegistrationHash();

  @$internal
  @override
  $FutureProviderElement<int?> $createElement($ProviderPointer pointer) =>
      $FutureProviderElement(pointer);

  @override
  FutureOr<int?> create(Ref ref) {
    return tailnetRegistration(ref);
  }
}

String _$tailnetRegistrationHash() =>
    r'279f76f41974d6857542bf26fe6c62e8d6444293';

@ProviderFor(managedDeviceList)
final managedDeviceListProvider = ManagedDeviceListProvider._();

final class ManagedDeviceListProvider
    extends
        $FunctionalProvider<
          AsyncValue<ManagedDevices?>,
          ManagedDevices?,
          FutureOr<ManagedDevices?>
        >
    with $FutureModifier<ManagedDevices?>, $FutureProvider<ManagedDevices?> {
  ManagedDeviceListProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'managedDeviceListProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$managedDeviceListHash();

  @$internal
  @override
  $FutureProviderElement<ManagedDevices?> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<ManagedDevices?> create(Ref ref) {
    return managedDeviceList(ref);
  }
}

String _$managedDeviceListHash() => r'7ae20f59b6b68442fd60311cd72e4f0a1336345c';
