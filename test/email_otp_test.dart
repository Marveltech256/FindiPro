import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'support/mock_backend.dart';
import 'package:findipro/services/otp_service.dart';

void main() {
  test('successful send uses only the server OTP endpoint', () async {
    final paths = <String>[];
    final client = mockBackend((request) async {
      paths.add(request.url.path);
      expect(request.body.contains('otp_code'), isFalse);
      return jsonResponse({});
    });
    addTearDown(client.dispose);
    final result =
        await OtpService(client: client).sendOtp(email: 'user@example.test');
    expect(result.success, isTrue);
    expect(paths, ['/auth/v1/otp']);
  });
  group('Server-only OTP verification', () {
    test('delivery errors propagate without custom OTP table or email fallback',
        () async {
      final paths = <String>[];
      final client = mockBackend((request) async {
        paths.add(request.url.path);
        return jsonResponse(
            {'msg': 'rate limited', 'error_code': 'over_email_send_rate_limit'},
            429);
      });
      addTearDown(client.dispose);
      await expectLater(
          OtpService(client: client).sendOtp(email: 'user@example.test'),
          throwsA(isA<AuthException>()));
      expect(paths, ['/auth/v1/otp']);
    });

    test('short code is rejected before any request', () async {
      final client =
          mockBackend((_) async => throw StateError('unexpected request'));
      addTearDown(client.dispose);
      expect(
          (await OtpService(client: client)
                  .verifyOtp(email: 'user@example.test', enteredCode: '1234'))
              .success,
          isFalse);
    });

    test('invalid server token never falls back to reading stored codes',
        () async {
      final paths = <String>[];
      final client = mockBackend((request) async {
        paths.add(request.url.path);
        return jsonResponse(
            {'msg': 'expired', 'error_code': 'otp_expired'}, 403);
      });
      addTearDown(client.dispose);
      final result = await OtpService(client: client)
          .verifyOtp(email: 'user@example.test', enteredCode: '123456');
      expect(result.success, isFalse);
      expect(paths, ['/auth/v1/verify']);
    });
  });
}
