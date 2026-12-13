import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:valinor_sanctum_2/core/infrastructure/app_config.dart';
import 'package:valinor_sanctum_2/core/infrastructure/database/app_database.dart';
import 'package:valinor_sanctum_2/core/infrastructure/database/schema.dart';
import 'package:valinor_sanctum_2/features/discounts/data/sqlite_discounts_store.dart';
import 'package:valinor_sanctum_2/features/inventory/data/sqlite_inventory_store.dart';
import 'package:valinor_sanctum_2/features/inventory/domain/inventory_store.dart';
import 'package:valinor_sanctum_2/features/quick_sales/data/sqlite_quick_sales_store.dart';
import 'package:valinor_sanctum_2/features/quick_sales/domain/quick_sales_store.dart';

import '../support/released_v15_fixture.dart' show restoreReleasedV33ForFixture;
import 'quick_sales_store_test.dart' show fixture;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'v33 discount migration preserves every old fact, verifies backup and reopens without another migration',
    () async {
      final tmpRoot = p.join(AppConfig.repositoryRootPath, 'tmp');
      final folder = await Directory(
        tmpRoot,
      ).createTemp('discount-migration-v33-');
      final path = p.join(folder.path, 'sanctum2.sqlite3');
      AppDatabase? app;
      String canonical(List<Map<String, Object?>> rows) =>
          jsonEncode(rows.map(jsonEncode).toList()..sort());
      Future<String> schemaChecksum(DatabaseExecutor db) async {
        final objects = await db.rawQuery(
          "SELECT type,name,tbl_name,sql FROM sqlite_master WHERE substr(name,1,7)<>'sqlite_' ORDER BY type,name",
        );
        return DatabaseSchema.checksum(
          jsonEncode([
            for (final row in objects)
              [row['type'], row['name'], row['tbl_name'], row['sql']],
          ]),
        );
      }

      try {
        app = await AppDatabase.open(path: path);
        await fixture(app, moneyScale: 0);
        final inventory = SqliteInventoryStore(app, synthetic: true);
        await inventory.saveCategory(
          const InventoryCategory(
            id: 'migration-food',
            name: 'Comestible de migración',
          ),
        );
        await inventory.saveProduct(
          const CatalogProduct(
            id: 'product',
            name: 'Producto sintético',
            categoryId: 'migration-food',
            listPriceMinor: 10000,
          ),
        );
        final sales = SqliteQuickSalesStore(app, synthetic: true);
        await sales.ensureDefaults();
        Future<QuickSaleAccount> account(
          String id,
          String method, {
          String quantity = '1',
        }) => sales.saveAccount(
          SaveQuickSaleAccount(
            id: id,
            label: 'Cuenta sintética $id',
            expectedRevision: 0,
            lines: [
              QuickSaleLine(
                id: '$id-line',
                productId: 'product',
                quantityText: quantity,
                unitPriceMinor: 10000,
                paymentOptionId: method,
              ),
            ],
          ),
        );
        final paid = await account(
          'old-paid',
          'quick-default:EFECTIVO',
          quantity: '2',
        );
        await sales.prepareSale(
          commandId: 'old-paid-request',
          accountId: paid.id,
          expectedRevision: paid.revision,
          occurredAtUtc: DateTime.utc(2026, 12, 12, 15),
        );
        final paidResult = await sales.confirmPrepared('old-paid-request');
        final pending = await account('old-pending', 'quick-default:NEQUI');
        await sales.prepareSale(
          commandId: 'old-pending-request',
          accountId: pending.id,
          expectedRevision: pending.revision,
          occurredAtUtc: DateTime.utc(2026, 12, 12, 16),
        );
        await account('old-open', 'quick-default:EFECTIVO');

        // Synthetic reconstruction only; the application never downgrades files.
        await app.database.transaction(restoreReleasedV33ForFixture);
        expect(await app.database.getVersion(), 33);
        final migrations = await app.database.query(
          'schema_migrations',
          orderBy: 'version',
        );
        expect(migrations, hasLength(33));
        for (var i = 0; i < migrations.length; i++) {
          expect(migrations[i]['version'], i + 1);
          expect(migrations[i]['name'], DatabaseSchema.nameForVersion(i + 1));
          expect(
            migrations[i]['migration_checksum'],
            DatabaseSchema.checksumForVersion(i + 1),
          );
        }
        expect(
          await schemaChecksum(app.database),
          migrations.last['schema_checksum'],
        );
        final tables = (await app.database.rawQuery(
          "SELECT name FROM sqlite_master WHERE type='table' AND substr(name,1,7)<>'sqlite_' ORDER BY name",
        )).map((r) => r['name'] as String).toList();
        final columns = <String, List<String>>{};
        final before = <String, String>{};
        for (final name in tables) {
          columns[name] = (await app.database.rawQuery(
            'PRAGMA table_info($name)',
          )).map((r) => r['name'] as String).toList();
          before[name] = canonical(
            await app.database.query(name, columns: columns[name]),
          );
        }
        expect(await app.database.query('sales'), hasLength(1));
        expect(
          await app.database.query(
            'quick_sale_requests',
            where: "status='prepared'",
          ),
          hasLength(1),
        );
        expect(
          await app.database.query(
            'quick_sales_accounts',
            where: "status='open'",
          ),
          hasLength(1),
        );
        await app.close();
        app = null;

        app = await AppDatabase.open(path: path);
        expect(await app.database.getVersion(), 34);
        for (final name in tables) {
          expect(
            canonical(
              await app.database.query(
                name,
                columns: columns[name],
                where: name == 'schema_migrations' ? 'version<=33' : null,
              ),
            ),
            before[name],
            reason: 'Preserve $name',
          );
        }
        for (final row in await app.database.query('quick_sales_lines')) {
          expect(row['discount_minor'], 0);
        }
        for (final row in await app.database.query('quick_sales_accounts')) {
          expect(row['discount_json'], isNull);
        }
        for (final table in [
          'admin_credentials',
          'discount_codes',
          'sale_discount_plans',
          'sale_discount_redemptions',
        ]) {
          expect(await app.database.query(table), isEmpty);
        }
        final discounts = SqliteDiscountsStore(app);
        expect(await discounts.hasPassword(), isFalse);
        expect(discounts.isUnlocked, isFalse);
        final health = await app.readHealth();
        expect(health['schemaChecksumVerified'], isTrue);
        expect(health['migrationChecksumVerified'], isTrue);
        expect(health['foreignKeyViolations'], 0);
        expect(health['integrityOk'], isTrue);
        final backups = await Directory(p.join(folder.path, 'backups'))
            .list()
            .where((e) => e is File && e.path.endsWith('.sqlite3'))
            .toList();
        expect(backups, hasLength(1));
        expect(backups.single.path, contains('.v33.'));
        final backup = await databaseFactoryFfi.openDatabase(
          backups.single.path,
          options: OpenDatabaseOptions(readOnly: true, singleInstance: false),
        );
        try {
          expect(await backup.getVersion(), 33);
          expect(
            await schemaChecksum(backup),
            migrations.last['schema_checksum'],
          );
          for (final name in tables) {
            expect(
              canonical(await backup.query(name, columns: columns[name])),
              before[name],
              reason: 'Backup $name',
            );
          }
          expect(await backup.rawQuery('PRAGMA foreign_key_check'), isEmpty);
          expect(
            (await backup.rawQuery(
              'PRAGMA integrity_check',
            )).single.values.single,
            'ok',
          );
        } finally {
          await backup.close();
        }

        final allTables = (await app.database.rawQuery(
          "SELECT name FROM sqlite_master WHERE type='table' AND substr(name,1,7)<>'sqlite_' ORDER BY name",
        )).map((r) => r['name'] as String).toList();
        final after = <String, String>{
          for (final name in allTables)
            name: canonical(await app.database.query(name)),
        };
        await app.close();
        app = null;
        app = await AppDatabase.open(path: path);
        for (final name in allTables) {
          expect(
            canonical(await app.database.query(name)),
            after[name],
            reason: 'Reopen $name',
          );
        }
        expect(
          await Directory(p.join(folder.path, 'backups')).list().length,
          1,
        );
        final reopenedSales = SqliteQuickSalesStore(app, synthetic: true);
        expect(
          (await reopenedSales.confirmPrepared(
            'old-paid-request',
          )).saleDocumentId,
          paidResult.saleDocumentId,
        );
        final recovered = await reopenedSales.confirmPrepared(
          'old-pending-request',
        );
        expect(recovered.totalMinor, 10000);
        expect(await app.database.query('sales'), hasLength(2));
        expect(await app.database.query('sale_discount_redemptions'), isEmpty);
      } finally {
        await app?.close();
        final resolved = await folder.resolveSymbolicLinks();
        if (!p.isWithin(p.normalize(tmpRoot), p.normalize(resolved))) {
          throw StateError('Unsafe cleanup');
        }
        await folder.delete(recursive: true);
      }
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
