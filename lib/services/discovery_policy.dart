import '../models/user_model.dart';
import 'location_service.dart';

/// IP/locale signals provide country context only. Only GPS coordinates may be
/// used for distance enforcement; an explicit service radius needs coordinates.
class DiscoveryPolicy {
  static String normalizeArea(String value) => value
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
      .trim()
      .replaceFirst(
          RegExp(
              r'\s+(city|town|district|county|region|province|municipality|division|constituency)$'),
          '');

  static bool includes(UserModel provider,
      {required String countryCode,
      double? latitude,
      double? longitude,
      String? city,
      String? region,
      String? district,
      String? neighborhood,
      bool trustedArea = false}) {
    if (!provider.isProvider ||
        !provider.isApproved ||
        provider.isBlocked ||
        !provider.available) {
      return false;
    }
    if (!RegExp(r'^[A-Z]{2}$').hasMatch(countryCode.toUpperCase()) ||
        provider.countryCode?.trim().toUpperCase() !=
            countryCode.trim().toUpperCase()) {
      return false;
    }
    final areas = provider.serviceAreas
        .map(normalizeArea)
        .where((v) => v.isNotEmpty)
        .toSet();
    final regions = provider.serviceRegions
        .map(normalizeArea)
        .where((v) => v.isNotEmpty)
        .toSet();
    final places = [city, neighborhood, district]
        .whereType<String>()
        .map(normalizeArea)
        .where((v) => v.isNotEmpty)
        .toSet();
    final customerRegion = region == null ? '' : normalizeArea(region);
    if (customerRegion.isNotEmpty) places.add(customerRegion);
    final namedMatch = areas.intersection(places).isNotEmpty ||
        (customerRegion.isNotEmpty && regions.contains(customerRegion));
    if (trustedArea &&
        (areas.isNotEmpty || regions.isNotEmpty) &&
        (places.isNotEmpty || customerRegion.isNotEmpty) &&
        !namedMatch) {
      return false;
    }
    final radius = provider.serviceRadiusKm ?? 25;
    if (!radius.isFinite || radius <= 0) return false;
    if (latitude == null || longitude == null) {
      return true; // Country-only discovery.
    }
    if (!latitude.isFinite ||
        !longitude.isFinite ||
        latitude.abs() > 90 ||
        longitude.abs() > 180) {
      return false;
    }
    final lat = provider.latitude;
    final lon = provider.longitude;
    // A declared town/district can establish coverage when a rural provider has
    // no geocoded base. An unclassified address cannot establish a radius.
    if (lat == null ||
        lon == null ||
        !lat.isFinite ||
        !lon.isFinite ||
        lat.abs() > 90 ||
        lon.abs() > 180) {
      return trustedArea && namedMatch;
    }
    return LocationService.calculateDistanceKm(latitude, longitude, lat, lon) <=
        radius;
  }
}
