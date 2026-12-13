import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:valinor_sanctum_2/features/quick_sales/application/quick_sales_controller.dart';
import 'package:valinor_sanctum_2/features/quick_sales/domain/quick_sales_store.dart';
import 'package:valinor_sanctum_2/features/quick_sales/presentation/quick_sales_page.dart';
import 'package:valinor_sanctum_2/features/workspace/domain/business_profile.dart';

import '../support/fake_quick_sales_store.dart';

void main() {
  testWidgets('deleting the middle row keeps its neighbours and Ctrl+J '
      'adds a fresh row before checkout', (tester) async {
    final till = await _Till.open(tester);
    final account = await till.newAccount();
    final first = till.account(account).lines.single.id;
    await till.choose(first, 'sint', 'water', 2, tab: true);
    final middle = await till.addLine(account);
    await till.choose(middle, 'sint', 'snack', 9, down: true);
    final last = await till.addLine(account);
    await till.choose(last, 'snack', 'snack', 3);
    await till.saved(account, [
      (first, 'water', '2'),
      (middle, 'snack', '9'),
      (last, 'snack', '3'),
    ]);

    await till.tap('quick-remove-line-$middle');
    expect(till.field('product', middle), findsNothing);
    await till.saved(account, [(first, 'water', '2'), (last, 'snack', '3')]);
    await till.choose(last, 'agua', 'water', 4, tab: true);
    final extra = await till.addLine(account);
    expect({first, middle, last}, isNot(contains(extra)));
    await till.choose(extra, 'sint', 'snack', 1, down: true);
    await till.saved(account, [
      (first, 'water', '2'),
      (last, 'water', '4'),
      (extra, 'snack', '1'),
    ]);
    till.checkStock(20, 30);
    expect(till.store.preparedIds, isEmpty);
    await till.tap('quick-register-$account');
    till.checkStock(14, 29);
    expect(till.store.sales.single.result.totalMinor, 2000000);
    expect(till.store.sales.single.lines.map((l) => l.quantity), [2, 4, 1]);
    expect(till.store.confirmedIds, hasLength(1));
  });

  testWidgets('discarding the middle account and replacing the only row '
      'never moves a selection or quantity across accounts', (tester) async {
    final till = await _Till.open(tester);
    final oldest = await till.newAccount();
    final first = till.account(oldest).lines.single.id;
    await till.choose(first, 'agua', 'water', 7);
    final middle = await till.newAccount();
    final canceled = till.account(middle).lines.single.id;
    await till.choose(canceled, 'snack', 'snack', 8, tab: true);
    final newest = await till.newAccount();
    final last = till.account(newest).lines.single.id;
    await till.choose(last, 'sint', 'snack', 3, down: true);
    await till.saved(middle, [(canceled, 'snack', '8')]);
    await till.tap('quick-remove-account-$middle');
    await tester.tap(find.text('Quitar cuenta').last);
    await tester.pumpAndSettle();
    expect(till.store.accounts.map((a) => a.id), isNot(contains(middle)));
    expect(till.field('product', canceled), findsNothing);
    await till.tap('quick-remove-line-$first');
    final replacement = till.account(oldest).lines.single;
    expect(replacement.id, isNot(first));
    expect(replacement.productId, isNull);
    expect(replacement.quantityText, '1');
    await till.choose(
      replacement.id,
      'sint',
      'water',
      2,
      tab: true,
      down: true,
    );
    await till.saved(newest, [(last, 'snack', '3')]);
    await till.saved(oldest, [(replacement.id, 'water', '2')]);
    till.checkStock(20, 30);
    await till.tap('quick-register-$oldest');
    till.checkStock(18, 30);
    await till.choose(last, 'agua', 'water', 1);
    await till.saved(newest, [(last, 'water', '1')]);
    await till.tap('quick-register-$newest');
    till.checkStock(17, 30);
    expect(till.store.balances['cash-account'], 900000);
    expect(till.store.confirmedIds.toSet(), hasLength(2));
  });

  testWidgets(
    'deleting row two preserves the unsubmitted search on row three',
    (tester) async {
      final till = await _Till.open(tester);
      final account = await till.newAccount();
      final first = till.account(account).lines.single.id;
      await till.choose(first, 'agua', 'water', 1, tab: true);
      final middle = await till.addLine(account);
      await till.choose(middle, 'snack', 'snack', 2);
      final last = await till.addLine(account);
      final search = till.field('product', last);
      await tester.enterText(search, 'sna');
      await tester.pumpAndSettle();
      await till.tap('quick-remove-line-$middle');
      expect(till.account(account).lines.map((l) => l.id), [first, last]);
      expect(till.account(account).lines.last.productId, isNull);
      expect(tester.widget<TextField>(search).controller!.text, 'sna');
      await till.choose(last, 'snack', 'snack', 3);
      await till.saved(account, [(first, 'water', '1'), (last, 'snack', '3')]);
      till.checkStock(20, 30);
    },
  );

  testWidgets('a new search resets the prior arrow highlight before Enter', (
    tester,
  ) async {
    final till = await _Till.open(tester);
    final account = await till.newAccount();
    final line = till.account(account).lines.single.id;
    await till.choose(line, 'sint', 'snack', 3, down: true);
    await till.choose(line, 'sin', 'water', 2);
    await till.saved(account, [(line, 'water', '2')]);
    till.checkStock(20, 30);
  });

  testWidgets(
    'Enter skips an item sold out in another account while searching',
    (tester) async {
      final till = await _Till.open(tester);
      final id = await till.newAccount();
      final line = till.account(id).lines.single.id;
      await tester.enterText(till.field('product', line), 'sint');
      await tester.pumpAndSettle();
      expect(find.widgetWithText(ListTile, 'Agua sintética'), findsOneWidget);
      till.store.stock.removeWhere((row) => row.productId == 'water');
      await till.controller.load();
      await tester.pumpAndSettle();
      expect(find.widgetWithText(ListTile, 'Agua sintética'), findsNothing);
      expect(find.widgetWithText(ListTile, 'Snack sintético'), findsOneWidget);
      await till.submit(false);
      await till.saved(id, [(line, 'snack', '1')]);
      till.expectFocus('quantity', line);
    },
  );

  for (final tab in [true, false]) {
    final key = tab ? 'Tab' : 'Enter';
    testWidgets(
      '$key never revives the last result when the new query has no match',
      (tester) async {
        final till = await _Till.open(tester);
        final id = await till.newAccount();
        final line = till.account(id).lines.single.id;
        final field = till.field('product', line);
        await tester.enterText(field, 'agua');
        await tester.pumpAndSettle();
        tester.testTextInput.enterText('agotado-xyz');
        await tester.idle();
        await till.submit(tab);
        expect(till.account(id).lines.single.productId, isNull);
        expect(tester.widget<TextField>(field).controller!.text, 'agotado-xyz');
        expect(await till.controller.register(id), isFalse);
        await tester.pumpAndSettle();
        till.checkStock(20, 30);
        expect(till.store.confirmedIds, isEmpty);
      },
    );
    testWidgets('$key immediately after replacing the search uses the latest '
        'query even before the overlay repaints', (tester) async {
      final till = await _Till.open(tester);
      final id = await till.newAccount();
      final line = till.account(id).lines.single.id;
      await tester.enterText(till.field('product', line), 'agua');
      await tester.pumpAndSettle();
      expect(find.widgetWithText(ListTile, 'Agua sintética'), findsOneWidget);
      // A fast cashier can type and submit within the same frame.
      tester.testTextInput.enterText('snack');
      await tester.idle(); // Deliver the input event without drawing a frame.
      await till.submit(tab);
      expect(till.account(id).lines.single.productId, 'snack');
      till.expectFocus('quantity', line);
      await till.saved(id, [(line, 'snack', '1')]);
      till.checkStock(20, 30);
    });
  }
}

class _Till {
  _Till(this.tester);
  final WidgetTester tester;
  final store = FakeQuickSalesStore();
  late final controller = QuickSalesController(store: store);

  static Future<_Till> open(WidgetTester tester) async {
    final till = _Till(tester);
    await tester.binding.setSurfaceSize(const Size(1450, 2100));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    addTearDown(till.controller.dispose);
    await till.controller.load();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: QuickSalesPage(
              controller: till.controller,
              profile: BusinessProfile(
                profileId: 'qa',
                businessName: 'Prueba de ventas',
                currencyCode: 'COP',
                moneyScale: 2,
                timezone: 'America/Bogota',
                createdAtUtc: DateTime.utc(2026),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return till;
  }

  QuickSaleAccount account(String id) =>
      controller.accounts.singleWhere((a) => a.id == id);

  Finder field(String kind, String line) =>
      find.byKey(ValueKey('quick-$kind-$line'));

  void expectFocus(String kind, String line) {
    final input = tester.widget<TextField>(field(kind, line));
    expect(input.focusNode!.hasPrimaryFocus, isTrue, reason: '$kind $line');
    expect(tester.testTextInput.hasAnyClients, isTrue);
  }

  Future<void> tap(String key) async {
    final button = find.byKey(ValueKey(key));
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
  }

  Future<String> newAccount() async {
    await tap('quick-new-account');
    final created = controller.accounts.first;
    expectFocus('product', created.lines.single.id);
    return created.id;
  }

  Future<String> addLine(String owner) async {
    final size = account(owner).lines.length;
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyJ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(account(owner).lines, hasLength(size + 1));
    final id = account(owner).lines.last.id;
    expectFocus('product', id);
    return id;
  }

  Future<void> submit(bool tab) async {
    if (tab) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    } else {
      await tester.testTextInput.receiveAction(TextInputAction.done);
    }
    await tester.pumpAndSettle();
  }

  Future<void> choose(
    String line,
    String query,
    String expected,
    int quantity, {
    bool tab = false,
    bool down = false,
  }) async {
    final input = field('product', line);
    await tester.ensureVisible(input);
    await tester.enterText(input, query);
    await tester.pumpAndSettle();
    if (down) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
    }
    await submit(tab);
    expectFocus('quantity', line);
    final product = store.products.singleWhere((p) => p.id == expected);
    expect(tester.widget<TextField>(input).controller!.text, product.name);
    // Do not focus the quantity with enterText(Finder, ...). That would
    // conceal a detached input connection after keyboard selection.
    tester.testTextInput.enterText('$quantity');
    await tester.pumpAndSettle();
    final edited = controller.accounts
        .expand((a) => a.lines)
        .singleWhere((l) => l.id == line);
    expect(edited.productId, expected);
    expect(edited.unitPriceMinor, product.listPriceMinor);
    expect(edited.quantityText, '$quantity');
  }

  Future<void> saved(String id, List<(String, String, String)> expected) async {
    expect(await controller.flushAll(), isTrue);
    await tester.pumpAndSettle();
    final draft = store.accounts.singleWhere((a) => a.id == id);
    expect(
      draft.lines.map((l) => (l.id, l.productId, l.quantityText)),
      expected,
    );
    for (final (line, product, quantity) in expected) {
      final name = store.products.singleWhere((p) => p.id == product).name;
      expect(
        tester.widget<TextField>(field('product', line)).controller!.text,
        name,
      );
      expect(
        tester.widget<TextField>(field('quantity', line)).controller!.text,
        quantity,
      );
    }
  }

  void checkStock(int water, int snack) {
    expect(
      {for (final p in store.stock) p.productId: p.quantity},
      {'water': water, 'snack': snack},
    );
  }
}
