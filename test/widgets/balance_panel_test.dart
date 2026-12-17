import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:valinor_sanctum_2/features/discounts/presentation/administration_page.dart';
import 'package:valinor_sanctum_2/features/reports/domain/monthly_balance.dart';
import 'package:valinor_sanctum_2/features/reports/domain/reports_store.dart';
import 'package:valinor_sanctum_2/features/workspace/domain/business_profile.dart';
import 'administration_page_test.dart' show AdminFake;

class _Source implements BalanceStore, GoalStore {
  int? saved;
  @override
  Future<void> saveGoal(DateTime month, int? amount) async {
    saved = amount;
  }

  int calls = 0;
  @override
  Future<List<BalanceMonth>> loadBalance(DateTime nowUtc) async {
    calls++;
    final at = DateTime.utc(2026, 12, 4, 10);
    final builder = BalanceBuilder(DateTime.utc(2026, 12, 14));
    final data = ReportsSnapshot(
      period: ReportPeriod(start: balanceStart, end: at),
      accounts: const [],
      movements: const [],
      transfers: const [],
      expenses: const [],
      debtChanges: const [],
      events: const [],
      sales: [
        ReportSaleLine(
          id: 's',
          documentId: 'order',
          saleLabel: 'Test',
          occurredAtUtc: at,
          productId: 'bulk:sales:magic',
          productName: 'Bulk Magic',
          categoryId: 'a',
          categoryName: 'Artículo',
          quantity: 1,
          salesMinor: 16000,
          costMinor: 0,
          cashMinor: 0,
          transferMinor: 0,
          creditMinor: 16000,
          isEvent: false,
          discountMinor: 4000,
        ),
      ],
      items: [
        ReportItem(
          id: 'legacy-sale:1',
          productName: 'Antiguo',
          occurredAtUtc: DateTime.utc(2025, 12, 3, 12),
          quantity: 2,
          amountMinor: 20000,
          paymentMethod: 'Efectivo',
          isEstimated: true,
        ),
      ],
      debtOpeningMinor: null,
      debtClosingMinor: 16000,
      coverageStartUtc: null,
      openingBalancesKnown: false,
      warnings: const [],
    );
    final months = await builder.finish(
      data,
      DateTime.utc(2026, 10, 28),
      (_, _) async => null,
    );
    months.last.previousCut = BalanceMonth(DateTime.utc(2026, 11), 14, true);
    return months;
  }
}

void main() {
  for (final width in [490.0, 1120.0]) {
    testWidgets(
      'admin opens balance after each unlock and allows discounts at $width',
      (tester) async {
        await tester.binding.setSurfaceSize(Size(width, 1100));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final access = AdminFake()..password = 'test password';
        final data = _Source();
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: AdministrationPage(
                  active: true,
                  store: access,
                  balanceStore: data,
                  profile: BusinessProfile(
                    profileId: 'test',
                    businessName: 'QA',
                    currencyCode: 'COP',
                    moneyScale: 0,
                    timezone: 'America/Bogota',
                    createdAtUtc: DateTime.utc(2026, 10, 28),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        Future<void> tap(Finder f) async {
          await tester.ensureVisible(f);
          await tester.tap(f);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }

        expect(find.text('Balance financiero'), findsNothing);
        expect(find.byKey(const Key('balance-help')), findsNothing);
        await tester.enterText(
          find.byKey(const Key('admin-password')),
          access.password!,
        );
        expect(data.calls, 0);
        await tap(find.byKey(const Key('admin-unlock')));
        expect(data.calls, 1);
        expect(find.byKey(const Key('admin-code')), findsNothing);
        final buttons = [
          for (var i = 0; i < 6; i++)
            tester.getRect(find.byKey(ValueKey('balance-tab-$i'))),
        ];
        expect(buttons.map((r) => r.top).toSet().length, width < 810 ? 2 : 1);
        for (final rect in buttons) {
          expect(rect.width, closeTo(buttons.first.width, 0.01));
          expect(rect.height, buttons.first.height);
        }
        expect(
          tester.getTopLeft(find.text('Diagnóstico del mes')).dy,
          greaterThan(tester.getBottomLeft(find.byType(DataTable)).dy),
        );
        expect(find.text('Ventas, egresos y flujo · 2026'), findsOneWidget);
        Future<void> readHelp(String section, String example) async {
          await tap(find.byTooltip('Ayuda de $section'));
          final help = find.byType(AlertDialog);
          expect(
            find.descendant(of: help, matching: find.text('Ayuda de $section')),
            findsOneWidget,
          );
          expect(
            find.descendant(of: help, matching: find.textContaining(example)),
            findsOneWidget,
          );
          expect(find.text('Cómo leer el historial'), findsOneWidget);
          await tap(find.widgetWithText(TextButton, 'Cerrar'));
          expect(help, findsNothing);
        }

        Future<void> sectionHelp(Map<String, String> sections) async {
          for (final section in sections.entries) {
            await tap(find.byTooltip('¿Qué significa ${section.key}?'));
            expect(
              find.descendant(
                of: find.byType(AlertDialog),
                matching: find.textContaining(section.value),
              ),
              findsOneWidget,
            );
            await tap(find.widgetWithText(TextButton, 'Cerrar'));
          }
        }

        await tap(find.text('Mes anterior completo'));
        expect(find.textContaining('días 1 a 30'), findsOneWidget);
        await tap(find.text('Mismo período'));
        expect(find.textContaining('días 1 a 14'), findsOneWidget);
        await readHelp('Resumen', 'Si pagaste el arriendo con Inversión');
        await sectionHelp({
          'Ventas, egresos y flujo · 2026': 'línea azul',
          'Inventario al cierre': 'unidades que quedan',
          'Comparación mensual': 'Cada fila',
        });
        for (final name in [
          'Ventas netas',
          'Egresos totales',
          'Disponible',
          'Autosostenibilidad',
          'Flujo neto',
          'Ganancia estimada',
          'Deudas por cobrar',
          'Inversión por recuperar',
        ]) {
          await tap(find.byTooltip('¿Qué significa $name?'));
          final help = find.byType(AlertDialog);
          expect(
            find.descendant(of: help, matching: find.text(name)),
            findsOneWidget,
          );
          expect(find.text('Cómo leer el historial'), findsNothing);
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await tester.pumpAndSettle();
          expect(help, findsNothing);
        }
        for (final (tab, label) in [
          'Ventas netas · Diciembre',
          'Egresos y comisiones · Diciembre',
          'Meta de ganancia · Diciembre',
          'Inversión por recuperar · 2026',
          'Deudas por cobrar · 2026',
        ].indexed) {
          await tap(find.byKey(ValueKey('balance-tab-${tab + 1}')));
          await readHelp(
            ['Ventas', 'Egresos', 'Rentabilidad', 'Inversión', 'Cartera'][tab],
            [
              'por cada cuenta cerrada',
              'pagaste por la mercancía',
              'ajustes de inventario se muestran por separado',
              'recuperaste de tu inversión',
              'pagos de deudas',
            ][tab],
          );
          await sectionHelp(
            [
              {
                'Ventas netas · Diciembre': 'ticket promedio',
                'Ventas por medio de pago': 'dividió el pago',
                'Ventas por categoría': 'vendió en pesos',
                'Más vendidos · unidades': 'diez productos',
              },
              {'Egresos y comisiones · Diciembre': 'correcciones de compras'},
              {
                'Datáfono · Diciembre': 'importe bruto',
                'Autosostenibilidad · Diciembre': 'cuánto faltó',
                'Ganancia estimada': 'El margen',
              },
              {'Inversión por recuperar · 2026': 'queda por recuperar'},
              {'Deudas por cobrar · 2026': 'debían los clientes'},
            ][tab],
          );
          expect(find.text(label), findsOneWidget);
          if (tab == 2) {
            await tap(find.text('Definir meta'));
            final field = find.descendant(
              of: find.byType(AlertDialog),
              matching: find.byType(TextFormField),
            );
            await tester.enterText(field, '0');
            await tap(find.text('Guardar meta'));
            expect(find.textContaining('monto positivo'), findsOneWidget);
            await tester.enterText(field, '300000');
            await tap(find.text('Guardar meta'));
            expect(data.saved, 300000);
            await tap(find.text('Editar meta'));
            await tap(find.text('Quitar meta'));
            expect(data.saved, isNull);
          }
          if (tab == 0) expect(find.text('Bulk Magic'), findsOneWidget);
        }
        await tap(find.byKey(const ValueKey('balance-tab-0')));
        await tap(find.byKey(const Key('balance-year')));
        await tap(find.text('2025').last);
        await readHelp('Resumen', 'Autosostenibilidad');
        expect(find.textContaining('1 línea estimada'), findsOneWidget);
        expect(find.text('Rayas = ventas estimadas'), findsOneWidget);
        expect(data.calls, 1);
        await tap(find.text('Códigos de descuento'));
        expect(find.byKey(const Key('admin-code')), findsOneWidget);
        await tap(find.byKey(const Key('admin-lock')));
        expect(find.byKey(const Key('balance-help')), findsNothing);
        expect(find.text('Balance financiero'), findsNothing);
        expect(find.byKey(const Key('admin-password')), findsOneWidget);
        await tester.enterText(
          find.byKey(const Key('admin-password')),
          access.password!,
        );
        await tap(find.byKey(const Key('admin-unlock')));
        expect(find.byKey(const Key('balance-help')), findsOneWidget);
        expect(data.calls, 2);
      },
    );
  }
}
