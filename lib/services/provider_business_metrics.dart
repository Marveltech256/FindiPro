/// Recorded estimates are grouped by currency; this is not payment/revenue data.
class ProviderBusinessMetrics {
  final Map<String, num> estimates;
  final int missingCurrency;
  const ProviderBusinessMetrics(this.estimates, this.missingCurrency);
  factory ProviderBusinessMetrics.fromRequests(
      List<Map<String, dynamic>> requests) {
    final totals = <String, num>{};
    var unknown = 0;
    final seen = <String>{};
    for (final row in requests) {
      if (row['status'] != 'completed') continue;
      final key = (row['job_id'] ?? row['id'])?.toString();
      if (key != null && !seen.add(key)) continue;
      final amount = num.tryParse(
          '${row['estimated_budget'] ?? row['estimated_price'] ?? row['budget']}');
      if (amount == null || !amount.isFinite || amount < 0) continue;
      final currency = (row['currency'] ?? '').toString().toUpperCase();
      if (!RegExp(r'^[A-Z]{3}$').hasMatch(currency)) {
        unknown++;
        continue;
      }
      totals[currency] = (totals[currency] ?? 0) + amount;
    }
    return ProviderBusinessMetrics(Map.unmodifiable(totals), unknown);
  }
}
