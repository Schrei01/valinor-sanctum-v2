import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:valinor_sanctum_2/core/infrastructure/database/app_database.dart';
import 'package:valinor_sanctum_2/features/discounts/domain/discount_store.dart';
import 'package:valinor_sanctum_2/features/debtors/data/sqlite_credit_policy.dart';
import 'package:valinor_sanctum_2/features/debtors/data/sqlite_debtors_store.dart';
import 'package:valinor_sanctum_2/features/debtors/domain/debtors_store.dart';
import 'package:valinor_sanctum_2/features/inventory/data/sqlite_inventory_store.dart';
import 'package:valinor_sanctum_2/features/inventory/domain/inventory_store.dart';
import 'package:valinor_sanctum_2/features/quick_sales/data/sqlite_quick_sales_store.dart';
import 'package:valinor_sanctum_2/features/quick_sales/domain/quick_sales_store.dart';
import 'package:valinor_sanctum_2/features/quick_sales/domain/account_payment_split.dart';
import 'package:valinor_sanctum_2/features/reports/data/sqlite_reports_store.dart';
import 'package:valinor_sanctum_2/features/reports/domain/reports_store.dart';
import 'quick_sales_store_test.dart' show fixture;
import '../support/register_debtor.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase app;
  late SqliteQuickSalesStore sales;
  late DateTime now;
  setUp(() async {
    app = await AppDatabase.open(path: inMemoryDatabasePath);
    await fixture(app, moneyScale: 0);
    sales = SqliteQuickSalesStore(app, synthetic: true);
    await sales.ensureDefaults();
    now = DateTime.now().toUtc();
    final inv = SqliteInventoryStore(app, synthetic: true);
    await inv.saveCategory(
      const InventoryCategory(id: 'eligible', name: 'Artículo'),
    );
    await inv.saveCategory(
      const InventoryCategory(id: 'excluded', name: 'Comestible'),
    );
    await inv.saveProduct(
      const CatalogProduct(
        id: 'product',
        name: 'Producto sintético',
        listPriceMinor: 10000,
        categoryId: 'eligible',
      ),
    );
    await inv.saveProduct(
      const CatalogProduct(
        id: 'other',
        name: 'Otro producto',
        listPriceMinor: 99,
        categoryId: 'excluded',
      ),
    );
    await inv.receivePurchase(
      ReceiptCommand(
        commandId: 'other-in',
        supplierId: 'supplier',
        occurredAtUtc: now.subtract(const Duration(days: 1)),
        dueDate: '2026-12-31',
        lines: const [
          ReceiptLineInput(
            productId: 'other',
            quantity: 10,
            totalCostMinor: 1000,
          ),
        ],
      ),
    );
  });
  tearDown(() => app.close());
  Future<DiscountCode> code({
    DiscountKind kind = DiscountKind.percentage,
    int value = 10,
    int? maxUses,
    DateTime? ends,
  }) async {
    final rule = DiscountCode(
      id: 'coupon',
      code: 'AHORRA',
      kind: kind,
      value: value,
      categoryIds: const ['eligible'],
      maxUses: maxUses,
      endsAtUtc: ends,
    );
    await app.database.insert('discount_codes', {
      'id': rule.id,
      'code': rule.code,
      'kind': kind.name,
      'value': value,
      'category_ids_json': jsonEncode(rule.categoryIds),
      'starts_at_utc': null,
      'ends_at_utc': ends?.toIso8601String(),
      'max_uses': maxUses,
      'is_active': 1,
      'revision': 1,
    });
    return rule;
  }

  Future<QuickSaleAccount> cart(
    String id,
    DiscountCode rule, {
    List<QuickSaleLine>? input,
    String? person,
    List<QuickLinePaymentPart>? parts,
    bool free = false,
  }) async {
    final lines =
        input ??
        [
          QuickSaleLine(
            id: '$id-line',
            productId: 'product',
            quantityText: '2',
            unitPriceMinor: 10000,
          ),
        ];
    final alloc = allocateDiscount(rule, [
      for (final l in lines)
        DiscountLine(
          id: l.id,
          categoryId: l.productId == 'other' ? 'excluded' : 'eligible',
          grossMinor:
              BigInt.from(l.unitPriceMinor!) * BigInt.parse(l.quantityText),
        ),
    ]);
    final adjusted = [
      for (final l in lines)
        QuickSaleLine(
          id: l.id,
          productId: l.productId,
          quantityText: l.quantityText,
          unitPriceMinor: l.unitPriceMinor,
          discountMinor: alloc[l.id] ?? 0,
          paymentOptionId: free || parts != null
              ? null
              : 'quick-default:EFECTIVO',
        ),
    ];
    final a = QuickSaleAccount(
      id: id,
      label: id,
      revision: 0,
      status: 'open',
      updatedAtUtc: now,
      discount: rule,
      debtorId: person,
      lines: adjusted,
      paymentMode: parts == null ? 'single' : 'split',
      accountPaymentOptionId: free || parts != null
          ? null
          : 'quick-default:EFECTIVO',
    );
    final finalLines = parts == null
        ? adjusted
        : allocateAccountPayments(a, parts);
    return sales.saveAccount(
      SaveQuickSaleAccount(
        id: id,
        label: id,
        expectedRevision: 0,
        discount: rule,
        debtorId: person,
        lines: finalLines,
        paymentMode: a.paymentMode,
        accountPaymentOptionId: a.accountPaymentOptionId,
        paymentSplitBasis: parts == null ? '' : quickConsumptionKey(finalLines),
      ),
    );
  }

  Future<PreparedQuickSale> prepare(QuickSaleAccount a) => sales.prepareSale(
    commandId: '${a.id}-sale',
    accountId: a.id,
    expectedRevision: a.revision,
    occurredAtUtc: now,
  );
  Future<int> count(String table) async =>
      (await app.database.query(table)).length;
  Future<ReportsSnapshot> report() async {
    final local = now.subtract(const Duration(hours: 5));
    return SqliteReportsStore(app).load(
      ReportPeriod.timed(
        start: local.subtract(const Duration(hours: 1)),
        end: local.add(const Duration(hours: 1)),
      ),
    );
  }

  test(
    'percentage discounts only selected categories and reports preserve quantities and cost',
    () async {
      final r = await code();
      final a = await cart(
        'cash',
        r,
        input: const [
          QuickSaleLine(
            id: 'a',
            productId: 'product',
            quantityText: '3',
            unitPriceMinor: 101,
          ),
          QuickSaleLine(id: 'b', productId: 'other', unitPriceMinor: 99),
        ],
      );
      expect(a.lines.map((l) => l.discountMinor), [30, 0]);
      final pending = await prepare(a);
      expect(pending.totalMinor, 372);
      expect(pending.creditMinor, 0);
      final result = await sales.confirmPrepared(pending.commandId);
      expect(result.totalMinor, 372);
      expect(result.discountMinor, 30);
      expect(result.creditMinor, 0);
      expect(result.totalCostMinor, 3101);
      final read = await sales.load();
      expect(
        read.stock.singleWhere((s) => s.productId == 'product').quantity,
        7,
      );
      expect(read.stock.singleWhere((s) => s.productId == 'other').quantity, 9);
      expect(read.sales.single.result.totalMinor, 372);
      final rpt = await report();
      expect(rpt.salesMinor, 372);
      expect(rpt.discountTotalMinor, 30);
      expect(rpt.saleTotals.knownCashMinor, 372);
      expect(rpt.saleTotals.knownCreditMinor, 0);
      expect(rpt.outflowTotals.cashMinor, 0);
      expect(rpt.sales.fold(0, (n, s) => n + s.quantity), 4);
      expect(
        rpt.sales.singleWhere((s) => s.productId == 'product').salesMinor,
        273,
      );
      expect(await count('debtor_receivables'), 0);
    },
  );
  test(
    'a fully discounted sale needs no payer or tender and consumes stock once',
    () async {
      final a = await cart('free', await code(value: 100), free: true);
      final p = await prepare(a);
      expect(p.totalMinor, 0);
      expect(p.creditMinor, 0);
      final one = await sales.confirmPrepared(p.commandId),
          two = await sales.confirmPrepared(p.commandId);
      expect(one.totalMinor, 0);
      expect(one.discountMinor, 20000);
      expect(two.totalMinor, 0);
      expect(two.creditMinor, 0);
      expect(one.collectionDocumentId, isNull);
      expect(await count('collections'), 0);
      expect(await count('sale_discount_redemptions'), 1);
      expect(await count('debtor_receivables'), 0);
      expect(
        (await sales.load()).stock
            .singleWhere((s) => s.productId == 'product')
            .quantity,
        8,
      );
      final rpt = await report();
      expect(rpt.salesMinor, 0);
      expect(rpt.discountTotalMinor, 20000);
      expect(rpt.saleTotals.knownCashMinor, 0);
      expect(rpt.saleTotals.knownCreditMinor, 0);
      expect(
        (await app.database.query(
          'customer_receivable_balances',
        )).single['remaining_minor'],
        0,
      );
    },
  );
  test(
    'fixed discount rounds proportionally while retaining gross unit prices',
    () async {
      final a = await cart(
        'round',
        await code(kind: DiscountKind.fixed, value: 100),
        input: const [
          QuickSaleLine(id: 'a', productId: 'product', unitPriceMinor: 101),
          QuickSaleLine(id: 'b', productId: 'product', unitPriceMinor: 101),
          QuickSaleLine(id: 'c', productId: 'product', unitPriceMinor: 101),
        ],
      );
      expect(a.lines.map((l) => l.discountMinor), [34, 33, 33]);
      final p = await prepare(a), r = await sales.confirmPrepared('round-sale');
      expect(p.totalMinor, 203);
      expect(r.totalMinor, 203);
      final gross = (await app.database.query('sale_lines')).single;
      expect(gross['quantity'], 3);
      expect(gross['unit_price_minor'], 101);
      expect(gross['total_minor'], 303);
    },
  );
  test(
    'cash transfer and credit apply only to the remainder without repaying old debt',
    () async {
      final person = await registerDebtor(app, 'Persona sintética');
      final debtors = SqliteDebtorsStore(app, synthetic: true);
      await debtors.prepare(
        DebtorCommand(
          commandId: 'loan',
          kind: 'loan',
          debtorId: person,
          amountMinor: 50000,
          paymentOptionId: 'investment',
          occurredAtUtc: now,
        ),
      );
      await debtors.confirm('loan');
      final a = await cart(
        'mixed',
        await code(value: 25),
        person: person,
        parts: const [
          QuickLinePaymentPart('quick-default:EFECTIVO', 4000),
          QuickLinePaymentPart('quick-default:NEQUI', 3000),
          QuickLinePaymentPart(QuickPaymentOption.creditId, 8000),
        ],
      );
      await prepare(a);
      final r = await sales.confirmPrepared('mixed-sale');
      expect(r.totalMinor, 15000);
      expect(r.creditMinor, 8000);
      expect(r.discountMinor, 5000);
      final d = await debtors.load();
      expect(d.debtors.single.balanceMinor, 58000);
      expect(d.payments, isEmpty);
      final charge = d.charges.singleWhere((c) => !c.isLoan);
      expect(charge.originalCreditMinor, 8000);
      expect(charge.balanceBeforeMinor, 50000);
      expect(charge.discountMinor, 5000);
      expect(
        (await SqliteCreditPolicy.load(app.database, person)).balanceMinor,
        58000,
      );
      final rpt = await report();
      expect(rpt.salesMinor, 15000);
      expect(rpt.saleTotals.knownCreditMinor, 8000);
      expect(rpt.saleTotals.knownCashMinor, 4000);
      expect(rpt.saleTotals.knownTransferMinor, 3000);
    },
  );
  test(
    'only one competing prepared account consumes a last use and retries do not consume it twice',
    () async {
      final r = await code(maxUses: 1);
      final a = await cart('first', r), b = await cart('second', r);
      await prepare(a);
      await prepare(b);
      await sales.confirmPrepared('first-sale');
      await expectLater(
        sales.confirmPrepared('second-sale'),
        throwsA(isA<QuickSalesValidationException>()),
      );
      await app.database.update(
        'discount_codes',
        {'is_active': 0, 'revision': 2},
        where: 'id=?',
        whereArgs: [r.id],
      );
      final retry = await sales.confirmPrepared('first-sale');
      expect(retry.totalMinor, 18000);
      expect(await count('sale_discount_redemptions'), 1);
      expect(await count('sales'), 1);
      expect(
        (await sales.load()).stock
            .singleWhere((s) => s.productId == 'product')
            .quantity,
        8,
      );
    },
  );
  test(
    'deactivation after preparation rolls back all business effects',
    () async {
      final r = await code(), a = await cart('disabled', r);
      await prepare(a);
      await app.database.update(
        'discount_codes',
        {'is_active': 0, 'revision': 2},
        where: 'id=?',
        whereArgs: [r.id],
      );
      await expectLater(
        sales.confirmPrepared('disabled-sale'),
        throwsA(isA<QuickSalesValidationException>()),
      );
      expect(await count('sales'), 0);
      expect(await count('collections'), 0);
      expect(await count('sale_discount_redemptions'), 0);
      expect(
        (await sales.load()).stock
            .singleWhere((s) => s.productId == 'product')
            .quantity,
        10,
      );
    },
  );
  test(
    'forged allocations and voucher combinations cannot prepare financial effects',
    () async {
      final rule = await code();
      final a = await sales.saveAccount(
        SaveQuickSaleAccount(
          id: 'forged',
          label: 'Forjada',
          expectedRevision: 0,
          discount: rule,
          paymentMode: 'single',
          accountPaymentOptionId: 'quick-default:EFECTIVO',
          lines: const [
            QuickSaleLine(
              id: 'f1',
              productId: 'product',
              unitPriceMinor: 10000,
              discountMinor: 9000,
              paymentOptionId: 'quick-default:EFECTIVO',
            ),
          ],
        ),
      );
      await expectLater(
        prepare(a),
        throwsA(isA<QuickSalesValidationException>()),
      );
      await expectLater(
        app.database.transaction(
          (txn) => txn.insert('sale_discount_plans', {
            'request_id': 'fake-sale',
            'account_id': a.id,
            'code_id': rule.id,
            'command_id': 'fake-allowance',
            'occurred_at_utc': now.toIso8601String(),
            'amount_minor': 9000,
            'rule_json': jsonEncode(rule.toJson()),
            'allocations_json': jsonEncode([
              {'lineId': 'f1', 'productId': 'product', 'amountMinor': 9000},
            ]),
          }),
        ),
        throwsA(
          isA<DatabaseException>().having(
            (e) => e.toString(),
            'exact allocation guard',
            contains('exact eligible allocation'),
          ),
        ),
      );
      await expectLater(
        app.database.update(
          'quick_sales_lines',
          {'voucher_selected': 1},
          where: 'id=?',
          whereArgs: ['f1'],
        ),
        throwsA(isA<DatabaseException>()),
      );
      await expectLater(
        sales.saveAccount(
          SaveQuickSaleAccount(
            id: 'combo',
            label: 'Combo',
            expectedRevision: 0,
            discount: rule,
            lines: const [
              QuickSaleLine(
                id: 'c1',
                productId: 'product',
                unitPriceMinor: 10000,
                discountMinor: 1000,
                useVoucher: true,
              ),
            ],
          ),
        ),
        throwsA(isA<QuickSalesValidationException>()),
      );
      expect(await count('sale_discount_plans'), 0);
      expect(await count('quick_sale_requests'), 0);
      expect(await count('sales'), 0);
    },
  );
  test(
    'expiry between prepare and confirmation leaves money stock and use count unchanged',
    () async {
      final end = DateTime.now().toUtc().add(const Duration(seconds: 2));
      final a = await cart('expires', await code(ends: end));
      await prepare(a);
      final wait =
          end.difference(DateTime.now().toUtc()) +
          const Duration(milliseconds: 30);
      if (wait > Duration.zero) await Future<void>.delayed(wait);
      await expectLater(
        sales.confirmPrepared('expires-sale'),
        throwsA(isA<QuickSalesValidationException>()),
      );
      expect(await count('sales'), 0);
      expect(await count('sale_discount_redemptions'), 0);
      expect(await count('collections'), 0);
      expect(
        (await sales.load()).stock
            .singleWhere((s) => s.productId == 'product')
            .quantity,
        10,
      );
    },
  );
  test(
    'fixed amount caps at eligible subtotal and category changes require review',
    () async {
      final r = await code(kind: DiscountKind.fixed, value: 50000),
          a = await cart('cap', r, free: true);
      expect(a.lines.single.discountMinor, 20000);
      final p = await prepare(a);
      expect(p.totalMinor, 0);
      await app.database.update(
        'catalog_items',
        {'category_id': 'excluded'},
        where: 'id=?',
        whereArgs: ['product'],
      );
      await expectLater(
        sales.confirmPrepared('cap-sale'),
        throwsA(isA<QuickSalesValidationException>()),
      );
      expect(await count('sales'), 0);
      expect(await count('sale_discount_redemptions'), 0);
    },
  );
  test(
    'percentage SQL guards and reporting retain pesos beyond double precision',
    () async {
      const gross = 9007199254740997;
      final expectedDiscount =
          ((BigInt.from(gross) * BigInt.from(33) + BigInt.from(50)) ~/
                  BigInt.from(100))
              .toInt();
      final a = await cart(
        'large',
        await code(value: 33),
        input: const [
          QuickSaleLine(
            id: 'large-line',
            productId: 'product',
            unitPriceMinor: gross,
          ),
        ],
      );
      final p = await prepare(a);
      final result = await sales.confirmPrepared('large-sale');
      expect(p.discountMinor, expectedDiscount);
      expect(result.discountMinor, expectedDiscount);
      expect(result.totalMinor, gross - expectedDiscount);
      final rpt = await report();
      expect(rpt.discountTotalMinor, expectedDiscount);
      expect(rpt.salesMinor, gross - expectedDiscount);
      expect(
        (await app.database.query('sale_lines')).single['unit_price_minor'],
        gross,
      );
    },
  );
}
