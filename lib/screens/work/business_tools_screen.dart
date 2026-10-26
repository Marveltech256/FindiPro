import '../admin/verification_requests_screen.dart';
import '../../core/widgets/account_session_guard.dart';
import '../../services/marketplace_format.dart';
import 'work_management_screen.dart';
import '../../services/workflow_copy.dart';
import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';
import '../../services/marketplace_workflow_service.dart';

class ProviderHoursScreen extends StatefulWidget {
  final String? countryCode;
  const ProviderHoursScreen({super.key, this.countryCode});
  @override
  State<ProviderHoursScreen> createState() => _ProviderHoursState();
}

class _ProviderHoursState extends State<ProviderHoursScreen>
    with AccountSessionGuard<ProviderHoursScreen> {
  final api = MarketplaceWorkflowService();
  final days = [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday'
  ];
  final enabled = List<bool>.filled(7, false);
  final starts = List<String>.filled(7, '09:00'),
      ends = List<String>.filled(7, '17:00');
  final zone = TextEditingController();
  bool loading = true, saving = false;
  String? error;
  String? command;
  Map<String, dynamic>? pending;
  @override
  void initState() {
    super.initState();
    zone.text = MarketplaceFormat.timezones[widget.countryCode] ?? '';
    _load();
  }

  @override
  void dispose() {
    zone.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final row = await api.call('hours');
      if (!mounted) return;
      if (row is Map && row['timezone'] != null) {
        zone.text = row['timezone'];
        for (final h in (row['hours'] ?? [])) {
          final i = (h['day'] as int) - 1;
          if (i >= 0 && i < 7) {
            enabled[i] = true;
            starts[i] = h['start'];
            ends[i] = h['end'];
          }
        }
      }
    } catch (_) {
      error = 'Unable to load working hours. Refresh before saving.';
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> _time(int i, bool start) async {
    final value = start ? starts[i] : ends[i];
    final t = await showTimePicker(
        context: context,
        initialTime: TimeOfDay(
            hour: int.parse(value.split(':')[0]),
            minute: int.parse(value.split(':')[1])));
    if (t != null && mounted) {
      setState(() {
        final v =
            '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
        if (start) {
          starts[i] = v;
        } else {
          ends[i] = v;
        }
      });
    }
  }

  Future<void> _save() async {
    for (var i = 0; i < 7; i++) {
      if (enabled[i] && starts[i].compareTo(ends[i]) >= 0) {
        setState(() => error =
            'End time must be later than start time. Overnight work needs a separate agreement.');
        return;
      }
    }
    command ??= const Uuid().v4();
    pending ??= {
      'timezone': zone.text.trim(),
      'hours': [
        for (var i = 0; i < 7; i++)
          if (enabled[i]) {'day': i + 1, 'start': starts[i], 'end': ends[i]}
      ]
    };
    setState(() => saving = true);
    try {
      await api.call('hours_save', commandId: command, data: pending!);
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (MarketplaceWorkflowService.rejected(e)) {
        pending = null;
        command = null;
      }
      if (mounted) {
        setState(() => error =
            'Save not confirmed. Check the timezone and hours, then retry.');
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget buildForSession(BuildContext context) => Scaffold(
      appBar: AppBar(title: Text(WorkflowCopy.text('Working hours'))),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.all(16), children: [
              if (error != null) Text(error!),
              const Text(
                  'Your working hours guide scheduling. A proposed job time still needs both parties to agree.'),
              TextField(
                  controller: zone,
                  enabled: pending == null,
                  decoration: InputDecoration(
                      labelText: 'IANA timezone', hintText: 'Africa/Nairobi')),
              for (var i = 0; i < 7; i++)
                Card(
                    child: Column(children: [
                  SwitchListTile(
                      title: Text(days[i]),
                      value: enabled[i],
                      onChanged: pending != null
                          ? null
                          : (v) => setState(() => enabled[i] = v)),
                  if (enabled[i])
                    Wrap(children: [
                      TextButton(
                          onPressed:
                              pending != null ? null : () => _time(i, true),
                          child: Text(starts[i])),
                      TextButton(
                          onPressed:
                              pending != null ? null : () => _time(i, false),
                          child: Text(ends[i]))
                    ])
                ])),
              ElevatedButton(
                  onPressed: saving ? null : _save,
                  child: Text(saving
                      ? 'Saving...'
                      : pending == null
                          ? 'Save working hours'
                          : 'Retry save')),
            ]));
}

class CountryOperationsScreen extends StatefulWidget {
  const CountryOperationsScreen({super.key});
  @override
  State<CountryOperationsScreen> createState() => _CountryOperationsState();
}

class _CountryOperationsState extends State<CountryOperationsScreen>
    with AccountSessionGuard<CountryOperationsScreen> {
  final api = MarketplaceWorkflowService();
  Map<String, dynamic>? data;
  String? error;
  String? selectedCountry;
  int _generation = 0;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final generation = ++_generation;
    try {
      final result = Map<String, dynamic>.from(await api.call('admin', data: {
        if (selectedCountry != null) 'country_code': selectedCountry
      }));
      if (mounted && generation == _generation) {
        setState(() {
          data = result;
          error = null;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => error =
            'Country operations require a reviewed administrator and an available connection.');
      }
    }
  }

  Future<void> _country(Map row) async {
    bool discovery = row['discovery_enabled'] == true,
        requests = row['requests_enabled'] == true,
        quotes = row['quotations_enabled'] == true,
        saving = false;
    String message = row['support_message'] ?? '';
    final command = const Uuid().v4();
    Map<String, dynamic>? pending;
    await showDialog<void>(
        context: context,
        builder: (dialog) => StatefulBuilder(
            builder: (c, update) => AlertDialog(
                    title: Text('${row['code']} launch settings'),
                    content: SingleChildScrollView(
                        child:
                            Column(mainAxisSize: MainAxisSize.min, children: [
                      SwitchListTile(
                          title: const Text('Discovery'),
                          value: discovery,
                          onChanged: pending != null
                              ? null
                              : (v) => update(() => discovery = v)),
                      SwitchListTile(
                          title: const Text('New service requests'),
                          value: requests,
                          onChanged: pending != null
                              ? null
                              : (v) => update(() => requests = v)),
                      SwitchListTile(
                          title: const Text('Quotations'),
                          value: quotes,
                          onChanged: pending != null
                              ? null
                              : (v) => update(() => quotes = v)),
                      TextFormField(
                          initialValue: message,
                          enabled: pending == null,
                          maxLength: 500,
                          onChanged: (v) => message = v,
                          decoration:
                              InputDecoration(labelText: 'Support message')),
                      const Text(
                          'Existing jobs remain accessible when a country pauses new requests.'),
                    ])),
                    actions: [
                      TextButton(
                          onPressed:
                              saving ? null : () => Navigator.pop(dialog),
                          child: Text(WorkflowCopy.text('Close'))),
                      ElevatedButton(
                          onPressed: saving
                              ? null
                              : () async {
                                  pending ??= {
                                    'country_code': row['code'],
                                    'discovery_enabled': discovery,
                                    'requests_enabled': requests,
                                    'quotations_enabled': quotes,
                                    'support_message': message
                                  };
                                  update(() => saving = true);
                                  try {
                                    await api.call('country_save',
                                        commandId: command, data: pending!);
                                    if (dialog.mounted) Navigator.pop(dialog);
                                  } catch (_) {
                                    if (c.mounted) update(() => saving = false);
                                    if (mounted) {
                                      ScaffoldMessenger.of(context)
                                          .showSnackBar(const SnackBar(
                                              content: Text(
                                                  'Save not confirmed. Retry the same change.')));
                                    }
                                  }
                                },
                          child: Text(saving ? 'Saving...' : 'Save'))
                    ])));
    await _load();
  }

  Future<void> _case(Map row) async {
    String status = row['status'] == 'open' ? 'investigating' : 'resolved',
        resolution = row['resolution'] ?? '';
    bool saving = false;
    final command = const Uuid().v4();
    Map<String, dynamic>? pending;
    await showDialog<void>(
        context: context,
        builder: (dialog) => StatefulBuilder(
            builder: (c, update) => AlertDialog(
                    title: Text('Case ${row['status']}'),
                    content: SingleChildScrollView(
                        child:
                            Column(mainAxisSize: MainAxisSize.min, children: [
                      Text(row['description'] ?? ''),
                      TextButton(
                          onPressed: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                  builder: (_) => WorkDetailScreen(
                                      jobId: row['job_id'], readOnly: true))),
                          child: const Text('View work and evidence')),
                      Text('Job ${row['job_id']}'),
                      DropdownButtonFormField<String>(
                          initialValue: status,
                          items: [
                            if (row['status'] == 'open') 'investigating',
                            'resolved',
                            'dismissed'
                          ]
                              .map((s) =>
                                  DropdownMenuItem(value: s, child: Text(s)))
                              .toList(),
                          onChanged: pending != null
                              ? null
                              : (v) {
                                  if (v != null) update(() => status = v);
                                }),
                      TextFormField(
                          initialValue: resolution,
                          maxLength: 5000,
                          maxLines: 3,
                          onChanged: (v) => resolution = v,
                          enabled: pending == null,
                          decoration: InputDecoration(
                              labelText: 'Resolution visible to both parties'))
                    ])),
                    actions: [
                      TextButton(
                          onPressed:
                              saving ? null : () => Navigator.pop(dialog),
                          child: Text(WorkflowCopy.text('Close'))),
                      ElevatedButton(
                          onPressed: saving
                              ? null
                              : () async {
                                  if (resolution.trim().length < 10) return;
                                  pending ??= {
                                    'job_id': row['job_id'],
                                    'case_id': row['id'],
                                    'status': status,
                                    'expected_status': row['status'],
                                    'resolution': resolution
                                  };
                                  update(() => saving = true);
                                  try {
                                    await api.call('case_decide',
                                        commandId: command, data: pending!);
                                    if (dialog.mounted) Navigator.pop(dialog);
                                  } catch (_) {
                                    if (c.mounted) update(() => saving = false);
                                    if (mounted) {
                                      ScaffoldMessenger.of(context)
                                          .showSnackBar(const SnackBar(
                                              content: Text(
                                                  'Case changed or save failed. Refresh before retrying.')));
                                    }
                                  }
                                },
                          child: const Text('Save review'))
                    ])));
    await _load();
  }

  @override
  Widget buildForSession(BuildContext context) => Scaffold(
      appBar: AppBar(title: const Text('Country operations'), actions: [
        IconButton(onPressed: _load, icon: const Icon(Icons.refresh))
      ]),
      body: data == null
          ? Center(
              child: error == null
                  ? const CircularProgressIndicator()
                  : Text(error!))
          : ListView(padding: const EdgeInsets.all(16), children: [
              if (error != null) Text(error!),
              DropdownButtonFormField<String>(
                  initialValue: selectedCountry ?? 'all',
                  decoration:
                      const InputDecoration(labelText: 'Operational country'),
                  items: [
                    const DropdownMenuItem(
                        value: 'all', child: Text('All countries')),
                    ...((data!['countries'] ?? []) as List).map((c) =>
                        DropdownMenuItem<String>(
                            value: c['code'], child: Text(c['code'])))
                  ],
                  onChanged: (v) {
                    setState(() => selectedCountry = v == 'all' ? null : v);
                    _load();
                  }),
              const Text('Country launches'),
              ...((data!['countries'] ?? []) as List).map((c) => ListTile(
                  title: Text('${c['code']} - ${c['currency']}'),
                  subtitle: Text(
                      'Discovery: ${c['discovery_enabled']} / New requests: ${c['requests_enabled']}'),
                  onTap: () => _country(c))),
              const Divider(),
              const Text('Country / city marketplace activity (last 90 days)'),
              const Text(
                  'Metrics cover the new work-management flow. Legacy addresses are excluded from city aggregation.'),
              ...((data!['metrics'] ?? []) as List).map((m) => ListTile(
                  title: Text('${m['country_code']} / ${m['city']}'),
                  subtitle: Text(
                      '${m['requests']} requests / ${m['completed']} completed / ${m['cancelled']} cancelled'))),
              const Divider(),
              TextButton.icon(
                  icon: const Icon(Icons.verified_user_outlined),
                  label: Text(
                      'Verification queue (${(data!['verification_queue'] as List?)?.length ?? 0} shown)'),
                  onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => VerificationRequestsScreen(
                              countryCode: selectedCountry)))),
              Text(
                  '${data!['unclassified_verifications'] ?? 0} pending requests have no submitted country; review these under All countries.'),
              const Divider(),
              const Text('Private moderation leads (not proof of misconduct)'),
              if (data!['signal_counts'] == null)
                const Text('Trust signal support is not available.'),
              ...((data!['signal_counts'] ?? []) as List)
                  .map((s) => Text('${s['reason']}: ${s['signals']}')),
              const Divider(),
              const Text('Service cases'),
              ...((data!['cases'] ?? []) as List).map((c) => ListTile(
                  title: Text('${c['kind']} - ${c['status']}'),
                  subtitle: Text(c['description'] ?? '',
                      maxLines: 2, overflow: TextOverflow.ellipsis),
                  onTap: ['open', 'investigating'].contains(c['status'])
                      ? () => _case(c)
                      : null)),
              const Divider(),
              const Text('Accounts named in repeated cases (unproven reports)'),
              ...((data!['repeat_reports'] ?? []) as List).map((r) => ListTile(
                  title: Text('${r['reported_profile']}'),
                  subtitle: Text(
                      '${r['cases']} cases. Review context before taking action.'))),
            ]));
}
