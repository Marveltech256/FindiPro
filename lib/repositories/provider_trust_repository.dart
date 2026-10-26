import 'package:supabase_flutter/supabase_flutter.dart';
import '../core/config/supabase_config.dart';
import '../core/utils/uuid_utils.dart';
import '../models/provider_trust.dart';

class ProviderTrustRepository {
  final SupabaseClient? _client;
  ProviderTrustRepository({SupabaseClient? client}) : _client = client;
  Future<ProviderTrust> getSummary(String providerId) async {
    if (providerId.trim().isEmpty) return const ProviderTrust();
    try {
      final result = await (_client ?? SupabaseConfig.client).rpc(
          'get_provider_trust',
          params: {'p_provider_id': UuidUtils.firebaseUidToUuid(providerId)});
      if (result is Map) {
        return ProviderTrust.fromMap(Map<String, dynamic>.from(result));
      }
    } catch (_) {
      /* Missing/unavailable backend evidence is unknown, never zero. */
    }
    return const ProviderTrust();
  }
}
