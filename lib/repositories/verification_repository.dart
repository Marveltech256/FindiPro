import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../core/config/supabase_config.dart';
import '../core/utils/uuid_utils.dart';
import '../models/verification_request.dart';
import 'notification_repository.dart';
import '../services/push_notification_service.dart';

class VerificationRepository {
  final SupabaseClient? _client;
  VerificationRepository({SupabaseClient? client}) : _client = client;
  SupabaseClient get _supabase => _client ?? SupabaseConfig.client;

  /// Submits an identity / business verification request for a provider.
  Future<void> submitRequest(VerificationRequest request) async {
    final providerUuid = UuidUtils.isValidUuid(request.providerId)
        ? request.providerId
        : UuidUtils.firebaseUidToUuid(request.providerId);

    final payload = {
      'provider_id': providerUuid,
      'provider_name': request.providerName.trim(),
      if (request.nationalIdNumber != null)
        'national_id_number': request.nationalIdNumber,
      if (request.idFrontUrl != null) 'id_front_url': request.idFrontUrl,
      if (request.idBackUrl != null) 'id_back_url': request.idBackUrl,
      if (request.businessDocUrl != null)
        'business_doc_url': request.businessDocUrl,
      'status': 'pending',
      'created_at': DateTime.now().toUtc().toIso8601String(),
    };

    if (request.idFrontUrl?.trim().isNotEmpty != true ||
        request.providerName.trim().isEmpty) {
      throw ArgumentError(
          'A readable identity page/front and provider name are required.');
    }
    if (request.countryCode?.isNotEmpty == true) {
      payload['country_code'] = request.countryCode!.toUpperCase();
    }
    try {
      await _supabase.from('verification_requests').insert(payload);
    } on PostgrestException catch (error) {
      // Compatibility with the current schema while the additive SQL is reviewed.
      if (payload.containsKey('country_code') &&
          ['PGRST204', '42703'].contains(error.code) &&
          error.message.contains('country_code')) {
        payload.remove('country_code');
        await _supabase.from('verification_requests').insert(payload);
      } else {
        rethrow;
      }
    }
    await _syncProfileState(providerUuid, 'pending');
  }

  Future<void> _syncProfileState(String providerUuid, String status) async {
    final data = {
      'verification_status': status,
      'verified': status == 'approved',
      'is_verified': status == 'approved'
    };
    final profiles = await _supabase
        .from('profiles')
        .update(data)
        .eq('id', providerUuid)
        .select('id');
    if (profiles.length != 1) {
      throw StateError(
          'Request saved but profile confirmation failed. Refresh before retrying.');
    }
    // Some providers have not completed their separate marketplace record yet.
    await _supabase
        .from('providers')
        .update(data)
        .or('id.eq.$providerUuid,user_id.eq.$providerUuid');
  }

  /// Gets the most recent verification request for a provider.
  Future<VerificationRequest?> getLatestRequestForProvider(
      String providerId) async {
    if (providerId.isEmpty) return null;
    final providerUuid = UuidUtils.isValidUuid(providerId)
        ? providerId
        : UuidUtils.firebaseUidToUuid(providerId);

    try {
      final res = await _supabase
          .from('verification_requests')
          .select()
          .eq('provider_id', providerUuid)
          .order('created_at', ascending: false)
          .limit(1);

      if (res.isNotEmpty) {
        return VerificationRequest.fromMap(res.first);
      }
    } catch (e) {
      debugPrint(
          '>>> [VerificationRepository.getLatestRequestForProvider] Error: $e');
    }
    return null;
  }

  /// Streams the latest verification request for a provider.
  Stream<VerificationRequest?> watchLatestRequestForProvider(
      String providerId) {
    if (providerId.isEmpty) return Stream.value(null);
    final providerUuid = UuidUtils.isValidUuid(providerId)
        ? providerId
        : UuidUtils.firebaseUidToUuid(providerId);

    return _supabase
        .from('verification_requests')
        .stream(primaryKey: ['id'])
        .eq('provider_id', providerUuid)
        .order('created_at', ascending: false)
        .map((rows) {
          if (rows.isEmpty) return null;
          return VerificationRequest.fromMap(rows.first);
        })
        .handleError((error) {
          debugPrint(
              '>>> [VerificationRepository.watchLatestRequestForProvider] Stream error: $error');
          return null;
        });
  }

  /// Fetches verification requests by status for admin review.
  Future<List<VerificationRequest>> fetchRequests(
      {String status = 'pending', String? countryCode}) async {
    try {
      dynamic query = _supabase.from('verification_requests').select();
      if (status.isNotEmpty && status != 'all') {
        query = query.eq('status', status);
      }
      if (countryCode != null) query = query.eq('country_code', countryCode);
      final res = await query.order('created_at', ascending: false);
      return (res as List).map((r) => VerificationRequest.fromMap(r)).toList();
    } catch (e) {
      debugPrint('>>> [VerificationRepository.fetchRequests] Error: $e');
      return <VerificationRequest>[];
    }
  }

  /// Streams verification requests by status for admin review.
  Stream<List<VerificationRequest>> getPendingRequests(
      {String status = 'pending'}) {
    var query =
        _supabase.from('verification_requests').stream(primaryKey: ['id']);

    if (status.isNotEmpty && status != 'all') {
      query = query.eq('status', status);
    }

    return query
        .order('created_at', ascending: false)
        .map((rows) => rows.map((r) => VerificationRequest.fromMap(r)).toList())
        .handleError((error) {
      debugPrint(
          '>>> [VerificationRepository.getPendingRequests] Stream error: $error');
      return <VerificationRequest>[];
    });
  }

  /// Request ownership, state and document presence are rechecked before review.
  /// Script 09 synchronizes the request and profile in one database transaction.
  Future<void> _decide(String requestId, String providerId, String status,
      {String? reason, bool businessReviewed = false}) async {
    final providerUuid = UuidUtils.firebaseUidToUuid(providerId);
    final request = await _supabase
        .from('verification_requests')
        .select()
        .eq('id', requestId)
        .single();
    final latest = await _supabase
        .from('verification_requests')
        .select('id')
        .eq('provider_id', providerUuid)
        .order('created_at', ascending: false)
        .order('id', ascending: false)
        .limit(1);
    if (latest.isEmpty || latest.first['id'] != requestId) {
      throw StateError('Review the newest request for this provider.');
    }
    if (request['provider_id'] != providerUuid ||
        request['status'] != 'pending') {
      throw StateError('This request changed. Refresh before reviewing it.');
    }
    if (status == 'approved' &&
        (request['id_front_url']?.toString().trim().isNotEmpty != true)) {
      throw StateError('Identity evidence is required.');
    }
    if (businessReviewed &&
        request['business_doc_url']?.toString().trim().isNotEmpty != true) {
      throw StateError(
          'Business credentials are required for separate business approval.');
    }
    final data = <String, dynamic>{
      'status': status,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
      if (reason != null) 'notes': reason.trim(),
      if (businessReviewed) 'business_reviewed': true
    };
    final changed = await _supabase
        .from('verification_requests')
        .update(data)
        .eq('id', requestId)
        .eq('provider_id', providerUuid)
        .eq('status', 'pending')
        .select('id');
    if (changed.length != 1) {
      throw StateError(
          'This request changed or access was denied. Refresh and retry.');
    }
    await _syncProfileState(providerUuid, status);
    try {
      await NotificationRepository().createNotification(
          userId: providerId,
          title: status == 'approved'
              ? 'Identity Review Approved'
              : 'Verification Request Update',
          body: status == 'approved'
              ? 'Your identity documents have been reviewed. Business credentials are assessed separately.'
              : 'Your verification was not approved. Please review the feedback and resubmit.',
          type: 'verification',
          data: {'status': status, 'request_id': requestId});
      if (status == 'approved') {
        await PushNotificationService().sendPushNotificationToUser(
            recipientUserId: providerId,
            senderUserId: 'admin',
            title: 'Identity Review Approved',
            body:
                'Your identity evidence has been reviewed. Business credentials are assessed separately.',
            type: 'verification_approved',
            requestId: requestId,
            extraData: {'status': status, 'request_id': requestId});
      }
    } catch (_) {/* The review remains saved if notification delivery fails. */}
  }

  Future<void> approveRequest(String requestId, String providerId,
          {bool businessReviewed = false}) =>
      _decide(requestId, providerId, 'approved',
          businessReviewed: businessReviewed);
  Future<void> rejectRequest(String requestId, String providerId,
      {String? reason}) {
    if (reason == null || reason.trim().length < 5 || reason.length > 2000) {
      throw ArgumentError('Provide clear feedback for the provider.');
    }
    return _decide(requestId, providerId, 'rejected', reason: reason);
  }
}
