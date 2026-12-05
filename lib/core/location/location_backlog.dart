import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import '../repositories/care_repository.dart';
import '../storage/private_list.dart';

/// A location that could not be sent when it was recorded.
@immutable
class UnsentLocation {
  const UnsentLocation({
    required this.latitude,
    required this.longitude,
    required this.accuracyMeters,
    required this.observedAt,
    required this.idempotencyKey,
  });

  factory UnsentLocation.fromJson(JsonMap json) => UnsentLocation(
    latitude: (json['latitude'] as num).toDouble(),
    longitude: (json['longitude'] as num).toDouble(),
    accuracyMeters: (json['accuracy_meters'] as num).toDouble(),
    observedAt: DateTime.parse(json['observed_at'] as String),
    idempotencyKey: json['idempotency_key'] as String,
  );

  final double latitude;
  final double longitude;
  final double accuracyMeters;
  final DateTime observedAt;

  /// The same key as the first attempt, so a location whose reply was lost
  /// is not added twice.
  final String idempotencyKey;

  JsonMap toJson() => {
    'latitude': latitude,
    'longitude': longitude,
    'accuracy_meters': accuracyMeters,
    'observed_at': observedAt.toUtc().toIso8601String(),
    'idempotency_key': idempotencyKey,
  };
}

/// Keeps locations recorded while offline, then adds them to the trail.
///
/// They only show where the patient was. They never change the patient's
/// current status or create alerts.
class LocationBacklog {
  LocationBacklog(String userId, {DateTime Function()? now})
    : _list = PrivateList(PrivateList.unsentLocations, userId),
      _now = now ?? DateTime.now;

  /// Matches the trail caregivers see. Older locations are deleted.
  static const maxAge = Duration(hours: 12);
  static const maxLocations = 500;
  static const batchSize = 100;

  static const _minGap = Duration(minutes: 5);
  static const _minDistanceMeters = 100.0;

  final PrivateList _list;
  final DateTime Function() _now;
  bool _uploading = false;

  Future<void> add(UnsentLocation location) => _list.update((items) {
    final kept = _recent(items);
    if (_isTooOld(location)) return kept;
    if (kept.isNotEmpty) {
      final last = UnsentLocation.fromJson(kept.last);
      final closeInTime =
          location.observedAt.difference(last.observedAt).abs() < _minGap;
      final closeInDistance =
          Geolocator.distanceBetween(
            last.latitude,
            last.longitude,
            location.latitude,
            location.longitude,
          ) <
          _minDistanceMeters;
      if (closeInTime && closeInDistance) return kept;
    }
    kept.add(location.toJson());
    return kept.length > maxLocations
        ? kept.sublist(kept.length - maxLocations)
        : kept;
  });

  /// Deletes unsent locations, for example when sharing was turned off from
  /// another phone. New ones can still be added later.
  Future<void> removeAll() => _list.update((_) => []);

  /// Sends saved locations, oldest first. Keeps them if sending fails.
  Future<void> upload(CareRepository repository) async {
    if (_uploading) return;
    _uploading = true;
    try {
      while (_list.isOpen) {
        // Also deletes old locations while the internet is unavailable.
        await _list.update(_recent);
        final items = await _list.read();
        if (items.isEmpty || !_list.isOpen) return;
        final batch = items.take(batchSize).toList();
        final accepted = await repository
            .recordPastLocations([
              for (final item in batch) UnsentLocation.fromJson(item),
            ])
            .timeout(const Duration(seconds: 30));
        if (!accepted) {
          await removeAll();
          return;
        }
        final sent = {for (final item in batch) item['idempotency_key']};
        await _list.update(
          (items) => [
            for (final item in items)
              if (!sent.contains(item['idempotency_key'])) item,
          ],
        );
        // Stop if storage failed, instead of sending the same batch forever.
        final left = await _list.read();
        if (left.any((item) => sent.contains(item['idempotency_key']))) return;
      }
    } catch (error) {
      debugPrint('Saved locations not sent yet: ${error.runtimeType}');
    } finally {
      _uploading = false;
    }
  }

  List<JsonMap> _recent(List<JsonMap> items) => [
    for (final item in items)
      if (!_isTooOld(UnsentLocation.fromJson(item))) item,
  ];

  bool _isTooOld(UnsentLocation location) =>
      _now().difference(location.observedAt) > maxAge;
}
