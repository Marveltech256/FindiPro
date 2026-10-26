import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:findipro/core/utils/uuid_utils.dart';
import 'package:findipro/core/widgets/provider_trust_card.dart';
import 'package:findipro/models/provider_trust.dart';
import 'package:findipro/models/review_model.dart';
import 'package:findipro/models/user_model.dart';
import 'package:findipro/repositories/provider_trust_repository.dart';
import 'package:findipro/repositories/review_repository.dart';
import 'package:findipro/repositories/booking_repository.dart';
import 'package:findipro/repositories/verification_repository.dart';
import 'package:findipro/services/report_service.dart';
import 'package:findipro/services/admin_service.dart';
import 'package:findipro/services/review_eligibility.dart';
import 'package:findipro/services/verification_requirements.dart';
import 'support/mock_backend.dart';

const customer = '11111111-1111-4111-8111-111111111111';
const provider = '22222222-2222-4222-8222-222222222222';
const other = '33333333-3333-4333-8333-333333333333';
const work = '44444444-4444-4444-8444-444444444444';
const secondWork = '55555555-5555-4555-8555-555555555555';
const requestId = '66666666-6666-4666-8666-666666666666';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  group('Meaningful trust evidence', () {
    test('explicit pending or rejection overrides old verified booleans', () {
      for (final status in ['pending', 'rejected', 'suspended', null]) {
        final user = UserModel(
            uid: provider,
            name: 'Provider',
            email: '',
            role: 'provider',
            verified: true,
            verificationStatus: status);
        expect(user.isVerifiedBadge, false);
      }
      expect(
          const UserModel(
                  uid: provider,
                  name: 'Provider',
                  email: '',
                  role: 'provider',
                  verificationStatus: 'approved')
              .isVerifiedBadge,
          true);
    });
    test('a subscription does not grant identity verification', () {
      expect(
          const UserModel(
                  uid: provider,
                  name: 'Provider',
                  email: '',
                  role: 'provider',
                  plan: 'premium',
                  premium: true)
              .isVerifiedBadge,
          false);
    });
    test('malformed review ratings never become five stars', () {
      for (final value in [
        null,
        'wrong',
        6,
        0,
        2.5,
        double.nan,
        double.infinity
      ]) {
        expect(ReviewModel.fromMap({'rating': value}).rating, 0);
      }
      expect(ReviewModel.fromMap({'rating': '4'}).rating, 4);
    });
    test('response rate remains unknown without a consistent denominator', () {
      expect(const ProviderTrust().responseRate, isNull);
      expect(
          const ProviderTrust(eligibleRequests: 0, answeredRequests: 0)
              .responseRate,
          isNull);
      expect(
          const ProviderTrust(eligibleRequests: 2, answeredRequests: 3)
              .responseRate,
          isNull);
      expect(
          const ProviderTrust(eligibleRequests: 4, answeredRequests: 3)
              .responseRate,
          .75);
      expect(ProviderTrust.fromMap({'completed_job_rating': 'NaN'}).rating,
          isNull);
    });
    test('country guidance uses the saved service country', () {
      expect(VerificationRequirements.forCountry(' ke ').guidance,
          contains('Kenya'));
      expect(VerificationRequirements.forCountry('UG').guidance,
          contains('Uganda'));
      expect(VerificationRequirements.forCountry(null).guidance,
          contains('Government-issued'));
      expect(VerificationRequirements.forCountry('UG').guidance,
          contains('separately'));
    });
    test('failed summary RPC is unknown rather than zero', () async {
      final client = mockBackend((_) async =>
          jsonResponse({'code': 'PGRST202', 'message': 'missing'}, 404));
      addTearDown(client.dispose);
      final result =
          await ProviderTrustRepository(client: client).getSummary(provider);
      expect(result.completedJobs, isNull);
      expect(result.identity, IdentityReviewState.unavailable);
    });
    test('summary uses only the aggregate RPC', () async {
      final client = mockBackend((r) async {
        expect(r.url.path, '/rest/v1/rpc/get_provider_trust');
        expect(jsonDecode(r.body)['p_provider_id'], provider);
        return jsonResponse({
          'identity_status': 'pending',
          'completed_jobs': 7,
          'eligible_requests': 4,
          'answered_requests': 3
        });
      });
      addTearDown(client.dispose);
      final result =
          await ProviderTrustRepository(client: client).getSummary(provider);
      expect(result.identity, IdentityReviewState.pending);
      expect(result.completedJobs, 7);
      expect(result.responseRate, .75);
    });
    testWidgets('compact card distinguishes missing evidence and paid plans',
        (tester) async {
      await tester.pumpWidget(const MaterialApp(
          home: Scaffold(body: ProviderTrustCard(trust: ProviderTrust()))));
      expect(find.text('Verification evidence unavailable'), findsOneWidget);
      expect(find.text('Completed jobs: not available'), findsOneWidget);
      expect(find.text('Paid plans do not verify identity.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
  group('Completed-work eligibility', () {
    Map<String, dynamic> row(
            {String status = 'completed',
            String owner = customer,
            String? technician = provider}) =>
        {'status': status, 'customer_id': owner, 'provider_id': technician};
    test('rejects uncompleted, unrelated and self-review work', () {
      for (final item in [
        row(status: 'accepted'),
        row(owner: other),
        row(technician: other)
      ]) {
        expect(
            () => ReviewEligibility.requireCompleted(item,
                customer: customer, provider: provider),
            throwsStateError);
      }
      expect(
          () => ReviewEligibility.requireCompleted(row(owner: provider),
              customer: provider, provider: provider),
          throwsStateError);
    });
    test(
        'checks every customer marker rather than accepting one matching field',
        () {
      expect(
          () => ReviewEligibility.requireCompleted(
              {...row(), 'client_id': other},
              customer: customer, provider: provider),
          throwsStateError);
    });
    test('recognizes any genuine assignment, including the second assignment',
        () {
      expect(
          () => ReviewEligibility.requireCompleted(row(technician: null),
                  customer: customer,
                  provider: provider,
                  assignments: [
                    {'technician_id': other},
                    {'provider_id': provider}
                  ]),
          returnsNormally);
    });
    test('recognizes the business owner when the booking has no provider id',
        () {
      expect(
          () => ReviewEligibility.requireCompleted(row(technician: null),
              customer: customer, provider: provider, businessOwner: provider),
          returnsNormally);
    });
    test('canonical Firebase and UUID identity comparison is stable', () {
      expect(
          ReviewEligibility.same(
              UuidUtils.firebaseUidToUuid('firebase-customer'),
              'firebase-customer'),
          true);
      expect(ReviewEligibility.same(null, customer), false);
    });
    test('review repository rejects caller impersonation before writing',
        () async {
      final client = mockBackend(
          (_) async => throw StateError('No network request expected'));
      addTearDown(client.dispose);
      final repo = ReviewRepository(client: client, currentUserId: () => other);
      await expectLater(
          repo.addReview(
              customerId: customer,
              providerId: provider,
              rating: 5,
              jobId: work),
          throwsStateError);
    });
    test('review repository requires a completed-work anchor', () async {
      final client = mockBackend(
          (_) async => throw StateError('No network request expected'));
      addTearDown(client.dispose);
      await expectLater(
          ReviewRepository(client: client, currentUserId: () => customer)
              .addReview(customerId: customer, providerId: provider, rating: 5),
          throwsStateError);
    });
    test('duplicate query failures fail closed', () async {
      final client = mockBackend((_) async =>
          jsonResponse({'message': 'denied', 'code': '42501'}, 403));
      addTearDown(client.dispose);
      await expectLater(
          ReviewRepository(client: client, currentUserId: () => customer)
              .hasReviewed(customerId: customer, jobId: work),
          throwsA(anything));
    });
    test('duplicate checks are per work, allowing another completed service',
        () async {
      final client = mockBackend((r) async {
        expect(r.url.queryParameters['customer_id'], 'eq.$customer');
        expect(r.url.queryParameters.containsKey('provider_id'), false);
        return jsonResponse(r.url.queryParameters['job_id'] == 'eq.$work'
            ? [
                {'id': requestId}
              ]
            : []);
      });
      addTearDown(client.dispose);
      final repo =
          ReviewRepository(client: client, currentUserId: () => customer);
      expect(
          await repo.hasReviewed(
              customerId: customer, jobId: work, providerId: provider),
          true);
      expect(
          await repo.hasReviewed(
              customerId: customer, jobId: secondWork, providerId: provider),
          false);
    });
    test(
        'new review preserves hire-request link and never writes aggregate rating',
        () async {
      Map<String, dynamic>? saved;
      final client = mockBackend((r) async {
        switch (r.url.path) {
          case '/rest/v1/hire_requests':
            return jsonResponse({
              'id': work,
              'client_id': customer,
              'provider_id': provider,
              'status': 'completed'
            });
          case '/rest/v1/reviews':
            if (r.method == 'POST') {
              saved = jsonDecode(r.body) as Map<String, dynamic>;
              return jsonResponse({'id': requestId});
            }
            return jsonResponse([]);
          case '/rest/v1/notifications':
            return jsonResponse(
                {'message': 'not available', 'code': '42501'}, 403);
          default:
            throw StateError('Unexpected table write/read: ${r.url.path}');
        }
      });
      addTearDown(client.dispose);
      await ReviewRepository(client: client, currentUserId: () => customer)
          .addReview(
              customerId: customer,
              providerId: provider,
              hireRequestId: work,
              rating: 4);
      expect(saved?['hire_request_id'], work);
      expect(saved?['rating'], 4);
      expect(saved?.containsKey('job_id'), false);
    });
    test('review evidence permission errors do not fall back to broader reads',
        () async {
      var calls = 0;
      final client = mockBackend((_) async {
        calls++;
        return jsonResponse({'message': 'denied', 'code': '42501'}, 403);
      });
      addTearDown(client.dispose);
      await expectLater(
          ReviewRepository(client: client).getProviderReviews(provider),
          throwsA(anything));
      expect(calls, 1);
    });
  });
  group('Reports and blocking', () {
    test('blocks use the existing unique pair and are safe to repeat',
        () async {
      var calls = 0;
      final client = mockBackend((r) async {
        calls++;
        expect(r.url.path, '/rest/v1/blocked_users');
        expect(r.url.queryParameters['on_conflict'], 'user_id,blocked_user_id');
        final body = jsonDecode(r.body);
        expect(body['user_id'], customer);
        expect(body['blocked_user_id'], provider);
        return jsonResponse({});
      });
      addTearDown(client.dispose);
      final service = ReportService.forTesting(
          client: client, currentUserId: () => customer);
      addTearDown(service.dispose);
      expect(await service.blockUser(userId: customer, blockedUserId: provider),
          true);
      expect(await service.blockUser(userId: customer, blockedUserId: provider),
          true);
      expect(calls, 2);
    });
    test('cannot block or report as another signed-in user', () async {
      final client =
          mockBackend((_) async => throw StateError('No request expected'));
      addTearDown(client.dispose);
      final service =
          ReportService.forTesting(client: client, currentUserId: () => other);
      addTearDown(service.dispose);
      expect(await service.blockUser(userId: customer, blockedUserId: provider),
          false);
      expect(
          await service.submitReport(
              reporterId: customer, reportedUserId: provider, reason: 'Spam'),
          false);
    });
    test('blocking works in both directions', () async {
      final client = mockBackend((_) async => jsonResponse([
            {'user_id': provider, 'blocked_user_id': customer}
          ]));
      addTearDown(client.dispose);
      final service = ReportService.forTesting(
          client: client, currentUserId: () => customer);
      addTearDown(service.dispose);
      expect(
          await service.isUserBlocked(userId: customer, otherUserId: provider),
          true);
    });
    test('blocking lookup errors never mean contact is allowed', () async {
      final client = mockBackend(
          (_) async => jsonResponse({'message': 'unavailable'}, 503));
      addTearDown(client.dispose);
      final service = ReportService.forTesting(
          client: client, currentUserId: () => customer);
      addTearDown(service.dispose);
      await expectLater(
          service.isUserBlocked(userId: customer, otherUserId: provider),
          throwsA(anything));
    });
    test('disputes reject an unrelated service', () async {
      final client = mockBackend((r) async {
        expect(r.method, 'GET');
        return jsonResponse({
          'id': work,
          'client_id': other,
          'provider_id': provider,
          'status': 'completed'
        });
      });
      addTearDown(client.dispose);
      final service = ReportService.forTesting(
          client: client, currentUserId: () => customer);
      addTearDown(service.dispose);
      expect(
          await service.submitDispute(
              reporterId: customer,
              reportedUserId: provider,
              source: 'hire_requests',
              workId: work,
              details: 'Service was not delivered.'),
          false);
    });
    test('disputes persist the correct source reference', () async {
      Map<String, dynamic>? saved;
      final client = mockBackend((r) async {
        if (r.method == 'GET') {
          return jsonResponse(
              {'id': work, 'client_id': customer, 'provider_id': provider});
        }
        saved = jsonDecode(r.body) as Map<String, dynamic>;
        return jsonResponse({});
      });
      addTearDown(client.dispose);
      final service = ReportService.forTesting(
          client: client, currentUserId: () => customer);
      addTearDown(service.dispose);
      expect(
          await service.submitDispute(
              reporterId: customer,
              reportedUserId: provider,
              source: 'hire_requests',
              workId: work,
              details: 'Service was not delivered.'),
          true);
      expect(saved?['hire_request_id'], work);
      expect(saved?['report_kind'], 'dispute');
    });
  });
  group('Plan and report administration', () {
    test('changing a paid tier never writes identity approval fields',
        () async {
      var calls = 0;
      final client = mockBackend((r) async {
        calls++;
        final body = jsonDecode(r.body) as Map<String, dynamic>;
        expect(body.containsKey('verified'), false);
        expect(body.containsKey('is_verified'), false);
        expect(body.containsKey('verification_status'), false);
        expect(body['plan'], 'premium');
        return jsonResponse([
          {'id': provider}
        ]);
      });
      addTearDown(client.dispose);
      await AdminService(client: client).updateProviderPlanAndBadge(
          uid: provider, plan: 'premium', isVerified: true, isPremium: true);
      expect(calls, 2);
    });
    test('terminal report decisions cannot be overwritten', () async {
      final client =
          mockBackend((_) async => throw StateError('No request expected'));
      addTearDown(client.dispose);
      await expectLater(
          AdminService(client: client).resolveReport(work, 'dismissed',
              expectedStatus: 'resolved', actionTaken: 'A changed decision.'),
          throwsArgumentError);
    });
    test('moderation saves use the previous state and confirm a matching row',
        () async {
      final client = mockBackend((r) async {
        expect(r.url.queryParameters['status'], 'eq.pending');
        expect(
            jsonDecode(r.body)['action_taken'], 'Reviewed service evidence.');
        return jsonResponse([]);
      });
      addTearDown(client.dispose);
      await expectLater(
          AdminService(client: client).resolveReport(work, 'resolved',
              actionTaken: 'Reviewed service evidence.'),
          throwsStateError);
    });
  });
  test('request history survives unavailable business ownership enrichment',
      () async {
    final client = mockBackend((r) async {
      if (r.url.path == '/rest/v1/bookings') {
        return jsonResponse([
          {
            'id': work,
            'client_id': customer,
            'customer_id': customer,
            'provider_id': null,
            'business_id': secondWork,
            'status': 'completed'
          }
        ]);
      }
      if (r.url.path == '/rest/v1/businesses') {
        return jsonResponse({'code': '42501', 'message': 'denied'}, 403);
      }
      return jsonResponse([]);
    });
    addTearDown(client.dispose);
    final requests =
        await BookingRepository(client: client, secureBackend: false)
            .getClientRequests(customer);
    expect(requests, hasLength(1));
    expect(requests.single['id'], work);
    expect(requests.single['source_table'], 'bookings');
  });
  group('Verification decisions', () {
    test('checks request/provider link before any update', () async {
      final client = mockBackend((r) async {
        expect(r.method, 'GET');
        return jsonResponse(r.url.queryParameters['select'] == 'id'
            ? [
                {'id': requestId}
              ]
            : {
                'id': requestId,
                'provider_id': other,
                'status': 'pending',
                'id_front_url': 'front'
              });
      });
      addTearDown(client.dispose);
      await expectLater(
          VerificationRepository(client: client)
              .approveRequest(requestId, provider),
          throwsStateError);
    });
    test('stale or inaccessible approval never reports success', () async {
      final client = mockBackend((r) async {
        if (r.method == 'PATCH') {
          expect(r.url.queryParameters['provider_id'], 'eq.$provider');
          expect(r.url.queryParameters['status'], 'eq.pending');
          return jsonResponse([]);
        }
        return jsonResponse(r.url.queryParameters['select'] == 'id'
            ? [
                {'id': requestId}
              ]
            : {
                'id': requestId,
                'provider_id': provider,
                'status': 'pending',
                'id_front_url': 'front'
              });
      });
      addTearDown(client.dispose);
      await expectLater(
          VerificationRepository(client: client)
              .approveRequest(requestId, provider),
          throwsStateError);
    });
    test('business approval requires separate credential evidence', () async {
      final client = mockBackend((r) async {
        expect(r.method, 'GET');
        return jsonResponse(r.url.queryParameters['select'] == 'id'
            ? [
                {'id': requestId}
              ]
            : {
                'id': requestId,
                'provider_id': provider,
                'status': 'pending',
                'id_front_url': 'front'
              });
      });
      addTearDown(client.dispose);
      await expectLater(
          VerificationRepository(client: client)
              .approveRequest(requestId, provider, businessReviewed: true),
          throwsStateError);
    });
    test('rejections need meaningful feedback', () async {
      final client =
          mockBackend((_) async => throw StateError('No request expected'));
      addTearDown(client.dispose);
      expect(
          () => VerificationRepository(client: client)
              .rejectRequest(requestId, provider),
          throwsArgumentError);
    });
  });
}
