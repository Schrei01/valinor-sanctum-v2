import 'package:flutter_test/flutter_test.dart';
import 'package:valinor_sanctum_2/features/debtors/domain/credit_policy.dart';

void main() {
  CreditStatus evaluate(int initial, List<int> movements, {DateTime? now}) =>
      CreditPolicy.evaluate(
        initialMinor: initial,
        limitMinor: 250000,
        movements: movements.map(
          (n) => CreditMovement(n, DateTime.utc(2026, 12, 1, 16)),
        ),
        nowUtc: now ?? DateTime.utc(2026, 12, 1, 16),
      );
  test('one purchase may cross the limit; next debt is blocked', () {
    expect(evaluate(240000, []).blocked, isFalse);
    expect(evaluate(240000, [20000]).blocked, isTrue);
  });
  test('exact limit blocks; partial repayments do not restore credit', () {
    expect(evaluate(240000, [10000]).limitReached, isTrue);
    expect(evaluate(240000, [20000, -259999]).blocked, isTrue);
  });
  test('zero clears limit latch and a new debt starts a new cycle', () {
    expect(evaluate(260000, [-260000]).blocked, isFalse);
    expect(evaluate(260000, [-260000, 1000]).blocked, isFalse);
  });
  test('existing debt starts Dec 1 and expires at Jan 15 midnight Bogota', () {
    expect(
      evaluate(1000, [], now: DateTime.utc(2027, 1, 15, 4, 59, 59)).overdue,
      isFalse,
    );
    expect(
      evaluate(1000, [], now: DateTime.utc(2027, 1, 15, 5)).overdue,
      isTrue,
    );
  });
  test('repayment and new fiado do not reset 45 day cycle', () {
    final status = evaluate(10000, [
      -9000,
      2000,
    ], now: DateTime.utc(2027, 1, 15, 5));
    expect(status.startedOn, DateTime.utc(2026, 12, 1));
    expect(status.overdue, isTrue);
  });
  test('zero resets overdue and new cycle uses recording day in Bogota', () {
    final status = CreditPolicy.evaluate(
      initialMinor: 10000,
      limitMinor: 250000,
      movements: [
        CreditMovement(-10000, DateTime.utc(2027, 1, 16, 15)),
        CreditMovement(1000, DateTime.utc(2027, 1, 18, 2)),
      ],
      nowUtc: DateTime.utc(2027, 1, 18, 3),
    );
    expect(status.startedOn, DateTime.utc(2027, 1, 17));
    expect(status.blocked, isFalse);
  });
  test('popup explains both causes', () {
    final message = CreditBlock(
      'Persona',
      evaluate(250000, [], now: DateTime.utc(2027, 1, 15, 5)),
    ).message;
    expect(message, contains('250.000'));
    expect(message, contains('45 días'));
    expect(message, contains('toda su deuda'));
  });
}
