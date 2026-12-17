import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:valinor_sanctum_2/core/infrastructure/database/app_database.dart';
import 'package:valinor_sanctum_2/core/infrastructure/app_config.dart';
import 'package:valinor_sanctum_2/features/debtors/data/sqlite_debtors_store.dart';
import 'package:valinor_sanctum_2/features/debtors/data/sqlite_credit_policy.dart';
import 'package:valinor_sanctum_2/features/debtors/domain/debtors_store.dart';
import 'package:valinor_sanctum_2/features/quick_sales/data/sqlite_quick_sales_store.dart';
import 'package:valinor_sanctum_2/features/quick_sales/domain/quick_sales_store.dart';
import 'package:valinor_sanctum_2/features/memberships/data/sqlite_membership_store.dart';
import 'package:valinor_sanctum_2/features/quick_sales/application/quick_sales_controller.dart';
import 'package:valinor_sanctum_2/features/collections/data/sqlite_collections_store.dart';
import 'package:valinor_sanctum_2/features/collections/domain/collections_store.dart';
import 'quick_sales_store_test.dart' show fixture;
import '../support/register_debtor.dart';
import '../support/released_v15_fixture.dart' show restoreReleasedV30ForFixture;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase app;
  late SqliteDebtorsStore debtors;
  late SqliteQuickSalesStore sales;
  late String person;
  var serial = 0;
  final at = DateTime.now().toUtc();
  setUp(() async {
    app = await AppDatabase.open(path: inMemoryDatabasePath);
    await fixture(app, moneyScale: 0);
    sales = SqliteQuickSalesStore(app, synthetic: true);
    await sales.ensureDefaults();
    debtors = SqliteDebtorsStore(app, synthetic: true);
    person = await registerDebtor(app, 'Persona de prueba');
  });
  tearDown(() => app.close());

  Future<void> loan(int amount, {String? id}) async {
    final command = id ?? 'loan-${serial++}';
    await debtors.prepare(
      DebtorCommand(
        commandId: command,
        kind: 'loan',
        debtorId: person,
        amountMinor: amount,
        paymentOptionId: 'investment',
        occurredAtUtc: at,
      ),
    );
    await debtors.confirm(command);
  }

  Future<void> pay(int amount) async {
    final id = 'pay-${serial++}';
    await debtors.prepare(
      DebtorCommand(
        commandId: id,
        kind: 'payment',
        debtorId: person,
        amountMinor: amount,
        paymentOptionId: 'quick-default:EFECTIVO',
        occurredAtUtc: at,
      ),
    );
    await debtors.confirm(id);
  }

  test(
    'deadline matches credit block, survives a partial payment and clears at zero',
    () async {
      await loan(1000);
      final end = (await SqliteCreditPolicy.load(
        app.database,
        person,
      )).deadline!;
      final today = end
          .subtract(const Duration(days: 15))
          .add(const Duration(hours: 5));
      expect(
        (await sales.load()).debtors.single.deadlineNotice(today),
        contains('15 días'),
      );
      await pay(400);
      expect((await debtors.load()).debtors.single.creditDeadline, end);
      await pay(600);
      expect((await sales.load()).debtors.single.creditDeadline, isNull);
      expect((await debtors.load()).debtors.single.creditDeadline, isNull);
    },
  );
  Future<QuickSaleAccount> cart({
    int price = 20000,
    String payment = QuickPaymentOption.creditId,
    List<QuickLinePaymentPart>? parts,
    String product = 'product',
  }) async {
    final id = 'account-${serial++}';
    return sales.saveAccount(
      SaveQuickSaleAccount(
        id: id,
        label: id,
        customerName: 'Persona de prueba',
        debtorId: person,
        expectedRevision: 0,
        lines: [
          QuickSaleLine(
            id: 'line-$id',
            productId: product,
            unitPriceMinor: price,
            paymentOptionId: parts == null ? payment : null,
            paymentParts: parts ?? const [],
          ),
        ],
      ),
    );
  }

  Future<PreparedQuickSale> prepare(QuickSaleAccount account, String id) =>
      sales.prepareSale(
        commandId: id,
        accountId: account.id,
        expectedRevision: account.revision,
        occurredAtUtc: at,
      );
  Future<void> sell(QuickSaleAccount account) async {
    final id = 'sale-${serial++}';
    await prepare(account, id);
    await sales.confirmPrepared(id);
  }

  Future<Map<String, int>> counts() async => {
    for (final table in [
      'sales',
      'inventory_movements',
      'journal_lines',
      'command_log',
      'debtor_loans',
    ])
      table:
          (await app.database.rawQuery(
                'SELECT count(*) n FROM $table',
              )).single['n']
              as int,
  };
  final blockedSale = isA<QuickSalesValidationException>().having(
    (e) => e.creditBlock,
    'credit block',
    isNotNull,
  );
  final blockedLoan = isA<DebtorsValidationException>().having(
    (e) => e.creditBlock,
    'credit block',
    isNotNull,
  );

  test(
    'crossing sale allowed; next rejected atomically; partial abono stays blocked; zero resets',
    () async {
      await loan(240000);
      await sell(await cart());
      expect((await debtors.load()).debtors.single.balanceMinor, 260000);
      final next = await cart();
      final before = await counts();
      await expectLater(prepare(next, 'blocked'), throwsA(blockedSale));
      expect(await counts(), before);
      expect((await sales.load()).accounts.single.status, 'open');
      await pay(259000);
      await expectLater(prepare(next, 'still-blocked'), throwsA(blockedSale));
      await pay(1000);
      await sell(next);
      expect((await debtors.load()).debtors.single.balanceMinor, 20000);
    },
  );
  test(
    'two prepared accounts recheck at confirm; retry successful sale is idempotent',
    () async {
      await loan(240000);
      final a = await cart(), b = await cart();
      await prepare(a, 'first');
      await prepare(b, 'second');
      await sales.confirmPrepared('first');
      final before = await counts();
      await sales.confirmPrepared('first');
      expect(await counts(), before);
      await expectLater(sales.confirmPrepared('second'), throwsA(blockedSale));
      expect(await counts(), before);
      expect((await sales.load()).accounts.single.status, 'prepared');
      await sales.discardRejected('second');
      expect((await sales.load()).accounts.single.status, 'open');
    },
  );
  test(
    'blocked person can pay cash; paid part never latches gross receipt amount',
    () async {
      await loan(240000);
      await sell(await cart(price: 100000, payment: 'quick-default:EFECTIVO'));
      expect(
        (await SqliteCreditPolicy.load(app.database, person)).blocked,
        isFalse,
      );
      await sell(
        await cart(
          price: 100000,
          parts: const [
            QuickLinePaymentPart('quick-default:EFECTIVO', 95000),
            QuickLinePaymentPart(QuickPaymentOption.creditId, 5000),
          ],
        ),
      );
      expect(
        (await SqliteCreditPolicy.load(app.database, person)).balanceMinor,
        245000,
      );
      expect(
        (await SqliteCreditPolicy.load(app.database, person)).blocked,
        isFalse,
      );
    },
  );
  test(
    'exact limit and loans block until zero; manual active toggle cannot bypass',
    () async {
      await loan(250000, id: 'crossing');
      final before = await counts();
      await debtors.confirm('crossing');
      expect(await counts(), before);
      await expectLater(loan(1000), throwsA(blockedLoan));
      await debtors.setActive(person, false);
      await debtors.setActive(person, true);
      await pay(249999);
      await expectLater(loan(1000), throwsA(blockedLoan));
      await pay(1);
      await loan(1000);
      expect(
        (await SqliteCreditPolicy.load(app.database, person)).blocked,
        isFalse,
      );
    },
  );
  test(
    'membership voucher never counts as new debt or falsely triggers the cap',
    () async {
      await sales.ensureBulkProducts();
      final members = SqliteMembershipStore(app, synthetic: true);
      await members.savePerson(
        commandId: 'member-profile',
        personId: person,
        name: 'Persona de prueba',
        email: '',
      );
      await sell(
        await cart(
          price: 109000,
          product: SqliteMembershipStore.productId,
          payment: 'quick-default:EFECTIVO',
        ),
      );
      await loan(240000);
      final controller = QuickSalesController(
        store: sales,
        autosaveDelay: const Duration(days: 1),
      );
      addTearDown(controller.dispose);
      await controller.load();
      final id = controller.addAccount()!;
      controller.selectDebtor(id, person);
      final line = controller.accounts
          .singleWhere((a) => a.id == id)
          .lines
          .single;
      controller.editLine(
        id,
        QuickSaleLine(
          id: line.id,
          productId: 'product',
          unitPriceMinor: 35000,
          paymentOptionId: QuickPaymentOption.creditId,
          useVoucher: true,
        ),
      );
      controller.selectAccountPayment(id, QuickPaymentOption.creditId);
      expect(
        await controller.register(id),
        isTrue,
        reason: controller.errorFor(id),
      );
      final status = await SqliteCreditPolicy.load(app.database, person);
      expect(status.balanceMinor, 245000);
      expect(status.blocked, isFalse);
    },
  );
  test(
    'age blocks sales, split payment, membership and loan; cash and abonos work',
    () async {
      await loan(1000);
      final start = (await SqliteCreditPolicy.load(
        app.database,
        person,
      )).startedOn!;
      final expired = start.add(const Duration(days: 45, hours: 5));
      sales = SqliteQuickSalesStore(
        app,
        synthetic: true,
        creditClock: () => expired,
      );
      debtors = SqliteDebtorsStore(
        app,
        synthetic: true,
        creditClock: () => expired,
      );
      await sales.ensureBulkProducts();
      await SqliteMembershipStore(app, synthetic: true).savePerson(
        commandId: 'expired-member-profile',
        personId: person,
        name: 'Persona de prueba',
        email: '',
      );
      for (final account in [
        await cart(),
        await cart(
          parts: const [
            QuickLinePaymentPart('quick-default:EFECTIVO', 10000),
            QuickLinePaymentPart(QuickPaymentOption.creditId, 10000),
          ],
        ),
        await cart(price: 109000, product: SqliteMembershipStore.productId),
      ]) {
        await expectLater(
          prepare(account, 'old-${serial++}'),
          throwsA(blockedSale),
        );
      }
      await expectLater(loan(1000), throwsA(blockedLoan));
      await sell(await cart(payment: 'quick-default:NEQUI'));
      await pay(1000);
      sales = SqliteQuickSalesStore(app, synthetic: true);
      await sell(await cart());
      expect((await debtors.load()).debtors.single.balanceMinor, 20000);
    },
  );
  test(
    'prepared loan rechecks a later limit crossing before confirm',
    () async {
      await debtors.prepare(
        DebtorCommand(
          commandId: 'pending-loan',
          kind: 'loan',
          debtorId: person,
          amountMinor: 1000,
          paymentOptionId: 'investment',
          occurredAtUtc: at,
        ),
      );
      await loan(250000);
      final before = await counts();
      await expectLater(debtors.confirm('pending-loan'), throwsA(blockedLoan));
      expect(await counts(), before);
    },
  );
  test('legacy collection API clears the same cycle', () async {
    await sell(await cart(price: 250000));
    final charge = (await debtors.load()).charges.single;
    final collections = SqliteCollectionsStore(app, synthetic: true);
    final option = (await sales.load()).paymentOptions.firstWhere(
      (o) => o.id == 'quick-default:NEQUI',
    );
    await collections.prepareCollection(
      CollectionCommand(
        commandId: 'legacy-pay',
        receivableId: charge.receivableId,
        occurredAtUtc: at,
        parts: [
          CollectionPartInput(
            cashAccountId: option.cashAccountId,
            paymentMethodId: option.paymentMethodId,
            amountMinor: 250000,
          ),
        ],
      ),
    );
    await collections.confirmPrepared('legacy-pay');
    expect(
      (await SqliteCreditPolicy.load(app.database, person)).blocked,
      isFalse,
    );
    await loan(1000);
  });
  test(
    'v30 migration seeds existing balances on Dec 1, preserves history and backup',
    () async {
      await loan(260000);
      final folder = await Directory(
        p.join(AppConfig.repositoryRootPath, 'tmp'),
      ).createTemp('credit-migration-');
      final path = p.join(folder.path, 'sanctum2.sqlite3');
      await restoreReleasedV30ForFixture(app.database);
      await app.database.execute('VACUUM INTO ?', [path]);
      AppDatabase? migrated;
      try {
        final names = (await app.database.rawQuery(
          "SELECT name FROM sqlite_master WHERE type='table' AND name<>'schema_migrations' AND name NOT LIKE 'sqlite_%'",
        )).map((r) => r['name'] as String);
        final before = <String, List<Map<String, Object?>>>{
          for (final name in names) name: await app.database.query(name),
        };
        migrated = await AppDatabase.open(path: path);
        for (final table in before.entries) {
          expect(
            await migrated.database.query(
              table.key,
              columns: table.value.isEmpty
                  ? null
                  : table.value.first.keys.toList(),
            ),
            table.value,
            reason: table.key,
          );
        }
        final status = await SqliteCreditPolicy.load(
          migrated.database,
          person,
          nowUtc: DateTime.utc(2027, 1, 15, 5),
        );
        expect(status.balanceMinor, 260000);
        expect(status.limitReached, isTrue);
        expect(status.startedOn, DateTime.utc(2026, 12, 1));
        expect(status.overdue, isTrue);
        expect(await migrated.database.rawQuery('PRAGMA integrity_check'), [
          {'integrity_check': 'ok'},
        ]);
        expect(
          await migrated.database.rawQuery('PRAGMA foreign_key_check'),
          isEmpty,
        );
        expect(
          folder
              .listSync(recursive: true)
              .whereType<File>()
              .where((f) => f.path.contains('backup')),
          isNotEmpty,
        );
        await migrated.close();
        migrated = null;
        migrated = await AppDatabase.open(path: path);
        expect(
          (await SqliteCreditPolicy.load(
            migrated.database,
            person,
          )).limitReached,
          isTrue,
        );
        final writer = SqliteDebtorsStore(migrated, synthetic: true);
        await writer.prepare(
          DebtorCommand(
            commandId: 'baseline-partial',
            kind: 'payment',
            debtorId: person,
            amountMinor: 259999,
            paymentOptionId: 'quick-default:EFECTIVO',
            occurredAtUtc: at,
          ),
        );
        await writer.confirm('baseline-partial');
        expect(
          (await SqliteCreditPolicy.load(
            migrated.database,
            person,
          )).balanceMinor,
          1,
        );
        expect(
          (await SqliteCreditPolicy.load(migrated.database, person)).blocked,
          isTrue,
        );
        await migrated.close();
        migrated = null;
        migrated = await AppDatabase.open(path: path);
        expect(
          (await SqliteCreditPolicy.load(migrated.database, person)).blocked,
          isTrue,
        );
      } finally {
        await migrated?.close();
      }
    },
  );
}
