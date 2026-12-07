import 'dart:ui' show AppExitResponse;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:valinor_sanctum_2/app/sanctum_app.dart';
import 'package:valinor_sanctum_2/features/sales/domain/sales_store.dart';
import 'package:valinor_sanctum_2/features/workspace/application/workspace_controller.dart';
import 'package:valinor_sanctum_2/features/workspace/domain/business_profile.dart';
import 'package:valinor_sanctum_2/features/workspace/domain/workspace_store.dart';
import '../support/fake_quick_sales_store.dart';
import '../support/fake_sales_store.dart';
import '../support/fake_workspace_store.dart';
import '../support/fake_stock_intake_store.dart';

void main() {
  Future<WorkspaceController> open(
    WidgetTester tester,
    FakeQuickSalesStore? quick, {
    FakeSalesStore? sales,
    FakeStockIntakeStore? purchases,
    bool enterSales = true,
  }) async {
    await tester.binding.setSurfaceSize(const Size(1120, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final workspace = FakeWorkspaceStore()
      ..profile = BusinessProfile(
        profileId: 'test',
        businessName: 'Mostrador sintético',
        currencyCode: 'COP',
        moneyScale: 2,
        timezone: 'America/Bogota',
        createdAtUtc: DateTime.utc(2026, 10, 19),
      );
    final controller = WorkspaceController(
      openSession: () async => WorkspaceSession(
        store: workspace,
        databasePath: 'perfil-sintetico/sanctum2.sqlite3',
        profileId: 'test',
        quickSalesStore: quick,
        salesStore: sales,
        stockIntakeStore: purchases,
      ),
    );
    await controller.initialize();
    await tester.pumpWidget(SanctumApp(controller: controller));
    await tester.pumpAndSettle();
    if (enterSales) {
      await tester.tap(find.text('Ventas').first);
      await tester.pumpAndSettle();
    }
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    });
    return controller;
  }

  testWidgets(
    'startup creates an empty account and returning to empty sales creates only one',
    (tester) async {
      final quick = FakeQuickSalesStore();
      await open(tester, quick, enterSales: false);
      final first = quick.accounts.single;
      expect(first.lines.single.productId, isNull);
      await tester.tap(find.text('Catálogo'));
      await tester.pumpAndSettle();
      await quick.cancelAccount(
        accountId: first.id,
        expectedRevision: first.revision,
      );
      await tester.tap(find.text('Ventas').first);
      await tester.pumpAndSettle();
      final current = quick.accounts.where((a) => a.status == 'open').single;
      expect(current.id, isNot(first.id));
      await tester.tap(find.text('Ventas').first);
      await tester.pumpAndSettle();
      expect(
        quick.accounts.where((a) => a.status == 'open').single.id,
        current.id,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Ventas only exposes the current checkout and keeps historical data untouched',
    (tester) async {
      final quick = FakeQuickSalesStore();
      final old = FakeSalesStore()
        ..drafts.add(
          SaleDraft(
            id: 'old',
            label: 'Cuenta previa',
            customerName: 'Cliente previo',
            revision: 1,
            status: 'open',
            updatedAtUtc: DateTime.utc(2026, 10, 19),
            lines: const [],
          ),
        );
      await open(tester, quick, sales: old);
      expect(find.text('Ventas'), findsNWidgets(2));
      expect(find.text('Venta rápida'), findsNothing);
      expect(find.byKey(const Key('sale-customer')), findsNothing);
      expect(find.byKey(const Key('toggle-previous-accounts')), findsNothing);
      expect(find.text('Cuentas anteriores'), findsNothing);
      expect(find.text('Volver al mostrador'), findsNothing);
      expect(find.text('Ventas y cuentas abiertas'), findsNothing);
      expect(find.text('Cuenta previa'), findsNothing);
      await tester.ensureVisible(find.text('Catálogo'));
      await tester.tap(find.text('Catálogo'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Ventas').first);
      await tester.tap(find.text('Ventas').first);
      await tester.pumpAndSettle();
      expect(find.text('Ventas'), findsNWidgets(2));
      expect(find.byKey(const Key('toggle-previous-accounts')), findsNothing);
      expect(old.drafts.single.label, 'Cuenta previa');
    },
  );

  testWidgets(
    'Ctrl J in Compras adds a purchase product without adding sales lines',
    (tester) async {
      final quick = FakeQuickSalesStore();
      await open(tester, quick, purchases: FakeStockIntakeStore());
      final first = quick.accounts.single.lines.single.id;
      await tester.tap(find.byKey(ValueKey('quick-quantity-$first')));
      await tester.tap(find.text('Compras'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('intake-quantity')), '4');
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyJ);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(find.text('Producto 2'), findsOneWidget);
      await tester.tap(find.text('Ventas').first);
      await tester.pumpAndSettle();
      expect(find.byKey(ValueKey('quick-quantity-$first')), findsOneWidget);
      final quantities = find.byWidgetPredicate(
        (w) =>
            w is TextField &&
            w.key is ValueKey<String> &&
            (w.key! as ValueKey<String>).value.startsWith('quick-quantity-'),
      );
      expect(quantities, findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'a missing checkout store never falls back to the legacy screen',
    (tester) async {
      final old = FakeSalesStore();
      await open(tester, null, sales: old);
      expect(
        find.text('El módulo no está disponible en esta sesión.'),
        findsOneWidget,
      );
      expect(find.text('Ventas y cuentas abiertas'), findsNothing);
      expect(find.byKey(const Key('sale-customer')), findsNothing);
      expect(find.byKey(const Key('toggle-previous-accounts')), findsNothing);
    },
  );

  testWidgets(
    'cancelable app exit flushes the latest draft before allowing close',
    (tester) async {
      final quick = FakeQuickSalesStore();
      await open(tester, quick);
      final label = find.byWidgetPredicate(
        (widget) =>
            widget is TextField &&
            widget.key is ValueKey<String> &&
            (widget.key! as ValueKey<String>).value.startsWith('quick-label-'),
      );
      await tester.enterText(label, 'Última edición antes de cerrar');
      final response = await tester.binding.handleRequestAppExit();
      expect(response, AppExitResponse.exit);
      expect(quick.accounts.single.label, 'Última edición antes de cerrar');
      await tester.pumpAndSettle();
    },
  );

  testWidgets('failed draft flush cancels close and keeps the latest edit', (
    tester,
  ) async {
    final quick = FakeQuickSalesStore();
    await open(tester, quick);
    quick.saveFailure = StateError('synthetic storage unavailable');
    final label = find.byWidgetPredicate(
      (widget) =>
          widget is TextField &&
          widget.key is ValueKey<String> &&
          (widget.key! as ValueKey<String>).value.startsWith('quick-label-'),
    );
    await tester.enterText(label, 'Edición protegida');
    expect(await tester.binding.handleRequestAppExit(), AppExitResponse.cancel);
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(label).controller!.text,
      'Edición protegida',
    );
    quick.saveFailure = null;
    expect(await tester.binding.handleRequestAppExit(), AppExitResponse.exit);
    expect(quick.accounts.single.label, 'Edición protegida');
    await tester.pumpAndSettle();
  });
}
