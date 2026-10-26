import '../core/utils/uuid_utils.dart';

/// Requires persisted participant evidence; caller-supplied provider IDs alone
/// never establish eligibility. Mirroring server enforcement is still required.
class ReviewEligibility {
  static String canonical(String id) =>
      UuidUtils.firebaseUidToUuid(id.trim()).toLowerCase();
  static bool same(Object? id, String expected) =>
      id != null &&
      '$id'.trim().isNotEmpty &&
      canonical('$id') == canonical(expected);
  static void requireCompleted(Map<String, dynamic> row,
      {required String customer,
      required String provider,
      List<Map<String, dynamic>> assignments = const [],
      String? businessOwner}) {
    if (same(customer, provider)) {
      throw StateError('You cannot review your own service.');
    }
    if (row['status']?.toString().trim().toLowerCase() != 'completed') {
      throw StateError('Only completed services can be reviewed.');
    }
    final owners = [row['customer_id'], row['client_id']]
        .where((v) => v != null && '$v'.isNotEmpty)
        .toList();
    if (owners.isEmpty || owners.any((id) => !same(id, customer))) {
      throw StateError('You can only review your own completed service.');
    }
    final linked = same(row['provider_id'], provider) ||
        same(businessOwner, provider) ||
        assignments.any((a) =>
            same(a['provider_id'], provider) ||
            same(a['technician_id'], provider));
    if (!linked) {
      throw StateError(
          'This completed service is not linked to this provider.');
    }
  }
}
