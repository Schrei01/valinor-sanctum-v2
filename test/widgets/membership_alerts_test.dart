import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:valinor_sanctum_2/features/memberships/domain/membership.dart';
import 'package:valinor_sanctum_2/features/memberships/presentation/membership_alerts.dart';
import 'package:valinor_sanctum_2/features/memberships/presentation/memberships_page.dart';

void main() {
  testWidgets('expiry notice ends at Bogota midnight after one expired day', (
    tester,
  ) async {
    final person = Membership(
      personId: 'a',
      name: 'Ana',
      email: '',
      starts: DateTime.utc(2026, 12, 1),
      ends: DateTime.utc(2027, 1, 1),
    );
    for (final (now, status) in [
      (DateTime.utc(2026, 12, 29, 4, 59), null),
      (DateTime.utc(2026, 12, 29, 5), 'Por vencer · 3 días'),
      (DateTime.utc(2027, 1, 1, 5), 'Vence hoy'),
      (DateTime.utc(2027, 1, 2, 5), 'Vencida'),
      (DateTime.utc(2027, 1, 3, 4, 59), 'Vencida'),
      (DateTime.utc(2027, 1, 3, 5), null),
    ]) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MembershipAlerts(members: [person], now: now, onOpen: () {}),
          ),
        ),
      );
      expect(
        find.byKey(const ValueKey('membership-expiry-alert')),
        status == null ? findsNothing : findsOneWidget,
      );
      if (status != null) {
        expect(find.textContaining('Ana · $status'), findsOneWidget);
      }
    }
    expect(person.statusAt(DateTime.utc(2027, 1, 3, 5)), 'Vencida');
  });

  for (final width in [1120.0, 400.0]) {
    testWidgets(
      'birthday alerts include expired and never-paid people at $width',
      (tester) async {
        await tester.binding.setSurfaceSize(Size(width, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final now = DateTime.utc(2026, 12, 28, 17);
        final expired = Membership(
          personId: 'expired',
          name: 'Vencida',
          email: '',
          birthDay: 28,
          birthMonth: 12,
          starts: DateTime.utc(2026, 10, 1),
          ends: DateTime.utc(2026, 11, 1),
        );
        const unpaid = Membership(
          personId: 'unpaid',
          name: 'Sin mensualidad',
          email: '',
          birthDay: 4,
          birthMonth: 1,
        );
        var opened = 0;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Column(
                children: [
                  MembershipAlerts(
                    members: [
                      unpaid,
                      expired,
                      const Membership(
                        personId: 'later',
                        name: 'Fuera del rango',
                        email: '',
                        birthDay: 5,
                        birthMonth: 1,
                      ),
                      const Membership(
                        personId: 'none',
                        name: 'Sin fecha',
                        email: '',
                      ),
                    ],
                    now: now,
                    onOpen: () => opened++,
                  ),
                  MembershipBenefitsPanel(member: unpaid),
                ],
              ),
            ),
          ),
        );
        expect(
          find.byKey(const ValueKey('membership-expiry-alert')),
          findsNothing,
        );
        final birthday = find.byKey(
          const ValueKey('membership-birthday-alert'),
        );
        expect(birthday, findsOneWidget);
        final text = tester
            .widget<Text>(
              find.descendant(of: birthday, matching: find.byType(Text)).first,
            )
            .data!;
        expect(text, contains('Vencida · Cumpleaños hoy'));
        expect(text, contains('Sin mensualidad · Cumpleaños en 7 días'));
        expect(text, isNot(contains('Fuera del rango')));
        expect(text, isNot(contains('Sin fecha')));
        expect(
          text.indexOf('Vencida'),
          lessThan(text.indexOf('Sin mensualidad')),
        );
        await tester.tap(birthday);
        expect(opened, 1);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
