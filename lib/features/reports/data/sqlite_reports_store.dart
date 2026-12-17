import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'monthly_stock.dart';
import '../../../core/infrastructure/database/app_database.dart';
import '../../legacy_conversion/domain/legacy_time.dart';
import '../../treasury/domain/legacy_treasury_snapshot.dart';
import '../domain/reports_store.dart';
import '../domain/monthly_balance.dart';
import '../../../core/infrastructure/database/investment_ledger.dart';

/// Pure read model. A single SQLite transaction supplies every report section.
class SqliteReportsStore implements ReportsStore, BalanceStore, GoalStore {
  SqliteReportsStore(this.database);
  final AppDatabase database;
  File _goalFile(DateTime month) =>
      File('${database.database.path}.meta-${month.year}-${month.month}');
  @override
  Future<void> saveGoal(DateTime month, int? amount) async {
    if (database.database.path == ':memory:' ||
        (amount != null && amount <= 0)) {
      throw ArgumentError();
    }
    final target = _goalFile(month);
    if (amount == null) {
      if (await target.exists()) await target.delete();
      return;
    }
    final next = File('${target.path}.tmp');
    await next.writeAsString('$amount', flush: true);
    await next.rename(target.path);
  }

  @override
  Future<ReportsSnapshot> load(ReportPeriod period) => _read(period);

  @override
  Future<List<BalanceMonth>> loadBalance(DateTime nowUtc) async {
    final local = bogotaTime(nowUtc);
    if (local.isBefore(balanceStart)) return const [];
    final builder = BalanceBuilder(local);
    final lastDay = DateTime.utc(local.year, local.month, 0);
    final cut = BalanceBuilder(
      DateTime.utc(
        lastDay.year,
        lastDay.month,
        math.min(local.day, lastDay.day),
        local.day > lastDay.day ? 23 : local.hour,
        local.day > lastDay.day ? 59 : local.minute,
      ),
    );
    await _read(ReportPeriod.timed(start: balanceStart, end: local), [
      builder,
      if (cut.months.isNotEmpty) cut,
    ]);
    builder.months.values.last.previousCut = cut.months.values.lastOrNull;
    if (database.database.path != ':memory:') {
      for (final m in builder.months.values) {
        final f = _goalFile(m.date);
        if (await f.exists()) {
          final goal = int.tryParse(await f.readAsString());
          if (goal != null && goal > 0) m.goal = goal;
        }
      }
    }
    return builder.months.values.toList(growable: false);
  }

  Future<ReportsSnapshot> _read(
    ReportPeriod period, [
    List<BalanceBuilder> builders = const [],
  ]) => database.database.transaction((txn) async {
    final profile = await txn.query('app_profile');
    if (profile.length != 1 ||
        profile.single['business_timezone'] != 'America/Bogota') {
      throw const ReportsValidationException(
        'Configura un espacio de trabajo con zona horaria Bogotá.',
      );
    }
    final accounts = await txn.rawQuery('''SELECT cash.* FROM cash_accounts cash
JOIN ledger_accounts ledger ON ledger.id=cash.ledger_account_id AND ledger.class='asset' AND ledger.role='cash'
ORDER BY cash.name COLLATE NOCASE,cash.id''');
    final options = await txn.query('quick_payment_options');
    final roles = <String, ReportAccountRole>{
      'treasury:main-cash': ReportAccountRole.reserve,
    };
    for (final spec in [
      ('quick-default:EFECTIVO', ReportAccountRole.cash),
      ('quick-default:NEQUI', ReportAccountRole.transfer),
      ('quick-default:DATAFONO', ReportAccountRole.card),
    ]) {
      final option = options.where((r) => r['id'] == spec.$1).firstOrNull;
      if (option != null) {
        roles[option['cash_account_id'] as String] = spec.$2;
      }
    }
    final journal = await txn.rawQuery(
      '''SELECT line.debit_minor,line.credit_minor,line.account_id,
ledger.role ledger_role,ledger.class ledger_class,document.id document_id,document.command_id,
document.occurred_at_utc,document.type,cash.id cash_id,cash.name cash_name
FROM journal_lines line JOIN journal_entries entry ON entry.id=line.entry_id AND entry.status='posted'
JOIN business_documents document ON document.id=entry.document_id AND document.status='posted'
JOIN ledger_accounts ledger ON ledger.id=line.account_id
LEFT JOIN cash_accounts cash ON cash.ledger_account_id=ledger.id
ORDER BY document.id,line.sequence,line.id''',
    );
    final imports = await txn.rawQuery(
      '''SELECT document.occurred_at_utc FROM treasury_openings opening
JOIN business_documents document ON document.id=opening.document_id AND document.status='posted'
JOIN journal_entries entry ON entry.document_id=document.id AND entry.status='posted' ''',
    );
    final importedDates =
        imports.map((r) => _date(r['occurred_at_utc'])).toList()..sort();
    final coverage = importedDates.firstOrNull;
    // The opening balance is strictly before the start instant. An imported
    // snapshot at that same instant supplies no preceding balance.
    var openingKnown = coverage == null || period.startUtc.isAfter(coverage);
    var closingKnown =
        coverage == null || period.endExclusiveUtc.isAfter(coverage);
    final nativeOpeningKnown = openingKnown, nativeClosingKnown = closingKnown;
    final warnings = <String>[
      'Categorías según clasificación actual. Precios, nombres y costos de venta conservan el valor registrado en cada operación.',
    ];

    final requests = await txn.query(
      'quick_sale_requests',
      where: "status='confirmed'",
    );
    final bySaleCommand = <String, Map<String, Object?>>{
      for (final r in requests) r['sale_command_id'] as String: r,
    };
    final immediateCollections = requests
        .map((r) => r['collection_command_id'])
        .toSet();
    final treasury = await txn.rawQuery(
      '''SELECT operation.*,document.occurred_at_utc FROM treasury_operations operation
JOIN business_documents document ON document.id=operation.document_id AND document.status='posted'
JOIN journal_entries entry ON entry.document_id=document.id AND entry.status='posted' ''',
    );
    final treasuryByDoc = {
      for (final r in treasury) r['document_id'] as String: r,
    };
    final eventRows = await txn.rawQuery(
      '''SELECT event.*,document.occurred_at_utc FROM events event
JOIN business_documents document ON document.id=event.document_id AND document.status='posted'
JOIN journal_entries entry ON entry.document_id=document.id AND entry.status='posted' ''',
    );
    final eventByDoc = {
      for (final r in eventRows) r['document_id'] as String: r,
    };
    final eventCorrections = await txn.query(
      'catalog_corrections',
      where: "kind='event'",
      orderBy: 'sequence',
    );
    final correctionPayments = {
      for (final p in await txn.query('event_correction_payments'))
        p['document_id'] as String: p,
    };
    final correctionByStockCommand = <String, String>{};
    for (final correction in eventCorrections) {
      final request = (await txn.query(
        'catalog_correction_requests',
        where: 'command_id=?',
        whereArgs: [correction['command_id']],
      )).single;
      final plan =
          jsonDecode(request['canonical_payload'] as String)
              as Map<String, dynamic>;
      for (final stock in plan['stockChanges'] as List) {
        correctionByStockCommand[stock['commandId'] as String] =
            (plan['after'] as Map)['name'] as String;
      }
    }
    final debtPayments = await txn.query('debtor_payments');
    final debtorByDoc = {
      for (final r in debtPayments)
        r['document_id'] as String: r['name_snapshot'] as String,
    };
    final collectionRows = await txn.query('collections');
    final collectionByDoc = {
      for (final r in collectionRows) r['document_id'] as String: r,
    };
    final supplierRows = await txn.query('supplier_payments');
    final supplierByDoc = {
      for (final r in supplierRows) r['document_id'] as String: r,
    };

    final ownerExpenses = await txn.query('investment_expenses');
    final reasons = {
      for (final e in ownerExpenses) e['document_id']: e['reason'] as String,
    };
    final opening = <String, BigInt>{}, closing = <String, BigInt>{};
    var debtOpening = BigInt.zero, debtClosing = BigInt.zero;
    final grouped = <(String, String), _CashMovement>{};
    final expenseGroups = <String, _Expense>{};
    for (final row in journal) {
      final date = _date(row['occurred_at_utc']),
          amount =
              BigInt.from(row['debit_minor'] as int) -
              BigInt.from(row['credit_minor'] as int);
      if (!date.isBefore(period.endExclusiveUtc)) continue;
      final isDebt =
          row['ledger_role'] == 'customer_receivable' ||
          row['account_id'] == 'system:legacy-customer-receivables';
      if (isDebt) {
        debtClosing += amount;
        if (date.isBefore(period.startUtc)) debtOpening += amount;
      }
      final cashId = row['cash_id'] as String?;
      for (final balance in builders) {
        balance.journal(
          date,
          row['type'] as String,
          amount,
          debt: isDebt,
          investment: row['account_id'] == InvestmentLedger.accountId,
          cash:
              roles.containsKey(cashId) &&
              roles[cashId] != ReportAccountRole.card,
          card: roles[cashId] == ReportAccountRole.card,
          reason: reasons[row['document_id']],
          stockAdjustment:
              row['type'] == 'stock_adjustment' &&
              row['ledger_class'] == 'expense',
        );
      }
      if (cashId != null) {
        closing[cashId] = (closing[cashId] ?? BigInt.zero) + amount;
        if (date.isBefore(period.startUtc)) {
          opening[cashId] = (opening[cashId] ?? BigInt.zero) + amount;
        } else {
          final key = (row['document_id'] as String, cashId);
          grouped.putIfAbsent(key, () => _CashMovement(row)).amount += amount;
        }
      }
      if (period.contains(date) &&
          row['ledger_class'] == 'expense' &&
          !eventByDoc.containsKey(row['document_id'])) {
        expenseGroups
                .putIfAbsent(row['document_id'] as String, () => _Expense(row))
                .amount +=
            amount;
      }
    }
    final accountNames = {
      for (final a in accounts) a['id'] as String: a['name'] as String,
    };
    final movements = <ReportMovement>[];
    for (final movement in grouped.values) {
      final row = movement.row,
          doc = row['document_id'] as String,
          type = row['type'] as String;
      final op = treasuryByDoc[doc],
          event = eventByDoc[doc],
          collection = collectionByDoc[doc],
          supplier = supplierByDoc[doc];
      final kind = switch (type) {
        'cash_opening' ||
        'treasury_opening' ||
        'investment_opening' => ReportMovementKind.opening,
        'investment_refund' => ReportMovementKind.investmentRefund,
        'cash_transfer' => ReportMovementKind.transfer,
        'cash_expense' => ReportMovementKind.expense,
        'event_creation' ||
        'event_correction_payment' => ReportMovementKind.eventPayment,
        'debtor_collection' => ReportMovementKind.debtorPayment,
        'customer_collection'
            when immediateCollections.contains(row['command_id']) =>
          ReportMovementKind.saleReceipt,
        'customer_collection' => ReportMovementKind.debtorPayment,
        'supplier_payment' => ReportMovementKind.purchasePayment,
        'purchase_correction_funding' => ReportMovementKind.purchaseCorrection,
        _ => ReportMovementKind.other,
      };
      final concept = switch (kind) {
        ReportMovementKind.opening => 'Saldo inicial registrado',
        ReportMovementKind.investmentRefund => 'Devolución de inversión',
        ReportMovementKind.saleReceipt =>
          'Venta: ${collection?['sale_label_snapshot'] ?? doc}',
        ReportMovementKind.debtorPayment =>
          'Abono: ${debtorByDoc[doc] ?? collection?['customer_name_snapshot'] ?? 'Cliente'}',
        ReportMovementKind.purchasePayment =>
          'Pago de compra: ${supplier?['supplier_name_snapshot'] ?? 'Proveedor'}',
        ReportMovementKind.purchaseCorrection => 'Corrección de compra',
        ReportMovementKind.expense => 'Gasto: ${op?['reason'] ?? 'Otro'}',
        ReportMovementKind.eventPayment =>
          'Costo fijo de evento: ${event?['name_snapshot'] ?? correctionPayments[doc]?['name_snapshot'] ?? 'Evento'}',
        ReportMovementKind.transfer =>
          'Transferencia: ${op?['source_account_name_snapshot'] ?? 'Origen'} → ${op?['destination_account_name_snapshot'] ?? 'Destino'}',
        ReportMovementKind.other => 'Movimiento: $type',
      };
      movements.add(
        ReportMovement(
          id: '$doc:${row['cash_id']}',
          documentId: doc,
          occurredAtUtc: _date(row['occurred_at_utc']),
          accountId: row['cash_id'] as String,
          accountName: row['cash_name'] as String,
          kind: kind,
          concept: concept,
          amountMinor: reportMinor(movement.amount),
          reason: op?['reason'] as String? ?? '',
          debtorName: kind == ReportMovementKind.debtorPayment
              ? debtorByDoc[doc] ??
                    (collection?['customer_name_snapshot'] as String?)
              : null,
        ),
      );
    }
    movements.sort((a, b) => b.occurredAtUtc.compareTo(a.occurredAtUtc));

    final saleRows = await txn.rawQuery(
      '''SELECT line.*,sale.label_snapshot,document.command_id,document.occurred_at_utc,
catalog.category_id,category.name category_name,event.product_id event_product_id
FROM sale_lines line JOIN sales sale ON sale.document_id=line.sale_id
JOIN business_documents document ON document.id=sale.document_id AND document.status='posted'
JOIN journal_entries entry ON entry.document_id=document.id AND entry.status='posted'
JOIN catalog_items catalog ON catalog.id=line.product_id LEFT JOIN categories category ON category.id=catalog.category_id
LEFT JOIN events event ON event.product_id=line.product_id
ORDER BY document.occurred_at_utc,document.id,line.sequence''',
    );
    final tenders = <(String, String), _Tender>{};
    for (final table in [
      'quick_sale_line_payments',
      'quick_sale_line_tenders',
      'quick_sale_split_tenders',
    ]) {
      for (final row in await txn.query(table)) {
        final key = (
          row['sale_document_id'] as String,
          row['product_id'] as String,
        );
        final tender = tenders.putIfAbsent(key, _Tender.new),
            amount = BigInt.from(row['total_minor'] as int);
        if (row['is_credit'] == 1) {
          tender.credit += amount;
        } else {
          final role = roles[row['cash_account_id']];
          if (role == ReportAccountRole.cash) {
            tender.cash += amount;
          } else if (role == ReportAccountRole.transfer) {
            tender.transfer += amount;
          } else if (role == ReportAccountRole.card) {
            tender.card += amount;
          } else {
            tender.other += amount;
          }
        }
      }
    }
    final voucherByProduct = <(String, String), BigInt>{};
    for (final v in await txn.rawQuery(
      '''SELECT a.confirmed_document_id,p.allocations_json
      FROM membership_voucher_collections v JOIN membership_voucher_plans p ON p.request_id=v.request_id
      JOIN quick_sale_requests r ON r.command_id=v.request_id JOIN quick_sales_accounts a ON a.id=r.account_id
      JOIN business_documents d ON d.id=v.document_id AND d.status='posted'
      JOIN journal_entries e ON e.document_id=d.id AND e.status='posted' ''',
    )) {
      for (final part in jsonDecode(v['allocations_json'] as String) as List) {
        final key = (
          v['confirmed_document_id'] as String,
          part['productId'] as String,
        );
        voucherByProduct.update(
          key,
          (n) => n + BigInt.from(part['amountMinor'] as int),
          ifAbsent: () => BigInt.from(part['amountMinor'] as int),
        );
      }
    }
    final discountByProduct = <(String, String), BigInt>{};
    for (final d in await txn.rawQuery(
      '''SELECT r.sale_document_id,p.allocations_json
      FROM sale_discount_redemptions v JOIN sale_discount_plans p ON p.request_id=v.request_id
      JOIN(SELECT q.command_id,json_extract(c.response_json,'\$.result.saleDocumentId') sale_document_id
        FROM quick_sale_requests q JOIN command_log c ON c.id=q.command_id WHERE q.status='confirmed') r ON r.command_id=v.request_id
      JOIN business_documents doc ON doc.id=v.document_id AND doc.status='posted'
      JOIN journal_entries e ON e.document_id=doc.id AND e.status='posted' ''',
    )) {
      for (final part in jsonDecode(d['allocations_json'] as String) as List) {
        final key = (
          d['sale_document_id'] as String,
          part['productId'] as String,
        );
        discountByProduct.update(
          key,
          (n) => n + BigInt.from(part['amountMinor'] as int),
          ifAbsent: () => BigInt.from(part['amountMinor'] as int),
        );
      }
    }
    final sales = <ReportSaleLine>[];
    var hasOtherSelectedTender = false;
    for (final row in saleRows) {
      final date = _date(row['occurred_at_utc']);
      if (!period.contains(date)) continue;
      final quick = bySaleCommand[row['command_id']],
          gross = BigInt.from(row['total_minor'] as int);
      final tender =
          tenders[(row['sale_id'] as String, row['product_id'] as String)] ??
          _Tender();
      hasOtherSelectedTender =
          hasOtherSelectedTender || tender.other != BigInt.zero;
      final voucher =
          voucherByProduct[(
            row['sale_id'] as String,
            row['product_id'] as String,
          )] ??
          BigInt.zero;
      final discount =
          discountByProduct[(
            row['sale_id'] as String,
            row['product_id'] as String,
          )] ??
          BigInt.zero;
      final credit = quick == null ? gross : tender.credit - voucher - discount;
      if (quick != null &&
          gross !=
              tender.cash +
                  tender.card +
                  tender.transfer +
                  tender.other +
                  tender.credit) {
        throw const ReportsValidationException(
          'Una venta no coincide con sus formas de pago registradas.',
        );
      }
      sales.add(
        ReportSaleLine(
          id: row['id'] as String,
          documentId: row['sale_id'] as String,
          saleLabel: row['label_snapshot'] as String,
          occurredAtUtc: date,
          productId: row['product_id'] as String,
          productName: row['name_snapshot'] as String,
          categoryId: row['category_id'] as String? ?? '',
          categoryName: row['category_name'] as String? ?? 'Sin categoría',
          quantity: row['quantity'] as int,
          salesMinor: reportMinor(gross - voucher - discount),
          voucherMinor: reportMinor(voucher),
          discountMinor: reportMinor(discount),
          costMinor: row['total_cost_minor'] as int,
          cashMinor: reportMinor(tender.cash),
          cardMinor: reportMinor(tender.card),
          transferMinor: reportMinor(tender.transfer),
          creditMinor: reportMinor(credit),
          isEvent: row['event_product_id'] != null,
        ),
      );
    }
    if (hasOtherSelectedTender) {
      warnings.add(
        'Hay ventas cobradas en otras cuentas locales. El total de ventas las incluye; consulta sus movimientos por cuenta.',
      );
    }
    final transfers = <ReportTransfer>[
      for (final op in treasury.where(
        (op) =>
            op['kind'] == 'transfer' &&
            period.contains(_date(op['occurred_at_utc'])),
      ))
        ReportTransfer(
          documentId: op['document_id'] as String,
          occurredAtUtc: _date(op['occurred_at_utc']),
          sourceAccountId: op['source_account_id'] as String,
          sourceName: op['source_account_name_snapshot'] as String,
          destinationAccountId: op['destination_account_id'] as String,
          destinationName: op['destination_account_name_snapshot'] as String,
          amountMinor: op['amount_minor'] as int,
          feeMinor: op['fee_minor'] as int,
          note: op['note'] as String? ?? '',
        ),
    ];
    for (final expense in ownerExpenses) {
      treasuryByDoc[expense['document_id'] as String] = expense;
    }
    final expenses = <ReportExpense>[
      for (final expense in expenseGroups.values)
        ReportExpense(
          documentId: expense.row['document_id'] as String,
          occurredAtUtc: _date(expense.row['occurred_at_utc']),
          reason:
              correctionPayments.containsKey(expense.row['document_id']) ||
                  correctionByStockCommand.containsKey(
                    expense.row['command_id'],
                  )
              ? 'Evento'
              : expense.row['type'] == 'cash_transfer'
              ? 'Comisión de tarjeta'
              : treasuryByDoc[expense.row['document_id']]?['reason']
                        as String? ??
                    'Otro',
          concept:
              correctionPayments[expense.row['document_id']]?['name_snapshot']
                  as String? ??
              correctionByStockCommand[expense.row['command_id']] ??
              treasuryByDoc[expense.row['document_id']]?['note'] as String? ??
              'Gasto registrado',
          amountMinor: reportMinor(expense.amount),
          isEvent:
              correctionPayments.containsKey(expense.row['document_id']) ||
              correctionByStockCommand.containsKey(expense.row['command_id']),
        ),
      for (final event in eventRows.where(
        (e) => period.contains(_date(e['occurred_at_utc'])),
      ))
        ReportExpense(
          documentId: event['document_id'] as String,
          occurredAtUtc: _date(event['occurred_at_utc']),
          reason: 'Evento',
          concept: event['name_snapshot'] as String,
          amountMinor: event['total_cost_minor'] as int,
          isEvent: true,
        ),
    ];
    final openingRows = await txn.rawQuery(
      '''SELECT opening.*,document.occurred_at_utc FROM debtor_openings opening
JOIN business_documents document ON document.id=opening.document_id AND document.status='posted'
JOIN journal_entries entry ON entry.document_id=document.id AND entry.status='posted' ''',
    );
    final debtChanges = <ReportDebtChange>[
      for (final loan in await txn.rawQuery(
        '''SELECT loan.*,document.occurred_at_utc FROM debtor_loans loan
 JOIN business_documents document ON document.id=loan.document_id AND document.status='posted'
 JOIN journal_entries entry ON entry.document_id=document.id AND entry.status='posted' ''',
      ))
        if (period.contains(_date(loan['occurred_at_utc'])))
          ReportDebtChange(
            documentId: loan['document_id'] as String,
            occurredAtUtc: _date(loan['occurred_at_utc']),
            concept: 'Préstamo desde inversión: ${loan['name_snapshot']}',
            amountMinor: loan['amount_minor'] as int,
            isLegacyAssignment: false,
          ),
      for (final opening in openingRows.where(
        (o) => period.contains(_date(o['occurred_at_utc'])),
      ))
        ReportDebtChange(
          documentId: opening['document_id'] as String,
          occurredAtUtc: _date(opening['occurred_at_utc']),
          concept: 'Saldo anterior: ${opening['name_snapshot']}',
          amountMinor: opening['amount_minor'] as int,
          isLegacyAssignment: opening['source'] == 'legacy',
        ),
    ];
    final eventResults = <ReportEventResult>[];
    for (final event in eventRows.where(
      (e) => _date(e['occurred_at_utc']).isBefore(period.endExclusiveUtc),
    )) {
      final lines = saleRows.where(
        (l) =>
            l['product_id'] == event['product_id'] &&
            _date(l['occurred_at_utc']).isBefore(period.endExclusiveUtc),
      );
      eventResults.add(
        ReportEventResult(
          productId: event['product_id'] as String,
          name: event['name_snapshot'] as String,
          createdAtUtc: _date(event['occurred_at_utc']),
          quantity: reportSum(lines.map((l) => l['quantity'] as int)),
          salesMinor: reportSum(
            lines.map(
              (l) => reportMinor(
                BigInt.from(l['total_minor'] as int) -
                    (voucherByProduct[(
                          l['sale_id'] as String,
                          l['product_id'] as String,
                        )] ??
                        BigInt.zero) -
                    (discountByProduct[(
                          l['sale_id'] as String,
                          l['product_id'] as String,
                        )] ??
                        BigInt.zero),
              ),
            ),
          ),
          costMinor: reportSum([
            event['total_cost_minor'] as int,
            for (final change in eventCorrections.where(
              (c) =>
                  c['product_id'] == event['product_id'] &&
                  _date(c['occurred_at_utc']).isBefore(period.endExclusiveUtc),
            ))
              ((jsonDecode(change['after_json'] as String)
                          as Map)['stockCostDelta']
                      as int) +
                  ((jsonDecode(change['after_json'] as String)
                          as Map)['additionalFixedCost']
                      as int),
          ]),
        ),
      );
    }
    final converted = await txn.query(
      'legacy_conversions',
      where: "status='complete'",
    );
    final nativeSaleTotals = ReportSalesTotals.fromNative(sales);
    final nativeOutflows = ReportOutflowTotals.fromNative(movements, [
      for (final account in accounts)
        ReportAccount(
          id: account['id'] as String,
          name: account['name'] as String,
          role: roles[account['id']] ?? ReportAccountRole.other,
          openingMinor: null,
          closingMinor: null,
        ),
    ]);
    final historicalOutflows = [BigInt.zero, BigInt.zero];
    final unpricedOutflows = [0, 0];
    final unpriced = [0, 0, 0, 0];
    final estimated = [BigInt.zero, BigInt.zero, BigInt.zero, BigInt.zero];
    final items = <ReportItem>[];
    var estimatedSales = 0;
    var unpricedTransferRecords = 0;
    if (converted.isNotEmpty) {
      final oldTransfers = await txn.query(
        'legacy_source_rows',
        columns: ['source_id', 'row_json'],
        where: "source_table='transfermovements'",
      );
      for (final row in oldTransfers) {
        final old =
            jsonDecode(row['row_json'] as String) as Map<String, dynamic>;
        if ((old['tipo'] as String? ?? '').trim().toLowerCase() !=
            'transferencia') {
          continue;
        }
        DateTime? date;
        try {
          date = parseLegacyDate(old['fecha']);
        } on FormatException {
          throw const ReportsValidationException(
            'Una transferencia antigua tiene una fecha inválida.',
          );
        }
        if (date == null) {
          throw const ReportsValidationException(
            'Una transferencia antigua no tiene fecha.',
          );
        }
        if (!period.contains(date)) continue;
        int? amount;
        try {
          amount = legacyTreasuryAmountToMinor(
            '${old['monto']}',
            moneyScale: profile.single['money_scale'] as int,
          );
        } on LegacyTreasuryFormatException {
          /* Preserve incomplete amounts. */
        }
        if (amount == null || amount < 0) {
          unpricedTransferRecords++;
          continue;
        }
        final source = (old['cuenta_origen'] as String? ?? '').trim();
        final destination = (old['cuenta_destino'] as String? ?? '').trim();
        transfers.add(
          ReportTransfer(
            documentId: 'legacy-transfer:${row['source_id']}',
            occurredAtUtc: date,
            sourceAccountId: 'legacy-account:${source.toLowerCase()}',
            sourceName: source,
            destinationAccountId: 'legacy-account:${destination.toLowerCase()}',
            destinationName: destination,
            amountMinor: amount,
            note: old['motivo'] as String? ?? '',
            isHistorical: true,
          ),
        );
      }
      final oldMovements = await txn.query(
        'legacy_source_rows',
        columns: ['row_json'],
        where: "source_table='movimientos'",
      );
      for (final row in oldMovements) {
        final movement =
            jsonDecode(row['row_json'] as String) as Map<String, dynamic>;
        if ((movement['tipo'] as String? ?? '').trim().toLowerCase() !=
            'egreso') {
          continue;
        }
        final account = (movement['cuenta'] as String? ?? '')
            .trim()
            .toLowerCase();
        final group = switch (account) {
          'caja' || 'efectivo' || 'cash' => 0,
          'nequi' || 'transferencia' || 'transfer' => 1,
          _ => -1,
        };
        // Caja mayor and decreases of debt are outside Caja/Nequi outflows.
        if (group < 0) continue;
        DateTime? date;
        try {
          date = parseLegacyDate(movement['fecha']);
        } on FormatException {
          throw const ReportsValidationException(
            'Un egreso antiguo tiene una fecha inválida.',
          );
        }
        if (date == null) {
          throw const ReportsValidationException(
            'Un egreso antiguo no tiene fecha.',
          );
        }
        if (!period.contains(date)) continue;
        int? amount;
        try {
          amount = legacyTreasuryAmountToMinor(
            '${movement['monto']}',
            moneyScale: profile.single['money_scale'] as int,
          );
        } on LegacyTreasuryFormatException {
          /* Preserve unknown amounts. */
        }
        for (final balance in builders) {
          balance.historicalOutflow(
            date,
            amount == null || amount < 0 ? null : amount,
          );
        }
        if (amount == null || amount < 0) {
          unpricedOutflows[group]++;
        } else {
          historicalOutflows[group] += BigInt.from(amount);
        }
      }
      final legacySales = await txn.rawQuery('''
SELECT sale.source_id, sale.row_json, product.row_json product_json
FROM legacy_source_rows sale
LEFT JOIN legacy_source_rows product ON product.source_table='products'
  AND product.source_id=json_extract(sale.row_json, '\$.productId')
  AND product.conversion_id=sale.conversion_id
WHERE sale.source_table='sales' ''');
      for (final row in legacySales) {
        final archived =
            jsonDecode(row['row_json'] as String) as Map<String, dynamic>;
        DateTime? date;
        try {
          date = parseLegacyDate(archived['date']);
        } on FormatException {
          throw const ReportsValidationException(
            'Una venta antigua no tiene una fecha válida para ubicarla en el reporte.',
          );
        }
        if (date == null) {
          throw const ReportsValidationException(
            'Una venta antigua no tiene fecha para ubicarla en el reporte.',
          );
        }
        if (!period.contains(date)) continue;
        final method = (archived['paymentMethod'] as String? ?? '')
            .trim()
            .toLowerCase();
        final group = switch (method) {
          'efectivo' || 'caja' || 'cash' => 0,
          'nequi' || 'transferencia' || 'transfer' => 1,
          'deudas' || 'deuda' || 'crédito' || 'credito' => 2,
          _ => 3,
        };
        // Join only the immutable archived product, never today's catalog.
        final productJson = row['product_json'] as String?;
        final quantity = archived['quantity'];
        int? price;
        if (productJson != null && quantity is int && quantity >= 0) {
          final product = jsonDecode(productJson) as Map<String, dynamic>;
          try {
            price = legacyTreasuryAmountToMinor(
              '${product['price']}',
              moneyScale: profile.single['money_scale'] as int,
            );
          } on LegacyTreasuryFormatException {
            // Missing, invalid or unrepresentable prices remain unknown.
          }
        }
        if (price == null || price < 0) {
          unpriced[group]++;
        } else {
          estimated[group] += BigInt.from(price) * BigInt.from(quantity as int);
          estimatedSales++;
        }
        final archivedProduct = productJson == null
            ? null
            : jsonDecode(productJson) as Map<String, dynamic>;
        items.add(
          ReportItem(
            id: 'legacy-sale:${row['source_id']}',
            productName:
                archivedProduct?['name'] as String? ??
                'Producto eliminado (${archived['productId']})',
            occurredAtUtc: date,
            quantity: quantity is int && quantity >= 0 ? quantity : null,
            amountMinor: price == null || price < 0
                ? null
                : reportMinor(
                    BigInt.from(price) * BigInt.from(quantity as int),
                  ),
            paymentMethod: switch (group) {
              0 => 'Efectivo',
              1 => 'Transferencia',
              2 => 'Deudas',
              _ => 'Otro',
            },
            isEstimated: price != null && price >= 0,
          ),
        );
      }
    }
    final saleTotals = ReportSalesTotals(
      cardMinor: nativeSaleTotals.cardMinor,
      cashMinor: nativeSaleTotals.cashMinor,
      transferMinor: nativeSaleTotals.transferMinor,
      creditMinor: nativeSaleTotals.creditMinor,
      otherMinor: nativeSaleTotals.otherMinor,
      estimatedCashMinor: reportMinor(estimated[0]),
      estimatedTransferMinor: reportMinor(estimated[1]),
      estimatedCreditMinor: reportMinor(estimated[2]),
      estimatedOtherMinor: reportMinor(estimated[3]),
      estimatedSales: estimatedSales,
      unpricedCashSales: unpriced[0],
      unpricedTransferSales: unpriced[1],
      unpricedCreditSales: unpriced[2],
      unpricedOtherSales: unpriced[3],
    );
    var historyUsed = false;
    Future<int?> historical(String role, DateTime before) async {
      if (converted.isEmpty) return null;
      final rows = await txn.query(
        'legacy_balance_history',
        columns: ['amount_minor'],
        where: 'role=? AND occurred_at_utc < ?',
        whereArgs: [role, legacyUtcKey(before)],
        orderBy: 'occurred_at_utc DESC, source_id DESC',
        limit: 1,
      );
      if (rows.isEmpty) return null;
      historyUsed = true;
      return rows.single['amount_minor'] as int;
    }

    final resolvedAccounts = <ReportAccount>[];
    for (final account in accounts) {
      final role = roles[account['id']] ?? ReportAccountRole.other;
      final legacyRole = switch (role) {
        ReportAccountRole.cash => 'cash',
        ReportAccountRole.transfer => 'nequi',
        ReportAccountRole.reserve => 'reserve',
        _ => '',
      };
      resolvedAccounts.add(
        ReportAccount(
          id: account['id'] as String,
          name: accountNames[account['id']]!,
          role: role,
          openingMinor: nativeOpeningKnown
              ? reportMinor(opening[account['id']] ?? BigInt.zero)
              : await historical(legacyRole, period.startUtc),
          closingMinor: nativeClosingKnown
              ? reportMinor(closing[account['id']] ?? BigInt.zero)
              : await historical(legacyRole, period.endExclusiveUtc),
        ),
      );
    }
    if (converted.isNotEmpty) {
      final visible = resolvedAccounts
          .where(
            (a) =>
                a.role == ReportAccountRole.cash ||
                a.role == ReportAccountRole.transfer,
          )
          .toList();
      openingKnown =
          visible.length == 2 && visible.every((a) => a.openingMinor != null);
      closingKnown =
          visible.length == 2 && visible.every((a) => a.closingMinor != null);
    }
    final resolvedDebtOpening = nativeOpeningKnown
        ? reportMinor(debtOpening)
        : await historical('receivables', period.startUtc);
    final resolvedDebtClosing = nativeClosingKnown
        ? reportMinor(debtClosing)
        : await historical('receivables', period.endExclusiveUtc);
    // Reconstruct ownership and settlements at the same final cutoff as the
    // ledger total. Never use the current balance view for a historical report.
    final receivables = await txn.rawQuery('''
SELECT receivable.id,receivable.initial_minor,document.occurred_at_utc,
link.debtor_id,person.name,
CASE WHEN link.source='historical' THEN json_extract(request.canonical_payload,'\$.input.occurredAtUtc')
ELSE document.occurred_at_utc END assigned_effective_utc
FROM all_customer_receivables receivable
JOIN business_documents document ON document.id=receivable.origin_document_id AND document.status='posted'
JOIN journal_entries entry ON entry.document_id=document.id AND entry.status='posted'
LEFT JOIN debtor_receivables link ON link.receivable_id=receivable.id
LEFT JOIN debtor_requests request ON request.command_id=link.command_id
LEFT JOIN debtors person ON person.id=link.debtor_id''');
    final settlements = await txn.rawQuery(
      '''
SELECT settlement.receivable_id,settlement.amount_minor,document.occurred_at_utc
FROM all_receivable_settlements settlement
JOIN business_documents document ON document.id=settlement.collection_id AND document.status='posted'
JOIN journal_entries entry ON entry.document_id=document.id AND entry.status='posted' ''',
    );
    final paid = <String, BigInt>{};
    for (final row in settlements) {
      if (!_date(row['occurred_at_utc']).isBefore(period.endExclusiveUtc)) {
        continue;
      }
      final id = row['receivable_id'] as String;
      paid[id] =
          (paid[id] ?? BigInt.zero) + BigInt.from(row['amount_minor'] as int);
    }
    final balances = <String, BigInt>{}, names = <String, String>{};
    for (final row in receivables) {
      if (!_date(row['occurred_at_utc']).isBefore(period.endExclusiveUtc) ||
          row['debtor_id'] == null ||
          !_date(
            row['assigned_effective_utc'],
          ).isBefore(period.endExclusiveUtc)) {
        continue;
      }
      final remaining =
          BigInt.from(row['initial_minor'] as int) -
          (paid[row['id']] ?? BigInt.zero);
      final id = row['debtor_id'] as String;
      balances[id] = (balances[id] ?? BigInt.zero) + remaining;
      names[id] = row['name'] as String;
    }
    final debtorBalances = [
      for (final entry in balances.entries)
        if (entry.value != BigInt.zero)
          ReportDebtorBalance(
            id: entry.key,
            name: names[entry.key]!,
            amountMinor: reportMinor(entry.value),
          ),
    ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    if (resolvedDebtClosing != null) {
      final unassigned =
          BigInt.from(resolvedDebtClosing) -
          balances.values.fold(BigInt.zero, (a, b) => a + b);
      if (unassigned != BigInt.zero) {
        debtorBalances.add(
          ReportDebtorBalance(
            id: 'unassigned',
            name: 'Sin asignar',
            amountMinor: reportMinor(unassigned),
          ),
        );
      }
    }
    if (!openingKnown) {
      warnings.add(
        'No hay información suficiente para todos los saldos iniciales.',
      );
    }
    if (!closingKnown) {
      warnings.add(
        'No hay información suficiente para todos los saldos finales.',
      );
    }
    if (historyUsed) {
      warnings.add(
        'Los saldos anteriores a la apertura usan el historial convertido, en hora de Bogotá.',
      );
    }
    transfers.sort((a, b) {
      final date = a.occurredAtUtc.compareTo(b.occurredAtUtc);
      return date == 0 ? a.documentId.compareTo(b.documentId) : date;
    });
    final result = ReportsSnapshot(
      period: period,
      accounts: resolvedAccounts,
      movements: movements,
      sales: sales,
      items: [...sales.map(ReportItem.fromSale), ...items],
      transfers: transfers,
      unpricedTransferRecords: unpricedTransferRecords,
      expenses: expenses,
      debtChanges: debtChanges,
      events: eventResults,
      debtOpeningMinor: resolvedDebtOpening,
      debtClosingMinor: resolvedDebtClosing,
      debtorBalances: debtorBalances,
      coverageStartUtc: coverage,
      openingBalancesKnown: openingKnown,
      closingBalancesKnown: closingKnown,
      usesHistoricalBalances: historyUsed,
      saleTotals: saleTotals,
      outflowTotals: ReportOutflowTotals(
        feeMinor: reportSum(transfers.map((t) => t.feeMinor)),
        cashMinor: reportMinor(
          BigInt.from(nativeOutflows.cashMinor) + historicalOutflows[0],
        ),
        transferMinor: reportMinor(
          BigInt.from(nativeOutflows.transferMinor) + historicalOutflows[1],
        ),
        unpricedCashRecords: unpricedOutflows[0],
        unpricedTransferRecords: unpricedOutflows[1],
        includesPurchaseCorrections: nativeOutflows.includesPurchaseCorrections,
      ),
      warnings: warnings,
    );
    result.validate();
    for (final balance in builders) {
      await balance.finish(
        result,
        coverage ?? _date(profile.single['created_at_utc']),
        historical,
      );
    }
    if (builders.isNotEmpty) await loadMonthlyStock(txn, builders);
    return result;
  });

  static DateTime _date(Object? value) =>
      DateTime.parse(value as String).toUtc();
}

class _CashMovement {
  _CashMovement(this.row);
  final Map<String, Object?> row;
  BigInt amount = BigInt.zero;
}

class _Expense {
  _Expense(this.row);
  final Map<String, Object?> row;
  BigInt amount = BigInt.zero;
}

class _Tender {
  BigInt cash = BigInt.zero,
      card = BigInt.zero,
      transfer = BigInt.zero,
      credit = BigInt.zero,
      other = BigInt.zero;
}
