import 'dart:convert';
import '../../discounts/domain/discount_store.dart';
import '../../debtors/domain/credit_policy.dart';
import '../../memberships/domain/membership.dart';
import '../../inventory/domain/inventory_store.dart';
import '../../debtors/domain/debtors_store.dart';

String _displaySalesPaymentLabel(String label) =>
    label.trim().toLowerCase() == 'nequi' ? 'Transferencia' : label;

class QuickSaleLine {
  const QuickSaleLine({
    required this.id,
    this.productId,
    this.quantityText = '1',
    this.unitPriceMinor,
    this.paymentOptionId,
    this.paymentParts = const [],
    this.membershipDiscount = false,
    this.useVoucher = false,
    this.voucherMinor = 0,
    this.voucherPeriodId,
    this.discountMinor = 0,
  });
  final String id;
  final String? productId;
  final String quantityText;
  final int? unitPriceMinor;
  final String? paymentOptionId;
  final List<QuickLinePaymentPart> paymentParts;
  final bool membershipDiscount;
  final bool useVoucher;
  final int voucherMinor;
  final String? voucherPeriodId;
  final int discountMinor;
  bool get isSplit => paymentParts.isNotEmpty;
  bool get hasCredit => isSplit
      ? paymentParts.any(
          (p) =>
              p.paymentOptionId == QuickPaymentOption.creditId &&
              p.amountMinor > 0,
        )
      : paymentOptionId == QuickPaymentOption.creditId;
}

class QuickLinePaymentPart {
  const QuickLinePaymentPart(this.paymentOptionId, this.amountMinor);
  final String paymentOptionId;
  final int amountMinor;
  Map<String, Object?> toJson() => {
    'paymentOptionId': paymentOptionId,
    'amountMinor': amountMinor,
  };
}

class QuickSaleAccount {
  QuickSaleAccount({
    required this.id,
    required this.label,
    required this.revision,
    required this.status,
    required this.updatedAtUtc,
    this.createdAtUtc,
    required List<QuickSaleLine> lines,
    this.customerName = '',
    this.debtorId,
    this.confirmedDocumentId,
    this.paymentMode = 'legacy',
    this.accountPaymentOptionId,
    this.paymentSplitBasis = '',
    this.discount,
  }) : lines = List.unmodifiable(lines);
  final String id;
  final String label;
  final String customerName;
  final String? debtorId;
  final int revision;
  final String status;
  final DateTime updatedAtUtc;
  final DateTime? createdAtUtc;
  final List<QuickSaleLine> lines;
  final String? confirmedDocumentId;
  final String paymentMode;
  final String? accountPaymentOptionId;
  final String paymentSplitBasis;
  final DiscountCode? discount;
  String get consumptionKey => quickConsumptionKey(lines);
  bool get isPaymentSplit =>
      paymentMode == 'split' ||
      (paymentMode == 'legacy' &&
          (lines.any((l) => l.isSplit) ||
              lines
                      .map((l) => l.paymentOptionId)
                      .whereType<String>()
                      .toSet()
                      .length >
                  1));
  String? get singlePaymentOptionId {
    if (isPaymentSplit) return null;
    if (paymentMode == 'single') return accountPaymentOptionId;
    return lines.map((l) => l.paymentOptionId).whereType<String>().firstOrNull;
  }

  bool get needsPaymentReview =>
      paymentMode == 'split' && paymentSplitBasis != consumptionKey;
}

String quickConsumptionKey(List<QuickSaleLine> lines) => jsonEncode([
  for (final l in lines)
    [
      l.id,
      l.productId,
      l.quantityText,
      l.unitPriceMinor,
      if (l.membershipDiscount) true,
      if (l.useVoucher) ['voucher', l.voucherMinor, l.voucherPeriodId],
      if (l.discountMinor != 0) ['discount', l.discountMinor],
    ],
]);

class SaveQuickSaleAccount {
  SaveQuickSaleAccount({
    required this.id,
    required this.label,
    required this.expectedRevision,
    this.createdAtUtc,
    required List<QuickSaleLine> lines,
    this.customerName = '',
    this.debtorId,
    this.paymentMode = 'legacy',
    this.accountPaymentOptionId,
    this.paymentSplitBasis = '',
    this.discount,
  }) : lines = List.unmodifiable(lines);
  final String id;
  final String label;
  final String customerName;
  final String? debtorId;
  final int expectedRevision;
  final DateTime? createdAtUtc;
  final List<QuickSaleLine> lines;
  final String paymentMode;
  final String? accountPaymentOptionId;
  final String paymentSplitBasis;
  final DiscountCode? discount;
}

class QuickPaymentOption {
  static const creditId = 'quick-debt';

  const QuickPaymentOption({
    required this.id,
    required this.label,
    required this.cashAccountId,
    required this.paymentMethodId,
    this.isActive = true,
    this.isCredit = false,
  });
  final String id;
  final String label;
  final String cashAccountId;
  final String paymentMethodId;
  final bool isActive;
  final bool isCredit;

  /// Sales wording does not rename the stored payment or monetary account.
  String get displayLabel => _displaySalesPaymentLabel(label);
}

class PreparedQuickSale {
  const PreparedQuickSale({
    required this.commandId,
    required this.accountId,
    required this.accountRevision,
    required this.label,
    required this.totalMinor,
    required this.occurredAtUtc,
    required this.preparedAtUtc,
    required this.status,
    this.rejectionReason,
    this.creditMinor = 0,
    this.voucherMinor = 0,
    this.discountMinor = 0,
    this.discountCode,
    this.customerName = '',
    this.debtorId,
  });
  final String commandId;
  final String accountId;
  final int accountRevision;
  final String label;
  final int totalMinor;
  final DateTime occurredAtUtc;
  final DateTime preparedAtUtc;
  final String status;
  final String? rejectionReason;
  final int creditMinor;
  final int voucherMinor;
  final int discountMinor;
  final String? discountCode;
  final String customerName;
  final String? debtorId;
}

class QuickSaleResult {
  const QuickSaleResult({
    required this.commandId,
    required this.saleDocumentId,
    required this.collectionDocumentId,
    required this.totalMinor,
    required this.totalCostMinor,
    this.creditMinor = 0,
    this.voucherMinor = 0,
    this.discountMinor = 0,
    this.discountCode,
    this.customerName = '',
    this.debtorId,
  });
  final String commandId;
  final String saleDocumentId;
  final String? collectionDocumentId;
  final int totalMinor;
  final int totalCostMinor;
  final int creditMinor;
  final int voucherMinor;
  final int discountMinor;
  final String? discountCode;
  final String customerName;
  final String? debtorId;
}

class ConfirmedQuickSaleLine {
  const ConfirmedQuickSaleLine({
    required this.productName,
    required this.quantity,
    required this.unitPriceMinor,
    required this.totalMinor,
    required this.paymentLabel,
    this.isCredit = false,
    this.paymentBreakdown = const {},
  });
  final String productName;
  final int quantity;
  final int unitPriceMinor;
  final int totalMinor;
  final String paymentLabel;
  final bool isCredit;
  final Map<String, int> paymentBreakdown;

  String get displayPaymentLabel => _displaySalesPaymentLabel(paymentLabel);
}

class ConfirmedQuickSale {
  ConfirmedQuickSale({
    required this.commandId,
    required this.label,
    required this.soldAtUtc,
    required this.result,
    required List<ConfirmedQuickSaleLine> lines,
  }) : lines = List.unmodifiable(lines);
  final String commandId;
  final String label;
  final DateTime soldAtUtc;
  final QuickSaleResult result;
  final List<ConfirmedQuickSaleLine> lines;
}

class QuickSalesSnapshot {
  QuickSalesSnapshot({
    required List<QuickSaleAccount> accounts,
    required List<CatalogProduct> products,
    required List<StockPosition> stock,
    required List<QuickPaymentOption> paymentOptions,
    required List<PreparedQuickSale> pendingSales,
    required List<ConfirmedQuickSale> sales,
    List<DebtorSummary> debtors = const [],
    this.memberships = const [],
  }) : accounts = List.unmodifiable(accounts),
       products = List.unmodifiable(products),
       stock = List.unmodifiable(stock),
       paymentOptions = List.unmodifiable(paymentOptions),
       pendingSales = List.unmodifiable(pendingSales),
       sales = List.unmodifiable(sales),
       debtors = List.unmodifiable(debtors);
  final List<QuickSaleAccount> accounts;
  final List<CatalogProduct> products;
  final List<StockPosition> stock;
  final List<QuickPaymentOption> paymentOptions;
  final List<PreparedQuickSale> pendingSales;
  final List<ConfirmedQuickSale> sales;
  final List<DebtorSummary> debtors;
  final List<Membership> memberships;

  late final Map<String, StockPosition> _positions = Map.unmodifiable({
    for (final position in stock) position.productId: position,
  });

  int stockQuantityFor(String productId) =>
      _positions[productId]?.quantity ?? 0;

  /// Keep all products for existing drafts; restrict only new selections.
  Iterable<CatalogProduct> get availableProducts => products.where(
    (product) =>
        product.isActive &&
        (product.isUnlimited || stockQuantityFor(product.id) > 0),
  );
}

abstract interface class QuickSalesStore {
  Future<void> ensureBulkProducts();
  Future<void> ensureDefaults();
  Future<QuickSalesSnapshot> load();
  Future<QuickSaleAccount> saveAccount(SaveQuickSaleAccount account);
  Future<void> cancelAccount({
    required String accountId,
    required int expectedRevision,
  });
  Future<PreparedQuickSale> prepareSale({
    required String commandId,
    required String accountId,
    required int expectedRevision,
    required DateTime occurredAtUtc,
  });
  Future<QuickSaleResult> confirmPrepared(String commandId);
  Future<void> discardRejected(String commandId);
}

class QuickSalesValidationException implements Exception {
  const QuickSalesValidationException(this.message, {this.creditBlock});
  final CreditBlock? creditBlock;
  final String message;
  @override
  String toString() => message;
}
