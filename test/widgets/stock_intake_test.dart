import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:valinor_sanctum_2/core/infrastructure/app_config.dart';
import 'package:valinor_sanctum_2/features/inventory/domain/inventory_store.dart';
import 'package:valinor_sanctum_2/features/inventory/presentation/purchases_page.dart';
import 'package:valinor_sanctum_2/features/stock_intake/application/stock_intake_controller.dart';
import 'package:valinor_sanctum_2/features/stock_intake/domain/stock_intake_store.dart';
import 'package:valinor_sanctum_2/features/workspace/domain/business_profile.dart';

import '../support/fake_stock_intake_store.dart';

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final fonts = p.join(
      AppConfig.repositoryRootPath,
      '.tooling',
      'flutter',
      'bin',
      'cache',
      'artifacts',
      'material_fonts',
    );
    for (final family in {
      'Roboto': ['roboto-regular.ttf', 'roboto-medium.ttf', 'roboto-bold.ttf'],
      'MaterialIcons': ['materialicons-regular.otf'],
    }.entries) {
      final loader = FontLoader(family.key);
      for (final file in family.value) {
        loader.addFont(
          Future.value(
            ByteData.sublistView(await File(p.join(fonts, file)).readAsBytes()),
          ),
        );
      }
      await loader.load();
    }
  });
  late FakeStockIntakeStore store;
  late StockIntakeController controller;
  setUp(() {
    store = FakeStockIntakeStore();
    controller = StockIntakeController(store: store);
  });
  tearDown(() => controller.dispose());

  Future<void> open(
    WidgetTester tester, {
    Size size = const Size(1120, 1100),
    int moneyScale = 2,
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await controller.load();
    await tester.pumpWidget(
      RepaintBoundary(
        key: const Key('intake-preview'),
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData(
            useMaterial3: true,
            colorScheme: ColorScheme.fromSeed(
              seedColor: const Color(0xFF183D35),
            ),
            scaffoldBackgroundColor: const Color(0xFFF5F5F0),
            inputDecorationTheme: const InputDecorationTheme(
              border: OutlineInputBorder(),
              filled: true,
              fillColor: Colors.white,
            ),
            cardTheme: const CardThemeData(elevation: 0, color: Colors.white),
          ),
          home: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: PurchasesPage(
                controller: controller,
                profile: BusinessProfile(
                  profileId: 'test',
                  businessName: 'Ludoteca sintética',
                  currencyCode: 'COP',
                  moneyScale: moneyScale,
                  timezone: 'America/Bogota',
                  createdAtUtc: DateTime.utc(2026, 10, 19),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    addTearDown(() async => tester.pumpWidget(const SizedBox()));
  }

  Finder keyed(String prefix) => find.byWidgetPredicate(
    (widget) =>
        widget.key is ValueKey<String> &&
        (widget.key! as ValueKey<String>).value.startsWith(prefix),
  );
  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await tester.pumpAndSettle();
    final confirmation = find.byKey(const Key('purchase-confirm-accept'));
    if (confirmation.evaluate().isNotEmpty) {
      await tester.ensureVisible(confirmation);
      await tester.tap(confirmation);
      await tester.pumpAndSettle();
    }
  }

  Future<void> enter(WidgetTester tester, String key, String text) async {
    await tester.ensureVisible(find.byKey(Key(key)));
    await tester.enterText(find.byKey(Key(key)), text);
    await tester.pumpAndSettle();
  }

  Future<void> category(WidgetTester tester, String text) async {
    await tap(tester, keyed('intake-category-'));
    await tap(tester, find.text(text).last);
  }

  String value(WidgetTester tester, String key) =>
      tester.widget<TextFormField>(find.byKey(Key(key))).controller!.text;

  bool focused(WidgetTester tester, Finder field) => tester
      .widget<EditableText>(
        find.descendant(of: field, matching: find.byType(EditableText)),
      )
      .focusNode
      .hasFocus;

  DropdownButton<String> dropdown(WidgetTester tester, String prefix) =>
      tester.widget<DropdownButton<String>>(
        find.descendant(
          of: keyed(prefix),
          matching: find.byWidgetPredicate(
            (widget) => widget is DropdownButton<String>,
          ),
        ),
      );

  Future<void> focusCategoryByTab(WidgetTester tester) async {
    final paid = find.byKey(const Key('intake-paid'));
    await tester.ensureVisible(paid);
    await tester.showKeyboard(paid);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(dropdown(tester, 'intake-category-').focusNode!.hasFocus, isTrue);
  }

  Future<void> addShortcut(WidgetTester tester) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyJ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
  }

  void expectNoPurchaseWrites() {
    expect(store.batchCommands, isEmpty);
    expect(store.preparedCommands, isEmpty);
    expect(store.batchEntries, isEmpty);
    expect(store.entries, isEmpty);
    expect(store.confirmedIds, isEmpty);
  }

  Future<void> fill(WidgetTester tester) async {
    await enter(tester, 'intake-name', 'Agua sintética');
    await enter(tester, 'intake-sku', 'SYN-AGUA');
    await category(tester, 'Comestible');
    await enter(tester, 'intake-supplier', 'Proveedor sintético');
    await enter(tester, 'intake-cost', '1234,50');
    expect(value(tester, 'intake-cost'), '1.234,50');
    await enter(tester, 'intake-pvp', '2500,00');
    expect(value(tester, 'intake-pvp'), '2.500,00');
    await enter(tester, 'intake-quantity', '3');
  }

  Future<void> capture(WidgetTester tester) async {
    if (!const bool.fromEnvironment('SANCTUM_CAPTURE_STOCK_INTAKE_PREVIEW')) {
      return;
    }
    await tester.ensureVisible(find.text('Compras'));
    await tester.pumpAndSettle();
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(const Key('intake-preview')),
    );
    await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 1);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      final output = File(
        p.join(
          AppConfig.repositoryRootPath,
          'docs',
          'images',
          'stock-intake.png',
        ),
      );
      await output.parent.create(recursive: true);
      await output.writeAsBytes(bytes!.buffer.asUint8List());
      image.dispose();
    });
  }

  testWidgets(
    'product arrows visibly highlight the option and Enter restores its own defaults',
    (tester) async {
      store.products.addAll([
        const CatalogProduct(
          id: 'water',
          name: 'Agua sintética',
          sku: 'WATER',
          categoryId: 'food',
          listPriceMinor: 250000,
        ),
        const CatalogProduct(
          id: 'snack',
          name: 'Snack sintético',
          sku: 'SNACK',
          categoryId: 'food',
          listPriceMinor: 180000,
        ),
      ]);
      store.stock.add(
        const StockPosition(
          productId: 'snack',
          quantity: 7,
          totalCostMinor: 700000,
        ),
      );
      store.productDefaults['snack'] = const ProductIntakeDefaults(
        supplierId: 'supplier',
        supplierName: 'Proveedor del snack',
        unitPurchasePriceMinor: 100000,
      );
      await open(tester);
      await enter(tester, 'intake-quantity', '4');
      await enter(tester, 'intake-paid', '9.000,00');
      await enter(tester, 'intake-name', 'sint');
      ListTile option(String text) =>
          tester.widget<ListTile>(find.widgetWithText(ListTile, text));
      expect(option('Agua sintética').selected, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(option('Agua sintética').selected, isFalse);
      expect(option('Snack sintético').selected, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      expect(option('Agua sintética').selected, isTrue);
      expect(option('Snack sintético').selected, isFalse);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(value(tester, 'intake-name'), 'Snack sintético');
      expect(value(tester, 'intake-sku'), 'SNACK');
      expect(value(tester, 'intake-pvp'), '1.800,00');
      expect(value(tester, 'intake-cost'), isEmpty);
      expect(value(tester, 'intake-supplier'), 'Proveedor del snack');
      expect(value(tester, 'intake-quantity'), '4');
      expect(value(tester, 'intake-paid'), '9.000,00');
      expect(find.text('Reponer producto · existencias: 7'), findsOneWidget);
      expect(
        tester
            .widget<DropdownButtonFormField<String>>(keyed('intake-category-'))
            .initialValue,
        'food',
      );
      expect(focused(tester, find.byKey(const Key('intake-quantity'))), isTrue);
      expectNoPurchaseWrites();
      expect(store.stock.single.quantity, 7);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Enter without arrows selects the first matching purchase product',
    (tester) async {
      store.products.addAll([
        const CatalogProduct(
          id: 'first',
          name: 'Primero sintético',
          categoryId: 'food',
          listPriceMinor: 10000,
        ),
        const CatalogProduct(
          id: 'second',
          name: 'Segundo sintético',
          categoryId: 'food',
          listPriceMinor: 20000,
        ),
      ]);
      await open(tester);
      await enter(tester, 'intake-name', 'sint');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(value(tester, 'intake-name'), 'Primero sintético');
      expect(value(tester, 'intake-pvp'), '100,00');
      expect(focused(tester, find.byKey(const Key('intake-quantity'))), isTrue);
      expectNoPurchaseWrites();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Enter product connects the selected quantity for immediate keyboard replacement',
    (tester) async {
      store.products.add(
        const CatalogProduct(
          id: 'keyboard-water',
          name: 'Agua sintética de teclado',
          sku: 'KEY-WATER',
          categoryId: 'food',
          listPriceMinor: 10000,
        ),
      );
      await open(tester);
      await enter(tester, 'intake-quantity', '12');
      await enter(tester, 'intake-name', 'KEY-WATER');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      final quantity = find.byKey(const Key('intake-quantity'));
      expect(focused(tester, quantity), isTrue);
      expect(tester.testTextInput.hasAnyClients, isTrue);
      expect(
        tester.testTextInput.setClientArgs!['inputType']['name'],
        'TextInputType.number',
      );
      final keyboardValue = TextEditingValue.fromJSON(
        tester.testTextInput.editingState!,
      );
      expect(keyboardValue.text, '12');
      expect(
        keyboardValue.selection,
        const TextSelection(baseOffset: 0, extentOffset: 2),
      );
      final replacement = keyboardValue.text.replaceRange(
        keyboardValue.selection.start,
        keyboardValue.selection.end,
        '5',
      );
      // Send typing to the existing input client without tapping or reconnecting it.
      tester.testTextInput.updateEditingValue(
        TextEditingValue(
          text: replacement,
          selection: TextSelection.collapsed(
            offset: keyboardValue.selection.start + 1,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(value(tester, 'intake-quantity'), '5');
      expect(value(tester, 'intake-name'), 'Agua sintética de teclado');
      expect(value(tester, 'intake-sku'), 'KEY-WATER');
      expect(focused(tester, quantity), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      expect(focused(tester, find.byKey(const Key('intake-cost'))), isTrue);
      tester.testTextInput.enterText('650,00');
      await tester.pumpAndSettle();
      expect(value(tester, 'intake-quantity'), '5');
      expect(value(tester, 'intake-cost'), '650,00');
      expect(find.text('PVP sugerido: COP 200,00'), findsOneWidget);
      expect(value(tester, 'intake-pvp'), '100,00');
      expectNoPurchaseWrites();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('category opens and changes with arrows and Enter after Tab', (
    tester,
  ) async {
    await open(tester);
    await focusCategoryByTab(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(find.text('Artículo').last.hitTestable(), findsOneWidget);
    expect(find.text('Evento').hitTestable(), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<DropdownButtonFormField<String>>(keyed('intake-category-'))
          .initialValue,
      'item',
    );
    expect(dropdown(tester, 'intake-category-').focusNode!.hasFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();
    expect(find.text('Comestible').last.hitTestable(), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<DropdownButtonFormField<String>>(keyed('intake-category-'))
          .initialValue,
      'food',
    );
    expectNoPurchaseWrites();
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'purchase arrows keep the eighth option visible after reopening',
    (tester) async {
      for (var index = 0; index < 10; index++) {
        store.products.add(
          CatalogProduct(
            id: 'series-$index',
            name: 'Serie sintética $index',
            categoryId: 'food',
            listPriceMinor: 10000 + index,
          ),
        );
      }
      await open(tester);
      await enter(tester, 'intake-name', 'Serie');
      expect(find.widgetWithText(ListTile, 'Serie sintética 8'), findsNothing);
      for (var index = 0; index < 7; index++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pumpAndSettle();
      }
      final last = find.widgetWithText(ListTile, 'Serie sintética 7');
      expect(tester.widget<ListTile>(last).selected, isTrue);
      expect(last.hitTestable(), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      expect(focused(tester, find.byKey(const Key('intake-sku'))), isTrue);
      expect(last, findsNothing);
      expect(value(tester, 'intake-name'), 'Serie');
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pumpAndSettle();
      expect(focused(tester, find.byKey(const Key('intake-name'))), isTrue);
      expect(value(tester, 'intake-name'), 'Serie');
      expect(tester.widget<ListTile>(last).selected, isTrue);
      expect(last.hitTestable(), findsOneWidget);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(value(tester, 'intake-name'), 'Serie sintética 7');
      expectNoPurchaseWrites();
      expect(tester.takeException(), isNull);
    },
  );

  for (final source in ['intake-quantity', 'intake-cost', 'intake-pvp']) {
    testWidgets('Ctrl J from $source adds and focuses a new purchase product', (
      tester,
    ) async {
      await open(tester);
      await fill(tester);
      await enter(tester, 'intake-paid', '4.000,00');
      final original = {
        for (final key in [
          'intake-name',
          'intake-sku',
          'intake-supplier',
          'intake-quantity',
          'intake-cost',
          'intake-pvp',
          'intake-paid',
        ])
          key: value(tester, key),
      };
      await tap(tester, find.byKey(Key(source)));
      await addShortcut(tester);
      expect(keyed('intake-name'), findsNWidgets(2));
      expect(focused(tester, keyed('intake-name-').last), isTrue);
      for (final field in original.entries) {
        expect(value(tester, field.key), field.value, reason: field.key);
      }
      expect(
        tester
            .widget<TextFormField>(keyed('intake-name-').last)
            .controller!
            .text,
        isEmpty,
      );
      // The new product field does not itself own Ctrl+J.
      await addShortcut(tester);
      expect(keyed('intake-name'), findsNWidgets(2));
      expect(focused(tester, keyed('intake-name-').last), isTrue);
      await controller.load();
      await tester.pumpAndSettle();
      expect(focused(tester, keyed('intake-name-').last), isTrue);
      expectNoPurchaseWrites();
      expect(store.stock, isEmpty);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Ctrl J is confined to purchase quantity cost and PVP fields', (
    tester,
  ) async {
    await open(tester);
    await fill(tester);
    for (final key in [
      'intake-name',
      'intake-sku',
      'intake-supplier',
      'intake-paid',
    ]) {
      await tap(tester, find.byKey(Key(key)));
      await addShortcut(tester);
      expect(keyed('intake-name'), findsOneWidget, reason: key);
    }
    await tap(tester, find.byKey(const Key('intake-quantity')));
    await tester.sendKeyEvent(LogicalKeyboardKey.keyJ);
    for (final modifier in [
      LogicalKeyboardKey.shiftLeft,
      LogicalKeyboardKey.altLeft,
      LogicalKeyboardKey.metaLeft,
    ]) {
      await tester.sendKeyDownEvent(modifier);
      await addShortcut(tester);
      await tester.sendKeyUpEvent(modifier);
      expect(keyed('intake-name'), findsOneWidget, reason: modifier.keyLabel);
    }
    expect(focused(tester, find.byKey(const Key('intake-quantity'))), isTrue);
    expectNoPurchaseWrites();
    expect(tester.takeException(), isNull);
  });

  testWidgets('Ctrl J cannot change a purchase while acceptance is pending', (
    tester,
  ) async {
    await open(tester);
    await fill(tester);
    final submit = find.byKey(const Key('intake-submit'));
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('purchase-confirmation')), findsOneWidget);
    await addShortcut(tester);
    expect(keyed('intake-name'), findsOneWidget);
    expect(value(tester, 'intake-name'), 'Agua sintética');
    expectNoPurchaseWrites();
    await tester.tap(find.byKey(const Key('purchase-confirm-cancel')));
    await tester.pumpAndSettle();
    await tap(tester, find.byKey(const Key('intake-cost')));
    await addShortcut(tester);
    expect(keyed('intake-name'), findsNWidgets(2));
    expectNoPurchaseWrites();
    expect(tester.takeException(), isNull);
  });

  testWidgets('Ctrl J respects a reopened pending purchase lock', (
    tester,
  ) async {
    store.pending.add(
      PreparedStockIntake(
        status: 'prepared',
        preparedAtUtc: DateTime.utc(2026, 12, 1),
        command: StockIntakeCommand(
          commandId: 'pending-keyboard',
          productId: 'pending-product',
          productName: 'Producto pendiente sintético',
          categoryId: 'food',
          supplierName: 'Proveedor sintético',
          totalPurchasePriceMinor: 10000,
          listPriceMinor: 20000,
          quantity: 2,
          paymentOptionId: 'cash',
          occurredAtUtc: DateTime.utc(2026, 12, 1),
        ),
      ),
    );
    await open(tester);
    expect(controller.formLocked, isTrue);
    expect(dropdown(tester, 'intake-category-').onChanged, isNull);
    expect(
      dropdown(tester, 'intake-category-').focusNode!.canRequestFocus,
      isFalse,
    );
    for (final key in ['intake-quantity', 'intake-cost', 'intake-pvp']) {
      final field = find.byKey(Key(key));
      expect(tester.widget<TextFormField>(field).enabled, isFalse);
      await tap(tester, field);
      await addShortcut(tester);
      expect(keyed('intake-name'), findsOneWidget);
    }
    expect(value(tester, 'intake-name'), 'Producto pendiente sintético');
    expect(value(tester, 'intake-quantity'), '2');
    expect(value(tester, 'intake-cost'), '100,00');
    expect(value(tester, 'intake-pvp'), '200,00');
    expectNoPurchaseWrites();
    expect(store.pending, hasLength(1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Ctrl J shares the purchase limit of one hundred products', (
    tester,
  ) async {
    final at = DateTime.utc(2026, 12, 1);
    store.batchPending.add(
      PreparedPurchaseBatch(
        status: 'rejected',
        rejectionReason: 'Revisar compra sintética.',
        preparedAtUtc: at,
        command: PurchaseBatchCommand(
          commandId: 'keyboard-limit',
          categoryId: 'food',
          paymentOptionId: 'cash',
          totalPaidMinor: 9900,
          occurredAtUtc: at,
          items: [
            for (var index = 0; index < 99; index++)
              StockIntakeCommand(
                commandId: 'line-$index',
                productId: 'product-$index',
                productName: 'Producto sintético $index',
                categoryId: 'food',
                supplierName: 'Proveedor sintético',
                totalPurchasePriceMinor: 100,
                listPriceMinor: 200,
                quantity: 1,
                paymentOptionId: 'cash',
                occurredAtUtc: at,
              ),
          ],
        ),
      ),
    );
    await open(tester);
    expect(await controller.discardBatch('keyboard-limit'), isTrue);
    await tester.pumpAndSettle();
    expect(keyed('intake-name'), findsNWidgets(99));
    await tap(tester, find.byKey(const Key('intake-quantity')));
    await addShortcut(tester);
    expect(keyed('intake-name'), findsNWidgets(100));
    expect(focused(tester, keyed('intake-name-').last), isTrue);
    final lastQuantity = keyed('intake-quantity-').last;
    await tap(tester, lastQuantity);
    await addShortcut(tester);
    expect(keyed('intake-name'), findsNWidgets(100));
    expect(focused(tester, lastQuantity), isTrue);
    expect(
      tester
          .widget<OutlinedButton>(find.byKey(const Key('intake-add-product')))
          .onPressed,
      isNull,
    );
    expect(value(tester, 'intake-name'), 'Producto sintético 0');
    expect(value(tester, 'intake-paid'), '99,00');
    expectNoPurchaseWrites();
    expect(store.stock, isEmpty);
    expect(tester.takeException(), isNull);
  });

  for (final width in [1120.0, 400.0]) {
    testWidgets(
      'purchase waits for acceptance and cancel preserves the complete form at $width',
      (tester) async {
        await open(tester, size: Size(width, 1100));
        await fill(tester);
        await tap(tester, keyed('intake-payment-'));
        await tap(tester, find.text('Nequi').last);
        await enter(tester, 'intake-paid', '1.200,00');
        final fields = {
          for (final key in [
            'intake-name',
            'intake-sku',
            'intake-supplier',
            'intake-cost',
            'intake-pvp',
            'intake-quantity',
            'intake-paid',
          ])
            key: value(tester, key),
        };
        final balances = store.paymentOptions
            .map((p) => p.balanceMinor)
            .toList();
        final submit = find.byKey(const Key('intake-submit'));
        await tester.ensureVisible(submit);
        await tester.tap(submit);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('purchase-confirmation')), findsOneWidget);
        expect(find.text('Total pagado: COP 1.200,00'), findsOneWidget);
        expect(find.text('Pagar desde: Nequi'), findsOneWidget);
        expect(find.text('3 × Agua sintética'), findsOneWidget);
        expect(store.batchCommands, isEmpty);
        expect(store.preparedCommands, isEmpty);
        expect(store.stock, isEmpty);
        await tester.tap(find.byKey(const Key('purchase-confirm-cancel')));
        await tester.pumpAndSettle();
        for (final field in fields.entries) {
          expect(value(tester, field.key), field.value, reason: field.key);
        }
        expect(store.paymentOptions.map((p) => p.balanceMinor), balances);
        expect(store.batchCommands, isEmpty);
        expect(find.byKey(const Key('purchase-confirmation')), findsNothing);
        await tester.ensureVisible(submit);
        await tester.tap(submit);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('purchase-confirm-accept')));
        await tester.pumpAndSettle();
        expect(store.batchCommands, hasLength(1));
        expect(store.batchCommands.single.totalPaidMinor, 120000);
        expect(store.batchCommands.single.paymentOptionId, 'nequi');
        expect(store.batchCommands.single.items.single.quantity, 3);
        expect(store.stock.single.quantity, 3);
        expect(value(tester, 'intake-name'), isEmpty);
        expect(tester.takeException(), isNull);
      },
    );
  }
  testWidgets(
    'invalid purchase stays in the form without asking for confirmation',
    (tester) async {
      await open(tester);
      final submit = find.byKey(const Key('intake-submit'));
      await tester.ensureVisible(submit);
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('purchase-confirmation')), findsNothing);
      expect(store.batchCommands, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'investment purchase does not require available cash and displays owner balance',
    (tester) async {
      store.paymentOptions.add(
        const IntakePaymentOption(
          id: 'investment',
          label: 'Inversión',
          cashAccountId: '',
          paymentMethodId: '',
          balanceMinor: 0,
          openingRecorded: true,
          canRecordOpening: false,
        ),
      );
      await open(tester);
      await fill(tester);
      await tap(tester, keyed('intake-payment-'));
      await tap(tester, find.text('Inversión').last);
      expect(find.text('Inversión por recuperar: COP 0,00'), findsOneWidget);
      await tap(tester, find.byKey(const Key('intake-submit')));
      expect(store.preparedCommands.single.paymentOptionId, 'investment');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('grouped quantity and money submit exact ungrouped values', (
    tester,
  ) async {
    await open(tester);
    await fill(tester);
    await enter(tester, 'intake-quantity', '1000');
    expect(value(tester, 'intake-quantity'), '1.000');
    await tap(tester, find.byKey(const Key('intake-submit')));
    expect(store.preparedCommands.single.quantity, 1000);
    expect(store.preparedCommands.single.totalPurchasePriceMinor, 123450);
    expect(store.preparedCommands.single.listPriceMinor, 250000);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'one form creates product supplier stock and full payment with no credit fields',
    (tester) async {
      await open(tester);
      expect(find.text('Ingreso de productos'), findsOneWidget);
      expect(find.textContaining('Referencia'), findsNothing);
      expect(find.textContaining('Vencimiento'), findsNothing);
      expect(find.textContaining('crédito'), findsNothing);
      await fill(tester);
      expect(find.text('Total pagado'), findsWidgets);
      expect(
        tester.widget<Text>(find.byKey(const Key('intake-total'))).data,
        'COP 1.234,50',
      );
      await tap(tester, keyed('intake-payment-'));
      await tap(tester, find.text('Nequi').last);
      expect(find.text('Saldo disponible: COP 5.000,00'), findsOneWidget);
      await capture(tester);
      await tap(tester, find.byKey(const Key('intake-submit')));
      expect(store.preparedCommands, hasLength(1));
      expect(store.preparedCommands.single.paymentOptionId, 'nequi');
      expect(store.preparedCommands.single.totalPurchasePriceMinor, 123450);
      expect(store.preparedCommands.single.unitPurchasePriceMinor, isNull);
      expect(store.entries.single.totalCostMinor, 123450);
      expect(store.stock.single.quantity, 3);
      expect(store.products.single.listPriceMinor, 250000);
      expect(
        find.textContaining('Agua sintética · 3 unidades'),
        findsOneWidget,
      );
      expect(store.entries.single.paymentLabel, 'Nequi');
      expect(find.textContaining('Pagada · Nequi'), findsOneWidget);
      expect(value(tester, 'intake-name'), isEmpty);
      expect(value(tester, 'intake-quantity'), '1');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'selecting existing product prefills catalog and replenishes same identity',
    (tester) async {
      store.products.add(
        const CatalogProduct(
          id: 'water',
          name: 'Agua sintética',
          sku: 'WATER',
          categoryId: 'food',
          listPriceMinor: 250000,
        ),
      );
      store.stock.add(
        const StockPosition(
          productId: 'water',
          quantity: 2,
          totalCostMinor: 200000,
        ),
      );
      store.suppliers.add(
        const InventorySupplier(id: 'supplier', name: 'Proveedor sintético'),
      );
      store.productDefaults['water'] = const ProductIntakeDefaults(
        supplierId: 'supplier',
        supplierName: 'Proveedor sintético',
        unitPurchasePriceMinor: 100000,
      );
      await open(tester);
      await enter(tester, 'intake-name', 'WATER');
      await tap(tester, find.text('Agua sintética').last);
      expect(value(tester, 'intake-sku'), 'WATER');
      expect(value(tester, 'intake-pvp'), '2.500,00');
      expect(value(tester, 'intake-cost'), isEmpty);
      expect(find.text('PVP anterior: COP 2.500,00'), findsOneWidget);
      expect(value(tester, 'intake-supplier'), 'Proveedor sintético');
      expect(
        tester
            .widget<DropdownButtonFormField<String>>(keyed('intake-category-'))
            .initialValue,
        'food',
      );
      expect(find.text('Reponer producto · existencias: 2'), findsOneWidget);
      await enter(tester, 'intake-cost', '1.100');
      expect(value(tester, 'intake-pvp'), '2.500,00');
      await enter(tester, 'intake-quantity', '2');
      expect(value(tester, 'intake-pvp'), '2.500,00');
      await enter(tester, 'intake-pvp', '2.600');
      expect(find.text('Usar sugerido'), findsNothing);
      await tap(tester, find.byKey(const Key('intake-use-previous-pvp')));
      expect(value(tester, 'intake-pvp'), '2.500,00');
      await enter(tester, 'intake-quantity', '2');
      await enter(tester, 'intake-cost', '1.200');
      expect(value(tester, 'intake-pvp'), '2.500,00');
      await enter(tester, 'intake-cost', '1.100');
      await enter(tester, 'intake-pvp', '2.600');
      await controller.load();
      await tester.pumpAndSettle();
      expect(value(tester, 'intake-cost'), '1.100');
      expect(value(tester, 'intake-pvp'), '2.600');
      await tap(tester, find.byKey(const Key('intake-submit')));
      expect(store.preparedCommands.single.productId, 'water');
      expect(store.preparedCommands.single.expectedProduct!.sku, 'WATER');
      expect(store.preparedCommands.single.supplierId, 'supplier');
      expect(store.preparedCommands.single.totalPurchasePriceMinor, 110000);
      expect(store.preparedCommands.single.listPriceMinor, 260000);
      expect(store.stock.single.quantity, 4);
      expect(store.products, hasLength(1));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'zero previous PVP and manual edits survive cost changes while selecting another product uses its own PVP',
    (tester) async {
      store.products.addAll([
        const CatalogProduct(
          id: 'zero',
          name: 'Producto sin precio',
          sku: 'ZERO',
          categoryId: 'food',
          listPriceMinor: 0,
        ),
        const CatalogProduct(
          id: 'other',
          name: 'Producto con precio',
          sku: 'OTHER',
          categoryId: 'food',
          listPriceMinor: 5000,
        ),
      ]);
      await open(tester, moneyScale: 0);
      await enter(tester, 'intake-name', 'ZERO');
      await tap(tester, find.text('Producto sin precio').last);
      await enter(tester, 'intake-cost', '6.500');
      expect(find.text('PVP sugerido: COP 10.000'), findsOneWidget);
      expect(value(tester, 'intake-pvp'), '0');
      await enter(tester, 'intake-quantity', '2');
      expect(value(tester, 'intake-pvp'), '0');
      await enter(tester, 'intake-pvp', '9.000');
      await enter(tester, 'intake-cost', '7.000');
      await controller.load();
      await tester.pumpAndSettle();
      expect(value(tester, 'intake-pvp'), '9.000');
      await enter(tester, 'intake-name', 'OTHER');
      await tap(tester, find.text('Producto con precio').last);
      expect(value(tester, 'intake-pvp'), '5.000');
      await enter(tester, 'intake-cost', '1.000');
      expect(value(tester, 'intake-pvp'), '5.000');
      expect(store.preparedCommands, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'category filters product choices and switching names clears stale defaults while keeping payment and quantity',
    (tester) async {
      store.products.addAll([
        const CatalogProduct(
          id: 'known',
          name: 'Artículo conocido',
          sku: 'KNOWN',
          categoryId: 'item',
          listPriceMinor: 250000,
        ),
        const CatalogProduct(
          id: 'unknown',
          name: 'Artículo sin ingreso previo',
          categoryId: 'event',
          listPriceMinor: 150000,
        ),
      ]);
      store.suppliers.add(
        const InventorySupplier(id: 'supplier', name: 'Proveedor sintético'),
      );
      store.productDefaults['known'] = const ProductIntakeDefaults(
        supplierId: 'supplier',
        supplierName: 'Proveedor sintético',
        unitPurchasePriceMinor: 0,
      );
      await open(tester);
      await enter(tester, 'intake-quantity', '7');
      await tap(tester, keyed('intake-payment-'));
      await tap(tester, find.text('Nequi').last);
      await enter(tester, 'intake-name', 'KNOWN');
      await tap(tester, find.text('Artículo conocido').last);
      expect(value(tester, 'intake-cost'), isEmpty);
      expect(value(tester, 'intake-supplier'), 'Proveedor sintético');
      expect(value(tester, 'intake-quantity'), '7');
      expect(
        tester
            .widget<DropdownButtonFormField<String>>(keyed('intake-payment-'))
            .initialValue,
        'nequi',
      );
      await enter(tester, 'intake-name', 'sin ingreso');
      expect(find.text('Artículo sin ingreso previo'), findsNothing);
      expect(value(tester, 'intake-cost'), isEmpty);
      expect(value(tester, 'intake-supplier'), isEmpty);
      expect(value(tester, 'intake-sku'), isEmpty);
      expect(value(tester, 'intake-pvp'), isEmpty);
      expect(
        tester
            .widget<DropdownButtonFormField<String>>(keyed('intake-category-'))
            .initialValue,
        'item',
      );
      expect(store.products.last.categoryId, 'event');
      await enter(tester, 'intake-name', 'KNOWN');
      await tap(tester, find.text('Artículo conocido').last);
      await enter(tester, 'intake-name', 'Nuevo producto');
      for (final key in [
        'intake-cost',
        'intake-supplier',
        'intake-sku',
        'intake-pvp',
      ]) {
        expect(value(tester, key), isEmpty);
      }
      expect(value(tester, 'intake-quantity'), '7');
      expect(store.preparedCommands, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'editing selected product into a new name clears selected identity and SKU',
    (tester) async {
      store.products.add(
        const CatalogProduct(
          id: 'water',
          name: 'Agua sintética',
          sku: 'WATER',
          categoryId: 'food',
          listPriceMinor: 250000,
        ),
      );
      await open(tester);
      await enter(tester, 'intake-name', 'Agua');
      await tap(tester, find.text('Agua sintética').last);
      await enter(tester, 'intake-name', 'Snack sintético');
      expect(find.byKey(const Key('intake-existing')), findsNothing);
      expect(value(tester, 'intake-sku'), isEmpty);
      expect(value(tester, 'intake-pvp'), isEmpty);
      expect(value(tester, 'intake-cost'), isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'unknown result locks exact form and retry clears only after confirmation',
    (tester) async {
      store.confirmFailure = StateError('lost response');
      store.commitBeforeConfirmFailure = true;
      await open(tester);
      await fill(tester);
      await tap(tester, find.byKey(const Key('intake-submit')));
      final command = store.batchCommands.single;
      expect(store.entries, hasLength(1));
      expect(
        tester
            .widget<TextFormField>(find.byKey(const Key('intake-name')))
            .enabled,
        isFalse,
      );
      expect(value(tester, 'intake-cost'), '1.234,50');
      await tap(
        tester,
        find.byKey(ValueKey('intake-retry-${command.commandId}')),
      );
      expect(store.entries, hasLength(1));
      expect(store.batchEntries, hasLength(1));
      expect(store.confirmedIds, hasLength(1));
      expect(value(tester, 'intake-name'), isEmpty);
      expect(controller.pendingBatches, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'reopened durable pending restores locked values and explicit rejection correction',
    (tester) async {
      store.productDefaults['new-product'] = const ProductIntakeDefaults(
        supplierId: 'other-supplier',
        supplierName: 'Otro proveedor sintético',
        unitPurchasePriceMinor: 900000,
      );
      store.pending.add(
        PreparedStockIntake(
          status: 'rejected',
          rejectionReason: 'Saldo cambió.',
          preparedAtUtc: DateTime.utc(2026, 10, 19),
          command: StockIntakeCommand(
            commandId: 'recover',
            productId: 'new-product',
            productName: 'Agua sintética',
            sku: 'WATER',
            categoryId: 'food',
            supplierName: 'Proveedor sintético',
            unitPurchasePriceMinor: 100000,
            listPriceMinor: 250000,
            quantity: 2,
            paymentOptionId: 'cash',
            occurredAtUtc: DateTime.utc(2026, 10, 19),
          ),
        ),
      );
      await open(tester);
      expect(value(tester, 'intake-name'), 'Agua sintética');
      expect(value(tester, 'intake-quantity'), '2');
      expect(value(tester, 'intake-cost'), '2.000,00');
      expect(value(tester, 'intake-supplier'), 'Proveedor sintético');
      expect(
        tester
            .widget<TextFormField>(find.byKey(const Key('intake-name')))
            .enabled,
        isFalse,
      );
      await tap(tester, find.text('Corregir ingreso'));
      expect(store.discardedIds, ['recover']);
      expect(
        tester
            .widget<TextFormField>(find.byKey(const Key('intake-name')))
            .enabled,
        isTrue,
      );
      await tap(tester, find.byKey(const Key('intake-submit')));
      expect(store.entries, hasLength(1));
      expect(store.preparedCommands.single.commandId, isNot('recover'));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'insufficient funds and fractional quantity do not prepare a purchase',
    (tester) async {
      await open(tester);
      await fill(tester);
      await enter(tester, 'intake-quantity', '10');
      await enter(tester, 'intake-cost', '20.000');
      expect(find.byKey(const Key('intake-insufficient')), findsOneWidget);
      await tap(tester, find.byKey(const Key('intake-submit')));
      expect(store.preparedCommands, isEmpty);
      expect(controller.operationError, contains('no alcanza'));
      await enter(tester, 'intake-quantity', '1,5');
      await tap(tester, find.byKey(const Key('intake-submit')));
      expect(
        find.text('Escribe una cantidad entera positiva.'),
        findsOneWidget,
      );
      expect(store.preparedCommands, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'opening dialog declares real positive money once and uncertain retry is safe',
    (tester) async {
      store.openingFailure = StateError('lost response');
      store.commitBeforeOpeningFailure = true;
      await open(tester);
      await tap(tester, find.byKey(const Key('intake-opening')));
      expect(find.textContaining('dinero real'), findsOneWidget);
      await enter(tester, 'opening-amount', '1.000');
      await tap(tester, find.byKey(const Key('opening-save')));
      final first = store.openingCommands.single;
      expect(find.text('Reintentar el mismo saldo'), findsOneWidget);
      await tap(tester, find.byKey(const Key('opening-save')));
      expect(store.openingCommands.last, same(first));
      expect(find.text('Declarar saldo inicial'), findsNothing);
      expect(controller.pendingOpening, isNull);
      expect(controller.snapshot!.paymentOptions.first.balanceMinor, 1100000);
      await tap(tester, find.byKey(const Key('intake-opening')));
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Nequi'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Efectivo'),
        ),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'total 25000 for ten suggests 3846, manual lower PVP survives input changes and pays Nequi exactly',
    (tester) async {
      await open(tester, moneyScale: 0);
      await enter(tester, 'intake-name', 'Coca cola sintética');
      await category(tester, 'Comestible');
      await enter(tester, 'intake-supplier', 'Proveedor sintético');
      await enter(tester, 'intake-quantity', '10');
      await enter(tester, 'intake-cost', '25000');
      expect(value(tester, 'intake-cost'), '25.000');
      expect(value(tester, 'intake-pvp'), '3.846');
      expect(find.text('PVP sugerido: COP 3.846'), findsOneWidget);
      await enter(tester, 'intake-pvp', '3.500');
      await enter(tester, 'intake-cost', '26.000');
      expect(value(tester, 'intake-pvp'), '3.500');
      await enter(tester, 'intake-cost', '25.000');
      await tap(tester, keyed('intake-payment-'));
      await tap(tester, find.text('Nequi').last);
      await tap(tester, find.byKey(const Key('intake-submit')));
      expect(store.preparedCommands.single.totalPurchasePriceMinor, 25000);
      expect(store.preparedCommands.single.listPriceMinor, 3500);
      expect(store.entries.single.totalCostMinor, 25000);
      expect(
        store.paymentOptions
            .singleWhere((o) => o.label == 'Nequi')
            .balanceMinor,
        475000,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'form fits narrow window and purchases excludes Evento from categories',
    (tester) async {
      await open(tester, size: const Size(400, 900));
      await tap(tester, keyed('intake-category-'));
      expect(find.text('Comestible'), findsOneWidget);
      expect(find.text('Artículo'), findsOneWidget);
      expect(find.text('Evento'), findsNothing);
      await tap(tester, find.text('Artículo'));
      await tester.ensureVisible(find.byKey(const Key('intake-submit')));
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'multiple products keep costs and suggested prices separate from the single actual payment',
    (tester) async {
      await open(tester, size: const Size(1120, 1400));
      await fill(tester);
      await enter(tester, 'intake-name', 'Cocacola sintética');
      await enter(tester, 'intake-cost', '11,34');
      await enter(tester, 'intake-quantity', '12');
      await enter(tester, 'intake-paid', '12,00');
      await tap(tester, find.byKey(const Key('intake-add-product')));
      Future<void> last(String prefix, String text) async {
        final field = keyed('$prefix-').last;
        await tester.ensureVisible(field);
        await tester.enterText(field, text);
        await tester.pumpAndSettle();
      }

      await last('intake-name', 'Agua sintética');
      await last('intake-supplier', 'PTO sintético');
      await last('intake-quantity', '10');
      await last('intake-cost', '0,60');
      expect(
        tester
            .widget<TextFormField>(keyed('intake-pvp-').last)
            .controller!
            .text,
        '0,09',
      );
      await last('intake-pvp', '1,00');
      expect(value(tester, 'intake-paid'), '12,00');
      expect(
        find.text('Diferencia (pagado − costos): COP 0,06'),
        findsOneWidget,
      );
      await tester.ensureVisible(find.byKey(const Key('intake-paid')));
      expect(
        tester.getTopLeft(find.byKey(const Key('intake-paid'))).dx,
        lessThan(tester.getTopLeft(keyed('intake-payment-')).dx),
      );
      await tap(tester, find.byKey(const Key('intake-submit')));
      expect(store.batchEntries, hasLength(1));
      final command = store.batchEntries.single.command;
      expect(command.items.map((item) => item.quantity), [12, 10]);
      expect(command.items.map((item) => item.totalCostMinor), [1134, 60]);
      expect(command.totalPaidMinor, 1200);
      expect(command.differenceMinor, 6);
      expect(store.paymentOptions.first.balanceMinor, 1000000 - 1200);
      expect(find.textContaining('2 productos · Comestible'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'removing a form preserves the remaining product and manual total',
    (tester) async {
      await open(tester);
      await fill(tester);
      await enter(tester, 'intake-paid', '20,00');
      await tap(tester, find.byKey(const Key('intake-add-product')));
      final name = keyed('intake-name-').last;
      await tester.ensureVisible(name);
      await tester.enterText(name, 'Producto restante');
      await tester.pumpAndSettle();
      await tap(tester, keyed('intake-remove-').first);
      expect(value(tester, 'intake-name'), 'Producto restante');
      expect(value(tester, 'intake-paid'), '20,00');
      expect(keyed('intake-remove-'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'existing category prevents mixing categories across purchase forms',
    (tester) async {
      store.products.addAll([
        const CatalogProduct(
          id: 'cola',
          name: 'Cocacola sintética',
          categoryId: 'food',
          listPriceMinor: 3000,
        ),
        const CatalogProduct(
          id: 'magic',
          name: 'Booster sintético',
          categoryId: 'item',
          listPriceMinor: 20000,
        ),
      ]);
      await open(tester);
      await enter(tester, 'intake-name', 'Cocacola');
      await tap(tester, find.text('Cocacola sintética').last);
      expect(
        tester
            .widget<DropdownButtonFormField<String>>(keyed('intake-category-'))
            .initialValue,
        'food',
      );
      await tap(tester, find.byKey(const Key('intake-add-product')));
      final field = keyed('intake-name-').last;
      await tester.ensureVisible(field);
      await tester.enterText(field, 'Booster');
      await tester.pumpAndSettle();
      expect(find.text('Booster sintético'), findsNothing);
      await focusCategoryByTab(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Retira los productos de otra categoría'),
        findsOneWidget,
      );
      expect(
        tester
            .widget<DropdownButtonFormField<String>>(keyed('intake-category-'))
            .initialValue,
        'food',
      );
      expect(store.preparedCommands, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );
}
