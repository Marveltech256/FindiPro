import '../../core/widgets/account_session_guard.dart';
import '../../services/workflow_copy.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:image_picker/image_picker.dart';
import '../../core/platform/platform_file.dart';
import 'package:uuid/uuid.dart';
import '../../services/account_snapshot_store.dart';
import '../../services/marketplace_workflow_service.dart';
import '../quotation/quotation_maker_screen.dart';

class WorkManagementScreen extends StatefulWidget {
  const WorkManagementScreen({super.key});
  @override
  State<WorkManagementScreen> createState() => _WorkManagementState();
}

class _WorkManagementState extends State<WorkManagementScreen>
    with AccountSessionGuard<WorkManagementScreen> {
  final api = MarketplaceWorkflowService();
  final cache = AccountSnapshotStore();
  List<Map<String, dynamic>> rows = [];
  bool busy = true, cached = false, more = true;
  String? error;
  String? _actor;
  @override
  void initState() {
    super.initState();
    _actor = FirebaseAuth.instance.currentUser?.uid;
    _load();
  }

  Future<void> _load({bool next = false}) async {
    if (_actor == null) return;
    if (FirebaseAuth.instance.currentUser?.uid != _actor) {
      if (mounted) Navigator.pop(context);
      return;
    }
    setState(() => busy = true);
    try {
      final data = List<Map<String, dynamic>>.from(await api.call('list',
          data: next && rows.isNotEmpty
              ? {
                  'before': rows.last['created_at'],
                  'before_id': rows.last['id']
                }
              : {}));
      if (!mounted) return;
      setState(() {
        if (!next) rows = [];
        final seen = rows.map((r) => r['id']).toSet();
        rows.addAll(data.where((r) => seen.add(r['id'])));
        cached = false;
        error = null;
        more = data.length == 50;
      });
      try {
        await cache.save(_actor!, 'works', rows.take(50).toList());
      } catch (_) {/* The live read remains valid when local caching fails. */}
    } catch (_) {
      final saved = await cache.load(_actor!, 'works');
      if (!mounted) return;
      setState(() {
        if (!next && saved is List) {
          rows = List<Map<String, dynamic>>.from(saved);
          cached = true;
        }
        error =
            'Unable to refresh. Cached records may be out of date. Reconnect and retry before making changes.';
      });
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget buildForSession(BuildContext context) => Scaffold(
      appBar:
          AppBar(title: Text(WorkflowCopy.text('Jobs & schedules')), actions: [
        IconButton(
            onPressed: busy ? null : () => _load(),
            icon: const Icon(Icons.refresh),
            tooltip: 'Refresh')
      ]),
      body: busy && rows.isEmpty
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.all(16), children: [
              if (error != null)
                Card(
                    child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Text(error!))),
              if (rows.isEmpty)
                const Text('New service requests will appear here.'),
              ...rows.map((r) => Card(
                  child: ListTile(
                      title: Text(r['title'] ?? 'Service'),
                      subtitle: Text('${r['status']} - ${r['city'] ?? ''}'),
                      onTap: cached
                          ? null
                          : () async {
                              await Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                      builder: (_) =>
                                          WorkDetailScreen(jobId: r['id'])));
                              await _load();
                            }))),
              if (more && !cached && rows.isNotEmpty)
                TextButton(
                    onPressed: busy ? null : () => _load(next: true),
                    child: Text(busy ? 'Loading...' : 'Load more')),
            ]));
}

class WorkDetailScreen extends StatefulWidget {
  final String jobId;
  final bool readOnly;
  const WorkDetailScreen(
      {super.key, required this.jobId, this.readOnly = false});
  @override
  State<WorkDetailScreen> createState() => _WorkDetailState();
}

class _WorkDetailState extends State<WorkDetailScreen>
    with AccountSessionGuard<WorkDetailScreen> {
  final api = MarketplaceWorkflowService();
  Map<String, dynamic>? work;
  bool busy = false;
  String? error;
  String? pendingId, pendingOp;
  Map<String, dynamic>? pendingData;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final data = await api.work(widget.jobId);
      if (mounted) {
        setState(() {
          work = data;
          error = null;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => error =
            'Unable to load this job. Check your connection and retry.');
      }
    }
  }

  Future<void> _send(String op, Map<String, dynamic> data) async {
    if (busy) return;
    if (pendingId != null &&
        (pendingOp != op || pendingData.toString() != data.toString())) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Retry the unconfirmed action first.')));
      return;
    }
    pendingId ??= const Uuid().v4();
    pendingOp = op;
    pendingData = data;
    setState(() => busy = true);
    try {
      await api.call(op, commandId: pendingId, data: data);
      pendingId = null;
      pendingData = null;
      pendingOp = null;
      await _load();
    } catch (e) {
      if (MarketplaceWorkflowService.rejected(e)) {
        pendingId = null;
        pendingOp = null;
        pendingData = null;
      }
      if (mounted) {
        setState(() => error = MarketplaceWorkflowService.rejected(e)
            ? 'Action rejected. Refresh this job and check its current status and details.'
            : 'Action not confirmed. Refresh or retry the same action; a retry will reuse its identity.');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<String?> _ask(String title, {String? hint}) async {
    String value = '';
    return showDialog<String>(
        context: context,
        builder: (c) => AlertDialog(
                title: Text(title),
                content: TextField(
                    maxLines: 3,
                    maxLength: 3000,
                    onChanged: (v) => value = v,
                    decoration: InputDecoration(hintText: hint)),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(c),
                      child: Text(WorkflowCopy.text('Back'))),
                  TextButton(
                      onPressed: () {
                        if (value.trim().length >= 5) {
                          Navigator.pop(c, value.trim());
                        }
                      },
                      child: Text(WorkflowCopy.text('Continue')))
                ]));
  }

  Future<void> _schedule() async {
    final date = await showDatePicker(
        context: context,
        firstDate: DateTime.now(),
        lastDate: DateTime.now().add(const Duration(days: 365)),
        initialDate: DateTime.now().add(const Duration(days: 1)));
    if (date == null || !mounted) return;
    final time = await showTimePicker(
        context: context, initialTime: const TimeOfDay(hour: 9, minute: 0));
    if (time == null || !mounted) return;
    final details = await _ask('Job details and duration',
        hint:
            'Describe the work and any changes to scope. Choose its duration next.');
    if (details == null) return;
    if (!mounted) return;
    final duration = await showDialog<int>(
        context: context,
        builder: (c) => SimpleDialog(
            title: const Text('Estimated duration'),
            children: [1, 2, 4, 8, 24]
                .map((h) => SimpleDialogOption(
                    onPressed: () => Navigator.pop(c, h),
                    child: Text('$h hours')))
                .toList()));
    if (duration == null) return;
    final start =
        DateTime(date.year, date.month, date.day, time.hour, time.minute);
    await _send('propose_schedule', {
      'job_id': widget.jobId,
      'starts_at': start.toUtc().toIso8601String(),
      'ends_at': start.add(Duration(hours: duration)).toUtc().toIso8601String(),
      'details': details
    });
  }

  Future<void> _case() async {
    final description = await _ask('Describe the service issue',
        hint: 'Include what happened and what resolution you request.');
    if (description == null || description.length < 10 || !mounted) return;
    final kind = await showDialog<String>(
        context: context,
        builder: (c) => SimpleDialog(
            title: const Text('Issue type'),
            children: ['dispute', 'service_issue', 'fraud']
                .map((k) => SimpleDialogOption(
                    onPressed: () => Navigator.pop(c, k),
                    child: Text(k.replaceAll('_', ' '))))
                .toList()));
    if (kind == null || !mounted) return;
    final paths = <String>[];
    final attach = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
                title: const Text('Supporting photographs'),
                content:
                    const Text('Attach up to five photographs of the issue?'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(c, false),
                      child: const Text('No photographs')),
                  TextButton(
                      onPressed: () => Navigator.pop(c, true),
                      child: const Text('Choose photographs'))
                ]));
    try {
      if (attach == true) {
        final images = await ImagePicker()
            .pickMultiImage(maxWidth: 1600, imageQuality: 70, limit: 5);
        for (final image in images.take(5)) {
          paths.add(await api.uploadPhoto(fileFromPicker(image),
              jobId: widget.jobId));
        }
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text(
                'Photograph upload failed. Your case was not submitted.')));
      }
      return;
    }
    await _send('case_open', {
      'job_id': widget.jobId,
      'description': description,
      'kind': kind,
      'photos': paths
    });
  }

  String _when(Object? value) {
    final date = DateTime.tryParse('$value');
    return date == null
        ? 'Not agreed'
        : DateFormat.yMMMd().add_jm().format(date.toLocal());
  }

  @override
  Widget buildForSession(BuildContext context) {
    final w = work;
    final uid = FirebaseAuth.instance.currentUser?.uid;
    final actor = uid == null ? '' : MarketplaceWorkflowService.actor(uid);
    final customer = w?['customer_id'] == actor;
    final state = w?['status'];
    final details = w?['details'] as Map?;
    return Scaffold(
        appBar: AppBar(title: Text(WorkflowCopy.text('Job details')), actions: [
          IconButton(onPressed: _load, icon: const Icon(Icons.refresh))
        ]),
        body: w == null
            ? Center(
                child: error == null
                    ? const CircularProgressIndicator()
                    : Text(error!))
            : ListView(padding: const EdgeInsets.all(16), children: [
                Text(w['title'] ?? 'Service',
                    style: Theme.of(context).textTheme.titleLarge),
                Text('Status: $state'),
                Text(w['description'] ?? ''),
                if (details?['preferred_start'] != null)
                  Text(
                      'Customer preferred time (not yet agreed): ${_when(details?['preferred_start'])}'),
                if ((details?['request_notes'] ?? '').toString().isNotEmpty)
                  Text(details!['request_notes']),
                Text(w['address'] ?? ''),
                const Text(
                    'Dates and times are shown in your device timezone.'),
                Text(
                    'Agreed schedule: ${_when(details?['schedule_start'])} - ${_when(details?['schedule_end'])}'),
                if (details?['agreed_details'] != null)
                  Text(details!['agreed_details']),
                if (error != null)
                  Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Text(error!)),
                if (pendingId != null)
                  TextButton(
                      onPressed:
                          busy ? null : () => _send(pendingOp!, pendingData!),
                      child: const Text('Retry unconfirmed action')),
                ...((w['photo_urls'] ?? []) as List).map((u) => Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Image.network(u,
                        height: 180,
                        fit: BoxFit.contain,
                        errorBuilder: (_, __, ___) => const Text(
                            'Photograph unavailable. Refresh to retry.')))),
                if (!widget.readOnly)
                  Wrap(spacing: 8, children: [
                    if (!customer &&
                        ['requested', 'pending', 'assigned']
                            .contains(state)) ...[
                      ElevatedButton(
                          onPressed: busy
                              ? null
                              : () => _send('transition', {
                                    'job_id': widget.jobId,
                                    'status': 'accepted'
                                  }),
                          child: Text(WorkflowCopy.text('Accept'))),
                      OutlinedButton(
                          onPressed: busy
                              ? null
                              : () => _send('transition', {
                                    'job_id': widget.jobId,
                                    'status': 'declined'
                                  }),
                          child: Text(WorkflowCopy.text('Decline')))
                    ],
                    if (!customer &&
                        ['accepted', 'confirmed'].contains(state) &&
                        details?['schedule_start'] != null)
                      ElevatedButton(
                          onPressed: busy
                              ? null
                              : () => _send('transition', {
                                    'job_id': widget.jobId,
                                    'status': 'in_progress'
                                  }),
                          child: Text(WorkflowCopy.text('Start work'))),
                    if (!customer && state == 'in_progress')
                      ElevatedButton(
                          onPressed: busy
                              ? null
                              : () => _send('transition', {
                                    'job_id': widget.jobId,
                                    'status': 'completed'
                                  }),
                          child: Text(WorkflowCopy.text('Mark completed'))),
                    if (['accepted', 'confirmed'].contains(state))
                      OutlinedButton(
                          onPressed: busy ? null : _schedule,
                          child:
                              Text(WorkflowCopy.text('Propose / reschedule'))),
                    if ([
                      'requested',
                      'pending',
                      'assigned',
                      'accepted',
                      'confirmed'
                    ].contains(state))
                      OutlinedButton(
                          onPressed: busy
                              ? null
                              : () async {
                                  final reason = await _ask(
                                      'Cancellation reason',
                                      hint:
                                          'Cancellation is allowed before work starts. No refund is promised by this action.');
                                  if (reason != null) {
                                    await _send('transition', {
                                      'job_id': widget.jobId,
                                      'status': 'cancelled',
                                      'reason': reason
                                    });
                                  }
                                },
                          child: Text(WorkflowCopy.text('Cancel request'))),
                    if (!customer)
                      OutlinedButton(
                          onPressed: busy
                              ? null
                              : () => Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                      builder: (_) => QuotationMakerScreen(
                                          clientId: w['customer_id'],
                                          clientName: 'Customer',
                                          jobId: widget.jobId))),
                          child: Text(WorkflowCopy.text('Create quotation'))),
                    TextButton(
                        onPressed: busy ? null : _case,
                        child: Text(
                            WorkflowCopy.text('Report an issue / dispute'))),
                  ]),
                const Divider(),
                const Text('Schedule proposals'),
                ...((w['proposals'] ?? []) as List).map((p) => Card(
                    child: ListTile(
                        title: Text(
                            '${_when(p['starts_at'])} - ${_when(p['ends_at'])}'),
                        subtitle: Text('${p['details']} (${p['status']})'),
                        trailing: !widget.readOnly &&
                                p['status'] == 'pending' &&
                                p['proposer_id'] != actor
                            ? PopupMenuButton<String>(
                                onSelected: (v) => _send('decide_schedule', {
                                      'job_id': widget.jobId,
                                      'proposal_id': p['id'],
                                      'decision': v
                                    }),
                                itemBuilder: (_) => [
                                      PopupMenuItem(
                                          value: 'accepted',
                                          child: Text('Agree')),
                                      PopupMenuItem(
                                          value: 'rejected',
                                          child: Text('Decline'))
                                    ])
                            : null))),
                const Divider(),
                const Text('Cases and resolution status'),
                ...((w['cases'] ?? []) as List).map((c) => Card(
                    child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('${c['kind']} - ${c['status']}'),
                              Text(c['description'] ?? ''),
                              Text(c['resolution'] ?? ''),
                              ...((c['photo_urls'] ?? []) as List).map((u) =>
                                  Image.network(u,
                                      height: 120,
                                      errorBuilder: (_, __, ___) => const Text(
                                          'Evidence unavailable. Refresh to retry.')))
                            ])))),
                const Divider(),
                const Text('Job history'),
                ...((w['events'] ?? []) as List).map(
                    (e) => Text('${_when(e['created_at'])}: ${e['kind']}')),
              ]));
  }
}
