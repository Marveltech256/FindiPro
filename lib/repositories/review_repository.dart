import 'package:flutter/foundation.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../services/review_eligibility.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/config/supabase_config.dart';
import '../core/utils/uuid_utils.dart';
import '../models/review_model.dart';
import '../repositories/user_repository.dart';
import '../services/push_notification_service.dart';

class ReviewRepository {
  final SupabaseClient? _client;
  final String? Function() _currentUserId;
  ReviewRepository({SupabaseClient? client, String? Function()? currentUserId})
      : _client = client,
        _currentUserId =
            currentUserId ?? (() => FirebaseAuth.instance.currentUser?.uid);
  SupabaseClient get _supabase => _client ?? SupabaseConfig.client;

  final UserRepository _userRepo = UserRepository();

  // ============================================================
  // ID HELPERS
  // ============================================================

  String _toUuid(String id) {
    final value = id.trim();

    if (value.isEmpty) {
      return '';
    }

    if (UuidUtils.isValidUuid(value)) {
      return value;
    }

    return UuidUtils.firebaseUidToUuid(value);
  }

  // ============================================================
  // CHECK WHETHER CUSTOMER ALREADY REVIEWED A JOB
  // ============================================================

  Future<bool> hasReviewed(
      {required String customerId,
      String? jobId,
      String? bookingId,
      String? hireRequestId,
      String? providerId}) async {
    if (customerId.trim().isEmpty) return false;
    for (final entry in {
      'job_id': jobId,
      'booking_id': bookingId,
      'hire_request_id': hireRequestId
    }.entries) {
      if (entry.value == null || entry.value!.isEmpty) continue;
      if (!UuidUtils.isValidUuid(entry.value!)) {
        throw ArgumentError('Invalid completed service reference.');
      }
      final rows = await _supabase
          .from('reviews')
          .select('id')
          .eq('customer_id', _toUuid(customerId))
          .eq(entry.key, entry.value!)
          .limit(1);
      if (rows.isNotEmpty) return true;
    }
    return false;
  }

  Future<void> addReview(
      {required String customerId,
      required int rating,
      String? comment,
      String? jobId,
      String? bookingId,
      String? hireRequestId,
      String? providerId}) async {
    if (customerId.trim().isEmpty ||
        providerId == null ||
        providerId.trim().isEmpty) {
      throw ArgumentError('Customer and provider are required.');
    }
    if (_currentUserId() != customerId) {
      throw StateError('Sign in as the customer who completed this service.');
    }
    if (rating < 1 || rating > 5 || (comment?.length ?? 0) > 3000) {
      throw ArgumentError('Use 1-5 stars and a review under 3000 characters.');
    }
    final anchors = {
      'jobs': jobId,
      'bookings': bookingId,
      'hire_requests': hireRequestId
    }..removeWhere((k, v) => v == null || v.isEmpty);
    if (anchors.isEmpty) {
      throw StateError('Only completed services can be reviewed.');
    }
    for (final anchor in anchors.entries) {
      if (!UuidUtils.isValidUuid(anchor.value!)) {
        throw ArgumentError('Invalid completed service reference.');
      }
      final row = await _supabase
          .from(anchor.key)
          .select()
          .eq('id', anchor.value!)
          .single();
      List<Map<String, dynamic>> assignments = [];
      String? owner;
      if (anchor.key == 'jobs') {
        assignments = List<Map<String, dynamic>>.from(await _supabase
            .from('job_assignments')
            .select('provider_id,technician_id')
            .eq('job_id', anchor.value!));
      } else if (anchor.key == 'bookings' &&
          row['provider_id'] == null &&
          row['business_id'] != null) {
        final business = await _supabase
            .from('businesses')
            .select('owner_id')
            .eq('id', row['business_id'])
            .single();
        owner = business['owner_id']?.toString();
      }
      ReviewEligibility.requireCompleted(row,
          customer: customerId,
          provider: providerId,
          assignments: assignments,
          businessOwner: owner);
    }
    final customerUuid = _toUuid(customerId),
        providerUuid = _toUuid(providerId);
    final jobUuid = jobId, bookingUuid = bookingId;
    if (await hasReviewed(
        customerId: customerId,
        jobId: jobId,
        bookingId: bookingId,
        hireRequestId: hireRequestId)) {
      throw StateError('You have already reviewed this service.');
    }
    String? reviewId;
    try {
      final created = await _supabase
          .from('reviews')
          .insert({
            'customer_id': customerUuid,
            'provider_id': providerUuid,
            'rating': rating,
            if (jobId != null) 'job_id': jobId,
            if (bookingId != null) 'booking_id': bookingId,
            if (hireRequestId != null) 'hire_request_id': hireRequestId,
            if (comment?.trim().isNotEmpty == true) 'comment': comment!.trim(),
            'created_at': DateTime.now().toUtc().toIso8601String(),
          })
          .select('id')
          .single();
      reviewId = created['id']?.toString();
    } on PostgrestException catch (error) {
      if (error.code == '23505') {
        throw StateError('You have already reviewed this service.');
      }
      rethrow;
    }

    // ----------------------------------------------------------
    // PROVIDER NOTIFICATION & FCM PUSH NOTIFICATION
    // ----------------------------------------------------------

    try {
      String customerName = 'A customer';

      try {
        final customer = await _userRepo.getUser(customerId);

        if (customer != null && customer.name.trim().isNotEmpty) {
          customerName = customer.name.trim();
        }
      } catch (_) {}

      final notifTitle = 'New Review Received';
      final notifBody = '$customerName left you a $rating-star review.';

      await _supabase.from('notifications').insert({
        'user_id': providerUuid,
        'title': notifTitle,
        'body': notifBody,
        'type': 'review',
        'data': {
          if (reviewId != null) 'review_id': reviewId,
          if (jobUuid != null) 'job_id': jobUuid,
          if (bookingUuid != null) 'booking_id': bookingUuid,
          'customer_id': customerUuid,
          'provider_id': providerUuid,
          'rating': rating,
        },
        'created_at': DateTime.now().toUtc().toIso8601String(),
      });

      debugPrint(
        '>>> Provider review notification created.',
      );

      // Trigger FCM push notification to provider's active device tokens
      await PushNotificationService().sendPushNotificationToUser(
        recipientUserId: providerUuid,
        senderUserId: customerUuid,
        senderName: customerName,
        title: notifTitle,
        body: notifBody,
        type: 'review',
        jobId: jobUuid,
        bookingId: bookingUuid,
        extraData: {
          if (reviewId != null) 'review_id': reviewId,
          if (jobUuid != null) 'job_id': jobUuid,
          if (bookingUuid != null) 'booking_id': bookingUuid,
          'customer_id': customerUuid,
          'provider_id': providerUuid,
          'rating': rating,
        },
      );
    } catch (e) {
      // Notification failure must NOT make a successful
      // review appear to fail.
      debugPrint(
        '>>> Review notification failed (non-fatal): $e',
      );
    }

    // ----------------------------------------------------------
    // REFRESH PROVIDER RATING
    // ----------------------------------------------------------

    debugPrint('==============================================');
    debugPrint('>>> REVIEW COMPLETED SUCCESSFULLY');
    debugPrint('==============================================');
  }

  // ============================================================
  // UPDATE PROVIDER AGGREGATE
  // ============================================================

  // ============================================================
  // GET PROVIDER RATING SUMMARY
  // ============================================================

  Future<Map<String, dynamic>> getProviderRatingSummary(
    String providerId,
  ) async {
    final reviews = await getProviderReviews(providerId);

    if (reviews.isEmpty) {
      return {
        'average': 0.0,
        'count': 0,
      };
    }

    double total = 0;

    for (final review in reviews) {
      total += review.rating;
    }

    final average = double.parse(
      (total / reviews.length).toStringAsFixed(1),
    );

    return {
      'average': average,
      'count': reviews.length,
    };
  }

  // ============================================================
  // GET PROVIDER REVIEWS
  // ============================================================

  Future<List<ReviewModel>> getProviderReviews(
    String providerId,
  ) async {
    if (providerId.trim().isEmpty) {
      return [];
    }

    try {
      final evidence = await _supabase.rpc('get_provider_review_evidence',
          params: {'p_provider_id': _toUuid(providerId)});
      return (evidence as List)
          .map((r) => ReviewModel.fromMap(Map<String, dynamic>.from(r)))
          .where((r) => r.rating >= 1 && r.rating <= 5)
          .toList();
    } on PostgrestException catch (error) {
      if (error.code != 'PGRST202' && error.code != '42883') rethrow;
      // Old backend: show legacy reviews as unconfirmed, not completed-job proof.
    }
    final targetUuids = <String>{};

    final directUuid = _toUuid(providerId);

    if (directUuid.isNotEmpty) {
      targetUuids.add(
        directUuid.toLowerCase(),
      );
    }

    // ----------------------------------------------------------
    // Resolve provider/profile UUID
    // ----------------------------------------------------------

    try {
      final convertedUuid = _toUuid(providerId);

      final profile = await _supabase
          .from('profiles')
          .select('id')
          .or(
            'id.eq.$convertedUuid,'
            'firebase_uid.eq.$providerId',
          )
          .limit(1)
          .maybeSingle();

      if (profile != null && profile['id'] != null) {
        final profileId = profile['id'].toString();

        if (UuidUtils.isValidUuid(profileId)) {
          targetUuids.add(
            profileId.toLowerCase(),
          );
        }
      }
    } catch (e) {
      debugPrint(
        '>>> profile provider lookup note: $e',
      );
    }

    // ----------------------------------------------------------
    // Resolve provider record IDs
    // ----------------------------------------------------------

    try {
      final providerResult =
          await _supabase.from('providers').select('id,user_id').or(
                'id.eq.${_toUuid(providerId)},'
                'user_id.eq.${_toUuid(providerId)},'
                'firebase_uid.eq.$providerId,'
                'uid.eq.$providerId',
              );

      for (final row in providerResult) {
        final id = row['id']?.toString();

        final userId = row['user_id']?.toString();

        if (id != null && UuidUtils.isValidUuid(id)) {
          targetUuids.add(
            id.toLowerCase(),
          );
        }

        if (userId != null && UuidUtils.isValidUuid(userId)) {
          targetUuids.add(
            userId.toLowerCase(),
          );
        }
      }
    } catch (e) {
      debugPrint(
        '>>> provider lookup note: $e',
      );
    }

    // ----------------------------------------------------------
    // DIRECT reviews.provider_id
    // ----------------------------------------------------------

    final rows = <String, Map<String, dynamic>>{};

    for (final uuid in targetUuids) {
      try {
        final result = await _supabase
            .from('reviews')
            .select()
            .eq('provider_id', uuid)
            .order(
              'created_at',
              ascending: false,
            );

        for (final item in result) {
          final map = Map<String, dynamic>.from(item);

          final id = (map['id'] ?? '').toString();

          if (id.isNotEmpty) {
            rows[id] = map;
          }
        }
      } catch (e) {
        debugPrint(
          '>>> direct provider review lookup: $e',
        );
      }
    }

    // ----------------------------------------------------------
    // JOB ASSIGNMENT FALLBACK
    // ----------------------------------------------------------

    final jobIds = <String>{};

    for (final uuid in targetUuids) {
      try {
        final assignments =
            await _supabase.from('job_assignments').select('job_id').or(
                  'technician_id.eq.$uuid,'
                  'provider_id.eq.$uuid',
                );

        for (final assignment in assignments) {
          final jobId = assignment['job_id']?.toString();

          if (jobId != null && UuidUtils.isValidUuid(jobId)) {
            jobIds.add(
              jobId.toLowerCase(),
            );
          }
        }
      } catch (e) {
        debugPrint(
          '>>> assignment lookup note: $e',
        );
      }
    }

    if (jobIds.isNotEmpty) {
      try {
        final result = await _supabase
            .from('reviews')
            .select()
            .inFilter(
              'job_id',
              jobIds.toList(),
            )
            .order(
              'created_at',
              ascending: false,
            );

        for (final item in result) {
          final map = Map<String, dynamic>.from(item);

          final id = (map['id'] ?? '').toString();

          if (id.isNotEmpty) {
            rows[id] = map;
          }
        }
      } catch (e) {
        debugPrint(
          '>>> job review lookup note: $e',
        );
      }
    }

    // ----------------------------------------------------------
    // BUSINESS FALLBACK
    // ----------------------------------------------------------

    final businessIds = <String>{};

    for (final uuid in targetUuids) {
      try {
        final businesses = await _supabase.from('businesses').select('id').or(
              'owner_id.eq.$uuid,'
              'user_id.eq.$uuid,'
              'id.eq.$uuid',
            );

        for (final business in businesses) {
          final id = business['id']?.toString();

          if (id != null && UuidUtils.isValidUuid(id)) {
            businessIds.add(
              id.toLowerCase(),
            );
          }
        }
      } catch (e) {
        debugPrint(
          '>>> business lookup note: $e',
        );
      }
    }

    if (businessIds.isNotEmpty) {
      try {
        final result = await _supabase
            .from('reviews')
            .select()
            .inFilter(
              'business_id',
              businessIds.toList(),
            )
            .order(
              'created_at',
              ascending: false,
            );

        for (final item in result) {
          final map = Map<String, dynamic>.from(item);

          final id = (map['id'] ?? '').toString();

          if (id.isNotEmpty) {
            rows[id] = map;
          }
        }
      } catch (e) {
        debugPrint(
          '>>> business review lookup note: $e',
        );
      }
    }

    // ----------------------------------------------------------
    // SORT REVIEWS
    // ----------------------------------------------------------

    final sortedRows = rows.values.toList()
      ..sort((a, b) {
        final dateA = DateTime.tryParse(
              a['created_at']?.toString() ?? '',
            ) ??
            DateTime(1970);

        final dateB = DateTime.tryParse(
              b['created_at']?.toString() ?? '',
            ) ??
            DateTime(1970);

        return dateB.compareTo(dateA);
      });

    // ----------------------------------------------------------
    // ENRICH CUSTOMER DETAILS
    // ----------------------------------------------------------

    final enriched = <ReviewModel>[];

    for (final row in sortedRows) {
      final review = ReviewModel.fromMap(row);

      String? customerName = row['customer_name']?.toString();

      String? customerPhoto = row['customer_photo_url']?.toString();

      if (customerName == null ||
          customerName.trim().isEmpty ||
          customerPhoto == null ||
          customerPhoto.trim().isEmpty) {
        try {
          final customer = await _userRepo.getUser(
            review.customerId,
          );

          if (customer != null) {
            if (customerName == null || customerName.trim().isEmpty) {
              customerName = customer.name.trim();
            }

            if (customerPhoto == null || customerPhoto.trim().isEmpty) {
              customerPhoto = customer.photoUrl;
            }
          }
        } catch (_) {}
      }

      enriched.add(
        ReviewModel(
          id: review.id,
          customerId: review.customerId,
          customerName: customerName == null || customerName.trim().isEmpty
              ? 'Customer'
              : customerName,
          customerPhotoUrl: customerPhoto,
          jobId: review.jobId,
          bookingId: review.bookingId,
          businessId: review.businessId,
          rating: review.rating,
          comment: review.comment,
          createdAt: review.createdAt,
        ),
      );
    }

    debugPrint(
      '==============================================',
    );
    debugPrint(
      '>>> PROVIDER REVIEW RESULT',
    );
    debugPrint(
      'Provider: $providerId',
    );
    debugPrint(
      'Resolved UUIDs: $targetUuids',
    );
    debugPrint(
      'Jobs found: ${jobIds.length}',
    );
    debugPrint(
      'Reviews found: ${enriched.length}',
    );
    debugPrint(
      '==============================================',
    );

    return enriched.where((r) => r.rating >= 1 && r.rating <= 5).toList();
  }

  // ============================================================
  // GET REVIEWS WRITTEN BY CUSTOMER / CLIENT
  // ============================================================

  Future<List<ReviewModel>> getCustomerReviews(String customerId) async {
    final customerUuid = _toUuid(customerId);
    final targetIds = <String>{};
    if (customerUuid.isNotEmpty) targetIds.add(customerUuid);
    if (customerId.trim().isNotEmpty) targetIds.add(customerId.trim());

    if (targetIds.isEmpty) return [];

    final rows = <Map<String, dynamic>>[];

    for (final id in targetIds) {
      try {
        final result = await _supabase
            .from('reviews')
            .select()
            .eq('customer_id', id)
            .order('created_at', ascending: false);

        for (final item in result) {
          final map = Map<String, dynamic>.from(item);
          final reviewId = (map['id'] ?? '').toString();
          if (reviewId.isNotEmpty &&
              !rows.any((r) => r['id'].toString() == reviewId)) {
            rows.add(map);
          }
        }
      } catch (e) {
        debugPrint('>>> [ReviewRepository.getCustomerReviews] error: $e');
      }
    }

    return rows.map((r) => ReviewModel.fromMap(r)).toList();
  }
}
