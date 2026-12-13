import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:valinor_sanctum_2/app/sanctum_app.dart';
import 'package:valinor_sanctum_2/features/discounts/domain/discount_store.dart';
import 'package:valinor_sanctum_2/features/inventory/domain/inventory_store.dart';
import 'package:valinor_sanctum_2/features/quick_sales/domain/quick_sales_store.dart';
import 'package:valinor_sanctum_2/features/workspace/application/workspace_controller.dart';
import 'package:valinor_sanctum_2/features/workspace/domain/workspace_store.dart';
import '../support/fake_quick_sales_store.dart';
import '../support/fake_sales_discounts_store.dart';
import '../support/fake_workspace_store.dart';

class _NavigationAdminStore extends FakeSalesDiscountsStore {
  String? password;
  bool unlocked = false;
  int creations = 0, locks = 0;

  @override
  bool get isUnlocked => unlocked;
  @override
  Future<bool> hasPassword() async => password != null;
  @override
  Future<void> createPassword(String password) async {
    creations++;
    this.password = password;
    unlocked = true;
  }

  @override
  Future<bool> unlock(String password) async =>
      unlocked = this.password == password;
  @override
  void lock() {
    locks++;
    unlocked = false;
  }

  @override
  Future<List<DiscountCode>> loadCodes() async => List.of(codes);
  @override
  Future<List<DiscountCategory>> loadCategories() async => const [
    DiscountCategory('food', 'Comestibles'),
    DiscountCategory('items', 'Artículos'),
  ];
  @override
  Future<void> createCode(DiscountCode code) async {
    if (!unlocked) throw const DiscountException('Acceso cerrado.');
    codes.add(code);
  }
}

void main() {
  testWidgets(
    'app navigation locks administration and injects its codes into sales',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final admin = _NavigationAdminStore();
      final sales = FakeQuickSalesStore();
      sales.products[0] = const CatalogProduct(
        id: 'water',
        name: 'Agua sintética',
        categoryId: 'food',
        listPriceMinor: 300000,
      );
      sales.accounts.add(
        QuickSaleAccount(
          id: 'nav-account',
          label: 'Cuenta de prueba',
          revision: 1,
          status: 'open',
          updatedAtUtc: DateTime.utc(2026, 12, 12),
          createdAtUtc: DateTime.utc(2026, 12, 12),
          paymentMode: 'single',
          accountPaymentOptionId: 'cash',
          lines: const [
            QuickSaleLine(
              id: 'nav-line',
              productId: 'water',
              unitPriceMinor: 300000,
              paymentOptionId: 'cash',
            ),
          ],
        ),
      );
      final workspace = WorkspaceController(
        openSession: () async => WorkspaceSession(
          store: FakeWorkspaceStore(),
          databasePath: 'synthetic',
          profileId: 'test',
          quickSalesStore: sales,
          discountsStore: admin,
        ),
      );
      await workspace.initialize();
      await tester.pumpWidget(SanctumApp(controller: workspace));
      await tester.pumpAndSettle();
      expect(sales.accounts, hasLength(1));
      expect(
        find.byKey(const Key('quick-discount-code-nav-account')),
        findsOneWidget,
      );

      Future<void> navigate(String label) async {
        final target = find.widgetWithText(ListTile, label);
        await tester.ensureVisible(target);
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await navigate('Administración');
      expect(find.text('Crear contraseña'), findsOneWidget);
      const password = 'Contraseña sintética de prueba';
      await tester.enterText(find.byKey(const Key('admin-password')), password);
      await tester.enterText(
        find.byKey(const Key('admin-password-confirmation')),
        password,
      );
      await tester.tap(find.byKey(const Key('admin-unlock')));
      await tester.pumpAndSettle();
      expect(admin.creations, 1);
      expect(admin.isUnlocked, isTrue);
      await tester.enterText(find.byKey(const Key('admin-code')), 'VALINOR20');
      await tester.enterText(find.byKey(const Key('admin-value')), '20');
      await tester.tap(find.byKey(const Key('admin-category-food')));
      await tester.ensureVisible(find.byKey(const Key('admin-create-code')));
      await tester.tap(find.byKey(const Key('admin-create-code')));
      await tester.pumpAndSettle();
      expect(admin.codes.single.categoryIds, ['food']);

      await navigate('Ventas');
      expect(admin.isUnlocked, isFalse);
      expect(admin.locks, greaterThan(0));
      final codeField = find.byKey(
        const Key('quick-discount-code-nav-account'),
      );
      await tester.ensureVisible(codeField);
      await tester.enterText(codeField, 'VALINOR20');
      await tester.tap(
        find.byKey(const Key('quick-apply-discount-nav-account')),
      );
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      expect(admin.lookups, 1);
      expect(admin.isUnlocked, isFalse);
      expect(sales.accounts.single.discount!.code, 'VALINOR20');
      expect(sales.accounts.single.lines.single.discountMinor, 60000);
      expect(
        tester
            .widget<Text>(find.byKey(const Key('quick-total-nav-account')))
            .data,
        contains('240.000'),
      );
      expect(sales.confirmedIds, isEmpty);

      await navigate('Administración');
      expect(
        find.byKey(const Key('admin-password-confirmation')),
        findsNothing,
      );
      final passwordField = find.byKey(const Key('admin-password'));
      expect(passwordField, findsOneWidget);
      expect(
        tester.widget<TextFormField>(passwordField).controller!.text,
        isEmpty,
      );
      expect(find.byKey(const Key('admin-create-code')), findsNothing);
      await tester.enterText(passwordField, 'Contraseña equivocada');
      await tester.tap(find.byKey(const Key('admin-unlock')));
      await tester.pumpAndSettle();
      expect(admin.isUnlocked, isFalse);
      expect(find.byKey(const Key('admin-password')), findsOneWidget);
      await tester.enterText(find.byKey(const Key('admin-password')), password);
      await tester.tap(find.byKey(const Key('admin-unlock')));
      await tester.pumpAndSettle();
      expect(admin.isUnlocked, isTrue);
      expect(admin.creations, 1);
      expect(find.byKey(const Key('admin-create-code')), findsOneWidget);
      expect(admin.codes, hasLength(1));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      workspace.dispose();
      expect(admin.isUnlocked, isFalse);
    },
  );
}
