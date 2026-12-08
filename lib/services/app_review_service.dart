import 'package:flutter/foundation.dart';
import 'package:in_app_review/in_app_review.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'analytics_service.dart';

/// Manages Google Play In-App Review prompts and direct store rating links.
///
/// Follows Google Play review policies:
/// - Never incentivizes or gates reviews.
/// - Only prompts after genuine positive milestones (e.g., submitting a 4-5★
///   provider review or completing a service request).
/// - Respects a 30-day cooldown so users are never nagged.
class AppReviewService {
  static const String androidPackageId = 'com.findipro.com';
  static const String _lastPromptKey = 'findipro_last_review_prompt_ms';
  static const Duration _cooldown = Duration(days: 30);

  static final AppReviewService _instance = AppReviewService._internal();
  factory AppReviewService() => _instance;
  AppReviewService._internal();

  final InAppReview _inAppReview = InAppReview.instance;

  /// Requests Google Play's native In-App Review dialog if eligible and outside
  /// the cooldown window. Never throws.
  Future<bool> maybeRequestReview({required String trigger}) async {
    if (kIsWeb) return false;
    try {
      final prefs = await SharedPreferences.getInstance();
      final lastMs = prefs.getInt(_lastPromptKey);
      final now = DateTime.now().toUtc();
      if (lastMs != null) {
        final elapsed = now.difference(
          DateTime.fromMillisecondsSinceEpoch(lastMs, isUtc: true),
        );
        if (elapsed < _cooldown) {
          return false;
        }
      }

      if (!await _inAppReview.isAvailable()) {
        return false;
      }

      await _inAppReview.requestReview();
      await prefs.setInt(_lastPromptKey, now.millisecondsSinceEpoch);
      AnalyticsService().logEvent(
        'in_app_review_prompted',
        parameters: {'trigger': trigger},
      );
      return true;
    } catch (e) {
      debugPrint('>>> [AppReviewService.maybeRequestReview] Skipped: $e');
      return false;
    }
  }

  /// Opens the FindiPro Google Play Store listing directly (e.g. from Settings).
  Future<void> openStoreListing() async {
    AnalyticsService().logEvent('store_listing_opened');
    try {
      if (!kIsWeb) {
        await _inAppReview.openStoreListing();
        return;
      }
    } catch (e) {
      debugPrint('>>> [AppReviewService.openStoreListing] Fallback: $e');
    }
    final uri = Uri.parse(
      'https://play.google.com/store/apps/details?id=$androidPackageId',
    );
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }
}
