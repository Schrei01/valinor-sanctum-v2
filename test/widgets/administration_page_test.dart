import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:valinor_sanctum_2/features/discounts/domain/discount_store.dart';
import 'package:valinor_sanctum_2/features/discounts/presentation/administration_page.dart';
import 'package:valinor_sanctum_2/features/workspace/domain/business_profile.dart';

class AdminFake implements DiscountsStore {
  String? password;
  bool unlocked = false;
  int lockCount = 0;
  int createPasswordCount = 0;
  final codes = <DiscountCode>[];
  @override
  bool get isUnlocked => unlocked;
  @override
  Future<bool> hasPassword() async => password != null;
  @override
  Future<void> createPassword(String password) async {
    createPasswordCount++;
    this.password = password;
    unlocked = true;
  }

  @override
  Future<bool> unlock(String password) async =>
      unlocked = this.password == password;
  @override
  void lock() {
    lockCount++;
    unlocked = false;
  }

  @override
  Future<void> changePassword(
    String currentPassword,
    String newPassword,
  ) async {
    if (!unlocked || currentPassword != password) {
      throw const DiscountException('La contraseña actual no es correcta.');
    }
    password = newPassword;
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
    if (!unlocked) throw const DiscountException('Acceso cerrado');
    codes.add(code);
  }

  @override
  Future<void> setActive(String id, int expectedRevision, bool active) async {
    if (!unlocked) throw const DiscountException('Acceso cerrado');
    final i = codes.indexWhere((c) => c.id == id);
    codes[i] = DiscountCode.fromJson({
      ...codes[i].toJson(),
      'isActive': active,
      'revision': expectedRevision + 1,
    });
  }

  @override
  Future<DiscountCode> findCode(String code) async =>
      codes.singleWhere((c) => c.code == code);
}

void main() {
  final profile = BusinessProfile(
    profileId: 'test',
    businessName: 'Valinor de prueba',
    currencyCode: 'COP',
    moneyScale: 0,
    timezone: 'America/Bogota',
    createdAtUtc: DateTime.utc(2026, 12, 12),
  );
  const password = 'Mi contraseña de prueba';

  Future<void> page(
    WidgetTester tester,
    AdminFake store, {
    bool active = true,
    double width = 1100,
  }) async {
    tester.view.physicalSize = Size(width, 1400);
    tester.view.devicePixelRatio = 1;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: AdministrationPage(
              store: store,
              profile: profile,
              active: active,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> login(WidgetTester tester) async {
    await tester.enterText(find.byKey(const Key('admin-password')), password);
    await tester.tap(find.byKey(const Key('admin-unlock')));
    await tester.pumpAndSettle();
  }

  tearDown(() {
    TestWidgetsFlutterBinding.ensureInitialized()
        .handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  });

  testWidgets(
    'first password requires confirmation and never ships a default password',
    (tester) async {
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = AdminFake();
      await page(tester, store);
      expect(find.text('Crear contraseña'), findsOneWidget);
      expect(
        tester
            .widget<TextFormField>(find.byKey(const Key('admin-password')))
            .controller!
            .text,
        isEmpty,
      );
      await tester.enterText(find.byKey(const Key('admin-password')), password);
      await tester.enterText(
        find.byKey(const Key('admin-password-confirmation')),
        'otra',
      );
      await tester.tap(find.byKey(const Key('admin-unlock')));
      await tester.pumpAndSettle();
      expect(store.createPasswordCount, 0);
      expect(find.text('Las contraseñas no coinciden.'), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('admin-password-confirmation')),
        password,
      );
      await tester.tap(find.byKey(const Key('admin-unlock')));
      await tester.pumpAndSettle();
      expect(store.createPasswordCount, 1);
      expect(find.text('Crear código de descuento'), findsOneWidget);
      expect(find.byKey(const Key('admin-password')), findsNothing);
    },
  );

  testWidgets(
    'admin creates code with selected categories and toggles without deleting history',
    (tester) async {
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = AdminFake()..password = password;
      await page(tester, store);
      await login(tester);
      await tester.enterText(find.byKey(const Key('admin-code')), 'ELFICO10');
      await tester.enterText(find.byKey(const Key('admin-value')), '10');
      await tester.enterText(find.byKey(const Key('admin-max-uses')), '3');
      await tester.tap(find.byKey(const Key('admin-create-code')));
      await tester.pumpAndSettle();
      expect(store.codes, isEmpty);
      expect(find.text('Selecciona al menos una categoría.'), findsOneWidget);
      await tester.tap(find.byKey(const Key('admin-category-food')));
      await tester.tap(find.byKey(const Key('admin-create-code')));
      await tester.pumpAndSettle();
      final code = store.codes.single;
      expect(code.kind, DiscountKind.percentage);
      expect(code.value, 10);
      expect(code.categoryIds, ['food']);
      expect(code.maxUses, 3);
      expect(code.startsAtUtc, isNull);
      expect(code.endsAtUtc, isNull);
      await tester.ensureVisible(
        find.byKey(ValueKey('admin-toggle-${code.id}')),
      );
      await tester.tap(find.byKey(ValueKey('admin-toggle-${code.id}')));
      await tester.pumpAndSettle();
      expect(store.codes, hasLength(1));
      expect(store.codes.single.isActive, isFalse);
      expect(store.codes.single.revision, 2);
      expect(find.text('Usos: 0 / 3'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'rebuild retains session but leaving section and app inactivity lock it',
    (tester) async {
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = AdminFake()..password = password;
      await page(tester, store);
      await login(tester);
      await page(tester, store);
      expect(store.isUnlocked, isTrue);
      expect(find.byKey(const Key('admin-password')), findsNothing);
      await page(tester, store, active: false);
      expect(store.isUnlocked, isFalse);
      await page(tester, store);
      await login(tester);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      expect(store.isUnlocked, isFalse);
      expect(find.byKey(const Key('admin-password')), findsOneWidget);
      expect(
        tester
            .widget<TextFormField>(find.byKey(const Key('admin-password')))
            .controller!
            .text,
        isEmpty,
      );
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(store.isUnlocked, isFalse);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'password change checks repeated input and uses current password',
    (tester) async {
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = AdminFake()..password = password;
      await page(tester, store);
      await login(tester);
      await tester.tap(find.byKey(const Key('admin-change-password')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('admin-current-password')),
        password,
      );
      await tester.enterText(
        find.byKey(const Key('admin-new-password')),
        'Una nueva contraseña',
      );
      await tester.enterText(
        find.byKey(const Key('admin-new-password-confirmation')),
        'diferente',
      );
      await tester.tap(find.byKey(const Key('admin-save-password')));
      await tester.pumpAndSettle();
      expect(store.password, password);
      expect(find.text('Las contraseñas nuevas no coinciden.'), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('admin-new-password-confirmation')),
        'Una nueva contraseña',
      );
      await tester.tap(find.byKey(const Key('admin-save-password')));
      await tester.pumpAndSettle();
      expect(store.password, 'Una nueva contraseña');
      expect(find.text('Contraseña actualizada.'), findsOneWidget);
    },
  );

  testWidgets('code form fits a narrow window', (tester) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = AdminFake()..password = password;
    await page(tester, store, width: 500);
    await login(tester);
    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('admin-create-code')), findsOneWidget);
  });

  test(
    'discount dates include the final business day across month and year',
    () {
      final day = DateTime(2026, 12, 31);
      expect(discountDayBoundaryUtc(day), DateTime.utc(2026, 12, 31, 5));
      expect(
        discountDayBoundaryUtc(day, exclusiveEnd: true),
        DateTime.utc(2027, 1, 1, 5),
      );
    },
  );
}
