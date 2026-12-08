import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:findipro/models/user_model.dart';
import 'package:findipro/screens/admin/admin_analytics_screen.dart';
import 'package:findipro/services/analytics_service.dart';
import 'package:findipro/services/app_review_service.dart';
import 'package:findipro/services/app_share_service.dart';

void main() {
  group('AppShareService', () {
    test('uses real Android package ID com.findipro.com with UTM referrer', () {
      final url = AppShareService.playStoreUrl(
        medium: 'share_app',
        campaign: 'settings_invite',
      );
      expect(url, startsWith('https://play.google.com/store/apps/details?id='));
      expect(url, contains('id=${AppReviewService.androidPackageId}'));
      expect(url, contains('id=com.findipro.com'));
      expect(url, isNot(contains('com.findipro.app')));
      expect(url, contains('referrer=utm_source%3Dapp_share'));
      expect(url, contains('utm_medium%3Dshare_app'));
      expect(url, contains('utm_campaign%3Dsettings_invite'));
    });

    test('buildAppShareText includes tracked Play Store link', () {
      final text = AppShareService.buildAppShareText();
      expect(text, contains('FindiPro'));
      expect(text, contains('id=com.findipro.com'));
    });

    test('buildProviderShareText includes provider metadata and rating', () {
      final provider = UserModel(
        uid: 'prov-1',
        name: 'John Kato',
        email: 'john@example.com',
        phone: '+256700000000',
        role: 'provider',
        category: 'Plumbing',
        location: 'Kampala',
        rating: 4.8,
      );
      final text = AppShareService.buildProviderShareText(provider);
      expect(text, contains('John Kato'));
      expect(text, contains('4.8★'));
      expect(text, contains('Plumbing'));
      expect(text, contains('Kampala'));
      expect(text, contains('id=com.findipro.com'));
      expect(text, contains('utm_medium%3Dshare_provider'));
    });

    test('buildProviderShareText omits zero rating cleanly', () {
      final provider = UserModel(
        uid: 'prov-2',
        name: 'Sarah N.',
        email: 'sarah@example.com',
        phone: '+256700000001',
        role: 'provider',
        rating: 0.0,
      );
      final text = AppShareService.buildProviderShareText(provider);
      expect(text, contains('Sarah N.'));
      expect(text, isNot(contains('0.0★')));
    });
  });

  group('AnalyticsService usage aggregation', () {
    test('aggregates top pages, actions, active users, guests, and 24h window',
        () {
      final now = DateTime.utc(2026, 12, 8, 12, 0, 0);
      final rows = <Map<String, dynamic>>[
        {
          'event_name': 'screen_view',
          'firebase_uid': 'u1',
          'platform': 'android',
          'parameters': {'screen_name': 'explore'},
          'created_at': now.subtract(const Duration(hours: 2)).toIso8601String(),
        },
        {
          'event_name': 'screen_view',
          'firebase_uid': 'u2',
          'platform': 'android',
          'parameters': {'screen_name': 'explore'},
          'created_at': now.subtract(const Duration(hours: 5)).toIso8601String(),
        },
        {
          'event_name': 'screen_view',
          'firebase_uid': 'guest',
          'platform': 'web',
          'parameters': {'screen_name': 'provider_detail'},
          'created_at': now.subtract(const Duration(days: 3)).toIso8601String(),
        },
        {
          'event_name': 'search_performed',
          'firebase_uid': 'u1',
          'platform': 'android',
          'parameters': {'query': 'plumber'},
          'created_at': now.subtract(const Duration(hours: 1)).toIso8601String(),
        },
        {
          'event_name': 'hire_request_initiated',
          'firebase_uid': 'u2',
          'platform': 'android',
          'parameters': {'provider_id': 'p1'},
          'created_at': now.subtract(const Duration(days: 2)).toIso8601String(),
        },
      ];

      final summary = AnalyticsService.aggregateUsageRows(
        rows,
        now: now,
        windowDays: 7,
      );

      expect(summary.totalEvents, 5);
      expect(summary.eventsLast24h, 3);
      expect(summary.totalPageViews, 3);
      expect(summary.activeUsers, 2);
      expect(summary.guestEvents, 1);
      expect(summary.topPages.first.key, 'explore');
      expect(summary.topPages.first.count, 2);
      expect(summary.topPages[1].key, 'provider_detail');
      expect(summary.topPages[1].count, 1);
      expect(summary.topActions.length, 2);
      expect(summary.platformCounts['android'], 4);
      expect(summary.platformCounts['web'], 1);
    });
  });

  testWidgets('AdminAnalyticsScreen renders pages, actions, and window toggle',
      (tester) async {
    tester.view.physicalSize = const Size(412, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    int requestedDays = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: AdminAnalyticsScreen(
          loadSummary: (days) async {
            requestedDays = days;
            return AppUsageSummary(
              windowDays: days,
              totalEvents: days == 7 ? 42 : 120,
              eventsLast24h: 10,
              totalPageViews: 30,
              activeUsers: 14,
              guestEvents: 3,
              topPages: const [
                UsageCountEntry(key: 'explore', count: 18),
                UsageCountEntry(key: 'provider_detail', count: 12),
              ],
              topActions: const [
                UsageCountEntry(key: 'search_performed', count: 8),
                UsageCountEntry(key: 'hire_request_initiated', count: 4),
              ],
              platformCounts: const {'android': 39, 'web': 3},
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(requestedDays, 7);
    expect(find.text('Explore (Home)'), findsOneWidget);
    expect(find.text('Provider Profile'), findsOneWidget);
    expect(find.text('Searches'), findsOneWidget);
    expect(find.text('Hire Requests'), findsOneWidget);
    expect(find.text('42'), findsOneWidget);

    await tester.tap(find.text('Last 30 Days'));
    await tester.pumpAndSettle();

    expect(requestedDays, 30);
    expect(find.text('120'), findsOneWidget);
  });
}
