import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../core/config/supabase_config.dart';
import '../core/config/backend_capabilities.dart';
import '../core/utils/uuid_utils.dart';
import '../models/user_model.dart';

class ProviderPage {
  final List<UserModel> providers;
  final String? nextCursor;
  const ProviderPage(this.providers, this.nextCursor);
}

class UserRepository {
  final SupabaseClient? _client;
  UserRepository({SupabaseClient? client}) : _client = client;
  SupabaseClient get _supabase => _client ?? SupabaseConfig.client;
  static int _cacheGeneration = 0;

  // In-memory cache for ultra-fast instant UI rendering (5-min TTL)
  static final Map<String, (UserModel?, DateTime)> _userCache = {};
  static (List<UserModel>, DateTime)? _providersCache;
  static final _providerChanges = StreamController<void>.broadcast();
  static Stream<void> get providerChanges => _providerChanges.stream;

  static void notifyProviderCreated() {
    invalidateCache();
    _providerChanges.add(null);
  }

  static void invalidateCache([String? uid]) {
    _cacheGeneration++;
    if (uid != null) {
      _userCache.remove(uid);
      _userCache.remove(UuidUtils.firebaseUidToUuid(uid));
    } else {
      _userCache.clear();
    }
    _providersCache = null;
  }

  Stream<UserModel?> watchUser(String uid) {
    final cacheGeneration = _cacheGeneration;
    final userUuid = UuidUtils.firebaseUidToUuid(uid);
    return _supabase
        .from('profiles')
        .stream(primaryKey: ['id'])
        .eq('id', userUuid)
        .asyncMap((rows) async {
          if (rows.isEmpty) return null;
          final profileRow = Map<String, dynamic>.from(rows.first);
          final authoritativeRole = (rows.first['role'] ?? '').toString();
          try {
            final prov = await _supabase
                .from('providers')
                .select()
                .or('id.eq.$userUuid,user_id.eq.$userUuid,firebase_uid.eq.$uid,uid.eq.$uid')
                .maybeSingle();
            if (prov != null) {
              profileRow.addAll(prov);
              if (authoritativeRole.isNotEmpty &&
                  authoritativeRole != 'customer') {
                profileRow['role'] = authoritativeRole;
              } else {
                profileRow['role'] = 'provider';
              }
            }
          } catch (_) {}
          final user = UserModel.fromMap(profileRow, uid);
          if (cacheGeneration == _cacheGeneration) {
            _userCache[uid] = (user, DateTime.now());
          }
          return user;
        })
        .handleError((error) {
          debugPrint('[UserRepository.watchUser]');
          return null;
        });
  }

  Future<UserModel?> getUser(String uid, {bool forceRefresh = false}) async {
    if (uid.trim().isEmpty) return null;
    final cacheGeneration = _cacheGeneration;
    // Check in-memory cache first (5-minute TTL)
    if (!forceRefresh && _userCache.containsKey(uid)) {
      final (cachedUser, cacheTime) = _userCache[uid]!;
      if (DateTime.now().difference(cacheTime).inMinutes < 5) {
        return cachedUser;
      }
    }

    final userUuid = UuidUtils.firebaseUidToUuid(uid);
    debugPrint('[UserRepository.getUser]');

    Map<String, dynamic>? mergedData;

    try {
      final profileRes = await _supabase
          .from('profiles')
          .select()
          .eq('id', userUuid)
          .maybeSingle();

      if (profileRes != null) {
        debugPrint('[UserRepository.getUser]');
        mergedData = Map<String, dynamic>.from(profileRes);
      } else {
        // Only search for the requested identity, never the current user's email.
        final fallbackRes = await _supabase
            .from('profiles')
            .select()
            .or('firebase_uid.eq.$uid,uid.eq.$uid')
            .maybeSingle();
        if (fallbackRes != null) {
          debugPrint('[UserRepository.getUser]');
          mergedData = Map<String, dynamic>.from(fallbackRes);
        }
      }
    } on PostgrestException {
      debugPrint('[UserRepository.getUser]');
    } catch (e) {
      debugPrint('[UserRepository.getUser]');
    }

    try {
      final providerRes = await _supabase
          .from('providers')
          .select()
          .or('id.eq.$userUuid,user_id.eq.$userUuid,firebase_uid.eq.$uid,uid.eq.$uid')
          .maybeSingle();

      if (providerRes != null) {
        debugPrint('[UserRepository.getUser]');
        if (mergedData != null) {
          final authoritativeRole = (mergedData['role'] ?? '').toString();
          mergedData.addAll(providerRes);
          if (authoritativeRole.isNotEmpty && authoritativeRole != 'customer') {
            mergedData['role'] = authoritativeRole;
          } else {
            mergedData['role'] = 'provider';
          }
        } else {
          mergedData = Map<String, dynamic>.from(providerRes);
          mergedData['role'] = 'provider';
        }
      }
    } catch (e) {
      debugPrint('[UserRepository.getUser]');
    }

    if (mergedData != null) {
      final user = UserModel.fromMap(mergedData, uid);
      if (cacheGeneration == _cacheGeneration) {
        _userCache[uid] = (user, DateTime.now());
      }
      return user;
    }

    if (BackendCapabilities.secureBackend) {
      final publicProfile =
          await _supabase.rpc('get_public_profile', params: {'p_uid': uid});
      if (publicProfile is Map) {
        return UserModel.fromMap(Map<String, dynamic>.from(publicProfile), uid);
      }
    }
    // Do not cache transient errors as missing accounts.
    return null;
  }

  Stream<List<UserModel>> getProvidersStream(
      {bool forceRefresh = false}) async* {
    if (BackendCapabilities.secureBackend) {
      yield (await getProvidersPage()).providers;
      return;
    }
    yield await getApprovedProviders(forceRefresh: forceRefresh);
    final updates = StreamController<List<UserModel>>();
    List<Map<String, dynamic>>? profileRows, providerRows;
    bool active = true;
    void emit() {
      if (!active || profileRows == null || providerRows == null) return;
      final lookup = <String, Map<String, dynamic>>{};
      for (final row in providerRows!) {
        for (final key in ['id', 'user_id', 'firebase_uid', 'uid']) {
          final id = row[key]?.toString();
          if (id != null && id.isNotEmpty) lookup[id] = row;
        }
      }
      final result = <UserModel>[];
      for (final row in profileRows!) {
        if (!_allowsDiscovery(row)) continue;
        final id = (row['firebase_uid'] ?? row['uid'] ?? row['id']).toString();
        final metadata = lookup[row['id']?.toString()] ?? lookup[id];
        final merged = <String, dynamic>{
          ...row,
          if (metadata != null) ...metadata,
          'uid': id,
          'role': 'provider'
        };
        final provider = UserModel.fromMap(merged, id);
        if (isPublicProvider(provider)) result.add(provider);
      }
      updates.add(result);
    }

    void onError(Object error, StackTrace stack) {
      if (active) updates.addError(error, stack);
    }

    // Listen to coverage/availability metadata too, not only profile changes.
    final profiles = _supabase
        .from('profiles')
        .stream(primaryKey: ['id'])
        .eq('role', 'provider')
        .listen((rows) {
          profileRows = rows;
          emit();
        }, onError: onError);
    final providers =
        _supabase.from('providers').stream(primaryKey: ['id']).listen((rows) {
      providerRows = rows;
      emit();
    }, onError: onError);
    try {
      yield* updates.stream;
    } finally {
      active = false;
      await profiles.cancel();
      await providers.cancel();
      unawaited(updates.close());
    }
  }

  Future<List<UserModel>> getApprovedProviders(
      {bool forceRefresh = false}) async {
    if (BackendCapabilities.secureBackend) {
      return (await getProvidersPage()).providers;
    }
    final cacheGeneration = _cacheGeneration;
    // Check in-memory cache (5-minute TTL)
    if (!forceRefresh && _providersCache != null) {
      final (cachedList, cacheTime) = _providersCache!;
      if (DateTime.now().difference(cacheTime).inMinutes < 5) {
        return cachedList;
      }
    }

    debugPrint(
        '>>> [UserRepository.getApprovedProviders] Fetching approved providers in bulk from Supabase...');

    // Bulk fetch providers metadata map first
    final Map<String, Map<String, dynamic>> providerLookup = {};
    try {
      final provRes = await _supabase.from('providers').select();
      for (final p in (provRes as List)) {
        final pMap = Map<String, dynamic>.from(p as Map<String, dynamic>);
        for (final k in ['id', 'user_id', 'firebase_uid', 'uid']) {
          final val = (pMap[k] ?? '').toString();
          if (val.isNotEmpty) providerLookup[val] = pMap;
        }
      }
    } catch (e) {
      debugPrint('[UserRepository.getApprovedProviders]');
    }

    // Query profiles table for role = 'provider'
    try {
      final res =
          await _supabase.from('profiles').select().eq('role', 'provider');
      if (res.isNotEmpty) {
        debugPrint('[UserRepository.getApprovedProviders]');
        final List<UserModel> list = [];
        for (final row in (res as List)) {
          final map = Map<String, dynamic>.from(row as Map<String, dynamic>);
          final uuid = (map['id'] ?? '').toString();
          final uid = (map['firebase_uid'] ?? map['uid'] ?? uuid).toString();

          // In-memory O(1) join instead of sequential network calls
          final prov = providerLookup[uuid] ?? providerLookup[uid];
          if (prov != null) {
            map.addAll(prov);
            map['role'] = 'provider';
          }
          final provider = UserModel.fromMap(map, uid);
          if (isPublicProvider(provider) && _allowsDiscovery(row)) {
            list.add(provider);
          }
        }
        if (cacheGeneration == _cacheGeneration) {
          _providersCache = (list, DateTime.now());
        }
        return list;
      }
    } on PostgrestException {
      debugPrint('[UserRepository.getApprovedProviders]');
    } catch (e) {
      debugPrint('[UserRepository.getApprovedProviders]');
    }

    // Fallback: Query providers table directly if profiles returned empty
    if (providerLookup.isNotEmpty) {
      final list = providerLookup.values
          .toSet()
          .where(_allowsDiscovery)
          .map((pMap) {
            final copy = Map<String, dynamic>.from(pMap);
            copy['role'] = 'provider';
            return UserModel.fromMap(copy);
          })
          .where(isPublicProvider)
          .toList();
      if (cacheGeneration == _cacheGeneration) {
        _providersCache = (list, DateTime.now());
      }
      return list;
    }

    // 3. Try querying businesses joined/associated
    try {
      final res = await _supabase.from('businesses').select();
      if (res.isNotEmpty) {
        debugPrint('[UserRepository.getApprovedProviders]');
        return (res as List)
            .where((row) => _allowsDiscovery(Map<String, dynamic>.from(row)))
            .map((row) {
              final map =
                  Map<String, dynamic>.from(row as Map<String, dynamic>);
              map['role'] = 'provider';
              return UserModel.fromMap(map);
            })
            .where(isPublicProvider)
            .toList();
      }
    } catch (e) {
      debugPrint('[UserRepository.getApprovedProviders]');
    }

    return [];
  }

  static bool isPublicProvider(UserModel user) =>
      user.isProvider && user.isApproved && !user.isBlocked && user.available;

  Future<ProviderPage> getProvidersPage(
      {String countryCode = 'UG',
      String? afterId,
      int limit = 50,
      double? latitude,
      double? longitude,
      String? category,
      bool marketplace = false,
      bool restrictToCountry = false,
      String? city,
      String? region,
      String? district,
      String? neighborhood}) async {
    if (limit < 1 || limit > 100) {
      throw ArgumentError('Page size must be between 1 and 100.');
    }
    if (marketplace) {
      final result = Map<String, dynamic>.from(
          await _supabase.rpc('marketplace_discovery', params: {
        'p_country': countryCode.trim().toUpperCase(),
        'p_after': afterId,
        'p_limit': limit,
        'p_lat': latitude,
        'p_lng': longitude,
        'p_city': city,
        'p_region': region,
        'p_district': district,
        'p_neighborhood': neighborhood,
        'p_category': category,
        'p_all_countries': !restrictToCountry,
      }));
      if (result['discovery_enabled'] != true) {
        throw StateError(
            'Discovery is paused for this country. ${result['message'] ?? ''}');
      }
      return ProviderPage(
          (result['providers'] as List)
              .map((r) => UserModel.fromMap(Map<String, dynamic>.from(r)))
              .toList(),
          result['next_cursor']);
    }
    final result = await _supabase.rpc('discover_providers', params: {
      'p_country': countryCode.trim().toUpperCase(),
      'p_after_id': afterId ?? '',
      'p_limit': limit,
      'p_latitude': latitude,
      'p_longitude': longitude,
      'p_category': category,
      'p_all_countries': !restrictToCountry,
    });
    final rows =
        (result as List).map((r) => Map<String, dynamic>.from(r)).toList();
    return ProviderPage(
        rows.map(UserModel.fromMap).toList(),
        rows.length == limit
            ? (rows.last['discovery_cursor'] ?? rows.last['id'])?.toString()
            : null);
  }

  /// Reads the saved client location from `public.locations` if available.
  Future<({String? address, double? latitude, double? longitude})?>
      getSavedClientLocation(String uid) async {
    if (uid.trim().isEmpty) return null;
    final userUuid =
        UuidUtils.isValidUuid(uid) ? uid : UuidUtils.firebaseUidToUuid(uid);
    try {
      final res = await _supabase
          .from('locations')
          .select('address, latitude, longitude')
          .eq('user_id', userUuid)
          .maybeSingle();
      if (res == null) return null;
      final address = res['address']?.toString().trim();
      final lat = (res['latitude'] as num?)?.toDouble();
      final lng = (res['longitude'] as num?)?.toDouble();
      if ((address == null || address.isEmpty) &&
          (lat == null || lng == null)) {
        return null;
      }
      return (
        address: (address == null || address.isEmpty) ? null : address,
        latitude: lat,
        longitude: lng,
      );
    } catch (_) {
      return null;
    }
  }

  static bool _allowsDiscovery(Map<String, dynamic> row) =>
      row['is_approved'] != false &&
      row['isApproved'] != false &&
      row['is_blocked'] != true &&
      row['isBlocked'] != true &&
      row['role'] != 'deleted';

  Future<void> createClient({
    required String uid,
    required String name,
    required String email,
    required String phone,
    String? photoUrl,
  }) async {
    final userUuid = UuidUtils.firebaseUidToUuid(uid);
    debugPrint('[UserRepository.createClient]');

    final profileData = {
      'id': userUuid,
      'firebase_uid': uid,
      'full_name': name.trim(),
      'email': email.trim(),
      'phone': phone.trim(),
      'avatar_url': photoUrl,
      'role': 'customer',
      'created_at': DateTime.now().toUtc().toIso8601String(),
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    };

    debugPrint('[UserRepository.createClient]');

    try {
      await _supabase.from('profiles').upsert(profileData).select();
      debugPrint('[UserRepository.createClient]');
    } on PostgrestException {
      debugPrint('[UserRepository.createClient]');
    } catch (e) {
      debugPrint('[UserRepository.createClient]');
    }
  }

  static void _validateCoverage(
      String? country, double? radius, List<String>? areas) {
    if (country != null &&
        !RegExp(r'^[A-Z]{2}$').hasMatch(country.trim().toUpperCase())) {
      throw ArgumentError('Invalid service country.');
    }
    if (radius != null && (!radius.isFinite || radius < 1 || radius > 500)) {
      throw ArgumentError('Service radius must be between 1 and 500 km.');
    }
    if (areas != null &&
        (areas.length > 50 ||
            areas.any((a) => a.trim().isEmpty || a.length > 100))) {
      throw ArgumentError(
          'Enter up to 50 service areas, each under 100 characters.');
    }
  }

  Future<void> createProvider({
    required String uid,
    required String name,
    required String email,
    required String phone,
    required String category,
    required String location,
    required int yearsExperience,
    String? about,
    required String bio,
    required List<String> skills,
    required String priceRange,
    required bool available,
    required double? latitude,
    required double? longitude,
    String? photoUrl,
    String? businessName,
    String? countryCode,
    double? serviceRadiusKm,
    List<String>? serviceAreas,
  }) async {
    _validateCoverage(countryCode, serviceRadiusKm, serviceAreas);
    final userUuid = UuidUtils.firebaseUidToUuid(uid);
    debugPrint('[UserRepository.createProvider]');

    final profileData = {
      'id': userUuid,
      'firebase_uid': uid,
      'full_name': name.trim(),
      'email': email.trim(),
      'phone': phone.trim(),
      'avatar_url': photoUrl,
      'role': 'provider',
      if (countryCode != null) 'country_code': countryCode.trim().toUpperCase(),
      'plan': 'premium',
      'verified': false,
      'is_verified': false,
      'premium': true,
      'is_premium': true,
      'verification_status': 'unverified',
      'subscription_status': 'active',
      'created_at': DateTime.now().toUtc().toIso8601String(),
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    };

    debugPrint('[UserRepository.createProvider]');

    try {
      await _supabase.from('profiles').upsert(profileData).select();
      debugPrint('[UserRepository.createProvider]');
    } on PostgrestException {
      debugPrint('[UserRepository.createProvider]');
    } catch (e) {
      debugPrint('[UserRepository.createProvider]');
    }

    final providerData = {
      'id': userUuid,
      'user_id': userUuid,
      'firebase_uid': uid,
      'uid': uid,
      'full_name': name.trim(),
      'email': email.trim(),
      'phone': phone.trim(),
      'role': 'provider',
      'category': category,
      'location': location,
      'about': about,
      'years_experience': yearsExperience,
      'bio': bio,
      'skills': skills,
      'price_range': priceRange,
      'available': available,
      if (countryCode != null)
        'service_country': countryCode.trim().toUpperCase(),
      if (countryCode != null) 'country_code': countryCode.trim().toUpperCase(),
      if (serviceRadiusKm != null) 'service_radius_km': serviceRadiusKm,
      if (serviceAreas != null) 'service_cities': serviceAreas,
      'latitude': latitude,
      'longitude': longitude,
      'avatar_url': photoUrl,
      'business_name': businessName,
      'rating': 0,
      'review_count': 0,
      'plan': 'premium',
      'verified': false,
      'is_verified': false,
      'premium': true,
      'is_premium': true,
      'verification_status': 'unverified',
      'subscription_status': 'active',
      'is_blocked': false,
      'is_admin': false,
      'is_approved': true,
      'images': <String>[],
      'created_at': DateTime.now().toUtc().toIso8601String(),
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    };

    try {
      await _supabase.from('providers').upsert(providerData).select();
      debugPrint('[UserRepository.createProvider]');
    } catch (e) {
      debugPrint('[UserRepository.createProvider]');
      rethrow;
    }
    invalidateCache();
  }

  Future<void> updateProfile({
    required String uid,
    required String fullName,
    required String phone,
    String? location,
    String? avatarUrl,
    double? latitude,
    double? longitude,
  }) async {
    final userUuid = UuidUtils.firebaseUidToUuid(uid);
    debugPrint('[UserRepository.updateProfile]');

    final profilePayload = {
      'full_name': fullName,
      'phone': phone,
      if (avatarUrl != null) 'avatar_url': avatarUrl,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    };

    debugPrint('[UserRepository.updateProfile]');

    try {
      await _supabase
          .from('profiles')
          .update(profilePayload)
          .eq('id', userUuid);
      debugPrint(
          '>>> [UserRepository.updateProfile] Supabase profiles update SUCCESS');

      if (avatarUrl != null || fullName.isNotEmpty || phone.isNotEmpty) {
        try {
          final providerSyncPayload = {
            'full_name': fullName,
            'phone': phone,
            if (avatarUrl != null) 'avatar_url': avatarUrl,
            'updated_at': DateTime.now().toUtc().toIso8601String(),
          };
          await _supabase.from('providers').update(providerSyncPayload).or(
              'id.eq.$userUuid,user_id.eq.$userUuid,firebase_uid.eq.$uid,uid.eq.$uid');
          debugPrint(
              '>>> [UserRepository.updateProfile] Supabase providers sync SUCCESS');
        } catch (e) {
          debugPrint('[UserRepository.updateProfile]');
        }
      }
    } on PostgrestException {
      debugPrint('[UserRepository.updateProfile]');
      try {
        await _supabase
            .from('profiles')
            .update(profilePayload)
            .eq('id', userUuid);
      } catch (_) {}
    } catch (e) {
      debugPrint('[UserRepository.updateProfile]');
      rethrow;
    }

    if (location != null && location.isNotEmpty) {
      try {
        await _supabase.from('locations').upsert({
          'user_id': userUuid,
          'address': location,
          if (latitude != null) 'latitude': latitude,
          if (longitude != null) 'longitude': longitude,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        });
      } catch (_) {}
    }
  }

  Future<void> updateUser(String uid, Map<String, dynamic> data) async {
    final userUuid =
        UuidUtils.isValidUuid(uid) ? uid : UuidUtils.firebaseUidToUuid(uid);
    debugPrint('[UserRepository.updateUser]');

    // Invalidate caches immediately
    _userCache.remove(uid);
    _userCache.remove(userUuid);
    _providersCache = null;

    final nowIso = DateTime.now().toUtc().toIso8601String();

    // Extract only valid profile fields
    final profilePayload = <String, dynamic>{
      'updated_at': nowIso,
    };
    if (data.containsKey('name')) profilePayload['full_name'] = data['name'];
    if (data.containsKey('full_name')) {
      profilePayload['full_name'] = data['full_name'];
    }
    if (data.containsKey('display_name')) {
      profilePayload['full_name'] = data['display_name'];
    }
    if (data.containsKey('phone')) profilePayload['phone'] = data['phone'];
    if (data.containsKey('email')) profilePayload['email'] = data['email'];
    if (data.containsKey('avatar_url')) {
      profilePayload['avatar_url'] = data['avatar_url'];
    }
    if (data.containsKey('photo_url')) {
      profilePayload['avatar_url'] = data['photo_url'];
    }
    if (data.containsKey('photoUrl')) {
      profilePayload['avatar_url'] = data['photoUrl'];
    }
    if (data.containsKey('role')) profilePayload['role'] = data['role'];

    try {
      await _supabase
          .from('profiles')
          .update(profilePayload)
          .or('id.eq.$userUuid,firebase_uid.eq.$uid,uid.eq.$uid');
      debugPrint(
          '>>> [UserRepository.updateUser] Supabase profiles update SUCCESS');
    } on PostgrestException {
      debugPrint('[UserRepository.updateUser]');
    } catch (e) {
      debugPrint('[UserRepository.updateUser]');
    }

    // Try updating images on profiles in a safe isolated try-catch
    if (data.containsKey('images') || data.containsKey('portfolio_images')) {
      final imgList = data['portfolio_images'] ?? data['images'];
      try {
        await _supabase
            .from('profiles')
            .update({'portfolio_images': imgList}).or(
                'id.eq.$userUuid,firebase_uid.eq.$uid,uid.eq.$uid');
      } catch (_) {
        try {
          await _supabase.from('profiles').update({'images': imgList}).or(
              'id.eq.$userUuid,firebase_uid.eq.$uid,uid.eq.$uid');
        } catch (_) {}
      }
    }

    // Update providers table
    try {
      final provData = Map<String, dynamic>.from(data);
      provData['updated_at'] = nowIso;
      await _supabase.from('providers').update(provData).or(
          'id.eq.$userUuid,user_id.eq.$userUuid,firebase_uid.eq.$uid,uid.eq.$uid');
      debugPrint(
          '>>> [UserRepository.updateUser] Supabase providers update SUCCESS');
    } catch (e) {
      debugPrint('[UserRepository.updateUser]');
      if (data.containsKey('images') || data.containsKey('portfolio_images')) {
        final imgList = data['portfolio_images'] ?? data['images'];
        try {
          await _supabase.from('providers').update({
            'portfolio_images': imgList,
            'updated_at': nowIso
          }).or(
              'id.eq.$userUuid,user_id.eq.$userUuid,firebase_uid.eq.$uid,uid.eq.$uid');
        } catch (_) {
          try {
            await _supabase.from('providers').update({
              'images': imgList,
              'updated_at': nowIso
            }).or(
                'id.eq.$userUuid,user_id.eq.$userUuid,firebase_uid.eq.$uid,uid.eq.$uid');
          } catch (_) {}
        }
      }
    }
  }

  Future<void> addPortfolioImage(String uid, String imageUrl) async {
    final userUuid =
        UuidUtils.isValidUuid(uid) ? uid : UuidUtils.firebaseUidToUuid(uid);
    debugPrint('[UserRepository.addPortfolioImage]');

    // 1. Fetch current image list
    List<String> currentImages = [];
    try {
      final provRes = await _supabase
          .from('providers')
          .select('portfolio_images, images')
          .or('id.eq.$userUuid,user_id.eq.$userUuid,firebase_uid.eq.$uid,uid.eq.$uid')
          .maybeSingle();
      if (provRes != null) {
        final raw = provRes['portfolio_images'] ?? provRes['images'];
        if (raw is List) {
          currentImages = raw
              .map((e) => e?.toString().trim() ?? '')
              .where((s) => s.startsWith('http'))
              .toList();
        }
      }
    } catch (e) {
      debugPrint('[UserRepository.addPortfolioImage]');
    }

    if (currentImages.isEmpty) {
      final user = await getUser(uid, forceRefresh: true);
      if (user != null && user.images.isNotEmpty) {
        currentImages = List<String>.from(user.images);
      }
    }

    if (!currentImages.contains(imageUrl)) {
      currentImages.add(imageUrl);
    }

    bool updated = false;

    // 2. Try updating providers table with portfolio_images
    try {
      final res = await _supabase
          .from('providers')
          .update({
            'portfolio_images': currentImages,
            'updated_at': DateTime.now().toUtc().toIso8601String(),
          })
          .or('id.eq.$userUuid,user_id.eq.$userUuid,firebase_uid.eq.$uid,uid.eq.$uid')
          .select();
      if ((res as List).isNotEmpty) {
        updated = true;
        debugPrint(
            '>>> [UserRepository.addPortfolioImage] providers.portfolio_images updated SUCCESS');
      }
    } catch (e) {
      debugPrint('[UserRepository.addPortfolioImage]');
    }

    // 3. Try updating providers table with images column (for schemas using images)
    try {
      final res = await _supabase
          .from('providers')
          .update({
            'images': currentImages,
            'updated_at': DateTime.now().toUtc().toIso8601String(),
          })
          .or('id.eq.$userUuid,user_id.eq.$userUuid,firebase_uid.eq.$uid,uid.eq.$uid')
          .select();
      if ((res as List).isNotEmpty) {
        updated = true;
        debugPrint(
            '>>> [UserRepository.addPortfolioImage] providers.images updated SUCCESS');
      }
    } catch (e) {
      debugPrint('[UserRepository.addPortfolioImage]');
    }

    // 4. If no providers row existed, upsert it now
    if (!updated) {
      try {
        final currentUser = await getUser(uid, forceRefresh: true);
        await _supabase.from('providers').upsert({
          'id': userUuid,
          'user_id': userUuid,
          'firebase_uid': uid,
          'uid': uid,
          'full_name': currentUser?.name ?? '',
          'email': currentUser?.email ?? '',
          'phone': currentUser?.phone ?? '',
          'category': currentUser?.category ?? 'General',
          'role': 'provider',
          'portfolio_images': currentImages,
          'images': currentImages,
          'is_approved': true,
          'available': true,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        }).select();
        updated = true;
        debugPrint(
            '>>> [UserRepository.addPortfolioImage] providers row created with portfolio image!');
      } catch (e) {
        debugPrint('[UserRepository.addPortfolioImage]');
      }
    }

    // 5. Also sync to profiles table (best-effort)
    try {
      await _supabase
          .from('profiles')
          .update({'portfolio_images': currentImages}).or(
              'id.eq.$userUuid,firebase_uid.eq.$uid,uid.eq.$uid');
    } catch (_) {
      try {
        await _supabase.from('profiles').update({'images': currentImages}).or(
            'id.eq.$userUuid,firebase_uid.eq.$uid,uid.eq.$uid');
      } catch (_) {}
    }

    _userCache.remove(uid);
    _userCache.remove(userUuid);
    _providersCache = null;

    if (!updated) {
      throw Exception(
          'Could not update provider portfolio in database. Please check your connection.');
    }
  }

  Future<void> removePortfolioImage(String uid, String imageUrl) async {
    final userUuid =
        UuidUtils.isValidUuid(uid) ? uid : UuidUtils.firebaseUidToUuid(uid);
    debugPrint('[UserRepository.removePortfolioImage]');

    List<String> currentImages = [];
    try {
      final provRes = await _supabase
          .from('providers')
          .select('portfolio_images, images')
          .or('id.eq.$userUuid,user_id.eq.$userUuid,firebase_uid.eq.$uid,uid.eq.$uid')
          .maybeSingle();
      if (provRes != null) {
        final raw = provRes['portfolio_images'] ?? provRes['images'];
        if (raw is List) {
          currentImages = raw
              .map((e) => e?.toString().trim() ?? '')
              .where((s) => s.startsWith('http'))
              .toList();
        }
      }
    } catch (e) {
      debugPrint('[UserRepository.removePortfolioImage]');
    }

    if (currentImages.isEmpty) {
      final user = await getUser(uid, forceRefresh: true);
      if (user != null) {
        currentImages = List<String>.from(user.images);
      }
    }

    currentImages.removeWhere((img) => img == imageUrl);

    try {
      await _supabase.from('providers').update({
        'portfolio_images': currentImages,
        'images': currentImages,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      }).or(
          'id.eq.$userUuid,user_id.eq.$userUuid,firebase_uid.eq.$uid,uid.eq.$uid');
    } catch (_) {
      try {
        await _supabase.from('providers').update({
          'portfolio_images': currentImages,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        }).or(
            'id.eq.$userUuid,user_id.eq.$userUuid,firebase_uid.eq.$uid,uid.eq.$uid');
      } catch (_) {}
    }

    try {
      await _supabase
          .from('profiles')
          .update({'portfolio_images': currentImages}).or(
              'id.eq.$userUuid,firebase_uid.eq.$uid,uid.eq.$uid');
    } catch (_) {
      try {
        await _supabase.from('profiles').update({'images': currentImages}).or(
            'id.eq.$userUuid,firebase_uid.eq.$uid,uid.eq.$uid');
      } catch (_) {}
    }

    _userCache.remove(uid);
    _userCache.remove(userUuid);
    _providersCache = null;
  }

  /// Deactivates or anonymizes a user account safely according to Supabase foreign-key architecture.
  Future<void> deactivateOrDeleteAccount(String uid) async {
    if (uid.trim().isEmpty) {
      throw ArgumentError('Account identity is required.');
    }
    final userUuid =
        UuidUtils.isValidUuid(uid) ? uid : UuidUtils.firebaseUidToUuid(uid);
    final nowIso = DateTime.now().toUtc().toIso8601String();
    debugPrint('[UserRepository.deactivateOrDeleteAccount]');

    // 1. Anonymize/deactivate profiles row
    final anonymizedProfile = {
      'full_name': 'Deleted User',
      'email': '',
      'phone': '',
      'avatar_url': null,
      'role': 'deleted',
      'updated_at': nowIso,
    };
    final profiles = await _supabase
        .from('profiles')
        .update(anonymizedProfile)
        .eq('id', userUuid)
        .select('id');
    if (profiles.isEmpty) {
      throw StateError(
          'Account cleanup could not be confirmed. Please try again.');
    }
    invalidateCache();

    // 2. Deactivate provider record if exists
    final deactivatedProvider = {
      'available': false,
      'is_approved': false,
      'is_blocked': true,
      'business_name': 'Closed Provider',
      'about': null,
      'bio': null,
      'skills': <String>[],
      'images': <String>[],
      'portfolio_images': <String>[],
      'updated_at': nowIso,
    };
    await _supabase.from('providers').update(deactivatedProvider).or(
        'id.eq.$userUuid,user_id.eq.$userUuid,firebase_uid.eq.$uid,uid.eq.$uid');
    debugPrint(
        '>>> [UserRepository.deactivateOrDeleteAccount] providers deactivation SUCCESS');

    // 3. Remove location entry
    await _supabase.from('locations').delete().eq('user_id', userUuid);
    debugPrint(
        '>>> [UserRepository.deactivateOrDeleteAccount] locations removal SUCCESS');
  }

  /// Updates a provider's complete business profile across `profiles`, `providers`, and `locations`.
  Future<void> updateProviderBusinessProfile({
    required String uid,
    required String fullName,
    required String phone,
    String? email,
    String? businessName,
    String? category,
    String? location,
    double? latitude,
    double? longitude,
    String? about,
    String? bio,
    List<String>? skills,
    int? yearsExperience,
    String? priceRange,
    bool? available,
    String? avatarUrl,
    String? countryCode,
    double? serviceRadiusKm,
    List<String>? serviceAreas,
  }) async {
    _validateCoverage(countryCode, serviceRadiusKm, serviceAreas);
    final userUuid =
        UuidUtils.isValidUuid(uid) ? uid : UuidUtils.firebaseUidToUuid(uid);
    final nowIso = DateTime.now().toUtc().toIso8601String();
    debugPrint('[UserRepository.updateProviderBusinessProfile]');

    _userCache.remove(uid);
    _userCache.remove(userUuid);
    _providersCache = null;

    // 1. Sync to public.profiles
    final profilePayload = <String, dynamic>{
      'full_name': fullName.trim(),
      'phone': phone.trim(),
      if (email != null && email.isNotEmpty) 'email': email.trim(),
      if (avatarUrl != null) 'avatar_url': avatarUrl,
      'updated_at': nowIso,
    };
    try {
      await _supabase
          .from('profiles')
          .update(profilePayload)
          .eq('id', userUuid);
      debugPrint(
          '>>> [UserRepository.updateProviderBusinessProfile] profiles update SUCCESS');
    } catch (e) {
      debugPrint('[UserRepository.updateProviderBusinessProfile]');
    }

    // 2. Sync to public.providers
    final providerPayload = <String, dynamic>{
      'full_name': fullName.trim(),
      'phone': phone.trim(),
      if (email != null && email.isNotEmpty) 'email': email.trim(),
      if (businessName != null) 'business_name': businessName.trim(),
      if (category != null) 'category': category.trim(),
      if (location != null) 'location': location.trim(),
      if (latitude != null) 'latitude': latitude,
      if (longitude != null) 'longitude': longitude,
      if (about != null) 'about': about.trim(),
      if (bio != null) 'bio': bio.trim(),
      if (skills != null) 'skills': skills,
      if (yearsExperience != null) 'years_experience': yearsExperience,
      if (priceRange != null) 'price_range': priceRange.trim(),
      if (available != null) 'available': available,
      if (countryCode != null) 'country_code': countryCode.trim().toUpperCase(),
      if (countryCode != null)
        'service_country': countryCode.trim().toUpperCase(),
      if (serviceRadiusKm != null) 'service_radius_km': serviceRadiusKm,
      if (serviceAreas != null) 'service_cities': serviceAreas,
      if (avatarUrl != null) 'avatar_url': avatarUrl,
      'updated_at': nowIso,
    };
    try {
      final updated = await _supabase
          .from('providers')
          .update(providerPayload)
          .or('id.eq.$userUuid,user_id.eq.$userUuid,firebase_uid.eq.$uid,uid.eq.$uid')
          .select('id');
      if (updated.isEmpty) {
        throw StateError('Provider service area could not be saved.');
      }
      debugPrint(
          '>>> [UserRepository.updateProviderBusinessProfile] providers update SUCCESS');
    } catch (e) {
      debugPrint('[UserRepository.updateProviderBusinessProfile]');
      rethrow;
    }
    invalidateCache();

    // 3. Sync to public.locations
    if (location != null && location.isNotEmpty) {
      final locPayload = <String, dynamic>{
        'user_id': userUuid,
        'address': location.trim(),
        if (latitude != null) 'latitude': latitude,
        if (longitude != null) 'longitude': longitude,
        'updated_at': nowIso,
      };
      try {
        await _supabase.from('locations').upsert(locPayload);
        debugPrint(
            '>>> [UserRepository.updateProviderBusinessProfile] locations upsert SUCCESS');
      } catch (e) {
        debugPrint('[UserRepository.updateProviderBusinessProfile]');
      }
    }
  }
}
