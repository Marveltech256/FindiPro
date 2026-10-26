import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:firebase_auth/firebase_auth.dart' as firebase;
import 'dart:async';
import 'backend_capabilities.dart';

/// Centralized configuration for the shared Supabase backend.
class SupabaseConfig {
  static StreamSubscription<firebase.User?>? _tokens;
  static const String supabaseUrl = 'https://jfrwwjwowjuxxvxlgaib.supabase.co';
  static const String supabaseAnonKey = 'sb_publishable_Zre0XvhBfswbi5PDIM4dTQ_XJjZtRen';
  static const String supabaseProjectRef = 'jfrwwjwowjuxxvxlgaib';
  static const String firebaseProjectId = 'findipro-7fe13';

  /// Initialize Supabase client
  static Future<void> initialize() async {
    await Supabase.initialize(
      url: supabaseUrl,
      publishableKey: supabaseAnonKey,
      debug: false,
      accessToken: BackendCapabilities.secureBackend ? () async {
        final user = firebase.FirebaseAuth.instance.currentUser;
        return user == null ? null : await user.getIdToken();
      } : null,
    );
    if (BackendCapabilities.secureBackend) {
      await _tokens?.cancel();
      _tokens=firebase.FirebaseAuth.instance.idTokenChanges().listen((user) async {
        try {
          if(user==null) { await client.realtime.disconnect(); return; }
          await client.realtime.setAuth(await user.getIdToken());
          client.realtime.connect();
        } catch (_) { /* Request-time token verification remains authoritative. */ }
      });
    }
  }

  /// Global Supabase client instance
  static SupabaseClient get client => Supabase.instance.client;

  // Native email OTP verification must not replace the marketplace's Firebase
  // identity with an unrelated Supabase Auth UUID/session.
  static final SupabaseClient _emailClient = SupabaseClient(
    supabaseUrl, supabaseAnonKey,
    authOptions: const AuthClientOptions(autoRefreshToken: false, authFlowType: AuthFlowType.implicit),
  );
  static SupabaseClient get otpClient => BackendCapabilities.secureBackend ? _emailClient : client;
}

