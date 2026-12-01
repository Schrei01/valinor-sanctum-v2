part of 'stock_intake_store.dart';

class PurchaseEditState {
  const PurchaseEditState({
    required this.purchaseId,
    required this.revision,
    required this.command,
    required this.categoryName,
    required this.paymentLabel,
  });
  final String purchaseId, categoryName, paymentLabel;
  final int revision;
  final PurchaseBatchCommand command;
}

class PurchaseCorrectionCommand {
  const PurchaseCorrectionCommand({
    required this.commandId,
    required this.purchaseId,
    required this.expectedRevision,
    required this.updated,
    required this.occurredAtUtc,
  });
  final String commandId, purchaseId;
  final int expectedRevision;
  final PurchaseBatchCommand updated;

  /// Actual correction date. The receipt's original date stays in [updated].
  final DateTime occurredAtUtc;
}

class PreparedPurchaseCorrection {
  const PreparedPurchaseCorrection({
    required this.command,
    required this.status,
    required this.preparedAtUtc,
    this.rejectionReason,
  });
  final PurchaseCorrectionCommand command;
  final String status;
  final DateTime preparedAtUtc;
  final String? rejectionReason;
}

/// A correction restores the previous funding and applies the new funding as
/// one net change per option. Positive is cash returned / investment reduced.
Map<String, int> purchaseFundingChanges(
  PurchaseBatchCommand before,
  PurchaseBatchCommand after,
) {
  final changes = <String, BigInt>{};
  changes[before.paymentOptionId] = BigInt.from(before.totalPaidMinor);
  changes[after.paymentOptionId] =
      (changes[after.paymentOptionId] ?? BigInt.zero) -
      BigInt.from(after.totalPaidMinor);
  return Map.unmodifiable({
    for (final entry in changes.entries)
      if (entry.value != BigInt.zero) entry.key: entry.value.toInt(),
  });
}

abstract interface class PurchaseCorrectionStore {
  Future<PurchaseEditState> loadPurchaseForEdit(String purchaseId);
  Future<PreparedPurchaseCorrection> preparePurchaseCorrection(
    PurchaseCorrectionCommand command,
  );
  Future<void> confirmPurchaseCorrection(String commandId);
  Future<void> discardPurchaseCorrection(String commandId);
}
