import 'dart:async';
import 'package:valinor_sanctum_2/features/discounts/domain/discount_store.dart';

class FakeSalesDiscountsStore implements DiscountsStore {
  final codes = <DiscountCode>[];
  Completer<void>? gate;
  int lookups = 0;
  @override
  Future<DiscountCode> findCode(String code) async {
    lookups++;
    await gate?.future;
    return codes
            .where((c) => c.code == code.trim().toUpperCase())
            .firstOrNull ??
        (throw const DiscountException('Código no encontrado.'));
  }

  @override
  bool get isUnlocked => false;
  @override
  Future<bool> hasPassword() async => true;
  @override
  Future<void> createPassword(String password) async =>
      throw UnimplementedError();
  @override
  Future<bool> unlock(String password) async => false;
  @override
  void lock() {}
  @override
  Future<void> changePassword(
    String currentPassword,
    String newPassword,
  ) async => throw UnimplementedError();
  @override
  Future<List<DiscountCode>> loadCodes() async => throw UnimplementedError();
  @override
  Future<List<DiscountCategory>> loadCategories() async =>
      throw UnimplementedError();
  @override
  Future<void> createCode(DiscountCode code) async =>
      throw UnimplementedError();
  @override
  Future<void> setActive(String id, int expectedRevision, bool active) async =>
      throw UnimplementedError();
}
