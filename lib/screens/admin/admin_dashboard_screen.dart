import 'package:firebase_auth/firebase_auth.dart';
import '../../core/config/marketplace_capabilities.dart';
import '../work/business_tools_screen.dart';
import 'package:flutter/material.dart';
import '../../core/config/supabase_config.dart';
import '../../repositories/user_repository.dart';
import '../../services/admin_service.dart';
import '../../services/analytics_service.dart';
import '../../services/auth_service.dart';
import 'admin_analytics_screen.dart';
import 'admin_jobs_screen.dart';
import 'admin_payments_screen.dart';
import 'admin_reviews_screen.dart';
import 'admin_services_screen.dart';
import 'admin_users_screen.dart';
import 'admin_add_provider_screen.dart';
import 'verification_requests_screen.dart';

class AdminDashboardScreen extends StatefulWidget {
  const AdminDashboardScreen({super.key, this.service, this.checkAccess});
  final AdminService? service;
  final Future<bool> Function()? checkAccess;

  @override
  State<AdminDashboardScreen> createState() => _AdminDashboardScreenState();
}

class _AdminDashboardScreenState extends State<AdminDashboardScreen> {
  late final AdminService _adminService;
  final UserRepository _userRepo = UserRepository();
  AdminMetrics? _metrics;
  AppUsageSummary? _usage;
  bool _loading = true;
  bool _authorized = false;

  @override
  void initState() {
    super.initState();
    _adminService = widget.service ?? AdminService();
    _checkAccessAndLoad();
  }

  Future<void> _checkAccessAndLoad() async {
    if (widget.checkAccess != null) {
      final allowed = await widget.checkAccess!();
      if (!mounted || !allowed) return;
      setState(() => _authorized = true);
      await _loadMetrics();
      return;
    }
    final firebaseUser = FirebaseAuth.instance.currentUser;
    if (firebaseUser == null) {
      if (mounted) Navigator.of(context).maybePop();
      return;
    }

    final userModel = await _userRepo.getUser(firebaseUser.uid);
    final isAdmin =
        userModel != null && (userModel.isAdmin || userModel.role == 'admin');

    if (!isAdmin) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Access Denied: Administrator privileges required.'),
            backgroundColor: Colors.red,
          ),
        );
        if (Navigator.canPop(context)) {
          Navigator.pop(context);
        }
      }
      return;
    }

    if (mounted) {
      setState(() => _authorized = true);
    }
    await _loadMetrics();
  }

  Future<void> _loadMetrics() async {
    setState(() => _loading = true);
    try {
      final metrics = await _adminService.getDashboardMetrics();
      final usage = await AnalyticsService().getUsageSummary(days: 7);
      if (mounted) {
        setState(() {
          _metrics = metrics;
          _usage = usage;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _addProvider() async {
    await Navigator.push<bool>(context, MaterialPageRoute(
      builder: (_) => AdminAddProviderScreen(service: _adminService)));
    if (mounted) await _loadMetrics();
  }

  Widget _metricCard(String label, String value, IconData icon, Color color) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.cardTheme.color ?? theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: theme.colorScheme.outline.withAlpha(40)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Icon(icon, color: color, size: 22),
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

  Widget _tile(
      BuildContext context, String title, IconData icon, VoidCallback onTap,
      {String? badge}) {
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: ListTile(
        leading: Icon(icon, color: const Color(0xFF06B6D4)),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (badge != null && badge.isNotEmpty && badge != '0')
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                margin: const EdgeInsets.only(right: 8),
                decoration: BoxDecoration(
                  color: Colors.red,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  badge,
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.bold),
                ),
              ),
            const Icon(Icons.chevron_right),
          ],
        ),
        onTap: onTap,
      ),
    );
  }

  void _showReportsDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('User Reports'),
        content: FutureBuilder<List<Map<String, dynamic>>>(
          future: () async {
            try {
              final res = await SupabaseConfig.client
                  .from('reports')
                  .select()
                  .order('created_at', ascending: false)
                  .limit(20);
              return List<Map<String, dynamic>>.from(res);
            } catch (_) {
              rethrow;
            }
          }(),
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return const Text('Unable to load reports. Please retry.');
            }
            if (!snapshot.hasData) {
              return const Center(child: CircularProgressIndicator.adaptive());
            }
            final reports = snapshot.data!;
            if (reports.isEmpty) {
              return const Text('No user reports submitted yet.');
            }
            return SizedBox(
              width: double.maxFinite,
              height: 250,
              child: ListView.builder(
                itemCount: reports.length,
                itemBuilder: (context, i) {
                  final r = reports[i];
                  return ListTile(
                    onTap: () async {
                      await _reviewReport(r);
                      if (context.mounted) Navigator.pop(context);
                    },
                    title: Text(
                        (r['reason'] ?? r['title'] ?? 'Report').toString()),
                    subtitle: Text((r['status'] ?? 'pending').toString()),
                  );
                },
              ),
            );
          },
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close')),
        ],
      ),
    );
  }

  Future<void> _reviewReport(Map<String, dynamic> report) async {
    final previous = (report['status'] ?? 'pending').toString();
    final terminal = !['pending', 'investigating'].contains(previous);
    String next = previous == 'pending' ? 'investigating' : 'resolved';
    String notes = report['action_taken']?.toString() ?? '';
    bool saving = false;
    await showDialog<void>(
        context: context,
        builder: (dialog) => StatefulBuilder(
            builder: (ctx, update) => AlertDialog(
                  title: Text(report['reason']?.toString() ?? 'Report'),
                  content: SizedBox(
                      width: 420,
                      child: SingleChildScrollView(
                          child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                            Text(report['details']?.toString() ??
                                'No additional details'),
                            const SizedBox(height: 12),
                            Text('Status: $previous'),
                            if (report['job_id'] != null)
                              Text('Job: ${report['job_id']}'),
                            if (report['booking_id'] != null)
                              Text('Booking: ${report['booking_id']}'),
                            if (report['hire_request_id'] != null)
                              Text('Request: ${report['hire_request_id']}'),
                            if (!terminal)
                              DropdownButtonFormField<String>(
                                  initialValue: next,
                                  items: [
                                    if (previous == 'pending')
                                      const DropdownMenuItem(
                                          value: 'investigating',
                                          child: Text('Investigating')),
                                    const DropdownMenuItem(
                                        value: 'resolved',
                                        child: Text('Resolved')),
                                    const DropdownMenuItem(
                                        value: 'dismissed',
                                        child: Text('Dismissed')),
                                  ],
                                  onChanged: saving
                                      ? null
                                      : (v) {
                                          if (v != null) update(() => next = v);
                                        }),
                            TextFormField(
                                initialValue: notes,
                                onChanged: (value) => notes = value,
                                readOnly: terminal || saving,
                                maxLength: 5000,
                                maxLines: 3,
                                decoration: const InputDecoration(
                                    labelText:
                                        'Review notes and action taken')),
                          ]))),
                  actions: [
                    TextButton(
                        onPressed: saving ? null : () => Navigator.pop(dialog),
                        child: const Text('Close')),
                    if (!terminal)
                      ElevatedButton(
                          onPressed: saving
                              ? null
                              : () async {
                                  if (notes.trim().length < 10) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                        const SnackBar(
                                            content: Text(
                                                'Add at least 10 characters of review notes.')));
                                    return;
                                  }
                                  update(() => saving = true);
                                  try {
                                    await _adminService.resolveReport(
                                        report['id'].toString(), next,
                                        expectedStatus: previous,
                                        actionTaken: notes);
                                    if (dialog.mounted) Navigator.pop(dialog);
                                  } catch (_) {
                                    if (ctx.mounted) {
                                      update(() => saving = false);
                                    }
                                    if (mounted) {
                                      ScaffoldMessenger.of(context)
                                          .showSnackBar(const SnackBar(
                                              content: Text(
                                                  'Could not save. Refresh the report and retry.')));
                                    }
                                  }
                                },
                          child: Text(saving ? 'Saving...' : 'Save review')),
                  ],
                )));
  }

  @override
  Widget build(BuildContext context) {
    if (!_authorized) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator.adaptive()),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Admin Dashboard'),
        actions: [
          IconButton(
            icon: const Icon(Icons.person_add_alt_1),
            tooltip: 'Add Service Provider',
            onPressed: _addProvider,
          ),
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _loadMetrics,
            tooltip: 'Refresh Metrics',
          ),
          IconButton(
            icon: const Icon(Icons.logout),
            onPressed: () async {
              await AuthService().logout();
            },
            tooltip: 'Logout Admin',
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _loadMetrics,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text('Add a service provider',
                        style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 6),
                    const Text('Create their account and invite them to start using FindiPro.'),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: _addProvider,
                      icon: const Icon(Icons.person_add_alt_1),
                      label: const Text('Add Service Provider'),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 20),
            const Text(
              'Platform Overview',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            if (_loading)
              const Center(
                  child: Padding(
                      padding: EdgeInsets.all(24),
                      child: CircularProgressIndicator()))
            else if (_metrics != null)
              GridView.count(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                crossAxisCount: 2,
                crossAxisSpacing: 10,
                mainAxisSpacing: 10,
                childAspectRatio: 1.5,
                children: [
                  _metricCard('Total Users', '${_metrics!.totalUsers}',
                      Icons.people_outline, const Color(0xFF06B6D4)),
                  _metricCard('Customers', '${_metrics!.customers}',
                      Icons.person_outline, Colors.blue),
                  _metricCard('Providers', '${_metrics!.providers}',
                      Icons.storefront_outlined, Colors.purple),
                  _metricCard(
                      'Verified Providers',
                      '${_metrics!.verifiedProviders}',
                      Icons.verified_outlined,
                      Colors.blueAccent),
                  _metricCard(
                      'Premium Providers',
                      '${_metrics!.premiumProviders}',
                      Icons.stars_outlined,
                      const Color(0xFFD97706)),
                  _metricCard(
                      'Pending Verifications',
                      '${_metrics!.pendingVerifications}',
                      Icons.pending_actions,
                      Colors.orange),
                  _metricCard('Active Jobs', '${_metrics!.activeJobs}',
                      Icons.work_outline, Colors.green),
                  _metricCard('Completed Jobs', '${_metrics!.completedJobs}',
                      Icons.task_alt, Colors.teal),
                  _metricCard('Total Reviews', '${_metrics!.totalReviews}',
                      Icons.star_half_outlined, Colors.amber),
                  _metricCard(
                      'Active Subscriptions',
                      '${_metrics!.activeSubscriptions}',
                      Icons.card_membership,
                      Colors.indigo),
                ],
              ),
            if (!_loading && _usage != null) ...[
              const SizedBox(height: 20),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            'App Usage & Pages (7d)',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          TextButton(
                            onPressed: () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => const AdminAnalyticsScreen(),
                                ),
                              );
                            },
                            child: const Text('View Details'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: _metricCard(
                              'Events (24h)',
                              '${_usage!.eventsLast24h}',
                              Icons.bolt_outlined,
                              Colors.green,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _metricCard(
                              'Events (7d)',
                              '${_usage!.totalEvents}',
                              Icons.touch_app_outlined,
                              const Color(0xFF06B6D4),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _metricCard(
                              'Active Users',
                              '${_usage!.activeUsers}',
                              Icons.people_alt_outlined,
                              Colors.indigo,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      if (_usage!.topPages.isEmpty)
                        Text(
                          'Page interaction counts will appear here as users browse the app.',
                          style: TextStyle(
                            fontSize: 13,
                            color:
                                Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                        )
                      else ...[
                        const Text(
                          'Top Interacted Pages',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 6),
                        ..._usage!.topPages.take(4).map(
                              (entry) => Padding(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 3),
                                child: Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text(
                                      AdminAnalyticsScreen.formatScreenLabel(
                                          entry.key),
                                      style: const TextStyle(fontSize: 13),
                                    ),
                                    Text(
                                      '${entry.count} views',
                                      style: const TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
            const SizedBox(height: 24),
            const Text(
              'Management & Tools',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            _tile(context, 'App Usage & Page Analytics',
                Icons.bar_chart_rounded, () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => const AdminAnalyticsScreen(),
                ),
              );
            }),
            _tile(context, 'All Users', Icons.people_outline, () {
              Navigator.push(context,
                  MaterialPageRoute(builder: (_) => const AdminUsersScreen()));
            }),
            _tile(context, 'Providers & Businesses', Icons.storefront_outlined,
                () {
              Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) =>
                          const AdminUsersScreen(filterRole: 'provider')));
            }),
            _tile(
              context,
              'Provider Verification Requests',
              Icons.verified_user_outlined,
              () async {
                await Navigator.push(
                    context,
                    MaterialPageRoute(
                        builder: (_) => const VerificationRequestsScreen()));
                _loadMetrics();
              },
              badge: _metrics != null && _metrics!.pendingVerifications > 0
                  ? '${_metrics!.pendingVerifications}'
                  : null,
            ),
            _tile(context, 'Hire Requests & Jobs', Icons.work_outline, () {
              Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => const AdminJobsScreen()))
                  .then((_) => _loadMetrics());
            }),
            _tile(context, 'Services Management', Icons.build_outlined, () {
              Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => const AdminServicesScreen()));
            }),
            _tile(context, 'Reviews Moderation', Icons.star_half_outlined, () {
              Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => const AdminReviewsScreen()))
                  .then((_) => _loadMetrics());
            }),
            _tile(context, 'Payments & Subscriptions', Icons.payments_outlined,
                () {
              Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => const AdminPaymentsScreen()))
                  .then((_) => _loadMetrics());
            }),
            if (MarketplaceCapabilities.workflows)
              _tile(
                  context,
                  'Country operations & cases',
                  Icons.public,
                  () => Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => const CountryOperationsScreen()))),
            _tile(context, 'Reports & Disputes', Icons.flag_outlined,
                () => _showReportsDialog(context)),
            const SizedBox(height: 24),
            const Text('Admin Settings',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            _tile(context, 'Add Service Provider', Icons.person_add_alt_1, _addProvider),
          ],
        ),
      ),
    );
  }
}
