import '../models/quotation_model.dart';

class QuotationPolicy {
  static double subtotal(List<QuotationItem> items) {
    if (items.isEmpty || items.length > 100) {
      throw ArgumentError('Add 1-100 line items');
    }
    double total = 0;
    for (final item in items) {
      if (!{'labor', 'materials', 'service'}.contains(item.kind) ||
          item.description.trim().isEmpty ||
          item.description.length > 500 ||
          !item.quantity.isFinite ||
          item.quantity <= 0 ||
          !item.unitPrice.isFinite ||
          item.unitPrice < 0) {
        throw ArgumentError('Check quotation quantities and prices');
      }
      total += item.total;
    }
    if (!total.isFinite || total <= 0 || total > 1000000000000) {
      throw ArgumentError('Invalid quotation subtotal');
    }
    return total;
  }

  static double total(List<QuotationItem> items,
      {double tax = 0, double discount = 0}) {
    final sum = subtotal(items);
    if (!tax.isFinite ||
        !discount.isFinite ||
        tax < 0 ||
        discount < 0 ||
        discount > sum + tax) {
      throw ArgumentError('Invalid tax or discount');
    }
    return sum + tax - discount;
  }

  static void validate(
      {required List<QuotationItem> items,
      required double declaredSubtotal,
      required double declaredTotal,
      required double tax,
      required double discount,
      required String currency,
      int? durationMinutes}) {
    final sum = subtotal(items);
    final result = total(items, tax: tax, discount: discount);
    final tolerance =
        {'UGX', 'RWF', 'XAF', 'XOF', 'JPY'}.contains(currency) ? 0.5 : 0.005;
    if (!RegExp(r'^[A-Z]{3}$').hasMatch(currency) ||
        !declaredSubtotal.isFinite ||
        !declaredTotal.isFinite ||
        (sum - declaredSubtotal).abs() > tolerance ||
        (result - declaredTotal).abs() > tolerance) {
      throw ArgumentError('Quotation totals do not match line items');
    }
    if (durationMinutes != null &&
        (durationMinutes < 1 || durationMinutes > 525600)) {
      throw ArgumentError('Invalid estimated duration');
    }
  }

  static List<QuotationModel> comparable(List<QuotationModel> quotes) {
    if (quotes.length < 2) {
      throw ArgumentError('Choose at least two quotations');
    }
    final first = quotes.first;
    if (quotes.any((q) =>
        q.clientId != first.clientId ||
        q.currency != first.currency ||
        !q.isSent ||
        (first.bookingId != null
            ? q.bookingId != first.bookingId
            : q.title.trim().toLowerCase() !=
                first.title.trim().toLowerCase()))) {
      throw ArgumentError(
          'Compare ready quotations for the same work and currency');
    }
    return [...quotes]..sort((a, b) => a.totalAmount.compareTo(b.totalAmount));
  }
}
