import 'dart:math' as math;
import 'package:geolocator/geolocator.dart';
import '../models/user_model.dart';
import 'analytics_service.dart';

class LocationService {
  static final LocationService _instance = LocationService._();
  factory LocationService() => _instance;
  LocationService._()
      : _platform = GeolocatorPlatform.instance,
        _clock = DateTime.now,
        _trackAnalytics = true;
  LocationService.forTesting(
      {required GeolocatorPlatform platform, DateTime Function()? clock})
      : _platform = platform,
        _clock = clock ?? DateTime.now,
        _trackAnalytics = false;
  final GeolocatorPlatform _platform;
  final DateTime Function() _clock;
  final bool _trackAnalytics;
  Position? _cachedPosition;
  Future<Position?>? _pending;
  bool _permissionRequested = false;
  static const maxPositionAge = Duration(minutes: 5);
  static const maxAccuracyMeters = 5000.0;
  static bool usable(Position? p, {DateTime? now}) {
    if (p == null) return false;
    final age = (now ?? DateTime.now()).difference(p.timestamp);
    return p.latitude.isFinite &&
        p.longitude.isFinite &&
        p.latitude.abs() <= 90 &&
        p.longitude.abs() <= 180 &&
        p.accuracy.isFinite &&
        p.accuracy >= 0 &&
        p.accuracy <= maxAccuracyMeters &&
        !age.isNegative &&
        age <= maxPositionAge;
  }

  Future<Position?> getCurrentLocation(
          {bool forceRefresh = false,
          bool requestPermission = true,
          bool promptAgain = false}) =>
      _pending ??= _fetch(forceRefresh, requestPermission, promptAgain)
          .whenComplete(() => _pending = null);
  Future<Position?> _fetch(
      bool forceRefresh, bool requestPermission, bool promptAgain) async {
    try {
      if (!await _platform.isLocationServiceEnabled()) {
        _cachedPosition = null;
        return null;
      }
      var permission = await _platform.checkPermission();
      if (permission == LocationPermission.denied &&
          requestPermission &&
          (!_permissionRequested || promptAgain)) {
        _permissionRequested = true;
        permission = await _platform.requestPermission();
        if (_trackAnalytics) {
          final status = (permission == LocationPermission.always ||
                  permission == LocationPermission.whileInUse)
              ? 'granted'
              : (permission == LocationPermission.deniedForever
                  ? 'denied_forever'
                  : 'denied');
          AnalyticsService().logLocationPermission(status: status);
        }
      }
      if (permission != LocationPermission.always &&
          permission != LocationPermission.whileInUse) {
        _cachedPosition = null;
        return null;
      }
      if (!forceRefresh && usable(_cachedPosition, now: _clock())) {
        return _cachedPosition;
      }
      Position? lastKnown;
      try {
        lastKnown = await _platform.getLastKnownPosition();
      } catch (_) {}
      try {
        final fresh = await _platform
            .getCurrentPosition(
                locationSettings: const LocationSettings(
              accuracy: LocationAccuracy.medium,
              timeLimit: Duration(seconds: 5),
            ))
            .timeout(const Duration(seconds: 5));
        if (usable(fresh, now: _clock())) return _cachedPosition = fresh;
      } catch (_) {
        /* Only recent, sufficiently accurate fallback fixes qualify. */
      }
      if (usable(lastKnown, now: _clock())) return _cachedPosition = lastKnown;
      if (usable(_cachedPosition, now: _clock())) return _cachedPosition;
    } catch (_) {/* A permission/service failure cannot establish proximity. */}
    _cachedPosition = null;
    return null;
  }

  /// Calculates geographic distance in kilometers using the Haversine formula.
  static double calculateDistanceKm(
    double lat1,
    double lon1,
    double lat2,
    double lon2,
  ) {
    const double earthRadiusKm = 6371.0;
    final double dLat = _degreesToRadians(lat2 - lat1);
    final double dLon = _degreesToRadians(lon2 - lon1);

    final double a = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(_degreesToRadians(lat1)) *
            math.cos(_degreesToRadians(lat2)) *
            math.sin(dLon / 2) *
            math.sin(dLon / 2);
    final double c = 2 *
        math.atan2(
            math.sqrt(a.clamp(0.0, 1.0)), math.sqrt((1 - a).clamp(0.0, 1.0)));
    return earthRadiusKm * c;
  }

  /// Formats distance into a human-friendly string (e.g. "500 m away" or "2.4 km away").
  static String formatDistance(double distanceKm) {
    if (distanceKm < 1.0) {
      final meters = (distanceKm * 1000).round();
      return '$meters m away';
    } else {
      return '${distanceKm.toStringAsFixed(1)} km away';
    }
  }

  static double _degreesToRadians(double degrees) {
    return degrees * (math.pi / 180.0);
  }

  /// Returns true when [latitude] and [longitude] represent a valid, non-zero
  /// geographic point (treating Null Island 0,0 as unset).
  static bool hasValidCoordinates(double? latitude, double? longitude) {
    return latitude != null &&
        longitude != null &&
        latitude.isFinite &&
        longitude.isFinite &&
        latitude.abs() <= 90 &&
        longitude.abs() <= 180 &&
        !(latitude == 0 && longitude == 0);
  }

  /// Returns distance in km from ([clientLatitude], [clientLongitude]) to
  /// [provider], or null if either side lacks valid coordinates.
  static double? distanceToProviderKm(
    UserModel provider, {
    double? clientLatitude,
    double? clientLongitude,
  }) {
    if (!hasValidCoordinates(clientLatitude, clientLongitude) ||
        !hasValidCoordinates(provider.latitude, provider.longitude)) {
      return null;
    }
    return calculateDistanceKm(
      clientLatitude!,
      clientLongitude!,
      provider.latitude!,
      provider.longitude!,
    );
  }

  /// Sorts providers globally by ascending distance when usable client
  /// coordinates are available (either via [userPosition] or fallback
  /// [clientLatitude]/[clientLongitude]). Providers without valid coordinates
  /// remain visible and are placed after providers with calculable distances.
  /// When no usable client coordinates exist, falls back to approximate area
  /// hints, plan tier (Premium > Verified > Basic), availability, and rating.
  static List<UserModel> sortProvidersByDistance(
    List<UserModel> providers,
    Position? userPosition, {
    double? clientLatitude,
    double? clientLongitude,
    List<String> approximateAreas = const [],
  }) {
    final double? refLat = userPosition != null &&
            hasValidCoordinates(userPosition.latitude, userPosition.longitude)
        ? userPosition.latitude
        : (hasValidCoordinates(clientLatitude, clientLongitude)
            ? clientLatitude
            : null);
    final double? refLon = userPosition != null &&
            hasValidCoordinates(userPosition.latitude, userPosition.longitude)
        ? userPosition.longitude
        : (hasValidCoordinates(clientLatitude, clientLongitude)
            ? clientLongitude
            : null);
    final bool hasClientCoords = refLat != null && refLon != null;

    String normal(String s) => s
        .toLowerCase()
        .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
        .trim();
    final hints =
        approximateAreas.map(normal).where((s) => s.isNotEmpty).toSet();
    int areaScore(UserModel p) {
      if (hints.isEmpty) return 0;
      final named =
          [...p.serviceAreas, ...p.serviceRegions].map(normal).toSet();
      final address = ' ${normal(p.location ?? '')} ';
      return hints
          .where((h) => named.contains(h) || address.contains(' $h '))
          .length;
    }

    int getTierScore(UserModel u) {
      if (u.effectivePlan == 'premium' || u.isPremiumBadge) return 2;
      if (u.isVerifiedBadge || u.effectivePlan == 'verified') return 1;
      return 0;
    }

    final decorated = [
      for (var i = 0; i < providers.length; i++)
        (
          provider: providers[i],
          distanceKm: hasClientCoords
              ? distanceToProviderKm(
                  providers[i],
                  clientLatitude: refLat,
                  clientLongitude: refLon,
                )
              : null,
          areaScore: areaScore(providers[i]),
          tier: getTierScore(providers[i]),
          index: i,
        ),
    ];

    decorated.sort((a, b) {
      if (hasClientCoords) {
        final aHasDist = a.distanceKm != null;
        final bHasDist = b.distanceKm != null;
        if (aHasDist && bHasDist) {
          final cmp = a.distanceKm!.compareTo(b.distanceKm!);
          if (cmp != 0) return cmp;
        } else if (aHasDist) {
          return -1;
        } else if (bHasDist) {
          return 1;
        } else if (hints.isNotEmpty) {
          final areaCmp = b.areaScore.compareTo(a.areaScore);
          if (areaCmp != 0) return areaCmp;
        }
      } else if (hints.isNotEmpty) {
        final areaCmp = b.areaScore.compareTo(a.areaScore);
        if (areaCmp != 0) return areaCmp;
      }

      if (a.tier != b.tier) {
        return b.tier.compareTo(a.tier);
      }

      final aAvail = a.provider.available ? 1 : 0;
      final bAvail = b.provider.available ? 1 : 0;
      if (aAvail != bAvail) {
        return bAvail.compareTo(aAvail);
      }

      final ratingCmp = b.provider.rating.compareTo(a.provider.rating);
      if (ratingCmp != 0) return ratingCmp;

      return a.index.compareTo(b.index);
    });

    return decorated.map((e) => e.provider).toList();
  }

  Future<void> openLocationSettings() => Geolocator.openLocationSettings();
  Future<void> openAppSettings() => Geolocator.openAppSettings();
}
