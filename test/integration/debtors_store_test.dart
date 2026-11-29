import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:valinor_sanctum_2/core/infrastructure/database/app_database.dart';
import 'package:valinor_sanctum_2/features/debtors/data/sqlite_debtors_store.dart';
import 'package:valinor_sanctum_2/features/debtors/domain/debtors_store.dart';
import 'package:valinor_sanctum_2/features/treasury/data/sqlite_treasury_store.dart';
import 'package:valinor_sanctum_2/features/treasury/data/sqlite_treasury_opening_store.dart';
import 'package:valinor_sanctum_2/features/treasury/domain/treasury_opening.dart';
import 'package:valinor_sanctum_2/features/workspace/data/sqlite_workspace_store.dart';
import 'package:valinor_sanctum_2/features/workspace/domain/business_profile.dart';
import 'package:valinor_sanctum_2/features/inventory/data/sqlite_inventory_store.dart';
import 'package:valinor_sanctum_2/features/inventory/domain/inventory_store.dart';
import 'package:valinor_sanctum_2/features/quick_sales/data/sqlite_quick_sales_store.dart';
import 'package:valinor_sanctum_2/features/quick_sales/domain/quick_sales_store.dart';
import 'package:valinor_sanctum_2/features/quick_sales/domain/account_payment_split.dart';
import 'package:valinor_sanctum_2/features/collections/data/sqlite_collections_store.dart';
import 'package:valinor_sanctum_2/features/collections/domain/collections_store.dart';
import 'package:valinor_sanctum_2/features/reports/data/sqlite_reports_store.dart';
import 'package:valinor_sanctum_2/features/reports/domain/reports_store.dart';
import 'package:valinor_sanctum_2/core/domain/money.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase app;
  late SqliteDebtorsStore store;
  late SqliteQuickSalesStore quick;
  final at = DateTime.utc(2026, 10, 21, 18);
  setUp(() async {
    app = await AppDatabase.open(path: inMemoryDatabasePath);
    await SqliteWorkspaceStore(app).createProfile(
      BusinessProfile(
        profileId: 'debtors-test',
        businessName: 'Tienda sintética',
        currencyCode: 'COP',
        moneyScale: 2,
        timezone: 'America/Bogota',
        createdAtUtc: at,
      ),
    );
    await SqliteTreasuryStore(app).ensureDefaults();
    await SqliteTreasuryOpeningStore(app, synthetic: true).importOpening(
      TreasuryOpeningCommand(
        commandId: 'money',
        sourceSha256: List.filled(64, 'a').join(),
        snapshotSha256: List.filled(64, 'b').join(),
        occurredAtUtc: at.subtract(const Duration(hours: 4)),
        cashMinor: 100000,
        nequiMinor: 50000,
        reserveMinor: -2000,
        receivablesMinor: 30000,
        sourceMetadata: const {'sourceName': 'synthetic'},
      ),
    );
    store = SqliteDebtorsStore(app, synthetic: true);
    quick = SqliteQuickSalesStore(app, synthetic: true);
  });
  tearDown(() => app.close());
  Future<String> run(DebtorCommand c) async {
    await store.prepare(c);
    return store.confirm(c.commandId);
  }

  Future<String> person(
    String name, {
    int amount = 0,
    PreviousDebtSource? source,
  }) => run(
    DebtorCommand(
      commandId: 'create-$name',
      kind: 'create',
      name: name,
      amountMinor: amount,
      previousSource: source,
      occurredAtUtc: at,
    ),
  );
  Future<void> pay(
    String id,
    int amount, {
    String command = 'pay',
    String option = 'quick-default:EFECTIVO',
  }) async {
    await run(
      DebtorCommand(
        commandId: command,
        kind: 'payment',
        debtorId: id,
        amountMinor: amount,
        paymentOptionId: option,
        occurredAtUtc: at.add(const Duration(hours: 1)),
      ),
    );
  }

  Future<Map<String, String>> snapshot() async {
    final tables = await app.database.rawQuery(
      "SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%' ORDER BY name",
    );
    return {
      for (final t in tables)
        t['name'] as String: jsonEncode(
          await app.database.query(t['name'] as String),
        ),
    };
  }

  Future<void> stock() async {
    final inventory = SqliteInventoryStore(app, synthetic: true);
    await inventory.saveSupplier(
      const InventorySupplier(id: 'supplier', name: 'Proveedor sintético'),
    );
    await inventory.saveProduct(
      const CatalogProduct(
        id: 'product',
        name: 'Producto sintético',
        listPriceMinor: 10000,
      ),
    );
    await inventory.receivePurchase(
      ReceiptCommand(
        commandId: 'stock',
        supplierId: 'supplier',
        occurredAtUtc: at.subtract(const Duration(hours: 3)),
        dueDate: '2026-10-21',
        lines: const [
          ReceiptLineInput(
            productId: 'product',
            quantity: 10,
            totalCostMinor: 1000,
          ),
        ],
      ),
    );
  }

  Future<void> sale(
    String id,
    String? debtor, {
    int qty = 1,
    bool mixed = false,
  }) async {
    final account = await quick.saveAccount(
      SaveQuickSaleAccount(
        id: id,
        label: 'Cuenta $id',
        expectedRevision: 0,
        debtorId: debtor,
        lines: [
          QuickSaleLine(
            id: '$id-debt',
            productId: 'product',
            quantityText: '$qty',
            unitPriceMinor: 10000,
            paymentOptionId: QuickPaymentOption.creditId,
          ),
          if (mixed)
            QuickSaleLine(
              id: '$id-cash',
              productId: 'product',
              quantityText: '1',
              unitPriceMinor: 10000,
              paymentOptionId: 'quick-default:EFECTIVO',
            ),
        ],
      ),
    );
    await quick.prepareSale(
      commandId: 'sale-$id',
      accountId: id,
      expectedRevision: account.revision,
      occurredAtUtc: at.add(Duration(minutes: id == 'b' ? 21 : 20)),
    );
    await quick.confirmPrepared('sale-$id');
  }

  DebtorCommand loan(
    String id,
    String debtor,
    int amount, {
    DateTime? time,
    String funding = 'investment',
  }) => DebtorCommand(
    commandId: id,
    kind: 'loan',
    debtorId: debtor,
    amountMinor: amount,
    paymentOptionId: funding,
    occurredAtUtc: time ?? at,
  );

  test(
    'history reconstructs personal debt before each charge, including repayments and settled charges',
    () async {
      final id = await person(
        'Ana',
        amount: 10000,
        source: PreviousDebtSource.additional,
      );
      await person('Bea', amount: 8000, source: PreviousDebtSource.additional);
      await run(
        loan('first-loan', id, 5000, time: at.add(const Duration(minutes: 10))),
      );
      await pay(id, 4000);
      await run(
        loan('second-loan', id, 7000, time: at.add(const Duration(hours: 2))),
      );
      var history = (await store.load()).charges
          .where((c) => c.debtorId == id)
          .toList();
      expect(history.map((c) => c.balanceBeforeMinor), [0, 10000, 11000]);
      final oldBefore = {
        for (final c in history) c.receivableId: c.balanceBeforeMinor,
      };
      await run(
        DebtorCommand(
          commandId: 'later-payment',
          kind: 'payment',
          debtorId: id,
          amountMinor: 3000,
          paymentOptionId: 'quick-default:NEQUI',
          occurredAtUtc: at.add(const Duration(hours: 3)),
        ),
      );
      await run(
        loan('third-loan', id, 1000, time: at.add(const Duration(hours: 4))),
      );
      final data = await store.load();
      history = data.charges.where((c) => c.debtorId == id).toList();
      expect(history.map((c) => c.balanceBeforeMinor), [
        0,
        10000,
        11000,
        15000,
      ]);
      expect(history.first.remainingMinor, 3000);
      expect(history.first.isOpening, isTrue);
      expect(history.first.products, isEmpty);
      expect(history.first.saleTotalMinor, isNull);
      expect(history[1].isLoan, isTrue);
      expect(history[1].products, isEmpty);
      expect(history[1].saleTotalMinor, isNull);
      for (final c in history.take(3)) {
        expect(c.balanceBeforeMinor, oldBefore[c.receivableId]);
      }
      expect(data.debtors.singleWhere((p) => p.id == id).balanceMinor, 16000);
      final before = await snapshot();
      await store.load();
      expect(await snapshot(), before);
    },
  );
  test(
    'same-time charges and repayments use posting sequence rather than random identifiers',
    () async {
      final id = await person(
        'Ana',
        amount: 10000,
        source: PreviousDebtSource.additional,
      );
      final time = at.add(const Duration(hours: 1));
      await run(loan('z-first', id, 5000, time: time));
      await pay(id, 4000);
      await run(loan('a-last', id, 2000, time: time));
      final charges =
          (await store.load()).charges.where((c) => !c.isOpening).toList()
            ..sort((a, b) => a.historyOrder.compareTo(b.historyOrder));
      expect(charges.map((c) => c.originalCreditMinor), [5000, 2000]);
      expect(charges.map((c) => c.balanceBeforeMinor), [10000, 11000]);
    },
  );
  test(
    'divided sales show only their credit portion and never subtract automatic checkout twice',
    () async {
      await stock();
      final id = await person(
        'Ana',
        amount: 3000,
        source: PreviousDebtSource.additional,
      );
      final draft = QuickSaleAccount(
        id: 'split',
        label: 'Ana',
        customerName: 'Ana',
        debtorId: id,
        revision: 0,
        status: 'open',
        updatedAtUtc: at,
        lines: const [
          QuickSaleLine(
            id: 'split-line',
            productId: 'product',
            unitPriceMinor: 10000,
          ),
        ],
      );
      final lines = allocateAccountPayments(draft, const [
        QuickLinePaymentPart('quick-default:EFECTIVO', 6000),
        QuickLinePaymentPart(QuickPaymentOption.creditId, 4000),
      ]);
      final account = await quick.saveAccount(
        SaveQuickSaleAccount(
          id: 'split',
          label: 'Ana',
          customerName: 'Ana',
          debtorId: id,
          expectedRevision: 0,
          lines: lines,
          paymentMode: 'split',
          paymentSplitBasis: quickConsumptionKey(lines),
        ),
      );
      await quick.prepareSale(
        commandId: 'split-sale',
        accountId: account.id,
        expectedRevision: account.revision,
        occurredAtUtc: at.add(const Duration(minutes: 10)),
      );
      await quick.confirmPrepared('split-sale');
      await run(
        loan(
          'after-split',
          id,
          2000,
          time: at.add(const Duration(minutes: 20)),
        ),
      );
      final history = (await store.load()).charges;
      final saleCharge = history.singleWhere((c) => c.label == 'Ana');
      expect(saleCharge.originalCreditMinor, 4000);
      expect(saleCharge.saleTotalMinor, 10000);
      expect(saleCharge.products.single.name, 'Producto sintético');
      expect(saleCharge.products.single.quantity, 1);
      expect(saleCharge.products.single.totalMinor, 10000);
      expect(saleCharge.balanceBeforeMinor, 3000);
      expect(history.last.balanceBeforeMinor, 7000);
      expect((await store.load()).debtors.single.balanceMinor, 9000);
    },
  );
  test(
    'sale details use immutable names/prices, preserve quantities across split payments and remain after repayments',
    () async {
      await stock();
      final id = await person('Comprador');
      final inventory = SqliteInventoryStore(app, synthetic: true);
      await inventory.saveProduct(
        const CatalogProduct(id: 'pass', name: 'Pasadía', listPriceMinor: 5000),
      );
      final draft = QuickSaleAccount(
        id: 'detail',
        label: 'Compra original',
        customerName: 'Comprador',
        debtorId: id,
        revision: 0,
        status: 'open',
        updatedAtUtc: at,
        lines: const [
          QuickSaleLine(
            id: 'detail-product',
            productId: 'product',
            quantityText: '2',
            unitPriceMinor: 10000,
          ),
          QuickSaleLine(
            id: 'detail-pass',
            productId: 'pass',
            unitPriceMinor: 5000,
          ),
        ],
      );
      final lines = allocateAccountPayments(draft, const [
        QuickLinePaymentPart('quick-default:EFECTIVO', 10000),
        QuickLinePaymentPart(QuickPaymentOption.creditId, 15000),
      ]);
      final account = await quick.saveAccount(
        SaveQuickSaleAccount(
          id: draft.id,
          label: draft.label,
          customerName: draft.customerName,
          debtorId: id,
          expectedRevision: 0,
          lines: lines,
          paymentMode: 'split',
          paymentSplitBasis: quickConsumptionKey(lines),
        ),
      );
      await quick.prepareSale(
        commandId: 'detail-sale',
        accountId: account.id,
        expectedRevision: account.revision,
        occurredAtUtc: at.add(const Duration(minutes: 10)),
      );
      await quick.confirmPrepared('detail-sale');
      await inventory.saveProduct(
        const CatalogProduct(
          id: 'product',
          name: 'Nuevo nombre',
          listPriceMinor: 90000,
          isActive: false,
        ),
      );
      await pay(id, 5000);
      final before = await snapshot();
      final data = await store.load();
      expect(
        await snapshot(),
        before,
        reason: 'Reading sale details must not change any stored row',
      );
      final charge = data.charges.singleWhere((c) => c.debtorId == id);
      expect(
        {
          for (final p in charge.products)
            p.name: (p.quantity, p.unitPriceMinor, p.totalMinor),
        },
        {'Producto sintético': (2, 10000, 20000), 'Pasadía': (1, 5000, 5000)},
      );
      expect(charge.saleTotalMinor, 25000);
      expect(charge.originalCreditMinor, 15000);
      expect(charge.remainingMinor, 10000);
      expect(charge.isLoan, isFalse);
      expect(() => charge.products.clear(), throwsUnsupportedError);
      await person('Otra');
      expect(
        (await store.load()).charges.where((c) => c.debtorId != id),
        isEmpty,
      );
    },
  );
  test(
    'old per-line mixed payments show full purchase once rather than counting tender quantities twice',
    () async {
      await stock();
      final id = await person('Mixta');
      await sale('a', id, mixed: true);
      final charge = (await store.load()).charges.singleWhere(
        (c) => c.debtorId == id,
      );
      expect(charge.saleTotalMinor, 20000);
      expect(charge.originalCreditMinor, 10000);
      expect(charge.products, hasLength(1));
      expect(charge.products.single.quantity, 2);
      expect(charge.products.single.totalMinor, 20000);
    },
  );
  test(
    'repeated owner loans increase only debt and investment; ordinary mixed repayments never count as sales',
    () async {
      final id = await person(
        'Ana',
        amount: 5000,
        source: PreviousDebtSource.includedInLegacy,
      );
      final before = await SqliteTreasuryStore(app).load();
      final command = loan('loan-1', id, 10000);
      await run(command);
      final saved = await snapshot();
      await store.prepare(command);
      expect(await store.confirm('loan-1'), id);
      expect(await snapshot(), saved);
      await run(
        loan('loan-2', id, 5000, time: at.add(const Duration(minutes: 10))),
      );
      var data = await store.load();
      expect(data.debtors.single.balanceMinor, 20000);
      expect(data.debtors.single.hasOpening, isTrue);
      expect(
        data.charges.where((c) => c.label == 'Préstamo desde inversión').length,
        2,
      );
      var treasury = await SqliteTreasuryStore(app).load();
      expect(treasury.investmentMinor, before.investmentMinor + 15000);
      expect(treasury.cashMinor, before.cashMinor);
      expect(treasury.nequiMinor, before.nequiMinor);
      expect(
        treasury.movements
            .where((m) => m.concept.startsWith('Préstamo desde inversión'))
            .length,
        2,
      );
      expect(await app.database.query('sales'), isEmpty);
      expect(await app.database.query('inventory_movements'), isEmpty);
      await pay(id, 12000, command: 'cash-pay');
      await pay(
        id,
        3000,
        command: 'transfer-pay',
        option: 'quick-default:NEQUI',
      );
      data = await store.load();
      expect(data.debtors.single.balanceMinor, 5000);
      treasury = await SqliteTreasuryStore(app).load();
      expect(treasury.cashMinor, before.cashMinor + 12000);
      expect(treasury.nequiMinor, before.nequiMinor + 3000);
      expect(treasury.investmentMinor, before.investmentMinor + 15000);
      final report = await SqliteReportsStore(app).load(
        ReportPeriod(
          start: DateTime.utc(2026, 10, 21),
          end: DateTime.utc(2026, 10, 21),
        ),
      );
      expect(report.salesMinor, 0);
      expect(report.outflowTotals.totalMinor, 0);
      expect(report.operatingExpensesMinor, 0);
      expect(report.debtorPaymentsFor(ReportAccountRole.cash), 12000);
      expect(report.debtorPaymentsFor(ReportAccountRole.transfer), 3000);
      expect(
        report.debtorBalances.singleWhere((d) => d.id == id).amountMinor,
        5000,
      );
      expect(
        report.debtChanges
            .where((c) => c.concept.startsWith('Préstamo desde inversión'))
            .fold(0, (int s, c) => s + c.amountMinor),
        15000,
      );
      expect(await app.database.rawQuery('PRAGMA foreign_key_check'), isEmpty);
    },
  );

  test(
    'loan rollback keeps prepared request retryable and immutable after commit',
    () async {
      final id = await person('Ana');
      await store.prepare(loan('atomic-loan', id, 10000));
      final before = await snapshot();
      await app.database.execute(
        "CREATE TRIGGER synthetic_fail_loan BEFORE INSERT ON journal_lines WHEN NEW.account_id='investment:owner-payable' BEGIN SELECT RAISE(ABORT,'synthetic failure'); END",
      );
      await expectLater(store.confirm('atomic-loan'), throwsA(anything));
      expect(await snapshot(), before);
      await app.database.execute('DROP TRIGGER synthetic_fail_loan');
      await store.confirm('atomic-loan');
      final saved = await snapshot();
      await expectLater(
        app.database.update('debtor_loans', {'amount_minor': 1}),
        throwsA(anything),
      );
      await expectLater(app.database.delete('debtor_loans'), throwsA(anything));
      await expectLater(
        app.database.update('debtor_receivables', {'debtor_id': 'unknown'}),
        throwsA(anything),
      );
      expect(await snapshot(), saved);
      expect((await store.load()).debtors.single.hasOpening, isFalse);
    },
  );

  test(
    'loans reject invalid amounts, funding, blocked people, changed identity and monetary overflow',
    () async {
      final id = await person('Ana');
      for (final c in [
        loan('zero', id, 0),
        loan('negative', id, -1),
        loan('cash-loan', id, 10, funding: 'quick-default:EFECTIVO'),
        loan('missing-person', 'unknown', 10),
        loan('overflow', id, Money.maxMinorUnits.toInt()),
      ]) {
        await expectLater(
          store.prepare(c),
          throwsA(isA<DebtorsValidationException>()),
        );
      }
      await store.prepare(loan('blocked', id, 10000));
      await store.setActive(id, false);
      await expectLater(
        store.confirm('blocked'),
        throwsA(isA<DebtorsValidationException>()),
      );
      await expectLater(
        store.prepare(loan('blocked-new', id, 100)),
        throwsA(isA<DebtorsValidationException>()),
      );
      await store.setActive(id, true);
      await store.confirm('blocked');
      await expectLater(
        store.prepare(loan('blocked', id, 20000)),
        throwsA(isA<DebtorsValidationException>()),
      );
      await expectLater(
        store.prepare(
          loan(
            'earlier',
            id,
            100,
            time: at.subtract(const Duration(minutes: 1)),
          ),
        ),
        throwsA(isA<DebtorsValidationException>()),
      );
      expect((await store.load()).debtors.single.balanceMinor, 10000);
    },
  );

  test(
    'SQL loan proof rejects wrong journal funding and reservations survive migration',
    () async {
      final id = await person('Ana');
      await store.prepare(loan('forged-loan', id, 10000));
      final before = await snapshot();
      await app.database.execute(
        "CREATE TRIGGER synthetic_wrong_loan AFTER INSERT ON journal_lines WHEN NEW.account_id='investment:owner-payable' BEGIN UPDATE journal_lines SET credit_minor=credit_minor-1 WHERE id=NEW.id; END",
      );
      await expectLater(store.confirm('forged-loan'), throwsA(anything));
      expect(await snapshot(), before);
      await app.database.execute('DROP TRIGGER synthetic_wrong_loan');
      await store.confirm('forged-loan');
      final triggerNames = (await app.database.rawQuery(
        "SELECT name FROM sqlite_master WHERE type='trigger' AND tbl_name='debtor_requests'",
      )).map((r) => r['name']);
      expect(
        triggerNames,
        containsAll([
          'debtor_requests_respect_adjustment',
          'debtor_requests_respect_investment_refund',
          'debtor_requests_update',
        ]),
      );
      final posted = await app.database.query('debtor_loans');
      final journal = (await app.database.query(
        'journal_entries',
        where: 'document_id=?',
        whereArgs: [posted.single['document_id']],
      )).single;
      await expectLater(
        app.database.insert('journal_lines', {
          'id': 'extra-loan-line',
          'entry_id': journal['id'],
          'sequence': 9,
          'account_id': 'investment:owner-payable',
          'debit_minor': 1,
          'credit_minor': 0,
        }),
        throwsA(anything),
      );
    },
  );

  test(
    'registered person starts at zero without money or debt facts',
    () async {
      final before = (await SqliteTreasuryStore(app).load());
      final id = await person('Ana');
      final data = await store.load();
      expect(data.debtors.single.id, id);
      expect(data.debtors.single.balanceMinor, 0);
      expect(await app.database.query('debtor_openings'), isEmpty);
      expect(
        (await SqliteTreasuryStore(app).load()).receivablesMinor,
        before.receivablesMinor,
      );
      final after = await snapshot();
      expect(await store.confirm('create-Ana'), id);
      expect(await snapshot(), after);
    },
  );
  test(
    'legacy debt assignment preserves total and additional debt increases only declared receivables',
    () async {
      final id = await person(
        'Ana',
        amount: 20000,
        source: PreviousDebtSource.includedInLegacy,
      );
      var data = await store.load();
      expect(data.unassignedLegacyMinor, 10000);
      expect(data.debtors.single.balanceMinor, 20000);
      expect((await SqliteTreasuryStore(app).load()).receivablesMinor, 30000);
      await person('Luis', amount: 5000, source: PreviousDebtSource.additional);
      expect((await SqliteTreasuryStore(app).load()).receivablesMinor, 35000);
      expect(await app.database.query('sales'), isEmpty);
      await pay(id, 8000);
      data = await store.load();
      expect(data.debtors.singleWhere((p) => p.id == id).balanceMinor, 12000);
      expect(data.unassignedLegacyMinor, 10000);
      final treasury = await SqliteTreasuryStore(app).load();
      expect(treasury.receivablesMinor, 27000);
      expect(
        treasury.accounts.singleWhere((a) => a.name == 'Caja').balanceMinor,
        108000,
      );
    },
  );
  test(
    'overpayment, duplicate names and excess legacy assignment have no partial effects',
    () async {
      final id = await person(
        'Ana',
        amount: 1000,
        source: PreviousDebtSource.additional,
      );
      for (final c in [
        DebtorCommand(
          commandId: 'over',
          kind: 'payment',
          debtorId: id,
          amountMinor: 1001,
          paymentOptionId: 'quick-default:NEQUI',
          occurredAtUtc: at,
        ),
        DebtorCommand(
          commandId: 'duplicate',
          kind: 'create',
          name: ' ANA ',
          occurredAtUtc: at,
        ),
        DebtorCommand(
          commandId: 'excess',
          kind: 'create',
          name: 'Otro',
          amountMinor: 30001,
          previousSource: PreviousDebtSource.includedInLegacy,
          occurredAtUtc: at,
        ),
      ]) {
        final before = await snapshot();
        await expectLater(
          store.prepare(c),
          throwsA(isA<DebtorsValidationException>()),
        );
        expect(await snapshot(), before);
      }
    },
  );
  test(
    'one registered person receives mixed-sale debt and one abono spans oldest balances',
    () async {
      await stock();
      final id = await person(
        'Ana',
        amount: 5000,
        source: PreviousDebtSource.additional,
      );
      await sale('a', id, mixed: true);
      await sale('b', id, qty: 2);
      expect((await store.load()).debtors.single.balanceMinor, 35000);
      expect((await app.database.query('debtor_receivables')).length, 3);
      expect((await quick.load()).accounts, isEmpty);
      expect(
        (await app.database.query('quick_sale_requests')).every(
          (r) => jsonDecode(r['canonical_payload'] as String)['version'] == 3,
        ),
        isTrue,
      );
      final beforeStock = await app.database.query('sale_outflows');
      await pay(id, 20000, option: 'quick-default:NEQUI');
      final data = await store.load();
      expect(data.debtors.single.balanceMinor, 15000);
      expect(data.payments, hasLength(1));
      expect(data.payments.single.displayPaymentLabel, 'Transferencia');
      expect(
        (await app.database.query('debtor_payment_allocations')).length,
        3,
      );
      expect(await app.database.query('sale_outflows'), beforeStock);
      final after = await snapshot();
      await store.confirm('pay');
      expect(await snapshot(), after);
      expect(
        (await SqliteTreasuryStore(
          app,
        ).load()).accounts.singleWhere((a) => a.name == 'Nequi').balanceMinor,
        70000,
      );
    },
  );
  test(
    'free text cannot replace selection and blocked people still accept abonos',
    () async {
      await stock();
      await expectLater(
        sale('missing', null),
        throwsA(isA<QuickSalesValidationException>()),
      );
      final id = await person(
        'Ana',
        amount: 1000,
        source: PreviousDebtSource.additional,
      );
      await store.setActive(id, false);
      await expectLater(
        sale('blocked', id),
        throwsA(isA<QuickSalesValidationException>()),
      );
      await pay(id, 1000);
      expect((await store.load()).debtors.single.balanceMinor, 0);
    },
  );
  test(
    'legacy collection adapter includes person abonos when checking a sale remaining balance',
    () async {
      await stock();
      final id = await person('Ana');
      await sale('a', id);
      await pay(id, 4000);
      final collections = SqliteCollectionsStore(app, synthetic: true);
      final option = (await app.database.query(
        'quick_payment_options',
        where: 'id=?',
        whereArgs: ['quick-default:EFECTIVO'],
      )).single;
      final receivable = (await app.database.query(
        'customer_receivables',
      )).single;
      await collections.prepareCollection(
        CollectionCommand(
          commandId: 'old-collection',
          receivableId: receivable['id'] as String,
          occurredAtUtc: at.add(const Duration(hours: 2)),
          parts: [
            CollectionPartInput(
              cashAccountId: option['cash_account_id'] as String,
              paymentMethodId: option['payment_method_id'] as String,
              amountMinor: 6000,
            ),
          ],
        ),
      );
      await collections.confirmPrepared('old-collection');
      expect((await store.load()).debtors.single.balanceMinor, 0);
      await run(
        loan(
          'after-legacy-payment',
          id,
          2000,
          time: at.add(const Duration(hours: 3)),
        ),
      );
      final charges = (await store.load()).charges;
      expect(charges.last.balanceBeforeMinor, 0);
      expect(charges.first.balanceBeforeMinor, 0);
      expect((await app.database.query('sales')).length, 1);
    },
  );
  test(
    'opening after registration is unique and preserves imported total',
    () async {
      final id = await person('Ana');
      await run(
        DebtorCommand(
          commandId: 'opening',
          kind: 'opening',
          debtorId: id,
          amountMinor: 12000,
          previousSource: PreviousDebtSource.includedInLegacy,
          occurredAtUtc: at,
        ),
      );
      expect((await store.load()).debtors.single.balanceMinor, 12000);
      expect((await store.load()).unassignedLegacyMinor, 18000);
      expect((await SqliteTreasuryStore(app).load()).receivablesMinor, 30000);
      final before = await snapshot();
      await expectLater(
        store.prepare(
          DebtorCommand(
            commandId: 'repeat-opening',
            kind: 'opening',
            debtorId: id,
            amountMinor: 1,
            previousSource: PreviousDebtSource.additional,
            occurredAtUtc: at,
          ),
        ),
        throwsA(isA<DebtorsValidationException>()),
      );
      expect(await snapshot(), before);
    },
  );
  test(
    'concurrent prepared abonos cannot overpay changed allocations',
    () async {
      final id = await person(
        'Ana',
        amount: 1000,
        source: PreviousDebtSource.additional,
      );
      for (final command in ['first', 'second']) {
        await store.prepare(
          DebtorCommand(
            commandId: command,
            kind: 'payment',
            debtorId: id,
            amountMinor: 800,
            paymentOptionId: 'quick-default:EFECTIVO',
            occurredAtUtc: at.add(const Duration(hours: 1)),
          ),
        );
      }
      await store.confirm('first');
      final before = await snapshot();
      await expectLater(
        store.confirm('second'),
        throwsA(isA<DebtorsValidationException>()),
      );
      expect(await snapshot(), before);
      expect((await store.load()).debtors.single.balanceMinor, 200);
      await store.discard('second');
      expect((await store.load()).pending, isEmpty);
    },
  );
  test(
    'journal failure rolls back whole payment and permits exact retry',
    () async {
      final id = await person(
        'Ana',
        amount: 1000,
        source: PreviousDebtSource.additional,
      );
      await store.prepare(
        DebtorCommand(
          commandId: 'abono',
          kind: 'payment',
          debtorId: id,
          amountMinor: 400,
          paymentOptionId: 'quick-default:NEQUI',
          occurredAtUtc: at.add(const Duration(hours: 1)),
        ),
      );
      await app.database.execute(
        "CREATE TRIGGER synthetic_failure BEFORE INSERT ON journal_lines BEGIN SELECT RAISE(ABORT,'synthetic'); END",
      );
      final before = await snapshot();
      await expectLater(
        store.confirm('abono'),
        throwsA(isA<DatabaseException>()),
      );
      expect(await snapshot(), before);
      await app.database.execute('DROP TRIGGER synthetic_failure');
      await store.confirm('abono');
      expect((await store.load()).debtors.single.balanceMinor, 600);
      expect(await app.database.query('debtor_payments'), hasLength(1));
    },
  );
  test(
    'posted financial facts and journal resist mutations and replacements',
    () async {
      final id = await person(
        'Ana',
        amount: 1000,
        source: PreviousDebtSource.additional,
      );
      await pay(id, 400);
      for (final table in [
        'debtor_openings',
        'debtor_receivables',
        'debtor_payments',
        'debtor_payment_allocations',
      ]) {
        final row = (await app.database.query(table)).first;
        await expectLater(
          app.database.delete(table),
          throwsA(isA<DatabaseException>()),
        );
        await expectLater(
          app.database.update(table, row),
          throwsA(isA<DatabaseException>()),
        );
        await expectLater(
          app.database.insert(
            table,
            row,
            conflictAlgorithm: ConflictAlgorithm.replace,
          ),
          throwsA(isA<DatabaseException>()),
        );
      }
      final doc = (await app.database.query(
        'debtor_payments',
      )).single['document_id'];
      final entry = (await app.database.query(
        'journal_entries',
        where: 'document_id=?',
        whereArgs: [doc],
      )).single;
      await expectLater(
        app.database.delete(
          'journal_lines',
          where: 'entry_id=?',
          whereArgs: [entry['id']],
        ),
        throwsA(isA<DatabaseException>()),
      );
      expect(await app.database.rawQuery('PRAGMA foreign_key_check'), isEmpty);
      expect(
        (await app.database.rawQuery(
          'PRAGMA integrity_check',
        )).single.values.single,
        'ok',
      );
    },
  );
  test(
    'changed destination metadata invalidates prepared cash snapshot',
    () async {
      final id = await person(
        'Ana',
        amount: 1000,
        source: PreviousDebtSource.additional,
      );
      await store.prepare(
        DebtorCommand(
          commandId: 'abono',
          kind: 'payment',
          debtorId: id,
          amountMinor: 400,
          paymentOptionId: 'quick-default:NEQUI',
          occurredAtUtc: at.add(const Duration(hours: 1)),
        ),
      );
      final option = (await app.database.query(
        'quick_payment_options',
        where: "id='quick-default:NEQUI'",
      )).single;
      await app.database.update(
        'cash_accounts',
        {'name': 'Cuenta renombrada'},
        where: 'id=?',
        whereArgs: [option['cash_account_id']],
      );
      final before = await snapshot();
      await expectLater(
        store.confirm('abono'),
        throwsA(isA<DebtorsValidationException>()),
      );
      expect(await snapshot(), before);
    },
  );
}
