import 'package:flutter/widgets.dart';

import 'analytics_service.dart';

/// Automatically logs `screen_view` events when named routes are pushed or
/// replaced in the app's root Navigator.
class AnalyticsRouteObserver extends NavigatorObserver {
  void _trackRoute(Route<dynamic>? route) {
    if (route is! PageRoute) return;
    final rawName = route.settings.name?.trim();
    if (rawName == null || rawName.isEmpty || rawName == '/') return;
    final normalized = rawName.startsWith('/') ? rawName.substring(1) : rawName;
    if (normalized.isNotEmpty) {
      AnalyticsService().logScreenView(normalized);
    }
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPush(route, previousRoute);
    _trackRoute(route);
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    super.didReplace(newRoute: newRoute, oldRoute: oldRoute);
    _trackRoute(newRoute);
  }
}
