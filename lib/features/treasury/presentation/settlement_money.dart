import '../../inventory/presentation/inventory_widgets.dart';
import '../../workspace/domain/business_profile.dart';
import '../../../core/presentation/grouped_number_formatter.dart';

String settlementMoney(
  int whole,
  int delta,
  BusinessProfile profile, {
  bool input = false,
}) {
  if (delta == 0 && !input) return inventoryMoney(whole, profile);
  final exact = BigInt.from(whole) * BigInt.from(100) + BigInt.from(delta);
  final digits = exact.abs().toString().padLeft(3, '0');
  final value =
      "${exact.isNegative ? '-' : ''}${digits.substring(0, digits.length - 2)},${digits.substring(digits.length - 2)}";
  return input
      ? value
      : '${profile.currencyCode} ${GroupedNumberFormatter.format(value)}';
}
