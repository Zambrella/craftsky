// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'notification_lifecycle_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(notificationRoutingStorage)
final notificationRoutingStorageProvider =
    NotificationRoutingStorageProvider._();

final class NotificationRoutingStorageProvider
    extends
        $FunctionalProvider<
          NotificationRoutingStorage,
          NotificationRoutingStorage,
          NotificationRoutingStorage
        >
    with $Provider<NotificationRoutingStorage> {
  NotificationRoutingStorageProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'notificationRoutingStorageProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$notificationRoutingStorageHash();

  @$internal
  @override
  $ProviderElement<NotificationRoutingStorage> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  NotificationRoutingStorage create(Ref ref) {
    return notificationRoutingStorage(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(NotificationRoutingStorage value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<NotificationRoutingStorage>(value),
    );
  }
}

String _$notificationRoutingStorageHash() =>
    r'6a3ae1a06ba660e677195446e00befabdc0a78b5';
