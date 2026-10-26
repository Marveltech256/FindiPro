import '../../core/widgets/account_session_guard.dart';
import '../../services/workflow_copy.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../../models/quotation_model.dart';
import '../../services/review_eligibility.dart';
import 'quotation_detail_screen.dart';

/// User explicitly compares scope and terms; no automatic currency conversion.
class QuotationCompareScreen extends StatefulWidget {
  final List<QuotationModel> quotations;
  const QuotationCompareScreen({super.key, required this.quotations});
  @override
  State<QuotationCompareScreen> createState() => _QuotationCompareState();
}

class _QuotationCompareState extends State<QuotationCompareScreen>
    with AccountSessionGuard<QuotationCompareScreen> {
  final selected = <String>{};
  @override
  Widget buildForSession(BuildContext context) {
    final actor = FirebaseAuth.instance.currentUser?.uid;
    final candidates = widget.quotations
        .where((q) =>
            actor != null &&
            ReviewEligibility.same(q.clientId, actor) &&
            q.isSent &&
            q.totalAmount.isFinite &&
            q.totalAmount > 0 &&
            (q.validUntil == null || q.validUntil!.isAfter(DateTime.now())))
        .toList();
    final chosen = candidates.where((q) => selected.contains(q.id)).toList();
    final currencies = chosen.map((q) => q.currency).toSet();
    final comparable = chosen.length >= 2 && currencies.length == 1;
    final sorted = [...chosen]
      ..sort((a, b) => a.totalAmount.compareTo(b.totalAmount));
    return Scaffold(
        appBar: AppBar(title: Text(WorkflowCopy.text('Compare quotations'))),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          const Text(
              'Select quotations for the same problem. Check scope, materials, duration, dates and terms before choosing. Different currencies are not directly compared.'),
          ...candidates.map((q) => CheckboxListTile(
              value: selected.contains(q.id),
              onChanged: (v) => setState(() {
                    if (v == true) {
                      selected.add(q.id);
                    } else {
                      selected.remove(q.id);
                    }
                  }),
              title: Text('${q.providerName}: ${q.title}'),
              subtitle: Text(q.formattedTotal))),
          if (chosen.length >= 2 && currencies.length > 1)
            const Text(
                'Choose quotations in one currency; no exchange-rate assumptions are made.'),
          if (comparable) ...[
            const Divider(),
            ...sorted.map((q) => Card(
                child: ListTile(
                    title: Text('${q.providerName} - ${q.formattedTotal}'),
                    subtitle: Text(
                        '${q.estimatedDurationMinutes == null ? 'Duration not supplied' : 'Estimated duration: ${q.estimatedDurationMinutes} minutes'}\n${q.items.map((i) => '${i.kind}: ${i.description}').join(', ')}\n${q.notes ?? 'No additional terms supplied'}'),
                    isThreeLine: true,
                    onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => QuotationDetailScreen(
                                quotationId: q.id, initialQuotation: q))))))
          ],
          if (candidates.length < 2)
            const Text(
                'You need at least two current quotations addressed to your account.'),
        ]));
  }
}
