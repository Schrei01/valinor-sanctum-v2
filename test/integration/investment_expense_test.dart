import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:valinor_sanctum_2/core/domain/money.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:valinor_sanctum_2/core/infrastructure/app_config.dart';
import 'package:valinor_sanctum_2/core/infrastructure/database/app_database.dart';
import 'package:valinor_sanctum_2/features/treasury/data/sqlite_treasury_operation_store.dart';
import 'package:valinor_sanctum_2/features/treasury/data/sqlite_treasury_store.dart';
import 'package:valinor_sanctum_2/features/treasury/domain/treasury_operation_store.dart';
import 'package:valinor_sanctum_2/features/reports/data/sqlite_reports_store.dart';
import 'package:valinor_sanctum_2/features/reports/domain/reports_store.dart';
import 'package:valinor_sanctum_2/features/stock_intake/data/sqlite_stock_intake_store.dart';
import 'package:valinor_sanctum_2/features/stock_intake/domain/stock_intake_store.dart';
import '../support/released_v15_fixture.dart';
import 'treasury_operation_store_test.dart' show createProfile;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase app;
  late SqliteTreasuryOperationStore store;
  final at = DateTime.utc(2026, 12, 2, 15);
  setUp(() async {
    app = await AppDatabase.open(path: inMemoryDatabasePath);
    await createProfile(app);
    store = SqliteTreasuryOperationStore(app, synthetic: true);
    await store.ensureDefaults();
  });
  tearDown(() => app.close());
  TreasuryOperationCommand expense(
    String id, {
    int amount = 150000,
    String reason = 'Arriendo',
    DateTime? date,
  }) => TreasuryOperationCommand(
    commandId: id,
    kind: TreasuryOperationKind.expense,
    sourceAccountId: 'investment',
    amountMinor: amount,
    reason: reason,
    note: 'Pago del propietario',
    occurredAtUtc: date ?? at,
  );

  for (final reason in TreasuryExpenseReasons.supported) {
    test(
      '$reason paid by owner adds investment and expense once without cash or inventory',
      () async {
        final before = await SqliteTreasuryStore(app).load();
        final c = expense('owner', reason: reason);
        await store.prepare(c);
        expect(
          (await store.load()).pendingOperations.single.sourceAccountName,
          'Inversión',
        );
        final result = await store.confirmPrepared(c.commandId);
        expect(
          (await store.confirmPrepared(c.commandId)).documentId,
          result.documentId,
        );
        final data = await SqliteTreasuryStore(app).load();
        expect(data.investmentMinor, before.investmentMinor + 150000);
        expect(data.cashMinor, before.cashMinor);
        expect(data.nequiMinor, before.nequiMinor);
        expect(data.totalAvailableMinor, before.totalAvailableMinor);
        expect(data.receivablesMinor, before.receivablesMinor);
        expect(
          data.movements.single.concept,
          'Gasto: $reason · Pago del propietario',
        );
        expect(data.movements.single.cashAccountId, 'investment');
        for (final t in [
          'inventory_movements',
          'purchases',
          'supplier_payments',
          'treasury_operations',
        ]) {
          expect(await app.database.query(t), isEmpty, reason: t);
        }
        final report = await SqliteReportsStore(app).load(
          ReportPeriod(
            start: DateTime.utc(2026, 12, 2),
            end: DateTime.utc(2026, 12, 2),
          ),
        );
        expect(report.operatingExpensesMinor, 150000);
        expect(report.expenses.single.reason, reason);
        expect(report.outflowTotals.totalMinor, 0);
        expect(report.salesMinor, 0);
        expect(
          await app.database.rawQuery('PRAGMA foreign_key_check'),
          isEmpty,
        );
      },
    );
  }
  test('invalid value and reason reject before preparing', () async {
    for (final c in [
      expense('zero', amount: 0),
      expense('negative', amount: -1),
      expense('reason', reason: 'Desconocido'),
    ]) {
      await expectLater(
        store.prepare(c),
        throwsA(isA<TreasuryValidationException>()),
      );
    }
    expect(await app.database.query('investment_expense_requests'), isEmpty);
  });
  test('competing requests cannot overflow the investment balance', () async {
    await store.prepare(
      expense('capacity', amount: Money.maxMinorUnits.toInt()),
    );
    await store.prepare(expense('extra', amount: 1));
    await store.confirmPrepared('capacity');
    await expectLater(
      store.confirmPrepared('extra'),
      throwsA(isA<TreasuryValidationException>()),
    );
    expect((await store.load()).investmentMinor, Money.maxMinorUnits.toInt());
    expect(await app.database.query('investment_expenses'), hasLength(1));
  });
  test(
    'SQL posting proof rejects cash substitution and rolls back the operation',
    () async {
      final cashLedger = (await app.database.query(
        'cash_accounts',
      )).first['ledger_account_id'];
      await store.prepare(expense('proof'));
      await app.database.execute(
        "CREATE TRIGGER corrupt_owner_expense AFTER INSERT ON journal_lines WHEN NEW.account_id='treasury:operating-expenses' BEGIN UPDATE journal_lines SET account_id='$cashLedger' WHERE id=NEW.id; END",
      );
      await expectLater(store.confirmPrepared('proof'), throwsA(anything));
      expect(await app.database.query('investment_expenses'), isEmpty);
      expect((await store.load()).investmentMinor, 0);
      expect((await SqliteTreasuryStore(app).load()).cashMinor, 0);
    },
  );
  test(
    'changing a prepared input or reusing an identifier is rejected',
    () async {
      await store.prepare(expense('reserved'));
      await expectLater(
        store.prepare(expense('reserved', amount: 1)),
        throwsA(isA<TreasuryValidationException>()),
      );
      final cash = (await store.load()).accounts.first.id;
      await expectLater(
        store.prepare(
          TreasuryOperationCommand(
            commandId: 'reserved',
            kind: TreasuryOperationKind.expense,
            sourceAccountId: cash,
            amountMinor: 1,
            reason: 'Aseo',
            occurredAtUtc: at,
          ),
        ),
        throwsA(anything),
      );
      await store.confirmPrepared('reserved');
      await expectLater(
        app.database.update('investment_expenses', {'amount_minor': 1}),
        throwsA(anything),
      );
      await expectLater(
        app.database.delete('investment_expenses'),
        throwsA(anything),
      );
      final entry = (await app.database.query(
        'journal_entries',
        where: "document_id='reserved:document'",
      )).single;
      await expectLater(
        app.database.delete(
          'journal_lines',
          where: 'entry_id=?',
          whereArgs: [entry['id']],
        ),
        throwsA(anything),
      );
    },
  );
  test('transaction failure rolls back money and remains retryable', () async {
    await store.prepare(expense('atomic'));
    await app.database.execute(
      "CREATE TRIGGER fail_owner_expense BEFORE INSERT ON journal_lines WHEN NEW.account_id='investment:owner-payable' BEGIN SELECT RAISE(ABORT,'test failure'); END",
    );
    await expectLater(store.confirmPrepared('atomic'), throwsA(anything));
    expect((await store.load()).investmentMinor, 0);
    expect(await app.database.query('investment_expenses'), isEmpty);
    expect((await store.load()).pendingOperations.single.status, 'prepared');
    await app.database.execute('DROP TRIGGER fail_owner_expense');
    await store.confirmPrepared('atomic');
    expect((await store.load()).investmentMinor, 150000);
  });
  test(
    'confirmation rechecks account availability and rejected request can be discarded',
    () async {
      await store.prepare(expense('inactive'));
      await app.database.update('ledger_accounts', {
        'is_active': 0,
      }, where: "id='treasury:operating-expenses'");
      await expectLater(
        store.confirmPrepared('inactive'),
        throwsA(isA<TreasuryValidationException>()),
      );
      expect((await store.load()).pendingOperations.single.status, 'rejected');
      await store.discardRejected('inactive');
      expect((await store.load()).pendingOperations, isEmpty);
      expect((await store.load()).investmentMinor, 0);
    },
  );
  test(
    'later investment movement invalidates older prepared expense',
    () async {
      await store.prepare(expense('older'));
      await store.prepare(
        expense('later', date: at.add(const Duration(minutes: 1))),
      );
      await store.confirmPrepared('later');
      await expectLater(
        store.confirmPrepared('older'),
        throwsA(isA<TreasuryValidationException>()),
      );
      expect((await store.load()).investmentMinor, 150000);
    },
  );
  test(
    'v32 migration preserves every old fact, verifies backup and recovers owner expense after reopening',
    () async {
      final folder = await Directory(
        p.join(AppConfig.repositoryRootPath, 'tmp'),
      ).createTemp('owner-expense-');
      final path = p.join(folder.path, 'sanctum2.sqlite3');
      AppDatabase? disk;
      try {
        disk = await AppDatabase.open(path: path);
        await createProfile(disk);
        var durable = SqliteTreasuryOperationStore(disk, synthetic: true);
        await durable.ensureDefaults();
        final cash = (await durable.load()).accounts.first.id;
        final intake = SqliteStockIntakeStore(disk, synthetic: true);
        await intake.ensureDefaults();
        await intake.recordOpeningBalance(
          CashOpeningCommand(
            commandId: 'opening',
            paymentOptionId: 'quick-default:EFECTIVO',
            amountMinor: 100000,
            occurredAtUtc: DateTime.utc(2026, 12, 1, 15),
          ),
        );
        await durable.prepare(
          TreasuryOperationCommand(
            commandId: 'prior-expense',
            kind: TreasuryOperationKind.expense,
            sourceAccountId: cash,
            amountMinor: 10000,
            reason: 'Agua',
            occurredAtUtc: at,
          ),
        );
        await durable.confirmPrepared('prior-expense');
        // Reconstruct only this disposable fixture, preserving its released facts.
        await disk.database.transaction(restoreReleasedV32ForFixture);
        await durable.prepare(
          TreasuryOperationCommand(
            commandId: 'prior-pending',
            kind: TreasuryOperationKind.expense,
            sourceAccountId: cash,
            amountMinor: 5000,
            reason: 'Aseo',
            occurredAtUtc: at,
          ),
        );
        final tables = await disk.database.rawQuery(
          "SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%'",
        );
        final rows = <String, List<String>>{};
        for (final table in tables) {
          final name = table['name'] as String;
          rows[name] = (await disk.database.query(
            name,
          )).map(jsonEncode).toList()..sort();
        }
        expect(cash, isNotEmpty);
        await disk.close();
        disk = null;
        disk = await AppDatabase.open(path: path);
        for (final entry in rows.entries) {
          final actual =
              (await disk.database.query(
                  entry.key,
                  where: entry.key == 'schema_migrations'
                      ? 'version<=32'
                      : null,
                )).map((row) {
                  if (entry.key != 'treasury_operations') {
                    return jsonEncode(row);
                  }
                  final original = Map<String, Object?>.from(row);
                  expect(original.remove('fee_minor'), 0);
                  return jsonEncode(original);
                }).toList()
                ..sort();
          expect(actual, entry.value, reason: entry.key);
        }
        final backups = folder
            .listSync(recursive: true)
            .whereType<File>()
            .where(
              (f) => f.path.contains('backup') && f.path.endsWith('.sqlite3'),
            )
            .toList();
        expect(backups, hasLength(1));
        final backup = await databaseFactoryFfi.openDatabase(
          backups.single.path,
          options: OpenDatabaseOptions(readOnly: true, singleInstance: false),
        );
        expect(await backup.getVersion(), 32);
        await backup.close();
        durable = SqliteTreasuryOperationStore(disk, synthetic: true);
        await durable.prepare(expense('reopen'));
        await disk.close();
        disk = null;
        disk = await AppDatabase.open(path: path);
        durable = SqliteTreasuryOperationStore(disk, synthetic: true);
        expect(
          (await durable.load()).pendingOperations
              .singleWhere((r) => r.command.commandId == 'reopen')
              .command
              .reason,
          'Arriendo',
        );
        final result = await durable.confirmPrepared('reopen');
        await disk.close();
        disk = null;
        disk = await AppDatabase.open(path: path);
        durable = SqliteTreasuryOperationStore(disk, synthetic: true);
        expect(
          (await durable.confirmPrepared('reopen')).documentId,
          result.documentId,
        );
        expect((await durable.load()).investmentMinor, 150000);
        expect((await SqliteTreasuryStore(disk).load()).cashMinor, 90000);
        expect(
          (await durable.load()).pendingOperations.single.command.commandId,
          'prior-pending',
        );
      } finally {
        await disk?.close();
        if (p.isWithin(
          p.join(AppConfig.repositoryRootPath, 'tmp'),
          folder.path,
        )) {
          await folder.delete(recursive: true);
        }
      }
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
