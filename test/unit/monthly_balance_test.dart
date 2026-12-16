import 'package:flutter_test/flutter_test.dart';
import 'package:valinor_sanctum_2/features/reports/domain/monthly_balance.dart';
import 'package:valinor_sanctum_2/features/reports/domain/reports_store.dart';

void main() {
  test(
    'split credit, later collection, corrections and funding stay in their own month',
    () async {
      final nov = DateTime.utc(2026, 11, 15);
      final dec = DateTime.utc(2026, 12, 8);
      final builder = BalanceBuilder(DateTime.utc(2027, 1, 5));
      void entry(DateTime date, String type, int amount, {bool debt = false}) =>
          builder.journal(
            date,
            type,
            BigInt.from(amount),
            debt: debt,
            investment: !debt,
            cash: false,
          );
      entry(DateTime.utc(2026, 10, 29), 'investment_opening', -60000);
      entry(nov, 'sale', 12000, debt: true);
      entry(dec, 'debtor_collection', -12000, debt: true);
      entry(dec, 'investment_refund', 3000);
      entry(dec, 'debtor_loan', -9000);
      entry(dec, 'debtor_loan', 9000, debt: true);
      for (final value in [-250, 1250]) {
        builder.journal(
          nov,
          'stock_adjustment',
          BigInt.from(value),
          debt: false,
          investment: false,
          cash: false,
          stockAdjustment: true,
        );
      }
      ReportMovement move(
        String id,
        DateTime date,
        ReportMovementKind kind,
        int amount,
      ) => ReportMovement(
        id: id,
        documentId: id,
        occurredAtUtc: date,
        accountId: 'cash',
        accountName: 'Caja',
        kind: kind,
        concept: '',
        amountMinor: amount,
      );
      final report = ReportsSnapshot(
        period: ReportPeriod(start: balanceStart, end: builder.now),
        accounts: const [
          ReportAccount(
            id: 'cash',
            name: 'Caja',
            role: ReportAccountRole.cash,
            openingMinor: 0,
            closingMinor: 0,
          ),
        ],
        movements: [
          move('initial', nov, ReportMovementKind.opening, 50000),
          move('paid', nov, ReportMovementKind.saleReceipt, 4000),
          move('internal', nov, ReportMovementKind.transfer, -2000),
          move('purchase', nov, ReportMovementKind.purchasePayment, -9000),
          move('correction', nov, ReportMovementKind.purchaseCorrection, 2000),
          move('collection', dec, ReportMovementKind.debtorPayment, 12000),
          move('refund', dec, ReportMovementKind.investmentRefund, -3000),
        ],
        sales: [
          ReportSaleLine(
            id: 'line',
            documentId: 'ticket',
            saleLabel: 'Mesa',
            occurredAtUtc: nov,
            productId: 'p',
            productName: 'Producto',
            categoryId: 'a',
            categoryName: 'Artículo',
            quantity: 2,
            salesMinor: 16000,
            costMinor: 6000,
            cashMinor: 4000,
            transferMinor: 0,
            creditMinor: 12000,
            isEvent: false,
            discountMinor: 4000,
          ),
        ],
        transfers: const [],
        expenses: [
          for (final value in [-250, 1250])
            ReportExpense(
              documentId: 'stock-$value',
              occurredAtUtc: nov,
              reason: 'Ajuste',
              concept: 'Inventario',
              amountMinor: value,
              isEvent: false,
            ),
        ],
        debtChanges: const [],
        events: const [],
        debtOpeningMinor: null,
        debtClosingMinor: null,
        coverageStartUtc: null,
        openingBalancesKnown: false,
        warnings: const [],
      );
      await builder.finish(
        report,
        DateTime.utc(2026, 10, 28),
        (_, _) async => null,
      );
      final first = builder.months[monthOf(nov)]!,
          second = builder.months[monthOf(dec)]!;
      expect(first.salesByPayment, {'Efectivo': 4000, 'Deudas': 12000});
      expect(first.discounts, 4000);
      expect(first.expensesByType, {'Compras': 7000});
      expect(first.profit, 9000);
      expect(first.gross, 10000);
      expect(first.beforeAdjustment, 10000);
      expect(first.overhead, 0);
      expect(first.adjustment, -1000);
      expect(first.additions, 250);
      expect(first.removals, 1250);
      expect(first.flow, -3000);
      expect(first.debtEnd, 12000);
      expect(first.investmentEnd, 60000);
      expect(first.funding, 0);
      expect(second.debtStart, 12000);
      expect(second.debtEnd, 9000);
      expect(second.sales, isNull);
      expect(second.flow, 9000);
      expect(second.profit, 0);
      expect(second.selfFunded, 12000);
      expect(second.investmentEnd, 66000);
      expect(second.openingInvestment, 60000);
      expect(second.allFunding, 9000);
      expect(second.allRefunds, 3000);
      expect(second.totalOut, 0);
      expect(second.combined, isEmpty);
      expect(builder.months.values.last.flow, isNull);
      expect(builder.months.values.last.investmentStart, 66000);
    },
  );
}
