import 'package:flutter_test/flutter_test.dart';
import 'support/mock_backend.dart';
import 'package:http/http.dart' as http;
import 'dart:async';
import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:findipro/core/utils/uuid_utils.dart';
import 'package:findipro/repositories/user_repository.dart';
import 'package:findipro/services/saved_provider_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    UserRepository.invalidateCache();
    SharedPreferences.setMockInitialValues({});
  });
  group('Account-specific saved providers', () {
    test('legacy shared favorites are not assigned to the next account',
        () async {
      SharedPreferences.setMockInitialValues({
        'saved_providers': ['private-old-id']
      });
      final service = SavedProviderService(currentUserId: () => 'new-user');
      expect(await service.getSavedIds(), isEmpty);
    });

    test('guest and two users retain separate favorites', () async {
      String? uid;
      final service = SavedProviderService(currentUserId: () => uid);
      await service.toggle('guest-provider');
      uid = 'A';
      expect(await service.getSavedIds(), isEmpty);
      await service.toggle('provider-A');
      uid = 'B';
      expect(await service.getSavedIds(), isEmpty);
      await service.toggle('provider-B');
      uid = 'A';
      expect(await service.getSavedIds(), ['provider-A']);
      uid = null;
      expect(await service.getSavedIds(), ['guest-provider']);
    });
  });

  group('Provider discovery', () {
    test('new provider has no identity badge and preserves chosen availability',
        () async {
      final payloads = <Map<String, dynamic>>[];
      final client = mockBackend((request) async {
        payloads.add(jsonDecode(request.body) as Map<String, dynamic>);
        return jsonResponse([
          {'id': 'new-provider'}
        ]);
      });
      addTearDown(client.dispose);
      await UserRepository(client: client).createProvider(
        uid: 'new-provider',
        name: 'Provider',
        email: 'provider@example.test',
        phone: '',
        category: 'Plumbing',
        location: 'Kampala',
        yearsExperience: 1,
        bio: '',
        skills: [],
        priceRange: '',
        available: false,
        latitude: null,
        longitude: null,
      );
      expect(payloads.length, 2);
      for (final payload in payloads) {
        expect(payload['verified'], isFalse);
        expect(payload['is_verified'], isFalse);
        expect(payload['verification_status'], 'unverified');
        expect(payload['premium'], isTrue); // Preserve the launch promotion.
      }
      expect(payloads.last['available'], isFalse);
    });

    test('an in-flight profile lookup cannot repopulate an invalidated cache',
        () async {
      final release = Completer<void>();
      var profileReads = 0;
      final client = mockBackend((request) async {
        if (request.url.path.endsWith('/providers')) return jsonResponse([]);
        profileReads++;
        if (profileReads == 1) await release.future;
        return jsonResponse([
          {
            'id': UuidUtils.firebaseUidToUuid('owner'),
            'firebase_uid': 'owner',
            'full_name': 'Owner',
            'role': 'customer',
          }
        ]);
      });
      addTearDown(client.dispose);
      final repository = UserRepository(client: client);
      final lookup = repository.getUser('owner');
      await Future<void>.delayed(Duration.zero);
      UserRepository.invalidateCache();
      release.complete();
      await lookup;
      await repository.getUser('owner');
      expect(profileReads, 2);
    });

    test('profile and provider visibility restrictions both survive merging',
        () async {
      final ids = [
        'public',
        'blocked-profile',
        'pending-profile',
        'blocked-provider',
        'pending-provider'
      ];
      final client = mockBackend((request) async {
        final profiles = request.url.path.endsWith('/profiles');
        return jsonResponse(ids
            .map((uid) => {
                  'id': UuidUtils.firebaseUidToUuid(uid),
                  'firebase_uid': uid,
                  'role': 'provider',
                  'full_name': uid,
                  'is_approved': uid !=
                      (profiles ? 'pending-profile' : 'pending-provider'),
                  'is_blocked': uid ==
                      (profiles ? 'blocked-profile' : 'blocked-provider'),
                })
            .toList());
      });
      addTearDown(client.dispose);
      final providers =
          await UserRepository(client: client).getApprovedProviders();
      expect(providers.map((p) => p.uid), ['public']);
    });

    test('missing requested identity never falls back to current account email',
        () async {
      final requests = <http.Request>[];
      final client = mockBackend((request) async {
        requests.add(request);
        return jsonResponse([]);
      });
      addTearDown(client.dispose);
      expect(
          await UserRepository(client: client).getUser('missing-participant'),
          isNull);
      expect(
          requests.any((r) => r.url.toString().contains('email.eq.')), isFalse);
    });
  });
}
