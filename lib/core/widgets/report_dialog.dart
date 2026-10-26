import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../../repositories/booking_repository.dart';
import '../../services/report_service.dart';
import '../../services/review_eligibility.dart';

/// Reuses the existing report sheet for abuse reports and work-linked disputes.
Future<void> showReportUserDialog(
  BuildContext context, {
  required String reportedUserId,
  required String reportedUserName,
  bool dispute = false,
}) async {
  final actor = FirebaseAuth.instance.currentUser;
  if (actor == null) {
    ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please sign in to submit a report.')));
    return;
  }
  final work = <Map<String, dynamic>>[];
  if (dispute) {
    try {
      final repository = BookingRepository();
      final results = await Future.wait([
        repository.getClientRequests(actor.uid),
        repository.getProviderRequests(actor.uid),
      ]);
      final seen = <String>{};
      for (final row in results.expand((r) => r)) {
        final customer = row['customer_id'] ?? row['client_id'];
        final related = (ReviewEligibility.same(customer, actor.uid) &&
                (ReviewEligibility.same(row['provider_id'], reportedUserId) ||
                    (row['provider_ids'] is List &&
                        (row['provider_ids'] as List).any((id) =>
                            ReviewEligibility.same(id, reportedUserId))))) ||
            (ReviewEligibility.same(customer, reportedUserId) &&
                ReviewEligibility.same(row['provider_id'], actor.uid));
        final key = '${row['source_table']}:${row['job_id'] ?? row['id']}';
        if (related && seen.add(key)) work.add(row);
      }
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content:
                Text('Unable to load service records. Please try again.')));
      }
      return;
    }
  }
  if (!context.mounted) return;
  final messenger = ScaffoldMessenger.of(context);
  const reasons = [
    'Inappropriate / Abusive Behavior',
    'Fraud, Scam, or Misleading Information',
    'No-Show / Job Abandonment',
    'Harassment or Spam',
    'Poor Quality of Service / Dispute',
    'Other Safety Concern'
  ];
  String selectedReason = reasons.first;
  Map<String, dynamic>? selectedWork = work.isEmpty ? null : work.first;
  String details = '';
  bool submitting = false;
  await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (sheet) => StatefulBuilder(
          builder: (ctx, update) => SafeArea(
                  child: Padding(
                padding: EdgeInsets.fromLTRB(
                    24, 20, 24, MediaQuery.of(ctx).viewInsets.bottom + 24),
                child: SingleChildScrollView(
                    child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                      Text(
                          dispute
                              ? 'Service dispute with $reportedUserName'
                              : 'Report $reportedUserName',
                          style: const TextStyle(
                              fontSize: 18, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 8),
                      const Text(
                          'Submitted for admin review. No automatic penalty is applied.'),
                      const SizedBox(height: 20),
                      if (dispute && work.isEmpty)
                        const Text(
                            'No shared service record was found. You can still use Report Provider for a safety concern.'),
                      if (dispute && work.isNotEmpty)
                        DropdownButtonFormField<Map<String, dynamic>>(
                            initialValue: selectedWork,
                            isExpanded: true,
                            decoration: const InputDecoration(
                                labelText: 'Service record'),
                            items: work
                                .map((r) => DropdownMenuItem(
                                    value: r,
                                    child: Text(
                                        '${r['service_needed'] ?? r['title'] ?? 'Service'} - ${r['status'] ?? ''}',
                                        overflow: TextOverflow.ellipsis)))
                                .toList(),
                            onChanged: submitting
                                ? null
                                : (v) => update(() => selectedWork = v)),
                      if (!dispute)
                        DropdownButtonFormField<String>(
                            initialValue: selectedReason,
                            isExpanded: true,
                            decoration: const InputDecoration(
                                labelText: 'Select a reason'),
                            items: reasons
                                .map((r) => DropdownMenuItem(
                                    value: r,
                                    child: Text(r,
                                        style: const TextStyle(fontSize: 13))))
                                .toList(),
                            onChanged: submitting
                                ? null
                                : (v) {
                                    if (v != null) {
                                      update(() => selectedReason = v);
                                    }
                                  }),
                      const SizedBox(height: 16),
                      TextField(
                          onChanged: (value) => details = value,
                          maxLines: 3,
                          maxLength: 5000,
                          enabled: !submitting,
                          decoration: InputDecoration(
                              labelText: dispute
                                  ? 'Describe the issue (required)'
                                  : 'Additional details (optional)',
                              hintText: 'Describe what happened...',
                              border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12)))),
                      const SizedBox(height: 16),
                      SizedBox(
                          width: double.infinity,
                          height: 48,
                          child: ElevatedButton(
                              style: ElevatedButton.styleFrom(
                                  backgroundColor: Colors.red.shade700,
                                  foregroundColor: Colors.white),
                              onPressed: submitting ||
                                      (dispute && selectedWork == null)
                                  ? null
                                  : () async {
                                      if (dispute &&
                                          details.trim().length < 10) {
                                        messenger.showSnackBar(const SnackBar(
                                            content: Text(
                                                'Please describe the issue in at least 10 characters.')));
                                        return;
                                      }
                                      update(() => submitting = true);
                                      final success = dispute
                                          ? await ReportService().submitDispute(
                                              reporterId: actor.uid,
                                              reportedUserId: reportedUserId,
                                              source:
                                                  selectedWork!['source_table']
                                                      .toString(),
                                              workId: (selectedWork![
                                                              'source_table'] ==
                                                          'jobs'
                                                      ? selectedWork![
                                                              'job_id'] ??
                                                          selectedWork!['id']
                                                      : selectedWork!['id'])
                                                  .toString(),
                                              details: details)
                                          : await ReportService().submitReport(
                                              reporterId: actor.uid,
                                              reportedUserId: reportedUserId,
                                              reason: selectedReason,
                                              details: details);
                                      if (!ctx.mounted) return;
                                      if (success) {
                                        Navigator.pop(sheet);
                                      } else {
                                        update(() => submitting = false);
                                      }
                                      messenger.showSnackBar(SnackBar(
                                          content: Text(success
                                              ? 'Submitted for admin review.'
                                              : 'Unable to submit. Please try again.'),
                                          backgroundColor: success
                                              ? Colors.green
                                              : Colors.red));
                                    },
                              child: submitting
                                  ? const SizedBox(
                                      width: 20,
                                      height: 20,
                                      child: CircularProgressIndicator(
                                          strokeWidth: 2, color: Colors.white))
                                  : Text(dispute
                                      ? 'Submit Dispute'
                                      : 'Submit Report'))),
                    ])),
              ))));
}
