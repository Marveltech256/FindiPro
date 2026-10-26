import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';
import 'country_detection_service.dart';
import 'discovery_policy.dart';

class ProviderBase {
  final double latitude;
  final double longitude;
  final String country;
  const ProviderBase(this.latitude, this.longitude, this.country);
}

/// Provider coverage is a business setting, not the provider's current travel
/// location. Resolve their entered service base independently of device/IP.
class ProviderServiceArea {
  static List<String> parseAreas(String value) => value
      .split(RegExp(r'[,;\n]'))
      .map((v) => v.trim())
      .where((v) => v.isNotEmpty)
      .toSet()
      .toList();
  static double radius(String value) {
    final n = double.tryParse(value.trim());
    if (n == null || !n.isFinite || n < 1 || n > 500) {
      throw ArgumentError('Enter a service radius between 1 and 500 km.');
    }
    return n;
  }

  static Future<ProviderBase?> resolve(String address,
      {Position? currentPosition,
      Future<DetectionSignal?> Function(Position)? describe,
      Future<List<Location>> Function(String)? locate,
      Future<List<Placemark>> Function(double, double)? reverse}) async {
    if (address.trim().isEmpty) return null;
    if (currentPosition != null) {
      final signal = await (describe ??
          CountryDetectionService().describePosition)(currentPosition);
      if (signal != null) {
        final entered = DiscoveryPolicy.normalizeArea(address);
        final names = [
          signal.neighborhood,
          signal.city,
          signal.district,
          signal.region
        ]
            .whereType<String>()
            .map(DiscoveryPolicy.normalizeArea)
            .where((s) => s.isNotEmpty);
        // A GPS base may resolve a village absent from forward-geocoder indexes,
        // but may not replace a different operating town entered by the provider.
        if (names.any((name) => ' $entered '.contains(' $name '))) {
          return ProviderBase(currentPosition.latitude,
              currentPosition.longitude, signal.countryCode);
        }
      }
    }
    try {
      final matches = await (locate ?? locationFromAddress)(address.trim())
          .timeout(const Duration(seconds: 4));
      for (final location in matches.take(2)) {
        if (!location.latitude.isFinite ||
            !location.longitude.isFinite ||
            location.latitude.abs() > 90 ||
            location.longitude.abs() > 180) {
          continue;
        }
        final places = await (reverse ?? placemarkFromCoordinates)(
                location.latitude, location.longitude)
            .timeout(const Duration(seconds: 4));
        for (final place in places) {
          final country =
              CountryDetectionService.cleanCode(place.isoCountryCode);
          if (country != null) {
            return ProviderBase(location.latitude, location.longitude, country);
          }
        }
      }
    } catch (_) {
      /* Keep existing coverage if its unchanged base cannot be resolved. */
    }
    return null;
  }
}
