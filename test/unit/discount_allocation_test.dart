import 'package:flutter_test/flutter_test.dart';
import 'package:valinor_sanctum_2/features/discounts/domain/discount_store.dart';

void main() {
  DiscountCode rule(DiscountKind kind, int value) => DiscountCode(
    id: 'offer',
    code: 'VALINOR',
    kind: kind,
    value: value,
    categoryIds: const ['food'],
  );
  DiscountLine line(String id, String category, int amount) => DiscountLine(
    id: id,
    categoryId: category,
    grossMinor: BigInt.from(amount),
  );

  test(
    'percentage applies to eligible categories and rounds the account once',
    () {
      final amounts = allocateDiscount(rule(DiscountKind.percentage, 15), [
        line('a', 'food', 105),
        line('b', 'food', 105),
        line('c', 'event', 1000),
      ]);
      expect(amounts, {'a': 16, 'b': 16});
    },
  );
  test('fixed discount allocates exact pesos with deterministic residual', () {
    expect(
      allocateDiscount(rule(DiscountKind.fixed, 1000), [
        line('a', 'food', 1000),
        line('b', 'food', 2000),
        line('c', 'food', 3000),
      ]),
      {'a': 167, 'b': 333, 'c': 500},
    );
  });
  test(
    'fixed amount and full percentage never exceed eligible consumption',
    () {
      final lines = [
        line('a', 'food', 20),
        line('b', 'food', 30),
        line('c', 'event', 200),
      ];
      for (final discount in [
        rule(DiscountKind.fixed, 5000),
        rule(DiscountKind.percentage, 100),
      ]) {
        expect(allocateDiscount(discount, lines), {'a': 20, 'b': 30});
      }
    },
  );
  test(
    'no eligible products yields no discount without affecting excluded lines',
    () {
      expect(
        allocateDiscount(rule(DiscountKind.fixed, 100), [
          line('a', 'event', 1000),
        ]),
        isEmpty,
      );
    },
  );
  test('large totals retain integer precision', () {
    final amounts = allocateDiscount(rule(DiscountKind.percentage, 33), [
      line('a', 'food', 9007199254740991),
      line('b', 'food', 7),
    ]);
    expect(
      amounts.values.fold(BigInt.zero, (s, n) => s + BigInt.from(n)),
      (BigInt.from(9007199254740998) * BigInt.from(33) + BigInt.from(50)) ~/
          BigInt.from(100),
    );
  });
  test('invalid percentages are rejected', () {
    expect(
      () => allocateDiscount(rule(DiscountKind.percentage, 101), [
        line('a', 'food', 100),
      ]),
      throwsA(isA<DiscountException>()),
    );
  });
  test('exclusive expiry and maximum uses are enforced by availability', () {
    final start = DateTime.utc(2026, 12, 12), end = DateTime.utc(2026, 12, 13);
    final code = DiscountCode(
      id: 'offer',
      code: 'VALINOR',
      kind: DiscountKind.fixed,
      value: 100,
      categoryIds: const ['food'],
      startsAtUtc: start,
      endsAtUtc: end,
      maxUses: 2,
      usedCount: 1,
    );
    expect(
      code.availableAt(start.subtract(const Duration(microseconds: 1))),
      isFalse,
    );
    expect(code.availableAt(start), isTrue);
    expect(code.availableAt(end), isFalse);
    expect(
      DiscountCode.fromJson({
        ...code.toJson(),
        'usedCount': 2,
      }).availableAt(start),
      isFalse,
    );
  });
}
