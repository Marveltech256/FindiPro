import 'dart:math' as math;
import 'package:geolocator/geolocator.dart';
import '../models/user_model.dart';

class LocationService {
  static final LocationService _instance = LocationService._();
  factory LocationService() => _instance;
  LocationService._()
      : _platform = GeolocatorPlatform.instance,
        _clock = DateTime.now;
  LocationService.forTesting(
      {required GeolocatorPlatform platform, DateTime Function()? clock})
      : _platform = platform,
        _clock = clock ?? DateTime.now;
  final GeolocatorPlatform _platform;
  final DateTime Function() _clock;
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

  /// Sorts providers adhering to Phase 34 ranking priority:
  /// 1. Premium providers (Priority Ranking)
  /// 2. Verified providers (Trust Presentation)
  /// 3. Basic providers
  /// Within each tier:
  /// - Distance (when GPS position is available)
  /// - Availability
  /// - Rating
  static List<UserModel> sortProvidersByDistance(
    List<UserModel> providers,
    Position? userPosition, {
    List<String> approximateAreas = const [],
  }) {
    final list = List<UserModel>.from(providers);
    String normal(String s) => s
        .toLowerCase()
        .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
        .trim();
    final hints =
        approximateAreas.map(normal).where((s) => s.isNotEmpty).toSet();
    int areaScore(UserModel p) {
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

    list.sort((a, b) {
      // Weak/IP locality is a ranking hint only, never a fabricated GPS fix or
      // hard service-radius claim. All entries already passed country filtering.
      if (userPosition == null && hints.isNotEmpty) {
        final comparison = areaScore(b).compareTo(areaScore(a));
        if (comparison != 0) return comparison;
      }
      final tierA = getTierScore(a);
      final tierB = getTierScore(b);

      // Higher tier outranks lower tier
      if (tierA != tierB) {
        return tierB.compareTo(tierA);
      }

      // Within same plan tier:
      if (userPosition != null) {
        bool coordinates(UserModel p) =>
            p.latitude != null &&
            p.longitude != null &&
            p.latitude!.isFinite &&
            p.longitude!.isFinite &&
            p.latitude!.abs() <= 90 &&
            p.longitude!.abs() <= 180;
        final aHasCoord = coordinates(a);
        final bHasCoord = coordinates(b);

        if (aHasCoord && bHasCoord) {
          final da = calculateDistanceKm(
            userPosition.latitude,
            userPosition.longitude,
            a.latitude!,
            a.longitude!,
          );
          final db = calculateDistanceKm(
            userPosition.latitude,
            userPosition.longitude,
            b.latitude!,
            b.longitude!,
          );
          return da.compareTo(db);
        } else if (aHasCoord) {
          return -1;
        } else if (bHasCoord) {
          return 1;
        }
      }

      // Fallback within tier: availability then rating
      final aAvail = a.available ? 1 : 0;
      final bAvail = b.available ? 1 : 0;
      if (aAvail != bAvail) {
        return bAvail.compareTo(aAvail);
      }

      return b.rating.compareTo(a.rating);
    });

    return list;
  }

  Future<void> openLocationSettings() => Geolocator.openLocationSettings();
  Future<void> openAppSettings() => Geolocator.openAppSettings();
}
