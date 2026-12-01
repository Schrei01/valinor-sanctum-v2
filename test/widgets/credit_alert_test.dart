import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:valinor_sanctum_2/features/debtors/domain/credit_policy.dart';
import 'package:valinor_sanctum_2/features/debtors/presentation/credit_alert_listener.dart';

void main() {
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
