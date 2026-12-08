import 'dart:async';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:findipro/models/user_model.dart';
import 'package:findipro/core/utils/uuid_utils.dart';
import 'package:findipro/repositories/user_repository.dart';
import 'package:findipro/services/country_detection_service.dart';
import 'package:findipro/services/discovery_policy.dart';
import 'package:findipro/services/location_service.dart';
import 'package:findipro/services/provider_discovery_controller.dart';
import 'package:findipro/services/provider_service_area.dart';
import 'package:findipro/web/marketplace_page.dart';
import 'package:flutter/material.dart';
import 'support/mock_backend.dart';

final instant = DateTime.utc(2026, 10, 15, 12);
Position fix(double latitude, double longitude,
        {DateTime? at, double accuracy = 50}) =>
    Position(
        latitude: latitude,
        longitude: longitude,
        timestamp: at ?? instant,
        accuracy: accuracy,
        altitude: 0,
        altitudeAccuracy: 0,
        heading: 0,
        headingAccuracy: 0,
        speed: 0,
        speedAccuracy: 0);

class FakeLocation extends GeolocatorPlatform {
  bool enabled = true;
  LocationPermission permission = LocationPermission.whileInUse;
  Position? fresh;
  Position? last;
  int requests = 0, reads = 0, lastReads = 0;
  @override
  Future<bool> isLocationServiceEnabled() async => enabled;
  @override
  Future<LocationPermission> checkPermission() async => permission;
  @override
  Future<LocationPermission> requestPermission() async {
    requests++;
    return permission;
  }

  @override
  Future<Position?> getLastKnownPosition(
      {bool forceLocationManager = false}) async {
    lastReads++;
    return last;
  }

  @override
  Future<Position> getCurrentPosition(
      {LocationSettings? locationSettings}) async {
    reads++;
    if (fresh == null) throw StateError('No fix');
    return fresh!;
  }
}

UserModel provider(String id, String? country,
        {double? lat = 0.3476,
        double? lon = 32.5825,
        double? radius = 25,
        List<String> areas = const [],
        List<String> regions = const [],
        bool available = true,
        bool isApproved = true,
        bool isBlocked = false,
        String category = 'Plumbing',
        String plan = 'basic',
        String? location,
        double rating = 0}) =>
    UserModel(
        uid: id,
        name: id,
        email: '',
        role: 'provider',
        countryCode: country,
        latitude: lat,
        longitude: lon,
        serviceRadiusKm: radius,
        serviceAreas: areas,
        serviceRegions: regions,
        available: available,
        isApproved: isApproved,
        isBlocked: isBlocked,
        category: category,
        plan: plan,
        location: location,
        rating: rating);

class FakeRepository extends UserRepository {
  final source = StreamController<List<UserModel>>.broadcast();
  int subscriptions = 0;
  @override
  Stream<List<UserModel>> getProvidersStream({bool forceRefresh = false}) {
    subscriptions++;
    return source.stream;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  group('Permission and fix quality', () {
    test('denied permission never reuses a last-known position', () async {
      final geo = FakeLocation()
        ..permission = LocationPermission.deniedForever
        ..last = fix(0.3, 32.5);
      final service =
          LocationService.forTesting(platform: geo, clock: () => instant);
      expect(await service.getCurrentLocation(), isNull);
      expect(geo.lastReads, 0);
    });
    test('revoking permission invalidates a previously usable cache', () async {
      final geo = FakeLocation()..fresh = fix(0.3, 32.5);
      final service =
          LocationService.forTesting(platform: geo, clock: () => instant);
      expect(await service.getCurrentLocation(), isNotNull);
      geo.permission = LocationPermission.deniedForever;
      expect(await service.getCurrentLocation(), isNull);
    });
    test('repeated denial does not repeatedly prompt', () async {
      final geo = FakeLocation()..permission = LocationPermission.denied;
      final service =
          LocationService.forTesting(platform: geo, clock: () => instant);
      await service.getCurrentLocation();
      await service.getCurrentLocation(forceRefresh: true);
      expect(geo.requests, 1);
    });
    test(
        'stale fixes, poor accuracy and future timestamps do not establish proximity',
        () async {
      expect(
          LocationService.usable(
              fix(0, 32, at: instant.subtract(const Duration(hours: 1))),
              now: instant),
          isFalse);
      expect(LocationService.usable(fix(0, 32, accuracy: 10000), now: instant),
          isFalse);
      expect(
          LocationService.usable(
              fix(0, 32, at: instant.add(const Duration(hours: 1))),
              now: instant),
          isFalse);
      final geo = FakeLocation()
        ..last = fix(0, 32, at: instant.subtract(const Duration(days: 1)));
      expect(
          await LocationService.forTesting(platform: geo, clock: () => instant)
              .getCurrentLocation(),
          isNull);
    });
    test('a valid recent fallback remains usable when fresh GPS fails',
        () async {
      final geo = FakeLocation()..last = fix(0, 32);
      expect(
          await LocationService.forTesting(platform: geo, clock: () => instant)
              .getCurrentLocation(),
          geo.last);
    });
  });
  group('Country resolution', () {
    late FakeLocation geo;
    late CountryDetectionService service;
    String ip = 'KE';
    int networkCalls = 0;
    setUp(() {
      geo = FakeLocation();
      ip = 'KE';
      networkCalls = 0;
      service = CountryDetectionService.forTesting(
          locationService:
              LocationService.forTesting(platform: geo, clock: () => instant),
          clock: () => instant,
          localeCountry: () => null,
          client: MockClient((_) async {
            networkCalls++;
            return http.Response(
                jsonEncode({'country_code': ip, 'city': 'Nairobi'}), 200);
          }),
          geocode: (lat, lon) async => [
                Placemark(
                    isoCountryCode: lat < 0 ? 'KE' : 'UG',
                    locality: lat < 0 ? 'Nairobi' : 'Kampala',
                    subLocality: 'Local area',
                    administrativeArea: 'District')
              ]);
    });
    tearDown(() => service.dispose());
    test('GPS overrides an inaccurate foreign IP without calling it', () async {
      geo.fresh = fix(0.3476, 32.5825);
      final result = await service.detectCountry(forceRefresh: true);
      expect(result.countryCode, 'UG');
      expect(networkCalls, 0);
      expect(service.currentPosition, geo.fresh);
    });
    test(
        'travelling Kampala to Nairobi changes country and coordinates immediately',
        () async {
      geo.fresh = fix(0.3476, 32.5825);
      await service.detectCountry(forceRefresh: true);
      geo.fresh = fix(-1.2864, 36.8172);
      final result = await service.detectCountry(forceRefresh: true);
      expect(result.countryCode, 'KE');
      expect(service.currentPosition!.latitude, lessThan(0));
    });
    test('concurrent consumers await the same detection', () async {
      geo.fresh = fix(0.3, 32.5);
      final results = await Future.wait([
        service.detectCountry(forceRefresh: true),
        service.detectCountry(forceRefresh: true)
      ]);
      expect(results[0], same(results[1]));
      expect(geo.reads, 1);
    });
    test('denied GPS uses IP only as approximate country, never coordinates',
        () async {
      geo.permission = LocationPermission.deniedForever;
      final result = await service.detectCountry(forceRefresh: true);
      expect(result.countryCode, 'KE');
      expect(result.source, DetectionSource.ipGeo);
      expect(service.currentPosition, isNull);
    });
    test('a later foreign IP cannot erase recent GPS evidence', () async {
      geo.fresh = fix(0.3, 32.5);
      await service.detectCountry(forceRefresh: true);
      geo.permission = LocationPermission.deniedForever;
      ip = 'UG';
      await service.detectCountry(forceRefresh: true);
      ip = 'KE';
      expect(
          (await service.detectCountry(forceRefresh: true)).countryCode, 'UG');
      expect(service.currentPosition, isNull);
    });
    test('no reliable signal does not silently default discovery to Uganda',
        () async {
      geo.permission = LocationPermission.deniedForever;
      ip = 'invalid';
      expect((await service.detectCountry(forceRefresh: true)).countryCode,
          isEmpty);
    });
    test('rural labels retain district even when a city is absent', () {
      final s = DetectionSignal(
          countryCode: 'UG',
          neighborhood: 'Village',
          region: 'Kabarole',
          source: DetectionSource.gps,
          confidence: 0.95,
          detectedAt: instant);
      expect(s.areaLabel, 'Village, Kabarole');
    });
  });
  group('Provider reach and isolation', () {
    test('cross-country providers are included by default and filtered only when restricted', () {
      expect(
          DiscoveryPolicy.includes(
              provider('kenyan', 'KE', lat: 0.3476, lon: 32.5825),
              countryCode: 'UG',
              latitude: 0.3476,
              longitude: 32.5825),
          isTrue);
      expect(
          DiscoveryPolicy.includes(
              provider('kenyan', 'KE', lat: 0.3476, lon: 32.5825),
              countryCode: 'UG',
              latitude: 0.3476,
              longitude: 32.5825,
              restrictToCountry: true),
          isFalse);
    });
    test(
        'unknown provider country and unknown customer country still allow eligible providers unless restricted',
        () {
      expect(
          DiscoveryPolicy.includes(provider('unknown', null),
              countryCode: 'UG'),
          isTrue);
      expect(DiscoveryPolicy.includes(provider('ug', 'UG'), countryCode: ''),
          isTrue);
      expect(
          DiscoveryPolicy.includes(provider('unknown', null),
              countryCode: 'UG', restrictToCountry: true),
          isFalse);
      expect(
          DiscoveryPolicy.includes(provider('ug', 'UG'),
              countryCode: '', restrictToCountry: true),
          isFalse);
    });
    test('remote providers beyond service radius remain visible', () {
      expect(
          DiscoveryPolicy.includes(provider('local', 'UG'),
              countryCode: 'UG', latitude: 0.35, longitude: 32.58),
          isTrue);
      expect(
          DiscoveryPolicy.includes(
              provider('jinja', 'UG', lat: 0.4244, lon: 33.2041),
              countryCode: 'UG',
              latitude: 0.35,
              longitude: 32.58),
          isTrue);
    });
    test('missing radius does not hide distant providers', () {
      expect(
          DiscoveryPolicy.includes(
              provider('far', 'UG', lat: 0.4244, lon: 33.2041, radius: null),
              countryCode: 'UG',
              latitude: 0.35,
              longitude: 32.58),
          isTrue);
    });
    test('declared neighborhood does not exclude providers in other areas', () {
      final p = provider('local', 'UG', areas: ['Nakawa']);
      expect(
          DiscoveryPolicy.includes(p,
              countryCode: 'UG',
              latitude: 0.35,
              longitude: 32.58,
              city: 'Kampala',
              neighborhood: 'Nakawa',
              trustedArea: true),
          isTrue);
      expect(
          DiscoveryPolicy.includes(p,
              countryCode: 'UG',
              latitude: 0.35,
              longitude: 32.58,
              city: 'Kampala',
              neighborhood: 'Ntinda',
              trustedArea: true),
          isTrue);
    });
    test('providers without GPS coordinates remain visible regardless of district',
        () {
      final p =
          provider('rural', 'UG', lat: null, lon: null, areas: ['Kabarole']);
      expect(
          DiscoveryPolicy.includes(p,
              countryCode: 'UG',
              latitude: 0.6,
              longitude: 30.2,
              region: 'Kabarole',
              trustedArea: true),
          isTrue);
      expect(
          DiscoveryPolicy.includes(p,
              countryCode: 'UG',
              latitude: 0.6,
              longitude: 30.2,
              region: 'Gulu',
              trustedArea: true),
          isTrue);
    });
    test('inaccurate IP city does not exclude provider listings', () {
      expect(
          DiscoveryPolicy.includes(provider('p', 'UG', areas: ['Nakawa']),
              countryCode: 'UG', city: 'Entebbe'),
          isTrue);
    });
    test('unavailable, unapproved, and blocked providers remain excluded', () {
      expect(
          DiscoveryPolicy.includes(provider('p', 'UG', available: false),
              countryCode: 'UG'),
          isFalse);
      expect(
          DiscoveryPolicy.includes(provider('p', 'UG', isApproved: false),
              countryCode: 'UG'),
          isFalse);
      expect(
          DiscoveryPolicy.includes(provider('p', 'UG', isBlocked: true),
              countryCode: 'UG'),
          isFalse);
      expect(
          DiscoveryPolicy.includes(provider('p', 'UG', radius: double.nan),
              countryCode: 'UG'),
          isTrue);
    });
    test('provider coverage round trips existing schema fields', () {
      final p = UserModel.fromMap({
        'firebase_uid': 'provider',
        'role': 'provider',
        'service_country': 'ke',
        'country_code': 'UG',
        'service_radius_km': '40',
        'service_cities': ['Westlands'],
        'service_regions': ['Nairobi']
      });
      expect(p.countryCode, 'KE');
      expect(p.serviceRadiusKm, 40);
      expect(p.toMap()['service_cities'], ['Westlands']);
    });
    test('provider radius rejects unbounded and malformed values', () {
      for (final value in ['0', '-1', 'NaN', 'Infinity', '501', '']) {
        expect(() => ProviderServiceArea.radius(value), throwsArgumentError);
      }
      expect(ProviderServiceArea.radius('50'), 50);
      expect(ProviderServiceArea.parseAreas('Nakawa, Ntinda; Nakawa\nKabarole'),
          ['Nakawa', 'Ntinda', 'Kabarole']);
    });
  });
  test('country reload clears old listings and cancels the previous stream',
      () async {
    final repository = FakeRepository();
    final controller = ProviderDiscoveryController(
        repository: repository,
        context: const DiscoveryContext('UG', restrictToCountry: true),
        secureBackend: false);
    final seen = <List<UserModel>>[];
    final subscription = controller.stream.listen(seen.add);
    await Future<void>.delayed(Duration.zero);
    repository.source
        .add([provider('kampala', 'UG'), provider('nairobi', 'KE')]);
    await Future<void>.delayed(Duration.zero);
    expect(seen.last.single.uid, 'kampala');
    await controller.reload(
        context: const DiscoveryContext('KE', restrictToCountry: true));
    await Future<void>.delayed(Duration.zero);
    expect(seen.last, isEmpty);
    repository.source
        .add([provider('kampala', 'UG'), provider('nairobi', 'KE')]);
    await Future<void>.delayed(Duration.zero);
    expect(seen.last.single.uid, 'nairobi');
    await subscription.cancel();
    await controller.dispose();
    await repository.source.close();
  });
  test(
      'admin-created provider refreshes open discovery and remains contactable',
      () async {
    final repository = FakeRepository();
    final controller = ProviderDiscoveryController(
        repository: repository,
        context: const DiscoveryContext('UG',
            latitude: 0.34,
            longitude: 32.58,
            city: 'Kampala',
            trustedArea: true),
        secureBackend: false);
    final seen = <List<UserModel>>[];
    final subscription = controller.stream.listen(seen.add);
    await Future<void>.delayed(Duration.zero);
    repository.source.add([]);
    await Future<void>.delayed(Duration.zero);
    UserRepository.notifyProviderCreated();
    await Future<void>.delayed(Duration.zero);
    expect(repository.subscriptions, 2);
    const uid = '22222222-2222-4222-8222-222222222222';
    repository.source.add([
      UserModel.fromMap({
        'id': uid,
        'firebase_uid': uid,
        'role': 'provider',
        'full_name': 'New Provider',
        'email': 'provider@example.com',
        'location': 'Bukoto Ntinda Road',
        'service_country': 'UG',
        'service_cities': ['Kampala'],
        'is_approved': true,
        'is_blocked': false,
        'available': true,
        'verified': false,
      })
    ]);
    await Future<void>.delayed(Duration.zero);
    expect(seen.last.single.uid, uid);
    expect(UuidUtils.firebaseUidToUuid(seen.last.single.uid), uid);
    expect(seen.last.single.verified, isFalse);
    await subscription.cancel();
    UserRepository.notifyProviderCreated();
    await Future<void>.delayed(Duration.zero);
    expect(repository.subscriptions, 2);
    await controller.dispose();
    await repository.source.close();
  });
  test('IP locality improves ranking without pretending to know distance', () {
    final ranked = LocationService.sortProvidersByDistance(
        [
          provider('jinja', 'UG', areas: ['Jinja']),
          provider('kampala', 'UG', areas: ['Kampala']),
        ],
        null,
        approximateAreas: ['Kampala']);
    expect(ranked.first.uid, 'kampala');
    expect(ranked, hasLength(2));
  });
  test(
      'rural district remains usable alongside a named village and broader region',
      () {
    expect(
        DiscoveryPolicy.includes(
            provider('rural', 'UG', lat: null, lon: null, areas: ['Kabarole']),
            countryCode: 'UG',
            latitude: 0.6,
            longitude: 30.2,
            city: 'Village',
            district: 'Kabarole District',
            region: 'Western Region',
            trustedArea: true),
        isTrue);
    expect(DiscoveryPolicy.normalizeArea('Nairobi City'), 'nairobi');
  });
  test('blank service-country metadata does not erase an existing country', () {
    expect(
        UserModel.fromMap({'country_code': 'KE', 'service_country': ''})
            .countryCode,
        'KE');
  });
  test('a provider travelling in Kampala can keep a Nairobi operating base',
      () async {
    final base = await ProviderServiceArea.resolve('Nairobi',
        currentPosition: fix(0.3, 32.5),
        describe: (_) async => DetectionSignal(
            countryCode: 'UG',
            city: 'Kampala',
            source: DetectionSource.gps,
            confidence: 0.95,
            detectedAt: instant),
        locate: (_) async =>
            [Location(latitude: -1.28, longitude: 36.81, timestamp: instant)],
        reverse: (_, __) async => [const Placemark(isoCountryCode: 'KE')]);
    expect(base!.country, 'KE');
    expect(base.latitude, lessThan(0));
  });
  test('rural registration can use a matched district and current GPS base',
      () async {
    final base = await ProviderServiceArea.resolve('Village, Kabarole',
        currentPosition: fix(0.6, 30.2),
        describe: (_) async => DetectionSignal(
            countryCode: 'UG',
            region: 'Kabarole',
            source: DetectionSource.gps,
            confidence: 0.95,
            detectedAt: instant),
        locate: (_) async =>
            throw StateError('Must not require an indexed village'));
    expect(base!.country, 'UG');
    expect(base.latitude, 0.6);
  });
  test('expired cached country is not renewed by failed detection', () async {
    SharedPreferences.setMockInitialValues({
      'findipro_location_signal_v2': jsonEncode(DetectionSignal(
              countryCode: 'UG',
              source: DetectionSource.gps,
              confidence: 0.95,
              detectedAt: instant.subtract(const Duration(days: 2)))
          .toMap())
    });
    final geo = FakeLocation()..permission = LocationPermission.deniedForever;
    final service = CountryDetectionService.forTesting(
        locationService:
            LocationService.forTesting(platform: geo, clock: () => instant),
        clock: () => instant,
        localeCountry: () => null,
        client: MockClient((_) async => http.Response('{}', 503)));
    addTearDown(service.dispose);
    expect(
        (await service.detectCountry(forceRefresh: true)).countryCode, isEmpty);
  });
  test('coverage saving persists fields and reports an unmatched update',
      () async {
    Map<String, dynamic>? payload;
    final backend = mockBackend((request) async {
      if (request.url.path.endsWith('/providers')) {
        payload = jsonDecode(request.body) as Map<String, dynamic>;
        return jsonResponse([]);
      }
      return jsonResponse([]);
    });
    addTearDown(backend.dispose);
    await expectLater(
        UserRepository(client: backend).updateProviderBusinessProfile(
            uid: 'provider',
            fullName: 'Provider',
            phone: '',
            countryCode: 'KE',
            serviceRadiusKm: 30,
            serviceAreas: ['Westlands']),
        throwsStateError);
    expect(payload!['service_country'], 'KE');
    expect(payload!['service_radius_km'], 30);
    expect(payload!['service_cities'], ['Westlands']);
  });

  group('Global distance-ordered discovery scenarios', () {
    test('Test 1 & 3: nearby, regional, and cross-country providers sort nearest first', () {
      // Client in Kampala (0.3476, 32.5825)
      final clientPos = fix(0.3476, 32.5825);
      final nakawa = provider('nakawa', 'UG', lat: 0.3326, lon: 32.6130, plan: 'basic'); // ~3.8 km
      final kololo = provider('kololo', 'UG', lat: 0.3300, lon: 32.5880, plan: 'basic'); // ~2.0 km
      final entebbe = provider('entebbe', 'UG', lat: 0.0512, lon: 32.4637, plan: 'verified'); // ~35.5 km
      final jinja = provider('jinja', 'UG', lat: 0.4244, lon: 33.2041, plan: 'premium'); // ~69.6 km
      final gulu = provider('gulu', 'UG', lat: 2.7724, lon: 32.2881, plan: 'premium'); // ~271 km
      final nairobi = provider('nairobi', 'KE', lat: -1.2864, lon: 36.8172, plan: 'premium'); // ~505 km

      final ranked = LocationService.sortProvidersByDistance(
        [nairobi, gulu, nakawa, jinja, kololo, entebbe],
        clientPos,
      );
      expect(
        ranked.map((p) => p.uid).toList(),
        ['kololo', 'nakawa', 'entebbe', 'jinja', 'gulu', 'nairobi'],
      );
    });

    test('Test 2: client with no nearby providers still sees distant providers', () async {
      final repository = FakeRepository();
      final controller = ProviderDiscoveryController(
        repository: repository,
        context: const DiscoveryContext('UG', latitude: 0.3476, longitude: 32.5825),
        secureBackend: false,
      );
      final seen = <List<UserModel>>[];
      final sub = controller.stream.listen(seen.add);
      await Future<void>.delayed(Duration.zero);

      repository.source.add([
        provider('gulu', 'UG', lat: 2.7724, lon: 32.2881, radius: 10),
        provider('mbarara', 'UG', lat: -0.6072, lon: 30.6545, radius: 5),
        provider('nairobi', 'KE', lat: -1.2864, lon: 36.8172, radius: 15),
      ]);
      await Future<void>.delayed(Duration.zero);

      expect(seen.last.map((p) => p.uid).toSet(), {'gulu', 'mbarara', 'nairobi'});
      await sub.cancel();
      await controller.dispose();
      await repository.source.close();
    });

    test('Test 4: GPS permission denied falls back to saved client coordinates or default ordering', () {
      final near = provider('near', 'UG', lat: 0.3500, lon: 32.5850, rating: 3.0);
      final far = provider('far', 'UG', lat: 2.7724, lon: 32.2881, rating: 5.0);

      // Saved client coordinates used when live Position is null
      final withSavedCoords = LocationService.sortProvidersByDistance(
        [far, near],
        null,
        clientLatitude: 0.3476,
        clientLongitude: 32.5825,
      );
      expect(withSavedCoords.map((p) => p.uid).toList(), ['near', 'far']);

      // No usable coordinates at all: uses default ordering without inventing distances
      final withoutLocation = LocationService.sortProvidersByDistance(
        [near, far],
        null,
      );
      expect(withoutLocation.map((p) => p.uid).toList(), ['far', 'near']);
      expect(
        LocationService.distanceToProviderKm(near, clientLatitude: null, clientLongitude: null),
        isNull,
      );
    });

    test('Test 5: providers without valid coordinates appear after providers with distances', () {
      final clientPos = fix(0.3476, 32.5825);
      final noCoords = provider('no-coords', 'UG', lat: null, lon: null, rating: 5.0);
      final zeroCoords = provider('zero-coords', 'UG', lat: 0, lon: 0, rating: 4.5);
      final nanCoords = provider('nan-coords', 'UG', lat: double.nan, lon: 32.5, rating: 4.0);
      final far = provider('far', 'UG', lat: 2.7724, lon: 32.2881, rating: 2.0);
      final near = provider('near', 'UG', lat: 0.3500, lon: 32.5850, rating: 1.0);

      final ranked = LocationService.sortProvidersByDistance(
        [noCoords, zeroCoords, far, nanCoords, near],
        clientPos,
      );
      expect(ranked.sublist(0, 2).map((p) => p.uid).toList(), ['near', 'far']);
      expect(
        ranked.sublist(2).map((p) => p.uid).toList(),
        ['no-coords', 'zero-coords', 'nan-coords'],
      );
    });

    testWidgets('Test 5 UI: provider cards show formatted distance and omit Location unavailable',
        (tester) async {
      final search = TextEditingController();
      final location = TextEditingController();
      final scroll = ScrollController();
      await tester.binding.setSurfaceSize(const Size(1200, 1000));
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: MarketplacePage(
            providers: [
              provider('kampala-p', 'UG', lat: 0.3576, lon: 32.5825, location: 'Kampala'),
              provider('no-gps-p', 'UG', lat: null, lon: null, location: 'Gulu'),
            ],
            categories: const ['Plumbing'],
            selectedCategory: null,
            countryCode: '',
            locationLabel: 'Showing all providers',
            clientLatitude: 0.3476,
            clientLongitude: 32.5825,
            searchController: search,
            locationController: location,
            scrollController: scroll,
            loading: false,
            error: false,
            cached: false,
            hasMore: false,
            onSearch: (_) {},
            onLocationSearch: (_) {},
            onCountry: (_) {},
            onCategory: (_) {},
            onLocate: () {},
            onRetry: () {},
            onMore: () {},
            onProvider: (_) {},
          ),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.textContaining('km away'), findsOneWidget);
      expect(find.textContaining('Location unavailable'), findsNothing);
      expect(find.textContaining('Gulu'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      search.dispose();
      location.dispose();
      scroll.dispose();
      await tester.binding.setSurfaceSize(null);
    });

    test('Test 6 & 7: category filter and paginated RPC preserve global order without duplicates',
        () async {
      final allPages = [
        {
          'providers': [
            {
              'id': 'p1',
              'uid': 'p1',
              'role': 'provider',
              'full_name': 'Nearest Plumber',
              'category': 'Plumbing',
              'latitude': 0.35,
              'longitude': 32.58,
              'is_approved': true,
              'is_blocked': false,
              'available': true,
            },
            {
              'id': 'p2',
              'uid': 'p2',
              'role': 'provider',
              'full_name': 'Entebbe Plumber',
              'category': 'Plumbing',
              'latitude': 0.05,
              'longitude': 32.46,
              'is_approved': true,
              'is_blocked': false,
              'available': true,
            },
          ],
          'next_cursor': '35.0|p2',
        },
        {
          'providers': [
            // Duplicate p2 returned by transport should be deduplicated by controller
            {
              'id': 'p2',
              'uid': 'p2',
              'role': 'provider',
              'full_name': 'Entebbe Plumber',
              'category': 'Plumbing',
              'latitude': 0.05,
              'longitude': 32.46,
              'is_approved': true,
              'is_blocked': false,
              'available': true,
            },
            {
              'id': 'p3',
              'uid': 'p3',
              'role': 'provider',
              'full_name': 'Gulu Plumber',
              'category': 'Plumbing',
              'latitude': 2.77,
              'longitude': 32.28,
              'is_approved': true,
              'is_blocked': false,
              'available': true,
            },
            {
              'id': 'p4',
              'uid': 'p4',
              'role': 'provider',
              'full_name': 'Unlocated Plumber',
              'category': 'Plumbing',
              'latitude': null,
              'longitude': null,
              'is_approved': true,
              'is_blocked': false,
              'available': true,
            },
          ],
          'next_cursor': null,
        },
      ];
      var callCount = 0;
      final backend = mockBackend((request) async {
        expect(request.url.path, '/rest/v1/rpc/discover_providers');
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['p_category'], 'Plumbing');
        expect(body['p_all_countries'], isTrue);
        final page = allPages[callCount++];
        final rows = (page['providers'] as List).map((e) {
          final map = Map<String, dynamic>.from(e as Map);
          map['discovery_cursor'] = page['next_cursor'];
          return map;
        }).toList();
        return jsonResponse(rows);
      });
      addTearDown(backend.dispose);

      final controller = ProviderDiscoveryController(
        repository: UserRepository(client: backend),
        context: const DiscoveryContext('UG', latitude: 0.3476, longitude: 32.5825),
        category: 'Plumbing',
        pageSize: 2,
        secureBackend: true,
      );
      final seen = <List<UserModel>>[];
      final sub = controller.stream.listen(seen.add);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(seen.last.map((p) => p.uid).toList(), ['p1', 'p2']);
      expect(controller.hasMore, isTrue);

      await controller.ensureAllLoaded();
      await Future<void>.delayed(Duration.zero);
      expect(seen.last.map((p) => p.uid).toList(), ['p1', 'p2', 'p3', 'p4']);
      expect(controller.hasMore, isFalse);

      await sub.cancel();
      await controller.dispose();
    });

    test('Test 8: suspended, rejected, and unavailable providers remain hidden', () async {
      final repository = FakeRepository();
      final controller = ProviderDiscoveryController(
        repository: repository,
        context: const DiscoveryContext('UG', latitude: 0.3476, longitude: 32.5825),
        secureBackend: false,
      );
      final seen = <List<UserModel>>[];
      final sub = controller.stream.listen(seen.add);
      await Future<void>.delayed(Duration.zero);

      repository.source.add([
        provider('approved', 'UG', lat: 2.77, lon: 32.28),
        provider('suspended', 'UG', lat: 0.3476, lon: 32.5825, isBlocked: true),
        provider('rejected', 'UG', lat: 0.3476, lon: 32.5825, isApproved: false),
        provider('unavailable', 'UG', lat: 0.3476, lon: 32.5825, available: false),
      ]);
      await Future<void>.delayed(Duration.zero);

      expect(seen.last.map((p) => p.uid).toList(), ['approved']);
      await sub.cancel();
      await controller.dispose();
      await repository.source.close();
    });
  });
}
