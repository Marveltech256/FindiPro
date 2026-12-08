import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/user_model.dart';
import 'analytics_service.dart';
import 'app_review_service.dart';

/// Handles native Android sharing (WhatsApp, SMS, etc.) of the FindiPro app and
/// provider profiles with UTM-tracked Google Play Store links.
class AppShareService {
  static const MethodChannel _channel = MethodChannel('com.findipro.com/share');

  static final AppShareService _instance = AppShareService._internal();
  factory AppShareService() => _instance;
  AppShareService._internal();

  /// Builds a UTM-tracked Google Play Store install URL for [androidPackageId].
  static String playStoreUrl({
    required String medium,
    String? campaign,
  }) {
    final referrerParts = <String>[
      'utm_source=app_share',
      'utm_medium=$medium',
      if (campaign != null && campaign.isNotEmpty) 'utm_campaign=$campaign',
    ];
    final encodedReferrer = Uri.encodeComponent(referrerParts.join('&'));
    return 'https://play.google.com/store/apps/details'
        '?id=${AppReviewService.androidPackageId}&referrer=$encodedReferrer';
  }

  /// Builds the shareable text for inviting someone to FindiPro.
  static String buildAppShareText() {
    final url = playStoreUrl(medium: 'share_app', campaign: 'settings_invite');
    return 'Find trusted local plumbers, electricians, mechanics, cleaners & more near you on FindiPro:\n$url';
  }

  /// Builds the shareable text for a specific service provider.
  static String buildProviderShareText(UserModel provider) {
    final category = (provider.category ?? '').trim();
    final location = (provider.location ?? '').trim();
    final details = <String>[
      if (category.isNotEmpty) category,
      if (location.isNotEmpty) location,
    ].join(' • ');
    final ratingLine = provider.rating > 0
        ? ' (${provider.rating.toStringAsFixed(1)}★)'
        : '';
    final header = details.isNotEmpty
        ? '${provider.name}$ratingLine — $details'
        : '${provider.name}$ratingLine';
    final url =
        playStoreUrl(medium: 'share_provider', campaign: 'provider_profile');
    return 'Check out $header on FindiPro. Find, chat and request quotes from local service providers:\n$url';
  }

  Future<void> _shareNative(String text, {required String subject}) async {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      try {
        await _channel.invokeMethod<bool>('shareText', <String, String>{
          'text': text,
          'subject': subject,
        });
        return;
      } catch (e) {
        debugPrint('>>> [AppShareService._shareNative] Fallback to clipboard: $e');
      }
    }
    await Clipboard.setData(ClipboardData(text: text));
  }

  /// Opens the native Android share sheet to share the FindiPro app.
  Future<void> shareApp() async {
    final text = buildAppShareText();
    await _shareNative(
      text,
      subject: 'FindiPro — Find Local Service Providers',
    );
    AnalyticsService().logShare(targetType: 'app');
  }

  /// Opens the native Android share sheet to share a specific [provider].
  Future<void> shareProvider(UserModel provider) async {
    final text = buildProviderShareText(provider);
    await _shareNative(
      text,
      subject: '${provider.name} on FindiPro',
    );
    AnalyticsService().logShare(
      targetType: 'provider',
      targetId: provider.uid,
    );
  }
}
