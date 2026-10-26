import 'package:supabase_flutter/supabase_flutter.dart';
import '../core/config/supabase_config.dart';

class OtpResult {
  final bool success;
  final String message;

  const OtpResult({required this.success, required this.message});
}

/// Server-issued email tokens only; never store or compare codes on the client.
class OtpService {
  final SupabaseClient? _client;
  OtpService({SupabaseClient? client}) : _client = client;
  SupabaseClient get _supabase => _client ?? SupabaseConfig.otpClient;

  Future<OtpResult> sendOtp({required String email, String? name}) async {
    final cleanEmail = email.trim().toLowerCase();
    if (cleanEmail.isEmpty || !cleanEmail.contains('@')) {
      throw ArgumentError('Please enter a valid email address.');
    }
    // Propagate send failures so registration does not report false success.
    await _supabase.auth
        .signInWithOtp(email: cleanEmail, shouldCreateUser: true);
    return const OtpResult(
      success: true,
      message: 'Verification code requested. Please check your inbox.',
    );
  }

  Future<OtpResult> resendOtp({required String email, String? name}) =>
      sendOtp(email: email, name: name);

  Future<bool> verifyEmailOtp(String email, String enteredOtp) async =>
      (await verifyOtp(email: email, enteredCode: enteredOtp)).success;

  Future<OtpResult> verifyOtp({
    required String email,
    required String enteredCode,
  }) async {
    final cleanEmail = email.trim().toLowerCase();
    final code = enteredCode.trim();
    if (cleanEmail.isEmpty || !RegExp(r'^\d{6}$').hasMatch(code)) {
      return const OtpResult(
          success: false,
          message: 'Please enter the complete six-digit verification code.');
    }
    try {
      final result = await _supabase.auth.verifyOTP(
        email: cleanEmail,
        token: code,
        type: OtpType.email,
      );
      if (result.user?.email?.toLowerCase() != cleanEmail ||
          result.session == null) {
        return const OtpResult(
            success: false,
            message:
                'Email verification could not be confirmed. Please request a new code.');
      }
      return const OtpResult(
          success: true, message: 'Email verified successfully!');
    } on AuthException {
      return const OtpResult(
          success: false,
          message:
              'The verification code is invalid, expired or rate limited. Please try again or request a new code.');
    } catch (_) {
      return const OtpResult(
          success: false,
          message:
              'Could not verify the code. Check your connection and try again.');
    }
  }
}
