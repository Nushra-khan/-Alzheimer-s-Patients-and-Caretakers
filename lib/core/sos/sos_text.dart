import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import '../models/models.dart';

/// A location older than this is described as possibly out of date.
const sosLocationFreshFor = Duration(minutes: 5);

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// The text for emergency contacts. [includeLocation] must only be true when
/// the patient has agreed to share their location this way.
String buildSosText({
  required String name,
  required bool includeLocation,
  required PatientLocation? location,
  required DateTime now,
}) {
  final intro = name.isEmpty
      ? 'I need help. Sent from the Memora app. Please call me now.'
      : 'I need help. This is $name, sent from the Memora app. '
            'Please call me now.';
  if (!includeLocation) return intro;
  if (location == null) return '$intro\nMy location is not available.';

  final at = location.observedAt.toLocal();
  final hour = at.hour % 12 == 0 ? 12 : at.hour % 12;
  final minute = at.minute.toString().padLeft(2, '0');
  // Always include the date and time, because the text may be sent later.
  final time =
      '${at.day} ${_months[at.month - 1]}, '
      '$hour:$minute ${at.hour >= 12 ? 'PM' : 'AM'}';
  final accuracy = location.accuracyMeters > 0
      ? ', within about ${location.accuracyMeters.ceil()} m'
      : '';
  // A time in the future means the phone's clock has changed.
  final fresh = now.difference(at).abs() <= sosLocationFreshFor;
  final label = fresh
      ? 'My location ($time$accuracy)'
      : 'OLD LOCATION, I may have moved ($time$accuracy)';
  final position =
      '${location.latitude.toStringAsFixed(5)},'
      '${location.longitude.toStringAsFixed(5)}';
  return '$intro\n$label: https://maps.google.com/?q=$position';
}

/// Finds the phone's location for an SOS text. GPS works without internet but
/// can be slow, so the search starts when the patient presses SOS. Never asks
/// for permission, because that would get in the way of an SOS.
class SosLocationFinder {
  SosLocationFinder({
    Future<PatientLocation?> Function()? current,
    Future<PatientLocation?> Function()? lastKnown,
    DateTime Function()? now,
  }) : _current = current ?? _phoneLocation,
       _lastKnown = lastKnown ?? _lastPhoneLocation,
       _now = now ?? DateTime.now;

  /// The longest an SOS text waits for a new location.
  static const maxWait = Duration(seconds: 5);

  final Future<PatientLocation?> Function() _current;
  final Future<PatientLocation?> Function() _lastKnown;
  final DateTime Function() _now;

  PatientLocation? _found;
  Future<PatientLocation?>? _search;

  void start() {
    final found = _found;
    if (found != null &&
        _now().difference(found.observedAt).abs() <
            const Duration(minutes: 1)) {
      return;
    }
    _search ??= _run(_current)
        .then((location) => _found = location ?? _found)
        .whenComplete(() {
          _search = null;
        });
  }

  /// The newest location available within a few seconds, or null.
  Future<PatientLocation?> find() async {
    start();
    final search = _search;
    if (search == null) return _found;
    final current = await search.timeout(maxWait, onTimeout: () => null);
    if (current != null &&
        _now().difference(current.observedAt).abs() <= sosLocationFreshFor) {
      return current;
    }
    final last = await _run(
      _lastKnown,
    ).timeout(const Duration(seconds: 1), onTimeout: () => null);
    final found = _found;
    if (found == null) return last;
    if (last == null) return found;
    return last.observedAt.isAfter(found.observedAt) ? last : found;
  }

  static Future<PatientLocation?> _run(
    Future<PatientLocation?> Function() task,
  ) async {
    try {
      return await task();
    } catch (error) {
      debugPrint('SOS location unavailable: ${error.runtimeType}');
      return null;
    }
  }

  static Future<bool> _isAllowed() async {
    final permission = await Geolocator.checkPermission();
    return permission == LocationPermission.whileInUse ||
        permission == LocationPermission.always;
  }

  static Future<PatientLocation?> _phoneLocation() async {
    if (!await _isAllowed()) return null;
    if (!await Geolocator.isLocationServiceEnabled()) return null;
    return _toLocation(
      await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 45),
        ),
      ),
    );
  }

  static Future<PatientLocation?> _lastPhoneLocation() async {
    if (!await _isAllowed()) return null;
    final position = await Geolocator.getLastKnownPosition();
    return position == null ? null : _toLocation(position);
  }

  static PatientLocation _toLocation(Position position) => PatientLocation(
    latitude: position.latitude,
    longitude: position.longitude,
    accuracyMeters: position.accuracy,
    observedAt: position.timestamp,
  );
}
