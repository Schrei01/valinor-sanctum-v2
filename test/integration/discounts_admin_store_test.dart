import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:valinor_sanctum_2/core/infrastructure/database/app_database.dart';
import 'package:valinor_sanctum_2/features/discounts/data/sqlite_discounts_store.dart';
import 'package:valinor_sanctum_2/features/discounts/domain/discount_store.dart';
import 'package:valinor_sanctum_2/features/discounts/domain/password_digest.dart';
import 'quick_sales_store_test.dart' show fixture;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const password = 'Mi contraseña de prueba 2026';
  const replacement = 'Otra contraseña de prueba 2027';
  late AppDatabase app;
  late SqliteDiscountsStore store;
  var now = DateTime.utc(2026, 12, 12, 17);

  setUp(() async {
    now = DateTime.utc(2026, 12, 12, 17);
    app = await AppDatabase.open(path: inMemoryDatabasePath);
    await fixture(app, moneyScale: 0);
    await app.database.insert('categories', {
      'id': 'category',
      'name': 'Categoría de prueba',
      'is_active': 1,
    });
    store = SqliteDiscountsStore(app, clock: () => now);
  });
  tearDown(() => app.close());

  DiscountCode rule({
    String id = 'rule',
    String code = 'ELFICO10',
    int value = 10,
    List<String> categories = const ['category'],
    DateTime? starts,
    DateTime? ends,
    int? maxUses,
  }) => DiscountCode(
    id: id,
    code: code,
    kind: DiscountKind.percentage,
    value: value,
    categoryIds: categories,
    startsAtUtc: starts,
    endsAtUtc: ends,
    maxUses: maxUses,
  );

  test(
    'local setup, lock, password replacement and in-flight unlock never bypass access',
    () async {
      expect(await store.hasPassword(), isFalse);
      await expectLater(store.loadCodes(), throwsA(isA<DiscountException>()));
      await expectLater(
        store.createCode(rule()),
        throwsA(isA<DiscountException>()),
      );
      await store.createPassword(password);
      expect(store.isUnlocked, isTrue);
      final row = (await app.database.query('admin_credentials')).single;
      expect(row['algorithm'], PasswordDigest.format);
      expect(row['iterations'], PasswordDigest.workFactor);
      expect(row['salt_hex'], matches(RegExp(r'^[0-9a-f]{64}$')));
      expect(row['hash_hex'], matches(RegExp(r'^[0-9a-f]{64}$')));
      expect(row.values, isNot(contains(password)));
      final firstHash = row['hash_hex'];
      store.lock();
      expect(store.isUnlocked, isFalse);
      await expectLater(
        store.loadCategories(),
        throwsA(isA<DiscountException>()),
      );
      expect(await store.unlock('incorrecta'), isFalse);
      expect(await store.unlock(password), isTrue);
      await store.changePassword(password, replacement);
      expect(store.isUnlocked, isTrue);
      final changed = (await app.database.query('admin_credentials')).single;
      expect(changed['revision'], 2);
      expect(changed['hash_hex'], isNot(firstHash));
      expect(changed['salt_hex'], isNot(row['salt_hex']));
      store.lock();
      expect(await store.unlock(password), isFalse);
      final unlocking = store.unlock(replacement);
      store.lock();
      expect(await unlocking, isFalse);
      expect(store.isUnlocked, isFalse);
      expect(await store.unlock(replacement), isTrue);
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    'codes require administration while cashier lookup preserves rules and revisions',
    () async {
      await store.createPassword(password);
      expect(
        (await store.loadCategories()).map((c) => c.id),
        contains('category'),
      );
      await store.createCode(
        rule(
          code: '  elfico10  ',
          starts: now,
          ends: now.add(const Duration(days: 1)),
          maxUses: 2,
        ),
      );
      final created = (await store.loadCodes()).single;
      expect(created.code, 'ELFICO10');
      expect(created.usedCount, 0);
      expect(created.maxUses, 2);
      for (final invalid in [
        rule(id: 'duplicate', code: 'elfico10'),
        rule(id: 'bad', code: 'BAD PERCENT', value: 101),
        rule(id: 'no-category', code: 'NOCATEGORY', categories: []),
        rule(id: 'missing-category', code: 'MISSING', categories: ['unknown']),
        rule(id: 'bad-date', code: 'BADDATE', starts: now, ends: now),
        rule(id: 'bad-uses', code: 'BADUSES', maxUses: 0),
      ]) {
        await expectLater(
          store.createCode(invalid),
          throwsA(isA<DiscountException>()),
        );
      }
      expect(await app.database.query('discount_codes'), hasLength(1));
      store.lock();
      expect((await store.findCode('elfico10')).id, 'rule');
      await expectLater(
        store.setActive('rule', 1, false),
        throwsA(isA<DiscountException>()),
      );
      expect(await store.unlock(password), isTrue);
      await store.setActive('rule', 1, false);
      await expectLater(
        store.findCode('ELFICO10'),
        throwsA(isA<DiscountException>()),
      );
      await expectLater(
        store.setActive('rule', 1, true),
        throwsA(isA<DiscountException>()),
      );
      await store.setActive('rule', 2, true);
      now = now.add(const Duration(days: 1));
      await expectLater(
        store.findCode('ELFICO10'),
        throwsA(isA<DiscountException>()),
      );
      expect((await store.loadCodes()).single.revision, 3);
      expect((await store.loadCodes()).single.usedCount, 0);
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  test(
    'failed login cooldown survives navigating away in the same session',
    () async {
      await store.createPassword(password);
      store.lock();
      for (var i = 0; i < 3; i++) {
        expect(await store.unlock('incorrecta'), isFalse);
      }
      store.lock();
      await expectLater(
        store.unlock(password),
        throwsA(isA<DiscountException>()),
      );
      now = now.add(const Duration(seconds: 31));
      expect(await store.unlock(password), isTrue);
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
