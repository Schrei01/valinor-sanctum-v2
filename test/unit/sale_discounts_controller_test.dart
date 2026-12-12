import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:valinor_sanctum_2/features/discounts/domain/discount_store.dart';
import 'package:valinor_sanctum_2/features/inventory/domain/inventory_store.dart';
import 'package:valinor_sanctum_2/features/quick_sales/application/quick_sales_controller.dart';
import 'package:valinor_sanctum_2/features/quick_sales/domain/quick_sales_store.dart';
import 'package:valinor_sanctum_2/features/quick_sales/domain/account_voucher.dart';
import 'package:valinor_sanctum_2/features/quick_sales/domain/account_payment_split.dart';
import '../support/fake_quick_sales_store.dart';
import '../support/fake_sales_discounts_store.dart';

void main() {
  late FakeQuickSalesStore sales;
  late FakeSalesDiscountsStore codes;
  late QuickSalesController controller;
  DiscountCode rule({
    DiscountKind kind = DiscountKind.percentage,
    int value = 20,
    bool active = true,
  }) => DiscountCode(
    id: 'offer',
    code: 'VALINOR',
    kind: kind,
    value: value,
    categoryIds: ['food'],
    isActive: active,
  );
  setUp(() async {
    sales = FakeQuickSalesStore();
    sales.products[0] = const CatalogProduct(
      id: 'water',
      name: 'Agua sintética',
      categoryId: 'food',
      listPriceMinor: 300000,
    );
    sales.products[1] = const CatalogProduct(
      id: 'snack',
      name: 'Snack sintético',
      categoryId: 'other',
      listPriceMinor: 200000,
    );
    codes = FakeSalesDiscountsStore()..codes.add(rule());
    controller = QuickSalesController(
      store: sales,
      discountsStore: codes,
      autosaveDelay: const Duration(days: 1),
    );
    await controller.load();
  });
  tearDown(() => controller.dispose());
  String filled({String product = 'water'}) {
    final id = controller.addAccount()!;
    final l = controller.accounts.firstWhere((a) => a.id == id).lines.first;
    controller.editLine(
      id,
      QuickSaleLine(
        id: l.id,
        productId: product,
        unitPriceMinor: product == 'water' ? 300000 : 200000,
        paymentOptionId: 'cash',
      ),
    );
    return id;
  }

  QuickSaleAccount current(String id) =>
      controller.accounts.firstWhere((a) => a.id == id);

  test(
    'eligible discount preserves PVP and persists with the draft on reopening',
    () async {
      final id = filled();
      expect(await controller.applyDiscount(id, ' valinor '), isTrue);
      expect(current(id).lines.single.unitPriceMinor, 300000);
      expect(current(id).lines.single.discountMinor, 60000);
      expect(controller.totalFor(current(id)), BigInt.from(240000));
      expect(controller.openAccountsTotal, BigInt.from(240000));
      expect(await controller.flush(id), isTrue);
      controller.dispose();
      controller = QuickSalesController(
        store: sales,
        discountsStore: codes,
        autosaveDelay: const Duration(days: 1),
      );
      await controller.load();
      expect(current(id).discount!.code, 'VALINOR');
      expect(current(id).lines.single.discountMinor, 60000);
      expect(sales.confirmedIds, isEmpty);
      expect(sales.stock.first.quantity, 20);
    },
  );

  test(
    'fixed discount affects eligible products only and recomputes after edits',
    () async {
      codes.codes[0] = rule(kind: DiscountKind.fixed, value: 100000);
      final id = filled();
      controller.addLine(id);
      final l = current(id).lines.last;
      controller.editLine(
        id,
        QuickSaleLine(
          id: l.id,
          productId: 'snack',
          unitPriceMinor: 200000,
          paymentOptionId: 'cash',
        ),
      );
      expect(await controller.applyDiscount(id, 'VALINOR'), isTrue);
      expect(current(id).lines.map((l) => l.discountMinor), [100000, 0]);
      expect(controller.totalFor(current(id)), BigInt.from(400000));
      controller.removeLine(id, current(id).lines.first.id);
      expect(accountDiscount(current(id)), BigInt.zero);
      expect(await controller.register(id), isFalse);
      expect(controller.errorFor(id), contains('productos elegibles'));
      controller.removeDiscount(id);
      expect(current(id).discount, isNull);
      expect(controller.totalFor(current(id)), BigInt.from(200000));
    },
  );

  test(
    'discount and membership voucher are rejected in both directions',
    () async {
      final id = filled();
      final l = current(id).lines.single;
      controller.editLine(
        id,
        QuickSaleLine(
          id: l.id,
          productId: l.productId,
          unitPriceMinor: l.unitPriceMinor,
          paymentOptionId: 'cash',
          useVoucher: true,
        ),
      );
      expect(await controller.applyDiscount(id, 'VALINOR'), isFalse);
      expect(controller.errorFor(id), contains('bono'));
      controller.editLine(id, l);
      expect(await controller.applyDiscount(id, 'VALINOR'), isTrue);
      controller.editLine(
        id,
        QuickSaleLine(
          id: l.id,
          productId: l.productId,
          unitPriceMinor: l.unitPriceMinor,
          paymentOptionId: 'cash',
          useVoucher: true,
        ),
      );
      expect(current(id).discount, isNotNull);
      expect(current(id).lines.single.useVoucher, isFalse);
      expect(controller.errorFor(id), contains('no se pueden combinar'));
    },
  );

  test(
    'payment splits use net amounts and changes require a new split',
    () async {
      final id = filled();
      controller.selectDebtor(id, 'Cliente sintético');
      expect(await controller.applyDiscount(id, 'VALINOR'), isTrue);
      expect(
        controller.divideAccount(id, [
          const QuickLinePaymentPart('cash', 200000),
          const QuickLinePaymentPart(QuickPaymentOption.creditId, 40000),
        ]),
        isTrue,
      );
      expect(accountPaymentTotals(current(id))['cash'], BigInt.from(200000));
      expect(controller.creditTotalFor(current(id)), BigInt.from(40000));
      expect(current(id).needsPaymentReview, isFalse);
      controller.removeDiscount(id);
      expect(current(id).needsPaymentReview, isTrue);
      expect(controller.totalFor(current(id)), BigInt.from(300000));
    },
  );

  test(
    '100 percent discount permits a zero payable account without a debtor',
    () async {
      codes.codes[0] = rule(value: 100);
      final id = filled();
      expect(await controller.applyDiscount(id, 'VALINOR'), isTrue);
      expect(current(id).accountPaymentOptionId, isNull);
      expect(controller.hasCreditFor(current(id)), isFalse);
      expect(await controller.register(id), isTrue);
      expect(sales.sales.single.result.totalMinor, 0);
      expect(sales.sales.single.result.discountMinor, 300000);
      expect(sales.balances['cash-account'], 0);
      expect(sales.stock.first.quantity, 19);
    },
  );

  test('inactive or ineligible codes leave an account unchanged', () async {
    codes.codes[0] = rule(active: false);
    final id = filled();
    expect(await controller.applyDiscount(id, 'VALINOR'), isFalse);
    expect(current(id).discount, isNull);
    codes.codes[0] = rule();
    final other = filled(product: 'snack');
    expect(await controller.applyDiscount(other, 'VALINOR'), isFalse);
    expect(current(other).discount, isNull);
    expect(controller.errorFor(other), contains('elegibles'));
  });

  test(
    'async code lookup uses current consumption and cannot mutate a removed account',
    () async {
      final id = filled();
      codes.gate = Completer<void>();
      final applying = controller.applyDiscount(id, 'VALINOR');
      final l = current(id).lines.single;
      controller.editLine(
        id,
        QuickSaleLine(
          id: l.id,
          productId: l.productId,
          quantityText: '2',
          unitPriceMinor: l.unitPriceMinor,
          paymentOptionId: 'cash',
        ),
      );
      codes.gate!.complete();
      expect(await applying, isTrue);
      expect(accountDiscount(current(id)), BigInt.from(120000));
      codes.gate = Completer<void>();
      final removed = controller.applyDiscount(id, 'VALINOR');
      expect(await controller.removeAccount(id), isTrue);
      codes.gate!.complete();
      expect(await removed, isFalse);
      expect(controller.accounts, isEmpty);
    },
  );

  test('registration waits for an in-flight discount lookup', () async {
    final id = filled();
    codes.gate = Completer<void>();
    final applying = controller.applyDiscount(id, 'VALINOR');
    expect(controller.isApplyingDiscount(id), isTrue);
    expect(await controller.register(id), isFalse);
    expect(controller.errorFor(id), contains('comprobarse el código'));
    expect(sales.preparedIds, isEmpty);
    expect(sales.confirmedIds, isEmpty);
    codes.gate!.complete();
    expect(await applying, isTrue);
    expect(controller.isApplyingDiscount(id), isFalse);
    expect(await controller.register(id), isTrue);
    expect(sales.sales.single.result.totalMinor, 240000);
    expect(sales.balances['cash-account'], 240000);
  });

  test(
    'allocation rounds once, remains exact and caps fixed amounts at eligible subtotal',
    () {
      final lines = [
        DiscountLine(id: 'a', categoryId: 'food', grossMinor: BigInt.from(3)),
        DiscountLine(id: 'b', categoryId: 'food', grossMinor: BigInt.from(3)),
        DiscountLine(
          id: 'c',
          categoryId: 'other',
          grossMinor: BigInt.from(100),
        ),
      ];
      expect(allocateDiscount(rule(value: 25), lines), {'a': 1, 'b': 1});
      expect(
        allocateDiscount(rule(kind: DiscountKind.fixed, value: 1000), lines),
        {'a': 3, 'b': 3},
      );
    },
  );
}
