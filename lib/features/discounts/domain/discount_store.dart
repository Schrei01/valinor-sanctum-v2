import '../../../core/domain/money.dart';

enum DiscountKind { percentage, fixed }

class DiscountCode {
  DiscountCode({
    required this.id,
    required this.code,
    required this.kind,
    required this.value,
    required List<String> categoryIds,
    this.startsAtUtc,
    this.endsAtUtc,
    this.maxUses,
    this.isActive = true,
    this.revision = 1,
    this.usedCount = 0,
  }) : categoryIds = List.unmodifiable(categoryIds);

  final String id, code;
  final DiscountKind kind;

  /// Whole percentage (1..100), or fixed amount in profile minor units.
  final int value, revision, usedCount;
  final List<String> categoryIds;
  final DateTime? startsAtUtc, endsAtUtc;
  final int? maxUses;
  final bool isActive;

  bool availableAt(DateTime utc) =>
      isActive &&
      (startsAtUtc == null || !utc.isBefore(startsAtUtc!)) &&
      (endsAtUtc == null || utc.isBefore(endsAtUtc!)) &&
      (maxUses == null || usedCount < maxUses!);

  Map<String, Object?> toJson() => {
    'id': id,
    'code': code,
    'kind': kind.name,
    'value': value,
    'categoryIds': categoryIds,
    'startsAtUtc': startsAtUtc?.toUtc().toIso8601String(),
    'endsAtUtc': endsAtUtc?.toUtc().toIso8601String(),
    'maxUses': maxUses,
    'isActive': isActive,
    'revision': revision,
    'usedCount': usedCount,
  };

  factory DiscountCode.fromJson(Map<String, dynamic> json) => DiscountCode(
    id: json['id'] as String,
    code: json['code'] as String,
    kind: DiscountKind.values.byName(json['kind'] as String),
    value: json['value'] as int,
    categoryIds: (json['categoryIds'] as List).cast<String>(),
    startsAtUtc: json['startsAtUtc'] == null
        ? null
        : DateTime.parse(json['startsAtUtc'] as String).toUtc(),
    endsAtUtc: json['endsAtUtc'] == null
        ? null
        : DateTime.parse(json['endsAtUtc'] as String).toUtc(),
    maxUses: json['maxUses'] as int?,
    isActive: json['isActive'] as bool? ?? true,
    revision: json['revision'] as int? ?? 1,
    usedCount: json['usedCount'] as int? ?? 0,
  );
}

class DiscountCategory {
  const DiscountCategory(this.id, this.name);
  final String id, name;
}

class DiscountLine {
  const DiscountLine({
    required this.id,
    required this.categoryId,
    required this.grossMinor,
  });
  final String id;
  final String? categoryId;
  final BigInt grossMinor;
}

/// Exact proportional allocation. Ties follow the displayed line order.
/// The fixed amount is capped at the eligible subtotal; no negative prices.
Map<String, int> allocateDiscount(DiscountCode rule, List<DiscountLine> lines) {
  final eligible = lines
      .where(
        (l) =>
            rule.categoryIds.contains(l.categoryId) &&
            l.grossMinor > BigInt.zero,
      )
      .toList();
  final subtotal = eligible.fold(BigInt.zero, (s, l) => s + l.grossMinor);
  if (subtotal == BigInt.zero) return const {};
  if (rule.value <= 0 ||
      (rule.kind == DiscountKind.percentage && rule.value > 100) ||
      subtotal > Money.maxMinorUnits) {
    throw const DiscountException(
      'Revisa el valor del descuento y los importes de la cuenta.',
    );
  }
  var amount = rule.kind == DiscountKind.percentage
      ? (subtotal * BigInt.from(rule.value) + BigInt.from(50)) ~/
            BigInt.from(100)
      : BigInt.from(rule.value);
  if (amount > subtotal) amount = subtotal;
  if (amount == BigInt.zero) return const {};
  final values = [for (final l in eligible) l.grossMinor * amount ~/ subtotal];
  final order = List.generate(eligible.length, (i) => i)
    ..sort((a, b) {
      final n = (eligible[b].grossMinor * amount % subtotal).compareTo(
        eligible[a].grossMinor * amount % subtotal,
      );
      return n == 0 ? a.compareTo(b) : n;
    });
  var remainder = amount - values.fold(BigInt.zero, (s, v) => s + v);
  for (final i in order) {
    if (remainder == BigInt.zero) break;
    values[i] += BigInt.one;
    remainder -= BigInt.one;
  }
  return Map.unmodifiable({
    for (var i = 0; i < eligible.length; i++)
      if (values[i] > BigInt.zero) eligible[i].id: values[i].toInt(),
  });
}

abstract interface class DiscountsStore {
  bool get isUnlocked;
  Future<bool> hasPassword();
  Future<void> createPassword(String password);
  Future<bool> unlock(String password);
  void lock();
  Future<void> changePassword(String currentPassword, String newPassword);
  Future<List<DiscountCode>> loadCodes();
  Future<List<DiscountCategory>> loadCategories();
  Future<void> createCode(DiscountCode code);
  Future<void> setActive(String id, int expectedRevision, bool active);

  /// Available to the cashier without granting administration access.
  Future<DiscountCode> findCode(String code);
}

class DiscountException implements Exception {
  const DiscountException(this.message);
  final String message;
  @override
  String toString() => message;
}
