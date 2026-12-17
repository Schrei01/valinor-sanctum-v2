import 'package:flutter/material.dart';
import 'package:valinor_sanctum_2/features/debtors/presentation/debt_deadline_alert.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:valinor_sanctum_2/features/debtors/domain/credit_policy.dart';
import 'package:valinor_sanctum_2/features/debtors/presentation/credit_alert_listener.dart';
import 'package:valinor_sanctum_2/features/debtors/application/debtors_controller.dart';
import 'package:valinor_sanctum_2/features/debtors/domain/debtors_store.dart';
import '../support/fake_debtors_store.dart';

void main() {
  testWidgets(
    'deadline banner covers the final fifteen Bogota days and lists nearest first',
    (tester) async {
      var opened = false;
      DebtorSummary debtor(String name, int day, {int balance = 100}) =>
          DebtorSummary(
            id: name,
            name: name,
            balanceMinor: balance,
            creditDeadline: DateTime.utc(2027, 1, day),
          );
      final ana = debtor('Ana', 15);
      expect(ana.deadlineNotice(DateTime.utc(2026, 12, 31, 4, 59)), isNull);
      expect(
        ana.deadlineNotice(DateTime.utc(2027, 1, 15, 4, 59)),
        contains('mañana'),
      );
      expect(ana.deadlineNotice(DateTime.utc(2027, 1, 15, 5)), isNull);
      Widget page(List<DebtorSummary> people) => MaterialApp(
        home: Scaffold(
          body: DebtDeadlineAlert(
            people: people,
            now: DateTime.utc(2026, 12, 31, 5),
            onOpen: () {
              opened = true;
            },
          ),
        ),
      );
      await tester.pumpWidget(
        page([
          ana,
          debtor('Bea', 1),
          debtor('Paz', 7, balance: 0),
          debtor('Leo', 16),
        ]),
      );
      expect(find.textContaining('Bea · Vence mañana'), findsOneWidget);
      await tester.tap(find.byKey(const Key('debt-deadline-alert')));
      await tester.pumpAndSettle();
      expect(find.text('Vence en 15 días (15/01/2027)'), findsOneWidget);
      expect(find.text('Paz'), findsNothing);
      expect(find.text('Leo'), findsNothing);
      await tester.tap(find.text('Ver deudores'));
      await tester.pumpAndSettle();
      expect(opened, isTrue);
      await tester.pumpWidget(page([debtor('Ana', 15, balance: 0)]));
      expect(find.byKey(const Key('debt-deadline-alert')), findsNothing);
    },
  );

  testWidgets(
    'loan dialog can close after a rejected confirmation without closing the credit warning',
    (tester) async {
      const channel = MethodChannel('valinor/alerts');
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        (_) async => null,
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          channel,
          null,
        ),
      );
      final store = _BlockedDebtors();
      store.people.add(
        const DebtorSummary(
          id: 'person',
          name: 'Persona',
          balanceMinor: 260000,
        ),
      );
      final controller = DebtorsController(store: store);
      addTearDown(controller.dispose);
      await controller.load();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CreditAlertListener(
              alert: controller.creditAlert,
              child: Builder(
                builder: (context) => FilledButton(
                  child: const Text('Abrir préstamo'),
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (dialogContext) => AlertDialog(
                      key: const Key('loan-dialog'),
                      content: FilledButton(
                        child: const Text('Confirmar préstamo'),
                        onPressed: () async {
                          await controller.submit(
                            DebtorCommand(
                              commandId: 'pending-loan',
                              kind: 'loan',
                              debtorId: 'person',
                              amountMinor: 1000,
                              paymentOptionId: 'investment',
                              occurredAtUtc: DateTime.utc(2026, 12, 1, 16),
                            ),
                          );
                          if (dialogContext.mounted &&
                              controller.snapshot!.pending.isNotEmpty) {
                            Navigator.pop(dialogContext);
                          }
                        },
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Abrir préstamo'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirmar préstamo'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('loan-dialog')), findsNothing);
      expect(find.byKey(const Key('credit-block-dialog')), findsOneWidget);
      expect(controller.snapshot!.pending, hasLength(1));
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Entendido'));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
    },
  );
  for (final width in [400.0, 1120.0]) {
    testWidgets(
      'blocked credit sounds once and explains both reasons at width $width',
      (tester) async {
        await tester.binding.setSurfaceSize(Size(width, 700));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        var sounds = 0;
        const channel = MethodChannel('valinor/alerts');
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          channel,
          (call) async {
            expect(call.method, 'creditBlocked');
            sounds++;
            return null;
          },
        );
        addTearDown(
          () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            channel,
            null,
          ),
        );
        final alert = ValueNotifier<CreditBlock?>(null);
        addTearDown(alert.dispose);
        final status = CreditPolicy.evaluate(
          initialMinor: 260000,
          limitMinor: 250000,
          movements: const [],
          nowUtc: DateTime.utc(2027, 1, 15, 5),
        );
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: CreditAlertListener(
                alert: alert,
                child: FilledButton(
                  onPressed: () =>
                      alert.value = CreditBlock('Persona de prueba', status),
                  child: const Text('Registrar venta'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Registrar venta'));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('credit-block-dialog')), findsOneWidget);
        expect(find.textContaining('250.000'), findsOneWidget);
        expect(find.textContaining('45 días'), findsOneWidget);
        expect(sounds, 1);
        expect(tester.takeException(), isNull);
        await tester.pump();
        expect(sounds, 1);
        await tester.tap(find.text('Entendido'));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('credit-block-dialog')), findsNothing);
        await tester.tap(find.text('Registrar venta'));
        await tester.pumpAndSettle();
        expect(sounds, 2);
        await tester.tap(find.text('Entendido'));
        await tester.pumpAndSettle();
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
}

class _BlockedDebtors extends FakeDebtorsStore {
  @override
  Future<String> confirm(String id) async {
    final block = CreditBlock(
      'Persona',
      CreditPolicy.evaluate(
        initialMinor: 260000,
        limitMinor: 250000,
        movements: const [],
        nowUtc: DateTime.utc(2026, 12, 1, 16),
      ),
    );
    throw DebtorsValidationException(block.message, creditBlock: block);
  }

  @override
  Future<DebtorsSnapshot> load() async {
    if (requests.isNotEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    return super.load();
  }
}
