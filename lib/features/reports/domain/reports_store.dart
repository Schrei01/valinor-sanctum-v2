import 'dart:convert';
import '../../../core/domain/money.dart';

int reportSum(Iterable<int> values) => reportMinor(
  values.fold(BigInt.zero, (sum, value) => sum + BigInt.from(value)),
);
int reportMinor(BigInt value) {
  if (value < Money.minMinorUnits || value > Money.maxMinorUnits) {
    throw const ReportsValidationException(
      'El reporte supera el rango monetario permitido. Reduce el rango de fechas.',
    );
  }
  return value.toInt();
}

class ReportPeriod {
  ReportPeriod({required DateTime start, required DateTime end})
    : startDate = DateTime.utc(start.year, start.month, start.day),
      endDate = DateTime.utc(end.year, end.month, end.day),
      endExclusiveUtc = DateTime.utc(
        end.year,
        end.month,
        end.day,
      ).add(const Duration(days: 1, hours: 5)) {
    _validate();
  }

  /// Wall-clock minutes in Bogotá, including the entire selected final minute.
  ReportPeriod.timed({required DateTime start, required DateTime end})
    : startDate = DateTime.utc(
        start.year,
        start.month,
        start.day,
        start.hour,
        start.minute,
      ),
      endDate = DateTime.utc(
        end.year,
        end.month,
        end.day,
        end.hour,
        end.minute,
      ),
      endExclusiveUtc = DateTime.utc(
        end.year,
        end.month,
        end.day,
        end.hour,
        end.minute,
      ).add(const Duration(hours: 5, minutes: 1)) {
    _validate();
  }

  void _validate() {
    if (startDate.isAfter(endDate) ||
        startDate.year < 1 ||
        endDate.year > 9998) {
      throw const ReportsValidationException(
        'Elige un rango de fechas válido.',
      );
    }
  }

  final DateTime startDate, endDate;
  DateTime get startUtc => startDate.add(const Duration(hours: 5));
  final DateTime endExclusiveUtc;
  DateTime get startLocal => startDate;
  DateTime get endLocal =>
      endExclusiveUtc.subtract(const Duration(hours: 5, minutes: 1));
  bool contains(DateTime utc) =>
      !utc.isBefore(startUtc) && utc.isBefore(endExclusiveUtc);
}

enum ReportMovementKind {
  saleReceipt,
  debtorPayment,
  investmentRefund,
  purchasePayment,
  purchaseCorrection,
  expense,
  eventPayment,
  transfer,
  opening,
  other,
}

enum ReportAccountRole { cash, transfer, reserve, card, other }

class ReportAccount {
  const ReportAccount({
    required this.id,
    required this.name,
    required this.role,
    required this.openingMinor,
    required this.closingMinor,
  });
  final String id, name;
  final ReportAccountRole role;
  final int? openingMinor, closingMinor;
}

class ReportMovement {
  const ReportMovement({
    required this.id,
    required this.documentId,
    required this.occurredAtUtc,
    required this.accountId,
    required this.accountName,
    required this.kind,
    required this.concept,
    required this.amountMinor,
    this.reason = '',
    this.debtorName,
  });
  final String id, documentId, accountId, accountName, concept, reason;
  final String? debtorName;
  final DateTime occurredAtUtc;
  final ReportMovementKind kind;

  /// Signed account amount. A transfer has one outgoing and one incoming leg.
  final int amountMinor;
}

class ReportSaleLine {
  const ReportSaleLine({
    required this.id,
    required this.documentId,
    required this.saleLabel,
    required this.occurredAtUtc,
    required this.productId,
    required this.productName,
    required this.categoryId,
    required this.categoryName,
    required this.quantity,
    required this.salesMinor,
    required this.costMinor,
    required this.cashMinor,
    required this.transferMinor,
    required this.creditMinor,
    this.cardMinor = 0,
    required this.isEvent,
    this.voucherMinor = 0,
    this.discountMinor = 0,
  });
  final String id,
      documentId,
      saleLabel,
      productId,
      productName,
      categoryId,
      categoryName;
  final DateTime occurredAtUtc;
  final int quantity,
      salesMinor,
      costMinor,
      cashMinor,
      transferMinor,
      creditMinor,
      cardMinor;
  final bool isEvent;
  final int voucherMinor;
  final int discountMinor;
  int get marginMinor =>
      reportMinor(BigInt.from(salesMinor) - BigInt.from(costMinor));
}

class ReportItem {
  const ReportItem({
    required this.id,
    required this.productName,
    required this.occurredAtUtc,
    required this.quantity,
    required this.amountMinor,
    required this.paymentMethod,
    this.isEstimated = false,
  });
  factory ReportItem.fromSale(ReportSaleLine sale) => ReportItem(
    id: sale.id,
    productName: sale.productName,
    occurredAtUtc: sale.occurredAtUtc,
    quantity: sale.quantity,
    amountMinor: sale.salesMinor,
    paymentMethod: [
      if (sale.cashMinor > 0) 'Efectivo',
      if (sale.transferMinor > 0) 'Transferencia',
      if (sale.cardMinor > 0) 'Datáfono',
      if (sale.creditMinor > 0) 'Deudas',
      if (sale.voucherMinor > 0) 'Bono',
      if (sale.discountMinor > 0) 'Descuento',
      if (BigInt.from(sale.salesMinor) >
          BigInt.from(sale.cashMinor) +
              BigInt.from(sale.transferMinor) +
              BigInt.from(sale.cardMinor) +
              BigInt.from(sale.creditMinor))
        'Otro',
      if (sale.salesMinor == 0 &&
          sale.voucherMinor == 0 &&
          sale.discountMinor == 0)
        'Sin cobro',
    ].join(' / '),
  );
  final String id, productName, paymentMethod;
  final DateTime occurredAtUtc;
  final int? quantity, amountMinor;
  final bool isEstimated;
}

/// A display group; source items and financial report totals stay unchanged.
class ReportItemGroup {
  const ReportItemGroup({
    required this.id,
    required this.productName,
    required this.paymentMethod,
    required this.quantity,
    required this.amountMinor,
    required this.isEstimated,
  });
  final String id, productName, paymentMethod;
  final int? quantity, amountMinor;
  final bool isEstimated;

  static List<ReportItemGroup> fromItems(Iterable<ReportItem> items) {
    final groups = <(String, String), _ReportItemGroupSum>{};
    for (final item in items) {
      final key = (
        item.productName.trim().toLowerCase(),
        item.paymentMethod.trim().toLowerCase(),
      );
      final sum = groups.putIfAbsent(key, () => _ReportItemGroupSum(item));
      sum.add(item);
    }
    final result = [
      for (final entry in groups.entries)
        entry.value.finish(jsonEncode([entry.key.$1, entry.key.$2])),
    ];
    result.sort((a, b) {
      final name = _reportAlphabeticalKey(
        a.productName,
      ).compareTo(_reportAlphabeticalKey(b.productName));
      if (name != 0) return name;
      final exactName = a.productName.toLowerCase().compareTo(
        b.productName.toLowerCase(),
      );
      return exactName != 0
          ? exactName
          : _reportAlphabeticalKey(
              a.paymentMethod,
            ).compareTo(_reportAlphabeticalKey(b.paymentMethod));
    });
    return List.unmodifiable(result);
  }
}

String _reportAlphabeticalKey(String value) => value
    .trim()
    .toLowerCase()
    .replaceAll('á', 'a')
    .replaceAll('é', 'e')
    .replaceAll('í', 'i')
    .replaceAll('ó', 'o')
    .replaceAll('ú', 'u')
    .replaceAll('ü', 'u')
    .replaceAll('ñ', 'n\uFFFF');

class _ReportItemGroupSum {
  _ReportItemGroupSum(ReportItem first)
    : name = first.productName.trim(),
      method = first.paymentMethod.trim();
  final String name, method;
  BigInt quantity = BigInt.zero, amount = BigInt.zero;
  bool quantityKnown = true, amountKnown = true, estimated = false;
  void add(ReportItem item) {
    if (item.quantity == null) {
      quantityKnown = false;
    } else {
      quantity += BigInt.from(item.quantity!);
    }
    if (item.amountMinor == null) {
      amountKnown = false;
    } else {
      amount += BigInt.from(item.amountMinor!);
    }
    estimated |= item.isEstimated;
  }

  ReportItemGroup finish(String id) => ReportItemGroup(
    id: id,
    productName: name,
    paymentMethod: method,
    quantity: quantityKnown ? reportMinor(quantity) : null,
    amountMinor: amountKnown ? reportMinor(amount) : null,
    isEstimated: estimated,
  );
}

class ReportProduct {
  const ReportProduct({
    required this.productId,
    required this.name,
    required this.categoryId,
    required this.categoryName,
    required this.quantity,
    required this.salesMinor,
    required this.costMinor,
    required this.isEvent,
  });
  final String productId, name, categoryId, categoryName;
  final int quantity, salesMinor, costMinor;
  final bool isEvent;
  int get marginMinor =>
      reportMinor(BigInt.from(salesMinor) - BigInt.from(costMinor));
}

class ReportTransfer {
  const ReportTransfer({
    this.feeMinor = 0,
    required this.documentId,
    required this.occurredAtUtc,
    required this.sourceAccountId,
    required this.sourceName,
    required this.destinationAccountId,
    required this.destinationName,
    required this.amountMinor,
    required this.note,
    this.isHistorical = false,
  });
  final int feeMinor;
  final String documentId,
      sourceAccountId,
      sourceName,
      destinationAccountId,
      destinationName,
      note;
  final DateTime occurredAtUtc;
  final int amountMinor;
  final bool isHistorical;
}

class ReportTransferRoute {
  final int feeMinor;
  const ReportTransferRoute({
    this.feeMinor = 0,
    required this.sourceName,
    required this.destinationName,
    required this.count,
    required this.amountMinor,
  });
  final String sourceName, destinationName;
  final int count, amountMinor;
}

String _transferAccountName(String name) => switch (name.trim().toLowerCase()) {
  'caja' || 'efectivo' || 'cash' => 'Caja',
  'nequi' || 'transferencia' || 'transfer' => 'Nequi',
  'caja mayor' => 'Caja mayor',
  'deudas' => 'Deudas',
  _ => name.trim().isEmpty ? 'Cuenta sin información' : name.trim(),
};

class ReportExpense {
  const ReportExpense({
    required this.documentId,
    required this.occurredAtUtc,
    required this.reason,
    required this.concept,
    required this.amountMinor,
    required this.isEvent,
  });
  final String documentId, reason, concept;
  final DateTime occurredAtUtc;
  final int amountMinor;
  final bool isEvent;
}

class ReportDebtChange {
  const ReportDebtChange({
    required this.documentId,
    required this.occurredAtUtc,
    required this.concept,
    required this.amountMinor,
    required this.isLegacyAssignment,
  });
  final String documentId, concept;
  final DateTime occurredAtUtc;
  final int amountMinor;
  final bool isLegacyAssignment;
}

class ReportEventResult {
  const ReportEventResult({
    required this.productId,
    required this.name,
    required this.createdAtUtc,
    required this.quantity,
    required this.salesMinor,
    required this.costMinor,
  });
  final String productId, name;
  final DateTime createdAtUtc;

  /// Lifetime inscriptions through the report's final day, including credit.
  final int quantity, salesMinor, costMinor;
  int get resultMinor =>
      reportMinor(BigInt.from(salesMinor) - BigInt.from(costMinor));
}

class ReportDebtorBalance {
  const ReportDebtorBalance({
    required this.id,
    required this.name,
    required this.amountMinor,
  });
  final String id, name;
  final int amountMinor;
}

class ReportsSnapshot {
  int get discountTotalMinor => reportSum(sales.map((s) => s.discountMinor));
  int get voucherConsumptionMinor =>
      reportSum(sales.map((s) => s.voucherMinor));
  ReportsSnapshot({
    required this.period,
    required List<ReportAccount> accounts,
    required List<ReportMovement> movements,
    required List<ReportSaleLine> sales,
    List<ReportItem>? items,
    List<ReportDebtorBalance> debtorBalances = const [],
    required List<ReportTransfer> transfers,
    required List<ReportExpense> expenses,
    required List<ReportDebtChange> debtChanges,
    required List<ReportEventResult> events,
    required this.debtOpeningMinor,
    required this.debtClosingMinor,
    required this.coverageStartUtc,
    required this.openingBalancesKnown,
    this.closingBalancesKnown = true,
    this.usesHistoricalBalances = false,
    ReportSalesTotals? saleTotals,
    ReportOutflowTotals? outflowTotals,
    this.unpricedTransferRecords = 0,
    required List<String> warnings,
  }) : saleTotals = saleTotals ?? ReportSalesTotals.fromNative(sales),
       outflowTotals =
           outflowTotals ?? ReportOutflowTotals.fromNative(movements, accounts),
       items = List.unmodifiable(
         (items ?? sales.map(ReportItem.fromSale).toList()).toList()
           ..sort((a, b) {
             final date = b.occurredAtUtc.compareTo(a.occurredAtUtc);
             return date == 0 ? a.id.compareTo(b.id) : date;
           }),
       ),
       groupedItems = ReportItemGroup.fromItems(
         items ?? sales.map(ReportItem.fromSale),
       ),
       debtorBalances = List.unmodifiable(debtorBalances),
       accounts = List.unmodifiable(accounts),
       movements = List.unmodifiable(movements),
       sales = List.unmodifiable(sales),
       transfers = List.unmodifiable(transfers),
       expenses = List.unmodifiable(expenses),
       debtChanges = List.unmodifiable(debtChanges),
       events = List.unmodifiable(events),
       warnings = List.unmodifiable(warnings);
  final ReportPeriod period;
  final List<ReportAccount> accounts;
  final List<ReportMovement> movements;
  final List<ReportSaleLine> sales;
  final List<ReportItem> items;
  final List<ReportItemGroup> groupedItems;

  /// Outstanding ownership at the final cutoff, including unassigned debt.
  final List<ReportDebtorBalance> debtorBalances;
  final List<ReportTransfer> transfers;
  final List<ReportExpense> expenses;
  final List<ReportDebtChange> debtChanges;
  final List<ReportEventResult> events;
  final int? debtOpeningMinor, debtClosingMinor;
  final DateTime? coverageStartUtc;
  final bool openingBalancesKnown;
  final bool closingBalancesKnown;
  final bool usesHistoricalBalances;
  final List<String> warnings;
  final ReportSalesTotals saleTotals;
  final ReportOutflowTotals outflowTotals;
  final int unpricedTransferRecords;
  int get knownTransferTotalMinor =>
      reportSum(transfers.map((t) => t.amountMinor));
  int? get transferTotalMinor =>
      unpricedTransferRecords == 0 ? knownTransferTotalMinor : null;
  List<ReportTransferRoute> get transferRoutes {
    final grouped = <(String, String), List<ReportTransfer>>{};
    for (final transfer in transfers) {
      grouped
          .putIfAbsent((
            _transferAccountName(transfer.sourceName),
            _transferAccountName(transfer.destinationName),
          ), () => [])
          .add(transfer);
    }
    return List.unmodifiable(
      grouped.entries
          .map(
            (e) => ReportTransferRoute(
              sourceName: e.key.$1,
              destinationName: e.key.$2,
              count: e.value.length,
              feeMinor: reportSum(e.value.map((t) => t.feeMinor)),
              amountMinor: reportSum(e.value.map((t) => t.amountMinor)),
            ),
          )
          .toList()
        ..sort((a, b) {
          final source = a.sourceName.compareTo(b.sourceName);
          return source == 0
              ? a.destinationName.compareTo(b.destinationName)
              : source;
        }),
    );
  }

  int get salesMinor => reportSum(sales.map((s) => s.salesMinor));
  int get creditSalesMinor => reportSum(sales.map((s) => s.creditMinor));
  int get costOfGoodsMinor =>
      reportSum(sales.where((s) => !s.isEvent).map((s) => s.costMinor));
  int get physicalMarginMinor =>
      reportSum(sales.where((s) => !s.isEvent).map((s) => s.marginMinor));
  int get eventCostsMinor =>
      reportSum(expenses.where((s) => s.isEvent).map((s) => s.amountMinor));
  int get operatingExpensesMinor =>
      reportSum(expenses.where((s) => !s.isEvent).map((s) => s.amountMinor));
  int get operatingResultMinor => reportMinor(
    BigInt.from(salesMinor) -
        BigInt.from(costOfGoodsMinor) -
        BigInt.from(eventCostsMinor) -
        BigInt.from(operatingExpensesMinor),
  );
  int get saleReceiptsMinor => reportSum(
    movements
        .where((m) => m.kind == ReportMovementKind.saleReceipt)
        .map((m) => m.amountMinor),
  );
  late final List<ReportMovement> debtorPayments = List.unmodifiable(
    movements
        .where(
          (m) =>
              m.kind == ReportMovementKind.debtorPayment &&
              period.contains(m.occurredAtUtc),
        )
        .toList()
      ..sort((a, b) {
        final date = b.occurredAtUtc.compareTo(a.occurredAtUtc);
        return date == 0 ? a.id.compareTo(b.id) : date;
      }),
  );
  int get debtorPaymentsMinor =>
      reportSum(debtorPayments.map((m) => m.amountMinor));
  int debtorPaymentsFor(ReportAccountRole role) {
    final ids = accounts.where((a) => a.role == role).map((a) => a.id).toSet();
    return reportSum(
      debtorPayments
          .where((m) => ids.contains(m.accountId))
          .map((m) => m.amountMinor),
    );
  }

  int get investmentRefundsMinor => reportSum(
    movements
        .where((m) => m.kind == ReportMovementKind.investmentRefund)
        .map((m) => -m.amountMinor),
  );
  int investmentRefundsFor(ReportAccountRole role) {
    final ids = accounts.where((a) => a.role == role).map((a) => a.id).toSet();
    return reportSum(
      movements
          .where(
            (m) =>
                m.kind == ReportMovementKind.investmentRefund &&
                ids.contains(m.accountId),
          )
          .map((m) => -m.amountMinor),
    );
  }

  int get outflowsMinor => reportMinor(
    movements
        .where(
          (m) =>
              m.amountMinor < 0 &&
              m.kind != ReportMovementKind.transfer &&
              m.kind != ReportMovementKind.investmentRefund &&
              m.kind != ReportMovementKind.opening,
        )
        .fold(
          BigInt.from(outflowTotals.feeMinor),
          (sum, m) => sum - BigInt.from(m.amountMinor),
        ),
  );
  int get additionalDebtMinor => reportSum(
    debtChanges.where((d) => !d.isLegacyAssignment).map((d) => d.amountMinor),
  );

  /// Validate totals before a report is exposed to presentation code. Although
  /// final balances can fit in SQLite's range, gross movement totals may not.
  void validate() {
    saleTotals.validate();
    outflowTotals.validate();
    if (unpricedTransferRecords < 0 ||
        transfers.any((t) => t.amountMinor < 0)) {
      throw const ReportsValidationException(
        'El reporte de transferencias contiene valores inválidos.',
      );
    }
    salesMinor;
    creditSalesMinor;
    costOfGoodsMinor;
    physicalMarginMinor;
    eventCostsMinor;
    operatingExpensesMinor;
    operatingResultMinor;
    saleReceiptsMinor;
    debtorPaymentsMinor;
    outflowsMinor;
    additionalDebtMinor;
    reportSum(sales.map((s) => s.quantity));
    reportSum(transfers.map((t) => t.amountMinor));
    reportSum(debtChanges.map((d) => d.amountMinor));
    // Every table/filter/chart subgroup is a subset of one of these bounded
    // sign-specific totals, so it cannot overflow while being rendered.
    reportSum(
      movements.where((m) => m.amountMinor > 0).map((m) => m.amountMinor),
    );
    reportMinor(
      movements
          .where((m) => m.amountMinor < 0)
          .fold(BigInt.zero, (sum, m) => sum - BigInt.from(m.amountMinor)),
    );
    reportSum(
      sales
          .where((s) => !s.isEvent && s.marginMinor > 0)
          .map((s) => s.marginMinor),
    );
    reportSum(
      sales
          .where((s) => !s.isEvent && s.marginMinor < 0)
          .map((s) => s.marginMinor),
    );
    for (final product in products()) {
      product.marginMinor;
    }
    for (final event in events) {
      event.resultMinor;
    }
  }

  List<ReportSaleLine> filteredSales({String? categoryId, String? productId}) =>
      sales
          .where(
            (s) =>
                (categoryId == null || s.categoryId == categoryId) &&
                (productId == null || s.productId == productId),
          )
          .toList(growable: false);
  List<ReportProduct> products({String? categoryId, String? productId}) {
    final grouped = <String, List<ReportSaleLine>>{};
    for (final line in filteredSales(
      categoryId: categoryId,
      productId: productId,
    )) {
      grouped.putIfAbsent(line.productId, () => []).add(line);
    }
    return grouped.values.map((lines) {
      final first = lines.first;
      return ReportProduct(
        productId: first.productId,
        name: first.productName,
        categoryId: first.categoryId,
        categoryName: first.categoryName,
        quantity: reportSum(lines.map((s) => s.quantity)),
        salesMinor: reportSum(lines.map((s) => s.salesMinor)),
        costMinor: reportSum(lines.map((s) => s.costMinor)),
        isEvent: first.isEvent,
      );
    }).toList()..sort((a, b) => a.name.compareTo(b.name));
  }
}

/// Sale revenue by the tender chosen when confirming the sale. Collections of
/// old debt, openings and transfers between accounts never enter these totals.
class ReportSalesTotals {
  const ReportSalesTotals({
    required this.cashMinor,
    required this.transferMinor,
    required this.creditMinor,
    this.cardMinor = 0,
    this.otherMinor = 0,
    this.estimatedCashMinor = 0,
    this.estimatedTransferMinor = 0,
    this.estimatedCreditMinor = 0,
    this.estimatedOtherMinor = 0,
    this.estimatedSales = 0,
    this.unpricedCashSales = 0,
    this.unpricedTransferSales = 0,
    this.unpricedCreditSales = 0,
    this.unpricedOtherSales = 0,
  });
  factory ReportSalesTotals.fromNative(Iterable<ReportSaleLine> sales) {
    final cash = reportSum(sales.map((s) => s.cashMinor));
    final transfer = reportSum(sales.map((s) => s.transferMinor));
    final card = reportSum(sales.map((s) => s.cardMinor));
    final credit = reportSum(sales.map((s) => s.creditMinor));
    final other = reportMinor(
      BigInt.from(reportSum(sales.map((s) => s.salesMinor))) -
          BigInt.from(cash) -
          BigInt.from(transfer) -
          BigInt.from(card) -
          BigInt.from(credit),
    );
    return ReportSalesTotals(
      cashMinor: cash,
      transferMinor: transfer,
      creditMinor: credit,
      cardMinor: card,
      otherMinor: other,
    );
  }

  /// Exact native revenue. Archived estimates remain separate below.
  final int cashMinor, transferMinor, cardMinor, creditMinor, otherMinor;
  final int estimatedCashMinor,
      estimatedTransferMinor,
      estimatedCreditMinor,
      estimatedOtherMinor,
      estimatedSales;
  int get knownCashMinor => reportSum([cashMinor, estimatedCashMinor]);
  int get knownTransferMinor =>
      reportSum([transferMinor, estimatedTransferMinor]);
  int get knownCreditMinor => reportSum([creditMinor, estimatedCreditMinor]);
  int get knownOtherMinor => reportSum([otherMinor, estimatedOtherMinor]);
  int get estimatedTotalMinor => reportSum([
    estimatedCashMinor,
    estimatedTransferMinor,
    estimatedCreditMinor,
    estimatedOtherMinor,
  ]);
  final int unpricedCashSales,
      unpricedTransferSales,
      unpricedCreditSales,
      unpricedOtherSales;
  int get unpricedSales =>
      unpricedCashSales +
      unpricedTransferSales +
      unpricedCreditSales +
      unpricedOtherSales;
  int get knownTotalMinor => reportSum([
    knownCashMinor,
    knownTransferMinor,
    cardMinor,
    knownCreditMinor,
    knownOtherMinor,
  ]);
  int? get cashTotalMinor => unpricedCashSales == 0 ? knownCashMinor : null;
  int? get transferTotalMinor =>
      unpricedTransferSales == 0 ? knownTransferMinor : null;
  int? get creditTotalMinor =>
      unpricedCreditSales == 0 ? knownCreditMinor : null;
  int? get otherTotalMinor => unpricedOtherSales == 0 ? knownOtherMinor : null;
  int? get totalMinor => unpricedSales == 0 ? knownTotalMinor : null;
  void validate() {
    for (final value in [
      cashMinor,
      transferMinor,
      cardMinor,
      creditMinor,
      otherMinor,
      estimatedCashMinor,
      estimatedTransferMinor,
      estimatedCreditMinor,
      estimatedOtherMinor,
      estimatedSales,
      unpricedCashSales,
      unpricedTransferSales,
      unpricedCreditSales,
      unpricedOtherSales,
    ]) {
      if (value < 0) {
        throw const ReportsValidationException(
          'El desglose de ventas contiene valores negativos.',
        );
      }
    }
    knownTotalMinor;
  }
}

/// Registered money leaving Caja/Nequi; transfers and openings are excluded.
class ReportOutflowTotals {
  final int feeMinor;
  const ReportOutflowTotals({
    this.feeMinor = 0,
    required this.cashMinor,
    required this.transferMinor,
    this.unpricedCashRecords = 0,
    this.unpricedTransferRecords = 0,
    this.includesPurchaseCorrections = false,
  });
  factory ReportOutflowTotals.fromNative(
    Iterable<ReportMovement> movements,
    Iterable<ReportAccount> accounts,
  ) {
    final roles = {for (final account in accounts) account.id: account.role};
    var cash = BigInt.zero, transfer = BigInt.zero;
    var includesCorrections = false;
    for (final m in movements) {
      final correction = m.kind == ReportMovementKind.purchaseCorrection;
      if ((m.amountMinor >= 0 && !correction) ||
          m.kind == ReportMovementKind.transfer ||
          m.kind == ReportMovementKind.investmentRefund ||
          m.kind == ReportMovementKind.opening) {
        continue;
      }
      includesCorrections |= correction;
      final amount = -BigInt.from(m.amountMinor);
      if (roles[m.accountId] == ReportAccountRole.cash) cash += amount;
      if (roles[m.accountId] == ReportAccountRole.transfer) transfer += amount;
    }
    return ReportOutflowTotals(
      cashMinor: reportMinor(cash),
      transferMinor: reportMinor(transfer),
      includesPurchaseCorrections: includesCorrections,
    );
  }
  final int cashMinor,
      transferMinor,
      unpricedCashRecords,
      unpricedTransferRecords;
  final bool includesPurchaseCorrections;
  int get unpricedRecords => unpricedCashRecords + unpricedTransferRecords;
  int get knownTotalMinor => reportSum([cashMinor, transferMinor, feeMinor]);
  int? get cashTotalMinor => unpricedCashRecords == 0 ? cashMinor : null;
  int? get transferTotalMinor =>
      unpricedTransferRecords == 0 ? transferMinor : null;
  int? get totalMinor => unpricedRecords == 0 ? knownTotalMinor : null;
  void validate() {
    if ([
      feeMinor,
      if (!includesPurchaseCorrections) cashMinor,
      if (!includesPurchaseCorrections) transferMinor,
      unpricedCashRecords,
      unpricedTransferRecords,
    ].any((v) => v < 0)) {
      throw const ReportsValidationException(
        'El desglose de egresos contiene valores negativos.',
      );
    }
    knownTotalMinor;
  }
}

abstract interface class ReportsStore {
  Future<ReportsSnapshot> load(ReportPeriod period);
}

class ReportsValidationException implements Exception {
  const ReportsValidationException(this.message);
  final String message;
  @override
  String toString() => message;
}
