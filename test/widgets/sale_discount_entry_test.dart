import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:valinor_sanctum_2/features/discounts/domain/discount_store.dart';
import 'package:valinor_sanctum_2/features/inventory/domain/inventory_store.dart';
import 'package:valinor_sanctum_2/features/memberships/domain/membership.dart';
import 'package:valinor_sanctum_2/features/quick_sales/application/quick_sales_controller.dart';
import 'package:valinor_sanctum_2/features/quick_sales/domain/quick_sales_store.dart';
import 'package:valinor_sanctum_2/features/quick_sales/presentation/quick_sales_page.dart';
import 'package:valinor_sanctum_2/features/workspace/domain/business_profile.dart';
import '../support/fake_quick_sales_store.dart';
import '../support/fake_sales_discounts_store.dart';

void main() {
  for (final width in [500.0, 1200.0]) {
    testWidgets(
      'cashier applies and removes a code while membership voucher is disabled at $width',
      (tester) async {
        await tester.binding.setSurfaceSize(Size(width, 1300));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final sales = FakeQuickSalesStore();
        sales.products[0] = const CatalogProduct(
          id: 'water',
          name: 'Agua sintética',
          categoryId: 'food',
          listPriceMinor: 300000,
        );
        final today = membershipDay(DateTime.now().toUtc());
        sales.memberships.add(
          Membership(
            personId: 'Cliente sintético',
            name: 'Cliente sintético',
            email: '',
            periodId: 'period',
            starts: today,
            ends: membershipNextMonth(today),
            voucherGrantedMinor: 30000,
          ),
        );
        final codes = FakeSalesDiscountsStore()
          ..codes.add(
            DiscountCode(
              id: 'discount',
              code: 'VALINOR',
              kind: DiscountKind.percentage,
              value: 20,
              categoryIds: ['food'],
            ),
          );
        final controller = QuickSalesController(
          store: sales,
          discountsStore: codes,
          autosaveDelay: const Duration(days: 1),
        );
        var disposed = false;
        addTearDown(() {
          if (!disposed) controller.dispose();
        });
        await controller.load();
        final id = controller.addAccount()!;
        final line = controller.accounts.single.lines.single;
        controller.editLine(
          id,
          QuickSaleLine(
            id: line.id,
            productId: 'water',
            unitPriceMinor: 300000,
            paymentOptionId: 'cash',
          ),
        );
        controller.selectDebtor(id, 'Cliente sintético');
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: QuickSalesPage(
                  controller: controller,
                  profile: BusinessProfile(
                    profileId: 'test',
                    businessName: 'Valinor sintético',
                    currencyCode: 'COP',
                    moneyScale: 0,
                    timezone: 'America/Bogota',
                    createdAtUtc: DateTime.utc(2026),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final field = find.byKey(ValueKey('quick-discount-code-$id'));
        await tester.ensureVisible(field);
        await tester.enterText(field, 'VALINOR');
        await tester.tap(find.byKey(ValueKey('quick-apply-discount-$id')));
        await tester.pumpAndSettle();
        expect(controller.accounts.single.discount!.code, 'VALINOR');
        expect(
          find.byKey(ValueKey('quick-discount-summary-$id')),
          findsOneWidget,
        );
        final checkbox = tester.widget<CheckboxListTile>(
          find.byKey(ValueKey('membership-voucher-${line.id}')),
        );
        expect(checkbox.onChanged, isNull);
        expect(
          find.text('Quita el código de descuento para usar el bono.'),
          findsOneWidget,
        );
        final total = find.byKey(ValueKey('quick-total-$id'));
        expect(tester.widget<Text>(total).data, contains('240.000'));
        expect(find.byKey(ValueKey('quick-register-$id')), findsOneWidget);
        expect(sales.confirmedIds, isEmpty);
        await tester.ensureVisible(
          find.byKey(ValueKey('quick-remove-discount-$id')),
        );
        await tester.tap(find.byKey(ValueKey('quick-remove-discount-$id')));
        await tester.pumpAndSettle();
        expect(controller.accounts.single.discount, isNull);
        expect(
          tester
              .widget<CheckboxListTile>(
                find.byKey(ValueKey('membership-voucher-${line.id}')),
              )
              .onChanged,
          isNotNull,
        );
        expect(tester.takeException(), isNull);
        controller.dispose();
        disposed = true;
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
}
