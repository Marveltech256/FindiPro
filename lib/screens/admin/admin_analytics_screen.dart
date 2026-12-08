import 'package:flutter/material.dart';

import '../../services/analytics_service.dart';

/// Displays detailed app usage, page/screen interactions, and conversion funnel
/// metrics for administrators.
class AdminAnalyticsScreen extends StatefulWidget {
  final Future<AppUsageSummary> Function(int days)? loadSummary;

  const AdminAnalyticsScreen({super.key, this.loadSummary});

  @override
  State<AdminAnalyticsScreen> createState() => _AdminAnalyticsScreenState();

  /// Converts internal screen keys into readable labels for the admin UI.
  static String formatScreenLabel(String key) {
    const labels = <String, String>{
      'explore': 'Explore (Home)',
      'categories': 'Categories',
      'messages': 'Messages Inbox',
      'profile': 'Profile',
      'provider_detail': 'Provider Profile',
      'category_providers': 'Category Listings',
      'chat': 'Chat Screen',
      'request_hire': 'Request Hire',
      'request_quotation': 'Request Quotation',
      'my_requests': 'My Requests',
      'saved_providers': 'Saved Providers',
      'settings': 'Settings',
    };
    return labels[key] ?? _titleCase(key);
  }

  /// Converts internal event names into readable action labels.
  static String formatActionLabel(String key) {
    const labels = <String, String>{
      'search_performed': 'Searches',
      'provider_profile_viewed': 'Provider Views',
      'chat_message_sent': 'Messages Sent',
      'hire_request_initiated': 'Hire Requests',
      'quotation_requested': 'Quotations Requested',
      'sign_up_completed': 'Sign-Ups Completed',
      'verification_submitted': 'Verifications Submitted',
      'app_shared': 'App & Profile Shares',
      'location_permission': 'Location Permission Prompts',
      'in_app_review_prompted': 'Play Review Prompts',
      'store_listing_opened': 'Play Store Opened',
    };
    return labels[key] ?? _titleCase(key);
  }

  static String _titleCase(String raw) {
    final cleaned = raw.replaceAll(RegExp(r'[_-]+'), ' ').trim();
    if (cleaned.isEmpty) return 'Other';
    return cleaned
        .split(' ')
        .where((p) => p.isNotEmpty)
        .map((p) => '${p[0].toUpperCase()}${p.substring(1)}')
        .join(' ');
  }
}

class _AdminAnalyticsScreenState extends State<AdminAnalyticsScreen> {
  int _selectedDays = 7;
  bool _loading = true;
  AppUsageSummary _summary = AppUsageSummary.empty();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final loader = widget.loadSummary ??
          (days) => AnalyticsService().getUsageSummary(days: days);
      final data = await loader(_selectedDays);
      if (mounted) {
        setState(() {
          _summary = data;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _changeWindow(int days) {
    if (_selectedDays == days) return;
    setState(() => _selectedDays = days);
    _load();
  }

  Widget _statCard(String label, String value, IconData icon, Color color) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.cardTheme.color ?? theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: theme.colorScheme.outline.withAlpha(40)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Icon(icon, color: color, size: 20),
              Text(
                value,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: theme.colorScheme.onSurface,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  Widget _breakdownCard({
    required String title,
    required String emptyText,
    required List<UsageCountEntry> entries,
    required String Function(String) labelBuilder,
    required Color barColor,
    int? totalForPercent,
  }) {
    final theme = Theme.of(context);
    final maxCount = entries.isEmpty ? 1 : entries.first.count;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            if (entries.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  emptyText,
                  style: TextStyle(
                    fontSize: 13,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              )
            else
              ...entries.take(12).map((entry) {
                final ratio = maxCount > 0 ? entry.count / maxCount : 0.0;
                final pct = (totalForPercent != null && totalForPercent > 0)
                    ? ' (${((entry.count / totalForPercent) * 100).round()}%)'
                    : '';
                return Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              labelBuilder(entry.key),
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          Text(
                            '${entry.count}$pct',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                              color: theme.colorScheme.onSurface,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value: ratio.clamp(0.0, 1.0),
                          minHeight: 7,
                          backgroundColor:
                              theme.colorScheme.surfaceContainerHighest,
                          valueColor: AlwaysStoppedAnimation<Color>(barColor),
                        ),
                      ),
                    ],
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('App Usage & Page Analytics'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Refresh Analytics',
            onPressed: _load,
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ChoiceChip(
                  label: const Text('Last 7 Days'),
                  selected: _selectedDays == 7,
                  onSelected: (_) => _changeWindow(7),
                ),
                ChoiceChip(
                  label: const Text('Last 30 Days'),
                  selected: _selectedDays == 30,
                  onSelected: (_) => _changeWindow(30),
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (_loading)
              const Center(
                child: Padding(
                  padding: EdgeInsets.all(32),
                  child: CircularProgressIndicator(),
                ),
              )
            else ...[
              GridView.count(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                crossAxisCount: 2,
                crossAxisSpacing: 10,
                mainAxisSpacing: 10,
                childAspectRatio: 1.6,
                children: [
                  _statCard(
                    'Total Interactions',
                    '${_summary.totalEvents}',
                    Icons.touch_app_outlined,
                    const Color(0xFF06B6D4),
                  ),
                  _statCard(
                    'Last 24 Hours',
                    '${_summary.eventsLast24h}',
                    Icons.bolt_outlined,
                    Colors.green,
                  ),
                  _statCard(
                    'Active Users',
                    '${_summary.activeUsers}',
                    Icons.people_alt_outlined,
                    Colors.indigo,
                  ),
                  _statCard(
                    'Page Views',
                    '${_summary.totalPageViews}',
                    Icons.pageview_outlined,
                    Colors.purple,
                  ),
                ],
              ),
              const SizedBox(height: 16),
              _breakdownCard(
                title: 'Most Visited Pages',
                emptyText:
                    'No page views recorded in the last $_selectedDays days yet.',
                entries: _summary.topPages,
                labelBuilder: AdminAnalyticsScreen.formatScreenLabel,
                barColor: const Color(0xFF06B6D4),
                totalForPercent: _summary.totalPageViews,
              ),
              const SizedBox(height: 12),
              _breakdownCard(
                title: 'User Actions & Conversions',
                emptyText:
                    'No action events recorded in the last $_selectedDays days yet.',
                entries: _summary.topActions,
                labelBuilder: AdminAnalyticsScreen.formatActionLabel,
                barColor: const Color(0xFF10B981),
              ),
              const SizedBox(height: 12),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Platforms & Guests',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 10),
                      if (_summary.platformCounts.isEmpty)
                        Text(
                          'No platform data recorded yet.',
                          style: TextStyle(
                            fontSize: 13,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        )
                      else
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            ..._summary.platformCounts.entries.map(
                              (e) => Chip(
                                avatar: Icon(
                                  e.key == 'android'
                                      ? Icons.android
                                      : (e.key == 'web'
                                          ? Icons.public
                                          : Icons.phone_iphone),
                                  size: 16,
                                ),
                                label: Text(
                                  '${e.key.toUpperCase()}: ${e.value}',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w600),
                                ),
                              ),
                            ),
                            if (_summary.guestEvents > 0)
                              Chip(
                                avatar: const Icon(Icons.person_off_outlined,
                                    size: 16),
                                label: Text(
                                  'Guest events: ${_summary.guestEvents}',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w600),
                                ),
                              ),
                          ],
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
