import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'support/mock_backend.dart';
import 'package:findipro/repositories/user_repository.dart';

void main() {
  group('Deletion failure boundaries', () {
    test('a zero-row profile update is not successful cleanup', () async {
      final paths = <String>[];
      final client = mockBackend((request) async {
        paths.add(request.url.path);
        return jsonResponse([]);
      });
      addTearDown(client.dispose);
      await expectLater(
          UserRepository(client: client).deactivateOrDeleteAccount('owner'),
          throwsStateError);
      expect(paths, ['/rest/v1/profiles']);
    });

    test('provider cleanup failure is propagated and stops later cleanup',
        () async {
      final paths = <String>[];
      final client = mockBackend((request) async {
        paths.add(request.url.path);
        if (request.url.path.endsWith('/profiles')) {
          return jsonResponse([
            {'id': 'owner'}
          ]);
        }
        return jsonResponse({'message': 'denied', 'code': '42501'}, 403);
      });
      addTearDown(client.dispose);
      await expectLater(
          UserRepository(client: client).deactivateOrDeleteAccount('owner'),
          throwsA(isA<PostgrestException>()));
      expect(paths, ['/rest/v1/profiles', '/rest/v1/providers']);
    });
  });
}
