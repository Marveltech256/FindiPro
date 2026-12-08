import '../models/user_model.dart';

/// Eligibility and optional country filtering for provider discovery.
/// Geographical distance orders results rather than restricting visibility.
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
      bool trustedArea = false,
      bool restrictToCountry = false}) {
    if (!provider.isProvider ||
        !provider.isApproved ||
        provider.isBlocked ||
        !provider.available) {
      return false;
    }
    if (restrictToCountry) {
      final requested = countryCode.trim().toUpperCase();
      if (!RegExp(r'^[A-Z]{2}$').hasMatch(requested) ||
          provider.countryCode?.trim().toUpperCase() != requested) {
        return false;
      }
    }
    return true;
  }
}
