import 'dart:convert';
import 'dart:io';

import 'package:alzheimers_care/core/models/models.dart';
import 'package:alzheimers_care/core/repositories/supabase_care_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  test('the location loads even if safe zone setup details fail', () async {
    // A local server that answers like a database without migration 0019.
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final requests = <String>[];
    server.listen((request) async {
      requests.add(request.uri.path);
      await request.drain<void>();
      final response = request.response..headers.contentType = ContentType.json;
      if (request.uri.path.endsWith('/rpc/get_location_status')) {
        response.write(
          jsonEncode({
            'status': 'inside',
            'sharing_enabled': true,
            'last_seen_at': '2026-11-30T10:00:00Z',
            'battery_level': 80,
            'location': {
              'latitude': 19.07,
              'longitude': 72.87,
              'accuracy_meters': 12,
              'observed_at': '2026-11-30T10:00:00Z',
            },
            'safe_zone': {
              'id': 'zone-1',
              'name': 'Home',
              'radius_meters': 300,
              'latitude': 19.07,
              'longitude': 72.87,
              'updated_at': '2026-11-30T09:00:00Z',
            },
          }),
        );
      } else {
        response
          ..statusCode = HttpStatus.badRequest
          ..write(
            jsonEncode({
              'code': '42703',
              'message':
                  'column safe_zones.configured_by_profile_id does not exist',
            }),
          );
      }
      await response.close();
    });

    final client = SupabaseClient(
      'http://${server.address.host}:${server.port}',
      'test-key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );
    addTearDown(client.dispose);

    final status = await SupabaseCareRepository(
      client,
    ).loadLocationStatus('patient-1');

    expect(requests.last, endsWith('/safe_zones'));
    expect(status.state, LocationState.inside);
    expect(status.location?.latitude, 19.07);
    expect(status.safeZone?.name, 'Home');
    expect(status.safeZone?.configuredAt, isNull);
  });
}
