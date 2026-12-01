import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:valinor_sanctum_2/core/infrastructure/app_config.dart';
import '../support/released_v15_fixture.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:valinor_sanctum_2/core/infrastructure/database/app_database.dart';
import 'package:valinor_sanctum_2/features/stock_intake/data/sqlite_stock_intake_store.dart';
import 'package:valinor_sanctum_2/features/stock_intake/domain/stock_intake_store.dart';
import 'package:valinor_sanctum_2/features/workspace/data/sqlite_workspace_store.dart';
import 'package:valinor_sanctum_2/features/workspace/domain/business_profile.dart';
import 'package:valinor_sanctum_2/features/quick_sales/data/sqlite_quick_sales_store.dart';
import 'package:valinor_sanctum_2/features/quick_sales/domain/quick_sales_store.dart';
import 'package:valinor_sanctum_2/features/reports/data/sqlite_reports_store.dart';
import 'package:valinor_sanctum_2/features/reports/domain/reports_store.dart';
import 'package:valinor_sanctum_2/features/treasury/data/sqlite_treasury_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase app;
  late SqliteStockIntakeStore store;
  late String category;
  final originalDate = DateTime.utc(2026, 12, 1, 15);
  setUp(() async {
    app = await AppDatabase.open(path: inMemoryDatabasePath);
    await SqliteWorkspaceStore(app).createProfile(
      BusinessProfile(
        profileId: 'correction-test',
        businessName: 'Tienda sintética',
        currencyCode: 'COP',
        moneyScale: 0,
        timezone: 'America/Bogota',
        createdAtUtc: DateTime.utc(2026, 12, 1),
      ),
    );
    store = SqliteStockIntakeStore(app, synthetic: true);
    await store.ensureDefaults();
    category = (await store.load()).categories
        .singleWhere((c) => c.name == 'Comestible')
        .id;
    for (final option in ['EFECTIVO', 'NEQUI']) {
      await store.recordOpeningBalance(
        CashOpeningCommand(
          commandId: 'opening-$option',
          paymentOptionId: 'quick-default:$option',
          amountMinor: 100000,
          occurredAtUtc: originalDate.subtract(const Duration(hours: 1)),
        ),
      );
    }
    await store.prepareBatch(
      PurchaseBatchCommand(
        commandId: 'purchase',
        categoryId: category,
        paymentOptionId: 'quick-default:EFECTIVO',
        totalPaidMinor: 25000,
        occurredAtUtc: originalDate,
        items: [
          StockIntakeCommand(
            commandId: 'cola-line',
            productId: 'cola',
            productName: 'Cola sintética',
            categoryId: category,
            supplierName: 'Proveedor sintético',
            totalPurchasePriceMinor: 25000,
            listPriceMinor: 4000,
            quantity: 10,
            paymentOptionId: 'quick-default:EFECTIVO',
            occurredAtUtc: originalDate,
          ),
        ],
      ),
    );
    await store.confirmBatch('purchase');
  });
  tearDown(() => app.close());

  Future<void> sell(String id, int quantity, int minutes) async {
    final quick = SqliteQuickSalesStore(app, synthetic: true);
    await quick.saveAccount(
      SaveQuickSaleAccount(
        id: 'account-$id',
        label: 'Cuenta sintética',
        expectedRevision: 0,
        lines: [
          QuickSaleLine(
            id: 'line-$id',
            productId: 'cola',
            quantityText: '$quantity',
            unitPriceMinor: 4000,
            paymentOptionId: 'quick-default:EFECTIVO',
          ),
        ],
      ),
    );
    await quick.prepareSale(
      commandId: id,
      accountId: 'account-$id',
      expectedRevision: 1,
      occurredAtUtc: originalDate.add(Duration(minutes: minutes)),
    );
    await quick.confirmPrepared(id);
  }

  Future<PurchaseCorrectionCommand> correction({
    String id = 'correction',
    int paid = 30000,
    int quantity = 12,
    String option = 'quick-default:NEQUI',
    int price = 4500,
  }) async {
    final state = await store.loadPurchaseForEdit('purchase');
    final old = state.command.items.single;
    return PurchaseCorrectionCommand(
      commandId: id,
      purchaseId: state.purchaseId,
      expectedRevision: state.revision,
      occurredAtUtc: originalDate.add(const Duration(hours: 1)),
      updated: PurchaseBatchCommand(
        commandId: 'purchase',
        categoryId: category,
        paymentOptionId: option,
        totalPaidMinor: paid,
        occurredAtUtc: originalDate,
        items: [
          StockIntakeCommand(
            commandId: 'edited-line',
            productId: old.productId,
            expectedProduct: old.expectedProduct,
            productName: old.productName,
            sku: old.sku,
            categoryId: category,
            supplierId: old.supplierId,
            supplierName: old.supplierName,
            totalPurchasePriceMinor: paid,
            listPriceMinor: price,
            quantity: quantity,
            paymentOptionId: option,
            occurredAtUtc: originalDate,
          ),
        ],
      ),
    );
  }

  test(
    'replacement stock keeps FIFO priority over a later unchanged purchase',
    () async {
      final current = (await store.load()).products.singleWhere(
        (p) => p.id == 'cola',
      );
      await store.prepare(
        StockIntakeCommand(
          commandId: 'later-purchase',
          productId: 'cola',
          expectedProduct: current,
          productName: current.name,
          categoryId: category,
          supplierName: 'Otro proveedor',
          totalPurchasePriceMinor: 18000,
          listPriceMinor: 4000,
          quantity: 2,
          paymentOptionId: 'quick-default:EFECTIVO',
          occurredAtUtc: originalDate.add(const Duration(minutes: 10)),
        ),
      );
      await store.confirmPrepared('later-purchase');
      final command = await correction(
        quantity: 10,
        paid: 30000,
        option: 'quick-default:EFECTIVO',
      );
      await store.preparePurchaseCorrection(command);
      await store.confirmPurchaseCorrection(command.commandId);
      await sell('fifo-after-correction', 1, 90);
      expect(
        (await app.database.query('sale_lines')).single['total_cost_minor'],
        3000,
      );
    },
  );

  test(
    'removing an unconsumed product returns only its stock and records one corrected purchase',
    () async {
      final original = await correction(
        paid: 30000,
        quantity: 10,
        option: 'quick-default:EFECTIVO',
      );
      final water = StockIntakeCommand(
        commandId: 'water-line',
        productId: 'water',
        productName: 'Agua sintética',
        categoryId: category,
        supplierName: 'Proveedor de agua',
        totalPurchasePriceMinor: 5000,
        listPriceMinor: 1000,
        quantity: 5,
        paymentOptionId: 'quick-default:EFECTIVO',
        occurredAtUtc: originalDate,
      );
      final add = PurchaseCorrectionCommand(
        commandId: 'add-water',
        purchaseId: 'purchase',
        expectedRevision: 0,
        occurredAtUtc: original.occurredAtUtc,
        updated: PurchaseBatchCommand(
          commandId: 'purchase',
          categoryId: category,
          paymentOptionId: 'quick-default:EFECTIVO',
          totalPaidMinor: 35000,
          occurredAtUtc: originalDate,
          items: [...original.updated.items, water],
        ),
      );
      await store.preparePurchaseCorrection(add);
      await store.confirmPurchaseCorrection(add.commandId);
      final state = await store.loadPurchaseForEdit('purchase');
      final remove = PurchaseCorrectionCommand(
        commandId: 'remove-cola',
        purchaseId: 'purchase',
        expectedRevision: 1,
        occurredAtUtc: original.occurredAtUtc.add(const Duration(minutes: 1)),
        updated: PurchaseBatchCommand(
          commandId: 'purchase',
          categoryId: category,
          paymentOptionId: 'quick-default:EFECTIVO',
          totalPaidMinor: 5000,
          occurredAtUtc: originalDate,
          items: [
            state.command.items.singleWhere((i) => i.productId == 'water'),
          ],
        ),
      );
      await store.preparePurchaseCorrection(remove);
      await store.confirmPurchaseCorrection(remove.commandId);
      final data = await store.load();
      expect(data.batches, hasLength(1));
      expect(data.batches.single.command.items.single.productId, 'water');
      expect(data.stock.singleWhere((s) => s.productId == 'cola').quantity, 0);
      expect(data.stock.singleWhere((s) => s.productId == 'water').quantity, 5);
      expect(
        data.paymentOptions
            .singleWhere((o) => o.id == 'quick-default:EFECTIVO')
            .balanceMinor,
        95000,
      );
    },
  );

  test(
    'v31 migration preserves every old fact and retains a usable backup',
    () async {
      await restoreReleasedV31ForFixture(app.database);
      final names = (await app.database.rawQuery(
        "SELECT name FROM sqlite_master WHERE type='table' AND name<>'schema_migrations' AND name NOT LIKE 'sqlite_%'",
      )).map((r) => r['name'] as String);
      final before = {
        for (final name in names) name: await app.database.query(name),
      };
      final folder = await Directory(
        p.join(AppConfig.repositoryRootPath, 'tmp'),
      ).createTemp('purchase-correction-migration-');
      final path = p.join(folder.path, 'sanctum2.sqlite3');
      await app.database.execute('VACUUM INTO ?', [path]);
      AppDatabase? migrated;
      try {
        migrated = await AppDatabase.open(path: path);
        for (final entry in before.entries) {
          expect(
            await migrated.database.query(
              entry.key,
              columns: entry.value.isEmpty
                  ? null
                  : entry.value.first.keys.toList(),
            ),
            entry.value,
            reason: entry.key,
          );
        }
        expect(
          await migrated.database.rawQuery('PRAGMA foreign_key_check'),
          isEmpty,
        );
        expect(
          (await migrated.database.rawQuery(
            'PRAGMA integrity_check',
          )).single.values.single,
          'ok',
        );
        final backups = folder
            .listSync(recursive: true)
            .whereType<File>()
            .where(
              (f) => f.path.contains('backup') && f.path.endsWith('.sqlite3'),
            )
            .toList();
        expect(backups, isNotEmpty);
        final backup = await databaseFactoryFfi.openDatabase(
          backups.first.path,
          options: OpenDatabaseOptions(readOnly: true),
        );
        try {
          expect(
            (await backup.rawQuery('PRAGMA user_version')).single.values.single,
            31,
          );
          expect(
            await backup.query('paid_purchase_entries'),
            before['paid_purchase_entries'],
          );
        } finally {
          await backup.close();
        }
        final edited = SqliteStockIntakeStore(migrated, synthetic: true);
        expect(
          (await edited.loadPurchaseForEdit('purchase')).command.totalPaidMinor,
          25000,
        );
        await migrated.close();
        migrated = null;
        migrated = await AppDatabase.open(path: path);
        expect(
          (await SqliteStockIntakeStore(migrated).load()).batches,
          hasLength(1),
        );
      } finally {
        await migrated?.close();
        expect(
          p.isWithin(p.join(AppConfig.repositoryRootPath, 'tmp'), folder.path),
          isTrue,
        );
        await folder.delete(recursive: true);
      }
    },
  );

  test(
    'legacy single intake loads its saved values and can add another product',
    () async {
      await store.prepare(
        StockIntakeCommand(
          commandId: 'single',
          productId: 'water',
          productName: 'Agua sintética',
          categoryId: category,
          supplierName: 'Proveedor de agua',
          unitPurchasePriceMinor: 600,
          listPriceMinor: 1000,
          quantity: 3,
          paymentOptionId: 'quick-default:EFECTIVO',
          occurredAtUtc: originalDate.add(const Duration(minutes: 10)),
        ),
      );
      await store.confirmPrepared('single');
      final state = await store.loadPurchaseForEdit('single');
      expect(state.command.totalPaidMinor, 1800);
      expect(state.command.items.single.totalCostMinor, 1800);
      final at = state.command.occurredAtUtc;
      final option = state.command.paymentOptionId;
      final command = PurchaseCorrectionCommand(
        commandId: 'single-edited',
        purchaseId: 'single',
        expectedRevision: 0,
        occurredAtUtc: originalDate.add(const Duration(hours: 1)),
        updated: PurchaseBatchCommand(
          commandId: 'single',
          categoryId: category,
          paymentOptionId: option,
          totalPaidMinor: 2800,
          occurredAtUtc: at,
          items: [
            state.command.items.single,
            StockIntakeCommand(
              commandId: 'new-line',
              productId: 'snack',
              productName: 'Snack sintético',
              categoryId: category,
              supplierName: 'Proveedor de snack',
              totalPurchasePriceMinor: 1000,
              listPriceMinor: 700,
              quantity: 2,
              paymentOptionId: option,
              occurredAtUtc: at,
            ),
          ],
        ),
      );
      await store.preparePurchaseCorrection(command);
      await store.confirmPurchaseCorrection(command.commandId);
      final data = await store.load();
      expect(data.entries, isEmpty);
      expect(data.batches, hasLength(2));
      expect(
        data.batches
            .singleWhere((b) => b.command.commandId == 'single')
            .command
            .items,
        hasLength(2),
      );
      expect(data.stock.singleWhere((s) => s.productId == 'water').quantity, 3);
      expect(data.stock.singleWhere((s) => s.productId == 'snack').quantity, 2);
      expect(data.productDefaults['snack']!.supplierName, 'Proveedor de snack');
    },
  );

  test(
    'correction restores old funding, charges new funding and is idempotent',
    () async {
      final state = await store.loadPurchaseForEdit('purchase');
      expect(state.command.items.single.quantity, 10);
      expect(state.command.items.single.expectedProduct?.id, 'cola');
      final command = await correction();
      await store.preparePurchaseCorrection(command);
      await store.confirmPurchaseCorrection(command.commandId);
      await store.confirmPurchaseCorrection(command.commandId);
      final edited = await store.loadPurchaseForEdit('purchase');
      expect(edited.revision, 1);
      expect(edited.command.totalPaidMinor, 30000);
      expect(edited.command.items.single.quantity, 12);
      expect(edited.command.occurredAtUtc, originalDate);
      final snapshot = await store.load();
      expect(snapshot.batches, hasLength(1));
      expect(snapshot.batches.single.command.totalPaidMinor, 30000);
      expect(
        snapshot.paymentOptions
            .singleWhere((o) => o.id == 'quick-default:EFECTIVO')
            .balanceMinor,
        100000,
      );
      expect(
        snapshot.paymentOptions
            .singleWhere((o) => o.id == 'quick-default:NEQUI')
            .balanceMinor,
        70000,
      );
      expect(
        snapshot.stock.singleWhere((s) => s.productId == 'cola').quantity,
        12,
      );
      expect(
        (await app.database.rawQuery(
          'SELECT sum(amount_paid_minor) n FROM purchase_spending',
        )).single['n'],
        30000,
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
    'lower total refunds cash and reduces investment after funding change',
    () async {
      final first = await correction(
        paid: 20000,
        quantity: 10,
        option: 'quick-default:EFECTIVO',
      );
      await store.preparePurchaseCorrection(first);
      await store.confirmPurchaseCorrection(first.commandId);
      expect(
        (await store.load()).paymentOptions
            .singleWhere((o) => o.id == 'quick-default:EFECTIVO')
            .balanceMinor,
        80000,
      );
      final second = await correction(
        id: 'investment-correction',
        option: 'investment',
        paid: 18000,
        quantity: 10,
      );
      await store.preparePurchaseCorrection(second);
      await store.confirmPurchaseCorrection(second.commandId);
      final third = await correction(
        id: 'investment-refund',
        option: 'investment',
        paid: 15000,
        quantity: 10,
      );
      await store.preparePurchaseCorrection(third);
      await store.confirmPurchaseCorrection(third.commandId);
      final snapshot = await store.load();
      expect(
        snapshot.paymentOptions
            .singleWhere((o) => o.id == 'quick-default:EFECTIVO')
            .balanceMinor,
        100000,
      );
      expect(
        snapshot.paymentOptions
            .singleWhere((o) => o.id == 'investment')
            .balanceMinor,
        15000,
      );
      expect(
        snapshot.stock.singleWhere((s) => s.productId == 'cola').quantity,
        10,
      );
    },
  );

  test(
    'already consumed stock cannot be removed; corrected FIFO preserves past sale costs',
    () async {
      await sell('first-sale', 4, 10);
      final beforeSale = await app.database.query('sale_lines');
      await expectLater(
        store.preparePurchaseCorrection(await correction(quantity: 3)),
        throwsA(isA<StockIntakeValidationException>()),
      );
      expect(
        (await store.load()).stock
            .singleWhere((s) => s.productId == 'cola')
            .quantity,
        6,
      );
      final command = await correction(
        quantity: 6,
        paid: 18000,
        option: 'quick-default:EFECTIVO',
      );
      await store.preparePurchaseCorrection(command);
      await store.confirmPurchaseCorrection(command.commandId);
      expect(await app.database.query('sale_lines'), beforeSale);
      final snapshot = await store.load();
      expect(
        snapshot.stock.singleWhere((s) => s.productId == 'cola').quantity,
        2,
      );
      expect(
        snapshot.stock.singleWhere((s) => s.productId == 'cola').totalCostMinor,
        6000,
      );
      await sell('second-sale', 1, 90);
      expect(
        (await app.database.query(
          'sale_lines',
          orderBy: 'rowid',
        )).last['total_cost_minor'],
        3000,
      );
      await store.confirmPurchaseCorrection(command.commandId);
      expect(
        (await store.load()).stock
            .singleWhere((s) => s.productId == 'cola')
            .quantity,
        1,
      );
    },
  );

  test(
    'an old receipt price left unchanged does not roll back a newer catalog price',
    () async {
      await app.database.update('catalog_items', {
        'list_price_minor': 6000,
      }, where: "id='cola'");
      final before = await app.database.query('product_price_history');
      final command = await correction(price: 4000, quantity: 11, paid: 27500);
      await store.preparePurchaseCorrection(command);
      await store.confirmPurchaseCorrection(command.commandId);
      expect(
        (await store.load()).products
            .singleWhere((p) => p.id == 'cola')
            .listPriceMinor,
        6000,
      );
      expect(
        (await store.loadPurchaseForEdit(
          'purchase',
        )).command.items.single.listPriceMinor,
        4000,
      );
      expect(await app.database.query('product_price_history'), before);
    },
  );

  test(
    'pending correction survives a new store, rejects stale stock and can be discarded',
    () async {
      final command = await correction();
      await store.preparePurchaseCorrection(command);
      final reopened = SqliteStockIntakeStore(app, synthetic: true);
      expect(
        (await reopened.load())
            .pendingCorrections
            .single
            .command
            .updated
            .totalPaidMinor,
        30000,
      );
      await sell('intervening-sale', 1, 20);
      await expectLater(
        reopened.confirmPurchaseCorrection(command.commandId),
        throwsA(isA<StockIntakeValidationException>()),
      );
      expect(
        (await reopened.load()).pendingCorrections.single.status,
        'rejected',
      );
      expect(await app.database.query('purchase_corrections'), isEmpty);
      expect(
        (await reopened.load()).paymentOptions
            .singleWhere((o) => o.id == 'quick-default:NEQUI')
            .balanceMinor,
        100000,
      );
      await reopened.discardPurchaseCorrection(command.commandId);
      expect((await reopened.load()).pendingCorrections, isEmpty);
    },
  );

  test(
    'stale revisions and catalog snapshots cannot overwrite another correction',
    () async {
      final command = await correction();
      final stale = await correction(id: 'stale');
      await store.preparePurchaseCorrection(command);
      await store.preparePurchaseCorrection(stale);
      await store.confirmPurchaseCorrection(command.commandId);
      await expectLater(
        store.confirmPurchaseCorrection(stale.commandId),
        throwsA(isA<StockIntakeValidationException>()),
      );
      expect((await store.loadPurchaseForEdit('purchase')).revision, 1);
      final staleCatalog = await correction(id: 'stale-catalog');
      await app.database.update('catalog_items', {
        'list_price_minor': 7000,
      }, where: "id='cola'");
      await expectLater(
        store.preparePurchaseCorrection(staleCatalog),
        throwsA(isA<StockIntakeValidationException>()),
      );
    },
  );

  test(
    'later funding failure rolls back stock, price, supplier, money and correction facts',
    () async {
      final command = await correction();
      await store.preparePurchaseCorrection(command);
      final beforeProducts = await app.database.query('catalog_items');
      final beforeLayers = await app.database.query('cost_layers');
      final beforePrices = await app.database.query('product_price_history');
      await app.database.execute(
        "CREATE TRIGGER synthetic_funding_failure BEFORE INSERT ON purchase_correction_components WHEN NEW.kind='funding' BEGIN SELECT RAISE(ABORT,'synthetic failure'); END",
      );
      await expectLater(
        store.confirmPurchaseCorrection(command.commandId),
        throwsA(isA<DatabaseException>()),
      );
      expect(await app.database.query('catalog_items'), beforeProducts);
      expect(await app.database.query('cost_layers'), beforeLayers);
      expect(await app.database.query('product_price_history'), beforePrices);
      expect(await app.database.query('purchase_corrections'), isEmpty);
      expect((await store.load()).pendingCorrections.single.status, 'prepared');
      await app.database.execute('DROP TRIGGER synthetic_funding_failure');
      await store.confirmPurchaseCorrection(command.commandId);
      expect((await store.loadPurchaseForEdit('purchase')).revision, 1);
    },
  );

  test(
    'a refund is a signed correction of outflows in its actual period, not a sale',
    () async {
      final command = await correction(
        paid: 20000,
        quantity: 10,
        option: 'quick-default:EFECTIVO',
      );
      await store.preparePurchaseCorrection(command);
      await store.confirmPurchaseCorrection(command.commandId);
      final report = await SqliteReportsStore(app).load(
        ReportPeriod.timed(
          start: originalDate
              .subtract(const Duration(hours: 5))
              .add(const Duration(minutes: 59)),
          end: originalDate
              .subtract(const Duration(hours: 5))
              .add(const Duration(hours: 2)),
        ),
      );
      expect(report.outflowTotals.cashMinor, -5000);
      expect(report.outflowTotals.totalMinor, -5000);
      expect(
        report.movements.single.kind,
        ReportMovementKind.purchaseCorrection,
      );
      final treasury = await SqliteTreasuryStore(app).load();
      expect(
        treasury.movements.any(
          (m) => m.concept == 'Corrección de compra' && m.amountMinor == 5000,
        ),
        isTrue,
      );
    },
  );

  test(
    'confirmed facts reject update, delete, replacement and late insert',
    () async {
      final command = await correction();
      await store.preparePurchaseCorrection(command);
      await store.confirmPurchaseCorrection(command.commandId);
      for (final table in [
        'purchase_corrections',
        'purchase_correction_components',
        'purchase_correction_lines',
        'purchase_correction_allocations',
        'purchase_correction_prices',
      ]) {
        final row = (await app.database.query(table)).first;
        await expectLater(
          app.database.update(table, row),
          throwsA(isA<DatabaseException>()),
          reason: table,
        );
        await expectLater(
          app.database.delete(table),
          throwsA(isA<DatabaseException>()),
          reason: table,
        );
        await expectLater(
          app.database.insert(
            table,
            row,
            conflictAlgorithm: ConflictAlgorithm.replace,
          ),
          throwsA(isA<DatabaseException>()),
          reason: table,
        );
      }
      final row = Map<String, Object?>.from(
        (await app.database.query('purchase_correction_components')).first,
      );
      row['document_id'] = 'late-fact';
      await expectLater(
        app.database.insert('purchase_correction_components', row),
        throwsA(isA<DatabaseException>()),
      );
      final document = (await app.database.query(
        'purchase_correction_components',
        where: "kind='funding'",
      )).first['document_id'];
      final entry = (await app.database.query(
        'journal_entries',
        where: 'document_id=?',
        whereArgs: [document],
      )).single;
      final journal = (await app.database.query(
        'journal_lines',
        where: 'entry_id=?',
        whereArgs: [entry['id']],
      )).first;
      await expectLater(
        app.database.update(
          'journal_lines',
          journal,
          where: 'id=?',
          whereArgs: [journal['id']],
        ),
        throwsA(isA<DatabaseException>()),
      );
      await expectLater(
        app.database.delete(
          'journal_lines',
          where: 'entry_id=?',
          whereArgs: [entry['id']],
        ),
        throwsA(isA<DatabaseException>()),
      );
      await expectLater(
        app.database.insert(
          'journal_entries',
          entry,
          conflictAlgorithm: ConflictAlgorithm.replace,
        ),
        throwsA(isA<DatabaseException>()),
      );
    },
  );

  test(
    'insufficient new funds leaves the old charge and inventory unchanged',
    () async {
      await expectLater(
        store.preparePurchaseCorrection(await correction(paid: 100001)),
        throwsA(isA<StockIntakeValidationException>()),
      );
      expect(await app.database.query('purchase_corrections'), isEmpty);
      expect(
        (await store.load()).paymentOptions
            .singleWhere((o) => o.id == 'quick-default:EFECTIVO')
            .balanceMinor,
        75000,
      );
      expect(
        (await store.load()).stock
            .singleWhere((s) => s.productId == 'cola')
            .quantity,
        10,
      );
    },
  );
}
