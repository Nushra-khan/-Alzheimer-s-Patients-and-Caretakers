import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../models/models.dart';

typedef JsonMap = Map<String, dynamic>;

/// A private, encrypted list kept on the phone for one account.
///
/// Another account can never read it. After [clear], lists that were already
/// open stop working, so a slow task cannot save the data again after the
/// person has signed out or withdrawn their agreement.
class PrivateList {
  PrivateList(this.name, this.userId) : _version = _versions[name] ?? 0;

  static const unsentLocations = 'unsent_locations_v1';
  static const emergencyContacts = 'emergency_contacts_v1';

  /// If the phone's secure storage gets stuck, later tasks still run.
  static const taskTimeout = Duration(seconds: 5);

  static const _storage = FlutterSecureStorage();
  static final _versions = <String, int>{};

  /// The last storage task still running or waiting. Tasks run one at a time,
  /// so changes are never lost.
  static Future<void>? _queue;

  final String name;
  final String userId;
  final int _version;

  bool get isOpen => _version == (_versions[name] ?? 0);

  Future<List<JsonMap>> read() =>
      _run(() async => isOpen ? await _readItems() : const <JsonMap>[], []);

  /// Replaces the list with the result of [change].
  Future<void> update(List<JsonMap> Function(List<JsonMap> items) change) =>
      _run(() async {
        if (!isOpen) return;
        final items = change(await _readItems());
        if (!isOpen) return;
        if (items.isEmpty) {
          await _storage.delete(key: name);
        } else {
          await _storage.write(
            key: name,
            value: jsonEncode({'user': userId, 'items': items}),
          );
        }
      }, null);

  /// Deletes a list, whichever account it belongs to.
  static Future<void> clear(String name) {
    _versions[name] = (_versions[name] ?? 0) + 1;
    return _run(() => _storage.delete(key: name), null);
  }

  /// Deletes everything when someone signs out or deletes their account.
  static Future<void> clearAll() =>
      Future.wait([clear(unsentLocations), clear(emergencyContacts)]);

  Future<List<JsonMap>> _readItems() async {
    final saved = await _storage.read(key: name);
    if (saved == null) return [];
    try {
      final json = jsonDecode(saved) as JsonMap;
      if (json['user'] != userId) return [];
      return (json['items'] as List).cast<JsonMap>().toList();
    } catch (_) {
      // Never log the content: it can include locations or phone numbers.
      debugPrint('Saved data could not be read: $name');
      return [];
    }
  }

  static Future<T> _run<T>(Future<T> Function() task, T fallback) {
    final previous = _queue;
    Future<T> run() async {
      if (previous != null) await previous;
      try {
        return await task().timeout(taskTimeout);
      } catch (error) {
        debugPrint('Private storage failed: ${error.runtimeType}');
        return fallback;
      }
    }

    final result = run();
    late final Future<void> done;
    done = result.then((_) {
      if (identical(_queue, done)) _queue = null;
    });
    _queue = done;
    return result;
  }
}

/// A copy of the patient's emergency contacts, so calls and texts work when
/// Memora is opened offline.
class SavedContacts {
  SavedContacts(String userId)
    : _list = PrivateList(PrivateList.emergencyContacts, userId);

  final PrivateList _list;

  Future<List<EmergencyContact>> read() async {
    try {
      final items = await _list.read().timeout(const Duration(seconds: 2));
      return [
        for (final item in items)
          EmergencyContact(
            id: item['id'] as String,
            name: item['name'] as String,
            phone: item['phone'] as String,
            relationship: item['relationship'] as String,
            priority: item['priority'] as int,
          ),
      ];
    } catch (error) {
      debugPrint('Saved contacts unavailable: ${error.runtimeType}');
      return const [];
    }
  }

  Future<void> save(List<EmergencyContact> contacts) => _list.update(
    (_) => [
      for (final contact in contacts)
        {
          'id': contact.id,
          'name': contact.name,
          'phone': contact.phone,
          'relationship': contact.relationship,
          'priority': contact.priority,
        },
    ],
  );
}
