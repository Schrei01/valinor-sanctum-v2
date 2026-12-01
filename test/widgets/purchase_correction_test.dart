import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:valinor_sanctum_2/features/inventory/domain/inventory_store.dart';
import 'package:valinor_sanctum_2/features/inventory/presentation/purchases_page.dart';
import 'package:valinor_sanctum_2/features/stock_intake/application/stock_intake_controller.dart';
import 'package:valinor_sanctum_2/features/stock_intake/domain/stock_intake_store.dart';
import 'package:valinor_sanctum_2/features/workspace/domain/business_profile.dart';
import '../support/fake_stock_intake_store.dart';

class _Corrections extends FakeStockIntakeStore
    implements PurchaseCorrectionStore {
  _Corrections() {
    products.add(
      const CatalogProduct(
        id: 'cola',
        name: 'Cola',
        categoryId: 'food',
        listPriceMinor: 1800,
      ),
    );
    batchEntries.add(
      PurchaseBatchEntry(
        command: PurchaseBatchCommand(
          commandId: 'purchase',
          categoryId: 'food',
          paymentOptionId: 'cash',
          totalPaidMinor: 5000,
          occurredAtUtc: at,
          items: [
            StockIntakeCommand(
              commandId: 'line',
              productId: 'cola',
              expectedProduct: products.single,
              productName: 'Cola',
              sku: 'SKU',
              categoryId: 'food',
              supplierName: 'Proveedor anterior',
              totalPurchasePriceMinor: 4800,
              listPriceMinor: 1500,
              quantity: 4,
              paymentOptionId: 'cash',
              occurredAtUtc: at,
            ),
          ],
        ),
        categoryName: 'Comestible',
        paymentLabel: 'Efectivo',
      ),
    );
  }
  static final at = DateTime.utc(2026, 11, 30, 15);
  final corrections = <PreparedPurchaseCorrection>[];
  final confirmed = <String>{};
  bool loseResponse = false, failBeforeCommit = false;
  PurchaseCorrectionCommand? saved;
  @override
  Future<PurchaseEditState> loadPurchaseForEdit(String id) async {
    final entry = batchEntries.single;
    return PurchaseEditState(
      purchaseId: id,
      revision: entry.revision,
      command: entry.command,
      categoryName: entry.categoryName,
      paymentLabel: entry.paymentLabel,
    );
  }

  @override
  Future<PreparedPurchaseCorrection> preparePurchaseCorrection(
    PurchaseCorrectionCommand command,
  ) async {
    final pending = PreparedPurchaseCorrection(
      command: command,
      status: 'prepared',
      preparedAtUtc: DateTime.now().toUtc(),
    );
    corrections.add(pending);
    return pending;
  }

  @override
  Future<void> confirmPurchaseCorrection(String id) async {
    if (confirmed.contains(id)) return;
    if (failBeforeCommit) throw StateError('Synthetic interrupted response');
    final command = corrections.single.command;
    saved = command;
    batchEntries
      ..clear()
      ..add(
        PurchaseBatchEntry(
          command: command.updated,
          categoryName: 'Comestible',
          paymentLabel: 'Nequi',
          revision: command.expectedRevision + 1,
        ),
      );
    corrections.clear();
    confirmed.add(id);
    if (loseResponse) throw StateError('Synthetic lost response');
  }

  @override
  Future<void> discardPurchaseCorrection(String id) async =>
      corrections.removeWhere((p) => p.command.commandId == id);
  @override
  Future<StockIntakeSnapshot> load() async {
    final data = await super.load();
    return StockIntakeSnapshot(
      categories: data.categories,
      suppliers: data.suppliers,
      products: data.products,
      stock: data.stock,
      paymentOptions: data.paymentOptions,
      pendingIntakes: data.pendingIntakes,
      pendingBatches: data.pendingBatches,
      batches: data.batches,
      entries: data.entries,
      pendingCorrections: corrections,
    );
  }
}

void main() {
  test(
    'invalid duplicate product is a visible validation error and leaves the form editable',
    () async {
      final store = _Corrections();
      final actual = StockIntakeController(store: store);
      addTearDown(actual.dispose);
      await actual.load();
      final state = await actual.loadPurchaseForEdit('purchase');
      final original = state!.command;
      final invalid = PurchaseCorrectionCommand(
        commandId: 'invalid',
        purchaseId: 'purchase',
        expectedRevision: 0,
        occurredAtUtc: DateTime.utc(2026, 12, 1),
        updated: PurchaseBatchCommand(
          commandId: 'purchase',
          categoryId: 'food',
          paymentOptionId: 'cash',
          totalPaidMinor: 5000,
          occurredAtUtc: original.occurredAtUtc,
          items: [original.items.single, original.items.single],
        ),
      );
      expect(await actual.correctPurchase(invalid), isFalse);
      expect(actual.operationError, contains('No repitas'));
      expect(actual.formLocked, isFalse);
      expect(store.corrections, isEmpty);
    },
  );
  for (final width in [1120.0, 400.0]) {
    testWidgets(
      'edit hydrates saved fields and saves one correction at width $width',
      (tester) async {
        final store = _Corrections();
        final actual = StockIntakeController(store: store);
        addTearDown(actual.dispose);
        await tester.binding.setSurfaceSize(Size(width, 1000));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await actual.load();
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: PurchasesPage(
                  controller: actual,
                  profile: BusinessProfile(
                    profileId: 'test',
                    businessName: 'Prueba',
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
        final edit = find.byKey(const ValueKey('purchase-edit-purchase'));
        await tester.ensureVisible(edit);
        await tester.tap(edit);
        await tester.pumpAndSettle();
        expect(find.text('Editar compra'), findsNWidgets(2));
        for (final field in {
          'intake-name': 'Cola',
          'intake-sku': 'SKU',
          'intake-supplier': 'Proveedor anterior',
          'intake-quantity': '4',
          'intake-cost': '4.800',
          'intake-pvp': '1.500',
          'intake-paid': '5.000',
        }.entries) {
          expect(
            tester
                .widget<TextFormField>(find.byKey(Key(field.key)))
                .controller!
                .text,
            field.value,
            reason: field.key,
          );
        }
        await tester.enterText(find.byKey(const Key('intake-paid')), '6000');
        final payment = find.byWidgetPredicate(
          (w) =>
              w is DropdownButtonFormField<String> &&
              (w.key?.toString().contains('intake-payment-') ?? false),
        );
        await tester.ensureVisible(payment);
        await tester.tap(payment);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Nequi').last);
        await tester.pumpAndSettle();
        final save = find.byKey(const Key('intake-submit'));
        await tester.ensureVisible(save);
        await tester.tap(save);
        await tester.pumpAndSettle();
        expect(store.saved, isNull);
        expect(find.text('Confirmar cambios'), findsOneWidget);
        await tester.tap(find.byKey(const Key('purchase-confirm-cancel')));
        await tester.pumpAndSettle();
        expect(store.saved, isNull);
        expect(
          tester
              .widget<TextFormField>(find.byKey(const Key('intake-paid')))
              .controller!
              .text,
          '6.000',
        );
        await tester.tap(save);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('purchase-confirm-accept')));
        await tester.pumpAndSettle();
        expect(actual.operationError, isNull);
        expect(store.saved!.updated.totalPaidMinor, 6000);
        expect(store.saved!.updated.paymentOptionId, 'nequi');
        expect(store.saved!.updated.items.single.listPriceMinor, 1500);
        expect(store.saved!.updated.occurredAtUtc, _Corrections.at);
        expect(store.batchCommands, isEmpty);
        expect(find.text('Cancelar edición'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }

  test(
    'unknown correction response locks the form, then retry recovers without another purchase',
    () async {
      final store = _Corrections()..loseResponse = true;
      final controller = StockIntakeController(store: store);
      addTearDown(controller.dispose);
      await controller.load();
      final state = await controller.loadPurchaseForEdit('purchase');
      final command = PurchaseCorrectionCommand(
        commandId: 'correction',
        purchaseId: 'purchase',
        expectedRevision: 0,
        updated: state!.command,
        occurredAtUtc: DateTime.utc(2026, 12, 1),
      );
      expect(await controller.correctPurchase(command), isFalse);
      expect(controller.formLocked, isTrue);
      expect(await controller.retryCorrection('correction'), isTrue);
      expect(controller.formLocked, isFalse);
      expect(controller.confirmedVersion, 1);
      expect(store.confirmed, {'correction'});
      expect(store.batchCommands, isEmpty);
    },
  );

  test('pending correction is recovered by another controller', () async {
    final store = _Corrections()..failBeforeCommit = true;
    final first = StockIntakeController(store: store);
    await first.load();
    final state = await first.loadPurchaseForEdit('purchase');
    await first.correctPurchase(
      PurchaseCorrectionCommand(
        commandId: 'pending',
        purchaseId: 'purchase',
        expectedRevision: 0,
        updated: state!.command,
        occurredAtUtc: DateTime.utc(2026, 12, 1),
      ),
    );
    first.dispose();
    final next = StockIntakeController(store: store);
    addTearDown(next.dispose);
    await next.load();
    expect(next.pendingCorrections.single.command.commandId, 'pending');
    expect(next.formLocked, isTrue);
    store.failBeforeCommit = false;
    expect(await next.retryCorrection('pending'), isTrue);
    expect(next.formLocked, isFalse);
  });
}
