import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../storage/private_list.dart';

/// Whether this person agreed, on this phone, to share their location after
/// reading the explanation. Null while it is being loaded.
///
/// Location is never collected unless this is true, even when Android already
/// allows it. Change the version when the explanation changes in an important
/// way, so everyone is asked again.
class LocationConsentNotifier extends StateNotifier<bool?> {
  LocationConsentNotifier(this.userId) : super(null) {
    _load();
  }

  /// Version 2 added saving locations on the phone while offline.
  static const version = 2;

  final String? userId;
  bool _changed = false;

  String get storageKey => 'location_consent_v${version}_$userId';

  Future<void> _load() async {
    var agreed = false;
    if (userId != null) {
      try {
        final preferences = await SharedPreferences.getInstance();
        agreed = preferences.getBool(storageKey) ?? false;
      } catch (error) {
        debugPrint('Location consent could not be read: $error');
      }
    }
    // Do not replace a choice made while this was loading.
    if (mounted && !_changed) state = agreed;
  }

  Future<void> accept() async {
    // Nothing saved under an earlier agreement may be sent.
    if (state != true) unawaited(deleteSavedData());
    await _save(true);
  }

  Future<void> withdraw() async {
    // Saved locations can no longer be sent from this point. Do not wait for
    // storage: turning sharing off on the server must not be held up.
    unawaited(deleteSavedData());
    await _save(false);
  }

  /// Deletes locations saved on this phone under this agreement.
  @protected
  Future<void> deleteSavedData() =>
      PrivateList.clear(PrivateList.unsentLocations);

  Future<void> _save(bool agreed) async {
    _changed = true;
    // Withdrawing stops location updates right away, even if saving fails.
    state = agreed;
    if (userId == null) return;
    try {
      final preferences = await SharedPreferences.getInstance();
      await preferences.setBool(storageKey, agreed);
    } catch (error) {
      debugPrint('Location consent could not be saved: $error');
    }
  }
}

/// Whether this person agreed, on this phone, to add their location to SOS
/// texts. Separate from sharing with caregivers: texts go to emergency
/// contacts, outside Memora.
class SosTextConsentNotifier extends LocationConsentNotifier {
  SosTextConsentNotifier(super.userId);

  static const version = 1;

  @override
  String get storageKey => 'sos_text_location_consent_v${version}_$userId';

  /// Nothing is saved for SOS texts.
  @override
  Future<void> deleteSavedData() async {}
}
