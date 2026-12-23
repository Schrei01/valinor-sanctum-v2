import 'treasury_store.dart';

export 'treasury_store.dart' show TreasuryValidationException;

/// Percentage in basis points, rounded once to the nearest monetary unit.
int cardCommission(int gross, String percent) {
  final match = RegExp(
    r'^(\d{1,3})(?:[.,](\d{1,2}))?$',
  ).firstMatch(percent.trim());
  if (match == null) throw const FormatException();
  final points =
      int.parse(match[1]!) * 100 + int.parse((match[2] ?? '').padRight(2, '0'));
  if (points > 10000 || gross <= 0) throw const FormatException();
  return ((BigInt.from(gross) * BigInt.from(points) + BigInt.from(5000)) ~/
          BigInt.from(10000))
      .toInt();
}

enum TreasuryOperationKind { expense, transfer, investmentRefund }

abstract final class TreasuryExpenseReasons {
  static const investmentSourceId = 'investment';
  static const current = [
    'Arriendo',
    'Aseo',
    'Agua',
    'Energía',
    'Envíos',
    'Otro',
  ];
  // Existing and prepared records retain their original classification.
  static const supported = [...current, 'Servicios'];
}

class TreasuryOperationCommand {
  const TreasuryOperationCommand({
    required this.commandId,
    required this.kind,
    this.feeMinor,
    this.feeDelta = 0,
    required this.sourceAccountId,
    this.destinationAccountId,
    required this.amountMinor,
    required this.reason,
    this.note,
    required this.occurredAtUtc,
  });
  final String commandId;
  final TreasuryOperationKind kind;
  final int? feeMinor;

  /// Exact fee in hundredths = feeMinor * 100 + feeDelta for whole-peso profiles.
  /// The inverse delta belongs to the destination, never to the card.
  final int feeDelta;
  int get netMinor => amountMinor - (feeMinor ?? 0);
  final String sourceAccountId;
  final String? destinationAccountId;
  final int amountMinor;
  final String reason;
  final String? note;
  final DateTime occurredAtUtc;
}

class PreparedTreasuryOperation {
  const PreparedTreasuryOperation({
    required this.command,
    required this.status,
    required this.preparedAtUtc,
    this.rejectionReason,
    required this.sourceAccountName,
    this.destinationAccountName,
  });
  final TreasuryOperationCommand command;
  final String status;
  final DateTime preparedAtUtc;
  final String? rejectionReason;
  final String sourceAccountName;
  final String? destinationAccountName;
}

class TreasuryOperationResult {
  const TreasuryOperationResult({
    required this.commandId,
    required this.documentId,
    required this.kind,
    required this.amountMinor,
  });
  final String commandId;
  final String documentId;
  final TreasuryOperationKind kind;
  final int amountMinor;
}

class TreasuryOperationSnapshot {
  TreasuryOperationSnapshot({
    this.investmentMinor = 0,
    required List<TreasuryAccount> accounts,
    required List<PreparedTreasuryOperation> pendingOperations,
    required Set<String> confirmedCommandIds,
  }) : accounts = List.unmodifiable(accounts),
       pendingOperations = List.unmodifiable(pendingOperations),
       confirmedCommandIds = Set.unmodifiable(confirmedCommandIds);

  /// Active, available cash accounts with active monetary ledgers only.
  final List<TreasuryAccount> accounts;
  final int investmentMinor;
  final List<PreparedTreasuryOperation> pendingOperations;
  final Set<String> confirmedCommandIds;
}

abstract interface class TreasuryOperationStore {
  Future<void> ensureDefaults();
  Future<TreasuryOperationSnapshot> load();
  Future<PreparedTreasuryOperation> prepare(TreasuryOperationCommand command);
  Future<TreasuryOperationResult> confirmPrepared(String commandId);
  Future<void> discardRejected(String commandId);
}
