import 'package:flutter/material.dart';
import '../../models/provider_trust.dart';

class ProviderTrustCard extends StatelessWidget {
  final ProviderTrust trust;
  const ProviderTrustCard({super.key, required this.trust});
  @override
  Widget build(BuildContext context) {
    final rate = trust.responseRate;
    return Card(
        child: Padding(
            padding: const EdgeInsets.all(14),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Icon(
                    trust.identity == IdentityReviewState.verified
                        ? Icons.verified
                        : Icons.shield_outlined,
                    color: trust.identity == IdentityReviewState.verified
                        ? Colors.blue
                        : Theme.of(context).colorScheme.onSurfaceVariant),
                const SizedBox(width: 8),
                Expanded(
                    child: Text(trust.identityLabel,
                        style: const TextStyle(fontWeight: FontWeight.w600)))
              ]),
              if (trust.businessCredentialsReviewed)
                const Padding(
                    padding: EdgeInsets.only(top: 6),
                    child: Text('Business credentials reviewed')),
              const SizedBox(height: 8),
              Text(trust.completedJobs == null
                  ? 'Completed jobs: not available'
                  : '${trust.completedJobs} completed jobs'),
              Tooltip(
                  message:
                      'Recorded provider decisions across service requests. New unanswered requests get 24 hours before counting; cancellations are excluded. This is not a messaging speed score.',
                  child: Text(rate == null
                      ? 'Response rate: not enough evidence'
                      : 'Response rate: ${(rate * 100).round()}% (${trust.answeredRequests}/${trust.eligibleRequests} requests)')),
              if (trust.completedJobReviews != null)
                Text(
                    '${trust.completedJobReviews} reviews linked to completed jobs'),
              if (trust.rating != null && (trust.completedJobReviews ?? 0) > 0)
                Text(
                    '${trust.rating!.toStringAsFixed(1)}/5 from completed-job reviews'),
              const SizedBox(height: 6),
              const Text('Paid plans do not verify identity.',
                  style: TextStyle(fontSize: 12)),
            ])));
  }
}
