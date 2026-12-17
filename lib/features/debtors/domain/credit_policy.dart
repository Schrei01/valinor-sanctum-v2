/// Dates are calendar days in America/Bogota, represented as UTC date-only.
class CreditStatus {
  const CreditStatus({
    required this.balanceMinor,
    required this.limitReached,
    required this.startedOn,
    required this.today,
  });
  final int balanceMinor;
  final bool limitReached;
  final DateTime? startedOn;
  final DateTime today;
  DateTime? get deadline =>
      balanceMinor > 0 ? startedOn?.add(const Duration(days: 45)) : null;
  bool get overdue =>
      balanceMinor > 0 && startedOn != null && !today.isBefore(deadline!);
  bool get blocked => balanceMinor > 0 && (limitReached || overdue);
}

class CreditBlock {
  CreditBlock(this.name, this.status);
  final String name;
  final CreditStatus status;
  String get message =>
      '$name no puede adquirir nuevas deudas.\n\n'
      '${status.limitReached ? 'Alcanzó el límite de COP 250.000 en este período de deuda.\n' : ''}'
      '${status.overdue ? 'Completó 45 días sin llevar su deuda a cero.\n' : ''}'
      '\nDebe cancelar toda su deuda para habilitar nuevamente el crédito. '
      'Puede seguir abonando o pagar esta compra con efectivo o transferencia.';
}

class CreditMovement {
  const CreditMovement(this.amountMinor, this.recordedAtUtc);
  final int amountMinor;
  final DateTime recordedAtUtc;
}

abstract final class CreditPolicy {
  static final startsOn = DateTime.utc(2026, 12, 1);
  static DateTime bogotaDay(DateTime at) {
    final local = at.toUtc().subtract(const Duration(hours: 5));
    return DateTime.utc(local.year, local.month, local.day);
  }

  static CreditStatus evaluate({
    required int initialMinor,
    required int limitMinor,
    required Iterable<CreditMovement> movements,
    required DateTime nowUtc,
  }) {
    var balance = initialMinor;
    var reached = balance >= limitMinor;
    DateTime? since = balance > 0 ? startsOn : null;
    for (final event in movements) {
      if (balance == 0 && event.amountMinor > 0) {
        final day = bogotaDay(event.recordedAtUtc);
        since = day.isBefore(startsOn) ? startsOn : day;
      }
      balance += event.amountMinor;
      if (balance < 0) {
        throw StateError('El historial de crédito es inconsistente.');
      }
      if (balance == 0) {
        reached = false;
        since = null;
      } else if (balance >= limitMinor) {
        reached = true;
      }
    }
    return CreditStatus(
      balanceMinor: balance,
      limitReached: reached,
      startedOn: since,
      today: bogotaDay(nowUtc),
    );
  }
}
