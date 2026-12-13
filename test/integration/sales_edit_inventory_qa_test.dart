import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:valinor_sanctum_2/core/infrastructure/database/app_database.dart';
import 'package:valinor_sanctum_2/features/inventory/data/sqlite_inventory_store.dart';
import 'package:valinor_sanctum_2/features/inventory/domain/inventory_store.dart';
import 'package:valinor_sanctum_2/features/quick_sales/application/quick_sales_controller.dart';
import 'package:valinor_sanctum_2/features/quick_sales/data/sqlite_quick_sales_store.dart';
import 'package:valinor_sanctum_2/features/quick_sales/domain/quick_sales_store.dart';
import 'package:valinor_sanctum_2/features/treasury/data/sqlite_treasury_store.dart';

import 'quick_sales_store_test.dart' show fixture;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('only final lines leave stock across autosaves, discarded accounts, '
      'out-of-order checkout and a race for the last units', () async {
    final db = await AppDatabase.open(path: inMemoryDatabasePath);
    addTearDown(db.close);
    await fixture(db, moneyScale: 0);
    final inventory = SqliteInventoryStore(db, synthetic: true);
    await inventory.saveProduct(
      const CatalogProduct(id: 'drink', name: 'Agua', listPriceMinor: 3000),
    );
    await inventory.saveProduct(
      const CatalogProduct(id: 'pass', name: 'Pasadía', listPriceMinor: 5000),
    );
    await inventory.receivePurchase(
      ReceiptCommand(
        commandId: 'drinks',
        supplierId: 'supplier',
        occurredAtUtc: DateTime.utc(2026, 10, 19, 11),
        dueDate: '2026-10-20',
        lines: const [
          ReceiptLineInput(
            productId: 'drink',
            quantity: 14,
            totalCostMinor: 14000,
          ),
        ],
      ),
    );
    final store = SqliteQuickSalesStore(db, synthetic: true);
    final pos = QuickSalesController(store: store);
    addTearDown(pos.dispose);
    await pos.load(ensureOpenAccount: true);
    QuickSaleAccount account(String id) =>
        pos.accounts.singleWhere((a) => a.id == id);
    void put(String id, int index, String? product, int quantity) {
      final line = account(id).lines[index];
      pos.editLine(
        id,
        QuickSaleLine(
          id: line.id,
          productId: product,
          quantityText: '$quantity',
          unitPriceMinor: const {
            'product': 10000,
            'drink': 3000,
            'pass': 5000,
          }[product],
          paymentOptionId: line.paymentOptionId,
        ),
      );
    }

    void remove(String id, int index) =>
        pos.removeLine(id, account(id).lines[index].id);
    Future<void> check(
      int units,
      int drinks,
      int sales,
      int cash,
      int nequi,
    ) async {
      expect(await pos.flushAll(), isTrue);
      final saved = await store.load();
      expect(
        saved.accounts.map((a) => a.id),
        unorderedEquals(pos.accounts.map((a) => a.id)),
      );
      for (final draft in saved.accounts) {
        expect(draft.consumptionKey, account(draft.id).consumptionKey);
      }
      expect(saved.sales, hasLength(sales));
      expect(saved.stockQuantityFor('product'), units);
      expect(saved.stockQuantityFor('drink'), drinks);
      expect(saved.availableProducts.any((p) => p.id == 'product'), units > 0);
      expect(
        saved.availableProducts.any((p) => p.id == 'pass' && p.isUnlimited),
        isTrue,
      );
      final stock = (await inventory.load()).stock;
      expect(
        stock.where((p) => p.productId == 'product').firstOrNull?.quantity ?? 0,
        units,
      );
      expect(
        stock.where((p) => p.productId == 'drink').firstOrNull?.quantity ?? 0,
        drinks,
      );
      // Compare the catalog with actual immutable rows, independent of the UI.
      for (final table in ['sale_lines', 'sale_outflows']) {
        final rows = await db.database.rawQuery(
          'SELECT product_id, SUM(quantity) AS n FROM $table GROUP BY product_id',
        );
        expect(
          {for (final row in rows) row['product_id']: row['n']},
          {
            if (units < 10) 'product': 10 - units,
            if (drinks < 14) 'drink': 14 - drinks,
          },
          reason: table,
        );
      }
      final money = await SqliteTreasuryStore(db).load();
      expect(
        (money.cashMinor, money.nequiMinor, money.receivablesMinor),
        (cash, nequi, 0),
      );
    }

    final a = pos.accounts.single.id;
    put(a, 0, 'product', 2);
    pos.addLine(a);
    put(a, 1, 'pass', 1);
    pos.addLine(a);
    put(a, 2, 'drink', 3);
    await check(10, 14, 0, 0, 0);
    final third = account(a).lines.last.id;
    remove(a, 1);
    expect(account(a).lines[1].id, third);
    await check(10, 14, 0, 0, 0);
    pos.addLine(a);
    put(a, 2, 'product', 4);
    final writing = pos.flush(a);
    put(a, 2, null, 1);
    put(a, 2, 'drink', 1);
    put(a, 1, 'product', 1);
    expect(await writing, isTrue);
    await check(10, 14, 0, 0, 0);

    final b = pos.addAccount()!;
    put(b, 0, 'drink', 8);
    pos.selectAccountPayment(b, 'quick-default:NEQUI');
    final c = pos.addAccount()!;
    put(c, 0, 'product', 10);
    pos.addLine(c);
    put(c, 1, 'drink', 14);
    final d = pos.addAccount()!;
    put(d, 0, 'product', 9);
    await check(10, 14, 0, 0, 0);
    expect(await pos.removeAccount(c), isTrue);
    expect(await pos.register(c), isFalse);
    remove(b, 0);
    expect(account(b).lines.single.productId, isNull);
    expect(await pos.register(b), isFalse);
    put(b, 0, 'drink', 2);
    await check(10, 14, 0, 0, 0);
    await pos.load();
    expect(pos.accounts.map((a) => a.id), [d, b, a]);
    expect(pos.openAccountsTotal, BigInt.from(129000));
    final closing = pos.register(b);
    expect(await pos.register(b), isFalse);
    expect(await closing, isTrue, reason: pos.errorFor(b));
    await check(10, 12, 1, 0, 6000);
    final e = pos.addAccount()!;
    put(e, 0, 'drink', 11);
    final saving = pos.flush(e);
    expect(await pos.removeAccount(e), isTrue);
    expect(await saving, isTrue);
    await check(10, 12, 1, 0, 6000);
    expect(await pos.register(a), isTrue, reason: pos.errorFor(a));
    await check(7, 11, 2, 33000, 6000);

    // A second account still asks for nine. Reject it atomically, then repair.
    expect(await pos.register(d), isFalse);
    expect(pos.errorFor(d), isNotEmpty);
    await check(7, 11, 2, 33000, 6000);
    if (pos.isLocked(d)) {
      expect(await pos.unlockRejected(d), isTrue);
    }
    put(d, 0, 'product', 7);
    expect(await pos.register(d), isTrue, reason: pos.errorFor(d));
    await check(0, 11, 3, 103000, 6000);
    expect(pos.accounts, isEmpty);
    final replay = (await store.load()).sales.first.commandId;
    await store.confirmPrepared(replay);
    await pos.load(ensureOpenAccount: true);
    expect(pos.accounts.single.lines.single.productId, isNull);
    await check(0, 11, 3, 103000, 6000);
    final health = await db.readHealth();
    expect(health['integrityOk'], isTrue);
    expect(health['foreignKeyViolations'], 0);
  }, timeout: const Timeout(Duration(minutes: 3)));
}
