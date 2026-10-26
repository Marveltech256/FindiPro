import 'package:flutter_test/flutter_test.dart';
import 'support/mock_backend.dart';
import 'package:http/http.dart' as http;
import 'package:findipro/repositories/booking_repository.dart';
import 'package:findipro/services/subscription_payment_service.dart';

void main() {
  group('Booking persistence', () {
    test('empty identities cause no write', () async {
      final client =
          mockBackend((_) async => throw StateError('unexpected request'));
      addTearDown(client.dispose);
      await expectLater(
          BookingRepository(client: client)
              .createHireRequest({'clientId': '', 'providerId': 'provider'}),
          throwsArgumentError);
    });

    test('failed writes never result in successful hire creation', () async {
      final client = mockBackend((_) async =>
          jsonResponse({'message': 'denied', 'code': '42501'}, 403));
      addTearDown(client.dispose);
      await expectLater(
          BookingRepository(client: client).createHireRequest(
              {'clientId': 'customer', 'providerId': 'provider'}),
          throwsA(anything));
    });

    test('unavailable legacy sources do not hide a matching jobs record',
        () async {
      final writes = <http.Request>[];
      final client = mockBackend((request) async {
        if (request.method == 'PATCH') {
          writes.add(request);
          return jsonResponse([
            {'id': 'job-1'}
          ]);
        }
        if (!request.url.path.endsWith('/jobs')) {
          return jsonResponse(
              {'message': 'missing table', 'code': '42P01'}, 404);
        }
        return jsonResponse([
          {'id': 'job-1', 'status': 'requested'}
        ]);
      });
      addTearDown(client.dispose);
      await BookingRepository(client: client)
          .updateStatus('job-1', 'cancelled');
      expect(writes.single.url.path, '/rest/v1/jobs');
      expect(writes.single.url.queryParameters['status'], 'eq.requested');
    });

    test('a denied or raced status update is not reported as successful',
        () async {
      final client = mockBackend((request) async => request.method == 'PATCH'
          ? jsonResponse([])
          : jsonResponse([
              {'id': 'booking-1', 'status': 'requested'}
            ]));
      addTearDown(client.dispose);
      await expectLater(
          BookingRepository(client: client)
              .updateStatus('booking-1', 'accepted'),
          throwsStateError);
    });
  });

  test('paid checkout cannot manufacture successful payment or entitlements',
      () async {
    final result =
        await SubscriptionPaymentService().processSubscriptionPayment(
      providerId: 'provider',
      providerName: 'Provider',
      providerEmail: 'provider@example.test',
      plan: 'premium',
      billingPeriod: 'monthly',
      region: 'Africa',
      paymentMethod: PaymentMethodType.card,
    );
    expect(result.status, PaymentResultStatus.notAvailable);
    expect(result.isSuccessful, isFalse);
    expect(result.subscription, isNull);
  });
}
