import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:valinor_sanctum_2/core/infrastructure/app_config.dart';
import 'package:valinor_sanctum_2/core/presentation/daily_alerts.dart';
import 'package:valinor_sanctum_2/features/debtors/domain/debtors_store.dart';
import 'package:valinor_sanctum_2/features/debtors/presentation/debt_deadline_alert.dart';
import 'package:valinor_sanctum_2/features/memberships/domain/membership.dart';
import 'package:valinor_sanctum_2/features/memberships/presentation/membership_alerts.dart';

void main() {
  testWidgets(
    'hide each alert independently until midnight in Bogota, including a restart',
    (tester) async {
      final folder = Directory(
        '${AppConfig.repositoryRootPath}/tmp',
      ).createTempSync('alerts-');
      addTearDown(() => folder.deleteSync(recursive: true));
      await tester.binding.setSurfaceSize(const Size(400, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      var opened = 0;
      Widget page(DateTime now) => MaterialApp(
        home: Scaffold(
          body: DailyAlerts(
            databasePath: '${folder.path}/sanctum2.sqlite3',
            day: membershipDay(now),
            child: Column(
              children: [
                DebtDeadlineAlert(
                  people: [
                    DebtorSummary(
                      id: 'a',
                      name: 'Ana',
                      balanceMinor: 500,
                      creditDeadline: DateTime.utc(2027, 1, 10),
                    ),
                  ],
                  now: now,
                  onOpen: () => opened++,
                ),
                MembershipAlerts(
                  members: [
                    Membership(
                      personId: 'b',
                      name: 'Bea',
                      email: '',
                      birthDay: 3,
                      birthMonth: 1,
                      starts: DateTime.utc(2026, 12, 2),
                      ends: DateTime.utc(2027, 1, 2),
                    ),
                  ],
                  now: now,
                  onOpen: () => opened++,
                ),
              ],
            ),
          ),
        ),
      );
      final today = DateTime.utc(2027, 1, 1, 4, 59);
      await tester.pumpWidget(page(today));
      const ids = [
        'debt-deadline-alert',
        'membership-expiry-alert',
        'membership-birthday-alert',
      ];
      for (final id in ids) {
        expect(find.byKey(ValueKey(id)), findsOneWidget);
        await tester.tap(find.byKey(ValueKey('close-$id')));
        await tester.pumpAndSettle();
        expect(find.byKey(ValueKey(id)), findsNothing);
        expect(opened, 0);
        if (id == ids.first) {
          await tester.pumpWidget(const SizedBox());
          await tester.pumpWidget(page(today));
          expect(find.byKey(ValueKey(id)), findsNothing);
        }
      }
      await tester.pumpWidget(page(today.add(const Duration(minutes: 1))));
      for (final id in ids) {
        expect(find.byKey(ValueKey(id)), findsOneWidget);
      }
      await tester.tap(find.byKey(const ValueKey('membership-birthday-alert')));
      expect(opened, 1);
      expect(tester.takeException(), isNull);
    },
  );
}
