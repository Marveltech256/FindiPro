import '../core/config/country_config.dart';
import 'package:flutter/foundation.dart';
import 'dart:convert';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../core/config/supabase_config.dart';
import '../core/config/backend_capabilities.dart';
import 'package:uuid/uuid.dart';
import '../core/utils/uuid_utils.dart';
import '../models/user_model.dart';
import '../core/config/marketplace_capabilities.dart';
import '../services/marketplace_workflow_service.dart';
import 'notification_repository.dart';
import 'user_repository.dart';
import '../services/push_notification_service.dart';

class BookingRepository {
  final SupabaseClient? _client;
  final bool _secureBackend;
  BookingRepository({SupabaseClient? client, bool? secureBackend})
      : _client = client,
        _secureBackend = secureBackend ?? BackendCapabilities.secureBackend;
  SupabaseClient get _supabase => _client ?? SupabaseConfig.client;

  static String? _serverCode(PostgrestException error) {
    // Some PostgREST SDK versions wrap maybeSingle errors as an HTTP code.
    try {
      final body = jsonDecode(error.message);
      if (body is Map && body['code'] is String) return body['code'] as String;
    } catch (_) {/* The ordinary SDK exception already contains its code. */}
    return error.code;
  }

  static bool _missingRelation(PostgrestException error) =>
      _serverCode(error) == '42P01' || _serverCode(error) == 'PGRST205';

  static bool _legacySchemaRequired(PostgrestException error) =>
      _missingRelation(error) ||
      _serverCode(error) == '42703' ||
      _serverCode(error) == 'PGRST204';
  final UserRepository _userRepo = UserRepository();
  final NotificationRepository _notifRepo = NotificationRepository();

  Future<Map<String, dynamic>> _insertOnce(String table,
      Map<String, dynamic> payload, List<String> immutable) async {
    final written = await _supabase
        .from(table)
        .upsert(payload, onConflict: 'id', ignoreDuplicates: true)
        .select();
    final Map<String, dynamic> row = written.isNotEmpty
        ? Map<String, dynamic>.from(written.first)
        : await _supabase.from(table).select().eq('id', payload['id']).single();
    for (final key in immutable) {
      if (row[key] != payload[key]) {
        throw StateError(
            'Request identity was already used for different content. Check your requests.');
      }
    }
    return {...row, '_created': written.isNotEmpty};
  }

  /// Creates a hire request / job in Supabase.
  Future<void> createHireRequest(Map<String, dynamic> data) async {
    if (MarketplaceCapabilities.workflows) {
      final requestId = (data['requestId'] ?? '').toString();
      if (!UuidUtils.isValidUuid(requestId)) {
        throw ArgumentError('A stable request identity is required');
      }
      await MarketplaceWorkflowService(
              expectedUser: (data['clientId'] ?? '').toString())
          .call('create', commandId: requestId, data: {
        'job_id': requestId,
        'provider_id':
            UuidUtils.firebaseUidToUuid((data['providerId'] ?? '').toString()),
        'title': data['serviceNeeded'],
        'description': data['problemDescription'] ?? data['notes'],
        'country_code': data['countryCode'],
        'city': data['city'],
        'address': data['location'],
        'preferred_start': data['requestedDate'],
        'request_notes': data['notes'],
        'photos': data['photos'] ?? [],
        if (data['acceptedQuotationId'] != null)
          'accepted_quotation_id': data['acceptedQuotationId'],
      });
      return;
    }
    if (_secureBackend) {
      final providerId =
          (data['providerId'] ?? data['provider_id'] ?? '').toString();
      if (providerId.isEmpty) {
        throw ArgumentError('Provider identity is required.');
      }
      final requestId = (data['requestId'] ?? const Uuid().v4()).toString();
      if (!UuidUtils.isValidUuid(requestId)) {
        throw ArgumentError('Invalid request identity.');
      }
      final payload = Map<String, dynamic>.from(data)..remove('requestId');
      if (payload['requestedDate'] is DateTime) {
        payload['requestedDate'] =
            (payload['requestedDate'] as DateTime).toUtc().toIso8601String();
      }
      final result = await _supabase.rpc('create_hire_request', params: {
        'p_request_id': requestId,
        'p_provider_id': UuidUtils.firebaseUidToUuid(providerId),
        'p_payload': payload,
      });
      if (result is! Map || result['booking_id'] == null) {
        throw StateError('Request creation could not be confirmed.');
      }
      if (result['created'] == true) {
        await PushNotificationService().sendPushNotificationToUser(
          recipientUserId: providerId,
          senderUserId: (data['clientId'] ?? '').toString(),
          title: 'New Hire Request',
          body: 'You have a new service request.',
          type: 'hire_request',
          requestId: result['booking_id'].toString(),
        );
      }
      return;
    }
    debugPrint('[BookingRepository.createHireRequest]');

    final clientId = (data['clientId'] ?? data['client_id'] ?? '').toString();
    final providerId =
        (data['providerId'] ?? data['provider_id'] ?? '').toString();
    if (clientId.trim().isEmpty || providerId.trim().isEmpty) {
      throw ArgumentError('Customer and provider identities are required.');
    }
    final stableId = data['requestId']?.toString();
    if (stableId != null && !UuidUtils.isValidUuid(stableId)) {
      throw ArgumentError('Invalid request identity');
    }
    bool createdAny = false;
    final clientUuid = UuidUtils.firebaseUidToUuid(clientId);
    final providerUuid = UuidUtils.firebaseUidToUuid(providerId);

    // Self-hire protection: customer cannot hire themselves
    if (clientUuid.isNotEmpty &&
        providerUuid.isNotEmpty &&
        clientUuid == providerUuid) {
      throw Exception('You cannot hire yourself.');
    }
    if (clientId.isNotEmpty &&
        providerId.isNotEmpty &&
        clientId == providerId) {
      throw Exception('You cannot hire yourself.');
    }

    final clientName =
        (data['clientName'] ?? data['client_name'] ?? '').toString();
    final serviceNeeded = (data['serviceNeeded'] ??
            data['service_needed'] ??
            data['title'] ??
            'Service Request')
        .toString();
    final location = (data['location'] ?? data['address'] ?? '').toString();
    final notes = (data['notes'] ?? data['description'] ?? '').toString();
    final status = (data['status'] ?? 'requested').toString();
    final date = data['requestedDate'] ?? data['requested_date'];
    final preferredTime =
        (data['preferredTime'] ?? data['preferred_time'] ?? '').toString();
    final budgetRaw =
        data['estimatedBudget'] ?? data['estimated_budget'] ?? data['budget'];
    final budget =
        budgetRaw == null ? null : num.tryParse(budgetRaw.toString());

    final nowIso = DateTime.now().toUtc().toIso8601String();
    final requestedDateIso = date == null
        ? null
        : (date is DateTime ? date.toUtc().toIso8601String() : date.toString());

    String? generatedJobId;
    bool assignedJob = false;

    // 1. Insert into jobs table
    final serviceCountry = data['countryCode']?.toString();
    final jobPayload = {
      if (stableId != null) 'id': stableId,
      'customer_id': clientUuid,
      if (CountryConfig.isSupported(serviceCountry))
        'currency': CountryConfig.getCountry(serviceCountry).currency,
      'title': serviceNeeded,
      'description': notes.isNotEmpty ? notes : serviceNeeded,
      'status': status,
      'address': location,
      'city': location,
      'created_at': nowIso,
      'updated_at': nowIso,
    };

    try {
      final jobRes = stableId == null
          ? await _supabase.from('jobs').insert(jobPayload).select()
          : [
              await _insertOnce('jobs', jobPayload,
                  ['customer_id', 'title', 'description', 'address'])
            ];
      if (stableId != null && jobRes.isNotEmpty) {
        createdAny = jobRes.first['_created'] == true;
      }
      if (jobRes.isNotEmpty) {
        final jobId = jobRes.first['id'];
        generatedJobId = jobId?.toString();
        debugPrint('[BookingRepository]');

        try {
          final assignment = {
            'job_id': jobId,
            'technician_id': providerUuid,
            'status': 'assigned',
            'assigned_at': nowIso,
            if (stableId != null) 'id': stableId
          };
          if (stableId == null) {
            await _supabase.from('job_assignments').insert(assignment);
          } else {
            final row = await _insertOnce(
                'job_assignments', assignment, ['job_id', 'technician_id']);
            createdAny = createdAny || row['_created'] == true;
          }
          assignedJob = true;
        } catch (e) {
          if (stableId != null) rethrow;
          debugPrint('[BookingRepository]');
        }
      }
    } catch (e) {
      if (stableId != null &&
          !(e is PostgrestException && _legacySchemaRequired(e))) {
        rethrow;
      }
      debugPrint('[BookingRepository]');
    }

    // 2. Also insert into bookings / hire_requests table.
    final bookingPayload = {
      if (stableId != null) 'id': stableId,
      'client_id': clientUuid,
      'client_name': clientName,
      'client_phone': data['clientPhone'] ?? data['client_phone'] ?? '',
      'provider_id': providerUuid,
      'provider_name': data['providerName'] ?? data['provider_name'] ?? '',
      'service_needed': serviceNeeded,
      'description': notes,
      'location': location,
      'notes': notes,
      'status': status,
      if (requestedDateIso != null) 'requested_date': requestedDateIso,
      if (preferredTime.isNotEmpty) 'preferred_time': preferredTime,
      if (budget != null) 'estimated_budget': budget,
      'created_at': nowIso,
      'updated_at': nowIso,
    };

    String? generatedBookingId;
    try {
      final bRes = stableId == null
          ? await _supabase.from('bookings').insert(bookingPayload).select()
          : [
              await _insertOnce('bookings', bookingPayload, [
                'client_id',
                'provider_id',
                'service_needed',
                'description',
                'location'
              ])
            ];
      if (stableId != null && bRes.isNotEmpty) {
        createdAny = createdAny || bRes.first['_created'] == true;
      }
      if (bRes.isNotEmpty) {
        generatedBookingId = bRes.first['id']?.toString();
      }
      debugPrint(
          '>>> [BookingRepository] Inserted into bookings table SUCCESS');
    } on PostgrestException catch (e) {
      // Preserve legacy schema compatibility, but never retry permission or
      // network failures against a different table.
      if (!_legacySchemaRequired(e) &&
          !(_serverCode(e) == '23502' && e.message.contains('business_id'))) {
        rethrow;
      }
      try {
        final hRes = stableId == null
            ? await _supabase
                .from('hire_requests')
                .insert(bookingPayload)
                .select()
            : [
                await _insertOnce('hire_requests', bookingPayload, [
                  'client_id',
                  'provider_id',
                  'service_needed',
                  'description',
                  'location'
                ])
              ];
        if (stableId != null && hRes.isNotEmpty) {
          createdAny = createdAny || hRes.first['_created'] == true;
        }
        if (hRes.isNotEmpty) {
          generatedBookingId = hRes.first['id']?.toString();
        }
        debugPrint(
            '>>> [BookingRepository] Inserted into hire_requests fallback SUCCESS');
      } catch (e2) {
        if (stableId != null) rethrow;
        debugPrint('[BookingRepository]');
      }
    }

    if (generatedBookingId == null &&
        !(generatedJobId != null && assignedJob)) {
      throw StateError(
          'The service request could not be confirmed. Please refresh your requests before retrying.');
    }

    if (stableId != null && !createdAny) return;
    // Notify only after a complete request has been confirmed.
    try {
      String customerDisplayName = clientName.trim();
      if (customerDisplayName.isEmpty) {
        final custUser = await _userRepo.getUser(clientId);
        if (custUser != null && custUser.name.trim().isNotEmpty) {
          customerDisplayName = custUser.name.trim();
        } else {
          customerDisplayName = 'A customer';
        }
      }

      final notifTitle = 'New Hire Request';
      final notifBody =
          '$customerDisplayName sent you a service request for $serviceNeeded.';

      await _notifRepo.createNotification(
        userId: providerId,
        title: notifTitle,
        body: notifBody,
        type: 'hire_request',
        data: {
          'request_id': generatedBookingId ?? generatedJobId ?? '',
          'job_id': generatedJobId ?? '',
          'customer_id': clientUuid,
          'provider_id': providerUuid,
        },
      );

      // Trigger FCM push notification to provider's active devices
      await PushNotificationService().sendPushNotificationToUser(
        recipientUserId: providerId,
        senderUserId: clientId,
        senderName: customerDisplayName,
        title: notifTitle,
        body: notifBody,
        type: 'hire_request',
        requestId: generatedBookingId ?? generatedJobId,
        jobId: generatedJobId,
        bookingId: generatedBookingId,
        extraData: {
          'customer_id': clientUuid,
          'provider_id': providerUuid,
          'service_needed': serviceNeeded,
        },
      );
    } catch (e) {
      debugPrint('[BookingRepository.createHireRequest]');
    }
  }

  /// Updates status for a job, job_assignment, booking, or hire_request
  /// and sends appropriate notifications (Phase 33 & FCM).
  Future<void> updateStatus(
    String requestId,
    String status, {
    String? currentUserId,
    bool isProviderUpdating = false,
  }) async {
    debugPrint('[BookingRepository.updateStatus]');
    final nowIso = DateTime.now().toUtc().toIso8601String();

    Map<String, dynamic>? requestRecord;

    if (requestId.trim().isEmpty || status.trim().isEmpty) {
      throw ArgumentError('Request identity and status are required.');
    }
    String? sourceTable;
    // Missing legacy tables do not prevent lookup in the other sources.
    for (final table in [
      'bookings',
      'hire_requests',
      'jobs',
      'job_assignments'
    ]) {
      try {
        final row = await _supabase
            .from(table)
            .select()
            .eq('id', requestId)
            .maybeSingle();
        if (row != null) {
          requestRecord = row;
          sourceTable = table;
          break;
        }
      } on PostgrestException catch (error) {
        if (!_missingRelation(error)) rethrow;
      }
    }
    if (requestRecord == null || sourceTable == null) {
      throw StateError('This request could not be found. Please refresh.');
    }
    final previousStatus = requestRecord['status']?.toString();
    if (_secureBackend) {
      final result = await _supabase.rpc('transition_hire_request', params: {
        'p_request_id': requestId,
        'p_status': status,
        'p_source': sourceTable,
      });
      if (result is! Map || result['changed'] is! bool) {
        throw StateError('Status change could not be confirmed.');
      }
      if (result['changed'] == false) return;
    } else {
      if (previousStatus != status) {
        var query = _supabase.from(sourceTable).update({
          'status': status,
          if (sourceTable != 'job_assignments') 'updated_at': nowIso,
        }).eq('id', requestId);
        if (previousStatus != null) query = query.eq('status', previousStatus);
        final updated = await query.select('id');
        if (updated.isEmpty) {
          throw StateError(
              'The request changed or the update was denied. Please refresh.');
        }
      }

      // Independently generated booking/job IDs are not interchangeable.
      final linkedJobId = requestRecord['job_id']?.toString();
      if (linkedJobId != null &&
          linkedJobId.isNotEmpty &&
          sourceTable != 'jobs') {
        final linked = await _supabase
            .from('jobs')
            .update({'status': status, 'updated_at': nowIso})
            .eq('id', linkedJobId)
            .select('id');
        if (linked.isEmpty) {
          throw StateError(
              'The request was updated but its related job could not be synchronized. Please refresh before retrying.');
        }
      }

      if (previousStatus == status) {
        return; // Retry may repair a linked job, but must not notify twice.
      }
    }

    // Send notifications based on status transition (Phase 33 & FCM)
    {
      // requestRecord was resolved before the update.
      final clientId =
          (requestRecord['client_id'] ?? requestRecord['customer_id'] ?? '')
              .toString();
      final providerId = (requestRecord['provider_id'] ?? '').toString();
      final providerName =
          (requestRecord['provider_name'] ?? 'Provider').toString();
      final clientName =
          (requestRecord['client_name'] ?? 'Customer').toString();

      if (status == 'accepted' && clientId.isNotEmpty) {
        // Customer notification: Provider accepted request
        final notifTitle = 'Request Accepted';
        final notifBody = '$providerName accepted your service request.';

        try {
          await _notifRepo.createNotification(
            userId: clientId,
            title: notifTitle,
            body: notifBody,
            type: 'hire_accepted',
            data: {
              'request_id': requestId,
              'provider_id': providerId,
              'customer_id': clientId,
            },
          );

          await PushNotificationService().sendPushNotificationToUser(
            recipientUserId: clientId,
            senderUserId: providerId,
            senderName: providerName,
            title: notifTitle,
            body: notifBody,
            type: 'hire_accepted',
            requestId: requestId,
            extraData: {
              'provider_id': providerId,
              'customer_id': clientId,
            },
          );
        } catch (e) {
          debugPrint('[BookingRepository.updateStatus]');
        }
      } else if ((status == 'cancelled' ||
              status == 'declined' ||
              status == 'rejected') &&
          isProviderUpdating &&
          clientId.isNotEmpty) {
        // Customer notification: Provider declined / rejected request
        final notifTitle = 'Request Declined';
        final notifBody = '$providerName declined your service request.';

        try {
          await _notifRepo.createNotification(
            userId: clientId,
            title: notifTitle,
            body: notifBody,
            type: 'hire_rejected',
            data: {
              'request_id': requestId,
              'provider_id': providerId,
              'customer_id': clientId,
            },
          );

          await PushNotificationService().sendPushNotificationToUser(
            recipientUserId: clientId,
            senderUserId: providerId,
            senderName: providerName,
            title: notifTitle,
            body: notifBody,
            type: 'hire_rejected',
            requestId: requestId,
            extraData: {
              'provider_id': providerId,
              'customer_id': clientId,
            },
          );
        } catch (e) {
          debugPrint('[BookingRepository.updateStatus]');
        }
      } else if ((status == 'cancelled' || status == 'declined') &&
          !isProviderUpdating &&
          providerId.isNotEmpty) {
        // Provider notification: Customer cancelled request
        final notifTitle = 'Request Cancelled';
        final notifBody = '$clientName cancelled the service request.';

        try {
          await _notifRepo.createNotification(
            userId: providerId,
            title: notifTitle,
            body: notifBody,
            type: 'hire_cancelled',
            data: {
              'request_id': requestId,
              'provider_id': providerId,
              'customer_id': clientId,
            },
          );

          await PushNotificationService().sendPushNotificationToUser(
            recipientUserId: providerId,
            senderUserId: clientId,
            senderName: clientName,
            title: notifTitle,
            body: notifBody,
            type: 'hire_cancelled',
            requestId: requestId,
            extraData: {
              'provider_id': providerId,
              'customer_id': clientId,
            },
          );
        } catch (e) {
          debugPrint('[BookingRepository.updateStatus]');
        }
      }
    }
  }

  /// Fetch requests created by a client.
  Future<List<Map<String, dynamic>>> getClientRequests(String clientId) async {
    final clientUuid = UuidUtils.firebaseUidToUuid(clientId);
    final List<Map<String, dynamic>> results = [];
    final Set<String> seenIds = {};

    try {
      final res = await _supabase
          .from('bookings')
          .select()
          .or('client_id.eq.$clientUuid,customer_id.eq.$clientUuid')
          .order('created_at', ascending: false);
      for (final item in res) {
        final id = (item['id'] ?? '').toString();
        if (id.isNotEmpty && !seenIds.contains(id)) {
          seenIds.add(id);
          final row = {
            ...Map<String, dynamic>.from(item),
            'source_table': 'bookings'
          };
          if (row['provider_id'] == null && row['business_id'] != null) {
            try {
              final business = await _supabase
                  .from('businesses')
                  .select('owner_id')
                  .eq('id', row['business_id'])
                  .maybeSingle();
              if (business != null) row['provider_id'] = business['owner_id'];
            } catch (_) {
              /* Keep the existing request visible when enrichment is unavailable. */
            }
          }
          results.add(row);
        }
      }
    } catch (e) {
      debugPrint('[BookingRepository.getClientRequests]');
    }

    try {
      final res = await _supabase
          .from('hire_requests')
          .select()
          .eq('client_id', clientUuid)
          .order('created_at', ascending: false);
      for (final item in res) {
        final id = (item['id'] ?? '').toString();
        if (id.isNotEmpty && !seenIds.contains(id)) {
          seenIds.add(id);
          results.add({
            ...Map<String, dynamic>.from(item),
            'source_table': 'hire_requests'
          });
        }
      }
    } catch (e) {
      debugPrint('[BookingRepository.getClientRequests]');
    }

    try {
      final res = await _supabase
          .from('jobs')
          .select()
          .eq('customer_id', clientUuid)
          .order('created_at', ascending: false);
      for (final item in res) {
        final id = (item['id'] ?? '').toString();
        if (id.isNotEmpty && !seenIds.contains(id)) {
          // Resolve provider_id from job_assignments (technician_id is canonical)
          String? resolvedProviderId;
          final providerIds = <String>{};
          try {
            final assignments = await _supabase
                .from('job_assignments')
                .select('technician_id, provider_id')
                .eq('job_id', id);
            if (assignments.isNotEmpty) {
              for (final a in assignments) {
                for (final key in ['provider_id', 'technician_id']) {
                  final id = a[key]?.toString();
                  if (id?.isNotEmpty == true) providerIds.add(id!);
                }
              }
              final a = assignments.first;
              resolvedProviderId =
                  (a['technician_id'] ?? a['provider_id'] ?? '').toString();
              if (resolvedProviderId.isEmpty) resolvedProviderId = null;
            }
          } catch (_) {}

          seenIds.add(id);
          results.add({
            'id': item['id'],
            'source_table': 'jobs',
            'managed_workflow': item['managed_by_workflow'] == true,
            'client_id': clientUuid,
            'client_name': 'Me',
            'provider_id': resolvedProviderId ?? '',
            'provider_ids': providerIds.toList(),
            'service_needed': item['title'] ?? 'Service',
            'location': item['address'] ?? item['city'] ?? '',
            'notes': item['description'] ?? '',
            'status': item['status'] ?? 'requested',
            'created_at': item['created_at'],
            'updated_at': item['updated_at'],
          });
        }
      }
    } catch (e) {
      debugPrint('[BookingRepository.getClientRequests]');
    }

    results.sort((a, b) {
      final da = DateTime.tryParse(a['created_at']?.toString() ?? '') ??
          DateTime(1970);
      final db = DateTime.tryParse(b['created_at']?.toString() ?? '') ??
          DateTime(1970);
      return db.compareTo(da);
    });

    return results;
  }

  /// Fetch service requests received by a provider (from bookings, hire_requests, and job_assignments/jobs).
  Future<List<Map<String, dynamic>>> getProviderRequests(
      String providerId) async {
    final providerUuid = UuidUtils.firebaseUidToUuid(providerId);
    final List<Map<String, dynamic>> results = [];
    final Set<String> seenIds = {};

    try {
      final res = await _supabase
          .from('bookings')
          .select()
          .eq('provider_id', providerUuid)
          .order('created_at', ascending: false);
      for (final item in res) {
        final id = (item['id'] ?? '').toString();
        if (id.isNotEmpty && !seenIds.contains(id)) {
          seenIds.add(id);
          results.add(
              {...Map<String, dynamic>.from(item), 'source_table': 'bookings'});
        }
      }
    } catch (e) {
      debugPrint('[BookingRepository.getProviderRequests]');
    }

    try {
      final res = await _supabase
          .from('hire_requests')
          .select()
          .eq('provider_id', providerUuid)
          .order('created_at', ascending: false);
      for (final item in res) {
        final id = (item['id'] ?? '').toString();
        if (id.isNotEmpty && !seenIds.contains(id)) {
          seenIds.add(id);
          results.add(Map<String, dynamic>.from(item));
        }
      }
    } catch (e) {
      debugPrint('[BookingRepository.getProviderRequests]');
    }

    try {
      final assignments = await _supabase
          .from('job_assignments')
          .select()
          .or('technician_id.eq.$providerUuid,provider_id.eq.$providerUuid')
          .order('created_at', ascending: false);

      final validAssignments = assignments.where((a) {
        final id = (a['id'] ?? '').toString();
        return id.isNotEmpty && !seenIds.contains(id) && a['job_id'] != null;
      }).toList();

      if (validAssignments.isNotEmpty) {
        final jobIds = validAssignments
            .map((a) => a['job_id'].toString())
            .toSet()
            .toList();
        final Map<String, Map<String, dynamic>> jobsMap = {};

        try {
          final jobsData =
              await _supabase.from('jobs').select().filter('id', 'in', jobIds);
          for (final j in jobsData) {
            jobsMap[j['id'].toString()] = Map<String, dynamic>.from(j);
          }
        } catch (e) {
          debugPrint('[BookingRepository.getProviderRequests]');
        }

        // Parallelize customer profile fetches
        final customerIds = jobsMap.values
            .map((j) => (j['customer_id'] ?? '').toString())
            .where((cid) => cid.isNotEmpty)
            .toSet();

        final Map<String, UserModel?> customerMap = {};
        await Future.wait(customerIds.map((cid) async {
          try {
            final u = await _userRepo.getUser(cid);
            customerMap[cid] = u;
          } catch (_) {}
        }));

        for (final assignment in validAssignments) {
          final assignmentId = (assignment['id'] ?? '').toString();
          final jobId = assignment['job_id']?.toString();
          final job = jobsMap[jobId];
          if (job == null) continue;

          final customerId = (job['customer_id'] ?? '').toString();
          final customer = customerMap[customerId];
          final clientName = customer != null && customer.name.isNotEmpty
              ? customer.name
              : 'Customer';
          final clientPhone = customer?.phone ?? '';

          seenIds.add(assignmentId);
          results.add({
            'id': assignmentId,
            'source_table': 'jobs',
            'job_id': jobId,
            'managed_workflow': job['managed_by_workflow'] == true,
            'client_id': customerId,
            'client_name': clientName,
            'client_phone': clientPhone,
            'provider_id': providerUuid,
            'service_needed': job['title'] ?? 'Service',
            'location': job['address'] ?? job['city'] ?? '',
            'notes': job['description'] ?? '',
            'currency': job['currency'],
            'estimated_budget': job['estimated_price'],
            'status': assignment['status'] ?? job['status'] ?? 'requested',
            'created_at': assignment['created_at'] ?? job['created_at'],
            'updated_at': job['updated_at'],
          });
        }
      }
    } catch (e) {
      debugPrint('[BookingRepository.getProviderRequests]');
    }

    results.sort((a, b) {
      final da = DateTime.tryParse(a['created_at']?.toString() ?? '') ??
          DateTime(1970);
      final db = DateTime.tryParse(b['created_at']?.toString() ?? '') ??
          DateTime(1970);
      return db.compareTo(da);
    });

    return results;
  }
}
