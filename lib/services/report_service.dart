import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../core/config/supabase_config.dart';
import '../core/utils/uuid_utils.dart';
import 'review_eligibility.dart';

class ReportService extends ChangeNotifier {
  static final ReportService _instance = ReportService._();
  factory ReportService() => _instance;
  ReportService._()
      : _client = null,
        _currentUserId = _signedInUser;
  ReportService.forTesting(
      {required SupabaseClient client,
      required String? Function() currentUserId})
      : _client = client,
        _currentUserId = currentUserId;
  final SupabaseClient? _client;
  final String? Function() _currentUserId;
  SupabaseClient get _supabase => _client ?? SupabaseConfig.client;
  static String? _signedInUser() =>
      Firebase.apps.isEmpty ? null : FirebaseAuth.instance.currentUser?.uid;
  void _requireActor(String uid) {
    final actor = _currentUserId();
    if (actor == null || !ReviewEligibility.same(uid, actor)) {
      throw StateError('Please sign in to continue.');
    }
  }

  Future<bool> submitReport(
      {required String reporterId,
      required String reportedUserId,
      required String reason,
      String? details,
      String? bookingId}) async {
    try {
      _requireActor(reporterId);
      if (reportedUserId.trim().isEmpty ||
          ReviewEligibility.same(reporterId, reportedUserId) ||
          reason.trim().isEmpty ||
          reason.length > 200 ||
          (details?.length ?? 0) > 5000) {
        return false;
      }
      await _supabase.from('reports').insert({
        'reporter_id': UuidUtils.firebaseUidToUuid(reporterId),
        'reported_user_id': UuidUtils.firebaseUidToUuid(reportedUserId),
        'reporter_uid': reporterId,
        'reported_uid': reportedUserId,
        'reason': reason.trim(),
        'details': details?.trim() ?? '',
        if (bookingId != null && UuidUtils.isValidUuid(bookingId))
          'booking_id': bookingId,
        'status': 'pending',
        'created_at': DateTime.now().toUtc().toIso8601String(),
      });
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> submitDispute(
      {required String reporterId,
      required String reportedUserId,
      required String source,
      required String workId,
      required String details}) async {
    try {
      _requireActor(reporterId);
      if (!['jobs', 'bookings', 'hire_requests'].contains(source) ||
          !UuidUtils.isValidUuid(workId) ||
          details.trim().length < 10 ||
          details.length > 5000) {
        return false;
      }
      final row =
          await _supabase.from(source).select().eq('id', workId).single();
      if (reportedUserId.trim().isEmpty ||
          ReviewEligibility.same(reporterId, reportedUserId)) {
        return false;
      }
      final c = row['customer_id'] ?? row['client_id'];
      bool related = (ReviewEligibility.same(c, reporterId) &&
              ReviewEligibility.same(row['provider_id'], reportedUserId)) ||
          (ReviewEligibility.same(c, reportedUserId) &&
              ReviewEligibility.same(row['provider_id'], reporterId));
      if (source == 'jobs') {
        final assignments = await _supabase
            .from('job_assignments')
            .select('provider_id,technician_id')
            .eq('job_id', workId);
        related = assignments.any((a) =>
            (ReviewEligibility.same(c, reporterId) &&
                (ReviewEligibility.same(a['provider_id'], reportedUserId) ||
                    ReviewEligibility.same(
                        a['technician_id'], reportedUserId))) ||
            (ReviewEligibility.same(c, reportedUserId) &&
                (ReviewEligibility.same(a['provider_id'], reporterId) ||
                    ReviewEligibility.same(a['technician_id'], reporterId))));
      }
      if (source == 'bookings' &&
          row['provider_id'] == null &&
          row['business_id'] != null) {
        final business = await _supabase
            .from('businesses')
            .select('owner_id')
            .eq('id', row['business_id'])
            .single();
        related = (ReviewEligibility.same(c, reporterId) &&
                ReviewEligibility.same(business['owner_id'], reportedUserId)) ||
            (ReviewEligibility.same(c, reportedUserId) &&
                ReviewEligibility.same(business['owner_id'], reporterId));
      }
      if (!related) return false;
      await _supabase.from('reports').insert({
        'reporter_id': UuidUtils.firebaseUidToUuid(reporterId),
        'reported_user_id': UuidUtils.firebaseUidToUuid(reportedUserId),
        'reason': 'Service dispute',
        'details': details.trim(),
        'report_kind': 'dispute',
        if (source == 'jobs') 'job_id': workId,
        if (source == 'bookings') 'booking_id': workId,
        if (source == 'hire_requests') 'hire_request_id': workId,
        'status': 'pending',
        'created_at': DateTime.now().toUtc().toIso8601String(),
      });
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> blockUser(
      {required String userId, required String blockedUserId}) async {
    try {
      _requireActor(userId);
      if (blockedUserId.trim().isEmpty ||
          ReviewEligibility.same(userId, blockedUserId)) {
        return false;
      }
      await _supabase.from('blocked_users').upsert({
        'user_id': UuidUtils.firebaseUidToUuid(userId),
        'blocked_user_id': UuidUtils.firebaseUidToUuid(blockedUserId),
        'user_uid': userId,
        'blocked_uid': blockedUserId,
        'created_at': DateTime.now().toUtc().toIso8601String(),
      }, onConflict: 'user_id,blocked_user_id');
      notifyListeners();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> unblockUser(
      {required String userId, required String blockedUserId}) async {
    try {
      _requireActor(userId);
      await _supabase
          .from('blocked_users')
          .delete()
          .eq('user_id', UuidUtils.firebaseUidToUuid(userId))
          .eq('blocked_user_id', UuidUtils.firebaseUidToUuid(blockedUserId));
      notifyListeners();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<Set<String>> getBlockedUserIds() async {
    final uid = _currentUserId();
    if (uid == null) return {};
    final id = UuidUtils.firebaseUidToUuid(uid);
    final rows = await _supabase
        .from('blocked_users')
        .select('user_id,blocked_user_id')
        .or('user_id.eq.$id,blocked_user_id.eq.$id');
    return rows
        .map((r) => (r['user_id'] == id ? r['blocked_user_id'] : r['user_id'])
            .toString())
        .toSet();
  }

  Future<bool> isUserBlocked(
      {required String userId, required String otherUserId}) async {
    _requireActor(userId);
    return (await getBlockedUserIds())
        .contains(UuidUtils.firebaseUidToUuid(otherUserId));
  }
}
