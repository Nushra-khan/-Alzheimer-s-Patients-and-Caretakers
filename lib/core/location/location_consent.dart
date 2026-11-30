import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Whether this person agreed, on this phone, to share their location after
/// reading the explanation. Null while it is being loaded.
///
/// Location is never collected unless this is true, even when Android already
/// allows it. Change the version when the explanation changes in an important
/// way, so everyone is asked again.
class LocationConsentNotifier extends StateNotifier<bool?> {
  LocationConsentNotifier(this._userId) : super(null) {
    _load();
  }

  static const version = 1;

  final String? _userId;
  bool _changed = false;

  String get _key => 'location_consent_v${version}_$_userId';

  Future<void> _load() async {
    var agreed = false;
    if (_userId != null) {
      try {
        final preferences = await SharedPreferences.getInstance();
        agreed = preferences.getBool(_key) ?? false;
      } catch (error) {
        debugPrint('Location consent could not be read: $error');
      }
    }
    // Do not replace a choice made while this was loading.
    if (mounted && !_changed) state = agreed;
  }

  Future<void> accept() => _save(true);

  Future<void> withdraw() => _save(false);

  Future<void> _save(bool agreed) async {
    _changed = true;
    // Withdrawing stops location updates right away, even if saving fails.
    state = agreed;
    if (_userId == null) return;
    try {
      final preferences = await SharedPreferences.getInstance();
      await preferences.setBool(_key, agreed);
    } catch (error) {
      debugPrint('Location consent could not be saved: $error');
    }
  }
}
