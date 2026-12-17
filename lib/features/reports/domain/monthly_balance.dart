import 'reports_store.dart';

abstract interface class BalanceStore {
  Future<List<BalanceMonth>> loadBalance(DateTime nowUtc);
}

abstract interface class GoalStore {
  Future<void> saveGoal(DateTime month, int? amount);
}

DateTime bogotaTime(DateTime at) =>
    at.toUtc().subtract(const Duration(hours: 5));
DateTime monthOf(DateTime local) => DateTime.utc(local.year, local.month);
final balanceStart = DateTime.utc(2025, 9);
final fullAccountingStart = DateTime.utc(2026, 11);

int roundedRatio(int amount, int units) => reportMinor(
  (BigInt.from(amount) + BigInt.from(units) ~/ BigInt.two) ~/
      BigInt.from(units),
);

class BalanceMonth {
  BalanceMonth(this.date, this.days, this.current);
  final DateTime date;
  final int days;
  final bool current;
  BalanceMonth? previousCut;
  int? goal, stockCost, stockRetail, openingInvestment, allFunding, allRefunds;
  int additions = 0, removals = 0;
  final fundedByType = <String, int>{};
  int get operatingFunding => reportSum([funding, -loans]);
  int? get totalOut =>
      outflows == null ? null : reportSum([outflows!, operatingFunding]);
  int? get gross => profit == null ? null : reportSum([sales ?? 0, -cost]);
  int get adjustment => reportSum([additions, -removals]);
  int get overhead => reportSum([expenses, adjustment]);
  int? get beforeAdjustment =>
      profit == null ? null : reportSum([profit!, -adjustment]);
  Map<String, int> get combined => {
    for (final key in {...expensesByType.keys, ...fundedByType.keys})
      if (key != 'Préstamos personales')
        key: reportSum([expensesByType[key] ?? 0, fundedByType[key] ?? 0]),
  };
  int _opening = 0;
  bool tracked = false, partial = false;
  int estimated = 0, missing = 0, missingOut = 0;
  int cardPending = 0,
      cardSettled = 0,
      cardFees = 0,
      cardPayments = 0,
      cardSales = 0;
  BigInt _card = BigInt.zero;
  int? debtStart, debtEnd, investmentStart, investmentEnd, available;
  final salesByType = <String, int>{},
      salesByPayment = <String, int>{},
      expensesByType = <String, int>{},
      quantities = <String, int>{};
  final daily = <int, int>{};
  final _tickets = <String>{};
  final _sales = <int>[],
      _out = <int>[],
      _receipts = <int>[],
      _payments = <int>[],
      _credit = <int>[],
      _costs = <int>[],
      _expenses = <int>[],
      _discounts = <int>[],
      _vouchers = <int>[];
  final _funding = <int>[],
      _refunds = <int>[],
      _loans = <int>[],
      _extraDebt = <int>[];
  BigInt _debt = BigInt.zero, _investment = BigInt.zero, _cash = BigInt.zero;
  bool get historical =>
      estimated + missing > 0 || date.isBefore(fullAccountingStart);
  bool get complete => tracked && !historical && !partial && missingOut == 0;
  bool get activity =>
      _sales.isNotEmpty ||
      missing > 0 ||
      _out.isNotEmpty ||
      missingOut > 0 ||
      cardSettled > 0 ||
      _payments.isNotEmpty ||
      _funding.isNotEmpty ||
      _refunds.isNotEmpty ||
      _expenses.isNotEmpty ||
      _receipts.isNotEmpty ||
      _extraDebt.isNotEmpty;
  int? get sales => _sales.isEmpty ? null : reportSum(_sales);
  int? get outflows =>
      _out.isEmpty && !(complete && activity) ? null : reportSum(_out);
  int get receipts => reportSum(_receipts);
  int get payments => reportSum(_payments);
  int get credit => reportSum(_credit);
  int get newDebts => reportSum([credit, ..._extraDebt]);
  int get cost => reportSum(_costs);
  int get expenses => reportSum(_expenses);
  int get funding => reportSum(_funding);
  int get refunds => reportSum(_refunds);
  int get loans => reportSum(_loans);
  int get discounts => reportSum(_discounts);
  int get vouchers => reportSum(_vouchers);
  int get tickets => _tickets.length;
  int memberships = 0;
  int? get ticket =>
      complete && tickets > 0 ? roundedRatio(sales!, tickets) : null;
  int? get dailyAverage => sales != null && missing == 0 && !partial
      ? roundedRatio(sales!, days)
      : null;
  int? get bestDay => daily.isEmpty || missing > 0
      ? null
      : daily.keys.reduce((a, b) => daily[a]! >= daily[b]! ? a : b);
  int? get flow => complete && activity
      ? reportSum([
          receipts,
          payments,
          -cardSales,
          -cardPayments,
          cardSettled,
          -outflows!,
          -refunds,
        ])
      : null;
  int? get profit =>
      complete && activity ? reportSum([sales ?? 0, -cost, -expenses]) : null;
  // How much would have been left had the business covered its owner's
  // operating advances itself? Exclude personal loans and principal repayments.
  int? get selfFunded =>
      flow == null ? null : reportSum([flow!, refunds, -funding, loans]);
  void _add(Map<String, int> map, String key, int value) {
    map[key] = reportSum([map[key] ?? 0, value]);
  }

  void _outflow(String reason, int? amount) {
    if (amount == null) {
      missingOut++;
      return;
    }
    _out.add(amount);
    _add(expensesByType, reason, amount);
  }

  void _sold(
    DateTime at,
    String name,
    int? quantity,
    int? amount,
    String group,
  ) {
    if (quantity != null) {
      _add(quantities, name, quantity);
    }
    if (amount == null) {
      missing++;
      return;
    }
    _sales.add(amount);
    _add(salesByType, group, amount);
    final day = bogotaTime(at).day;
    daily[day] = reportSum([daily[day] ?? 0, amount]);
  }
}

String _category(ReportSaleLine line) {
  if (line.isEvent) return 'Eventos';
  if (line.productId == 'membership:elven') return 'Membresías';
  if (line.productId.startsWith('bulk:sales:')) return 'Bulk';
  if (line.productId == 'rental:sales:games') return 'Alquileres';
  if (line.productName.trim().toLowerCase().replaceAll('í', 'i') == 'pasadia') {
    return 'Pasadías';
  }
  return line.categoryName;
}

/// Captures the additional dated facts in the same read transaction as Reportes.
class BalanceBuilder {
  BalanceBuilder(this.now) {
    for (
      var d = balanceStart;
      !d.isAfter(now);
      d = DateTime.utc(d.year, d.month + 1)
    ) {
      final current = monthOf(now) == d;
      months[d] = BalanceMonth(
        d,
        current ? now.day : DateTime.utc(d.year, d.month + 1, 0).day,
        current,
      );
    }
  }
  final DateTime now; // Bogotá wall clock encoded as UTC, as in ReportPeriod.
  final months = <DateTime, BalanceMonth>{};
  BalanceMonth? _at(DateTime at) {
    final local = bogotaTime(at);
    return local.isBefore(
          DateTime.utc(now.year, now.month, now.day, now.hour, now.minute + 1),
        )
        ? months[monthOf(local)]
        : null;
  }

  void historicalOutflow(DateTime at, int? amount) {
    _at(at)?._outflow('Egresos históricos', amount);
  }

  void journal(
    DateTime at,
    String type,
    BigInt debitMinusCredit, {
    required bool debt,
    required bool investment,
    required bool cash,
    bool card = false,
    String? reason,
    bool stockAdjustment = false,
  }) {
    final m = _at(at);
    if (m == null) return;
    if (stockAdjustment) {
      if (debitMinusCredit.isNegative) {
        m.additions = reportMinor(BigInt.from(m.additions) - debitMinusCredit);
      } else {
        m.removals = reportMinor(BigInt.from(m.removals) + debitMinusCredit);
      }
    }
    if (debt) m._debt += debitMinusCredit;
    if (card) m._card += debitMinusCredit;
    if (cash) m._cash += debitMinusCredit;
    if (investment) {
      m._investment -= debitMinusCredit;
      if (type == 'investment_opening') {
        m._opening = reportMinor(BigInt.from(m._opening) - debitMinusCredit);
        return;
      }
      if (type == 'investment_refund') {
        m._refunds.add(reportMinor(debitMinusCredit));
      } else {
        m._funding.add(reportMinor(-debitMinusCredit));
        m._add(m.fundedByType, switch (type) {
          'debtor_loan' => 'Préstamos personales',
          'investment_purchase' || 'purchase_correction_funding' => 'Compras',
          'event_creation' || 'event_correction_payment' => 'Eventos',
          _ => reason ?? 'Otros',
        }, reportMinor(-debitMinusCredit));
        if (type == 'debtor_loan') m._loans.add(reportMinor(-debitMinusCredit));
      }
    }
  }

  Future<List<BalanceMonth>> finish(
    ReportsSnapshot report,
    DateTime nativeFrom,
    Future<int?> Function(String, DateTime) historical,
  ) async {
    for (final item in report.items.where(
      (s) => s.id.startsWith('legacy-sale:'),
    )) {
      final m = _at(item.occurredAtUtc);
      if (m == null) continue;
      if (item.amountMinor != null) {
        m.estimated++;
        m._add(m.salesByPayment, item.paymentMethod, item.amountMinor!);
      }
      m._sold(
        item.occurredAtUtc,
        item.productName,
        item.quantity,
        item.amountMinor,
        'Histórico sin categoría',
      );
    }
    for (final line in report.sales) {
      final m = _at(line.occurredAtUtc);
      if (m == null) continue;
      m._sold(
        line.occurredAtUtc,
        line.productName,
        line.quantity,
        line.salesMinor,
        _category(line),
      );
      m._tickets.add(line.documentId);
      for (final (method, amount) in [
        ('Efectivo', line.cashMinor),
        ('Transferencia', line.transferMinor),
        ('Datáfono', line.cardMinor),
        ('Deudas', line.creditMinor),
        (
          'Otro',
          reportSum([
            line.salesMinor,
            -line.cashMinor,
            -line.transferMinor,
            -line.cardMinor,
            -line.creditMinor,
          ]),
        ),
      ]) {
        if (amount != 0) m._add(m.salesByPayment, method, amount);
      }
      if (!line.isEvent) m._costs.add(line.costMinor);
      m._credit.add(line.creditMinor);
      m._discounts.add(line.discountMinor);
      m._vouchers.add(line.voucherMinor);
      if (line.productId == 'membership:elven') m.memberships += line.quantity;
    }
    for (final expense in report.expenses) {
      _at(expense.occurredAtUtc)?._expenses.add(expense.amountMinor);
    }
    for (final change in report.debtChanges.where(
      (d) => !d.isLegacyAssignment,
    )) {
      _at(change.occurredAtUtc)?._extraDebt.add(change.amountMinor);
    }
    final cardIds = {
      for (final a in report.accounts)
        if (a.role == ReportAccountRole.card) a.id,
    };
    for (final t in report.transfers.where(
      (t) => cardIds.contains(t.sourceAccountId),
    )) {
      final m = _at(t.occurredAtUtc);
      if (m == null) continue;
      m.cardSettled = reportSum([m.cardSettled, t.amountMinor]);
      m.cardFees = reportSum([m.cardFees, t.feeMinor]);
      if (t.feeMinor > 0) m._outflow('Comisión de tarjeta', t.feeMinor);
    }
    final operating = {
      for (final a in report.accounts)
        if (a.role == ReportAccountRole.cash ||
            a.role == ReportAccountRole.transfer)
          a.id,
    };
    for (final movement in report.movements) {
      final m = _at(movement.occurredAtUtc);
      if (m == null) continue;
      final amount = movement.amountMinor;
      final kind = movement.kind;
      if (cardIds.contains(movement.accountId)) {
        if (kind == ReportMovementKind.saleReceipt) {
          m.cardSales = reportSum([m.cardSales, amount]);
        }
        if (kind == ReportMovementKind.debtorPayment) {
          m.cardPayments = reportSum([m.cardPayments, amount]);
        }
      }
      if (kind == ReportMovementKind.saleReceipt) m._receipts.add(amount);
      if (kind == ReportMovementKind.debtorPayment) m._payments.add(amount);
      if (!operating.contains(movement.accountId) ||
          kind == ReportMovementKind.opening ||
          kind == ReportMovementKind.transfer ||
          kind == ReportMovementKind.investmentRefund) {
        continue;
      }
      if (amount < 0 || kind == ReportMovementKind.purchaseCorrection) {
        final reason = switch (kind) {
          ReportMovementKind.purchaseCorrection ||
          ReportMovementKind.purchasePayment => 'Compras',
          ReportMovementKind.eventPayment => 'Eventos',
          _ => movement.reason.isEmpty ? 'Otros' : movement.reason,
        };
        m._outflow(reason, reportMinor(-BigInt.from(amount)));
      }
    }
    var card = BigInt.zero,
        debt = BigInt.zero,
        investment = BigInt.zero,
        cash = BigInt.zero;
    final start = bogotaTime(nativeFrom);
    int initial = 0, paid = 0, recovered = 0;
    for (final m in months.values) {
      final next = DateTime.utc(m.date.year, m.date.month + 1);
      m.tracked = next.isAfter(start);
      m.partial =
          m.date == balanceStart ||
          (m.tracked && m.date.isBefore(start)) ||
          (m.date == DateTime.utc(2026, 3)) ||
          m.missing > 0 ||
          m.missingOut > 0;
      m.debtStart = m.date.isAfter(start)
          ? reportMinor(debt)
          : await historical(
              'receivables',
              m.date.add(const Duration(hours: 5)),
            );
      if (!m.date.isBefore(start)) m.investmentStart = reportMinor(investment);
      debt += m._debt;
      investment += m._investment;
      cash += m._cash;
      card += m._card;
      m.cardPending = reportMinor(card);
      if (m.tracked) {
        initial = reportSum([initial, m._opening]);
        paid = reportSum([paid, m.funding]);
        recovered = reportSum([recovered, m.refunds]);
        m.openingInvestment = initial;
        m.allFunding = paid;
        m.allRefunds = recovered;
        m.debtEnd = reportMinor(debt);
        m.available = reportMinor(cash);
        m.investmentEnd = reportMinor(investment);
      } else {
        final end = next.add(const Duration(hours: 5));
        m.debtEnd = await historical('receivables', end);
        final balances = [
          for (final key in ['cash', 'nequi', 'reserve'])
            await historical(key, end),
        ];
        if (!balances.contains(null)) {
          m.available = reportSum(balances.cast<int>());
        }
      }
    }
    return months.values.toList(growable: false);
  }
}
